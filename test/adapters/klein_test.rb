# frozen_string_literal: true

require "test_helper"

# Klein's Comprehensive Etymological Dictionary on the SefariaLexicon base.
# The sefaria-lexicons module fixture holds its 5 entry documents (the
# root אבה with its Bible references, etymology and derivatives; the
# foreign word אֶגִיפְּטוֹלוֹגְיָה; אֶפִּיקוֹרוֹס, whose refs list names an entry
# its text does not link; בָּלוּל; בָּלוּם with per-sense period labels),
# verbatim bytes; every other lexicon's document is skipped by rule.
class KleinTest < Minitest::Test
  include StoreTestDB
  include SefariaLexiconChecks

  def lexicon_adapter_class = Nabu::Adapters::Klein
  def lexicon_source = "klein"
  def lexicon_entry_ids = %w[A00027 A00206 A01840 B00612 B00613]
  def lexicon_language = "heb"
  def lexicon_license_class = "nc"

  def test_the_etymology_and_derivatives_render_as_printed
    want = lexicon_entry("A00027")
    assert_equal "to want, be willing, consent.", want.gloss
    lines = want.body.lines(chomp: true)
    assert_equal "אבה", lines.first
    assert(lines.any? { |line| line.start_with?("[Akka. abitu (= wish, will, desire), Arab. abay (= he refused).") })
    assert_equal "Derivatives: אֲבוֹי, אֶבְיוֹן(?), אֲבִיּוֹנָה.", lines.last
  end

  # Klein's period labels (entry and sense) ride the "labels" annotation.
  def test_period_labels_ride_the_annotations_and_the_sense_lines
    closed = lexicon_entry("B00613")
    assert_equal({ "labels" => %w[PBH NH] }, closed.annotations)
    assert_equal ["בָּלוּם adj.", "1 PBH closed (said of the mouth or the nose).", "2 NH compressed; comprehensive."],
                 closed.body.lines(chomp: true).first(3)
    assert_equal({ "labels" => ["FW"] }, lexicon_entry("A00206").annotations)
  end

  # heb is not NFC-exempt: the text law is plain NFC; the refs inside the
  # notes become crossrefs within the shelf, the Bible refs citations.
  def test_bible_refs_cite_oshb_and_root_links_stay_in_the_shelf
    want = lexicon_entry("A00027")
    assert_equal([["Isaiah 1:19", "1.19"], ["Job 39:9", "39.9"]], want.citations.map do |row|
      [row.urn_raw, row.citation]
    end)
    root = lexicon_entry("B00612").crossrefs
    assert_equal([["בָּלַל", "בלל", nil]], root.map { |row| [row.label, row.target_folded, row.to_dictionary] })
  end

  # An entry's refs list can name a Klein entry its text never links
  # (Epicurean → אֶפִּיקוֹרְסִי): that ref is a crossref in the shelf too.
  def test_a_refs_list_entry_no_link_carries_is_a_crossref
    crossrefs = lexicon_entry("A01840").crossrefs
    assert_equal([["see", "אֶפִּיקוֹרְסִי", "אֶפִּיקוֹרְסִי", nil]],
                 crossrefs.map { |row| [row.kind, row.label, row.target, row.to_dictionary] })
  end
end
