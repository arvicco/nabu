# frozen_string_literal: true

require "test_helper"

module Store
  # Store::RunFindings: a sync's per-document findings beside its ledger
  # row — bounded per kind with an honest tally, replaced (never doubled)
  # when a run's kind is written again. In-memory ledger throughout.
  class RunFindingsTest < Minitest::Test
    include StoreTestDB

    RF = Nabu::Store::RunFindings

    def setup
      @ledger = ledger_test_db
    end

    def list(*triples, cap: RF::CAP)
      collector = RF::Collector.new(cap: cap)
      triples.each { |kind, subject, detail| collector.add(kind, subject, detail) }
      collector.list
    end

    def test_the_ledger_carries_the_findings_table
      assert @ledger.table_exists?(:run_findings)
      assert_operator @ledger[:schema_info].get(:version), :>=, 18
    end

    def test_a_run_records_and_reads_back_its_findings
      findings = list(["quarantined", "urn:x:a", "duplicate passage id TK1092"],
                      ["withdrawn", "urn:x:b", "upstream-gone"])
      RF.record!(@ledger, run_id: 7, findings: findings)

      back = RF.for_run(@ledger, 7)
      assert_equal findings.items, back.items
      assert_empty back.omitted
      assert RF.for_run(@ledger, 8).empty?
    end

    def test_writing_a_run_again_replaces_never_doubles
      findings = list(["quarantined", "urn:x:a", "bad"])
      RF.record!(@ledger, run_id: 7, findings: findings)
      RF.record!(@ledger, run_id: 7, findings: findings)
      assert_equal 1, @ledger[:run_findings].count

      RF.record!(@ledger, run_id: 7, findings: list(["held", "index slice", "whole-index shadow held"]))
      assert_equal %w[held quarantined], RF.for_run(@ledger, 7).kinds.sort,
                   "a kind written later joins the run's other kinds"
    end

    def test_the_cap_keeps_the_first_and_counts_the_rest
      collector = RF::Collector.new(cap: 3)
      5.times { |i| collector.add("withdrawn", "urn:x:#{i}", "upstream-gone") }
      findings = collector.list
      assert_equal 3, findings.of("withdrawn").size
      assert_equal({ "withdrawn" => 2 }, findings.omitted)
      assert_equal 5, findings.count("withdrawn")

      RF.record!(@ledger, run_id: 1, findings: findings)
      back = RF.for_run(@ledger, 1)
      assert_equal 5, back.count("withdrawn")
      assert_includes RF.lines(back), "      … and 2 more"
    end

    def test_a_long_detail_is_cut_sanely
      findings = list(["quarantined", "urn:x:a", "x" * 5000])
      detail = findings.items.first.detail
      assert_equal RF::DETAIL_MAX, detail.length
      assert detail.end_with?("…")
      assert_equal "one line", RF.truncate("one\n  line")
    end

    def test_lines_put_failures_first
      findings = list(["withdrawn", "urn:x:b", "upstream-gone"],
                      ["quarantined", "urn:x:a", "bad xml"])
      lines = RF.lines(findings, indent: "  ")
      assert_equal ["  quarantined 1:", "    urn:x:a — bad xml", "  withdrawn 1:", "    urn:x:b — upstream-gone"],
                   lines
    end

    def test_two_lists_merge_within_the_cap
      a = list(["withdrawn", "urn:x:1", nil])
      b = list(["withdrawn", "urn:x:2", nil], %w[quarantined f e])
      merged = a + b
      assert_equal 2, merged.count("withdrawn")
      assert_equal 1, merged.count("quarantined")
    end

    def test_a_ledger_without_the_table_records_nothing
      db = Nabu::Store.connect("sqlite::memory:")
      RF.record!(db, run_id: 1, findings: list(%w[quarantined f e]))
      assert RF.for_run(db, 1).empty?
    ensure
      db&.disconnect
    end

    # -- the run recorder writes a sync's load findings beside its row -------

    def test_record_load_writes_the_load_reports_findings_beside_the_row
      findings = list(["quarantined", "urn:x:a", "bad"], ["withdrawn", "urn:x:b", "upstream-gone"])
      report = Nabu::Store::LoadReport.new(added: 0, updated: 0, skipped: 0, withdrawn: 1, errored: 1,
                                           findings: findings)
      run = Nabu::Store::RunRecorder.record(source_slug: "test_adapter") { report }
      assert_equal findings.items, RF.for_run(@ledger, run.id).items
    end

    # A rebuild replay re-reads the whole source: what it set aside is
    # named beside its own row, as a sync's is (`nabu changelog` prints it).
    def test_a_rebuild_replay_records_its_findings_beside_its_row
      findings = list(["quarantined", "urn:x:a", "bad"])
      report = Nabu::Store::LoadReport.new(added: 0, updated: 0, skipped: 0, withdrawn: 0, errored: 1,
                                           findings: findings)
      run = Nabu::Store::RunRecorder.record(source_slug: "test_adapter", kind: "rebuild") { report }
      assert_equal findings.items, RF.for_run(@ledger, run.id).items
    end
  end
end
