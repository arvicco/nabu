# frozen_string_literal: true

require "test_helper"

# Elias Levita's Animadversions on Radak's Sefer HaShorashim on the
# SefariaLexicon base. The sefaria-lexicons module fixture holds 3 of its
# entry documents (the glosses on the roots אבב — a Talmud and two verse
# references; אבד; אבה), verbatim bytes; Radak's own entries beside them are
# another lexicon, skipped by rule.
class LevitaAnimadversionsTest < Minitest::Test
  include StoreTestDB
  include SefariaLexiconChecks

  def lexicon_adapter_class = Nabu::Adapters::LevitaAnimadversions
  def lexicon_source = "levita-animadversions"
  def lexicon_entry_ids = %w[A01 A02 A03]
  def lexicon_language = "hbo"
  def lexicon_license_class = "open"
  def lexicon_wired? = false

  # Each gloss names the Radak root it annotates (the document's refs);
  # that pointer becomes a crossref onto the sefer-hashorashim shelf.
  def test_each_gloss_points_at_the_radak_root_it_annotates
    rows = lexicon_document.to_h do |entry|
      [entry.entry_id, entry.crossrefs.map { |row| [row.kind, row.target, row.target_folded, row.to_dictionary] }]
    end
    assert_equal({ "A01" => [%w[see אבב אבב sefer-hashorashim]],
                   "A02" => [%w[see אבד אבד sefer-hashorashim]],
                   "A03" => [%w[see אבה אבה sefer-hashorashim]] }, rows)
  end

  # hbo is NFC-exempt: the pointed quotations stay byte-verbatim; verse
  # refs cite oshb, the Talmud ref stays a row without a work key.
  def test_the_pointed_gloss_stays_verbatim_and_verse_refs_cite_oshb
    gloss = lexicon_entry("A01")
    refute gloss.body.unicode_normalized?(:nfc)
    text = Nokogiri::HTML.fragment(fixture_raw("A01").dig("content", "senses", 0, "definition")).text
    assert_equal ["אבב", text.gsub(/\s+/, " ").strip], gloss.body.lines(chomp: true)
    rows = gloss.citations.to_h { |row| [row.urn_raw, [row.cts_work, row.citation]] }
    assert_equal({ "Shabbat 125b" => [nil, nil], "Exodus 13:4" => ["urn:nabu:oshb:exod", "13.4"],
                   "Hosea 9:10" => ["urn:nabu:oshb:hos", "9.10"] }, rows)
    assert gloss.gloss.start_with?("[שלא נקטפה עדיין] אמר אליה המדקדק")
  end
end
