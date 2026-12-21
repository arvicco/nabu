# frozen_string_literal: true

require "test_helper"

# The geste-tei parser family: J.-B. Camps's Geste corpus of chansons de
# geste (TEI P5, the corpus's own ODD). One <l> in <body> is one passage;
# the reading text is the edited layer (a <choice> reads its expan/reg/corr),
# words joined by the corpus's own elision and punctuation encoding; the
# <w> lemma/pos/msd annotation rides as tokens. Fixtures:
# test/fixtures/geste/README.md.
class GesteTeiParserTest < Minitest::Test
  FIXTURES = Nabu::TestSupport.fixtures("geste")

  def parse(relative)
    Nabu::Adapters::GesteTeiParser.new.text(File.join(FIXTURES, relative))
  end

  def line(result, citation)
    result.lines.find { |entry| entry.citation == citation } or flunk "no line #{citation}"
  end

  # -- the reading text ------------------------------------------------------

  def test_one_passage_per_body_line_cited_by_its_own_number
    result = parse("xml_gold/ed_GarLorrBe2.xml")
    assert_equal 14, result.lines.size
    assert_equal (1..14).map(&:to_s), result.lines.map(&:citation)
    assert_equal "Cil li respont deu merci belement", line(result, "1").text
    assert_equal "1", line(result, "1").annotations["laisse"]
    assert_equal "2", line(result, "7").annotations["laisse"]
  end

  def test_abbreviations_read_their_expansion_and_elisions_join
    result = parse("xml_gold/ed_GarLorrBe2.xml")
    assert_equal "Io et mes freres Begues al cors uaillant", line(result, "2").text
    assert_equal ".IJ. en sunt mort a ce commencement", line(result, "4").text,
                 "an agglutinated pair stays two words; <ex> letters read through"
    assert_equal "Begues mes frere ocist l'un uoirement", line(result, "5").text,
                 "rend=elision earns the apostrophe the bytes leave implicit (upstream's own export rule)"
  end

  def test_the_allographetic_transcription_reads_the_entities_editorial_side
    result = parse("xml_gold/transcr_GarLorr_X.xml")
    assert_equal 40, result.lines.size
    assert_equal "devant vaunuble a Rigaus siege mis", line(result, "1").text,
                 "the DTD entities expand; <choice> reads reg/expan, manuscript punctuation (pc orig) drops"
    assert_equal "— Ont il bien jent? ce dit l'empereriz.", line(result, "2").text,
                 "e + &tilde1-nasale-m; (m) + &p-barré-per; (per) + er + i + z"
  end

  def test_supplied_quotes_and_a_standalone_abbreviation_read_verbatim
    result = parse("xml_silver/ed_CroisBaudriM2.xml")
    assert_equal 145, result.lines.size
    assert_equal "— Voire, dist l'emꝑ., «ne m'en puis esclairier.»", line(result, "1").text
    assert_equal "Puis a fait Menuiax Godefroi acointier", line(result, "2").text, "the editor's note drops"
  end

  def test_apparatus_lines_numbers_and_separate_apostrophes
    result = parse("xml_silver/ed_OtinG_pos.xml")
    assert_equal "S'orra la flor de la geste vaillant", line(result, "3").text
    assert_equal "Des .XII. pers, qui s'entramerent tant.", line(result, "5").text,
                 "a <num> reads glued, the elided word takes the supplied apostrophe"
    lem = line(result, "1")
    assert_equal "Qui veust oïr chançon de biau semblant,", lem.text
    assert_equal({ "laisse" => "I", "app" => "lem", "wit" => "a" }, lem.annotations)
    rdg = line(result, "20")
    assert_equal "Ki volt oïr chançun de beau semblant,", rdg.text
    assert_equal({ "laisse" => "I", "app" => "rdg", "wit" => "b" }, rdg.annotations,
                 "a variant witness's own lines are passages of their own, labeled")
    assert_equal 31, result.lines.size, "19 base lines + 12 lines of the witness b opening"
  end

  # -- tokens ----------------------------------------------------------------

  def test_tokens_carry_form_lemma_pos_and_msd
    tokens = line(parse("xml_gold/ed_GarLorrBe2.xml"), "1").annotations.fetch("tokens")
    assert_equal 6, tokens.size
    assert_equal({ "form" => "Cil", "lemma" => "cel", "pos" => "PROdem", "msd" => "NOMB.=s|GENRE=m|CAS=n" },
                 tokens.first)
    assert_equal({ "form" => "respont", "lemma" => "respondre", "homonym" => "1", "pos" => "VERcjg",
                   "msd" => "MODE=ind|TEMPS=pst|PERS.=3|NOMB.=s" }, tokens[2],
                 "the homonym index splits off so lemma search meets the headword")
  end

  def test_a_contraction_lemma_strips_each_parts_homonym_index
    tokens = line(parse("xml_gold/ed_GarLorrBe2.xml"), "2").annotations.fetch("tokens")
    al = tokens.find { |token| token["form"] == "al" }
    assert_equal({ "form" => "al", "lemma" => "a+le", "lemma_raw" => "a3+le", "pos" => "PRE.DETdef",
                   "msd" => "NOMB.=s|GENRE=m|CAS=r" }, al)
  end

  def test_empty_lemma_attributes_mint_no_tokens
    result = parse("xml_silver/ed_OtinG_pos.xml")
    assert(result.lines.none? { |entry| entry.annotations.key?("tokens") })
    assert(parse("xml_silver/ed_CroisBaudriM2.xml").lines.none? { |entry| entry.annotations.key?("tokens") })
  end

  # -- the header ------------------------------------------------------------

  def test_header_mines_titles_work_number_dates_places_and_languages
    meta = parse("xml_gold/ed_GarLorrBe2.xml").meta
    assert_equal "Garin le Lorrain", meta["title"]
    assert_equal "Extraits du ms. de Berne 113: numérisation de l'édition Bertoni", meta["title_sub"]
    assert_equal "ed", meta["type"]
    assert_equal "5643", meta["jonas"]
    assert_equal ["Giulio Bertoni"], meta["editors"]
    assert_equal({ "not_before" => 1175, "not_after" => 1200, "raw" => "1175-1200", "resp" => "DEAF",
                   "cert" => "unknown", "type" => "dateComposition" }, meta["composition_date"])
    assert_equal({ "not_before" => 1280, "not_after" => 1300, "raw" => "fin XIIIe", "resp" => "#DEAF",
                   "cert" => "unknown", "type" => "dateManuscrit" }, meta["manuscript_date"])
    assert_equal "traits champ. et pic", meta["composition_place"]
    assert_equal [{ "ident" => "fro", "usage" => 100 }], meta["languages"]
    assert_equal "Berne, Burgerbibliothek, 113", meta["manuscript"]
    assert_equal %w[http://creativecommons.org/publicdomain/mark/1.0/ http://creativecommons.org/licenses/by-sa/4.0/],
                 meta["licences"]
  end

  def test_an_untyped_creation_date_is_the_fallback_and_languages_rank_by_usage
    meta = parse("xml_silver/ed_OtinG_pos.xml").meta
    assert_nil meta["manuscript_date"]
    assert_equal({ "not_before" => 1250, "not_after" => 1270,
                   "raw" => "Pas beaucoup posterieure à la première moitié du XIIIe siècle",
                   "resp" => "#Guessard #Michelant", "cert" => "medium" }, meta["composition_date"])
    assert_equal(%w[fro xno wln], meta["languages"].map { |language| language["ident"] })
    assert_equal "Inconnue", meta["composition_place"]
  end

  def test_an_anglo_norman_file_declares_its_language
    meta = parse("xml_silver/ed_CroisBaudriM2.xml").meta
    assert_equal [{ "ident" => "xno", "usage" => 100 }], meta["languages"]
    assert_equal "anglo-normand", meta["composition_place"]
  end

  def test_malformed_xml_is_a_parse_error
    Dir.mktmpdir do |dir|
      path = File.join(dir, "broken.xml")
      File.write(path, "<TEI><text><body><l>")
      error = assert_raises(Nabu::ParseError) { Nabu::Adapters::GesteTeiParser.new.text(path) }
      assert_match(/broken\.xml/, error.message)
    end
  end
end
