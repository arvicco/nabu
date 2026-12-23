# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "nabu/adapters/giellalt_xml_parser"

# Nabu::Adapters::GiellaltXmlParser — the GiellaLT corpus tooling's
# converted XML, read from real files of the Saami and Finnic corpus
# repositories (test/fixtures/giellalt-corpus/README.md).
class GiellaltXmlParserTest < Minitest::Test
  FIXTURES = Nabu::TestSupport.fixtures("giellalt-corpus")

  def parse(rel, urn: "urn:test:doc", fallback: "und")
    Nabu::Adapters::GiellaltXmlParser.new.parse(File.join(FIXTURES, rel), urn: urn, fallback_language: fallback)
  end

  PHM = "corpus-sme/converted/hist/bible/nt/58phmsme1895.sfm.xml"
  LEEM = "corpus-sme/converted/hist/ficti/En_kort_Tale_i_Lappernes_Spraag.sme.pdf.xml"
  BORG = "corpus-smn/converted/hist_orig/ficti/borg1861.pdf.xml"
  KILDIN = "corpus-sjd/converted/facta/saamkill/pippipresentation.txt.xml"
  KVEN = "corpus-fkv/converted/bible/nt/johannes_3_16.doc.xml"
  LULE = "corpus-smj/converted/hist/news/laakkaamus_samita/lakkamus_samita_3_1906.pdf.xml"
  SKOLT = "corpus-sms/converted/facta/lundui.fi/perinnetalo.pdf.xml"
  MEANKIELI = "corpus-fit/converted/news/haparandabladet/tyst_protest_mot_bomber_6.5.pdf.xml"

  def test_the_1895_bible_book_header_and_paragraphs
    parsed = parse(PHM, urn: "urn:x:phm")
    assert_equal "sme", parsed.language
    assert_equal "Bibal daihe Basse čala mi sistes doalla boares ja ođđa testamenta kanonalaš girjid", parsed.title
    meta = parsed.metadata
    assert_equal 1895, meta["year"]
    assert_equal "hist", meta["genre"]
    assert_equal "Norges Finnemisjon", meta["publisher"]
    assert_equal "friis", meta["orthography"]
    assert_equal "license:standard", meta["availability"]
    assert_equal "standard", meta["conversion"]
    refute meta.key?("original_url"), "58PHMSME1895.SFM is a file name, not provenance"
    assert_equal(%w[urn:x:phm:1 urn:x:phm:2 urn:x:phm:3], parsed.passages.map { |p| p[:urn] })
    assert_equal({ "type" => "title" }, parsed.passages.first[:annotations])
    assert_equal "Basse Paulus girje Filemoni.", parsed.passages.first[:text]
    assert parsed.passages.last[:text].end_with?("Min Hærramek Jesus Kristus arbmo lekus din vuoiŋain! Amen.")
  end

  def test_a_declared_language_is_believed_per_paragraph
    leem = parse(LEEM)
    assert_equal 1757, leem.metadata["year"]
    assert_equal "ocr", leem.metadata["conversion"]
    assert_equal ["dan"], leem.metadata["declared_languages"]
    assert_equal %w[dan sme], leem.passages.map { |p| p[:language] }.uniq.sort
    borg = parse(BORG)
    assert_equal "Enare-lappska sagor", borg.title
    assert_equal %w[fin smn swe], borg.passages.map { |p| p[:language] }.uniq.sort
    swedish = borg.passages.find { |p| p[:text] == "Edvard Wilhelm Borg, upp-tecknat ur" }
    assert_equal "swe", swedish[:language]
    refute swedish[:annotations].key?("lang_guess")
  end

  # The guesser's verdicts on an undeclared language never become a
  # passage language: the Kildin page keeps sjd throughout, the verdict
  # rides "lang_guess".
  def test_an_undeclared_guess_rides_the_annotation_only
    kildin = parse(KILDIN)
    assert_equal ["sjd"], kildin.passages.map { |p| p[:language] }.uniq
    first = kildin.passages.first
    assert_equal "Пуэдтӭ тӣррвэнҍ о̄дт са̄мь кырьй вэ̄зхэллмушша:", first[:text]
    assert_equal "mns", first[:annotations]["lang_guess"]
    assert_equal ["Элизабет Шеллер", "Александра Антонова"], kildin.metadata["authors"]
    assert_equal 2014, kildin.metadata["year"]
    assert_equal "Tromsø", kildin.metadata["place"]
    assert_equal "Са̄мь кӣл са̄йй", kildin.metadata["collection"]
    lule = parse(LULE)
    assert_equal ["smj"], lule.passages.map { |p| p[:language] }.uniq
    assert_includes lule.passages.filter_map { |p| p[:annotations]["lang_guess"] }, "ron"
    assert_nil lule.title, "the 1906 issue's header title is empty"
  end

  def test_translation_metadata_and_a_web_provenance
    kven = parse(KVEN)
    meta = kven.metadata
    assert_equal ["Terje Aaronsen"], meta["translators"]
    assert_equal "nob", meta["translated_from"]
    assert_equal "free", meta["availability"]
    assert_equal 2006, meta["year"]
    refute meta.key?("submitter"), "the submitter's address is never carried"
    refute parse(MEANKIELI).metadata.key?("original_url"), "a local working path is not provenance"
  end

  def test_empty_paragraphs_keep_their_number_and_mint_nothing
    skolt = parse(SKOLT, urn: "urn:x:s")
    assert_equal [{ urn: "urn:x:s:18", language: "sms", text: "Ivgobahta", annotations: {} }], skolt.passages
  end

  def test_whitespace_collapses_and_a_byte_order_mark_goes
    Dir.mktmpdir do |dir|
      path = File.join(dir, "x.xml")
      File.write(path, "<document xml:lang=\"smn\"><header><title/></header><body>" \
                       "<p>﻿Hiller  <em type=\"italic\">lii</em>\n eurooplâš</p></body></document>")
      parsed = Nabu::Adapters::GiellaltXmlParser.new.parse(path, urn: "urn:x", fallback_language: "smn")
      assert_equal(["Hiller lii eurooplâš"], parsed.passages.map { |p| p[:text] })
    end
  end

  def test_malformed_xml_and_a_foreign_root_are_parse_errors
    Dir.mktmpdir do |dir|
      bad = File.join(dir, "bad.xml")
      File.write(bad, "<document><body><p>x</body></document>")
      assert_raises(Nabu::ParseError) { Nabu::Adapters::GiellaltXmlParser.new.parse(bad, urn: "u", fallback_language: "sme") }
      tei = File.join(dir, "tei.xml")
      File.write(tei, "<TEI><text/></TEI>")
      assert_raises(Nabu::ParseError) { Nabu::Adapters::GiellaltXmlParser.new.parse(tei, urn: "u", fallback_language: "sme") }
    end
  end
end
