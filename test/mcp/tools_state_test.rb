# frozen_string_literal: true

require "test_helper"

module MCP
  # Every tool result carries the library state in its envelope: the
  # result's _meta names the state id and the date it was first recorded,
  # so an answer quoted from the MCP surface can be cited like `nabu cite`.
  class ToolsStateTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @catalog[:sources].insert(slug: "perseus", name: "Perseus", adapter_class: "TestAdapter",
                                license_class: "open", enabled: true, last_ingest_identity: "git:abc")
      @ledger = ledger_test_db
    end

    def teardown
      @fulltext.disconnect
    end

    def tools(ledger:)
      Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, ledger: ledger)
    end

    def test_the_result_envelope_names_the_recorded_state
      state = Nabu::Ops::LibraryState.record!(catalog: @catalog, ledger: @ledger, trigger: "rebuild",
                                              at: Time.utc(2026, 12, 2, 9))
      result = tools(ledger: @ledger).call("nabu_status", {})
      assert_equal({ "id" => state.id, "recorded" => "2026-12-02" }, result.dig(:_meta, "nabu/library_state"))
      refute result[:isError]
    end

    def test_an_unrecorded_state_is_named_without_a_date
      result = tools(ledger: @ledger).call("nabu_status", {})
      meta = result.dig(:_meta, "nabu/library_state")
      assert_equal Nabu::Ops::LibraryState.compute(catalog: @catalog, ledger: @ledger), meta["id"]
      assert_nil meta["recorded"]
    end

    def test_a_callable_ledger_slot_is_resolved
      result = tools(ledger: -> { @ledger }).call("nabu_status", {})
      refute_nil result.dig(:_meta, "nabu/library_state", "id")
    end

    def test_no_ledger_leaves_the_result_unchanged
      result = tools(ledger: nil).call("nabu_status", {})
      refute result.key?(:_meta), "no ledger configured: the pre-state envelope, byte-identical"
    end
  end
end
