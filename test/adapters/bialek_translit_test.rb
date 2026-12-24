# frozen_string_literal: true

require "test_helper"

# Nabu::Adapters::BialekTranslit: Joanna Bialek's romanization of Old
# Tibetan (the scheme of her annotated Old Tibetan Annals: c = Wylie ts,
# č = c, ǰ = j, ȷ = dz, ź = zh, ś = sh, ñ = ny, ṅ = ng, ɣ = the a-chung,
# ī = the reversed gi gu, ṃ = the anusvara, q = the a-chen) into Unicode
# Tibetan script.
#
# The expected script forms are NOT computed here: each is the spelling the
# Old Tibetan Corpus (tibetan-nlp, the held `old-tibetan` source) gives the
# same word of the same Annals, read from its otannals.conllu (2026-12-24),
# an independent conversion of the same manuscripts — so the table is tested
# against an outside hand, never against itself.
class BialekTranslitTest < Minitest::Test
  T = Nabu::Adapters::BialekTranslit

  OUTSIDE = {
    "ɣkhus" => "འཁུས",          # otannals 000:T55 "[---]་འཁུས་ནས།"
    "sñīṅ" => "སྙྀང",           # 000:T55 "སྙྀང་དྲུང་" — reversed gi gu
    "druṅ" => "དྲུང",
    "bcan" => "བཙན",            # c is Wylie ts
    "khrī" => "ཁྲྀ",            # 000:T10 "ཁྲྀ་སྲོང་རྩན"
    "gśegso" => "གཤེགསོ",        # 001:T1 — the suffix s carries the o
    "bźugste" => "བཞུགསྟེ",      # the suffix s heads the t of -ste
    "thaṃs" => "ཐཾས",           # 001:T31 "ཐཾས་ཅད" — the anusvara
    "naɣī" => "ནའྀ",            # 000:T55 "ཁོ་ནའྀ་བྲན"
    "poe" => "པོེ",             # "བཙན་པོེ" — two vowel signs on one letter
    "qan" => "ཨན",              # "ཨན་ད་ལང" — q is the a-chen
    "mywa" => "མྱྭ",            # 006:T3030
    "hywan" => "ཧྱྭན",          # 011:T92 "དར་ཁྭ་ཧྱྭན"
    "khwa" => "ཁྭ",
    "ɣgwan" => "འགྭན",          # 011:T138 "ཅང་འགྭན་འགེ"
    "chal" => "ཚལ",             # ch is Wylie tsh
    "rǰe" => "རྗེ",
    "čhen" => "ཆེན",
    "bkumo" => "བཀུམོ",          # 000:T44 "བཀུམོ།"
    "spyan" => "སྤྱན",           # "སྤྱན་དྲངསྟེ"
    "mgar" => "མགར"
  }.freeze

  def test_syllables_match_the_old_tibetan_corpus_spelling
    OUTSIDE.each do |bialek, expected|
      assert_equal expected, T.syllable(bialek), "#{bialek} → #{expected}"
    end
  end

  def test_the_wylie_prefix_dot_keeps_the_prefix_off_the_stack
    assert_equal "གཡུག", T.syllable("g.yug"), "g.yug is the prefix g before the root y"
    assert_equal "གྱང", T.syllable("gyaṅ"), "without the dot g and y stack"
  end

  def test_prefixes_superscripts_and_subscripts_resolve_by_the_classical_grammar
    assert_equal "མཛད", T.syllable("mȷad"), "ȷ is Wylie dz; m is a prefix"
    assert_equal "བསྙེངས", T.syllable("bsñeṅs"), "prefix b, then s over ny"
    assert_equal "བསྒྲུབས", T.syllable("bsgrubs"), "prefix b over a three-letter stack"
    assert_equal "དབྱརད", T.syllable("dbyard"), "prefix d, b with ya-btags, the da-drag"
    assert_equal "རྒྱལ", T.syllable("rgyal"), "r over g with ya-btags"
    assert_equal "བྲན", T.syllable("bran"), "b with ra-btags, not a prefix"
    assert_equal "འཝང", T.syllable("ɣwaṅ"),
                 "the a-chung heads no stack: a prefix before the root wa (the Corpus drops " \
                 "the a-chung of this Chinese name and writes ཝང)"
  end

  def test_editorial_brackets_are_read_through
    assert_equal "འཁུས", T.syllable("[ɣ]khus"), "a restored letter is part of the edited text"
    assert_equal "ཕྱུང", T.syllable("{ph}yuṅ")
  end

  def test_a_syllable_with_an_illegible_slot_or_an_unknown_letter_does_not_convert
    assert_nil T.syllable("[-]ṅ"), "an illegible letter slot is never guessed"
    assert_nil T.syllable("[–]")
    assert_nil T.syllable("kxa"), "a letter outside the scheme"
    assert_nil T.syllable("bsgrkya"), "a cluster no grammar reading covers"
  end

  def test_a_word_lemma_converts_syllable_by_syllable
    assert_equal "སྙིང་དྲུང", T.word("Sñiṅ-druṅ"),
                 "proper names: capitals folded, hyphens are syllable breaks (the lemma " \
                 "writes the plain i where the line has the reversed one)"
    assert_equal "གློ་བ", T.word("glo ba")
    assert_equal "པ་ཙབ་གྱིམ་པོ", T.word("Pa-cab Gyim-po")
    assert_nil T.word("[–]"), "a lemma with an illegible slot mints no script form"
    assert_nil T.word(nil)
  end

  # The house's own Tibetan → EWTS reader (Nabu::Xct, compiled from the
  # authored config/ewts/rules.csv) reads every converted simple syllable
  # back to the Wylie the scheme names — the search fold meets the text.
  def test_converted_syllables_read_back_to_their_wylie_through_the_house_transcoder
    {
      "ɣkhus" => "'khus", "druṅ" => "drung", "bcan" => "btsan", "chal" => "tshal",
      "mȷad" => "mdzad", "bsñeṅs" => "bsnyengs", "rgyal" => "rgyal", "źaṅ" => "zhang",
      "śīṅ" => "sh-ing", "gyaṅ" => "gyang", "khwa" => "khwa", "thaṃs" => "thaMs"
    }.each do |bialek, wylie|
      assert_equal wylie, T.to_ewts(bialek), "#{bialek} in Wylie"
      assert_equal wylie, Nabu::Xct.to_ewts(T.syllable(bialek)), "#{bialek} round trip"
    end
  end

  def test_output_is_nfc
    OUTSIDE.each_key { |bialek| assert T.syllable(bialek).unicode_normalized?(:nfc), bialek }
  end
end
