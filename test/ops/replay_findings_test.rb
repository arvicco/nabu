# frozen_string_literal: true

require "json"
require "test_helper"
require "nabu/ops/replay_findings"

module Nabu
  module Ops
    # The replay-findings backfill: a rebuild replay recorded before
    # replays kept their findings names what it quarantined again from the
    # catalogue's journal of that same rebuild — only when the journal
    # holds exactly the count the row records.
    class ReplayFindingsTest < Minitest::Test
      T0 = Time.utc(2026, 12, 29, 21, 40, 36)

      def setup
        @ledger = Store.connect("sqlite::memory:")
        Store::Ledger.migrate!(@ledger)
        @catalog = Store.connect("sqlite::memory:")
        Store.migrate!(@catalog)
      end

      def teardown
        @ledger&.disconnect
        @catalog&.disconnect
      end

      def replay(slug, start, errored:, kind: "rebuild")
        @ledger[:runs].insert(source_slug: slug, kind: kind, status: "succeeded", started_at: start,
                              loaded_at: start + 3600, finished_at: start + 7200, added: 10, updated: 0,
                              withdrawn_count: 0, errored: errored)
      end

      def quarantined(urn, at)
        @catalog[:provenance].insert(event: "quarantined", tool: "nabu-loader", tool_version: "x", at: at,
                                     params_json: JSON.generate("ref_id" => urn, "error" => "bad XML in #{urn}"))
      end

      def test_names_the_quarantines_journaled_inside_the_replay
        id = replay("alpha", T0, errored: 2)
        later = replay("beta", T0 + 3700, errored: 1)
        quarantined("urn:a:1", T0 + 10)
        quarantined("urn:a:2", T0 + 20)
        quarantined("urn:b:1", T0 + 3800)

        report = ReplayFindings.new(ledger: @ledger, catalog: @catalog).backfill!
        assert_equal [["alpha", 2], ["beta", 1]], report.recorded
        assert_equal(%w[urn:a:1 urn:a:2], Store::RunFindings.for_run(@ledger, id).of("quarantined").map(&:subject))
        assert_equal "bad XML in urn:a:1", Store::RunFindings.for_run(@ledger, id).items.first.detail
        assert_equal(%w[urn:b:1], Store::RunFindings.for_run(@ledger, later).items.map(&:subject))
      end

      # A count that does not match (an older rebuild whose journal is
      # gone, a window that saw other rows) records nothing.
      def test_records_nothing_where_the_journal_does_not_hold_the_count
        id = replay("alpha", T0, errored: 3)
        quarantined("urn:a:1", T0 + 10)

        report = ReplayFindings.new(ledger: @ledger, catalog: @catalog).backfill!
        assert_empty report.recorded
        assert_equal [["alpha", 3, 1]], report.skipped
        assert_empty Store::RunFindings.for_run(@ledger, id).items
      end

      def test_a_dry_run_writes_nothing_and_a_row_with_findings_or_a_sync_is_left_alone
        id = replay("alpha", T0, errored: 1)
        quarantined("urn:a:1", T0 + 10)
        sync = replay("gamma", T0 + 9000, errored: 1, kind: "sync")
        quarantined("urn:c:1", T0 + 9010)

        dry = ReplayFindings.new(ledger: @ledger, catalog: @catalog).backfill!(dry_run: true)
        assert_equal [["alpha", 1]], dry.recorded
        assert_empty Store::RunFindings.for_run(@ledger, id).items

        ReplayFindings.new(ledger: @ledger, catalog: @catalog).backfill!
        again = ReplayFindings.new(ledger: @ledger, catalog: @catalog).backfill!
        assert_empty again.recorded, "a row that holds its findings is not written twice"
        assert_empty Store::RunFindings.for_run(@ledger, sync).items
      end
    end
  end
end
