# frozen_string_literal: true

require "test_helper"
require "digest"
require "stringio"
require "tempfile"

# EpidocParser unit tests against the real Perseus fixtures (P2-2). The four
# editions cover the parser's hard cases: flat single-level line citation
# (Homeric Hymns 13/14), nested chapter/verse citation (2 John), and a
# structural non-citeable div wrapping flat line citation (Ausonius).
#
# P6-1 adds the structural-retry cases: the Iliad (refsDecl unit "line"/"book"
# vs body subtype "Book" — a case mismatch the CapiTainS subtype convention
# cannot see) and Nicomachus (refsDecl units "book"/"section" vs body subtype
# "chapter" — a renamed label). Both recover via the replacementPattern xpath.
class EpidocParserTest < Minitest::Test
  FIXTURES = File.expand_path("../fixtures/perseus", __dir__)
  FIRST1K_FIXTURES = File.expand_path("../fixtures/first1k", __dir__)

  HH13_PATH = File.join(FIXTURES, "greekLit/data/tlg0013/tlg013/tlg0013.tlg013.perseus-grc2.xml")
  HH14_PATH = File.join(FIXTURES, "greekLit/data/tlg0013/tlg014/tlg0013.tlg014.perseus-grc2.xml")
  JOHN2_PATH = File.join(FIXTURES, "greekLit/data/tlg0031/tlg024/tlg0031.tlg024.perseus-grc2.xml")
  AUSONIUS_PATH = File.join(FIXTURES, "latinLit/data/stoa0045/stoa013/stoa0045.stoa013.perseus-lat2.xml")
  ILIAD_PATH = File.join(FIXTURES, "greekLit/data/tlg0012/tlg001/tlg0012.tlg001.perseus-grc2.xml")
  NICOMACHUS_PATH = File.join(FIRST1K_FIXTURES, "greekLit/data/tlg0358/tlg001/tlg0358.tlg001.1st1K-grc1.xml")

  HH13_URN = "urn:cts:greekLit:tlg0013.tlg013.perseus-grc2"
  HH14_URN = "urn:cts:greekLit:tlg0013.tlg014.perseus-grc2"
  JOHN2_URN = "urn:cts:greekLit:tlg0031.tlg024.perseus-grc2"
  AUSONIUS_URN = "urn:cts:latinLit:stoa0045.stoa013.perseus-lat2"
  ILIAD_URN = "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2"
  NICOMACHUS_URN = "urn:cts:greekLit:tlg0358.tlg001.1st1K-grc1"

  def parser
    Nabu::Adapters::EpidocParser.new
  end

  def parse_hh13
    parser.parse(HH13_PATH, urn: HH13_URN, language: "grc", title: "Hymn 13 To Demeter")
  end

  def parse_hh14
    parser.parse(HH14_PATH, urn: HH14_URN, language: "grc", title: "Hymn 14 to the Mother of the Gods")
  end

  def parse_john2
    parser.parse(JOHN2_PATH, urn: JOHN2_URN, language: "grc", title: "2 John")
  end

  def parse_ausonius
    parser.parse(AUSONIUS_PATH, urn: AUSONIUS_URN, language: "lat", title: "Genethliacon ad Ausonium Nepotem")
  end

  # --- HH13: minimal flat line citation ------------------------------------

  def test_hh13_document_fields
    doc = parse_hh13

    assert_equal HH13_URN, doc.urn
    assert_equal "grc", doc.language
    assert_equal "Hymn 13 To Demeter", doc.title
    assert_equal HH13_PATH, doc.canonical_path
  end

  def test_hh13_passages_urns_and_sequence
    doc = parse_hh13

    assert_equal 3, doc.size
    assert_equal ["#{HH13_URN}:1", "#{HH13_URN}:2", "#{HH13_URN}:3"], doc.passages.map(&:urn)
    assert_equal [0, 1, 2], doc.passages.map(&:sequence)
  end

  def test_hh13_text_extraction
    doc = parse_hh13

    assert_includes doc.passages[0].text, "Δημήτηρ"
    # Line 2 has no mixed content: exact match proves whitespace handling
    # (trailing space in the fixture stripped, nothing else touched).
    assert_equal "αὐτὴν καὶ κούρην, περικαλλέα Περσεφόνειαν.", doc.passages[1].text
    doc.passages.each do |passage|
      assert_equal "grc", passage.language
      assert_empty passage.annotations
      refute_match(/\s\s/, passage.text, "whitespace runs must be collapsed")
      assert_equal passage.text, passage.text.strip
    end
  end

  def test_hh13_text_normalized_is_the_minted_search_form
    doc = parse_hh13

    doc.passages.each do |passage|
      assert_equal Nabu::Normalize.search_form(passage.text, language: "grc"),
                   passage.text_normalized
    end
    # Boundary-minted (P6-4): marks stripped + downcased ("Δημήτηρ’" → "δημητηρ’").
    assert_includes doc.passages[0].text_normalized, "δημητηρ"
    # Final sigma normalizes: line 3 ends "ἀοιδῆς." → "αοιδησ."
    assert_includes doc.passages[2].text_normalized, "αοιδησ"
  end

  def test_hh13_parses_from_an_open_io
    doc = File.open(HH13_PATH) { |io| parser.parse(io, urn: HH13_URN, language: "grc") }

    assert_equal 3, doc.size
    assert_equal HH13_PATH, doc.canonical_path # picked up from IO#path
  end

  def test_io_without_path_requires_canonical_path
    io = StringIO.new(File.read(HH13_PATH))

    assert_raises(ArgumentError) { parser.parse(io, urn: HH13_URN, language: "grc") }

    io.rewind
    doc = parser.parse(io, urn: HH13_URN, language: "grc", canonical_path: HH13_PATH)

    assert_equal 3, doc.size
  end

  # --- HH14: second document of the same scheme -----------------------------

  def test_hh14_passage_count_matches_the_fixture
    doc = parse_hh14

    # The fixture contains exactly six <l> elements, n="1".."6".
    assert_equal 6, doc.size
    assert_equal (1..6).map { |n| "#{HH14_URN}:#{n}" }, doc.passages.map(&:urn)
    assert_equal (0..5).to_a, doc.passages.map(&:sequence)
    assert_includes doc.passages[1].text, "Μοῦσα λίγεια"
  end

  # --- 2 John: two-level chapter/verse citation ------------------------------

  def test_2john_two_level_citation
    doc = parse_john2

    assert_equal 13, doc.size
    assert_equal (1..13).map { |n| "#{JOHN2_URN}:1.#{n}" }, doc.passages.map(&:urn)
    assert_equal (0..12).to_a, doc.passages.map(&:sequence)
  end

  def test_2john_text_extraction_collapses_internal_whitespace
    doc = parse_john2
    first = doc.passages.first

    # The verse text spans multiple physical lines in the fixture; internal
    # runs must collapse to single spaces and the <milestone unit="para"/> at
    # the start must not leave leading whitespace.
    assert first.text.start_with?("Ο ΠΡΕΣΒΥΤΕΡΟΣ")
    assert_includes first.text, "καὶ τοῖς τέκνοις αὐτῆς, οὓς ἐγὼ ἀγαπῶ ἐν ἀληθείᾳ"
    refute_match(/\s\s/, first.text)

    verse7 = doc.passages.find { |p| p.urn.end_with?(":1.7") }

    assert_includes verse7.text, "ἀντίχριστος"
  end

  # --- Ausonius: flat line citation despite a structural section div --------

  def test_ausonius_lines_are_cited_flat_ignoring_the_section_div
    doc = parse_ausonius

    assert_equal 28, doc.size
    # The div[@subtype="section" n="21"] is structural, NOT a citation level:
    # per the refsDecl, lines are cited by @n alone (":1", not ":21.1").
    assert_equal (1..28).map { |n| "#{AUSONIUS_URN}:#{n}" }, doc.passages.map(&:urn)
    assert_equal "carmina prima tibi eum iam puerilibus annis", doc.passages.first.text
    assert_equal "lat", doc.language
    assert(doc.passages.all? { |p| p.language == "lat" })
  end

  # --- Iliad: structural retry from the refsDecl xpath (P6-1) ---------------
  #
  # The Iliad declares book.line citation but labels its book divs
  # subtype="Book" — the CapiTainS subtype-matching convention (case-sensitive
  # by upstream contract) never sees them, so the legacy pass fails with a
  # depth mismatch. The replacementPattern xpath
  # (/tei:body/tei:div/tei:div[@n='$1']//tei:l[@n='$2']) states the real
  # structure; the structural retry honors it.

  def parse_iliad
    parser.parse(ILIAD_PATH, urn: ILIAD_URN, language: "grc", title: "Iliad")
  end

  ILIAD_SUFFIXES = ((1..10).map { |n| "1.#{n}" } + (607..611).map { |n| "1.#{n}" } +
                    (1..19).map { |n| "2.#{n}" }).freeze

  def test_iliad_parses_with_book_line_urns
    doc = parse_iliad

    assert_equal 34, doc.size
    assert_equal ILIAD_SUFFIXES.map { |s| "#{ILIAD_URN}:#{s}" }, doc.passages.map(&:urn)
    assert_equal (0..33).to_a, doc.passages.map(&:sequence)
  end

  def test_iliad_text_spot_checks
    doc = parse_iliad
    by_suffix = doc.passages.to_h { |p| [p.urn.sub("#{ILIAD_URN}:", ""), p] }

    # Il. 1.1 — the most famous line of Greek literature.
    assert_includes by_suffix.fetch("1.1").text, "μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος"
    # Book boundary: 1.611 is the last line of book 1, 2.1 the first of book 2.
    assert_includes by_suffix.fetch("1.611").text, "ἔνθα καθεῦδʼ ἀναβάς"
    assert_includes by_suffix.fetch("2.1").text, "ἄλλοι μέν ῥα θεοί"
    # 2.8 sits inside a <q> wrapper: the descendant axis (//tei:l) must reach
    # lines nested below non-div intermediates.
    assert_includes by_suffix.fetch("2.8").text, "βάσκʼ ἴθι οὖλε ὄνειρε"
  end

  def test_iliad_urns_and_texts_are_stable_across_two_parses
    first = parse_iliad
    second = parse_iliad

    assert_equal first.passages.map(&:urn), second.passages.map(&:urn)
    assert_equal first.passages.map(&:text), second.passages.map(&:text)
  end

  # --- Nicomachus: renamed subtype labels, same structural recovery ---------
  #
  # tlg0358 declares book.section but labels its book divs subtype="chapter".
  # The xpath (div[@n='$1']/div[@n='$2']) recovers the two-level citation.
  def test_nicomachus_recovers_book_section_urns_from_the_xpath
    doc = parser.parse(NICOMACHUS_PATH, urn: NICOMACHUS_URN, language: "grc")

    assert_equal ["#{NICOMACHUS_URN}:1.1", "#{NICOMACHUS_URN}:2.1"], doc.passages.map(&:urn)
    assert_includes doc.passages[0].text, "Οἱ παλαιοὶ καὶ πρῶτοι μεθοδεύσαντες"
    assert_includes doc.passages[1].text, "Ἐπειδὴ στοιχεῖον λέγεται"
  end

  # --- the xpath binds fewer components than the matchPattern has groups -----
  #
  # Perseus' 2026-12 English of Cicero's letters cites each letter by one id
  # ("1_5"), but the matchPattern validating it nests optional groups for the
  # appendix ids: "([0-9]+_[0-9]+[a-z]?(_[0-9]+(_[0-9]+)?)?)" counts three
  # groups while the replacementPattern binds $1 alone. The Topica's Latin
  # declares "(\w+).(\w+)" over an xpath binding $1 alone (and its
  # citeStructure one level, section). The xpath is what a resolver
  # evaluates; the retry cites by the components it binds.
  STRUCTURAL_FIXTURES = File.join(FIXTURES, "structural/data/phi0474")
  ATTICUS_ENG_URN = "urn:cts:latinLit:phi0474.phi057.perseus-eng2"
  TOPICA_URN = "urn:cts:latinLit:phi0474.phi042.perseus-lat2"

  def test_nested_optional_groups_do_not_deepen_a_one_component_letter_citation
    doc = parser.parse(File.join(STRUCTURAL_FIXTURES, "phi057/phi0474.phi057.perseus-eng2.xml"),
                       urn: ATTICUS_ENG_URN, language: "eng", division_types: %w[translation edition])

    assert_equal ["#{ATTICUS_ENG_URN}:1_5", "#{ATTICUS_ENG_URN}:1_6"], doc.passages.map(&:urn)
    assert_includes doc.passages[1].text, "The date of my father’s death was the 28th of November."
  end

  def test_a_two_group_match_over_a_one_bind_xpath_cites_by_the_xpath
    doc = parser.parse(File.join(STRUCTURAL_FIXTURES, "phi042/phi0474.phi042.perseus-lat2.xml"),
                       urn: TOPICA_URN, language: "lat")

    assert_equal %w[sigla 1 2].map { |n| "#{TOPICA_URN}:#{n}" }, doc.passages.map(&:urn)
    assert_includes doc.passages[1].text, "maiores nos res scribere ingressos, C. Trebati"
  end

  def test_an_xpath_binding_more_components_than_the_match_declares_still_quarantines
    # String surgery on the Topica: a unit name the body never uses (so the
    # subtype pass finds nothing and the retry runs) over an xpath binding
    # two components where the matchPattern captures one.
    xml = File.read(File.join(STRUCTURAL_FIXTURES, "phi042/phi0474.phi042.perseus-lat2.xml")).sub(
      %r{<cRefPattern.*?</cRefPattern>}m,
      '<cRefPattern n="chapter" matchPattern="(\w+)" ' \
      'replacementPattern="#xpath(/tei:TEI/tei:text/tei:body/tei:div/' \
      "tei:div[@n='$1']/tei:p[@n='$2'])\"/>"
    )

    with_tempfile(xml) do |path|
      error = assert_raises(Nabu::ParseError) { parser.parse(path, urn: TOPICA_URN, language: "lat") }

      assert_match(/replacementPattern binds 2 component\(s\) but matchPattern declares 1/, error.message)
    end
  end

  # --- golden regression (P6-1 frozen-urn safety) ----------------------------
  #
  # The structural retry runs ONLY after the legacy subtype pass has raised:
  # every document that parsed cleanly before P6-1 never reaches it, so its
  # urns AND text must be byte-identical. These digests are the complete
  # passage urn lists and passage texts of all pre-P6-1 perseus/first1k
  # fixtures, captured before the change.
  GOLDEN = {
    HH13_URN => [HH13_PATH, "grc", %w[1 2 3],
                 "19caba25b1a4b8ccaac1587240469058a9f9252ae38946d2397763e5f7e37f38"],
    HH14_URN => [HH14_PATH, "grc", %w[1 2 3 4 5 6],
                 "be6bdb1f79c49353da391528b550c634465332b2ad34d16ca959399dd8e0a0d4"],
    JOHN2_URN => [JOHN2_PATH, "grc", (1..13).map { |n| "1.#{n}" },
                  "2e19e2aef96d11c3a2ff4c5811d364347101e932198b3eabfa9a1cb618318b19"],
    AUSONIUS_URN => [AUSONIUS_PATH, "lat", (1..28).map(&:to_s),
                     "a1bcbf69dbf51d6a221e9f8f4ac5b2f65561c0bffa11ef1975e19f3f943ff9cc"],
    "urn:cts:greekLit:tlg2139.tlg001.1st1K-grc1" => [
      File.join(FIRST1K_FIXTURES, "greekLit/data/tlg2139/tlg001/tlg2139.tlg001.1st1K-grc1.xml"),
      "grc", %w[1], "42904032df7c28de0fecb6598901dde71f94b1f7b86eec5300dcf7c2382d8c75"
    ],
    "urn:cts:greekLit:tlg1126.tlg003.1st1K-grc1" => [
      File.join(FIRST1K_FIXTURES, "greekLit/data/tlg1126/tlg003/tlg1126.tlg003.1st1K-grc1.xml"),
      "grc", %w[1], "a4c7fcb8ee17f71f7fd22c27a37c9012e2d934d97c60db267ceece9a992349f5"
    ],
    "urn:cts:greekLit:tlg2959.tlg008.opp-grc1" => [
      File.join(FIRST1K_FIXTURES, "greekLit/data/tlg2959/tlg008/tlg2959.tlg008.opp-grc1.xml"),
      "grc", %w[1 2], "03ca17d1ff3e5538511d8ce2d048f9cf60ecbd92e82806de994205ed8b4b5233"
    ]
  }.freeze

  def test_golden_urn_lists_and_texts_of_pre_p6_fixtures_are_byte_identical
    GOLDEN.each do |urn, (path, language, suffixes, text_sha)|
      doc = parser.parse(path, urn: urn, language: language)

      assert_equal suffixes.map { |s| "#{urn}:#{s}" }, doc.passages.map(&:urn),
                   "#{urn}: urn list must be unchanged by the structural retry"
      assert_equal text_sha, Digest::SHA256.hexdigest(doc.passages.map(&:text).join("\n")),
                   "#{urn}: passage texts must be byte-identical"
    end
  end

  # --- genuinely contradictory refsDecl still quarantines --------------------

  def test_refsdecl_contradicting_the_body_still_quarantines_with_a_precise_message
    # String surgery on HH13 (never a hand-written fixture): declare a
    # two-level div/div citation while the body cites flat <l> lines. Neither
    # the subtype convention nor the declared xpath can honor that — the
    # document must stay quarantined, naming both failures.
    xml = File.read(HH13_PATH).sub(
      %r{<cRefPattern.*?</cRefPattern>}m,
      '<cRefPattern n="verse" matchPattern="(\w+).(\w+)" ' \
      'replacementPattern="#xpath(/tei:TEI/tei:text/tei:body/tei:div/' \
      "tei:div[@n='$1']/tei:div[@n='$2'])\"/>"
    )

    with_tempfile(xml) do |path|
      error = assert_raises(Nabu::ParseError) do
        parser.parse(path, urn: HH13_URN, language: "grc")
      end

      assert_includes error.message, File.basename(path)
      assert_match(/no citable passages/i, error.message)
      assert_match(/structural retry/i, error.message)
    end
  end

  # --- Editorial noise --------------------------------------------------------

  def test_note_subtrees_are_dropped_from_passage_text
    # No fixture carries a <note> inside a citation unit, so exercise the
    # dropping rule by string-surgery on a fixture copy (never a hand-written
    # fixture file).
    xml = File.read(HH13_PATH)
              .sub("κούρην,", "κούρην,<note>editorial <bibl>noise</bibl></note>")

    with_tempfile(xml) do |path|
      doc = parser.parse(path, urn: HH13_URN, language: "grc")

      assert_equal "αὐτὴν καὶ κούρην, περικαλλέα Περσεφόνειαν.", doc.passages[1].text
      refute_includes doc.passages[1].text, "noise"
    end
  end

  # --- NFC, belt and braces across all four fixtures -------------------------

  def test_every_passage_of_every_fixture_is_nfc_and_non_empty
    [parse_hh13, parse_hh14, parse_john2, parse_ausonius].each do |doc|
      refute_empty doc.passages
      doc.passages.each do |passage|
        refute_empty passage.text
        assert passage.text.unicode_normalized?(:nfc), "#{passage.urn} text is not NFC"
        assert passage.text_normalized.unicode_normalized?(:nfc), "#{passage.urn} text_normalized is not NFC"
      end
    end
  end

  # --- Error cases -----------------------------------------------------------

  def test_urn_mismatch_raises_parse_error_naming_the_file
    wrong_urn = "urn:cts:greekLit:tlg9999.tlg999.perseus-grc2"
    error = assert_raises(Nabu::ParseError) do
      parser.parse(HH13_PATH, urn: wrong_urn, language: "grc")
    end

    assert_includes error.message, File.basename(HH13_PATH)
    assert_includes error.message, wrong_urn
    assert_includes error.message, HH13_URN # the urn actually found in div[@type="edition"]/@n
  end

  def test_missing_refsdecl_raises_parse_error
    # String-surgery on a fixture copy (never a hand-written fixture file):
    # strip every refsDecl block from the header.
    xml = File.read(HH13_PATH).gsub(%r{<refsDecl.*?</refsDecl>}m, "")

    refute_includes xml, "cRefPattern" # surgery sanity check

    with_tempfile(xml) do |path|
      error = assert_raises(Nabu::ParseError) do
        parser.parse(path, urn: HH13_URN, language: "grc")
      end

      assert_includes error.message, File.basename(path)
      assert_match(/cRefPattern|refsDecl/, error.message)
    end
  end

  def test_malformed_xml_raises_parse_error
    xml = File.read(HH13_PATH)
    truncated = xml[0, xml.index("<l n=\"2\"")] # cut mid-document: unclosed elements

    with_tempfile(truncated) do |path|
      error = assert_raises(Nabu::ParseError) do
        parser.parse(path, urn: HH13_URN, language: "grc")
      end

      assert_includes error.message, File.basename(path)
      assert_match(/malformed XML/i, error.message)
    end
  end

  def test_document_with_zero_citable_units_raises_parse_error
    # Remove every <l> element: structurally valid TEI, but nothing citable.
    xml = File.read(HH13_PATH).gsub(%r{<l n="\d+">.*?</l>}m, "")

    with_tempfile(xml) do |path|
      error = assert_raises(Nabu::ParseError) do
        parser.parse(path, urn: HH13_URN, language: "grc")
      end

      assert_includes error.message, File.basename(path)
      assert_match(/no citable passages/i, error.message)
    end
  end

  # --- Translation divs (P7-4) ------------------------------------------------
  # English editions anchor their body in div[@type="translation"]; acceptance
  # is per-parse via division_types: so composite original-language files that
  # ALSO embed a translation div (3 exist upstream) stay byte-identical under
  # the default ["edition"].

  HH13_ENG_PATH = File.join(FIXTURES, "greekLit/data/tlg0013/tlg013/tlg0013.tlg013.perseus-eng2.xml")
  HH13_ENG_URN = "urn:cts:greekLit:tlg0013.tlg013.perseus-eng2"

  def test_translation_div_is_not_accepted_by_default
    error = assert_raises(Nabu::ParseError) do
      parser.parse(HH13_ENG_PATH, urn: HH13_ENG_URN, language: "eng")
    end
    assert_match(/no div\[@type="edition"\] found/, error.message)
  end

  def test_translation_div_parses_with_division_types
    doc = parser.parse(HH13_ENG_PATH, urn: HH13_ENG_URN, language: "eng",
                                      division_types: %w[translation edition])
    assert_equal HH13_ENG_URN, doc.urn
    assert_equal "eng", doc.language
    assert_equal ["#{HH13_ENG_URN}:1"], doc.passages.map(&:urn)
    assert_includes doc.passages[0].text, "rich-haired Demeter"
  end

  def test_translation_division_types_error_message_names_the_accepted_types
    error = assert_raises(Nabu::ParseError) do
      parser.parse(HH13_PATH, urn: HH13_URN, language: "grc", division_types: ["translation"])
    end
    assert_match(/no div\[@type="translation"\] found/, error.message)
  end

  # --- P4 fallback: legacy pre-P5 TEI (P9-2) ---------------------------------
  #
  # 167 perseus-latin files are pre-P5 TEI: no div[@type="edition"|
  # "translation"], no CTS cRefPattern — citation lives in numbered container
  # divs (<div1 type="book">, plain <div type="book">) and <milestone
  # unit="chapter|section" n="..."/> streams, or (verse) in numbered <lb/>
  # marks, or (flat tractates) in nothing but <p> order. The P4 fallback
  # engages only after the P5 pass raised "no div[...] found" AND the header
  # declares no usable cRefPattern (a P5 doc without an edition div — the
  # first1k commentary class — must keep its exact quarantine message).

  LIVY_PATH = File.join(FIXTURES, "latinLit/data/phi0914/phi0011/phi0914.phi0011.perseus-lat3.xml")
  TACITUS_PATH = File.join(FIXTURES, "latinLit/data/phi1351/phi004/phi1351.phi004.perseus-eng1.xml")
  DIRAE_PATH = File.join(FIXTURES, "latinLit/data/phi0692/phi012/phi0692.phi012.perseus-lat1.xml")
  BOETHIUS_PATH = File.join(FIXTURES, "latinLit/data/stoa0058/stoa028/stoa0058.stoa028.perseus-eng1.xml")

  LIVY_URN = "urn:cts:latinLit:phi0914.phi0011.perseus-lat3"
  TACITUS_URN = "urn:cts:latinLit:phi1351.phi004.perseus-eng1"
  DIRAE_URN = "urn:cts:latinLit:phi0692.phi012.perseus-lat1"
  BOETHIUS_URN = "urn:cts:latinLit:stoa0058.stoa028.perseus-eng1"

  def parse_livy
    parser.parse(LIVY_PATH, urn: LIVY_URN, language: "lat", title: "Ab Urbe Condita, Liber I")
  end

  # Livy: the dominant P4 sub-shape (~64 of the 167) — P5 namespace but a
  # legacy <refState>-only refsDecl; one <div type="book" n="1"> container
  # with <milestone unit="chapter"> / <milestone unit="section"> streams
  # inside. Citation = div @n + milestone components in first-appearance
  # order; chapter milestones clear the deeper section component. The
  # praefatio chapter is n="pr" — non-numeric labels mint as-is.
  LIVY_SUFFIXES = ((1..13).map { |n| "1.pr.#{n}" } + (1..11).map { |n| "1.1.#{n}" } +
                   (1..6).map { |n| "1.2.#{n}" }).freeze

  def test_livy_p4_milestone_citation_mints_book_chapter_section
    doc = parse_livy

    assert_equal 30, doc.size
    assert_equal LIVY_SUFFIXES.map { |s| "#{LIVY_URN}:#{s}" }, doc.passages.map(&:urn)
    assert_equal (0..29).to_a, doc.passages.map(&:sequence)
  end

  def test_livy_p4_text_spot_checks
    doc = parse_livy
    by_suffix = doc.passages.to_h { |p| [p.urn.sub("#{LIVY_URN}:", ""), p] }

    # Praef. 1 — the famous opening of Ab Urbe Condita.
    assert_includes by_suffix.fetch("1.pr.1").text, "facturusne operae pretium sim"
    # Chapter boundary: 1.1.1 starts the Aeneas narrative.
    assert_includes by_suffix.fetch("1.1.1").text, "iam primum omnium satis constat Troia capta"
    assert_includes by_suffix.fetch("1.2.6").text, "Iouem indigetem appellant"
    doc.passages.each do |passage|
      assert_equal "lat", passage.language
      refute_match(/\s\s/, passage.text)
    end
  end

  def test_livy_p4_urns_and_texts_are_stable_across_two_parses
    first = parse_livy
    second = parse_livy

    assert_equal first.passages.map(&:urn), second.passages.map(&:urn)
    assert_equal first.passages.map(&:text), second.passages.map(&:text)
  end

  # Tacitus Histories: true TEI P4 (<TEI.2> DOCTYPE, no namespace), numbered
  # <div1 type="book" n>/<div2 type="chapter" n> containers, undefined ISO
  # entities in text (&aelig; — the DTD is never fetched).
  def test_tacitus_tei2_numbered_div_citation
    doc = parser.parse(TACITUS_PATH, urn: TACITUS_URN, language: "eng")

    assert_equal %w[1.1 1.2 2.1 2.2].map { |s| "#{TACITUS_URN}:#{s}" }, doc.passages.map(&:urn)
    assert_includes doc.passages[0].text, "I BEGIN my work with the time when Servius Galba"
    # Book boundary: 2.1 is the first chapter of book 2.
    assert_includes doc.passages[2].text, "IN a distant part of the world fortune was now preparing"
  end

  def test_tacitus_iso_entities_resolve_and_heads_are_dropped
    doc = parser.parse(TACITUS_PATH, urn: TACITUS_URN, language: "eng")

    # &aelig; must resolve to æ, not vanish (which would fuse "Sarmat rose").
    assert_includes doc.passages[1].text, "the Suevi and the Sarmatæ rose"
    # <head>BOOK I</head> / <head>JANUARY&mdash;MARCH ...</head> are title
    # apparatus, not passage text.
    doc.passages.each do |passage|
      refute_includes passage.text, "BOOK"
      refute_includes passage.text, "JANUARY"
    end
  end

  # Dirae-class verse (Appendix Vergiliana): no divs, no milestones — the
  # poem's lines are numbered <lb n="1"/>..<lb n="26"/> marks. Second ladder
  # rung: per-line citation from the lb stream.
  def test_lb_verse_mints_per_line_citations
    doc = parser.parse(DIRAE_PATH, urn: DIRAE_URN, language: "lat")

    assert_equal (1..26).map { |n| "#{DIRAE_URN}:#{n}" }, doc.passages.map(&:urn)
    assert_includes doc.passages[0].text, "vir bonus et sapiens"
  end

  # Boethius tractates: bare <p> bodies — no citation apparatus at all. Third
  # ladder rung: 1-based <p> ordinals (the first p is empty and mints nothing,
  # so citations start at 2 — ordinals stay faithful to document structure).
  def test_bare_paragraph_body_mints_p_ordinals
    doc = parser.parse(BOETHIUS_PATH, urn: BOETHIUS_URN, language: "eng")

    assert_equal (2..7).map { |n| "#{BOETHIUS_URN}:#{n}" }, doc.passages.map(&:urn)
    assert_includes doc.passages[0].text, "whether Father"
  end

  # A P5 document without an edition div (the first1k commentary class) has a
  # usable cRefPattern: the P4 fallback must DECLINE and re-raise the original
  # error byte-identical — those quarantines are load-bearing reports (P9-1).
  # (test_translation_div_is_not_accepted_by_default above pins the same
  # decline on a real P5 translation file.)
  def test_p4_fallback_declines_p5_documents_with_a_cref_pattern
    error = assert_raises(Nabu::ParseError) do
      parser.parse(HH13_ENG_PATH, urn: HH13_ENG_URN, language: "eng")
    end

    assert_equal "#{HH13_ENG_PATH}: no div[@type=\"edition\"] found", error.message
  end

  # A P4 citation label upstream repeats (the census found 8 such files,
  # e.g. Cato's praefatio div labeled chapter n="1" beside the real chapter
  # 1; Cicero's letters in English repeat three letter divs) no longer costs
  # the document: the numbering rule keeps the repeat as ".2", stated on the
  # document. String surgery on the Livy fixture reproduces the shape: a
  # repeated section milestone n.
  def test_p4_duplicate_citation_labels_keep_the_document_under_the_numbering_rule
    xml = File.read(LIVY_PATH).sub('<milestone n="3" unit="section"/>',
                                   '<milestone n="1" unit="section"/>')

    with_tempfile(xml) do |path|
      doc = parser.parse(path, urn: LIVY_URN, language: "lat")

      urns = doc.passages.map(&:urn)
      assert_equal urns.uniq, urns
      repeat = doc.renumbered_passages.first
      assert_includes urns, repeat["kept_as"]
      assert_equal "#{repeat['id']}.2", repeat["kept_as"]
    end
  end

  # A legacy file where every ladder rung comes up empty stays quarantined
  # with a message naming both failures.
  def test_p4_file_with_no_citable_structure_stays_quarantined
    xml = File.read(BOETHIUS_PATH).gsub(%r{<p>.*?</p>}m, "").gsub(/<lb[^>]*>/, "")

    with_tempfile(xml) do |path|
      error = assert_raises(Nabu::ParseError) do
        parser.parse(path, urn: BOETHIUS_URN, language: "eng")
      end

      assert_includes error.message, File.basename(path)
      assert_match(/no div\[@type=/, error.message)
      assert_match(/P4 retry/, error.message)
      assert_match(/no citable passages/, error.message)
    end
  end

  # --- Inline layers: names, notes, foreign spans, quotations -----------------
  #
  # The leaf text stays byte-identical; what the flattening used to discard
  # (persName/placeName/name with their @key, <note> subtrees, <foreign>
  # @xml:lang spans, <q>/<quote>) rides the passage annotations. Real
  # samples under perseus/inline/ (see the fixture README): the Greek
  # Anthology's per-epigram author attribution (persName @key = the TLG
  # author id) and a Demosthenes translation dense with TGN-keyed and
  # Perseus-gazetteer-keyed placeNames, Loeb notes and spoken <q>s.

  INLINE_FIXTURES = File.join(FIXTURES, "inline/data")
  ANTHOLOGY_PATH = File.join(INLINE_FIXTURES, "tlg7000/tlg001/tlg7000.tlg001.perseus-grc10.xml")
  ANTHOLOGY_URN = "urn:cts:greekLit:tlg7000.tlg001.perseus-grc10"
  OLYNTHIAC_PATH = File.join(INLINE_FIXTURES, "tlg0014/tlg001/tlg0014.tlg001.perseus-eng2.xml")
  OLYNTHIAC_URN = "urn:cts:greekLit:tlg0014.tlg001.perseus-eng2"
  CYPRIA_PATH = File.join(FIXTURES, "strays/data/tlg4036/tlg023/tlg4036.tlg023.cypria-grc1.xml")
  CYPRIA_URN = "urn:cts:greekLit:tlg4036.tlg023.cypria-grc1"

  def parse_anthology
    parser.parse(ANTHOLOGY_PATH, urn: ANTHOLOGY_URN, language: "grc")
  end

  def parse_olynthiac
    parser.parse(OLYNTHIAC_PATH, urn: OLYNTHIAC_URN, language: "eng", division_types: %w[translation edition])
  end

  def passage_at(doc, urn, suffix)
    doc.passages.find { |p| p.urn == "#{urn}:#{suffix}" } or flunk "no passage #{urn}:#{suffix}"
  end

  def test_anthology_epigram_carries_its_author_attribution_as_a_keyed_person
    epigram = passage_at(parse_anthology, ANTHOLOGY_URN, "13.1")

    assert_equal [{ "type" => "person", "text" => "Philippus", "key" => "tlg-1589" }],
                 epigram.annotations["entities"]
    assert_equal [{ "lang" => "lat", "text" => "Philippus" }], epigram.annotations["foreign"]
    refute epigram.annotations.key?("quotes")
    refute epigram.annotations.key?("notes")
  end

  def test_anthology_quotation_rides_the_quotes_layer
    epigram = passage_at(parse_anthology, ANTHOLOGY_URN, "14.3")

    assert_equal [{ "text" => "τίπτε τοι, ὦ τέκος, ἄλγος ἐπέχραεν;" }], epigram.annotations["quotes"]
    assert_equal "tlg-0138", epigram.annotations["entities"].first["key"]
  end

  def test_inline_mining_leaves_the_passage_text_untouched
    epigram = passage_at(parse_anthology, ANTHOLOGY_URN, "13.1")

    assert epigram.text.start_with?("Philippus Πεντάμετρον μόνον Ἰίαίρβ θεὰ Παφίη"), epigram.text
  end

  def test_olynthiac_placenames_keep_surface_and_key_in_document_order
    section = passage_at(parse_olynthiac, OLYNTHIAC_URN, "8")

    assert_equal [
      { "type" => "place", "text" => "Athens", "key" => "perseus,Athens" },
      { "type" => "place", "text" => "Amphipolis", "key" => "perseus,Amphipolis" },
      { "type" => "place", "text" => "Euboea", "key" => "tgn,7002677" },
      { "type" => "place", "text" => "Amphipolis", "key" => "perseus,Amphipolis" }
    ], section.annotations["entities"], "the placeName INSIDE the note belongs to the note, not the text"
  end

  def test_olynthiac_notes_ride_the_notes_layer_and_stay_out_of_the_text
    section = passage_at(parse_olynthiac, OLYNTHIAC_URN, "8")

    assert_equal [{ "text" => "The Athenians took Euboea from the Thebans in 357.", "resp" => "Loeb" }],
                 section.annotations["notes"]
    refute_includes section.text, "The Athenians took"
  end

  def test_foreign_inside_a_note_stays_with_the_note
    section = passage_at(parse_olynthiac, OLYNTHIAC_URN, "20")
    note = section.annotations["notes"].first["text"]

    assert_includes note, "an extraordinary levy or ἐσφορά. Either in 360"
    assert_includes note, "carried a law appropriating to it the whole of the surplus revenue"
    refute section.annotations.key?("foreign"), "foreign spans inside a note are the note's"
  end

  def test_olynthiac_spoken_quotations_keep_their_type
    section = passage_at(parse_olynthiac, OLYNTHIAC_URN, "14")

    assert_equal [{ "text" => "Well,", "type" => "spoken" },
                  { "text" => "why tell us this now?", "type" => "spoken" }], section.annotations["quotes"]
  end

  def test_cite_urn_identifiers_in_n_become_the_entity_ref
    doc = parser.parse(CYPRIA_PATH, urn: CYPRIA_URN, language: "grc")
    entities = doc.passages.flat_map { |p| p.annotations.fetch("entities", []) }

    assert_includes entities, { "type" => "place", "text" => "Σιδῶνι", "ref" => "urn:cite:hmt:place.place71" }
    assert_includes entities, { "type" => "person", "text" => "Ἀλέξανδρος", "ref" => "urn:cite:hmt:pers.pers129" }
  end

  def test_p4_fallback_mines_the_same_inline_layers
    doc = parser.parse(TACITUS_PATH, urn: TACITUS_URN, language: "eng")
    chapter = passage_at(doc, TACITUS_URN, "2.1")
    entities = chapter.annotations["entities"]

    assert_equal({ "type" => "person", "text" => "Titus" }, entities[0])
    assert_equal({ "type" => "place", "text" => "Judæa", "key" => "tgn,7001407" }, entities[1],
                 "undefined ISO entities resolve inside spans as in the text")
    assert_includes chapter.annotations["notes"], { "text" => "TITUS' MISSION TO ROME" }
    refute_includes entities, { "type" => "place", "text" => "ROME", "key" => "perseus,Rome" }
  end

  def test_p4_fallback_places_actium_with_its_gazetteer_key
    doc = parser.parse(TACITUS_PATH, urn: TACITUS_URN, language: "eng")

    assert_includes passage_at(doc, TACITUS_URN, "1.1").annotations["entities"],
                    { "type" => "place", "text" => "Actium", "key" => "perseus,Actium,Acarnania" }
  end

  def test_passages_without_inline_markup_keep_empty_annotations
    parse_hh13.passages.each { |passage| assert_equal({}, passage.annotations) }
  end

  # --- refsDecl scoping (P154) -------------------------------------------------
  # The Patristic Text Archive's header carries the CTS refsDecl plus three
  # cross-reference resolvers (biblical / pta / perseus) whose patterns are
  # URLs; the biblical one's four capture groups used to out-rank the real
  # one-group section scheme and refuse the edition.

  PTA_PATH = File.expand_path("../fixtures/pta/data/pta0001/pta002/pta0001.pta002.pta-grc1.xml", __dir__)
  PTA_URN = "urn:cts:pta:pta0001.pta002.pta-grc1"

  def test_pta_edition_reads_only_the_cts_refsdecl_and_cites_by_section
    header = File.read(PTA_PATH)

    assert_includes header, "bibelwissenschaft.de/bibelstelle" # the resolver decl is really there
    doc = parser.parse(PTA_PATH, urn: PTA_URN, language: "grc")

    assert_equal %W[#{PTA_URN}:1 #{PTA_URN}:2], doc.passages.map(&:urn)
    assert doc.passages.first.text.start_with?("Πάντοτε μὲν ὁ θεῖος ἀπόστολος")
  end

  def test_unlabelled_refsdecl_with_an_xpath_pattern_still_counts
    # The fallback: a header whose CTS decl lost its @n (first1k's split/
    # tree, perseus tlg0007 shape) still cites by its in-document xpath.
    xml = File.read(HH13_PATH).sub('<refsDecl n="CTS">', "<refsDecl>")

    refute_equal File.read(HH13_PATH), xml # surgery sanity check
    with_tempfile(xml) do |path|
      unlabelled = parser.parse(path, urn: HH13_URN, language: "grc").passages

      assert_equal(parse_hh13.passages.map { |p| [p.urn, p.text] }, unlabelled.map { |p| [p.urn, p.text] })
    end
  end

  def test_non_cts_url_resolver_patterns_never_join_the_scheme
    assert Nabu::Adapters::EpidocParser.citation_pattern?(refs_decl_n: "CTS", replacement: "https://x/$1")
    assert Nabu::Adapters::EpidocParser.citation_pattern?(
      refs_decl_n: "NTS", replacement: "#xpath(/tei:TEI/tei:text/tei:body/tei:div/tei:div[@n='$1'])"
    )
    assert Nabu::Adapters::EpidocParser.citation_pattern?(
      refs_decl_n: nil, replacement: "#xpath(/tei:TEI/tei:text/tei:body/tei:div/tei:l[@n='$1'])"
    )
    refute Nabu::Adapters::EpidocParser.citation_pattern?(
      refs_decl_n: nil, replacement: "https://www.bibelwissenschaft.de/bibelstelle/$2$3,$4/$1"
    )
    refute Nabu::Adapters::EpidocParser.citation_pattern?(refs_decl_n: nil, replacement: nil)
  end

  # --- apparatus (P154) -----------------------------------------------------------
  # A PTA critical edition (Uthemann's Ps.-Chrysostom In Noe) inlines its
  # apparatus: <app><lem source="#Uthemann">ὑμῖν</lem><rdg wit="#V">ἡμῖν</rdg></app>.

  PTA_APP_PATH = File.expand_path("../fixtures/pta/data/pta0001/pta036/pta0001.pta036.pta-grc1.xml", __dir__)
  PTA_APP_URN = "urn:cts:pta:pta0001.pta036.pta-grc1"
  PTA_APPARATUS = %w[rdg rdgGrp witDetail del].freeze

  def test_apparatus_readings_leave_the_text_and_the_lemma_stays
    first = parser.parse(PTA_APP_PATH, urn: PTA_APP_URN, language: "grc", apparatus: PTA_APPARATUS).passages.first

    assert_includes first.text, "Τοῦτο γὰρ καὶ ὁ λόγος ὑμῖν ἐπαγγέλλεται"
    assert_includes first.text, "ἵνα μὴ τῇ τοῦ καιροῦ βραχύτητι δουλεύοντες παραλίπωμεν τῶν νοημάτων"
    refute_includes first.text, "παραλείπωμεν"
  end

  def test_without_apparatus_the_default_parse_keeps_every_reading
    # The default is the pre-P154 extraction: mixed content concatenated.
    first = parser.parse(PTA_APP_PATH, urn: PTA_APP_URN, language: "grc").passages.first

    assert_includes first.text, "ὑμῖν ἡμῖν ἐπαγγέλλεται"
  end

  def test_apparatus_spans_reach_no_inline_layer
    passages = parser.parse(PTA_APP_PATH, urn: PTA_APP_URN, language: "grc", apparatus: PTA_APPARATUS).passages
    texts = passages.flat_map { |p| p.annotations.values.flatten.map { |record| record["text"] } }

    refute(texts.any? { |text| text.include?("παραλείπωμεν") })
  end

  # --- <choice>: one reading in the text, the other kept beside it ------------
  #
  # A TEI <choice> holds two readings of one place; the text carries the
  # edition's intended one by the house preference corr > reg > lem > expan
  # > first child (CelticLeiden), and every reading not shown rides the
  # "choices" annotation. Real samples under perseus/choice/ (see the
  # fixture README): Livy (Weissenborn–Müller), whose transcription keeps
  # the print's misprints as <sic> beside the editor's <corr>, and the
  # Aeneid's <orig>/<reg> spelling pair.

  CHOICE_FIXTURES = File.join(FIXTURES, "choice/data")
  LIVY_CHOICE_PATH = File.join(CHOICE_FIXTURES, "phi0914/phi001/phi0914.phi001.perseus-lat2.xml")
  LIVY_CHOICE_URN = "urn:cts:latinLit:phi0914.phi001.perseus-lat2"
  AENEID_CHOICE_PATH = File.join(CHOICE_FIXTURES, "phi0690/phi003/phi0690.phi003.perseus-lat2.xml")
  AENEID_CHOICE_URN = "urn:cts:latinLit:phi0690.phi003.perseus-lat2"

  def parse_livy_choice
    parser.parse(LIVY_CHOICE_PATH, urn: LIVY_CHOICE_URN, language: "lat")
  end

  def test_choice_text_reads_the_correction_never_the_misprint
    section = passage_at(parse_livy_choice, LIVY_CHOICE_URN, "21.1.1")

    assert_includes section.text, "Hannibale duce Carthaginienses cum populo Romano gessere."
    refute_includes section.text, "Uarthagmienses"
    refute_includes section.text, "nomano"
  end

  def test_choice_keeps_the_reading_not_shown_as_an_annotation
    section = passage_at(parse_livy_choice, LIVY_CHOICE_URN, "21.1.1")

    assert_equal [{ "shown" => "corr", "sic" => "Uarthagmienses", "corr" => "Carthaginienses" },
                  { "shown" => "corr", "sic" => "nomano", "corr" => "Romano" }],
                 section.annotations["choices"]
  end

  def test_choice_prefers_the_correction_whichever_order_upstream_wrote
    section = passage_at(parse_livy_choice, LIVY_CHOICE_URN, "22.2.1")

    assert_includes section.text, "pervenisse fama erat"
    assert_equal [{ "shown" => "corr", "corr" => "fama", "sic" => "falna" }], section.annotations["choices"]
  end

  def test_choice_inside_other_markup_reads_one_reading_without_fusing_words
    doc = parse_livy_choice

    assert_includes passage_at(doc, LIVY_CHOICE_URN, "4.17.1").text, "Tolumnium Ueientium regem ac Veientes"
    assert_includes passage_at(doc, LIVY_CHOICE_URN, "1.8.3").text, "putant; me haud paenitet"
  end

  def test_passages_without_a_choice_are_unchanged
    section = passage_at(parse_livy_choice, LIVY_CHOICE_URN, "1.1.1")

    assert section.text.start_with?("iam primum omnium satis constat Troia capta"), section.text
    refute section.annotations.key?("choices")
  end

  def test_choice_reads_the_regularized_spelling_and_keeps_the_original
    doc = parser.parse(AENEID_CHOICE_PATH, urn: AENEID_CHOICE_URN, language: "lat")
    line = passage_at(doc, AENEID_CHOICE_URN, "2.197")

    assert_equal "quos neque Tydides, nec Larisaeus Achilles,", line.text
    assert_equal [{ "shown" => "reg", "orig" => "Larissaeus", "reg" => "Larisaeus" }], line.annotations["choices"]
    assert_equal "inclusit patribusque dedit gestare Latinis.", passage_at(doc, AENEID_CHOICE_URN, "12.211").text
  end

  def test_choice_reads_the_expansion_of_an_abbreviation
    doc = parser.parse(CYPRIA_PATH, urn: CYPRIA_URN, language: "grc")
    choices = doc.passages.flat_map { |p| p.annotations.fetch("choices", []) }.select { |c| c.key?("abbr") }

    assert_includes choices, { "shown" => "expan", "abbr" => "κτὰ", "expan" => "κατὰ" }
    assert(choices.all? { |choice| choice["shown"] == "expan" }, choices.inspect)
    choices.each do |choice|
      passage = doc.passages.find { |p| p.annotations.fetch("choices", []).include?(choice) }
      assert_includes passage.text, choice["expan"]
    end
  end

  # Plautus' Casina (Leo) wraps the printed abbreviation INSIDE its
  # expansion — <choice><expan><abbr>lustratu's</abbr><ex>lustratus
  # es</ex></expan></choice> — four times in the play. The <abbr> inside an
  # <expan> is the other reading, never part of the expansion: one reading
  # in the text (the expansion, by the house preference), the printed form
  # kept beside it.
  CASINA_CHOICE_PATH = File.join(CHOICE_FIXTURES, "phi0119/phi006/phi0119.phi006.perseus-lat2.xml")
  CASINA_CHOICE_URN = "urn:cts:latinLit:phi0119.phi006.perseus-lat2"

  def test_an_abbreviation_wrapped_inside_its_expansion_reads_once
    doc = parser.parse(CASINA_CHOICE_PATH, urn: CASINA_CHOICE_URN, language: "lat")
    line = passage_at(doc, CASINA_CHOICE_URN, "245")

    assert_equal "únde is, nihili? ubí fuisti? ubí lustratus es? úbi bibisti?", line.text
    assert_equal [{ "shown" => "expan", "expan" => "lustratus es", "abbr" => "lustratu's" }],
                 line.annotations["choices"]
    assert_equal "Iamne mortuus es?", passage_at(doc, CASINA_CHOICE_URN, "416").text
  end

  # The same wrapping with no <choice> around it (Pseudolus, Leo; Cicero's
  # speeches carry it ~280 times: <expan><abbr>A.</abbr><ex>Auli</ex>
  # </expan>): the bare <expan> reads as an implicit choice.
  PSEUDOLUS_CHOICE_PATH = File.join(CHOICE_FIXTURES, "phi0119/phi016/phi0119.phi016.perseus-lat2.xml")
  PSEUDOLUS_CHOICE_URN = "urn:cts:latinLit:phi0119.phi016.perseus-lat2"

  def test_a_bare_expansion_wrapping_its_abbreviation_reads_once
    doc = parser.parse(PSEUDOLUS_CHOICE_PATH, urn: PSEUDOLUS_CHOICE_URN, language: "lat")
    line = passage_at(doc, PSEUDOLUS_CHOICE_URN, "208")

    assert_equal "Male mórigerus es mihi, quóm sermoni huius óbsonas.", line.text
    assert_equal [{ "shown" => "expan", "expan" => "s e", "abbr" => "’" }], line.annotations["choices"]
    assert_equal "Táceo.", passage_at(doc, PSEUDOLUS_CHOICE_URN, "209").text
  end

  def test_an_apparatus_branch_never_competes_for_the_text
    # Formulae's per-source policy mutes <expan>: the printed <abbr> stays.
    path = File.expand_path("../fixtures/formulae-open/data/freising/bitterauf1019/" \
                            "freising.bitterauf1019.lat001.xml", __dir__)
    with_apparatus = parser.parse(path, urn: "urn:cts:formulae:freising.bitterauf1019.lat001",
                                        language: "lat", apparatus: %w[expan])
    text = with_apparatus.passages.map(&:text).join(" ")

    assert_includes text, "Unde —possideat aevis temporibus (= 748)"
    refute_includes text, "commutationes"
    assert(with_apparatus.passages.none? { |p| p.annotations.key?("choices") },
           "a muted branch is apparatus, not a reading: one reading left, nothing to annotate")
  end

  # --- Streaming proof --------------------------------------------------------

  def test_implementation_streams_and_never_builds_a_full_document_dom
    # Perseus has >5 MB editions; the parser must go through
    # Nokogiri::XML::Reader, never a whole-document DOM. Runtime spying would
    # contort the design (packet spec), so this asserts on code structure: the
    # implementation contains no full-document parse entry point.
    source = File.read(File.expand_path("../../lib/nabu/adapters/epidoc_parser.rb", __dir__))

    refute_match(/Nokogiri::XML(\.parse)?\s*\(/, source, "must not DOM-parse the document")
    refute_match(/Nokogiri::XML::Document/, source, "must not build a full XML document")
    assert_match(/Nokogiri::XML::Reader/, source, "must stream via Nokogiri::XML::Reader")
  end

  private

  def with_tempfile(content)
    Tempfile.create(["epidoc", ".xml"]) do |file|
      file.write(content)
      file.flush
      yield file.path
    end
  end
end
