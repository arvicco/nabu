# frozen_string_literal: true

require "test_helper"
require "digest"
require "json"
require "logger"
require "stringio"

module Store
  # The sidecar-diff grain (Indexer.slice_plan +diff:+): a refresh with no
  # usable load delta — the deferred `index refresh`, a load whose delta
  # overflowed its cap — used to rewrite the source's WHOLE slice, so a load
  # that only ADDED documents dooms every row the source already had (the
  # live 2026-12-08 wellcome refresh: 1,130,632 unchanged rows deleted, past
  # the 1M rewrite ceiling, the whole 144M-row index rebuilt as a shadow).
  # With +diff: true+ the refresh diffs the catalog's live (id, sha) set
  # against the row-sha sidecar and works only the rows that moved. Every
  # path is pinned against a from-scratch rebuild of the same catalog.
  class IndexerSidecarDiffTest < Minitest::Test
    include StoreTestDB

    Indexer = Nabu::Store::Indexer

    Spy = Struct.new(:stages) do
      def stage(label, **) = (self.stages ||= []) << label
      def load_tick(*); end
    end

    PROBES = ["λογοσ", "αρετ*", '"λογοσ αρετη"', "μηνιν", "revised", "fresh",
              %(λογοσ AND language : ("0langgrc")), %(λογοσ AND source : ("0srcold"))].freeze

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @ledger = Nabu::Store::Ledger.migrate!(Sequel.sqlite)
    end

    def teardown
      @fulltext.disconnect
      @ledger.disconnect
    end

    # -- fixture --------------------------------------------------------------

    def source(slug)
      Nabu::Store::Source.first(slug: slug) ||
        Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: "open")
    end

    def document(slug, name = "main")
      urn = "urn:d:#{slug}:#{name}"
      Nabu::Store::Document.first(urn: urn) ||
        Nabu::Store::Document.create(source_id: source(slug).id, urn: urn, title: "t", language: "grc",
                                     content_sha256: "x", revision: 1, withdrawn: false)
    end

    def text_for(seq)
      words = (["λογοσ"] * ((seq % 3) + 1)) + (["αρετη"] * (seq % 2)) + %w[μῆνιν θεα][0, seq % 3] + ["w#{seq}"]
      words.join(" ")
    end

    # Every third passage carries lemma annotations, so the lemma table,
    # the lemma census and the reflex stats are part of the comparison.
    def annotations_for(seq)
      return "{}" unless (seq % 3).zero?

      JSON.generate("tokens" => [{ "lemma" => "λόγος", "form" => "λογοσ" },
                                 { "lemma" => "w#{seq % 7}", "form" => "w" }])
    end

    def seed(slug, rows, from: 0, doc: "main")
      document = document(slug, doc)
      @catalog[:passages].multi_insert((from...(from + rows)).map do |seq|
        urn = "#{document.urn}:#{seq}"
        text = text_for(seq)
        { document_id: document.id, urn: urn, sequence: seq, language: seq.even? ? "grc" : "lat", text: text,
          text_normalized: text, content_sha_raw: Digest::SHA256.hexdigest("#{urn}|#{text}"), revision: 1,
          withdrawn: false, annotations_json: annotations_for(seq) }
      end)
    end

    # Revise the first +count+ passages of +slug+ (new text, new sha) and
    # withdraw the next +withdraw+.
    def revise(slug, count, withdraw: 0)
      ids = @catalog[:passages].where(document_id: document(slug).id).order(:id).select_map(:id)
      ids.first(count).each do |id|
        text = "revised #{id} λογοσ"
        @catalog[:passages].where(id: id).update(text_normalized: text, text: text,
                                                 content_sha_raw: Digest::SHA256.hexdigest(text))
      end
      @catalog[:passages].where(id: ids[count, withdraw]).update(withdrawn: true) if withdraw.positive?
    end

    def rebuild!(fulltext = @fulltext) = Indexer.rebuild!(catalog: @catalog, fulltext: fulltext)

    def refresh!(slug, **)
      Indexer.refresh_source!(catalog: @catalog, fulltext: @fulltext, slug: slug, ledger: @ledger, **)
    end

    def indexed_corpus
      seed("old", 40)
      seed("other", 12)
      rebuild!
    end

    def path_lines(spy) = spy.stages.grep(/\Afts write path:/)

    def stage_rows(stage) = @ledger[Nabu::Store::StageTimings::TABLE].where(stage: stage).all

    def sql_log
      io = StringIO.new
      logger = Logger.new(io)
      @fulltext.loggers << logger
      yield
      io.string
    ensure
      @fulltext.loggers.delete(logger)
    end

    # -- the oracle: content-identical to a from-scratch build -----------------

    def probe(fulltext, query)
      fulltext[:passages_fts].where(Sequel.lit("passages_fts MATCH ?", query))
                             .select(Sequel.lit("rowid").as(:rowid), Sequel.lit("bm25(passages_fts)").as(:score))
                             .order(Sequel.lit("rank"), Sequel.lit("rowid")).all
                             .map { |row| [row[:rowid], row[:score].round(9)] }
    end

    def rowids(fulltext) = fulltext[:passages_fts].select_map(Sequel.lit("rowid")).sort

    def table_rows(db, table)
      db[table].all.map { |row| row.sort_by { |key, _| key } }.sort_by(&:inspect)
    end

    COMPARED = %i[passage_lemmas lemma_frequencies fts_row_shas char_postings passage_chars
                  reflex_root_stats].freeze

    # +postings_stale+: the run revised rows of a mixed-script source (or
    # found landed unrecorded rows), whose OLD char-postings contribution
    # the delta grain cannot recover — the documented contract is the stale
    # flag, never a silent wrong count; the maintenance rail's recompute
    # then converges. Every other run must leave the postings exact.
    def assert_identical_to_a_fresh_build(postings_stale: false)
      stale = Nabu::Store::StaleAggregates.stale?(@fulltext, aggregate: "char_postings", scope: "old")
      assert_equal postings_stale, stale, "char_postings stale flag"
      Indexer.recompute_char_postings!(catalog: @catalog, fulltext: @fulltext, slug: "old") if stale
      fresh = Nabu::Store.connect_fulltext("sqlite::memory:")
      rebuild!(fresh)
      assert_equal rowids(fresh), rowids(@fulltext), "passages_fts holds the identical rowid set"
      PROBES.each do |query|
        assert_equal probe(fresh, query), probe(@fulltext, query),
                     "#{query.inspect} answers as a fresh build does (rows, order, bm25 score)"
      end
      refute_empty probe(@fulltext, "λογοσ"), "the probes are not vacuous"
      COMPARED.each do |table|
        assert_equal table_rows(fresh, table), table_rows(@fulltext, table),
                     "#{table} is row-identical to a from-scratch build"
      end
      @fulltext[:passages_fts].insert(passages_fts: "integrity-check") # raises on a corrupt index
    ensure
      fresh&.disconnect
    end

    # -- (a) an add-only load appends ------------------------------------------

    def test_an_add_only_refresh_past_the_ceiling_appends_and_never_shadows
      indexed_corpus
      seed("old", 10, from: 40)
      spy = Spy.new([])
      log = sql_log { refresh!("old", diff: true, rewrite_ceiling: 5, progress: spy) }

      assert_equal ["fts write path: old — append (10 written, 0 deleted; forecast n/a)"], path_lines(spy),
                   "only the 10 added rows are written; none of the 40 unchanged rows is doomed"
      refute_match(/DELETE FROM `passages_fts`/, log, "an add-only refresh issues no fts delete")
      refute(spy.stages.any? { |line| line.include?("shadow build") }, spy.stages.inspect)
      assert_empty stage_rows("fts_shadow")
      assert_equal([["old", 10]], stage_rows("fts_append").map { |row| [row[:scope], row[:rows]] })
      assert_identical_to_a_fresh_build
    end

    # The root cause, pinned: the whole-slice grain (no delta, no diff)
    # dooms every row the source already had, so the same add-only refresh
    # passes the (lowered) ceiling and rebuilds the whole index.
    def test_the_whole_slice_grain_dooms_every_unchanged_row
      indexed_corpus
      seed("old", 10, from: 40)
      spy = Spy.new([])
      refresh!("old", rewrite_ceiling: 5, progress: spy)

      assert_equal ["fts write path: old — shadow (50 written, 40 deleted; forecast n/a)"], path_lines(spy)
      assert_identical_to_a_fresh_build
    end

    def test_a_minority_revision_rewrites_only_its_own_rows
      indexed_corpus
      revise("old", 3, withdraw: 2)
      seed("old", 4, from: 40)
      spy = Spy.new([])
      refresh!("old", diff: true, rewrite_ceiling: 5, progress: spy)

      assert_equal ["fts write path: old — rewrite (7 written, 5 deleted; forecast rewrite unpriced vs " \
                    "shadow unpriced)"], path_lines(spy),
                   "3 revised + 4 added written; 3 revised + 2 withdrawn doomed — the other 35 untouched"
      assert_identical_to_a_fresh_build(postings_stale: true)
      revised = @catalog[:passages].where(document_id: document("old").id).order(:id).first
      assert_equal [revised[:id]], probe(@fulltext, %("revised #{revised[:id]}")).map(&:first),
                   "the changed passage's new rows are present"
      assert_empty probe(@fulltext, %(w0 AND source : ("0srcold"))), "its old rows are gone"
    end

    def test_a_withdrawn_document_leaves_the_index
      indexed_corpus
      seed("old", 6, from: 100, doc: "second")
      refresh!("old", diff: true)
      gone = document("old", "second")
      gone.update(withdrawn: true)
      ids = @catalog[:passages].where(document_id: gone.id).select_map(:id)
      spy = Spy.new([])
      refresh!("old", diff: true, progress: spy)

      assert_equal ["fts write path: old — rewrite (0 written, 6 deleted; forecast rewrite unpriced vs " \
                    "shadow unpriced)"], path_lines(spy)
      assert_empty @fulltext[:passages_fts].where(rowid: ids).select_map(Sequel.lit("rowid")),
                   "the withdrawn document's rows are gone"
      assert_identical_to_a_fresh_build
    end

    def test_a_second_refresh_changes_nothing
      indexed_corpus
      seed("old", 10, from: 40)
      refresh!("old", diff: true)
      before = COMPARED.to_h { |table| [table, table_rows(@fulltext, table)] }
      count = @fulltext[:passages_fts].count
      spy = Spy.new([])

      assert_equal 50, refresh!("old", diff: true, progress: spy), "the source's live count, as ever"
      assert_equal ["fts write path: old — append (0 written, 0 deleted; forecast n/a)"], path_lines(spy)
      assert_equal count, @fulltext[:passages_fts].count
      COMPARED.each { |table| assert_equal before[table], table_rows(@fulltext, table), "#{table} unchanged" }
      assert_identical_to_a_fresh_build
    end

    # The uncapped diff of a big load reaches the bulk threshold (autocommit
    # batches, the census moved against a whole-source baseline): the
    # content still ends identical.
    def test_the_bulk_shape_diff_ends_identical
      indexed_corpus
      revise("old", 2)
      seed("old", 10, from: 40)
      spy = Spy.new([])
      refresh!("old", diff: true, bulk_threshold: 1, progress: spy)

      assert_includes spy.stages, "index slice: old — bulk mode (12 rows): merges deferred"
      refute Indexer.census_baseline?(@fulltext, "old"), "the bulk run's census baseline cleared at the end"
      assert_identical_to_a_fresh_build(postings_stale: true)
    end

    # A load whose delta passed its cap freed its sets; the diff recovers
    # the grain from the sidecar instead of rewriting the slice.
    def test_an_overflowed_load_delta_takes_the_diff
      indexed_corpus
      seed("old", 10, from: 40)
      delta = Nabu::Store::IndexDelta.new(cap: 3)
      @catalog[:passages].where { sequence >= 40 }.select_map(%i[id urn]).each { |id, urn| delta.upsert(id, urn) }
      assert_predicate delta, :overflowed?
      spy = Spy.new([])
      refresh!("old", delta: delta, diff: true, rewrite_ceiling: 5, progress: spy)

      assert_equal ["fts write path: old — append (10 written, 0 deleted; forecast n/a)"], path_lines(spy)
      assert_identical_to_a_fresh_build
    end

    # Without the source's sidecar rows the diff cannot vouch: the whole
    # slice, exactly as before (never a falsely-free append).
    def test_without_the_sources_sidecar_the_whole_slice_stands
      indexed_corpus
      @fulltext[Indexer::ROW_SHAS_TABLE].where(source_id: source("old").id).delete
      seed("old", 2, from: 40)
      spy = Spy.new([])
      refresh!("old", diff: true, progress: spy)

      assert_match(/\Afts write path: old — rewrite \(42 written, 42 deleted/, path_lines(spy).first.to_s)
      assert_identical_to_a_fresh_build
    end

    # A sidecar that holds only SOME of the source's indexed rows (delta
    # writes onto a slice that predates the sidecar): the unrecorded rows
    # the index still holds are found and deleted before the append, so no
    # rowid is ever indexed twice.
    def test_a_partial_sidecar_never_double_indexes
      indexed_corpus
      recorded = @fulltext[Indexer::ROW_SHAS_TABLE].where(source_id: source("old").id).order(:rowid)
      recorded.where(rowid: recorded.limit(30).select_map(:rowid)).delete
      seed("old", 3, from: 40)
      spy = Spy.new([])
      refresh!("old", diff: true, progress: spy)

      assert_match(/\Afts write path: old — rewrite \(33 written, 30 deleted/, path_lines(spy).first.to_s)
      assert_identical_to_a_fresh_build(postings_stale: true)
    end

    def test_the_wave_diffs_each_member
      indexed_corpus
      seed("old", 10, from: 40)
      seed("other", 3, from: 12)
      spy = Spy.new([])
      Indexer.refresh_sources!(catalog: @catalog, fulltext: @fulltext, slugs: %w[old other], ledger: @ledger,
                               rewrite_ceiling: 5, diff: true, progress: spy)

      assert_equal ["fts write path: old — append (10 written, 0 deleted; forecast n/a)",
                    "fts write path: other — append (3 written, 0 deleted; forecast n/a)"], path_lines(spy)
      assert_empty stage_rows("fts_shadow"), "no wave shadow: nothing summed past the ceiling"
      assert_identical_to_a_fresh_build
    end

    # The refresh preflight forecasts what the run will decide.
    def test_the_forecasts_follow_the_diff
      indexed_corpus
      seed("old", 10, from: 40)

      assert_equal %w[old], Indexer.fts_shadow_forecasts(catalog: @catalog, fulltext: @fulltext, slugs: %w[old],
                                                         rewrite_ceiling: 5).map(&:scope),
                   "the whole-slice grain forecasts the shadow"
      assert_empty Indexer.fts_shadow_forecasts(catalog: @catalog, fulltext: @fulltext, slugs: %w[old],
                                                rewrite_ceiling: 5, diff: true),
                   "the diff grain forecasts none"
      write = Indexer.fts_write_forecasts(catalog: @catalog, fulltext: @fulltext, slugs: %w[old],
                                          rewrite_ceiling: 5, diff: true).fetch("old")
      assert_equal [:append, 10, 0], [write.path, write.written, write.deleted]
    end

    # -- the load's forecast (before the parse: N rows to add) ----------------

    def load_forecast(slug, added_rows, ceiling: 5)
      Indexer.fts_load_forecast(catalog: @catalog, fulltext: @fulltext, slug: slug, added_rows: added_rows,
                                rewrite_ceiling: ceiling)
    end

    def test_a_load_onto_a_diffable_slice_forecasts_an_append_of_what_it_adds
      indexed_corpus
      forecast = load_forecast("old", 4_000)

      assert_equal [:append, 4_000, 0], [forecast.write.path, forecast.write.written, forecast.write.deleted]
      assert_nil forecast.shadow_rows
    end

    # A slice the sidecar cannot answer for takes the whole-slice rewrite:
    # every indexed row doomed — and past the ceiling, the shadow, whose
    # rows (the whole index) the forecast says.
    def test_a_load_onto_an_unrecorded_slice_forecasts_the_whole_slice_and_its_shadow
      indexed_corpus
      @fulltext[Indexer::ROW_SHAS_TABLE].where(source_id: source("old").id).delete
      forecast = load_forecast("old", 4_000)

      assert_equal [:shadow, 4_040, 40], [forecast.write.path, forecast.write.written, forecast.write.deleted],
                   "no diff: every indexed row doomed, past the ceiling"
      assert_equal 12 + 4_040, forecast.shadow_rows, "the whole index after the load: other's 12 + old's 4,040"
    end

    # A PARTIAL record (some of the slice's indexed rows recorded, not
    # all) is no diff grain either: the forecast reads the readiness
    # test's completeness predicate (fts_membership_recorded?), never
    # "any sidecar row".
    def test_a_load_onto_a_partially_recorded_slice_forecasts_the_whole_slice
      indexed_corpus
      old_ids = @catalog[:passages].join(:documents, id: :document_id)
                                   .where(Sequel[:documents][:source_id] => source("old").id)
                                   .select_map(Sequel[:passages][:id])
      @fulltext[Indexer::ROW_SHAS_TABLE].where(rowid: old_ids.first(2)).delete
      forecast = load_forecast("old", 4_000)

      assert_equal [:shadow, 4_040, 40], [forecast.write.path, forecast.write.written, forecast.write.deleted],
                   "38 of 40 indexed rows recorded: not diffable, every indexed row doomed"
    end

    def test_the_whole_slice_shadow_is_forecast_with_its_rows
      indexed_corpus
      forecast = Indexer.fts_load_forecast(catalog: @catalog, fulltext: @fulltext, slug: "old", added_rows: 10,
                                           rewrite_ceiling: 5, diff: false)

      assert_equal [:shadow, 50, 40], [forecast.write.path, forecast.write.written, forecast.write.deleted]
      assert_equal 12 + 50, forecast.shadow_rows, "other's 12 recorded rows + old's 50 after the load"
    end

    # The sync preflight's read (IndexPreflight.whole_slice_forecasts): a
    # dictionary-lane source rewrites its whole slice, so before the fetch
    # the forecast is its whole indexed slice, nothing added — even where
    # the sidecar could diff it.
    def test_the_sync_preflight_forecasts_the_whole_slice_before_the_fetch
      indexed_corpus
      forecasts = Nabu::IndexPreflight.whole_slice_forecasts(catalog: @catalog, fulltext: @fulltext,
                                                             slugs: %w[old], rewrite_ceiling: 5)
      forecast = forecasts.fetch("old")

      assert_equal [:shadow, 40, 40], [forecast.write.path, forecast.write.written, forecast.write.deleted]
      assert_equal 12 + 40, forecast.shadow_rows
    end

    # The preflight's read is quick: no readiness walk (a minute on the
    # live library) — the run checks readiness at its own decision.
    def test_the_sync_preflights_forecast_skips_the_readiness_walk
      indexed_corpus
      walked = false
      original = Indexer.method(:shadow_ready?)
      Indexer.define_singleton_method(:shadow_ready?) do |*args|
        walked = true
        original.call(*args)
      end
      forecast = Nabu::IndexPreflight.whole_slice_forecasts(catalog: @catalog, fulltext: @fulltext,
                                                            slugs: %w[old], rewrite_ceiling: 5).fetch("old")

      assert_equal :shadow, forecast.write.path
      refute walked, "the preflight never walks the index for readiness"
      Indexer.fts_load_forecast(catalog: @catalog, fulltext: @fulltext, slug: "old", added_rows: 0,
                                rewrite_ceiling: 5, diff: false)
      assert walked, "the load's own forecast still checks readiness"
    ensure
      Indexer.singleton_class.send(:remove_method, :shadow_ready?)
      Indexer.define_singleton_method(:shadow_ready?, original)
    end

    def test_a_never_loaded_source_forecasts_an_append
      indexed_corpus

      assert_equal :append, load_forecast("brand-new", 100).write.path
    end

    # A pending (crashed) slice still heals by its own exact diff.
    def test_a_pending_slice_still_heals
      indexed_corpus
      seed("old", 4, from: 40)
      Indexer.mark_slice_pending!(@fulltext, "old", shape: "atomic")
      refresh!("old", diff: true)

      refute Indexer.slice_pending?(@fulltext, "old")
      assert_identical_to_a_fresh_build
    end
  end
end
