# frozen_string_literal: true

require "json"
require "test_helper"

# The assistant's search reads the index tier on every lane, as the command
# line does (architecture §5, "Index tiers"): count (core + print = all),
# lemma, near, scan and the concordance take `tier`, default core, and the
# record names the tier read.
class McpTierLanesTest < Minitest::Test
  include StoreTestDB
  include TierLibrary

  def setup
    @catalog = tier_library_seed(store_test_db)
    @fulltext = Nabu::Store.connect_fulltext("sqlite:/")
    Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, alignments: nil)
    Nabu::Store::TierRuns.rebuild!(catalog: @catalog)
    @tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, registry: tier_registry)
  end

  def teardown
    @fulltext.disconnect
  end

  def call(tool, args) = JSON.parse(@tools.call(tool, args).dig(:content, 0, :text))

  def test_count_per_tier_and_all_is_their_sum
    counts = [nil, "print", "all"].map do |tier|
      call("nabu_search", { "query" => "arma", "count" => true, "tier" => tier }.compact)
    end
    assert_equal([3, 3, 6], counts.map { |page| page["count"] })
    assert_equal(%w[core print all], counts.map { |page| page["tier"] })
    assert_match(/searched the core library/, counts.first["note"])
    assert_equal({ "core" => 3, "print" => 3 }, counts.last["parts"])
    assert_match(/of them in the core 3, in the print tier 3/, counts.last["note"])
    lemma = [nil, "print", "all"].map do |tier|
      call("nabu_search", { "lemma" => "arma", "count" => true, "tier" => tier }.compact)["count"]
    end
    assert_equal lemma[0] + lemma[1], lemma[2]
  end

  def test_lemma_near_and_scan_read_the_tier
    page = call("nabu_search", { "lemma" => "virumque", "tier" => "print" })
    assert_equal(["urn:nabu:books:d:1"], page["matches"].map { |hit| hit["urn"] })
    assert_equal "print", page["tier"]
    assert_match(/the core tier also has matches/, page["note"])
    near = call("nabu_search", { "query" => "arma", "near" => "virumque" })
    assert_equal(["urn:nabu:poems:d:1"], near["matches"].map { |hit| hit["urn"] })
    scan = call("nabu_search", { "query" => "arma", "scan" => true, "lang" => "lat", "tier" => "print" })
    assert_equal(%w[urn:nabu:books:d:1 urn:nabu:books:d:2 urn:nabu:books:d:3], scan["matches"].map { _1["urn"] })
  end

  def test_the_concordance_reads_the_tier
    core = call("nabu_concord", { "query" => "arma" })
    all = call("nabu_concord", { "query" => "arma", "tier" => "all" })
    assert_equal 3, core["rows"].size
    assert_equal 6, all["rows"].size
    assert_equal "core", core["tier"]
  end
end
