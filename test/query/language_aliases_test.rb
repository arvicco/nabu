# frozen_string_literal: true

require "test_helper"

# Query::LanguageAliases — the reader-side alias table derived from the lect
# registry's code map (the verbatim fixture copy of canonical/nabu-lects).
class LanguageAliasesTest < Minitest::Test
  REGISTRY = Nabu::TestSupport.fixtures("nabu-lects")

  def aliases
    @aliases ||= Nabu::Query::LanguageAliases.load(REGISTRY)
  end

  def test_danish_reaches_both_stored_spellings_from_either
    assert_equal %w[da dan], aliases.variants("dan").sort
    assert_equal %w[da dan], aliases.variants("da").sort
  end

  def test_english_is_one_language_whichever_code_is_typed
    assert_equal %w[en eng], aliases.variants("eng").sort
    assert_equal %w[en eng], aliases.variants("en").sort
  end

  def test_bibliographic_and_terminological_spellings_fold_onto_the_anchor
    assert_equal %w[de deu ger], aliases.variants("ger").sort
    assert_equal %w[fr fra fra-Latn fre], aliases.variants("fra").sort
    assert_equal %w[cy cym wel], aliases.variants("wel").sort
  end

  def test_the_anchor_may_be_the_three_letter_code
    assert_equal %w[ice is isl], aliases.variants("is").sort
  end

  def test_a_bare_language_reaches_its_script_qualified_codes
    assert_includes aliases.variants("san"), "san-Latn"
    assert_includes aliases.variants("san"), "san-Deva"
    assert_includes aliases.variants("ta"), "tam-Latn"
  end

  def test_a_script_qualified_code_stays_narrow
    assert_equal %w[ta-Latn tam-Latn tam-latn], aliases.variants("tam-Latn").sort
    refute_includes aliases.variants("san-Latn"), "san"
  end

  def test_stage_and_variety_rows_are_claims_not_spellings
    assert_equal ["gkm"], aliases.variants("gkm")
    refute_includes aliases.variants("grc"), "gkm"
    refute_includes aliases.variants("zho"), "lzh"
    refute_includes aliases.variants("yi"), "ydd"
  end

  def test_unknown_codes_pass_through_and_nil_folds_to_empty
    assert_equal ["egy"], aliases.variants("egy")
    assert_equal %w[egy-Egyd egy-egyd], aliases.variants("egy-Egyd")
    assert_equal [], aliases.variants(nil)
  end

  def test_canonical_is_the_registry_anchor
    assert_equal "da", aliases.canonical("dan")
    assert_equal "en", aliases.canonical("eng")
    assert_equal "isl", aliases.canonical("is")
    assert_equal "san", aliases.canonical("san-Latn")
    assert_equal "gkm", aliases.canonical("gkm"), "a stage claim keeps its own code"
    assert_equal "lat", aliases.canonical("lat")
    assert aliases.same_language?("da", "dan")
    refute aliases.same_language?("grc", "gkm")
  end

  def test_every_alias_row_of_the_code_map_is_connected
    codemap = YAML.safe_load_file(File.join(REGISTRY, "codemap.yml")).fetch("map")
    codemap.each do |code, target|
      match = Nabu::Lects.parse_id(target.to_s)
      next if match.nil? || match[:stage] || match[:variety] || match[:ortho]

      assert_includes aliases.variants(match[:anchor]), code, "#{code} → #{target} must reach #{code}"
      assert_equal match[:anchor], aliases.canonical(code)
    end
  end

  def test_the_suite_reads_the_pinned_fixture_registry
    assert_equal %w[da dan], Nabu::Query::LanguageAliases.variants("dan").sort
  end

  def test_without_the_registry_the_legacy_pairs_answer_symmetrically
    Nabu::Query::LanguageAliases.table = Nabu::Query::LanguageAliases.new(codemap: {})
    assert_equal %w[de deu ger], Nabu::Query::LanguageAliases.variants("de").sort
    assert_equal %w[de deu ger], Nabu::Query::LanguageAliases.variants("deu").sort
    assert_equal ["dan"], Nabu::Query::LanguageAliases.variants("dan")
    assert_equal %w[cy cym wel], Nabu::Query::LanguageAliases.codes("wel").sort
  ensure
    Nabu::TestSupport.pin_language_aliases!
  end

  # The bridge: the hand-listed ISO pairs the code map does not carry yet
  # still answer, joined onto the registry's own group; each is named, so
  # the registry rows they await stay visible. When the registry gains a
  # row (and the fixture is re-cut), its bridge leaves this list. The
  # 2026-12-18 alias wave gave the registry the last seven (bo, tib, chi,
  # per, mao, may, bur), so the bridge is empty and every one of them
  # folds through the code map itself.
  def test_the_bridge_names_exactly_the_legacy_pairs_the_code_map_lacks
    assert_empty aliases.bridged
  end

  def test_the_formerly_bridged_spellings_fold_through_the_registry
    assert_equal %w[bo bod tib], aliases.variants("bod").sort
    assert_equal %w[bo bod tib], aliases.variants("tib").sort
    assert_equal %w[chi cmn zh zho], aliases.variants("chi").sort
    assert_includes aliases.variants("fa"), "per"
    assert_includes aliases.variants("per"), "fas"
    assert_equal %w[mao mi mri], aliases.variants("mao").sort
    assert_includes aliases.variants("may"), "msa"
    assert_equal %w[bur my mya], aliases.variants("bur").sort
    { "tib" => "bod", "bo" => "bod", "chi" => "zho", "per" => "fa", "mao" => "mi",
      "may" => "ms", "bur" => "my", "mya" => "my" }.each do |code, anchor|
      assert_equal anchor, aliases.canonical(code), "#{code} folds onto #{anchor}"
    end
  end

  def test_the_code_map_wins_over_a_conflicting_legacy_pair
    table = Nabu::Query::LanguageAliases.new(codemap: { "ger" => "de", "deu" => "de", "nld" => "nl" },
                                             legacy_pairs: [%w[ger deu], %w[de nld]])
    assert_empty table.bridged, "both sides of every pair are known to the code map"
    refute_includes table.variants("de"), "nld"
  end

  def test_an_absent_registry_directory_loads_nil
    Dir.mktmpdir { |dir| assert_nil Nabu::Query::LanguageAliases.load(dir) }
  end
end
