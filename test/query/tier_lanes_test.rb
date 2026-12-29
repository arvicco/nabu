# frozen_string_literal: true

require "test_helper"

# The index tier on the counting and walking lanes (architecture §5,
# "Index tiers"): with the tier table built, Search#count and #run_scan
# read one tier by rowid ranges — the core across a stretch of print, the
# print tier alone, both under all (core + print = all) — and a passage
# filed after the build is read through the catalogue. Without the table
# they read the whole library and say so.
class TierLanesTest < Minitest::Test
  include StoreTestDB
  include TierLibrary

  def setup
    @catalog = tier_library_seed(store_test_db)
    @fulltext = Nabu::Store.connect_fulltext("sqlite:/")
    index!
  end

  def teardown
    @fulltext.disconnect
  end

  def index! = Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, alignments: nil)

  def searcher(tier)
    Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext).tap do |search|
      search.tier_scope = tier_scope(tier, @catalog)
    end
  end

  def count(tier, query = "arma", **) = searcher(tier).count(query, **)

  def scan(tier, query = "arma", **)
    searcher(tier).run_scan(query, limit: 20, **).map(&:urn)
  end

  def test_the_scope_joins_a_tiers_runs_into_stretches
    Nabu::Store::TierRuns.rebuild!(catalog: @catalog)
    assert_equal [[1, 2, false], [6, 6, false], [7, nil, true]], tier_scope("core", @catalog).segments
    assert_equal [[3, 5, false], [7, nil, true]], tier_scope("print", @catalog).segments
    assert_nil tier_scope("all", @catalog).segments, "all is not bounded"
    tier_library_passage(@catalog, "hymns", "arma tertia")
    Nabu::Store::TierRuns.refresh!(catalog: @catalog)
    assert_equal [[1, 2, false], [6, 7, false], [8, nil, true]], tier_scope("core", @catalog).segments,
                 "consecutive runs of one tier join into one stretch"
  end

  def test_a_scoped_lane_reads_its_sources_in_the_tier
    print = %w[books]
    core = Nabu::Query::TierScope.resolve(tier: "core", print_slugs: print)
    printed = Nabu::Query::TierScope.resolve(tier: "print", print_slugs: print)
    all = Nabu::Query::TierScope.resolve(tier: "all", print_slugs: print)
    assert_nil Nabu::Query::TierScope.scoped_sources(core, print, %w[poems hymns], nil),
               "every source of the lane is core: nothing to narrow"
    assert_equal [], Nabu::Query::TierScope.scoped_sources(printed, print, %w[poems hymns], nil),
                 "no print source in the lane: an empty answer"
    assert_equal %w[books], Nabu::Query::TierScope.scoped_sources(printed, print, %w[poems books], nil)
    assert_equal %w[poems], Nabu::Query::TierScope.scoped_sources(core, print, %w[poems books], nil)
    assert_equal %w[poems], Nabu::Query::TierScope.scoped_sources(core, print, %w[poems books hymns], %w[poems books])
    assert_nil Nabu::Query::TierScope.scoped_sources(all, print, %w[poems books], nil)
    assert_equal %w[books], Nabu::Query::TierScope.scoped_exclusion(core, print, %w[poems books], nil)
    assert_equal [], Nabu::Query::TierScope.scoped_exclusion(core, print, %w[poems books], %w[poems])
    assert_equal [], Nabu::Query::TierScope.scoped_exclusion(printed, print, %w[poems books], nil)
  end

  # The guard on every scoped lane: a core read of a lane whose scope
  # holds a print source leaves the few print sources out (NOT) rather
  # than naming every core source in an OR, which grows with the lane and
  # slowed the annotations lane eighteenfold. Never both, and nothing to
  # read when no source of the lane is in the tier.
  def test_a_scoped_lanes_core_read_leaves_its_print_sources_out
    print = %w[books]
    core = Nabu::Query::TierScope.resolve(tier: "core", print_slugs: print)
    printed = Nabu::Query::TierScope.resolve(tier: "print", print_slugs: print)
    read = ->(scope, slugs, axis = nil) { Nabu::Query::TierScope.scoped_read(scope, print, slugs, axis) }
    assert_equal({ sources: nil, exclude_sources: %w[books] }, read.call(core, %w[poems books hymns]))
    assert_equal({ sources: nil, exclude_sources: [] }, read.call(core, %w[poems hymns]), "all core: as always")
    assert_equal({ sources: %w[books], exclude_sources: [] }, read.call(printed, %w[poems books hymns]),
                 "the print read names its few sources")
    assert_equal({ sources: %w[poems], exclude_sources: [] }, read.call(core, %w[poems books], %w[poems books]),
                 "an --axis already lists its sources")
    assert_equal({ sources: [], exclude_sources: [] }, read.call(core, %w[books]), "no source in the tier")
  end

  def test_count_reads_one_tier_and_all_is_their_sum
    Nabu::Store::TierRuns.rebuild!(catalog: @catalog)
    assert_equal 3, count("core")
    assert_equal 3, count("print")
    assert_equal 6, count("all")
    assert_equal count("core") + count("print"), count("all")
    assert_equal 1, count("core", "virumque")
    assert_equal 2, count("all", "virumque")
    assert_equal count("core", "virumque") + count("print", "virumque"), count("all", "virumque")
  end

  def test_count_under_a_catalogue_filter_keeps_the_tier
    Nabu::Store::TierRuns.rebuild!(catalog: @catalog)
    assert_equal 3, count("core", license: "open")
    assert_equal 3, count("print", license: "open")
    assert_equal 6, count("all", license: "open")
  end

  def test_scan_walks_one_tier_in_corpus_order
    Nabu::Store::TierRuns.rebuild!(catalog: @catalog)
    assert_equal %w[urn:nabu:poems:d:1 urn:nabu:poems:d:2 urn:nabu:hymns:d:1], scan("core", lang: "lat")
    assert_equal %w[urn:nabu:books:d:1 urn:nabu:books:d:2 urn:nabu:books:d:3], scan("print", lang: "lat")
    assert_equal 6, scan("all", lang: "lat").size
  end

  def test_the_browse_reads_one_tier_stretch_by_stretch
    Nabu::Store::TierRuns.rebuild!(catalog: @catalog)
    browse = ->(tier) { searcher(tier).browse(lang: "lat", limit: 20).map(&:urn) }
    assert_equal %w[urn:nabu:poems:d:1 urn:nabu:poems:d:2 urn:nabu:hymns:d:1], browse.call("core")
    assert_equal %w[urn:nabu:books:d:1 urn:nabu:books:d:2 urn:nabu:books:d:3], browse.call("print")
    assert_equal 6, browse.call("all").size
    assert_equal ["urn:nabu:poems:d:1"], searcher("core").browse(lang: "lat", limit: 1).map(&:urn)
  end

  # A searcher that reads every term stretch by stretch (as the live
  # library reads a common one): the same answers as the one filtered read.
  class StretchSearch < Nabu::Query::Search
    FEW_MATCHES = 0
  end

  def test_a_common_term_is_read_stretch_by_stretch_with_the_same_answers
    Nabu::Store::TierRuns.rebuild!(catalog: @catalog)
    tier_library_passage(@catalog, "books", "arma tardiora")
    index!
    %w[core print all].each do |tier|
      stretched = StretchSearch.new(catalog: @catalog, fulltext: @fulltext)
      stretched.tier_scope = tier_scope(tier, @catalog)
      assert_equal count(tier), stretched.count("arma"), tier
      assert_equal scan(tier, lang: "lat"), stretched.run_scan("arma", lang: "lat", limit: 20).map(&:urn), tier
    end
  end

  def test_a_passage_filed_after_the_build_is_read_through_the_catalogue
    Nabu::Store::TierRuns.rebuild!(catalog: @catalog)
    tier_library_passage(@catalog, "books", "arma tardiora")
    tier_library_passage(@catalog, "poems", "arma serotina")
    index!
    assert_equal 4, count("core")
    assert_equal 4, count("print")
    assert_equal 8, count("all")
    assert_includes scan("print", lang: "lat"), "urn:nabu:books:d:4"
    refute_includes scan("core", lang: "lat"), "urn:nabu:books:d:4"
    assert_includes scan("core", lang: "lat"), "urn:nabu:poems:d:3"
  end

  def test_without_the_table_the_lanes_read_both_tiers_and_say_so
    search = searcher("core")
    assert_equal 6, search.count("arma")
    assert_match(/the tier table is not built, so this read the whole library, not the core library alone/,
                 search.tier_note)
    search = searcher("print")
    assert_equal 6, search.run_scan("arma", lang: "lat").size
    assert_match(/not the printed books of 1500–1800 alone/, search.tier_note)
    Nabu::Store::TierRuns.rebuild!(catalog: @catalog)
    search = searcher("core")
    search.count("arma")
    assert_nil search.tier_note
  end
end
