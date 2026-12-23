# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# The rp-byzantine-csv parser family: the Robinson–Pierpont Byzantine
# text's generated Unicode CSV views (editions/rp2018-2023/csv/), read
# against the real trimmed fixtures in test/fixtures/rp-byzantine/.
class RpByzantineCsvParserTest < Minitest::Test
  EDITION = File.join(Nabu::TestSupport.fixtures("rp-byzantine"), "editions", "rp2018-2023", "csv")

  def parser
    Nabu::Adapters::RpByzantineCsvParser.new
  end

  def path(grain, book)
    File.join(EDITION, grain, "#{book}.csv")
  end

  def test_verses_read_chapter_verse_and_text_in_file_order
    verses = parser.verses(path("accented/no-variants", "3JO"))
    assert_equal 14, verses.size
    first = verses.first
    assert_equal [1, 1], [first.chapter, first.verse]
    assert_equal "Ὁ πρεσβύτερος Γαΐῳ τῷ ἀγαπητῷ, ὃν ἐγὼ ἀγαπῶ ἐν ἀληθείᾳ.", first.text
    assert_equal "¶Ἀγαπητέ, περὶ πάντων εὔχομαί σε εὐοδοῦσθαι καὶ ὑγιαίνειν, καθὼς εὐοδοῦταί σου ἡ ψυχή.",
                 verses[1].text, "the paragraph mark stays in the text, verbatim"
  end

  def test_a_blank_verse_row_reads_as_an_empty_text
    verses = parser.verses(path("accented/no-variants", "ACT"))
    assert_equal([[8, 35], [8, 36], [8, 37], [8, 38], [8, 39]], verses.map { |v| [v.chapter, v.verse] })
    assert_equal "", verses[2].text, "Acts 8:37 is upstream's explicit empty record"
  end

  def test_a_wrong_header_is_a_parse_error
    Dir.mktmpdir do |dir|
      bad = File.join(dir, "MAT.csv")
      File.write(bad, "book,chapter,verse,text\nMAT,1,1,x\n")
      assert_raises(Nabu::ParseError) { parser.verses(bad) }
    end
  end

  def test_apparatus_reads_every_braced_note_of_a_verse_verbatim
    notes = parser.apparatus(path("accented/with-variants", "3JO"))
    assert_equal ["NA27 ἀληθείᾳ > τῇ ἀληθείᾳ"], notes.fetch("1.4")
    refute notes.key?("1.1"), "a verse without notes has no key"
    byz = parser.apparatus(path("accented/with-variants", "ACT24"))
    assert_equal ["Byz σοῦ· > σέ·"], byz.fetch("24.8")
  end

  def test_analyses_pair_each_word_with_its_strongs_number_and_parsing
    words = parser.analyses(path("strongs/with-parsing", "3JO")).fetch("1.1")
    assert_equal 10, words.size
    assert_equal({ form: "ο", pairs: [%w[3588 T-NSM]] }, words.first)
  end

  def test_an_ambiguous_word_keeps_both_parsings
    words = parser.analyses(path("strongs/with-parsing", "2TI")).fetch("2.6")
    proton = words.find { |w| w[:form] == "πρωτον" }
    assert_equal [%w[4412 ADV-S], %w[4413 A-ASN-S]], proton[:pairs]
  end

  def test_tokens_carry_the_accented_word_beside_the_tagged_unaccented_one
    text = parser.verses(path("accented/no-variants", "2TI")).find { |v| v.chapter == 2 && v.verse == 6 }.text
    words = parser.analyses(path("strongs/with-parsing", "2TI")).fetch("2.6")
    tokens = parser.tokens(text, words)
    assert_equal words.size, tokens.size
    first = tokens.first
    assert_equal({ "form" => "Τὸν", "unaccented" => "τον", "strong" => "G3588", "rmac" => "T-ASM" }, first)
    proton = tokens.find { |t| t["unaccented"] == "πρωτον" }
    assert_equal "πρῶτον", proton["form"]
    assert_equal %w[G4412 ADV-S G4413 A-ASN-S],
                 [proton["strong"], proton["rmac"], proton["alt_strong"], proton["alt_rmac"]]
  end

  def test_tokens_strip_punctuation_and_the_paragraph_mark_but_keep_the_elision
    tokens = parser.tokens("¶Ἀγαπητέ, παρ’ αὐτοῦ·", [{ form: "αγαπητε", pairs: [%w[27 A-VSM]] },
                                                     { form: "παρ", pairs: [%w[3844 PREP]] },
                                                     { form: "αυτου", pairs: [%w[846 P-GSM]] }])
    assert_equal(%w[Ἀγαπητέ παρ’ αὐτοῦ], tokens.map { |t| t["form"] })
  end

  def test_a_word_count_mismatch_yields_no_tokens
    assert_nil parser.tokens("δύο λόγοι", [{ form: "εις", pairs: [%w[1520 A-NSM]] }])
  end
end
