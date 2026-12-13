# frozen_string_literal: true

require "test_helper"
require "stringio"

# Nabu::Adapters::AgdtXmlParser: the release XML of the Perseus Ancient
# Greek and Latin Dependency Treebank (github.com/PerseusDL/treebank_data,
# v2.1 — <treebank cts> / <header> / <body> / <sentence> / <word/>).
# Fixtures: trimmed real v2.1 files, test/fixtures/perseus-latin-treebank.
class AgdtXmlParserTest < Minitest::Test
  PARSER = Nabu::Adapters::AgdtXmlParser
  TEXTS = File.join(Nabu::TestSupport.fixtures("perseus-latin-treebank"), "v2.1", "Latin", "texts")
  CAESAR = File.join(TEXTS, "phi0448.phi001.perseus-lat1.tb.xml")
  TACITUS = File.join(TEXTS, "phi1351.phi005.perseus-lat1.tb.xml")
  VULGATE = File.join(TEXTS, "tlg0031.tlg027.perseus-lat1.tb.xml")
  GREEK = File.join(Nabu::TestSupport.fixtures("perseus-latin-treebank"), "v2.1", "Greek", "texts",
                    "tlg0540.tlg015.perseus-grc1.tb.xml")
  URN = "urn:cts:latinLit:phi0448.phi001.perseus-lat1.tb"

  def caesar(**)
    PARSER.new.parse(CAESAR, urn: URN, language: "lat", **)
  end

  # -- the header ----------------------------------------------------------------

  def test_header_reads_the_root_and_the_bibliographic_record
    header = PARSER.header(CAESAR)
    assert_equal "urn:cts:latinLit:phi0448.phi001.perseus-lat1.tb", header.cts
    assert_equal "la", header.lang
    assert_equal "2.1", header.version
    assert_equal "aldt", header.format
    assert_equal "7 April 2015", header.release_date
    assert_equal "Guidelines for the Syntactic Annotation of Latin Treebanks (v. 1.3)", header.annotation_scheme
    assert_equal "Gaius Iulius Caesar", header.bibl["author"]
    assert_equal "T. Rice Holmes", header.bibl["editor"]
    assert_equal "1914", header.bibl["date"]
    assert_equal "Oxford", header.bibl["pubPlace"]
    assert_equal "De bello Gallico, 2.1-2.3; 2.5; 2.7; 2.9; 2.14-2.18; 2.32-2.33", header.bibl["biblScope"]
    assert_includes header.responsibilities, "Tufts students — annotators of the text"
  end

  def test_header_of_a_greek_file_names_its_language
    assert_equal "grc", PARSER.header(GREEK).lang
  end

  def test_empty_bibliographic_fields_are_absent
    bibl = PARSER.header(TACITUS).bibl
    assert_equal "Cornelius Tacitus", bibl["author"]
    refute bibl.key?("biblScope"), "an empty <biblScope/> is no value"
  end

  # -- sentences ----------------------------------------------------------------

  def test_one_passage_per_sentence_with_the_sentence_id_urn
    document = caesar
    assert_equal %w[1 2 3 4].map { "#{URN}:#{_1}" }, document.passages.map(&:urn)
    assert_equal [0, 1, 2, 3], document.passages.map(&:sequence)
    assert(document.passages.all? { _1.language == "lat" })
  end

  def test_the_subdoc_is_the_citation
    assert_equal ["2.1"], caesar.passages.map { _1.annotations["citation"] }.uniq
  end

  def test_an_empty_subdoc_leaves_no_citation
    document = PARSER.new.parse(TACITUS, urn: "u", language: "lat")
    assert(document.passages.none? { _1.annotations.key?("citation") })
  end

  # -- the surface --------------------------------------------------------------

  def test_hyphenated_enclitics_join_the_word_before_and_punctuation_glues_left
    text = caesar.passages.first.text
    assert_match(/\ACum esset Caesar in citeriore Gallia in hibernis, ita uti supra demonstravimus, /, text)
    assert_includes text, "litterisque item Labieni"
  end

  # Sallust, Cat. 1.4 "virtus clara aeternaque habetur", as the unrevised
  # file tokenizes it (sentence 3: "virtus clara que aeterna habetur").
  def test_bare_enclitics_join_the_following_word_when_the_file_places_them_first
    tokens = [{ "form" => "clara" }, { "form" => "que", "lemma" => "que1" }, { "form" => "aeterna" },
              { "form" => "habetur" }]
    assert_equal "clara aeternaque habetur", PARSER.surface(tokens, enclitics_precede: true)
    assert_equal "claraque aeterna habetur", PARSER.surface(tokens, enclitics_precede: false)
  end

  def test_artificial_tokens_ride_the_tree_but_never_the_text
    passage = PARSER.new.parse(VULGATE, urn: "u", language: "lat").passages.find { _1.urn == "u:4" }
    assert_equal "tempus enim prope est.", passage.text
    elliptic = passage.annotations["tokens"].find { _1["artificial"] }
    assert_equal({ "id" => "6", "insertion_id" => "004e", "form" => "[0]", "artificial" => "elliptic",
                   "relation" => "PRED", "head" => "0" }, elliptic)
  end

  # -- tokens and lemmas -------------------------------------------------------------

  def test_tokens_keep_every_upstream_attribute_with_the_homograph_split
    token = caesar.passages.first.annotations["tokens"][1]
    assert_equal({ "id" => "2", "form" => "esset", "lemma" => "sum", "postag" => "v3sisa---",
                   "relation" => "ADV", "cite" => "urn:cts:latinLit:phi0448.phi001:2.1", "head" => "1",
                   "lemma_homograph" => "1", "lemma_upstream" => "sum1" }, token)
  end

  def test_the_enclitic_lemma_loses_its_hyphen_and_keeps_the_upstream_value
    que = caesar.passages.first.annotations["tokens"].find { _1["form"] == "-que" }
    assert_equal "que", que["lemma"]
    assert_equal "-que", que["lemma_upstream"], "Caes. Gal. 2.1 lemmatizes this one without an index"
  end

  def test_a_lemma_without_a_homograph_index_is_kept_as_is
    token = PARSER.new.parse(TACITUS, urn: "u", language: "lat").passages.first.annotations["tokens"].first
    assert_equal "initium", token["lemma"]
    refute token.key?("lemma_upstream")
  end

  def test_punctuation_and_placeholder_lemmas_leave_the_lemma_lane
    tokens = caesar.passages.flat_map { _1.annotations["tokens"] }
    assert_equal [",", "comma1"], tokens.select { _1["form"] == "," }.map { _1["lemma_placeholder"] }.uniq.sort
    assert(tokens.select { _1["postag"].to_s.start_with?("u") }.none? { _1.key?("lemma") })
    quote = PARSER.new.parse(VULGATE, urn: "u", language: "lat").passages
                  .find { _1.urn == "u:13" }.annotations["tokens"].first
    assert_equal "'", quote["form"]
    refute quote.key?("lemma"), "a quotation mark with an empty postag is punctuation by its form"
    assert_equal "QUOTE1", quote["lemma_placeholder"]
  end

  def test_an_empty_lemma_mints_no_lemma
    passage = PARSER.new.parse(VULGATE, urn: "u", language: "lat").passages.find { _1.urn == "u:29" }
    quae = passage.annotations["tokens"].find { _1["form"] == "quae" }
    refute quae.key?("lemma")
    assert_equal "angelo ecclesiae quae est Ephesi scribe:", passage.text
  end

  def test_screen_lemma_covers_the_hash_homograph_and_the_placeholders
    assert_equal({ "lemma" => "bonum", "lemma_homograph" => "1", "lemma_upstream" => "bonum#1" },
                 PARSER.screen_lemma({ "lemma" => "bonum#1" }).slice("lemma", "lemma_homograph", "lemma_upstream"))
    assert_equal({ "lemma_placeholder" => "other" }, PARSER.screen_lemma({ "lemma" => "other" }))
  end

  # -- errors and streaming ---------------------------------------------------------

  def test_a_sentence_without_an_id_is_a_parse_error
    xml = '<treebank xml:lang="la"><body><sentence><word id="1" form="a" lemma="a"/></sentence></body></treebank>'
    error = assert_raises(Nabu::ParseError) do
      PARSER.new.parse(StringIO.new(xml), urn: "u", language: "lat", canonical_path: "x.xml")
    end
    assert_match(/x\.xml.*id/, error.message)
  end

  def test_malformed_xml_is_a_parse_error
    assert_raises(Nabu::ParseError) do
      PARSER.new.parse(StringIO.new("<treebank><body><sentence id='1'>"), urn: "u", language: "lat",
                                                                          canonical_path: "x.xml")
    end
  end

  def test_the_reader_never_builds_a_dom
    source = File.read(File.expand_path("../../lib/nabu/adapters/agdt_xml_parser.rb", __dir__))
    refute_match(/Nokogiri::XML\(|Nokogiri::XML::Document/, source, "files reach 20 MB: Reader only")
  end
end
