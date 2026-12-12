# frozen_string_literal: true

require "test_helper"

# Böhtlingk's shorter Petersburg dictionary (PW) on the CdslDictionary
# base. Trimmed-real fixture: 3 records of xml/pw.xml (a 1 · the starred a
# 3 · me, with a correction inside a citation) + the licence header
# specimen.
class PwTest < Minitest::Test
  include StoreTestDB
  include CdslDictionaryChecks

  def cdsl_adapter_class = Nabu::Adapters::Pw
  def cdsl_slug = "pw"
  def cdsl_code = "pw"
  def cdsl_entry_ids = %w[1 3 88557]
  def cdsl_meta_language = "German"

  def test_the_starred_key2_stays_verbatim
    starred = cdsl_entry("3")
    assert_equal "*a", starred.key_raw, "PW's star (a word known only from the lexicographers)"
    assert_equal "a", starred.headword
    assert_equal "3. *a Interj.", starred.body
    assert_nil starred.gloss, "a lone grammar label is no gloss"
  end

  def test_the_gloss_skips_the_root_sign_and_the_headword
    assert_equal "enklitischer Gen. und Dat. zu ahám ich. Nach", cdsl_entry("88557").gloss
  end

  # The awkward one: <ls><chg><old>PISHEL .</old><new>PISCHEL</new></chg></ls>.
  def test_a_correction_inside_a_citation_labels_the_new_text_only
    labels = cdsl_entry("88557").citations.map(&:label)
    assert_equal ["VĀMANA 5,2,11", "PISCHEL", "Z. d. d. m. G. 35,715", "ṚV. 5,12,3"], labels
    assert_includes cdsl_entry("88557").body, "nach PISCHEL in Z. d. d. m. G. 35,715"
    refute_includes cdsl_entry("88557").body, "PISHEL"
  end

  def test_the_rv_citation_resolves_at_verse_grain
    row = cdsl_entry("88557").citations.last
    assert_equal ["urn:nabu:gretil:sa_Rgveda-edAufrecht", "5.012.03"], [row.cts_work, row.citation]
  end
end
