# frozen_string_literal: true

require "test_helper"

# Edgerton's Buddhist Hybrid Sanskrit Dictionary on the CdslDictionary
# base. Trimmed-real fixture: 5 records of xml/bhs.xml (a-/an- · aṃśa 1 ·
# the aṃśa-dhātrī stub · the Dharma/dharma homonym pair, the second 5.7 KB
# with a correction and print page markers) + the licence header specimen.
class BhsdTest < Minitest::Test
  include StoreTestDB
  include CdslDictionaryChecks

  def cdsl_adapter_class = Nabu::Adapters::Bhsd
  def cdsl_slug = "bhsd"
  def cdsl_code = "bhs"
  def cdsl_entry_ids = %w[1 2 3 7705 7706]
  def cdsl_meta_language = "English"

  def test_the_headword_is_iast_from_key1_and_key2_stays_verbatim
    dharma = cdsl_entry("7705")
    assert_equal "dharma", dharma.headword
    assert_equal "1 Darma", dharma.key_raw, "Edgerton's homonym number rides key2 verbatim"
    assert_equal "a-, an-", cdsl_entry("1").key_raw
    assert_equal "aṃśadhātrī", cdsl_entry("3").headword
    assert_equal "amsadhatri", cdsl_entry("3").headword_folded
  end

  def test_the_gloss_is_the_first_english_sense
    assert_equal "negative prefix: (1) prefixed to finite verbs, as rarely in Skt", cdsl_entry("1").gloss
    assert_equal "(part, and so) time (as past, present, future)", cdsl_entry("2").gloss,
                 "the sense number and the Pali comparison before the gloss are dropped"
    assert_equal "normally m. as in Skt.; occasionally", cdsl_entry("7706").gloss,
                 "cut at the first citation, the unclosed (… group dropped"
    assert_nil cdsl_entry("3").gloss, "a bracketed cross-reference stub has no gloss"
  end

  # The siglum and its locus are separate elements upstream; one label.
  def test_a_citation_joins_the_siglum_with_its_locus_span
    labels = cdsl_entry("1").citations.map(&:label)
    assert_equal ["Renou p. 175", "CPD", "SP 324.2", "Mv ii.80.8"], labels.first(4)
    assert(cdsl_entry("1").citations.all? { |row| row.cts_work.nil? }, "no cited edition is held")
  end

  # A locus span with no siglum before it stays text — never inherited.
  def test_a_bare_locus_span_is_not_minted
    dharma = cdsl_entry("7706")
    assert_includes dharma.body, "(meaning proved by parallel 170.2;"
    refute(dharma.citations.any? { |row| row.label == "170.2" })
  end

  def test_the_correction_renders_its_new_text_only
    body = cdsl_entry("7706").body
    assert_includes body, "specialized application"
    refute_includes body, "specilized"
    assert_includes body, "[Page276-b]", "the print page marker is upstream text"
  end

  def test_annotations_carry_the_scan_page_and_the_key_homonym
    assert_equal({ "page" => "001,1", "homonym" => "1" }, cdsl_entry("2").annotations)
    assert_equal({ "page" => "276,1" }, cdsl_entry("7705").annotations)
  end
end
