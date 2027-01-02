# frozen_string_literal: true

require "test_helper"
require "support/dsal_dictionary_checks"

# Gundert, A Malayalam and English Dictionary (1872), from the Digital
# Dictionaries of South Asia's print pages (no licence stated; an 1872
# print → attribution). Fixture: pages 1 (a … aṃśakam, trimmed to six),
# 1000 (vairāgyam …, whole), 1082 (the last page, trimmed to four) and
# 1083, the first empty page (the rejected grain).
class GundertTest < Minitest::Test
  include StoreTestDB
  include DsalDictionaryChecks

  def dsal_adapter_class = Nabu::Adapters::Gundert
  def dsal_entry_count = 14
  def dsal_empty_page = 1083
  def dsal_license_class = "attribution"
  def dsal_probe = %w[ഹ്യഃ hyas 1082.2]

  def test_a_sanskrit_word_with_four_numbered_senses
    amsam = dsal_entry("1.5")
    assert_equal "അംശം", amsam.headword
    assert_equal %w[amšam aṃśam], amsam.annotations["romanization"], "Gundert's printed transliteration first"
    assert_equal "Sanskrit", amsam.annotations["loan_source"]
    assert_equal %w[1 2 3 4], amsam.senses.map(&:path), "the citation figure in \"Bhg. 1.\" is no sense"
    assert_equal "Share, part. മൂന്നില്‍ ഒല്‍ അംശം 1/3 TR. അംശപത്രം deed of partition", amsam.gloss
  end

  def test_the_etymology_after_the_sanskrit_mark
    hyah = dsal_entry("1082.2")
    assert_equal "G. chthes, L. heri", hyah.annotations["etymology"]
    assert_equal "Yesterday", hyah.gloss
    assert_equal "hyas", hyah.annotations["printed_transliteration"]
  end

  def test_run_on_derivatives_stay_in_the_head_entry
    vaisyan = dsal_entry("1000.2")
    assert_equal "വൈശ്യന്‍", vaisyan.headword
    lines = vaisyan.body.split("\n")
    assert_equal "വൈശ്യബ്രാഹ്മണര്‍ trading Brahmans.", lines[1]
    assert_operator lines.size, :>, 5
    assert_equal 1, vaisyan.senses.size
  end

  def test_an_unmarked_word_has_no_loan_source
    assert_nil dsal_entry("1000.4").annotations["loan_source"]
    assert_equal ["vaus"], dsal_entry("1000.4").annotations["romanization"].first(1)
  end
end
