# frozen_string_literal: true

require "test_helper"

# Apte 1890 (AP90) on the CdslDictionary base. Trimmed-real fixture: 4
# records of xml/ap90.xml (adha · the fractional-id alternate adhā ·
# adhana · anābhayin, with a page break mid-gloss and a Rv. citation) +
# the licence header specimen.
class Ap90Test < Minitest::Test
  include StoreTestDB
  include CdslDictionaryChecks

  def cdsl_adapter_class = Nabu::Adapters::Ap90
  def cdsl_slug = "ap90"
  def cdsl_code = "ap90"
  def cdsl_entry_ids = %w[902 902.1 903 1342]
  def cdsl_meta_language = "English"

  def test_the_fractional_alternate_spelling_record_is_its_own_entry
    assert_equal "adha", cdsl_entry("902").headword
    assert_equal "adhā", cdsl_entry("902.1").headword
    assert_equal cdsl_entry("902").body, cdsl_entry("902.1").body, "the same body under its own key"
    assert_equal "aDa, aDA", cdsl_entry("902").key_raw
  end

  def test_the_gloss_skips_the_etymology_bracket_and_reads_the_first_sense
    assert_equal "Without wealth, poor", cdsl_entry("903").gloss
    assert_equal ["adhana a. [na. ba.]", "1 Without wealth, poor."], cdsl_entry("903").body.lines(chomp: true).first(2)
  end

  # The awkward one: "(<ab n="Page 0062-a">pb</ab>)" mid-gloss.
  def test_a_page_break_renders_as_the_page_marker_and_leaves_the_gloss_whole
    entry = cdsl_entry("1342")
    assert_equal "Not at all afraid, fearless, undaunted; anābhayinnarimā te", entry.gloss
    assert_includes entry.body, "Not at all\n[Page0062-a] afraid"
    refute_includes entry.body, "(pb)"
  end

  def test_the_rv_citation_resolves_at_verse_grain
    assert_equal 1, cdsl_entry("1342").citations.size
    row = cdsl_entry("1342").citations.first
    assert_equal "Rv. 8. 2. 1.", row.label
    assert_equal ["urn:nabu:gretil:sa_Rgveda-edAufrecht", "8.002.01"], [row.cts_work, row.citation]
    assert_nil cdsl_entry("903").citations.first.cts_work, "Apte's Ms. (Manu) is not mapped"
  end
end
