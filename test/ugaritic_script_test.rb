# frozen_string_literal: true

require "test_helper"

# Nabu::UgariticScript — a query typed in the Ugaritic alphabet read as the
# transliteration the Copenhagen Ugarit Corpus holds (its sign.tf beside
# usign.tf: 𐎀 a, 𐎛 i, 𐎜 u, 𐎓 ʿ, 𐎃 ḫ, 𐎈 ḥ, 𐎘 ṯ, 𐎝 ś, the divider 𐎟).
class UgariticScriptTest < Minitest::Test
  def test_baal_reads_as_the_corpus_transliteration
    assert_equal "bʿl", Nabu::UgariticScript.to_latin("𐎁𐎓𐎍")
  end

  def test_every_letter_of_the_block_has_its_corpus_value
    letters = "𐎀𐎁𐎂𐎃𐎄𐎅𐎆𐎇𐎈𐎉𐎊𐎋𐎌𐎍𐎎𐎏𐎐𐎑𐎒𐎓𐎔𐎕𐎖𐎗𐎘𐎙𐎚𐎛𐎜𐎝"
    assert_equal "abgḫdhwzḥṭykšlmḏnẓsʿpṣqrṯġtiuś", Nabu::UgariticScript.to_latin(letters)
  end

  def test_the_word_divider_reads_as_a_space_and_other_text_passes_through
    assert_equal "tḥmk il", Nabu::UgariticScript.to_latin("𐎚𐎈𐎎𐎋𐎟𐎛𐎍")
    assert_equal "bʿl*", Nabu::UgariticScript.to_latin("𐎁𐎓𐎍*")
  end

  def test_only_a_query_in_the_alphabet_is_read
    assert Nabu::UgariticScript.script?("𐎁𐎓𐎍")
    refute Nabu::UgariticScript.script?("bʿl")
    assert_nil Nabu::UgariticScript.reading("bʿl")
    assert_equal "bʿl", Nabu::UgariticScript.reading("𐎁𐎓𐎍")
  end
end
