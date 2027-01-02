# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Every process that opens the library adopts the fold version the
# library was built with (Store::FoldVersion) — at the ONE opener,
# Store.connect / Store.connect_fulltext, so no task, builder or command
# can write new-fold rows into an old-fold store by forgetting to. This
# guard enumerates every other way a store can be opened in the code that
# runs against the library (the Rakefile, lib/nabu outside the adapters,
# which read upstream SQLite files of their own) and fails on one that is
# neither Store's opener nor listed here as folding nothing, with a reason.
class FoldVersionOpenersTest < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)
  BARE_OPEN = /Sequel\.(?:connect|sqlite)\b|SQLite3::Database\.(?:new|open)\b|Extralite/

  # file => why its bare open folds nothing (never writes an index form,
  # a key or a token, and never folds a query).
  NOT_FOLDING = {
    "lib/nabu/store.rb" => "Store's own opener: connect and connect_fulltext adopt the library's version",
    "lib/nabu/ops/plan_live.rb" => "reads table sizes from sqlite_master and statistics, read-only; folds no text"
  }.freeze

  def test_every_store_open_goes_through_the_adopting_opener_or_folds_nothing
    files = [File.join(ROOT, "Rakefile"), *Dir[File.join(ROOT, "rakelib", "**", "*.rake")],
             *Dir[File.join(ROOT, "lib", "nabu", "**", "*.rb")].reject { |path| path.include?("/lib/nabu/adapters/") }]
    assert_operator files.size, :>, 500, "the scan reads the Rakefile and lib/nabu"
    offenders = files.filter_map do |path|
      relative = path.delete_prefix("#{ROOT}/")
      next if NOT_FOLDING.key?(relative)

      lines = File.readlines(path, encoding: "UTF-8").each_with_index.select { |line, _| line.match?(BARE_OPEN) }
      lines.map { |_, index| "#{relative}:#{index + 1}" } unless lines.empty?
    end.flatten
    assert_empty offenders, "a store opened around Store's adopting opener — open it with Nabu::Store.connect / " \
                            "connect_fulltext, or list it in NOT_FOLDING with the reason it folds nothing"
  end

  def teardown
    Nabu::Normalize.fold_version = Nabu::Normalize::FOLD_VERSION
  end

  # The opener itself: a library catalog or index opened anywhere sets the
  # process's fold; a store that is not the library (the ledger) does not.
  def test_opening_an_old_library_adopts_its_fold_and_other_stores_do_not
    Dir.mktmpdir do |dir|
      catalog_path = File.join(dir, "catalog.sqlite3")
      db = Nabu::Store.connect(catalog_path)
      db.create_table(:passages) { Integer :id }
      Nabu::Store::FoldVersion.record!(db, 0) # built before the fold was versioned
      db.disconnect
      ledger = Nabu::Store.connect(File.join(dir, "history.sqlite3"))
      ledger.create_table(:runs) { Integer :id }
      Nabu::Store::FoldVersion.record!(ledger, 0)
      ledger.disconnect

      Nabu::Store.connect(File.join(dir, "history.sqlite3")).disconnect
      refute Nabu::Normalize.legacy_fold?, "the ledger is not the library"
      Nabu::Store.connect(catalog_path, readonly: true).disconnect
      assert Nabu::Normalize.legacy_fold?, "a read-only open of an old catalog folds by its rules"
      assert_equal "நதி", Nabu::Normalize.search_form("நீதி", language: "ta")
    end
  end

  def test_opening_an_old_index_adopts_its_fold
    Dir.mktmpdir do |dir|
      path = File.join(dir, "fulltext.sqlite3")
      fulltext = Nabu::Store.connect_fulltext(path)
      fulltext.run(Nabu::Store::Indexer::CREATE_TABLE)
      Nabu::Store::FoldVersion.record!(fulltext, 1)
      fulltext.disconnect
      Nabu::Store.connect_fulltext(path).disconnect
      assert Nabu::Normalize.legacy_fold?
    end
  end
end
