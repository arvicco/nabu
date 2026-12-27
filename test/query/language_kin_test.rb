# frozen_string_literal: true

require "test_helper"

# Query::LanguageKin — a lookup by language also answers from the nearest
# ancestor's and the descendants' shelves, read from the lect registry's
# parent edges (the verbatim fixture copy of canonical/nabu-lects).
class LanguageKinTest < Minitest::Test
  REGISTRY = Nabu::TestSupport.fixtures("nabu-lects")

  def kin_table
    @kin_table ||= Nabu::Query::LanguageKin.load(REGISTRY)
  end

  def test_transalpine_gaulish_reaches_its_parent_gaulish
    kin = kin_table.kin("xtg")
    assert_equal([["cel-gau", :parent]], kin.map { |k| [k.node, k.relation] })
    assert_includes kin.first.codes, "cel-gau"
    assert_equal "Gaulish", kin.first.name
    assert_equal "from the Gaulish dictionaries — the language Transalpine Gaulish descends from",
                 kin.first.note
  end

  def test_gaulish_reaches_its_family_and_both_daughters
    kin = kin_table.kin("cel-gau")
    assert_equal([["cel", :parent], ["xtg", :daughter], ["xcg", :daughter]], kin.map { |k| [k.node, k.relation] })
    assert_equal "from the Celtic dictionaries — the family Gaulish belongs to", kin.first.note
    assert_equal "from the Transalpine Gaulish dictionaries — a language descended from Gaulish", kin[1].note
  end

  # Only the nearest ancestor: Gaulish's family, never Celtic's own parent.
  def test_only_the_nearest_ancestor_answers
    refute_includes kin_table.kin("xtg").map(&:node), "cel"
    refute_includes kin_table.kin("cel-gau").map(&:node), "ine"
  end

  # A spelling of the language is the language itself, never its kin.
  def test_the_languages_own_spellings_are_not_kin
    codes = kin_table.kin("hbo").flat_map(&:codes)
    refute_includes codes, "hbo"
    assert_includes kin_table.kin("hbo").map(&:node), "heb"
  end

  def test_a_code_the_registry_does_not_hold_has_no_kin
    assert_empty kin_table.kin("zzz")
    assert_empty kin_table.kin(nil)
  end
end
