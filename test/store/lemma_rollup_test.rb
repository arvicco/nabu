# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Store
  # Store::LemmaRollup (P121-2): the lemma attestation instrument's three
  # precompiled catalog rollups — lemma_rollup (attestations per lemma ×
  # language × century × basis × grade × source), language_curve
  # (documents + passages per language × century) and language_mix (one
  # row per document: passage-language inventory + adjacent switches).
  # The rig is the vocab/lemma-search one: real catalog rows, the real
  # Indexer building passage_lemmas into an on-disk fulltext file (the
  # builder ATTACHes it), a gold source and a lemma_tier: silver source.
  class LemmaRollupTest < Minitest::Test
    include StoreTestDB
    include BuilderWriteLaw

    TABLES = %i[lemma_rollup language_curve language_mix lemma_denominators].freeze

    def setup
      @dir = Dir.mktmpdir("nabu-rollup")
      @fulltext_path = File.join(@dir, "fulltext.sqlite3")
      @catalog = store_test_db
      @gold = source("proiel")
      @silver = source("silvery")
    end

    def teardown
      @catalog.disconnect
      FileUtils.rm_rf(@dir)
    end

    # -- rig -----------------------------------------------------------------

    def source(slug)
      Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: "open")
    end

    def document(source, urn, language: "lat", withdrawn: false)
      Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: language,
                                   content_sha256: "x", revision: 1, withdrawn: withdrawn)
    end

    def passage(doc, sequence, lemmas: [], language: "lat", withdrawn: false)
      tokens = lemmas.map { |lemma| { "lemma" => lemma, "form" => lemma } }
      Nabu::Store::Passage.create(
        document_id: doc.id, urn: "#{doc.urn}:#{sequence}", sequence: sequence, language: language,
        text: lemmas.join(" "), text_normalized: lemmas.join(" "),
        annotations_json: JSON.generate({ "tokens" => tokens }),
        content_sha_raw: "x", revision: 1, withdrawn: withdrawn
      )
    end

    def date(doc, not_before, not_after, date_class: nil)
      @catalog[:document_axes].insert(document_id: doc.id, not_before: not_before, not_after: not_after,
                                      date_class: date_class, axis_source: "test")
    end

    def index!
      fulltext = Nabu::Store.connect_fulltext(@fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: fulltext,
                                    lemma_tiers: { "silvery" => "silver" })
    ensure
      fulltext&.disconnect
    end

    def build!(path = @fulltext_path)
      Nabu::Store::LemmaRollup.rebuild!(catalog: @catalog, fulltext_path: path)
    end

    # A small dated corpus: a gold Latin text of 300–30 BCE (midpoint 165
    # BCE → 2nd c. BCE), a gold composition-dated text of 101–200 CE, an
    # undated gold text, a silver inscription of 1 BCE–1 CE straddling the
    # era boundary, and a bilingual document interleaving lat and grc.
    def seed
      @bce = document(@gold, "urn:t:bce")
      date(@bce, -300, -30)
      passage(@bce, 1, lemmas: %w[hostis et])
      passage(@bce, 2, lemmas: %w[hostis])
      @ce = document(@gold, "urn:t:ce")
      date(@ce, 101, 200, date_class: "composition")
      passage(@ce, 1, lemmas: %w[hostis])
      @undated = document(@gold, "urn:t:undated")
      passage(@undated, 1, lemmas: %w[hostis])
      @stone = document(@silver, "urn:s:stone")
      date(@stone, -1, 1)
      passage(@stone, 1, lemmas: %w[hostis])
      @mixed = document(@gold, "urn:t:mixed")
      passage(@mixed, 1, lemmas: %w[et], language: "lat")
      passage(@mixed, 2, lemmas: %w[καί], language: "grc")
      passage(@mixed, 3, lemmas: %w[et], language: "lat")
      passage(@mixed, 4, lemmas: %w[καί], language: "grc")
      passage(@mixed, 5, language: "grc", withdrawn: true) # invisible: never counted
      index!
    end

    def rollup_rows(lemma)
      @catalog[:lemma_rollup].where(lemma: lemma).order(:grade, :century, :source_id).all
    end

    # -- migration shape -------------------------------------------------------

    def test_migration_mints_the_three_rollup_tables_with_their_natural_keys
      assert_equal %i[lemma language century basis grade source_id occurrences documents
                      occurrences_once documents_once stage tokens layer_source_id],
                   @catalog.schema(:lemma_rollup).map(&:first)
      assert_equal %i[language century basis stage grade source_id attestations attestations_once tokens
                      layer_source_id],
                   @catalog.schema(:lemma_denominators).map(&:first)
      assert_equal %i[language century basis source_id documents passages],
                   @catalog.schema(:language_curve).map(&:first)
      assert_equal %i[document_id source_id urn languages language_count switches],
                   @catalog.schema(:language_mix).map(&:first)
      key = @catalog.indexes(:lemma_rollup).fetch(:lemma_rollup_key)
      assert key[:unique]
      assert_equal %i[lemma language century basis stage grade source_id layer_source_id], key[:columns]
      assert(@catalog.indexes(:language_mix).values.any? do |index|
        index[:columns] == [:document_id] && index[:unique]
      end)
    end

    # -- century midpoint math --------------------------------------------------

    def test_document_dates_bucket_the_envelope_midpoint_in_signed_centuries
      cases = {
        [-300, -30] => -2,   # midpoint 165 BCE
        [-101, -101] => -2,  # a point year: 101 BCE
        [-100, -1] => -1,    # midpoint 50/51 BCE
        [-1, 1] => -1,       # straddles the missing year 0 → 1 BCE
        [-100, 100] => -1,   # astronomical midpoint 0 = 1 BCE
        [1, 100] => 1,
        [101, 200] => 2,
        [100, 101] => 1,     # floor of 100.5 → 100 CE
        [nil, -450] => -5,   # open lower end: the other bound
        [1201, nil] => 13    # open upper end
      }
      docs = cases.keys.each_with_index.to_h do |(low, high), index|
        doc = document(@gold, "urn:m:#{index}")
        date(doc, low, high)
        [doc.id, [low, high]]
      end
      dated = Nabu::Store::LemmaRollup.document_dates(@catalog).as_hash(:document_id, :century)
      docs.each do |id, bounds|
        assert_equal cases.fetch(bounds), dated.fetch(id), "envelope #{bounds.inspect}"
      end
    end

    def test_midpoint_centuries_agree_with_the_timeline_model
      # The SQL arithmetic against Nabu::Timeline's own century index of the
      # historical midpoint, over a sweep across the era boundary.
      bounds = [-801, -650, -201, -200, -199, -101, -100, -99, -2, -1, 1, 2, 99, 100, 101, 199, 1999]
      pairs = bounds.product(bounds).select { |low, high| low <= high }
      ids = pairs.each_with_index.to_h do |(low, high), index|
        doc = document(@gold, "urn:sweep:#{index}")
        date(doc, low, high)
        [doc.id, [low, high]]
      end
      dated = Nabu::Store::LemmaRollup.document_dates(@catalog).as_hash(:document_id, :century)
      ids.each do |id, (low, high)|
        astro = ->(year) { year.negative? ? year + 1 : year }
        mid = (astro.call(low) + astro.call(high)).div(2) # Ruby floors
        historical = mid <= 0 ? mid - 1 : mid
        assert_equal Nabu::Timeline.century_index(historical), dated.fetch(id), "#{low}..#{high}"
      end
    end

    def test_basis_is_the_date_class_and_place_only_rows_stay_undated
      composed = document(@gold, "urn:b:composed")
      date(composed, 101, 200, date_class: "composition")
      artifact = document(@gold, "urn:b:artifact")
      date(artifact, 101, 200)
      placed = document(@gold, "urn:b:placed")
      date(placed, nil, nil) # a place-only axis row carries no date
      dated = Nabu::Store::LemmaRollup.document_dates(@catalog).as_hash(:document_id, :basis)
      assert_equal "composition", dated.fetch(composed.id)
      assert_equal "artifact", dated.fetch(artifact.id)
      refute dated.key?(placed.id), "a place-only document is undated, never bucketed"
    end

    # A print edition's year never widens the envelope of a text another
    # upstream row dates: the Aeneid buckets in the 1st century BCE by its
    # composition, not at a midpoint between 70 BCE and its 1881 print. An
    # edition year alone still dates its document, under its own basis.
    def test_an_edition_year_joins_the_envelope_only_when_nothing_else_dates_the_text
      aeneid = document(@gold, "urn:e:aeneid")
      date(aeneid, -70, -19, date_class: "composition")
      date(aeneid, 1881, 1881, date_class: "edition")
      print = document(@gold, "urn:e:print")
      date(print, 1881, 1881, date_class: "edition")
      rows = Nabu::Store::LemmaRollup.document_dates(@catalog).as_hash(:document_id, %i[century basis])
      assert_equal [-1, "composition"], rows.fetch(aeneid.id)
      assert_equal [19, "edition"], rows.fetch(print.id)
    end

    # P122-1: a silver estimate dates only what no upstream row dates, under
    # its own basis — it never widens or relabels an upstream envelope.
    def test_silver_estimates_fill_only_the_upstream_gap_under_their_own_basis
      estimate = lambda do |doc, low, high|
        @catalog[:document_axes].insert(document_id: doc.id, not_before: low, not_after: high,
                                        date_class: Nabu::Store::SilverDates::DATE_CLASS,
                                        axis_source: Nabu::Store::SilverDates::AXIS_SOURCE)
      end
      upstream = document(@gold, "urn:s:upstream")
      date(upstream, 101, 200)
      estimate.call(upstream, -900, -800)
      gap = document(@gold, "urn:s:gap")
      estimate.call(gap, -300, -201)
      placed = document(@gold, "urn:s:placed")
      date(placed, nil, nil)
      estimate.call(placed, 501, 600)

      rows = Nabu::Store::LemmaRollup.document_dates(@catalog).as_hash(:document_id, %i[century basis])
      assert_equal [2, "artifact"], rows.fetch(upstream.id), "the upstream envelope stands untouched"
      assert_equal [-3, "silver"], rows.fetch(gap.id)
      assert_equal [6, "silver"], rows.fetch(placed.id), "a place-only upstream row dates nothing"
    end

    # -- lemma_rollup ------------------------------------------------------------

    def test_lemma_rollup_separates_gold_and_silver_with_centuries_and_the_undated_row
      seed
      summary = build!
      assert_operator summary.lemma_rows, :>, 0
      rows = rollup_rows("hostis")
      gold = rows.select { |row| row[:grade] == "gold" }
      silver = rows.select { |row| row[:grade] == "silver" }

      assert_equal(Set[nil, -2, 2], gold.to_set { |row| row[:century] })
      bce = gold.find { |row| row[:century] == -2 }
      assert_equal 2, bce[:occurrences], "two passages of the BCE text attest hostis"
      assert_equal 1, bce[:documents]
      assert_equal "artifact", bce[:basis]
      assert_equal "composition", gold.find { |row| row[:century] == 2 }[:basis]
      undated = gold.find { |row| row[:century].nil? }
      assert_nil undated[:basis], "the undated row carries no basis"
      assert_equal 1, undated[:documents]

      assert_equal 1, silver.size, "the lemma_tier: silver source rides as its own grade"
      assert_equal [-1, @silver.id, "lat"], silver.first.values_at(:century, :source_id, :language)
    end

    def test_lemma_rollup_keys_by_passage_language_in_a_mixed_document
      seed
      build!
      kai = Nabu::Normalize.search_form("καί", language: "grc")
      assert_equal ["grc"], rollup_rows(kai).map { |row| row[:language] }.uniq
      assert_equal(2, rollup_rows(kai).sum { |row| row[:occurrences] })
    end

    # The same-sentence link rides at the head of the wholesale build: a
    # gold sentence ud holds as a copy of proiel's (config precedence; the
    # copy carries the PROIEL sentence id, as ud's PROIEL conversions do)
    # keeps its every-copy occurrences/documents — the per-source view —
    # and drops out of the *_once columns library-wide figures read.
    def test_the_once_columns_leave_out_copies_the_same_sentence_link_discounts
      ud = source("ud")
      sentence = %w[hostis urbem cepit et incendit]
      passage(document(@gold, "urn:nabu:proiel:caes-gal"), 1, lemmas: sentence)
      passage(document(ud, "urn:nabu:ud:greek-proiel:grc_proiel-ud-train"), 1, lemmas: sentence)
      passage(document(ud, "urn:u:own"), 1, lemmas: %w[urbem])
      index!
      summary = build!
      assert_equal 1, summary.links.discounted_sentences

      urbs = ->(source) { @catalog[:lemma_rollup].where(lemma: "urbem", source_id: source.id).first }
      assert_equal [1, 1, 1, 1], urbs.call(@gold).values_at(:occurrences, :documents, :occurrences_once,
                                                            :documents_once)
      assert_equal [2, 2, 1, 1], urbs.call(ud).values_at(:occurrences, :documents, :occurrences_once,
                                                         :documents_once),
                   "the copy stays in the every-copy counts, leaves the count-once ones"
      cepit = @catalog[:lemma_rollup].where(lemma: "cepit", source_id: ud.id).first
      assert_equal [1, 0, 0], cepit.values_at(:occurrences, :occurrences_once, :documents_once)

      @catalog[:lemma_rollup].where(source_id: ud.id).delete
      wholesale = @catalog[:lemma_rollup].order(*@catalog[:lemma_rollup].columns).all
      Nabu::Store::LemmaRollup.refresh_source!(catalog: @catalog, fulltext_path: @fulltext_path, slug: "ud")
      assert_operator @catalog[:lemma_rollup].count, :>, wholesale.size
      assert_equal [2, 1], urbs.call(ud).values_at(:occurrences, :occurrences_once),
                   "a per-source refresh reads the standing links"
    end

    # A catalog not yet migrated to 057 (a builder pass over an older live
    # catalog) keeps the old rollup shape instead of failing.
    def test_a_catalog_before_the_same_sentence_link_keeps_the_old_rollup_shape
      seed
      @catalog.drop_table(:same_sentence_links)
      @catalog.alter_table(:lemma_rollup) do
        drop_column :occurrences_once
        drop_column :documents_once
      end
      summary = build!
      assert_operator summary.lemma_rows, :>, 0
      assert_equal 0, summary.links.linked_sentences
    end

    def test_rebuild_is_idempotent
      seed
      build!
      first = TABLES.to_h { |table| [table, @catalog[table].order(*@catalog[table].columns).all] }
      build!
      TABLES.each do |table|
        assert_equal first.fetch(table), @catalog[table].order(*@catalog[table].columns).all, table.to_s
      end
    end

    # Each stage is announced as it begins (a ticker can then say which
    # long statement it is waiting on).
    def test_a_wholesale_build_announces_each_stage_as_it_begins
      seed
      stages = []
      Nabu::Store::LemmaRollup.rebuild!(catalog: @catalog, fulltext_path: @fulltext_path,
                                        progress: ->(stage) { stages << stage })
      assert_equal ["same-sentence links", "document dates", "language mix", "date curve", "lemma rollup",
                    "lemma denominators"], stages.grep_v(/\Alemma rollup: /)
    end

    # -- the wholesale lemma rollup in pieces ------------------------------------

    # seed, plus a third source of several documents (so a piece can cut
    # inside a source) and a copy held in two sources (so the count-once
    # columns differ from the every-copy ones).
    def seed_pieces
      seed
      many = source("manifold")
      4.times do |index|
        doc = document(many, "urn:m:doc#{index}")
        date(doc, 100 * index, (100 * index) + 50)
        passage(doc, 1, lemmas: %w[hostis urbem et])
        passage(doc, 2, lemmas: %W[urbem lemma#{index}])
      end
      sentence = %w[hostis urbem cepit et incendit]
      passage(document(@gold, "urn:nabu:proiel:caes-gal"), 1, lemmas: sentence)
      passage(document(source("ud"), "urn:nabu:ud:greek-proiel:grc_proiel-ud-train"), 1, lemmas: sentence)
      index!
    end

    def sorted(table) = @catalog[table].order(*@catalog[table].columns).all

    def with_pieces(rows:, passages:)
      Nabu::Store::LemmaRollup.piece_rows = rows
      Nabu::Store::LemmaRollup.piece_passages = passages
      yield
    ensure
      Nabu::Store::LemmaRollup.piece_rows = nil
      Nabu::Store::LemmaRollup.piece_passages = nil
    end

    # The rows the one INSERT-SELECT over the whole library wrote before the
    # build was cut into pieces — the reference every cut must reproduce.
    def one_statement_rows
      rollup = Nabu::Store::LemmaRollup
      @catalog.synchronize do
        rollup.send(:with_dates, @catalog) do
          @catalog.run(Sequel.lit("ATTACH DATABASE ? AS #{rollup::FULLTEXT_ALIAS}", @fulltext_path))
          begin
            columns = rollup.send(:lemma_columns, @catalog)
            @catalog.from(rollup.send(:lemma_dataset, @catalog, nil))
                    .select(*columns).all.map { |row| columns.map { |column| row[column] } }.sort_by(&:inspect)
          ensure
            @catalog.run("DETACH DATABASE #{rollup::FULLTEXT_ALIAS}")
          end
        end
      end
    end

    def rollup_tuples
      columns = Nabu::Store::LemmaRollup.send(:lemma_columns, @catalog)
      @catalog[:lemma_rollup].all.map { |row| columns.map { |column| row[column] } }.sort_by(&:inspect)
    end

    # Cut into one piece per document, into pieces of several whole
    # sources, or left whole: the same rows as the one statement, count-once
    # and tokens columns included.
    def test_every_cut_of_the_lemma_rollup_writes_the_one_statements_rows
      seed_pieces
      build! # the same-sentence links the count-once columns read
      reference = one_statement_rows
      refute_empty reference
      assert(reference.any? { |row| row[8] != row[10] }, "the fixture carries a discounted copy")
      [[1, 1], [1_000, 1_000], [1_000_000, 1_000_000]].each do |rows, passages|
        with_pieces(rows: rows, passages: passages) { build! }
        assert_equal reference, rollup_tuples, "pieces of at most #{rows} rows / #{passages} passages"
      end
    end

    # Each piece prints one line: which piece of how many, what it read,
    # the lemma rows read so far against the estimate, the time elapsed.
    def test_each_piece_of_the_lemma_rollup_prints_a_progress_line
      seed_pieces
      lines = []
      with_pieces(rows: 1, passages: 1) do
        Nabu::Store::LemmaRollup.rebuild!(catalog: @catalog, fulltext_path: @fulltext_path,
                                          progress: ->(line) { lines << line })
      end
      pieces = lines.grep(/\Alemma rollup: piece /)
      assert_operator pieces.size, :>=, 7, lines.inspect
      assert_match(%r{\Alemma rollup: piece 1/#{pieces.size} · proiel \(documents \d+–\d+, part 1 of \d+\) · },
                   pieces.first)
      assert_match(/· [\d,]+ lemma rows read of ~[\d,]+ · \d+s elapsed\z/, pieces.last)
      assert_includes lines, "lemma rollup: swapping the new rows in"
      read = pieces.last[/· ([\d,]+) lemma rows read/, 1].delete(",").to_i
      assert_equal @catalog[:lemma_rollup].sum(:occurrences), read
    end

    # A stop between pieces (a TERM is delivered when a statement returns)
    # leaves the table exactly as the last build wrote it; the working
    # tables go with the stop and the index file is detached.
    def test_a_stop_between_pieces_leaves_the_old_rollup_in_place
      seed_pieces
      build!
      before = sorted(:lemma_rollup)
      passage(document(@silver, "urn:s:late"), 1, lemmas: %w[novum])
      index!
      seen = 0
      stop = lambda do |line|
        seen += 1 if line.start_with?("lemma rollup: piece ")
        raise SignalException, "TERM" if seen == 3
      end
      with_pieces(rows: 1, passages: 1) do
        assert_raises(SignalException) do
          Nabu::Store::LemmaRollup.rebuild!(catalog: @catalog, fulltext_path: @fulltext_path, progress: stop)
        end
      end
      assert_equal before, sorted(:lemma_rollup)
      temp = @catalog.fetch("SELECT name FROM sqlite_temp_master WHERE type = 'table'").map(:name)
      assert_empty temp
      assert_equal ["main"], @catalog.fetch("PRAGMA database_list").map(:name) - ["temp"]
    end

    # A source written while the pieces are read (its aggregates row moved:
    # a sync's load or index refresh) is read again inside the swap's write
    # window, so the swap never writes rows older than the source's own
    # refresh.
    def test_a_source_written_during_the_pieces_is_read_again_at_the_swap
      seed_pieces
      @catalog[:source_aggregates].insert(source_id: @silver.id, documents_count: 1, passages_count: 1,
                                          updated_at: Time.utc(2027, 1, 1))
      written = false
      write = lambda do |line|
        next if written || !line.start_with?("lemma rollup: piece ")

        written = true
        passage(document(@silver, "urn:s:late"), 1, lemmas: %w[tectum])
        index!
        @catalog[:source_aggregates].where(source_id: @silver.id)
                                    .update(documents_count: 2, passages_count: 2, updated_at: Time.utc(2027, 1, 2))
      end
      lines = []
      with_pieces(rows: 1_000, passages: 1_000) do
        Nabu::Store::LemmaRollup.rebuild!(catalog: @catalog, fulltext_path: @fulltext_path,
                                          progress: ->(line) { lines << line.tap { write.call(line) } })
      end
      assert_equal 1, @catalog[:lemma_rollup].where(lemma: "tectum", source_id: @silver.id).count
      assert_includes lines, "lemma rollup: 1 source written during the build read again (silvery)"
      assert_equal one_statement_rows, rollup_tuples
    end

    def test_the_input_size_is_the_lemma_index_row_count
      seed
      rows = Nabu::Store.connect_fulltext(@fulltext_path).then do |fulltext|
        fulltext[:passage_lemmas].count.tap { fulltext.disconnect }
      end
      assert_equal rows, Nabu::Store::LemmaRollup.input_rows(@catalog, @fulltext_path)
      assert_nil Nabu::Store::LemmaRollup.input_rows(@catalog, File.join(@dir, "absent.sqlite3"))
    end

    def test_refresh_source_matches_the_wholesale_build
      seed
      build!
      wholesale = TABLES.to_h { |table| [table, @catalog[table].order(*@catalog[table].columns).all] }
      @catalog[:lemma_rollup].where(source_id: @gold.id).delete
      @catalog[:language_mix].where(source_id: @gold.id).delete
      @catalog[:lemma_denominators].where(source_id: @gold.id).delete
      Nabu::Store::LemmaRollup.refresh_source!(catalog: @catalog, fulltext_path: @fulltext_path, slug: "proiel")
      TABLES.each do |table|
        assert_equal wholesale.fetch(table), @catalog[table].order(*@catalog[table].columns).all, table.to_s
      end
    end

    # The v1 lemma shape is retired: the per-source rollup refuses a pre-v2
    # lemma table with the rebuild hint instead of joining by urn.
    def test_refresh_source_over_a_v1_lemma_table_refuses_with_the_rebuild_hint
      seed
      build!
      fulltext = Nabu::Store.connect_fulltext(@fulltext_path)
      LegacyLemmaTable.widen!(fulltext, @catalog)
      fulltext.disconnect

      error = assert_raises(Nabu::Store::Indexer::LegacyLemmaShape) do
        Nabu::Store::LemmaRollup.refresh_source!(catalog: @catalog, fulltext_path: @fulltext_path, slug: "proiel")
      end
      assert_match(/predates the v2 lemma shape.*full rebuild/, error.message)
    end

    def test_no_fulltext_file_leaves_the_lemma_rollup_empty_and_builds_the_rest
      seed
      summary = build!(File.join(@dir, "absent.sqlite3"))
      assert_equal 0, summary.lemma_rows
      assert @catalog[:lemma_rollup].empty?
      assert_operator summary.mix_rows, :>, 0
      assert_operator summary.curve_rows, :>, 0
    end

    # -- stage + denominators (relative frequency) ---------------------------------

    def lect(doc, value)
      @catalog[:document_facets].insert(document_id: doc.id, facet: "lect", value: value, raw: "test")
    end

    # The stage is the anchor:stage head of the document's lect resolution
    # (the variety tail dropped), carried only by attestations in the
    # document's own language; a document with no staged resolution, and
    # a Greek passage inside a staged Latin document, stay unstaged.
    def test_lemma_rollup_carries_the_documents_lect_stage
      seed
      lect(@bce, "lat:cla/ecc")
      lect(@mixed, "lat:late")
      lect(@ce, "lat/ecc")
      build!
      hostis = rollup_rows("hostis").select { |row| row[:grade] == "gold" }
      assert_equal "lat:cla", hostis.find { |row| row[:century] == -2 }[:stage]
      assert_nil hostis.find { |row| row[:century] == 2 }[:stage], "a variety without a stage is unstaged"
      assert_equal(["lat:late"], rollup_rows("et").select { |row| row[:century].nil? }.map { |row| row[:stage] })
      kai = Nabu::Normalize.search_form("καί", language: "grc")
      assert_equal [nil], rollup_rows(kai).map { |row| row[:stage] }.uniq,
                   "a Greek passage never takes the Latin document's stage"
    end

    # The denominators: every lemma attestation of a (language, century,
    # basis, stage, grade, source) cell, summed — the rollup's own
    # occurrences, so a rate divides like by like.
    def test_denominators_sum_every_lemma_attestation_of_the_cell
      seed
      lect(@bce, "lat:cla")
      summary = build!
      assert_operator summary.denominator_rows, :>, 0
      cell = ->(**key) { @catalog[:lemma_denominators].where(**key).all }
      bce = cell.call(language: "lat", century: -2, grade: "gold")
      assert_equal 1, bce.size
      assert_equal [3, 3, "lat:cla", "artifact", @gold.id],
                   bce.first.values_at(:attestations, :attestations_once, :stage, :basis, :source_id),
                   "hostis twice + et once in the BCE text"
      undated = cell.call(language: "lat", century: nil, grade: "gold").sum { |row| row[:attestations] }
      assert_equal 3, undated, "the undated text's hostis + the mixed document's two et"
      assert_equal([2], cell.call(language: "grc").map { |row| row[:attestations] })
      rollup = @catalog[:lemma_rollup]
      @catalog[:lemma_denominators].each do |row|
        key = row.slice(:language, :century, :basis, :stage, :grade, :source_id)
        assert_equal rollup.where(key).sum(:occurrences), row[:attestations], key.inspect
      end
    end

    # A lemma layer (Store::LemmaLayers): a non-commercial source's row laid
    # on an open passage gets a rollup cell of its own, keyed by the layer
    # (migration 069) — never merged into the passage source's cell, whose
    # licence it does not share. source_id stays the passage's source.
    def test_a_layer_row_rolls_up_into_its_own_cell_keyed_by_the_layer
      layer = Nabu::Store::Source.create(slug: "layer", name: "Layer", adapter_class: "TestAdapter",
                                         license_class: "nc")
      doc = document(@gold, "urn:t:layered")
      own = passage(doc, 1, lemmas: %w[hostis])
      index!
      fulltext = Nabu::Store.connect_fulltext(@fulltext_path)
      Nabu::Store::LemmaLayers.insert_rows!(fulltext, [
                                              { lemma_folded: "hostis", lemma_raw: "hostis", passage_id: own.id,
                                                language: "lat", surface_forms: "hostem", tier: "silver",
                                                tokens: 1, layer_source_id: layer.id }
                                            ])
      fulltext.disconnect
      build!
      cells = @catalog[:lemma_rollup].where(lemma: "hostis").order(:grade).all
      assert_equal([["gold", @gold.id, nil], ["silver", @gold.id, layer.id]],
                   cells.map { |row| row.values_at(:grade, :source_id, :layer_source_id) })
      denominators = @catalog[:lemma_denominators].where(source_id: @gold.id).order(:grade).all
      assert_equal([nil, layer.id], denominators.map { |row| row[:layer_source_id] })
    end

    # The running words: a lemma repeated inside a passage counts every
    # token (tokens) while occurrences stays one per passage; the
    # denominators sum the tokens of every lemma, so the rate per million
    # words divides tokens by tokens.
    def test_tokens_count_every_occurrence_and_sum_into_the_denominators
      doc = document(@gold, "urn:k:nt", language: "grc")
      date(doc, 50, 90, date_class: "composition")
      passage(doc, 1, lemmas: %w[καί λέγω καί καί], language: "grc")
      passage(doc, 2, lemmas: %w[καί ὁ .], language: "grc")
      index!
      build!
      kai = Nabu::Normalize.search_form("καί", language: "grc")
      row = rollup_rows(kai).first
      assert_equal [2, 4], row.values_at(:occurrences, :tokens), "two passages, four tokens"
      cell = @catalog[:lemma_denominators].where(language: "grc", century: 1, grade: "gold").first
      assert_equal 5, cell[:attestations], "distinct lemmas per passage, punctuation included"
      assert_equal 6, cell[:tokens], "running words: every lettered token, the full stop left out"
    end

    # A lemma index built before the token count leaves tokens NULL — the
    # rollup never passes a partial sum off as the running words.
    def test_tokens_stay_null_over_a_lemma_index_without_the_column
      seed
      fulltext = Nabu::Store.connect_fulltext(@fulltext_path)
      fulltext.alter_table(:passage_lemmas) { drop_column :tokens }
      fulltext.disconnect
      build!
      assert_equal [nil], @catalog[:lemma_rollup].distinct.select_map(:tokens)
      assert_equal [nil], @catalog[:lemma_denominators].distinct.select_map(:tokens)
      assert_operator @catalog[:lemma_denominators].sum(:attestations), :>, 0
    end

    def test_a_cell_with_any_token_less_row_reads_null
      seed
      fulltext = Nabu::Store.connect_fulltext(@fulltext_path)
      hostis_bce = @catalog[:passages].where(urn: "urn:t:bce:2").get(:id)
      fulltext[:passage_lemmas].where(passage_id: hostis_bce).update(tokens: nil)
      fulltext.disconnect
      build!
      bce = rollup_rows("hostis").find { |row| row[:century] == -2 }
      assert_nil bce[:tokens], "one of the cell's two passages has no count"
      et = rollup_rows("et").find { |row| row[:century] == -2 }
      assert_equal 1, et[:tokens]
      cell = @catalog[:lemma_denominators].where(language: "lat", century: -2, grade: "gold").first
      assert_nil cell[:tokens]
    end

    # -- language_mix + language_curve --------------------------------------------

    def test_language_mix_counts_the_inventory_and_adjacent_switches
      seed
      build!
      mixed = @catalog[:language_mix].where(document_id: @mixed.id).first
      assert_equal "grc,lat", mixed[:languages], "sorted, comma-joined"
      assert_equal 2, mixed[:language_count]
      assert_equal 3, mixed[:switches], "lat→grc→lat→grc; the withdrawn passage never counts"
      mono = @catalog[:language_mix].where(document_id: @bce.id).first
      assert_equal ["lat", 1, 0], mono.values_at(:languages, :language_count, :switches)
      assert_equal 5, @catalog[:language_mix].count, "one row per live document"
    end

    def test_language_curve_counts_documents_and_passages_per_century
      seed
      build!
      lat = @catalog[:language_curve].where(language: "lat", source_id: @gold.id)
      assert_equal({ documents: 1, passages: 2 }, lat.where(century: -2).select(:documents, :passages).first)
      undated = lat.where(century: nil).select(:documents, :passages).first
      assert_equal({ documents: 2, passages: 3 }, undated, "the undated text + the mixed doc's lat passages")
      grc = @catalog[:language_curve].where(language: "grc").all
      assert_equal([[nil, 1, 2]], grc.map { |row| row.values_at(:century, :documents, :passages) })
    end

    def builder_law_catalog
      seed
      index!
      @catalog
    end

    def builder_law_build!(db) = Nabu::Store::LemmaRollup.rebuild!(catalog: db, fulltext_path: @fulltext_path)

    def builder_law_starve!(_db) = FileUtils.rm_f(@fulltext_path)

    def builder_law_rows(db) = db[:lemma_rollup]
  end
end
