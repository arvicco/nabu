# frozen_string_literal: true

require "test_helper"
require "support/dsal_dictionary_checks"

# Steingass, A Comprehensive Persian-English Dictionary (1892), from the
# Digital Dictionaries of South Asia's print pages (CC BY-NC-ND 2.0 → nc).
# Fixture: pages 1 (the alif articles, whole), 1500 (hastī …, trimmed to
# six), 1539 (the last page, trimmed to four) and 1540, the first empty
# page (the rejected grain).
class SteingassTest < Minitest::Test
  include StoreTestDB
  include DsalDictionaryChecks

  def dsal_adapter_class = Nabu::Adapters::Steingass
  def dsal_entry_count = 12
  def dsal_empty_page = 1540
  def dsal_license_class = "nc"
  def dsal_probe = %w[هستيدن hastidan 1500.2]

  def test_the_licence_is_the_pages_creative_commons_line
    assert_includes Nabu::Adapters::Steingass.manifest.license, "creativecommons.org/licenses/by-nc-nd/2.0/"
  end

  def test_an_unmarked_persian_verb
    verb = dsal_entry("1500.2")
    assert_equal "هستيدن", verb.headword
    assert_equal ["hastīdan"], verb.annotations["romanization"]
    assert_equal "To be, to exist", verb.gloss
    assert_nil verb.annotations["origin"], "an unmarked word is Persian by the preface's rule"
    assert_equal "هستيدن hastīdan , To be, to exist; to agree, suit, be worth, turn to account.", verb.body
  end

  def test_the_origin_initials
    assert_equal "Arabic", dsal_entry("1500.4").annotations["loan_source"]
    assert_equal "A lion", dsal_entry("1500.4").gloss
    yaila = dsal_entry("1539.3")
    assert_equal "Turkish", yaila.annotations["origin"]
    assert_equal %w[yailā yailāq], yaila.annotations["romanization"]
  end

  def test_the_alif_articles_and_a_sanskrit_etymology
    alif = dsal_entry("1.1")
    assert_equal "ا", alif.headword
    assert_equal ["alif"], alif.annotations["romanization"]
    assert alif.gloss.end_with?("…"), "a long opening clause is cut at a word boundary"
    madda = dsal_entry("1.2")
    assert_equal "آ", madda.headword
    assert_equal "S. ā", madda.annotations["etymology"]
    assert_equal "Preposition inseparably joined to verbs", madda.gloss
  end

  def test_a_presentation_form_headword_is_kept_as_served
    assert_equal "ی‍ﮩ‍فوف", dsal_entry("1539.1").headword
    assert_equal ["yahfūf"], dsal_entry("1539.1").annotations["romanization"]
  end
end
