# frozen_string_literal: true

require "test_helper"

# Radak's Sefer HaShorashim on the SefariaLexicon base. The sefaria-lexicons
# module fixture holds its 3 entry documents (the roots אבב, אבח, אגד —
# Radak's Hebrew prose with pointed verse quotations, a Talmud and a
# Mishnah parallel), verbatim bytes; the "Animadversions by Elias Levita"
# documents (Levita's glosses, a separate lexicon under the same index,
# shelved as levita-animadversions) are skipped by rule.
class SeferHashorashimTest < Minitest::Test
  include StoreTestDB
  include SefariaLexiconChecks

  def lexicon_adapter_class = Nabu::Adapters::SeferHashorashim
  def lexicon_source = "sefer-hashorashim"
  def lexicon_entry_ids = %w[A001 A004 A011]
  def lexicon_language = "hbo"
  def lexicon_license_class = "open"

  # The pointed quotations are not NFC-stable; hbo keeps them verbatim —
  # the body is the definition's text, character for character.
  def test_the_pointed_article_stays_byte_verbatim
    root = lexicon_entry("A001")
    refute root.body.unicode_normalized?(:nfc)
    text = Nokogiri::HTML.fragment(fixture_raw("A001").dig("content", "senses", 0, "definition")).text
    assert_equal ["אבב", text.gsub(/\s+/, " ").strip], root.body.lines(chomp: true)
    assert_equal "אבב", root.headword_folded
  end

  def test_verse_refs_cite_oshb_and_rabbinic_parallels_stay_rows
    rows = lexicon_entry("A011").citations.to_h { |row| [row.urn_raw, row] }
    exodus = rows.fetch("Exodus 12:22")
    assert_equal %w[urn:nabu:oshb:exod 12.22], [exodus.cts_work, exodus.citation]
    assert_nil rows.fetch("Mishnah Parah 11:9").cts_work
    assert_nil lexicon_entry("A001").citations.find { |row| row.urn_raw == "Chullin 58a" }.cts_work
  end
end
