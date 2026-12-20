# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# StepbibleTahotParser: one TAHOT word-per-row file → one Document per book,
# passages on the Hebrew (Masoretic) verse grid, every word row a token
# carrying the extended-Strong tagging. Runs against the checked-in real
# excerpts (test/fixtures/stepbible-tahot/README.md).
class StepbibleTahotParserTest < Minitest::Test
  FIXTURES = Nabu::TestSupport.fixtures("stepbible-tahot")
  SUFFIX = " - Translators Amalgamated Hebrew OT - STEPBible.org CC BY.txt"
  GEN_DEU = File.join(FIXTURES, "Gen-Deu", "TAHOT Gen-Deu#{SUFFIX}")
  JOS_EST = File.join(FIXTURES, "Jos-Est", "TAHOT Jos-Est#{SUFFIX}")
  JOB_SNG = File.join(FIXTURES, "Job-Sng", "TAHOT Job-Sng#{SUFFIX}")
  ISA_MAL = File.join(FIXTURES, "Isa-Mal", "TAHOT Isa-Mal#{SUFFIX}")

  def parser = Nabu::Adapters::StepbibleTahotParser.new

  # Hebrew literals here compare through NFC: the stored text keeps
  # upstream's mark order (asserted byte for byte separately), which a
  # typed literal need not share.
  def nfc(string) = string.unicode_normalize(:nfc)

  def parse(path, book)
    parser.parse(path, book: book, urn: "urn:nabu:test:#{book.downcase}", title: book)
  end

  def passage(document, key)
    document.find { |p| p.urn.end_with?(":#{key}") } || flunk("no passage #{key}")
  end

  def token(document, id)
    document.each { |p| p.annotations["tokens"].each { |t| return t if t["id"] == id } }
    flunk "no token #{id}"
  end

  def test_books_lists_the_files_books_in_order
    assert_equal %w[Gen], parser.books(GEN_DEU)
    assert_equal %w[Jos Neh], parser.books(JOS_EST)
    assert_equal %w[Job Psa], parser.books(JOB_SNG)
    assert_equal %w[Dan Mal], parser.books(ISA_MAL)
  end

  # Hebrew is stored byte-verbatim (the hbo/arc NFC exemption); the text
  # drops only upstream's segmentation marks: "/" (morpheme) and "\"
  # (punctuation), a maqqef binding to the next word, a paseq standing
  # apart — the OSHB rendering of the same Leningrad words.
  def test_verse_text_is_the_words_without_segmentation_marks
    gen = parse(GEN_DEU, "Gen")
    assert_equal "hbo", gen.language
    assert_equal nfc("בְּרֵאשִׁ֖ית בָּרָ֣א אֱלֹהִ֑ים אֵ֥ת הַשָּׁמַ֖יִם וְאֵ֥ת הָאָֽרֶץ׃"), nfc(gen.first.text)
    assert_includes nfc(passage(gen, "1.2").text), nfc("עַל־פְּנֵ֣י תְה֑וֹם")
    job = parse(JOB_SNG, "Psa")
    assert_equal nfc("מִזְמ֥וֹר לְדָוִ֑ד בְּ֝בָרְח֗וֹ מִפְּנֵ֤י ׀ אַבְשָׁל֬וֹם בְּנֽוֹ׃"), nfc(passage(job, "3.1").text)
  end

  # Byte-verbatim: the stored text carries upstream's own mark order (the
  # word field minus its two segmentation marks), never an NFC rewrite.
  def test_hebrew_bytes_are_kept_verbatim
    row = File.binread(GEN_DEU).force_encoding(Encoding::UTF_8).lines.find { |l| l.start_with?("Gen.1.1#01=") }
    word = row.split("\t")[1].delete("/").delete("\\")
    refute word.unicode_normalized?(:nfc), "the specimen is a word NFC would rewrite"
    assert parse(GEN_DEU, "Gen").first.text.start_with?("#{word} ")
  end

  # The passage grid is the Hebrew one: the bracketed Hebrew ref wins, the
  # English (NRSV) refs ride the "english" annotation.
  def test_passages_sit_on_the_hebrew_verse_grid
    gen = parse(GEN_DEU, "Gen")
    assert_equal(%w[1.1 1.2 4.8 32.1 32.2 35.21], gen.map { |p| p.urn.split(":").last })
    laban = passage(gen, "32.1")
    assert_equal "Gen.32.1", laban.annotations["citation"]
    assert_equal ["Gen.31.55"], laban.annotations["english"]
    assert_nil passage(gen, "1.1").annotations["english"]

    psa = parse(JOB_SNG, "Psa")
    assert_equal(%w[1.1 3.1 3.2], psa.map { |p| p.urn.split(":").last })
    assert_equal ["Psa.3.0"], passage(psa, "3.1").annotations["english"]

    mal = parse(ISA_MAL, "Mal")
    assert_equal((19..24).map { |v| "3.#{v}" }, mal.map { |p| p.urn.split(":").last })
  end

  # Neh 7:68 (English) is the second half of Hebrew 7:67 (the restored
  # words): one Hebrew verse, two English refs.
  def test_an_english_verse_folds_into_its_hebrew_verse
    neh = parse(JOS_EST, "Neh")
    assert_equal(%w[7.67], neh.map { |p| p.urn.split(":").last })
    verse = neh.first
    assert_equal %w[Neh.7.67 Neh.7.68], verse.annotations["english"]
    assert_equal 23, verse.annotations["tokens"].size
    assert_equal "R", token(neh, "Neh.7.68(7.67)#1401")["type"]
  end

  def test_the_tagging_rides_the_tokens
    gen = parse(GEN_DEU, "Gen")
    first = token(gen, "Gen.1.1#01")
    assert_equal({ "id" => "Gen.1.1#01", "type" => "L", "form" => "בְּרֵאשִׁ֖ית",
                   "segmented" => "בְּ/רֵאשִׁ֖ית", "translit" => "be./re.Shit", "gloss" => "in/ beginning",
                   "strongs" => "H9003/{H7225G}", "strong" => "H7225G", "morph" => "HR/Ncfsa",
                   "lang" => "hbo", "lemma" => "רֵאשִׁית", "lemma_gloss" => ": beginning»first:1_beginning" },
                 first.transform_values { |v| nfc(v) })
    earth = token(gen, "Gen.1.1#07")
    assert_equal nfc("הָאָֽרֶץ"), nfc(earth["form"])
    assert_equal "H0776G", earth["strong"]
    assert_equal nfc("אֶ֫רֶץ"), nfc(earth["lemma"])
    cain = token(gen, "Gen.4.8#02")
    assert_equal "Cain@Gen.4.1-Jud", cain["name"]
  end

  # Text type: Q follows the Qere, the Ketiv and the Leningrad form ride the
  # variant columns verbatim; X words (from the LXX, as BHS reconstructs
  # them) are in the text, marked by their type.
  def test_qere_ketiv_and_lxx_extra_words
    gen = parse(GEN_DEU, "Gen")
    qere = token(gen, "Gen.35.21#04")
    assert_equal "Q(K)", qere["type"]
    assert_equal nfc("אָֽהֳל֔וֹ"), nfc(qere["form"])
    assert nfc(qere["meaning_variants"]).start_with?(nfc("K= 'o.ho.Lo/h (אָהֳלֹ/ה)"))
    assert nfc(qere["spelling_variants"]).start_with?(nfc("L= אָֽהֳלֹ֔/ה"))
    extra = token(gen, "Gen.4.8#0501")
    assert_equal "X", extra["type"]
    assert_includes nfc(passage(gen, "4.8").text), nfc("אָחִ֑יו נֵלְכָה הַשָּׂדֶה וַֽיְהִי֙")
  end

  # Language per token from the ETCBC grammar prefix (H/A); the passage
  # takes the majority — Dan 2:4 opens in Hebrew and turns Aramaic.
  def test_aramaic_is_voted_per_token
    dan = parse(ISA_MAL, "Dan")
    switch = passage(dan, "2.4")
    langs = switch.annotations["tokens"].map { |t| t["lang"] }
    assert_equal %w[hbo hbo hbo hbo arc], langs.first(5)
    assert_equal "arc", switch.language
    assert_equal "arc", dan.language
  end

  def test_restored_verses_parse
    jos = parse(JOS_EST, "Jos")
    assert_equal(%w[21.36 21.37], jos.map { |p| p.urn.split(":").last })
    assert(jos.first.annotations["tokens"].all? { |t| t["type"] == "R" })
  end

  def test_unreadable_word_ref_is_a_parse_error
    Dir.mktmpdir do |dir|
      path = File.join(dir, "TAHOT Bad#{SUFFIX}")
      File.write(path, "Gen.1.1#xx=L\tא\ta\ta\t{H0001}\tHNcmsa\t\t\t\t\t\t{H0001=א=a}\n")
      assert_raises(Nabu::ParseError) { parse(path, "Gen") }
    end
  end

  def test_an_unknown_language_prefix_is_a_parse_error
    Dir.mktmpdir do |dir|
      path = File.join(dir, "TAHOT Bad#{SUFFIX}")
      File.write(path, "Gen.1.1#01=L\tא\ta\ta\t{H0001}\tGNcmsa\t\t\t\t\t\t{H0001=א=a}\n")
      error = assert_raises(Nabu::ParseError) { parse(path, "Gen") }
      assert_match(/language prefix/, error.message)
    end
  end
end
