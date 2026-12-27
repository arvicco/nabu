# frozen_string_literal: true

require "test_helper"
require "json"
require "digest"

module Export
  # Nabu::Export::PassageSample (`nabu export passages --stratum ...`): a
  # stratified, reproducible passage sample — cells keyed by language /
  # century / script / source, equal allocation (--per-cell, the default)
  # or proportional (--proportional TOTAL), a seeded hash order so the same
  # seed draws the same urns, and every row carrying its cell population
  # and inverse-inclusion weight. --exclude-ocr drops documents the catalog
  # flags as OCR text (metadata text_nature).
  class PassageSampleTest < Minitest::Test
    include StoreTestDB

    LATIN = "arma virumque cano"
    GREEK = "μῆνιν ἄειδε θεά"

    def setup
      @catalog = store_test_db
      @alpha = source("alpha", "open")
      @beta = source("beta", "nc")
      @scan = source("scan", "open")
    end

    def source(slug, license_class)
      Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: license_class)
    end

    def document(source, urn, language:, text:, passages:, metadata: {}, annotations: ->(_seq) { {} })
      doc = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: language,
                                         content_sha256: "x", revision: 1, withdrawn: false,
                                         metadata_json: JSON.generate(metadata))
      passages.times do |seq|
        Nabu::Store::Passage.create(document_id: doc.id, urn: format("%<urn>s:%<seq>02d", urn: urn, seq: seq),
                                    sequence: seq, language: language, text: text, text_normalized: text,
                                    content_sha_raw: "x", revision: 1, withdrawn: false,
                                    annotations_json: JSON.generate(annotations.call(seq)))
      end
      doc
    end

    # 6 dated Latin passages (1st c. BCE), 2 undated Greek, 3 OCR Latin.
    def seed
      lat = document(@alpha, "urn:a:lat", language: "lat", text: LATIN, passages: 6)
      @catalog[:document_axes].insert(document_id: lat.id, axis_source: "test", not_before: -100, not_after: -50)
      document(@beta, "urn:b:grc", language: "grc", text: GREEK, passages: 2)
      document(@scan, "urn:s:ocr", language: "lat", text: LATIN, passages: 3,
                                   metadata: { "text_nature" => "uncorrected-ocr" })
    end

    def sample(**)
      table = Nabu::Export::PassageSample.new(catalog: @catalog, **)
      rows = []
      table.each_row { |row| rows << [table.columns.map(&:name).zip(row.values).to_h, row.draws] }
      [table, rows.map(&:first), rows.map(&:last)]
    end

    # --lang keeps a passage whose OWN language matches (in a document of
    # another language) and a code-less passage of a matching document,
    # and drops a passage that names another language inside a matching
    # document — the coalesced language, as before.
    def test_lang_scope_reads_the_passage_language_before_the_documents
      seed
      got = document(@alpha, "urn:a:got", language: "got", text: LATIN, passages: 2)
      Nabu::Store::Passage.where(document_id: got.id, sequence: 1).update(language: "lat")
      gloss = document(@alpha, "urn:a:gloss", language: "lat", text: LATIN, passages: 2)
      Nabu::Store::Passage.where(document_id: gloss.id, sequence: 0).update(language: "got")
      bare = document(@beta, "urn:b:got", language: "got", text: LATIN, passages: 1)
      Nabu::Store::Passage.where(document_id: bare.id).update(language: nil)
      _table, rows, = sample(strata: %w[language], per_cell: 10, langs: %w[got])
      assert_equal %w[urn:a:gloss:00 urn:a:got:00 urn:b:got:00], rows.map { |row| row["urn"] }.sort
    end

    # A small language's sample reaches its passages through the language
    # indexes, never by walking every passage of the library per page
    # (a Gothic sample ran for minutes on the full library).
    def test_lang_scope_is_served_by_the_language_indexes
      seed
      table = Nabu::Export::PassageSample.new(catalog: @catalog, strata: %w[language], per_cell: 2, langs: %w[got])
      plan = @catalog.fetch("EXPLAIN QUERY PLAN #{table.send(:scoped, nil).limit(10).sql}").map { |row| row[:detail] }
      assert(plan.any? { |line| line.include?("passages_language_index") }, plan.join("\n"))
      refute(plan.any? { |line| line.match?(/\ASCAN (passages|documents)\b/) }, plan.join("\n"))
    end

    # The scan reads the scoped passages in ONE statement, unsorted: paged
    # by urn, every page re-gathered and re-sorted the whole scope (a Latin
    # sample, eleven million passages, ran past a quarter of an hour). The
    # draw does not depend on the scan order, so the sample is the same at
    # any page size.
    def test_the_scan_reads_the_scope_once_and_the_draw_ignores_the_page_size
      seed
      document(@alpha, "urn:a:lat2", language: "lat", text: LATIN, passages: 7)
      statements = []
      logger = Object.new
      logger.define_singleton_method(:info) { |line| statements << line }
      %i[debug warn error].each { |level| logger.define_singleton_method(level) { |_line| nil } }
      @catalog.loggers << logger
      table = Nabu::Export::PassageSample.new(catalog: @catalog, strata: %w[language], per_cell: 4, langs: %w[lat],
                                              page_size: 2)
      rows = []
      table.each_row { |row| rows << row.values.first }
      @catalog.loggers.delete(logger)
      scans = statements.grep(/AS 'language', `sources`.`slug` AS 'source' FROM `passages`/)
      assert_equal 1, scans.size, scans.join("\n")
      refute_match(/ORDER BY/, scans.first)
      _table, whole, = sample(strata: %w[language], per_cell: 4, langs: %w[lat], page_size: 1000)
      assert_equal whole.map { |row| row["urn"] }, rows
    end

    def test_columns_are_documented
      columns = Nabu::Export::PassageSample.new(catalog: @catalog, strata: %w[language]).columns
      assert_equal %w[urn document_urn source language century script stratum cell_population cell_sampled
                      weight license_class text], columns.map(&:name)
      assert(columns.all? { |column| !column.description.to_s.empty? })
    end

    def test_per_cell_caps_each_cell_and_weights_restore_the_population
      seed
      table, rows, draws = sample(strata: %w[language], per_cell: 2)
      by_language = rows.group_by { |row| row["language"] }
      assert_equal 2, by_language.fetch("grc").size
      assert_equal 2, by_language.fetch("lat").size
      lat = by_language.fetch("lat").first
      assert_equal [9, 2, 4.5, "language=lat"], lat.values_at("cell_population", "cell_sampled", "weight", "stratum")
      grc = by_language.fetch("grc").first
      assert_equal [2, 2, 1.0, "nc", GREEK], grc.values_at("cell_population", "cell_sampled", "weight",
                                                           "license_class", "text")
      assert_includes draws, [%w[beta nc]]
      assert_equal 11, table.notes.fetch("population")
      assert_equal 2, table.notes.fetch("cells")
    end

    def test_default_is_equal_allocation_of_one_hundred_per_cell
      seed
      table, rows, = sample(strata: %w[language])
      assert_equal 11, rows.size, "cells smaller than the default take every passage"
      assert_equal "per_cell", table.filters.fetch("allocation")
      assert_equal 100, table.filters.fetch("per_cell")
    end

    def test_the_seed_decides_the_draw_reproducibly
      seed
      first = sample(strata: %w[language], per_cell: 3, seed: 1)[1].map { |row| row["urn"] }
      again = sample(strata: %w[language], per_cell: 3, seed: 1)[1].map { |row| row["urn"] }
      other = sample(strata: %w[language], per_cell: 3, seed: 7)[1].map { |row| row["urn"] }
      assert_equal first, again
      refute_equal first, other
      assert_equal first.sort_by { |urn| [urn.start_with?("urn:b") ? 0 : 1, urn] }, first,
                   "rows stream cell by cell (grc before lat), urn order within a cell"
    end

    def test_century_and_script_strata
      seed
      _table, rows, = sample(strata: %w[century script], exclude_ocr: true)
      cells = rows.map { |row| row["stratum"] }.uniq
      assert_equal ["century=-1;script=latn", "century=null;script=grek"], cells,
                   "the envelope midpoint's century (−100..−50 → 1st c. BCE); undated is its own cell"
      assert_equal [-1, "latn"], rows.find { |row| row["language"] == "lat" }.values_at("century", "script")
    end

    def test_proportional_allocates_by_largest_remainder
      seed
      table, rows, = sample(strata: %w[language], proportional: 4, exclude_ocr: true)
      counts = rows.group_by { |row| row["language"] }.transform_values(&:size)
      assert_equal({ "grc" => 1, "lat" => 3 }, counts, "6:2 of 4 → 3:1")
      assert_equal "proportional", table.filters.fetch("allocation")
    end

    def test_exclude_ocr_and_exclude_source
      seed
      table, rows, = sample(strata: %w[source], exclude_ocr: true)
      refute(rows.any? { |row| row["source"] == "scan" })
      assert_equal 1, table.notes.fetch("ocr_documents_excluded")
      _table, rows, = sample(strata: %w[source], exclude_sources: %w[beta])
      assert_equal %w[alpha scan], rows.map { |row| row["source"] }.uniq
    end

    def test_exclude_ocr_keeps_corrected_and_ocr_origin_text
      document(@alpha, "urn:a:corr", language: "lat", text: LATIN, passages: 2,
                                     metadata: { "text_nature" => "corrected-ocr" })
      document(@alpha, "urn:a:orig", language: "lat", text: LATIN, passages: 1,
                                     metadata: { "text_nature" => "ocr-origin" })
      document(@scan, "urn:s:raw", language: "lat", text: LATIN, passages: 1,
                                   metadata: { "text_nature" => "machine-ocr" })
      table, rows, = sample(strata: %w[source], exclude_ocr: true)
      assert_equal %w[urn:a:corr urn:a:orig], rows.map { |row| row["document_urn"] }.uniq.sort
      assert_equal 1, table.notes.fetch("ocr_documents_excluded")
    end

    # Uncorrected machine HTR (noscemus: Transkribus, "have not undergone
    # manual editing or correction") is the OCR class for this flag; the
    # corrected HTR label (grand-tour's htr-corrected) rides through.
    def test_exclude_ocr_drops_uncorrected_htr_and_keeps_corrected_htr
      document(@scan, "urn:s:htr", language: "lat", text: LATIN, passages: 2,
                                   metadata: { "text_nature" => "machine-htr" })
      document(@alpha, "urn:a:htrc", language: "lat", text: LATIN, passages: 1,
                                     metadata: { "text_nature" => "htr-corrected" })
      table, rows, = sample(strata: %w[source], exclude_ocr: true)
      assert_equal ["urn:a:htrc"], rows.map { |row| row["document_urn"] }.uniq
      assert_equal 1, table.notes.fetch("ocr_documents_excluded")
    end

    # The ProofreadPage levels the wikisource adapters already record:
    # IndexedWikisource's document-grain proofread.lowest_text_level and
    # ban-wikisource's per-page passage annotation "quality".
    def seed_proofread
      wiki = source("pl-wikisource", "open")
      ban = source("ban-wikisource", "open")
      document(wiki, "urn:w:raw", language: "pol", text: LATIN, passages: 2,
                                  metadata: { "proofread" => { "levels" => { "1" => 3, "3" => 9 },
                                                               "lowest_text_level" => 1 } })
      document(wiki, "urn:w:done", language: "pol", text: LATIN, passages: 2,
                                   metadata: { "proofread" => { "levels" => { "3" => 4 }, "lowest_text_level" => 3 } })
      levels = [{ "quality" => 1 }, { "quality" => 3 }, {}, { "quality" => 4 }]
      document(ban, "urn:n:lontar", language: "ban", text: LATIN, passages: 4, annotations: ->(seq) { levels[seq] })
    end

    def test_exclude_unproofread_drops_level_one_documents_and_pages
      seed
      seed_proofread
      table, rows, = sample(strata: %w[source], exclude_unproofread: true)
      urns = rows.map { |row| row["urn"] }
      refute(urns.any? { |urn| urn.start_with?("urn:w:raw") }, "a document whose lowest text level is 1 drops whole")
      assert_equal %w[urn:w:done:00 urn:w:done:01], urns.grep(/\Aurn:w:/)
      assert_equal %w[urn:n:lontar:01 urn:n:lontar:02 urn:n:lontar:03], urns.grep(/\Aurn:n:/),
                   "the level-1 page drops alone; a page with no recorded level rides"
      assert_equal 11, urns.grep(/\Aurn:[abs]:/).size, "text without ProofreadPage data is untouched"
      assert_equal 1, table.notes.fetch("unproofread_documents_excluded")
      assert_equal 1, table.notes.fetch("unproofread_pages_excluded")
      assert table.filters.fetch("exclude_unproofread")
      _table, rows, = sample(strata: %w[source])
      assert_equal 19, rows.size, "without the flag every passage is in scope"
    end

    # -- the prepared strata (Store::PassageStrata) -------------------------

    def prepare!(cap: Nabu::Store::PassageStrata::CAP)
      Nabu::Store::PassageStrata.rebuild!(catalog: @catalog, cap: cap)
    end

    # Under the cap every cell is held whole, so the prepared draw IS the
    # scan's: the same rows and the same notes, for every stratum and
    # filter the command has.
    def test_prepared_draw_equals_the_scan_when_cells_are_under_the_cap
      seed
      seed_proofread
      document(@alpha, "urn:a:mix", language: "grc", text: "#{GREEK} #{LATIN} #{GREEK}", passages: 5)
      calls = [{ strata: %w[language], per_cell: 3 }, { strata: %w[century script], exclude_ocr: true },
               { strata: %w[source], exclude_unproofread: true, seed: 9 },
               { strata: %w[language century], proportional: 7, exclude_sources: %w[beta] },
               { strata: %w[script], per_cell: 2, langs: %w[lat], sources: %w[alpha scan], exclude_ocr: true }]
      scanned = calls.map { |call| sample(**call) }
      prepare!
      calls.zip(scanned).each do |call, (scan_table, scan_rows, scan_draws)|
        table, rows, draws = sample(**call)
        assert_equal "prepared strata", table.notes["draw"], call.inspect
        assert_equal "full scan", scan_table.notes["draw"]
        assert_equal scan_rows, rows, call.inspect
        assert_equal scan_draws, draws
        assert_equal scan_table.notes, table.notes.except("pool_cap").merge("draw" => "full scan"), call.inspect
      end
      table = Nabu::Export::PassageSample.new(catalog: @catalog, strata: %w[language], per_cell: 2)
      table.each_row(license_classes: %w[nc]) { |_row| nil }
      assert_equal 2, table.notes["population"], "the licence filter is a key too"
    end

    # The prepared draw reads no passage beyond the drawn ones: the scope
    # scan never runs.
    def test_prepared_draw_does_not_scan_the_scope
      seed
      prepare!
      statements = []
      logger = Object.new
      logger.define_singleton_method(:info) { |line| statements << line }
      %i[debug warn error].each { |level| logger.define_singleton_method(level) { |_line| nil } }
      @catalog.loggers << logger
      sample(strata: %w[language century], per_cell: 2, langs: %w[lat], exclude_ocr: true)
      @catalog.loggers.delete(logger)
      assert_empty statements.grep(/AS 'language', `sources`.`slug` AS 'source' FROM `passages`/)
      refute_empty statements.grep(/passage_strata/)
    end

    # Over the cap: the cell's pool is the cap lowest pool ranks of the
    # UNION of its fine cells (two sources here), and the draw the seeded
    # lowest among them — reproducible, seed-dependent, weights from the
    # whole population.
    def test_over_the_cap_the_draw_comes_from_the_unions_pool
      document(@alpha, "urn:a:big", language: "lat", text: LATIN, passages: 30)
      document(@scan, "urn:s:big", language: "lat", text: LATIN, passages: 30)
      prepare!(cap: 8)
      urns = @catalog[:passages].select_map(:urn)
      pool = urns.min_by(8) { |urn| Nabu::Store::PassageStrata.pool_rank(urn) }
      table, rows, = sample(strata: %w[language], per_cell: 5, seed: 3)
      assert_equal "prepared strata", table.notes["draw"]
      drawn = rows.map { |row| row["urn"] }
      expected = pool.min_by(5) { |urn| Digest::SHA256.hexdigest("3:#{urn}")[0, 16].to_i(16) }.sort
      assert_equal expected, drawn
      assert_equal [60, 5, 12.0], rows.first.values_at("cell_population", "cell_sampled", "weight")
      assert_equal(drawn, sample(strata: %w[language], per_cell: 5, seed: 3)[1].map { |row| row["urn"] })
      refute_equal(drawn, sample(strata: %w[language], per_cell: 5, seed: 4)[1].map { |row| row["urn"] })
    end

    def test_a_quota_above_the_cap_is_drawn_by_the_scan_and_says_so
      document(@alpha, "urn:a:big", language: "lat", text: LATIN, passages: 12)
      prepare!(cap: 4)
      table, rows, = sample(strata: %w[language], per_cell: 6)
      assert_equal 6, rows.size
      assert_equal "full scan", table.notes["draw"]
      assert_match(/a cell's quota of 6 is above the 4 passages the prepared strata keep per cell/, table.draw_note)
    end

    def test_absent_strata_fall_back_to_the_scan_and_say_so
      seed
      table, = sample(strata: %w[language])
      assert_equal "full scan", table.notes["draw"]
      assert_match(/every passage in scope: the prepared strata are not built .*builders:passage_strata/,
                   table.draw_note)
      prepare!
      table, = sample(strata: %w[language])
      assert_match(/\Adrawn from the prepared strata/, table.draw_note)
      @beta.update(last_sync_at: Time.utc(2026, 12, 27))
      table, = sample(strata: %w[language])
      assert_equal "prepared strata", table.notes["draw"], "a sync that changed nothing keeps the strata current"
    end

    # A source changed since the build (here: beta gains Greek and Latin
    # text, and loses nothing) is read live inside the command's scope and
    # merged with the pools of the rest: the draw equals the full scan's
    # (under the cap) and the one a fresh build would give (over it).
    def change_beta!
      document(@beta, "urn:b:more", language: "lat", text: LATIN, passages: 4)
      document(@beta, "urn:b:grc2", language: "grc", text: GREEK, passages: 3)
      Nabu::Store::PassageStrata.source_changed!(@catalog, @beta.id)
    end

    def test_a_changed_source_in_scope_is_read_live_and_the_draw_equals_the_scan
      seed
      seed_proofread
      prepare!
      change_beta!
      calls = [{ strata: %w[language], per_cell: 3 }, { strata: %w[century script], exclude_ocr: true },
               { strata: %w[source], exclude_unproofread: true, seed: 9 },
               { strata: %w[language], per_cell: 2, langs: %w[grc] }]
      calls.each do |call|
        table, rows, = sample(**call)
        assert_equal "prepared strata", table.notes["draw"], call.inspect
        assert_match(/read live, changed since the build: beta\z/, table.draw_note)
        scanned = without_strata { sample(**call) }
        assert_equal "full scan", scanned[0].notes["draw"]
        assert_equal scanned[1], rows, call.inspect
        assert_equal scanned[0].notes.except("draw"), table.notes.except("draw", "pool_cap"), call.inspect
      end
    end

    # The same command by the full scan: the stamps set aside, then put back.
    def without_strata
      stamps = @catalog[Nabu::Store::PassageStrata::STAMPS]
      held = stamps.all
      stamps.delete
      yield
    ensure
      stamps.multi_insert(held)
    end

    def test_over_the_cap_a_live_read_draws_what_a_fresh_build_draws
      document(@alpha, "urn:a:big", language: "lat", text: LATIN, passages: 30)
      document(@beta, "urn:b:big", language: "lat", text: LATIN, passages: 10)
      prepare!(cap: 8)
      document(@beta, "urn:b:big2", language: "lat", text: LATIN, passages: 20)
      Nabu::Store::PassageStrata.source_changed!(@catalog, @beta.id)
      live = sample(strata: %w[language], per_cell: 5, seed: 3)
      assert_match(/read live/, live[0].draw_note)
      prepare!(cap: 8)
      fresh = sample(strata: %w[language], per_cell: 5, seed: 3)
      assert_equal fresh[1], live[1]
      assert_equal 60, live[1].first["cell_population"]
    end

    # Outside the language scope the changed source is never read.
    def test_a_changed_source_outside_the_scope_is_not_read
      seed
      document(@alpha, "urn:a:got", language: "got", text: LATIN, passages: 3)
      prepare!
      change_beta!
      @catalog[:source_stats_languages].multi_insert(
        [{ source_id: @beta.id, language: "grc", documents: 2, passages: 5 },
         { source_id: @beta.id, language: "lat", documents: 1, passages: 4 }]
      )
      statements = []
      logger = Object.new
      logger.define_singleton_method(:info) { |line| statements << line }
      %i[debug warn error].each { |level| logger.define_singleton_method(level) { |_line| nil } }
      @catalog.loggers << logger
      table, rows, = sample(strata: %w[language], langs: %w[got])
      @catalog.loggers.delete(logger)
      assert_equal 3, rows.size
      assert_equal "drawn from the prepared strata (up to #{Nabu::Store::PassageStrata::CAP} passages kept per cell)",
                   table.draw_note
      assert_empty statements.grep(/FROM `passages`.*`source_id` IN/)
    end

    def test_past_the_live_ceiling_the_scan_runs_and_says_so
      seed
      prepare!
      change_beta!
      table = Nabu::Export::PassageSample.new(catalog: @catalog, strata: %w[language], live_ceiling: 5)
      rows = []
      table.each_row { |row| rows << row }
      assert_equal "full scan", table.notes["draw"]
      assert_match(/changed since the build hold more than 5 passages in scope \(beta\)/, table.draw_note)
      assert_equal 18, rows.size
    end

    def test_refusals_name_the_fix
      error = assert_raises(Nabu::Export::Error) { Nabu::Export::PassageSample.new(catalog: @catalog, strata: %w[era]) }
      assert_match(/unknown stratum "era".*language, century, script, source/, error.message)
      error = assert_raises(Nabu::Export::Error) do
        Nabu::Export::PassageSample.new(catalog: @catalog, strata: %w[language], per_cell: 5, proportional: 9)
      end
      assert_match(/either --per-cell or --proportional/, error.message)
      error = assert_raises(Nabu::Export::Error) do
        Nabu::Export::PassageSample.new(catalog: @catalog, strata: %w[language], per_cell: 0)
      end
      assert_match(/positive/, error.message)
      error = assert_raises(Nabu::Export::Error) { Nabu::Export::PassageSample.new(catalog: @catalog, strata: []) }
      assert_match(/at least one stratum/, error.message)
      error = assert_raises(Nabu::Export::Error) do
        Nabu::Export::PassageSample.new(catalog: @catalog, strata: %w[source], sources: %w[sacn])
      end
      assert_match(/unknown source "sacn" — nearest: scan\b/, error.message)
      assert_includes error.message, "nabu list names all 3 sources"
    end
  end
end
