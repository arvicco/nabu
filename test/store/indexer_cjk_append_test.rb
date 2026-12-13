# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Store
  # The cjk bigram lane's ARRIVAL append (Indexer.cjk_append_plan /
  # append_cjk_source!): a source flagged `cjk_index: true` AFTER the lane
  # was last built is absent from the lane's built scope, so its Han text
  # answered no substring search until the next whole-lane rebuild. The
  # slice refresh now appends that ONE source's live rows to the standing
  # lane and records its scope row in one transaction — never the
  # whole-lane rebuild, never another source's rows. A source already in
  # scope keeps the rebuild-cadence contract exactly (no lane write).
  class IndexerCjkAppendTest < Minitest::Test
    include StoreTestDB

    Indexer = Nabu::Store::Indexer
    Timings = Nabu::Store::StageTimings

    Spy = Struct.new(:stages, :ticks) do
      def stage(label, **) = (self.stages ||= []) << label
      def load_tick(count, _errored) = (self.ticks ||= []) << count
    end

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @old = source("old")
      @new = source("new")
      @old_doc = document(@old)
      @new_doc = document(@new)
      passage(@old_doc, "urn:old:1", "時乘六龍以御天", 0)
      passage(@new_doc, "urn:new:1", "鄒牟王之創基也", 0)
      passage(@new_doc, "urn:new:2", "ascii only", 1) # runless — no lane row
    end

    def teardown
      @fulltext&.disconnect
    end

    # -- helpers -------------------------------------------------------------

    def source(slug)
      Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: "open")
    end

    def document(src)
      Nabu::Store::Document.create(source_id: src.id, urn: "urn:#{src.slug}", title: "t", language: "lzh",
                                   content_sha256: "x", revision: 1, withdrawn: false)
    end

    def passage(doc, urn, text, sequence)
      Nabu::Store::Passage.create(document_id: doc.id, urn: urn, sequence: sequence, language: "lzh",
                                  text: text, text_normalized: Nabu::Normalize.search_form(text, language: "lzh"),
                                  content_sha_raw: "x", revision: 1, withdrawn: false)
    end

    def passage_id(urn) = @catalog[:passages].where(urn: urn).get(:id)

    # The lane as the last whole build left it: only "old" flagged.
    def build_lane!(fulltext = @fulltext)
      Indexer.rebuild!(catalog: @catalog, fulltext: fulltext, cjk_slugs: %w[old])
    end

    def refresh!(slug: "new", cjk_slugs: %w[old new], fulltext: @fulltext, **)
      Indexer.refresh_source!(catalog: @catalog, fulltext: fulltext, slug: slug, cjk_slugs: cjk_slugs, **)
    end

    def lane_ids(fulltext = @fulltext) = fulltext[Indexer::CJK_TABLE].select_map(Sequel.lit("rowid")).sort

    def scope(fulltext = @fulltext) = fulltext[Indexer::CJK_SCOPE_TABLE].select_map(:slug).sort

    # Any call to the whole-lane rebuild fails the test.
    def forbidding_lane_rebuild
      original = Indexer.method(:rebuild_cjk!)
      Indexer.define_singleton_method(:rebuild_cjk!) { |**| raise "rebuild_cjk! invoked by a slice refresh" }
      yield
    ensure
      Indexer.define_singleton_method(:rebuild_cjk!, original)
    end

    def coverage(cjk_slugs, fulltext = @fulltext)
      Nabu::Store::LaneCoverage.findings(catalog: @catalog, fulltext: fulltext, cjk_slugs: cjk_slugs,
                                         fuzzy_slugs: [])
    end

    # -- the append ------------------------------------------------------------

    def test_a_newly_flagged_source_is_appended_without_the_whole_lane_rebuild
      build_lane!
      # A row the last build never saw: it must stay absent — the append
      # touches the new source's rows only, never re-derives another's.
      passage(@old_doc, "urn:old:2", "飛龍在天", 1)
      old_rows = lane_ids

      forbidding_lane_rebuild { refresh! }

      assert_equal %w[new old], scope, "the new source is recorded in the built scope"
      assert_equal (old_rows + [passage_id("urn:new:1")]).sort, lane_ids,
                   "exactly the new source's runful passage lands; every other lane row is untouched"
      assert_empty coverage(%w[old new]), "every flagged source is built and has rows"
    end

    def test_the_appended_source_answers_a_substring_search
      build_lane!
      search = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
      assert_empty search.run("王之創").map(&:urn), "before: absent from the lane, a mid-run substring misses"

      refresh!

      assert_equal %w[urn:new:1], search.run("王之創").map(&:urn)
      assert_equal %w[urn:old:1], search.run("六龍").map(&:urn), "the old source still answers"
    end

    def test_a_source_already_in_scope_keeps_the_rebuild_cadence
      Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, cjk_slugs: %w[old new])
      passage(@new_doc, "urn:new:3", "飛龍在天", 2)
      before = lane_ids
      spy = Spy.new

      forbidding_lane_rebuild { refresh!(progress: spy) }

      assert_equal before, lane_ids, "no lane write for an in-scope source"
      assert_equal %w[new old], scope
      refute(Array(spy.stages).any? { |label| label.start_with?("cjk bigram lane") }, spy.stages.inspect)
    end

    def test_an_unflagged_source_and_an_absent_lane_are_hands_off
      build_lane!
      refresh!(cjk_slugs: %w[old])
      assert_equal %w[old], scope, "not flagged: nothing appended"

      @fulltext.drop_table(Indexer::CJK_TABLE)
      @fulltext.drop_table(Indexer::CJK_SCOPE_TABLE)
      refresh!
      refute @fulltext.table_exists?(Indexer::CJK_TABLE), "an absent lane is a build's job, never an append's"
    end

    def test_the_incremental_rebuild_can_switch_the_append_off
      build_lane!
      refresh!(cjk_append: false)
      assert_equal %w[old], scope, "the incremental rebuild's own lane refresh owns this case"
    end

    def test_the_append_announces_its_row_count_first_and_is_ledgered
      build_lane!
      ledger = ledger_test_db
      Timings.record!(ledger, kind: "rebuild", scope: "corpus", stage: "cjk", seconds: 100.0, rows: 1_000)
      spy = Spy.new

      refresh!(progress: spy, ledger: ledger)

      line = spy.stages.find { |label| label.start_with?("cjk bigram lane: appending new") }
      refute_nil line, spy.stages.inspect
      assert_includes line, "2 live passages"
      assert_includes line, "no lane rebuild"
      row = Timings.last(ledger, kind: "sync", scope: "new", stage: "cjk_append")
      assert_equal 1, row[:rows], "rows = the lane rows the append landed (the runless passage adds none)"
    end

    def test_the_estimate_scales_the_lane_build_by_the_lanes_own_rows
      build_lane!
      ledger = ledger_test_db
      Timings.record!(ledger, kind: "rebuild", scope: "corpus", stage: "cjk", seconds: 2_200.0,
                              rows: 135_800_000)
      plan = Indexer.cjk_append_plan(@catalog, @fulltext, "new", %w[old new], ledger)

      assert_equal 2, plan.rows
      # The lane holds one row: the denominator is the lane, not the corpus.
      assert_in_delta 4_400.0, plan.seconds, 0.001
      assert_match(/last run .* over 1 rows; scaled for 2/, plan.basis)

      Timings.record!(ledger, kind: "sync", scope: "elsewhere", stage: "cjk_append", seconds: 10.0, rows: 100)
      assert_in_delta 0.2, Indexer.cjk_append_plan(@catalog, @fulltext, "new", %w[old new], ledger).seconds, 0.001,
                      "an earlier append's own rate governs once one is recorded"
    end

    # -- the inline budget: the shadow's hold rule -----------------------------

    def priced_over_budget
      ledger = ledger_test_db
      Timings.record!(ledger, kind: "sync", scope: "elsewhere", stage: "cjk_append", seconds: 3_600.0, rows: 1)
      ledger
    end

    def test_an_over_budget_append_is_held_by_the_gate_before_any_write
      build_lane!
      asked = []
      gate = lambda do |slug:, decision:, rows:|
        asked << [slug, decision.path, rows]
        :hold
      end

      held = assert_raises(Indexer::ShadowHeld) { refresh!(ledger: priced_over_budget, shadow_gate: gate) }

      assert_equal [["new", :cjk_append, 2]], asked
      assert_equal :cjk_append, held.decision.path
      assert_equal %w[old], scope, "nothing appended"
      assert Indexer.slice_pending?(@fulltext, "new"), "the slice is left pending — index refresh heals it"
      finding = coverage(%w[old new]).first
      assert_equal :unbuilt, finding.problem
      assert_includes finding.message, "bin/nabu index refresh new"
    end

    def test_an_allowed_gate_or_no_gate_runs_the_over_budget_append
      build_lane!
      refresh!(ledger: priced_over_budget, shadow_gate: ->(**) { :run })
      assert_equal %w[new old], scope

      fresh = Nabu::Store.connect_fulltext("sqlite::memory:")
      build_lane!(fresh)
      refresh!(fulltext: fresh, ledger: priced_over_budget) # `index refresh`: no gate, runs as decided
      assert_equal %w[new old], scope(fresh)
    ensure
      fresh&.disconnect
    end

    def test_the_append_budget_is_the_inline_budget
      assert_equal Nabu::IndexPreflight::BUDGET_SECONDS, Indexer::CJK_APPEND_BUDGET_SECONDS
    end

    def test_an_under_budget_append_never_asks_the_gate
      build_lane!
      refresh!(shadow_gate: ->(**) { raise "gate consulted under budget" })
      assert_equal %w[new old], scope
    end

    # -- crash consistency on the real lane file -------------------------------

    def test_a_crash_mid_append_leaves_the_source_absent_from_scope_and_rows
      Dir.mktmpdir("nabu-cjk-append") do |dir|
        path = File.join(dir, "fulltext.sqlite3")
        fulltext = Nabu::Store.connect_fulltext(path)
        build_lane!(fulltext)
        before = lane_ids(fulltext)
        original = Indexer.method(:insert_cjk_batches)
        Indexer.define_singleton_method(:insert_cjk_batches) do |ft, rows, **kw|
          original.call(ft, rows, **kw) # the rows land in the transaction…
          raise Nabu::Error, "killed mid-append" # …and the run dies before commit
        end
        begin
          assert_raises(Nabu::Error) { refresh!(fulltext: fulltext) }
        ensure
          Indexer.define_singleton_method(:insert_cjk_batches, original)
        end
        fulltext.disconnect

        reopened = Nabu::Store.connect_fulltext(path)
        assert_equal %w[old], scope(reopened), "the scope row rolled back with the rows"
        assert_equal before, lane_ids(reopened), "no partial rows of the dead append"
        assert_equal [:unbuilt], coverage(%w[old new], reopened).map(&:problem)

        refresh!(fulltext: reopened) # the named command completes it
        assert_equal %w[new old], scope(reopened)
        assert_empty coverage(%w[old new], reopened)
        reopened.disconnect
      end
    end
  end
end
