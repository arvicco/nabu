# frozen_string_literal: true

require "test_helper"
require "nabu/ops/fulltext_narration"

module Ops
  # Nabu::Ops::FulltextNarration — the full rebuild's fulltext stage, told
  # source by source. The passage pass reads the catalogue's documents in id
  # order (one block per source after a fresh rebuild) and ticks only a
  # running count; the merge governor opens a stage per relief labelled
  # with the engine's segment detail. The 2026-12-21 log printed sixty such
  # lines naming nothing a reader can use; the narration maps the running
  # count onto the source blocks and relabels the governor's stages.
  class FulltextNarrationTest < Minitest::Test
    N = Nabu::Ops::FulltextNarration
    Run = N::Run

    # Excerpt of the 2026-12-21 full rebuild's run log (Ops::RunLog): the
    # stage labels as the indexer and the governor wrote them then (the
    # governor's lines have since been renamed by lane: governor_label).
    LOG_EXCERPT = <<~LOG
      2026-12-21 18:10:34Z  stage fulltext index — ~4h07m (last run 4h07m)
      2026-12-21 18:10:37Z  done  fulltext index in 3s, 50000 docs
      2026-12-21 18:10:37Z  stage fts governor: passages_fts — level 0 at 9 segments, consolidating — no estimate
      2026-12-21 18:11:37Z        fts governor: passages_fts — level 0 at 9 segments, consolidating: 1896000 docs
      2026-12-21 18:11:44Z  done  fts governor: passages_fts — level 0 at 9 segments, consolidating in 1m07s, 2050000 docs
      2026-12-21 18:18:17Z  stage fts governor: passages_fts — level 0 at 13 segments, consolidating — no estimate
      2026-12-21 20:44:58Z  stage silver lemmas: shelf present, NOT projected (owner-ruled 2026-08-29) — nabu lemma-enrich <lang> --index-only applies it — no estimate
      2026-12-21 20:49:35Z  stage cjk bigram lane: rebuilding over 23 flagged sources — no estimate
      2026-12-21 21:25:11Z  stage fts governor: passages_cjk — level 0 at 9 segments, consolidating — no estimate
    LOG

    # The stage labels of the excerpt, in order ("stage <label> — <eta>").
    def labels = LOG_EXCERPT.lines.filter_map { |line| line[/Z  stage (.+) — (?:no estimate|~.+)$/, 1] }

    # The governor's relief line as the indexer writes it now.
    def governor(table, **) = Nabu::Store::Indexer.governor_label(table.to_sym, **)

    def source_line(slug, from) = "fulltext index — passages of #{slug}, from passage #{from}"

    RUNS = [Run.new(slug: "aed", passages: 3_000), Run.new(slug: "tlhdig", passages: 5_000),
            Run.new(slug: "tiny", passages: 10), Run.new(slug: "wellcome", passages: 2_000)].freeze

    def setup
      @events = []
      @downstream = Nabu::ProgressReporter.new(
        on_stage: ->(label, eta) { @events << [:stage, label, eta] },
        on_load_tick: ->(processed, errored) { @events << [:tick, processed, errored] },
        on_note: ->(line) { @events << [:note, line] }
      )
    end

    def narrated(runs: -> { RUNS }, verbose: false) = N.wrap(@downstream, runs: runs, verbose: verbose)

    def stages = @events.select { |event| event.first == :stage }.map { |event| event[1] }

    def test_the_excerpt_carries_the_labels_the_narration_reads
      assert_equal "fulltext index", labels.first
      assert_equal "fulltext index — merging index segments", governor("passages_fts")
      assert_equal "cjk bigram lane — merging index segments", governor("passages_cjk")
    end

    def test_every_passage_tick_names_its_source_and_position
      progress = narrated
      progress.stage("source stats")
      progress.stage("fulltext index", eta: :the_index_eta)
      progress.load_tick(2_000, 0)

      assert_equal ["source stats", "fulltext index — 10,010 passages from 4 sources, source by source",
                    "fulltext index — source 1 of 4: aed, 3,000 passages (library rows 1–3,000 of 10,010)"],
                   stages
      assert_equal [:stage, "fulltext index — 10,010 passages from 4 sources, source by source", :the_index_eta],
                   @events[1], "the stage's own estimate rides the opening line"
      assert_equal [:tick, 2_000, 0], @events.last, "the tick counts the source's own rows"

      progress.load_tick(4_000, 0)
      assert_equal [:tick, 3_000, 0], @events[-3], "the finished source closes on its full count"
      assert_equal "fulltext index — source 2 of 4: tlhdig, 5,000 passages (library rows 3,001–8,000 of 10,010)",
                   stages.last
      assert_equal [:tick, 1_000, 0], @events.last
    end

    def test_a_governor_relief_inside_the_passage_pass_names_where_it_stands_and_resumes
      progress = narrated
      progress.stage("fulltext index")
      progress.load_tick(4_000, 0)
      progress.stage(governor("passages_fts"))

      assert_equal "fulltext index — merging index segments after passage 4,000 of 10,010 (in source 2 of 4: " \
                   "tlhdig)", stages.last
      refute_match(/level 0|segments,/, stages.last, "the engine's segment detail stays out of the line")

      progress.load_tick(6_000, 0)
      assert_equal "fulltext index — source 2 of 4: tlhdig, 5,000 passages (library rows 3,001–8,000 of 10,010) " \
                   "— resumed after the merge", stages.last
      assert_equal [:tick, 3_000, 0], @events.last
    end

    # The 2026-12-21 replay: a merge inside aed, and the next tick already
    # past it — aed re-opens to close on its full count (the merge's own
    # line keeps no count), then the next source opens.
    def test_a_merge_followed_by_a_tick_past_the_source_closes_the_source_not_the_merge
      progress = narrated
      progress.stage("fulltext index")
      progress.load_tick(2_000, 0)
      progress.stage(governor("passages_fts"))
      progress.load_tick(4_000, 0)

      tail = @events.last(4)
      assert_equal [:stage, "fulltext index — source 1 of 4: aed, 3,000 passages (library rows 1–3,000 of 10,010) " \
                            "— resumed after the merge", nil], tail[0]
      assert_equal [:tick, 3_000, 0], tail[1]
      assert_equal [:stage, "fulltext index — source 2 of 4: tlhdig, 5,000 passages (library rows 3,001–8,000 of " \
                            "10,010)", nil], tail[2]
      assert_equal [:tick, 1_000, 0], tail[3]
      assert_match(/merging index segments/, @events[-5][1], "the merge stage itself took no count")
    end

    def test_verbose_keeps_the_merge_detail_in_brackets
      progress = narrated(verbose: true)
      progress.stage("fulltext index")
      progress.load_tick(2_000, 0)
      progress.stage(governor("passages_fts", detail: "level 0 at 9 segments"))

      assert_equal "fulltext index — merging index segments after passage 2,000 of 10,010 (in source 1 of 4: aed) " \
                   "[level 0 at 9 segments]", stages.last
    end

    def test_the_indexers_source_lines_open_each_source_at_its_position
      progress = narrated
      progress.stage("fulltext index")
      progress.stage(source_line("aed", "1"))
      progress.load_tick(2_000, 0)
      progress.stage(source_line("tlhdig", "3,001"))
      progress.load_tick(4_000, 0)

      assert_equal ["fulltext index — source 1 of 4: aed, 3,000 passages (library rows 1–3,000 of 10,010)",
                    "fulltext index — source 2 of 4: tlhdig, 5,000 passages (library rows 3,001–8,000 of 10,010)"],
                   stages.last(2)
      ticks = @events.select { |event| event.first == :tick }.map { |event| event[1] }
      assert_equal [2_000, 3_000, 1_000], ticks, "aed closes on its full count; tlhdig counts from its named row"
    end

    def test_the_named_source_resumes_after_a_merge
      progress = narrated
      progress.stage("fulltext index")
      progress.stage(source_line("tlhdig", "3,001"))
      progress.stage(governor("passages_fts"))
      progress.load_tick(5_000, 0)

      assert_match(/— resumed after the merge\z/, stages.last)
      assert_equal [:tick, 2_000, 0], @events.last
    end

    def test_a_source_the_statistics_lack_prints_the_indexers_own_line
      progress = narrated
      progress.stage("fulltext index")
      progress.stage(source_line("newcomer", "1"))

      assert_equal source_line("newcomer", "1"), stages.last
    end

    def test_without_positions_the_indexers_source_lines_still_name_each_source
      progress = narrated(runs: -> { [] })
      progress.stage("fulltext index")
      progress.stage(source_line("aed", "1"))
      progress.load_tick(2_000, 0)

      assert_equal source_line("aed", "1"), stages.last
      assert_equal [:tick, 2_000, 0], @events.last
    end

    def test_sources_passed_within_one_batch_each_get_their_line
      progress = narrated
      progress.stage("fulltext index")
      progress.load_tick(4_000, 0)
      progress.load_tick(10_000, 0)

      assert_equal ["fulltext index — source 3 of 4: tiny, 10 passages (library rows 8,001–8,010 of 10,010)",
                    "fulltext index — source 4 of 4: wellcome, 2,000 passages (library rows 8,011–10,010 of " \
                    "10,010)"],
                   stages.last(2)
      ticks = @events.select { |event| event.first == :tick }.map { |event| event[1] }
      assert_equal [3_000, 1_000, 5_000, 10, 1_990], ticks,
                   "every passed source closes on its full count; the open one counts its rows so far"
    end

    def test_the_next_named_stage_ends_the_passage_pass_and_lane_reliefs_are_named_by_lane
      progress = narrated
      progress.stage("fulltext index")
      progress.load_tick(2_000, 0)
      silver, cjk = labels.values_at(3, 4)
      assert_match(/\Asilver lemmas: /, silver)
      assert_match(/\Acjk bigram lane: /, cjk)
      progress.stage(silver)
      progress.stage(cjk)
      progress.load_tick(1_515_020, 0)
      progress.stage(governor("passages_cjk"))
      progress.stage(governor("passages_cjk", chunk: 25))

      assert_equal [silver, cjk, "cjk bigram lane — merging index segments",
                    "cjk bigram lane — merging index segments, chunk 25"], stages.last(4)
      assert_includes @events, [:tick, 1_515_020, 0], "outside the passage pass a tick passes through untouched"
    end

    def test_unreadable_positions_say_so_and_pass_the_ticks_through
      progress = narrated(runs: -> { raise Sequel::DatabaseError, "no such table: source_stats" })
      progress.stage("fulltext index")
      progress.load_tick(2_000, 0)

      assert_equal ["fulltext index — source positions unreadable (no such table: source_stats); counting " \
                    "passages"], stages
      assert_equal [:tick, 2_000, 0], @events.last
    end

    def test_a_count_past_the_expected_total_abandons_the_positions_loudly
      progress = narrated
      progress.stage("fulltext index")
      progress.load_tick(10_011, 0)

      assert_equal "fulltext index — passages past the 10,010 the source statistics hold; source positions " \
                   "abandoned, counting passages", stages.last
      assert_equal [:tick, 10_011, 0], @events.last
    end

    def test_explain_and_notes_reach_the_downstream_untouched
      explained = []
      downstream = @downstream.with(on_explain: ->(label) { explained << label })
      progress = N.wrap(downstream, runs: -> { RUNS })
      progress.stage(governor("passages_fts"))
      progress.note("a note")

      assert_equal [governor("passages_fts")], explained, "the stage guide resolves the original label"
      assert_includes @events, [:note, "a note"]
    end

    # -- the positions, read from the catalogue ------------------------------

    include StoreTestDB

    def test_the_runs_follow_the_documents_scan_order_with_live_passage_counts
      db = store_test_db
      second = Nabu::Store::Source.create(slug: "second", name: "s", adapter_class: "X", license_class: "nc")
      first = Nabu::Store::Source.create(slug: "first", name: "f", adapter_class: "X", license_class: "nc")
      empty = Nabu::Store::Source.create(slug: "empty", name: "e", adapter_class: "X", license_class: "nc")
      load_docs(db, first, "f", 2)
      load_docs(db, second, "s", 3)
      load_docs(db, empty, "e", 0)
      Nabu::Store::SourceStats.derive!(db, note: "test")

      assert_equal [Run.new(slug: "first", passages: 2), Run.new(slug: "second", passages: 3)], N.runs(db)
    end

    def load_docs(db, source, prefix, passages)
      doc = Nabu::Document.new(urn: "u:#{prefix}", title: prefix, language: "grc", canonical_path: "#{prefix}.xml",
                               metadata: {})
      passages.times do |i|
        doc << Nabu::Passage.new(urn: "u:#{prefix}:#{i}", sequence: i, language: "grc", text: "w #{i}",
                                 text_normalized: "w #{i}")
      end
      Nabu::Store::Loader.new(db: db, source: source).load([doc])
    end
  end
end
