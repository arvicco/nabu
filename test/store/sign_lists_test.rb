# frozen_string_literal: true

require "test_helper"
require "support/builder_write_law"
require "support/sign_search_shelves"
require "tmpdir"
require "fileutils"

# Store::SignLists: the held sign lists filed into sign_list_entries
# (migration 080) for the sign card — re-derived wholesale from canonical/
# (the lists and the held UCD), built with the sign search index, and
# replaced through Store::BuilderWrite.
class SignListsStoreTest < Minitest::Test
  include StoreTestDB
  include BuilderWriteLaw
  include SignSearchShelves

  Builder = Nabu::Store::SignLists
  UCD = File.expand_path("../fixtures/ucd", __dir__)

  def setup
    @catalog = store_test_db
  end

  def teardown
    FileUtils.rm_rf(@law_dir) if @law_dir
  end

  def canonical
    @canonical ||= Dir.mktmpdir.tap do |dir|
      FileUtils.mkdir_p(File.join(dir, "sigla"))
      FileUtils.cp(File.join(Nabu::TestSupport.fixtures("sigla"), "database.js"), File.join(dir, "sigla"))
      %w[tir-characters lexlep-characters].each do |slug|
        FileUtils.cp_r(Nabu::TestSupport.fixtures(slug), File.join(dir, slug))
      end
      FileUtils.cp_r(UCD, File.join(dir, "ucd"))
    end
  end

  def build = Builder.rebuild!(catalog: @catalog, canonical_dir: canonical)

  def test_every_held_list_is_filed_with_its_code_points
    count = build
    assert_equal 376 + 6 + 6, count, "SigLA's 376 signs and the six pages of each wiki with a character block"
    da = @catalog[:sign_list_entries].where(list: "sigla", number: "AB01").first
    assert_equal 0x10600, da[:codepoint]
    assert_equal "AB1", da[:number_key]
    assert_equal "da", da[:value]
    assert_equal 4, da[:attestations]
    assert_includes JSON.parse(da[:fields]), ["Linear B counterpart", "B001"]
    old_italic_a = @catalog[:sign_list_entries].where(codepoint: 0x10300).select_map(:list).sort
    assert_equal %w[lexlep-characters tir-characters], old_italic_a
  ensure
    FileUtils.rm_rf(@canonical) if @canonical
  end

  def test_rebuild_is_idempotent_and_an_absent_tree_on_a_fresh_catalogue_is_empty
    build
    count = @catalog[:sign_list_entries].count
    build
    assert_equal count, @catalog[:sign_list_entries].count
    fresh = store_test_db
    Dir.mktmpdir { |dir| assert_equal 0, Builder.rebuild!(catalog: fresh, canonical_dir: dir) }
  ensure
    FileUtils.rm_rf(@canonical) if @canonical
  end

  def test_the_sign_search_build_files_the_lists_beside_its_index
    catalog = load_sign_shelves(store_test_db)
    summary = with_sign_canonical do |dir|
      FileUtils.mkdir_p(File.join(dir, "sigla"))
      FileUtils.cp(File.join(Nabu::TestSupport.fixtures("sigla"), "database.js"), File.join(dir, "sigla"))
      Nabu::Store::SignSearch.rebuild!(catalog: catalog, canonical_dir: dir)
    end
    assert_nil summary.problem
    assert_equal 376, summary.parts.fetch("sign lists")
    assert_equal 376, catalog[:sign_list_entries].count
    assert_match(/sign lists 376/, Nabu::Store::SignSearch.report_line(summary))
  end

  # -- the shared builder law (test/support/builder_write_law.rb) -----------

  def builder_law_catalog
    @law_dir ||= Dir.mktmpdir.tap do |dir|
      FileUtils.cp_r(Nabu::TestSupport.fixtures("tir-characters"), File.join(dir, "tir-characters"))
    end
    @catalog
  end

  def builder_law_build!(db) = Builder.rebuild!(catalog: db, canonical_dir: @law_dir, ucd: nil)

  def builder_law_starve!(_db) = FileUtils.rm_rf(File.join(@law_dir, "tir-characters"))

  def builder_law_rows(db) = db[:sign_list_entries]
end
