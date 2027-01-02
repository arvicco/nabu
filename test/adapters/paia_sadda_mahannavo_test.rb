# frozen_string_literal: true

require "test_helper"
require "support/dsal_dictionary_checks"

# Sheth, Pāia-sadda-mahaṇṇavo (1923–1928), the Prakrit–Hindi dictionary,
# from the Digital Dictionaries of South Asia's print pages (no licence
# stated; a pre-1930 print → attribution). Fixture: pages 1 (a …, trimmed
# to five), 900 (siṃha …, trimmed to seven), 952 (the last page, trimmed to
# three) and 953, the first empty page (the rejected grain).
class PaiaSaddaMahannavoTest < Minitest::Test
  include StoreTestDB
  include DsalDictionaryChecks

  def dsal_adapter_class = Nabu::Adapters::PaiaSaddaMahannavo
  def dsal_entry_count = 15
  def dsal_empty_page = 953
  def dsal_license_class = "attribution"
  def dsal_probe = %w[सिक्क sikka 900.7]

  def test_the_licence_states_that_the_page_states_none
    assert_match(/\ANo licence stated/, Nabu::Adapters::PaiaSaddaMahannavo.manifest.license)
  end

  def test_a_noun_with_its_sanskrit_correspondent_and_numbered_hindi_senses
    simha = dsal_entry("900.1")
    assert_equal "सिंह", simha.headword
    assert_equal ["siṃha"], simha.annotations["romanization"]
    assert_equal "पुं", simha.annotations["grammar"]
    assert_equal %w[noun m], [simha.annotations["pos"], simha.annotations["gender"]]
    assert_equal "सिंह", simha.annotations["sanskrit"]
    assert_equal "श्वापग पशु-विशेष, मृग- राज, केसरी", simha.gloss
    paths = simha.senses.map(&:path)
    assert_equal %w[1 2 3 4 5 II.1 II.2], paths.first(7), "the run-on compounds restart the numbering"
    assert_equal "१", simha.senses.first.label
  end

  def test_a_desya_word_and_a_cross_reference
    simhalia = dsal_entry("900.3")
    assert_equal true, simhalia.annotations["desya"]
    assert_nil simhalia.annotations["sanskrit"]
    assert_equal "शिखा, चोटी ।", simhalia.gloss
    assert_equal "देखो च", dsal_entry("1.2").annotations["see"]
    assert_equal "indeclinable", dsal_entry("1.2").annotations["pos"]
  end

  def test_grouped_spellings_keep_the_first_as_headword
    sikata = dsal_entry("900.6")
    assert_equal "सिकता", sikata.headword
    assert_equal ["सिकया"], sikata.annotations["variants"]
    assert_equal "बालु, रेत ।", sikata.gloss, "the print's grouping brace is not a gloss"
  end
end
