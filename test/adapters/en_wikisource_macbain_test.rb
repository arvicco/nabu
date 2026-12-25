# frozen_string_literal: true

require "test_helper"

# MacBain's Etymological Dictionary of the Gaelic Language (2nd ed., 1911)
# on English Wikisource, on the ProofreadIndexDictionary base. Fixture:
# the real page listing of the Index (494 rows) and five real Page:
# envelopes — the first page of A (69, with the book's title block), the
# pair 123→124 across which "buadhghallan" runs (proofread → validated),
# a not-proofread page (203, read and marked with its text quality) and
# the first page of the supplementary words (459).
class EnWikisourceMacbainTest < Minitest::Test
  include StoreTestDB
  include ProofreadDictionaryChecks

  def proofread_adapter_class = Nabu::Adapters::EnWikisourceMacbain
  def proofread_slug = "en-wikisource-macbain"
  def proofread_language = "gla"
  def proofread_api = "https://en.wikisource.org/w/api.php"
  def proofread_ref_pages = [69, 123, 124, 203, 459]
  def proofread_unproofread_page = 203
  # 102 pages outside the body (the front matter and Outlines 1–68, the
  # name lists and blanks 461–494).
  def proofread_skips = 102
  # 10 + 15 + 18 + 23 + 38 anchored entries
  def proofread_entry_count = 104

  def test_bruith_reads_headword_gloss_and_etymology
    bruith = proofread_entry("bruith")
    assert_equal "bruith", bruith.headword
    assert_equal "bruith", bruith.key_raw
    assert_equal "boil, cook", bruith.gloss
    assert_equal "bruith, boil, cook, so Ir., E. Ir. bruith, cooking, *broti‑, from the root bru, I. E. bhru; " \
                 "Eng. broth (Teut. broþo‑, I. E. bhruto‑, and brew (I. E. bhreu); Lat. defrutum, must; " \
                 "Thrac. Gr. βρῦτον, beer.", bruith.body
    assert_equal({ "page" => 123, "printed_page" => "55", "quality" => "proofread" }, bruith.annotations)
  end

  def test_homograph_anchors_are_upstreams_own_ids
    assert_equal "his, her", proofread_entry("a2").gloss
    assert_equal "a", proofread_entry("a2").headword
    assert_equal "vocative particle", proofread_entry("a").gloss
    assert_equal({ "page" => 69, "quality" => "proofread" }, proofread_entry("a").annotations)
  end

  # The entry open at the foot of 123 continues at the head of 124; the
  # continuation belongs to it and opens no entry of its own, and the
  # joined entry carries the lower of the two pages' levels.
  def test_an_entry_running_across_a_page_break_is_joined
    entry = proofread_entry("buadhghallan")
    assert_equal "buadhghallan|buaghallan", entry.key_raw
    assert_equal "ragwort", entry.gloss
    assert_match(/from buaf, toad, reptile, from Lat\. bûfo\. The Welsh call it/, entry.body)
    assert entry.body.end_with?("(Hend.).")
    assert_equal({ "page" => 123, "printed_page" => "55", "quality" => "proofread" }, entry.annotations)
    refute(proofread_entries.any? { |other| other.entry_id != "buadhghallan" && other.body.start_with?("reptile") })
  end

  # Joined across the break with a not-proofread page, the entry takes
  # that page's level and its text-quality mark.
  def test_an_entry_continuing_on_a_not_proofread_page_is_joined_and_marked
    Dir.mktmpdir do |dir|
      fixture_copy_with_quality(dir, 124, 1)
      entry = proofread_entry("buadhghallan", dir)
      assert entry.body.end_with?("(Hend.).")
      assert_equal({ "page" => 123, "printed_page" => "55", "quality" => "not proofread",
                     "text_nature" => "not-proofread" }, entry.annotations)
    end
  end

  def test_an_entry_whose_continuation_is_on_a_page_without_text_says_so
    Dir.mktmpdir do |dir|
      fixture_copy_with_quality(dir, 124, 0)
      entry = proofread_entry("buadhghallan", dir)
      assert entry.body.end_with?("from buaf, toad,")
      assert_equal 124, entry.annotations["continues_on_unread_page"]
    end
  end

  def test_supplementary_words_are_keyed_apart_from_the_body
    entry = proofread_entry("supplement:bòrc")
    assert_equal "bòrc", entry.headword
    assert_equal "thatch, afterwards manure", entry.gloss
    assert_equal "supplementary words", entry.annotations["section"]
  end

  def test_the_title_block_and_letter_heading_are_not_text
    refute(proofread_entries.any? { |entry| entry.body.match?(/ETYMOLOGICAL DICTIONARY|SUPPLEMENTARY/) })
  end

  def test_the_meaning_stops_at_the_first_sentence_and_keeps_an_apostrophe_head
    assert_equal "who, that (rel. pron.)", proofread_entry("a3").gloss
    assert_equal "a'", proofread_entry("a'(1)").headword
    assert_equal "the, at", proofread_entry("a'(1)").gloss
    assert_equal "place for resting and milking (Lewis)", proofread_entry("buaill").gloss
    assert_equal "ragwort", proofread_entry("buadhghallan").gloss
  end

  def test_a_crossref_link_reads_as_plain_text
    entry = proofread_entry("a4")
    assert_equal "a, out of, ex: see as.", entry.body
  end
end
