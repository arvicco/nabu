# frozen_string_literal: true

require "test_helper"

# Böhtlingk–Roth (PWG) on the CdslDictionary base. Trimmed-real fixture:
# 6 records of xml/pwg.xml (a 1 · aṃśumatī · ajma, the accented-SLP1 and
# @n-restored ṚV. record · arh · arha · the arhant supplement) + the licence header specimen.
class PwgTest < Minitest::Test
  include StoreTestDB
  include CdslDictionaryChecks

  RV = "urn:nabu:gretil:sa_Rgveda-edAufrecht"

  def cdsl_adapter_class = Nabu::Adapters::Pwg
  def cdsl_slug = "pwg"
  def cdsl_code = "pwg"
  def cdsl_entry_ids = %w[1 25 1035 6075 6076 65237]
  def cdsl_meta_language = "German"

  def test_the_german_gloss_is_the_first_sense_inside_its_division
    assert_equal "der Wasserstrom in den Lüften (nach dem Schol. die Yamunā)", cdsl_entry("25").gloss,
                 "the etymology and the gender label before the first <div> are not the gloss"
    assert_nil cdsl_entry("1").gloss, "a parenthetical alone before the first citation is no gloss"
  end

  # The German meaning is italic: a segment of grammar, forms and
  # citations (arh's opening paragraph, whose one italic is the
  # Dhātupāṭha's word after its citations; arha's sense 1〉 "adj. f. ā;
  # am Ende eines comp.") is passed over, and a record that only cites
  # under a sense number (the arhant supplement, "1〉c〉 arhattama BHĀG.
  # P. 5,3,5") has no gloss at all.
  def test_the_gloss_is_the_first_italic_never_a_sense_number_or_a_grammar_note
    assert_equal "verdienen, werth sein", cdsl_entry("6075").gloss
    assert_equal "verdienend, würdig, Ansprüche oder ein Recht auf Etwas habend: arhāvabhojayan",
                 cdsl_entry("6076").gloss
    assert_nil cdsl_entry("65237").gloss
  end

  def test_content_divisions_render_as_lines
    lines = cdsl_entry("25").body.lines(chomp: true)
    assert_equal "aṃśumátī (das substantivirte Fem. vom adj. aṃśumant) f.", lines.first
    assert_equal "1〉 der Wasserstrom in den Lüften (nach dem Schol. die Yamunā) ṚV. 8,96,13—15.", lines[1]
  end

  # @n restores the elided siglum; the ṚV. tail fills Aufrecht's template.
  def test_rv_citations_resolve_onto_the_held_rgveda_at_verse_grain
    rows = cdsl_entry("1035").citations
    assert_equal 7, rows.size
    assert(rows.all? { |row| row.cts_work == RV })
    assert_equal %w[8.041.20 1.163.10 4.053.04 3.002.12 1.037.08 1.037.10 5.087.07], rows.map(&:citation)
    assert_equal "ṚV. 1,37, 10", rows[5].label, "the @n context restored, as MW does"
  end

  def test_other_sigla_stay_the_honest_miss_shape
    row = cdsl_entry("1").citations.first
    assert_equal "P. 1,1,14", row.label
    assert_nil row.cts_work
    assert_nil row.citation
  end

  # The awkward one: accented SLP1 in <s> transcodes like MW's (the ^
  # mark passes through, as in MW), the Greek comparandum stays text.
  def test_accented_sanskrit_and_greek_render_in_the_body
    body = cdsl_entry("1035").body
    assert_includes body, "ajmá (von aj) m. ὄγμος, Lauf, Bahn, Zug"
    assert_includes body, "ajme^ṣu vā̀jina^m ṚV. 8,41,20"
  end
end
