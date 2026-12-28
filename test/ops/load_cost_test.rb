# frozen_string_literal: true

require "test_helper"

# Nabu::Ops::LoadCost — a load's price fitted from the source's own loads,
# the documents read and the documents written apart (ledger migration
# 019). A load that writes many documents is not priced as one that writes
# few over the same held count.
module Ops
  class LoadCostTest < Minitest::Test
    LoadCost = Nabu::Ops::LoadCost

    def setup
      @ledger = Nabu::Store::Ledger.connect("sqlite::memory:")
      Nabu::Store::Ledger.migrate!(@ledger)
    end

    def teardown
      @ledger.disconnect
    end

    def record(read, written, seconds, slug: "oracc")
      Nabu::Store::StageTimings.record!(@ledger, kind: "sync", scope: slug, stage: "load", seconds: seconds,
                                                 rows: read, written: written)
    end

    def test_the_fit_prices_documents_read_and_written_apart
      record(100_000, 0, 100.0)    # 1 ms a document read
      record(100_000, 20_000, 160) # + 3 ms a document written
      record(120_000, 40_000, 240)

      fit = LoadCost.fit(@ledger, slug: "oracc")
      assert_in_delta 0.001, fit.per_read, 1e-9
      assert_in_delta 0.003, fit.per_written, 1e-9
      assert_equal 3, fit.loads
      assert_in_delta 130.0, fit.seconds(read: 100_000, written: 10_000), 1e-6
      assert_match(/fitted over the last 3 loads: 1\.00 ms a document read \+ 3\.00 ms a document written/,
                   fit.describe)
    end

    def test_one_load_or_one_mix_fits_nothing
      record(100_000, 10_000, 100.0)
      assert_nil LoadCost.fit(@ledger, slug: "oracc"), "one load cannot fix two rates"
      record(200_000, 20_000, 200.0)
      assert_nil LoadCost.fit(@ledger, slug: "oracc"), "the same mix twice cannot tell them apart"
    end

    def test_a_rate_driven_below_zero_is_dropped_and_the_other_refitted
      record(1_000, 0, 10.0)
      record(1_000, 1_000, 5.0) # writing more took less: noise, never a negative cost
      fit = LoadCost.fit(@ledger, slug: "oracc")
      assert_equal 0.0, fit.per_written
      assert_in_delta 0.0075, fit.per_read, 1e-9
    end

    def test_rows_without_a_written_count_and_other_sources_are_not_read
      record(100_000, nil, 100.0)
      record(50_000, nil, 30.0)
      record(100_000, 0, 100.0, slug: "other")
      assert_nil LoadCost.fit(@ledger, slug: "oracc")
      assert_nil LoadCost.fit(nil, slug: "oracc")
    end
  end
end
