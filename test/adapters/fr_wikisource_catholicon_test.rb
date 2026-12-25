# frozen_string_literal: true

require "test_helper"

# Lagadeuc's Catholicon (1499) in Le Men's edition (1867) on French
# Wikisource, on the ProofreadIndexDictionary base. Fixture: the real
# page listing of the Index (270 rows) and five real Page: envelopes —
# the Latin prologue (23, proofread, no entry), the first entry page (26,
# validated), two proofread entry pages (50, 51) and a not-proofread page
# (75, read and marked with its text quality).
class FrWikisourceCatholiconTest < Minitest::Test
  include StoreTestDB
  include ProofreadDictionaryChecks

  def proofread_adapter_class = Nabu::Adapters::FrWikisourceCatholicon
  def proofread_slug = "fr-wikisource-catholicon"
  def proofread_language = "xbm"
  def proofread_api = "https://fr.wikisource.org/w/api.php"
  def proofread_ref_pages = [26, 50, 51, 75]
  def proofread_unproofread_page = 75
  # 45 pages outside the body (1–22 front matter, 248–270 the colophon,
  # errata and blanks, of the Index's 270) and the prologue page 23 that
  # starts no entry.
  def proofread_skips = 46
  # 17 + 15 + 20 + 26 paragraphs opening on a small-caps head
  def proofread_entry_count = 78

  def test_bleiz_reads_breton_french_latin
    bleiz = proofread_entry("50:Bleiz")
    assert_equal "Bleiz", bleiz.headword
    assert_equal "bleiz", bleiz.headword_folded
    assert_equal "loup", bleiz.gloss
    assert_equal "lupus", bleiz.annotations["latin"]
    assert_equal "Bleiz, g. loup. l. lupus.", bleiz.body
    assert_equal({ "page" => 50, "printed_page" => "28", "quality" => "proofread", "latin" => "lupus" },
                 bleiz.annotations)
  end

  def test_a_variant_head_keeps_its_full_key_and_the_first_small_caps_word_as_headword
    blam = proofread_entry("50:Blam")
    assert_equal "Blam pe bezaff blamet", blam.key_raw
    assert_equal "blasmer ou estre blame", blam.gloss
    assert_equal "criminari", blam.annotations["latin"]
  end

  def test_an_editorial_query_in_the_head_leaves_the_headword
    entry = proofread_entry("26:Abaisset")
    assert_equal "Abaisset (Abaffet ?)", entry.key_raw
    assert_equal "esbahi", entry.gloss
    assert_equal "validated", entry.annotations["quality"]
  end

  def test_the_latin_stops_before_an_appended_remark
    assert_equal "habilis", proofread_entry("26:Abil").annotations["latin"]
    assert_equal "abile", proofread_entry("26:Abil").gloss
  end

  def test_a_pointer_entry_has_no_gloss
    entry = proofread_entry("50:Bleau")
    assert_nil entry.gloss
    assert_equal "Bleau ; uide in plez bleau.", entry.body
  end

  def test_the_rubric_and_the_letter_heading_are_not_entries
    first = proofread_documents.first.entries.first
    assert_equal "26:A", first.entry_id
    assert_equal "A, cest la primiere lettre.", first.body
    refute(proofread_entries.any? { |entry| entry.body.include?("Incipit") })
  end

  # The not-proofread page reads as it stands, its reading errors kept
  # (canonical means canonical) and the entry marked.
  def test_a_not_proofread_entry_reads_as_it_stands_and_is_marked
    entry = proofread_entry("75:Conestabl")
    assert_equal "conestable", entry.gloss
    assert_equal({ "page" => 75, "printed_page" => "53", "quality" => "not proofread",
                   "text_nature" => "not-proofread", "latin" => "conestabularius" }, entry.annotations)
  end

  def test_the_prologue_page_is_skipped_as_starting_no_entry
    note = proofread_adapter.discovery_skips(proofread_fixtures).notes.grep(/no entry/).first
    assert_match(/\A1 page/, note)
  end
end
