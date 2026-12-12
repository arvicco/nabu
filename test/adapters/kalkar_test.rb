# frozen_string_literal: true

require "test_helper"

# Kalkar, Ordbog til det ældre danske Sprog (1881–1918), on the
# DefinitionsJsonShelf base with the Kalkar parser. Trimmed-real fixture:
# 7 records of resources/dictionary.json.gz (Abbot · the Abe homograph
# pair · Aftyste with OCR "<" debris · Aasen with no definition text ·
# Ting · the OCR-damaged headword "Venderne.") re-gzipped, + the rejected
# abbreviation-key module.
class KalkarTest < Minitest::Test
  include StoreTestDB
  include DefinitionsShelfChecks

  def shelf_adapter_class = Nabu::Adapters::Kalkar
  def shelf_slug = "kalkar"
  def shelf_url = "https://github.com/stscoundrel/old-danish-dictionary"
  def shelf_language = "da"
  def shelf_entry_count = 6
  def shelf_license_pattern = %r{MIT License / Copyright \(c\) 2024 Sampo Silvennoinen}
  def shelf_skip_patterns = [%r{src/abbreviations\.ts: skipped by rule — .*abbreviation key}]

  def test_manifest_credits_the_bergen_facsimile_and_the_ocr
    license = shelf_adapter_class.manifest.license
    assert_match(/Universitetet i Bergen/, license)
    assert_match(/OCR/, license)
  end

  def test_a_known_entry_keeps_its_definitions_as_lines
    abbot = shelf_entry("Abbot")
    assert_equal "Abbot", abbot.headword
    assert_equal "abbot", abbot.headword_folded
    assert_equal 3, abbot.body.lines.size
    assert abbot.body.start_with?("no. (Int. abbas, isl. åbéti)\n1) abbed; abbuten aff Skow kloster")
    assert_nil abbot.gloss
  end

  def test_the_probe_word_reads
    ting = shelf_entry("Ting")
    assert_equal "ting", ting.headword_folded
    assert_match(/\(isl ping\) møde, for- samling/, ting.body)
  end

  def test_the_homograph_pair_is_numbered_in_file_order
    assert_nil shelf_entry("Abe")
    assert shelf_entry("Abe:1")
    assert shelf_entry("Abe:2")
    refute_equal shelf_entry("Abe:1").body, shelf_entry("Abe:2").body
  end

  # A record with no definition text (OCR split debris) is skipped by
  # rule — never minted as an empty entry.
  def test_a_record_without_definition_text_is_skipped
    assert_nil shelf_entry("Aasen")
  end

  # OCR damage stays verbatim: the trailing period of a misread headword,
  # and the "<" debris inside a body, which a tag-stripper would eat.
  def test_ocr_damage_is_kept_verbatim
    assert_equal "Venderne.", shelf_entry("Venderne.").headword
    assert_match(/\A<o\. \(sv\. aftysta\.\)/, shelf_entry("Aftyste").body)
  end
end
