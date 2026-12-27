# frozen_string_literal: true

require "test_helper"
require "json"

module Export
  # Store::PassageStrata.quick_state (export/passage_strata_check.rb): the
  # sample draw's check of the prepared strata, the stored date parts
  # standing in while the date rows are unchanged as a whole — always the
  # answer PassageStrata.state gives.
  class PassageStrataCheckTest < Minitest::Test
    include StoreTestDB

    Strata = Nabu::Store::PassageStrata

    def setup
      @catalog = store_test_db
      @alpha = source("alpha")
      @beta = source("beta")
      @lat = document(@alpha, "urn:a:lat", passages: 3)
      @catalog[:document_axes].insert(document_id: @lat.id, axis_source: "test", not_before: -100, not_after: -50)
      @other = document(@beta, "urn:b:lat", passages: 2)
      @catalog[:document_axes].insert(document_id: @other.id, axis_source: "test", not_before: 300, not_after: 320)
      document(@beta, "urn:b:undated", passages: 1)
      Strata.rebuild!(catalog: @catalog)
    end

    def source(slug)
      Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: "open")
    end

    def document(source, urn, passages:)
      doc = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: "lat",
                                         content_sha256: "x", revision: 1, metadata_json: "{}")
      passages.times do |seq|
        Nabu::Store::Passage.create(document_id: doc.id, urn: "#{urn}:#{seq}", sequence: seq, language: "lat",
                                    text: "arma virumque", text_normalized: "x", content_sha_raw: "x", revision: 1)
      end
      doc
    end

    def assert_same_state
      state = Strata.state(@catalog)
      assert_equal state, Strata.quick_state(@catalog)
      state
    end

    def stored_dates
      Strata.send(:stored_dates, @catalog, @catalog[Strata::STAMPS].to_hash(:key, :value))
    end

    def test_a_current_build_reads_ready_with_nothing_stale
      assert_equal [], assert_same_state.stale
      refute_nil stored_dates, "the stored date parts stand in"
    end

    def test_a_moved_date_stales_its_source
      @catalog[:document_axes].where(document_id: @other.id).update(not_before: 400)
      assert_equal ["beta"], assert_same_state.stale.map(&:last)
      assert_nil stored_dates, "a moved date sends the check to every source's rows"
    end

    def test_a_dropped_stamp_and_a_new_source_read_stale
      Strata.source_changed!(@catalog, @alpha.id)
      gamma = source("gamma")
      fresh = document(gamma, "urn:g:lat", passages: 1)
      @catalog[:document_axes].insert(document_id: fresh.id, axis_source: "test", not_before: 10, not_after: 20)
      assert_equal %w[alpha gamma], assert_same_state.stale.map(&:last)
      refute_nil stored_dates, "the unstamped sources are read alone"
    end

    def test_a_dropped_stamp_beside_a_moved_date
      Strata.source_changed!(@catalog, @alpha.id)
      @catalog[:document_axes].where(document_id: @other.id).update(axis_source: "other")
      assert_equal %w[alpha beta], assert_same_state.stale.map(&:last)
    end

    def test_other_code_and_no_build_are_answered_as_before
      @catalog[Strata::STAMPS].where(key: "code").update(value: "other")
      refute assert_same_state.ready
      @catalog[Strata::STAMPS].delete
      refute assert_same_state.ready
    end
  end
end
