# frozen_string_literal: true

require "test_helper"
require "json"
require "tmpdir"

module Store
  # Store::PassageStrata (migration 073): the prepared strata a stratified
  # passage sample draws from — per fine cell (source, language, century,
  # script, raw-OCR, licence, the two unproofread flags) its population and
  # a pool of the passages of lowest seed-independent pool rank, capped;
  # the stamps that tell the command whether the build is current.
  class PassageStrataTest < Minitest::Test
    include StoreTestDB
    include BuilderWriteLaw

    LATIN = "arma virumque cano"
    GREEK = "μῆνιν ἄειδε θεά"
    Strata = Nabu::Store::PassageStrata

    def setup
      @catalog = store_test_db
      @alpha = source("alpha", "open")
      @scan = source("scan", "nc")
    end

    def source(slug, license_class)
      Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: license_class)
    end

    def document(source, urn, language:, passages:, text: LATIN, metadata: {}, withdrawn: false)
      doc = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: language,
                                         content_sha256: "x", revision: 1, withdrawn: withdrawn,
                                         metadata_json: JSON.generate(metadata))
      passages.times do |seq|
        Nabu::Store::Passage.create(document_id: doc.id, urn: format("%<urn>s:%<seq>02d", urn: urn, seq: seq),
                                    sequence: seq, language: language,
                                    text: text.respond_to?(:call) ? text.call(seq) : text,
                                    text_normalized: "x", content_sha_raw: "x", revision: 1, withdrawn: false)
      end
      doc
    end

    def seed
      lat = document(@alpha, "urn:a:lat", language: "lat", passages: 6, text: ->(seq) { seq.zero? ? GREEK : LATIN })
      @catalog[:document_axes].insert(document_id: lat.id, axis_source: "test", not_before: -100, not_after: -50)
      document(@scan, "urn:s:ocr", language: "lat", passages: 3, metadata: { "text_nature" => "uncorrected-ocr" })
      document(@scan, "urn:s:gone", language: "lat", passages: 4, withdrawn: true)
    end

    def cells
      @catalog[Strata::CELLS].order(:source_id, :script, :ocr).all.map do |row|
        row.slice(:language, :century, :script, :ocr, :license_class, :population, :pooled)
      end
    end

    def test_cells_carry_the_samples_keys_and_populations
      seed
      summary = Strata.rebuild!(catalog: @catalog)
      assert_equal 9, summary.passages, "withdrawn documents are not read"
      assert_equal [
        { language: "lat", century: -1, script: "grek", ocr: false, license_class: "open", population: 1, pooled: 1 },
        { language: "lat", century: -1, script: "latn", ocr: false, license_class: "open", population: 5, pooled: 5 },
        { language: "lat", century: nil, script: "latn", ocr: true, license_class: "nc", population: 3, pooled: 3 }
      ], cells
      assert_equal 9, @catalog[Strata::POOL].count
      assert_equal 1, @catalog[Strata::DOCUMENTS].sum(:ocr)
    end

    # The pool keeps the CAP lowest pool ranks of each cell — the bottom of
    # a seed-independent hash order.
    def test_the_pool_keeps_the_lowest_pool_ranks_up_to_the_cap
      document(@alpha, "urn:a:big", language: "lat", passages: 12)
      Strata.rebuild!(catalog: @catalog, cap: 4)
      cell = @catalog[Strata::CELLS].first
      assert_equal [12, 4], cell.values_at(:population, :pooled)
      urns = (0...12).map { |seq| format("urn:a:big:%02d", seq) }
      expected = urns.sort_by { |urn| Strata.pool_rank(urn) }.first(4)
      assert_equal expected.sort, @catalog[Strata::POOL].select_map(:urn).sort
      assert(@catalog[Strata::POOL].select_map(:pool_rank).all? { |rank| rank.between?(0, 2**60) })
    end

    def test_building_twice_writes_the_same_rows
      seed
      Strata.rebuild!(catalog: @catalog, cap: 2)
      first = [cells, @catalog[Strata::POOL].order(:urn).select_map(%i[pool_rank urn]),
               @catalog[Strata::STAMPS].order(:key).all]
      Strata.rebuild!(catalog: @catalog, cap: 2)
      again = [cells, @catalog[Strata::POOL].order(:urn).select_map(%i[pool_rank urn]),
               @catalog[Strata::STAMPS].order(:key).all]
      assert_equal first, again
      summary = Strata.refresh!(catalog: @catalog, cap: 2)
      assert_equal 0, summary.sources, "nothing moved: nothing re-read"
      assert_equal first[1], @catalog[Strata::POOL].order(:urn).select_map(%i[pool_rank urn])
    end

    def test_state_reads_not_built_then_ready
      seed
      refute Strata.state(@catalog).ready
      assert_equal "the prepared strata are not built", Strata.state(@catalog).reason
      Strata.rebuild!(catalog: @catalog)
      state = Strata.state(@catalog)
      assert state.ready, state.reason
      assert_equal Strata::CAP, state.cap
      assert_empty state.stale
    end

    # A sync that changed nothing (its time moves, its content does not)
    # leaves the build current.
    def test_a_sync_that_changed_nothing_keeps_the_build_current
      seed
      Strata.rebuild!(catalog: @catalog)
      @scan.update(last_sync_at: Time.utc(2026, 12, 27))
      @alpha.update(last_sync_at: Time.utc(2026, 12, 27))
      assert_empty Strata.state(@catalog).stale
      assert_equal 0, Strata.refresh!(catalog: @catalog).sources
    end

    def test_load_reports_that_change_passages_or_metadata_count_as_changes
      report = ->(**counts) { Nabu::Store::LoadReport.new(added: 0, updated: 0, skipped: 5, withdrawn: 0, errored: 0, **counts) }
      refute Strata.changes?(report.call)
      refute Strata.changes?(nil)
      assert Strata.changes?(report.call(updated: 1)), "a metadata or licence reconcile"
      assert Strata.changes?(report.call(revised: 1))
      assert Strata.changes?(report.call(withdrawn: 1))
      assert Strata.changes?(report.call(added: 1))
    end

    # A sync whose load changed the source marks that source alone; the
    # note names it and the count, and a refresh re-reads only it.
    def test_a_changing_sync_stales_that_source_and_a_refresh_rereads_it_only
      seed
      Strata.rebuild!(catalog: @catalog)
      document(@scan, "urn:s:more", language: "lat", passages: 2)
      Strata.source_changed!(@catalog, @scan.id)
      state = Strata.state(@catalog)
      assert state.ready, "a stale source is read live by the draw, never a reason to scan"
      assert_equal [[@scan.id, "scan"]], state.stale
      summary = Strata.refresh!(catalog: @catalog)
      assert_equal 1, summary.sources
      assert_equal 5, summary.passages, "only the synced source is read again, its new passages included"
      assert_equal 11, @catalog[Strata::CELLS].sum(:population)
      assert_empty Strata.state(@catalog).stale
    end

    # A writer that is not a sync still moves the source's live counts.
    def test_moved_source_counts_stale_that_source
      seed
      @catalog[:source_aggregates].insert(source_id: @alpha.id, documents_count: 1, passages_count: 6,
                                          updated_at: Time.now)
      Strata.rebuild!(catalog: @catalog)
      @catalog[:source_aggregates].where(source_id: @alpha.id).update(passages_count: 7)
      assert_equal [[@alpha.id, "alpha"]], Strata.state(@catalog).stale
    end

    # The forked read (one writer) builds exactly what the in-process
    # read builds.
    # The seeded catalog copied into an on-disk file under +dir+.
    def file_catalog(dir)
      path = File.join(dir, "catalog.sqlite3")
      file = Nabu::Store.connect(path)
      Nabu::Store.migrate!(file)
      [[@alpha, "alpha"], [@scan, "scan"]].each do |src, slug|
        file[:sources].insert(id: src.id, slug: slug, name: slug, adapter_class: "T", license_class: "open")
      end
      seed
      %i[documents passages document_axes].each do |table|
        columns = @catalog[table].columns - (table == :passages ? %i[text_search content_sha256] : [])
        file[table].import(columns, @catalog[table].select_map(columns))
      end
      file.disconnect
      path
    end

    def test_forked_workers_build_the_same_rows
      Dir.mktmpdir("nabu-strata") do |dir|
        file = Nabu::Store.connect(file_catalog(dir))
        snapshot = lambda do
          cells = file[Strata::CELLS].all.to_h { |row| [row[:id], row.except(:id)] }
          [cells.values.sort_by(&:to_s),
           file[Strata::POOL].order(:urn).all.map { |row| [cells.fetch(row[:cell_id]), row[:pool_rank], row[:urn]] }]
        end
        Strata.rebuild!(catalog: file, workers: 1)
        serial = snapshot.call
        Strata.rebuild!(catalog: file, workers: 3)
        forked = snapshot.call
        file.disconnect
        assert_equal 9, serial.last.size
        assert_equal serial, forked
      end
    end

    # A write that meets a locked catalogue waits for it, and goes through
    # once the other writer lets go.
    def test_a_locked_catalogue_is_waited_for
      Dir.mktmpdir("nabu-strata") do |dir|
        path = file_catalog(dir)
        writer = Sequel.connect("sqlite://#{path}", timeout: 100)
        holder = Sequel.connect("sqlite://#{path}", timeout: 100)
        holder.run("BEGIN IMMEDIATE")
        Thread.new do
          sleep 1.5
          holder.run("COMMIT")
        end
        summary = Strata.rebuild!(catalog: writer, workers: 1, wait: 30)
        assert_empty summary.unwritten
        assert_equal 9, summary.passages
        assert Strata.state(writer).ready
        assert_empty Strata.state(writer).stale
        writer.disconnect
        holder.disconnect
      end
    end

    # Past the wait, the source is left unwritten — its old rows whole, its
    # stamp absent so it reads stale — one line names it, and the build
    # goes on with the rest.
    def test_a_catalogue_locked_past_the_wait_leaves_that_source_stale
      Dir.mktmpdir("nabu-strata") do |dir|
        path = file_catalog(dir)
        writer = Sequel.connect("sqlite://#{path}", timeout: 100)
        holder = Sequel.connect("sqlite://#{path}", timeout: 100)
        Strata.rebuild!(catalog: writer, workers: 1)
        cells = writer[Strata::CELLS].where(source_id: @scan.id).all
        Strata.source_changed!(writer, @alpha.id)
        Strata.source_changed!(writer, @scan.id)
        lines = []
        lock = ->(slug, _passages, _seconds) { holder.run("BEGIN IMMEDIATE") if slug == "alpha" }
        release = lambda do |line|
          lines << line
          holder.run("ROLLBACK")
        end
        summary = Strata.refresh!(catalog: writer, workers: 1, wait: 0.5, progress: lock, announce: release)
        assert_equal %w[scan], summary.unwritten
        assert_equal ["passage strata: could not write scan — the catalogue stayed locked for 1s; " \
                      "it stays stale until the next build"], lines
        assert_match(/left stale, the catalogue stayed locked: scan\z/, Strata.report_line(summary))
        assert_equal cells, writer[Strata::CELLS].where(source_id: @scan.id).all, "never half-written"
        assert_equal [[@scan.id, "scan"]], Strata.state(writer).stale, "alpha written, scan still stale"
        assert_empty Strata.refresh!(catalog: writer, workers: 1).unwritten
        assert_empty Strata.state(writer).stale
        writer.disconnect
        holder.disconnect
      end
    end

    # A re-dated document stales its own source only.
    def test_new_dates_stale_that_source
      seed
      doc = document(@alpha, "urn:a:new", language: "lat", passages: 1)
      Strata.rebuild!(catalog: @catalog)
      @catalog[:document_axes].insert(document_id: doc.id, axis_source: "test", not_before: 400, not_after: 450)
      assert_equal [[@alpha.id, "alpha"]], Strata.state(@catalog).stale
      assert_equal 1, Strata.refresh!(catalog: @catalog).sources
      assert_empty Strata.state(@catalog).stale
      assert_includes @catalog[Strata::CELLS].select_map(:century), 5
    end

    def test_other_code_is_not_ready
      seed
      Strata.rebuild!(catalog: @catalog)
      @catalog[Strata::STAMPS].where(key: "code").update(value: "older")
      state = Strata.state(@catalog)
      refute state.ready
      assert_equal "the prepared strata were built by other code", state.reason
    end

    def test_a_vanished_source_drops_its_rows
      seed
      Strata.rebuild!(catalog: @catalog)
      @catalog[:passages].where(document_id: @catalog[:documents].where(source_id: @scan.id).select(:id)).delete
      @catalog[:documents].where(source_id: @scan.id).delete
      @scan.delete
      assert_equal [[@scan.id, nil]], Strata.state(@catalog).stale, "a vanished source's rows are not drawn"
      Strata.refresh!(catalog: @catalog)
      assert_equal [@alpha.id], @catalog[Strata::CELLS].distinct.select_map(:source_id)
      assert_equal 6, @catalog[Strata::POOL].count
    end

    def test_proofread_flags_are_keys
      wiki = source("pl-wikisource", "open")
      ban = source("ban-wikisource", "open")
      document(wiki, "urn:w:raw", language: "pol", passages: 2,
                                  metadata: { "proofread" => { "lowest_text_level" => 1 } })
      doc = document(ban, "urn:n:lontar", language: "ban", passages: 3)
      levels = [{ "quality" => 1 }, { "quality" => 3 }, {}]
      @catalog[:passages].where(document_id: doc.id).order(:sequence).select_map(:id).each_with_index do |id, seq|
        @catalog[:passages].where(id: id).update(annotations_json: JSON.generate(levels[seq]))
      end
      Strata.rebuild!(catalog: @catalog)
      flags = @catalog[Strata::CELLS].select_map(%i[language unproofread_document unproofread_page
                                                    population]).sort_by(&:to_s)
      assert_equal [["ban", false, false, 2], ["ban", false, true, 1], ["pol", true, false, 2]], flags
      assert_equal 1, @catalog[Strata::DOCUMENTS].sum(:unproofread)
    end

    # A source whose every passage is gone holds no strata (dropped at the
    # end of the build), while the other sources' rows are replaced.
    def test_a_source_left_with_no_passage_is_dropped_and_the_rest_rebuilt
      seed
      Strata.rebuild!(catalog: @catalog)
      @catalog[:documents].where(source_id: @scan.id).update(withdrawn: true)
      summary = Strata.rebuild!(catalog: @catalog)
      assert_equal 6, summary.passages
      assert_empty @catalog[Strata::CELLS].where(source_id: @scan.id).all
      assert_empty @catalog[Strata::DOCUMENTS].where(source_id: @scan.id).all
      refute_empty @catalog[Strata::CELLS].where(source_id: @alpha.id).all
    end

    def builder_law_catalog
      seed
      @catalog
    end

    def builder_law_build!(db) = Strata.rebuild!(catalog: db, workers: 1)

    def builder_law_starve!(db) = db[:documents].update(withdrawn: true)

    def builder_law_rows(db) = db[Strata::POOL]
  end
end
