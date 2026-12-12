# frozen_string_literal: true

require "test_helper"

# Grassmann's Wörterbuch zum Rig-Veda (GRA) on the CdslDictionary base.
# Trimmed-real fixture: 5 records of xml/gra.xml (a 1 · the deleted
# abhiśvasa record · kṣīra · kṣīra-pāka · tu, with a Vālakhilya link) +
# the licence header specimen.
class GraTest < Minitest::Test
  include StoreTestDB
  include CdslDictionaryChecks

  RV = "urn:nabu:gretil:sa_Rgveda-edAufrecht"

  def cdsl_adapter_class = Nabu::Adapters::Gra
  def cdsl_slug = "gra"
  def cdsl_code = "gra"
  # L812 is a whole-record deletion upstream: no entry.
  def cdsl_entry_ids = %w[1 2808 2809 12384]
  def cdsl_meta_language = "German"

  def test_a_wholly_deleted_record_mints_no_entry
    records = File.foreach(File.join(cdsl_fixtures, "gra.xml")).count { |line| line.start_with?("<H1") }
    assert_equal 5, records
    assert_nil(cdsl_document.entries.find { |entry| entry.entry_id == "812" })
  end

  def test_the_accented_key2_stays_verbatim_and_the_headword_is_plain_iast
    milk = cdsl_entry("2808")
    assert_equal "kzIra/", milk.key_raw
    assert_equal "kṣīra", milk.headword
    assert_equal "Milch, wahrscheinlich von kṣar, also als die rinnende bezeichnet", milk.gloss
  end

  # Grassmann's {hymn,verse} links → the held Ṛgveda at verse grain.
  def test_rv_links_resolve_through_the_consecutive_hymn_count
    rows = cdsl_entry("2808").citations
    assert_equal ["{164,7}", "{779,32}", "{913,16}", "{104,3}", "{622,9}"], rows.map(&:urn_raw)
    assert_equal %w[1.164.07 9.067.32 10.087.16 1.104.03 8.002.09], rows.map(&:citation)
    assert_equal ["ṚV. 1,164,7", "ṚV. 9,67,32"], rows.first(2).map(&:label)
    assert(rows.all? { |row| row.cts_work == RV })
  end

  def test_a_valakhilya_link_lands_in_mandala_eight
    row = cdsl_entry("12384").citations.find { |citation| citation.urn_raw == "{1020,4}" }
    assert_equal "8.051.04", row.citation
  end

  def test_the_division_wrapped_gloss_and_the_body_lines
    tu = cdsl_entry("12384")
    assert_equal "bei Imperativen zweiter Person", tu.gloss
    assert_equal "tú", tu.body.lines(chomp: true).first
    assert_equal ["-ám {164,7}; {779,32}; {913,16}.", "-éṇa {104,3}.", "-aís {622,9}."],
                 cdsl_entry("2808").body.lines(chomp: true).drop(1)
  end
end
