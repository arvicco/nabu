# frozen_string_literal: true

require "test_helper"
require "nabu/ops/library_state"
require "logger"
require "stringio"

module Nabu
  module Ops
    # The library state identifier: a cheap digest over what each source's
    # rows were derived from (ingest identity, derivation stamp) and the
    # content-changing syncs since its stamp — recorded in the ledger
    # whenever it changes, with the date it was first seen.
    class LibraryStateTest < Minitest::Test
      include StoreTestDB

      def setup
        @catalog = store_test_db
        @ledger = ledger_test_db
        add_source("alpha", identity: "git:aaa")
        add_source("beta", identity: "sha256:bbb")
        stamp("alpha", fingerprint: "fp-alpha", at: Time.utc(2026, 12, 1, 10))
      end

      def add_source(slug, identity:)
        @catalog[:sources].insert(slug: slug, name: slug.capitalize, adapter_class: "TestAdapter",
                                  license_class: "open", last_ingest_identity: identity)
      end

      def stamp(slug, fingerprint:, at:)
        @catalog[:derivation_stamps].where(slug: slug).delete
        @catalog[:derivation_stamps].insert(slug: slug, fingerprint: fingerprint, canonical_identity: "x",
                                            parser_digest: "p", fold_digest: "f", migration_level: 1,
                                            config_json: "{}", stamped_at: at)
      end

      def sync_run(slug, finished:, added: 0, updated: 0, withdrawn: 0, status: "succeeded", kind: "sync")
        @ledger[:runs].insert(source_slug: slug, kind: kind, started_at: finished - 60, finished_at: finished,
                              added: added, updated: updated, withdrawn_count: withdrawn, status: status)
      end

      def compute = LibraryState.compute(catalog: @catalog, ledger: @ledger)

      def test_the_id_is_a_short_stable_hex_digest
        first = compute
        assert_match(/\A[0-9a-f]{16}\z/, first)
        assert_equal first, compute, "same inputs, same id"
      end

      def test_a_new_ingest_identity_or_stamp_changes_the_id
        before = compute
        @catalog[:sources].where(slug: "beta").update(last_ingest_identity: "sha256:ccc")
        after_ingest = compute
        refute_equal before, after_ingest

        stamp("alpha", fingerprint: "fp-alpha-2", at: Time.utc(2026, 12, 2))
        refute_equal after_ingest, compute
      end

      def test_a_content_changing_sync_after_the_stamp_changes_the_id
        before = compute
        sync_run("alpha", finished: Time.utc(2026, 12, 3), updated: 4)
        refute_equal before, compute
      end

      def test_runs_that_changed_nothing_failed_preceded_the_stamp_or_were_replays_do_not_count
        before = compute
        sync_run("alpha", finished: Time.utc(2026, 12, 3)) # no-op sync
        sync_run("alpha", finished: Time.utc(2026, 12, 3), added: 2, status: "failed")
        sync_run("alpha", finished: Time.utc(2026, 11, 30), added: 9) # absorbed by the stamp
        sync_run("alpha", finished: Time.utc(2026, 12, 3), added: 9, kind: "rebuild")
        assert_equal before, compute
      end

      def test_an_unstamped_source_counts_every_content_changing_sync
        before = compute
        sync_run("beta", finished: Time.utc(2020, 1, 1), added: 1)
        refute_equal before, compute
      end

      def test_compute_never_reads_passages_or_documents
        log = StringIO.new
        @catalog.loggers << Logger.new(log)
        compute
        refute_match(/passages|documents/, log.string)
      ensure
        @catalog.loggers.clear
      end

      def test_record_writes_only_when_the_state_changes_and_keeps_the_first_seen_date
        first = LibraryState.record!(catalog: @catalog, ledger: @ledger, trigger: "rebuild",
                                     at: Time.utc(2026, 12, 4, 23, 59))
        again = LibraryState.record!(catalog: @catalog, ledger: @ledger, trigger: "sync alpha",
                                     at: Time.utc(2026, 12, 6))
        assert_equal 1, @ledger[:library_states].count
        assert_equal first, again
        assert_equal Date.new(2026, 12, 4), again.since

        sync_run("alpha", finished: Time.utc(2026, 12, 7), withdrawn: 1)
        moved = LibraryState.record!(catalog: @catalog, ledger: @ledger, trigger: "sync alpha",
                                     at: Time.utc(2026, 12, 7))
        assert_equal 2, @ledger[:library_states].count
        refute_equal first.id, moved.id
        assert_equal "sync alpha", @ledger[:library_states].order(:id).last[:trigger]
      end

      def test_current_names_the_live_state_and_its_recorded_date
        LibraryState.record!(catalog: @catalog, ledger: @ledger, trigger: "rebuild", at: Time.utc(2026, 12, 4))
        state = LibraryState.current(catalog: @catalog, ledger: @ledger)
        assert_equal compute, state.id
        assert_equal Date.new(2026, 12, 4), state.since
        assert_equal "#{state.id} (2026-12-04)", state.label
      end

      def test_current_of_an_unrecorded_state_has_no_date
        state = LibraryState.current(catalog: @catalog, ledger: @ledger)
        assert_equal compute, state.id
        assert_nil state.since
        assert_equal "#{state.id} (not yet recorded)", state.label
      end

      def test_a_ledger_without_the_states_table_degrades_without_raising
        @ledger.drop_table(:library_states)
        state = LibraryState.current(catalog: @catalog, ledger: @ledger)
        assert_nil state.since
        assert_nil LibraryState.record!(catalog: @catalog, ledger: @ledger, trigger: "rebuild")
      end

      def test_no_catalog_means_no_state
        assert_nil LibraryState.current(catalog: nil, ledger: @ledger)
      end
    end
  end
end
