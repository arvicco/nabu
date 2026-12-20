# frozen_string_literal: true

require "test_helper"

# Nabu::Adapters::GrammateusParser — the "grammateus" family: the Online
# Critical Pseudepigrapha's own book/version/unit/reading XML (its
# grammateus.dtd), read against trimmed real files in test/fixtures/ocp/.
class GrammateusParserTest < Minitest::Test
  PARSER = Nabu::Adapters::GrammateusParser
  DOCS = File.join(Nabu::TestSupport.fixtures("ocp"), "static", "docs")

  def book(name) = PARSER.parse(File.read(File.join(DOCS, name)), label: name)

  def test_a_book_carries_its_filename_title_and_versions_in_document_order
    enoch = book("1En.xml")
    assert_equal "1En", enoch.filename
    assert_equal "1 Enoch", enoch.title
    assert_equal ["Ethiopic", "Latin Fragments", "Greek", "Ethiopic (English)", "Latin Fragments (English)",
                  "Greek (English)", "Ethiopic (French)", "Latin Fragments (French)", "Greek (French)"],
                 enoch.versions.map(&:title)
    assert_equal (0...9).to_a, enoch.versions.map(&:index)
  end

  def test_a_version_carries_its_attributes_divisions_and_witnesses
    ethiopic = book("1En.xml").versions.first
    assert_equal "Ethiopic", ethiopic.language
    assert_equal "Anonymous", ethiopic.author
    assert_nil ethiopic.fragment
    assert_equal([%w[Chapter :], ["Verse", nil]], ethiopic.divisions.map { |d| [d.label, d.delimiter] })
    p, bertalotto = ethiopic.witnesses
    assert_equal ["p", "John Rylands Library Ethiopic 23", "Ethiopic", true], [p.abbrev, p.name, p.language, p.show]
    assert_equal "Bertalotto", bertalotto.abbrev
    assert_match(/Knibb/, bertalotto.bibliography)
  end

  def test_units_carry_their_div_path_and_every_reading_with_its_witnesses
    ethiopic = book("1En.xml").versions.first
    unit = ethiopic.units.find { |u| u.id == "3" }
    assert_equal %w[1 2], unit.path
    assert_equal([["0", %w[p], "ራዕየ፡​"], ["1", %w[Bertalotto], "ራእየ፡​"]],
                 unit.readings.map { |r| [r.option, r.mss, r.text] })
  end

  def test_an_empty_reading_is_an_empty_string_never_nil
    greek = book("PssSol.xml").versions.first
    omission = greek.units.find { |u| u.id == "2" }.readings.first
    assert_equal "", omission.text
    assert_equal %w[149 253 260 606 655 659 769], omission.mss
  end

  def test_refs_group_units_by_div_path_in_first_seen_order
    ethiopic = book("1En.xml").versions.first
    refs = ethiopic.refs
    assert_equal [%w[1 1], %w[1 2], %w[1 3], %w[1 4], %w[1 5]], refs.keys
    assert_equal %w[2 3 4], refs[%w[1 2]].map(&:id)
  end

  def test_the_ref_label_follows_the_readers_delimiter_convention
    ethiopic = book("1En.xml").versions.first
    assert_equal "1:2", PARSER.ref_label(%w[1 2], ethiopic.divisions)
    assert_equal "1.2", PARSER.ref_label(%w[1 2], [PARSER::Division.new(label: "Chapter", delimiter: "."),
                                                   PARSER::Division.new(label: "Verse", delimiter: nil)])
    assert_equal "1:2", PARSER.ref_label(%w[1 2], []), "no declared delimiter: the reader's ':'"
    assert_equal "1", PARSER.ref_label([], ethiopic.divisions), "units outside any div: the reader's '1'"
  end

  def test_the_second_dialect_manuscript_elements_lang_codes_and_base_options
    cith = book("CithDavid.xml")
    latin, english = cith.versions
    assert_nil latin.language
    assert_equal "lat", latin.lang
    assert_equal "eng", english.lang
    witness = latin.witnesses.first
    assert_equal ["Phill", "Codex Phillippicus 391 (saec. XI)", nil], [witness.abbrev, witness.name, witness.language]
    reading = latin.units.first.readings.first
    assert_equal ["base", %w[Phill]], [reading.option, reading.mss]
    assert_match(/\ATenebrae et silentium/, reading.text)
    assert_equal [["1"]], latin.refs.keys
  end

  def test_div_numbers_are_stripped_of_upstream_padding
    psalms = book("PssSol.xml").versions.first
    assert(psalms.units.all? { |u| u.path.none? { |n| n != n.strip } })
  end

  def test_a_non_grammateus_root_is_a_parse_error
    error = assert_raises(Nabu::ParseError) { book("DeathJos.xml") }
    assert_match(/not a grammateus <book>.*TEI/, error.message)
  end

  def test_malformed_xml_is_a_parse_error
    assert_raises(Nabu::ParseError) { PARSER.parse("<book><version>", label: "broken.xml") }
  end
end
