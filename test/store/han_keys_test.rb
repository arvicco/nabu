# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# Store::HanKeys: the Unihan fields the dictionary shelf leaves unread
# (dictionary positions, structure keys, Cantonese readings) precompiled
# from the held members into han_keys; and Query::HanKeys reading them back
# for the card and as ways in. Expected values are Unihan 17.0's own lines
# (test/fixtures/unihan, byte-verbatim trims).
class HanKeysTest < Minitest::Test
  include StoreTestDB
  include BuilderWriteLaw

  UNIHAN = Nabu::TestSupport.fixtures("unihan")
  Builder = Nabu::Store::HanKeys
  Keys = Nabu::Query::HanKeys

  def setup
    @catalog = store_test_db
  end

  def with_canonical
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(UNIHAN, File.join(dir, "unihan"))
      yield dir
    end
  end

  def build
    with_canonical { |dir| Builder.rebuild!(catalog: @catalog, canonical_dir: dir) }
  end

  def values(glyph, field)
    @catalog[:han_keys].where(codepoint: glyph.ord, field: field).select_map(%i[value key])
  end

  def test_builds_one_row_per_item_with_its_folded_key
    summary = build
    assert_equal [%w[0531.150 531.150]], values("棄", "kKangXi")
    assert_equal [%w[21237.070 21237.070]], values("棄", "kHanYu")
    assert_equal [%w[14913 14913]], values("棄", "kMorohashi"),
                 "the variation-selector tag folds onto the same entry, kept once"
    assert_equal [%w[00509 509], %w[00540:E0102 540]], values("体", "kMorohashi")
    assert_equal [%w[353.14 353.14]], values("棄", "kSBGY")
    assert_equal [%w[0535a 535a]], values("棄", "kGSR")
    assert_equal [%w[456 456]], values("棄", "kPhonetic")
    assert_equal [%w[2* 2]], values("亚", "kPhonetic")
    assert_equal [%w[YITD YITD]], values("棄", "kCangjie")
    assert_equal [%w[0090.4 0090.4]], values("棄", "kFourCornerCode")
    assert_equal [%w[hei3 hei3]], values("棄", "kCantonese")
    assert_equal 17, summary.characters
    assert_equal summary.rows, @catalog[:han_keys].count
  end

  def test_rebuild_is_idempotent_and_an_absent_tree_on_a_fresh_catalogue_is_empty
    build
    count = @catalog[:han_keys].count
    build
    assert_equal count, @catalog[:han_keys].count
    fresh = store_test_db
    Dir.mktmpdir { |dir| Builder.rebuild!(catalog: fresh, canonical_dir: dir) }
    assert_equal 0, fresh[:han_keys].count
  end

  # -- the shared builder law (test/support/builder_write_law.rb) -----------

  def builder_law_catalog
    @law_dir ||= Dir.mktmpdir.tap { |dir| FileUtils.cp_r(UNIHAN, File.join(dir, "unihan")) }
    @catalog
  end

  def builder_law_build!(db) = Builder.rebuild!(catalog: db, canonical_dir: @law_dir)

  def builder_law_starve!(_db) = FileUtils.rm_rf(File.join(@law_dir, "unihan"))

  def builder_law_rows(db) = db[:han_keys]

  def test_the_card_keys_come_in_dictionary_order_with_labels
    build
    keys = Keys.card_keys(@catalog, "棄")
    assert_equal %w[kKangXi kHanYu kMorohashi kSBGY kGSR kPhonetic kCangjie kFourCornerCode kCantonese],
                 keys.map(&:field)
    morohashi = keys.find { |key| key.field == "kMorohashi" }
    assert_equal "Morohashi, Dai Kan-Wa jiten", morohashi.label
    assert_equal "dictionary position", morohashi.kind
    assert_equal ["14913"], morohashi.values
    assert_empty Keys.card_keys(store_test_db, "棄"), "no table rows, no block"
  end

  def test_a_key_that_names_one_character
    build
    {
      "Morohashi 14913" => "棄", "morohashi 014913" => "棄", "GSR 535a" => "棄", "gsr0535a" => "棄",
      "Kangxi 531.150" => "棄", "kangxi 0531.15" => "棄", "Guangyun 353.14" => "棄",
      "HDZ 21237.070" => "棄", "Hanyu Da Zidian 21237.07" => "棄", "phonetic 456" => "棄",
      "Cangjie yitd" => "棄", "four-corner 0090.4" => "棄", "four-corner 00904" => "棄",
      "Morohashi 540" => "体"
    }.each do |input, glyph|
      result = Keys.lookup(@catalog, input)
      assert_equal [glyph], result.matches.map(&:glyph), input
      assert_equal 1, result.total, input
    end
  end

  def test_a_key_several_characters_share_answers_as_a_counted_list
    build
    assert_equal %w[㐊 㐋], Keys.lookup(@catalog, "Cangjie GN").matches.map(&:glyph)
    assert_equal %w[㐊 㐋], Keys.lookup(@catalog, "Kangxi 84.071").matches.map(&:glyph)
    assert_equal %w[亚 亜 亞], Keys.lookup(@catalog, "phonetic 2").matches.map(&:glyph)
    assert_equal %w[亚 亜 亞], Keys.lookup(@catalog, "four-corner 1010").matches.map(&:glyph),
                 "a four-digit corner code opens its fifth digits"
    series = Keys.lookup(@catalog, "GSR 535")
    assert_equal ["棄"], series.matches.map(&:glyph), "a bare series number opens its members"
    assert_equal 0, Keys.lookup(@catalog, "Morohashi 99999").total
  end

  def test_inputs_that_name_no_dictionary_are_not_keys
    %w[14913 535a qi 棄 MZL815].each { |input| refute Keys.key?(input), input }
    refute Keys.key?("kangxi radical"), "a word after the dictionary is not a number"
    refute Keys.key?("Cantonese hei3"), "readings are searched by the reading search, not here"
  end
end
