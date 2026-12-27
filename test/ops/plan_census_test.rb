# frozen_string_literal: true

require "test_helper"
require "nabu/ops/plan_census"

# The plan census's own mechanics, on a small in-memory database: every
# prepared statement is captured with its plan, full scans are read
# through aliases, a constrained virtual table is not a scan, shapes fold
# literals so a query per row shows as a repeated shape, and the
# read-only capture refuses writes before SQLite sees them.
class PlanCensusTest < Minitest::Test
  Census = Nabu::Ops::PlanCensus

  def setup
    @db = SQLite3::Database.new(":memory:")
    @db.execute_batch(<<~SQL)
      CREATE TABLE passages(id INTEGER PRIMARY KEY, urn TEXT, document_id INTEGER);
      CREATE INDEX passages_urn ON passages(urn);
      CREATE TABLE documents(id INTEGER PRIMARY KEY, title TEXT);
      CREATE VIRTUAL TABLE passages_fts USING fts5(text);
      INSERT INTO documents VALUES (1, 'a'), (2, 'b');
      INSERT INTO passages VALUES (1, 'u:1', 1), (2, 'u:2', 2);
    SQL
  end

  def test_capture_records_every_statement_with_its_plan
    statements, value = Census.capture do
      @db.execute("SELECT * FROM passages WHERE urn = ?", ["u:1"])
      :done
    end
    assert_equal :done, value
    assert_equal 1, statements.size
    statement = statements.first
    assert_equal ":memory:", statement.database
    assert_match(/SEARCH passages USING INDEX passages_urn/, statement.plan.join("\n"))
    assert_empty Census.full_scans(statement)
  end

  def test_outside_a_capture_nothing_is_recorded
    @db.execute("SELECT * FROM passages")
    statements, = Census.capture { nil }
    assert_empty statements
  end

  def test_full_scans_resolve_aliases_and_count_covering_index_scans
    statements, = Census.capture do
      @db.execute("SELECT p.id FROM passages AS p JOIN documents d ON d.id = p.document_id")
      @db.execute("SELECT count(*) FROM passages")
    end
    assert_equal([%w[passages], %w[passages]], statements.map { |s| Census.full_scans(s) })
  end

  # Sequel's table probe (`SELECT NULL FROM t LIMIT 1`) and a column read
  # (`LIMIT 0`) read one row at most: bounded, not a scan. A filter under
  # the limit is not bounded — it reads until a row matches.
  def test_a_bare_limited_read_of_one_table_is_bounded
    statements, = Census.capture do
      @db.execute("SELECT NULL AS 'nil' FROM `passages` LIMIT 1")
      @db.execute("SELECT * FROM passages LIMIT 0")
      @db.execute("SELECT * FROM passages WHERE document_id = 9 LIMIT 1")
    end
    assert_equal([[], [], %w[passages]], statements.map { |s| Census.full_scans(s) })
  end

  # Sequel writes an empty IN list as `(1 = 0)`: a filter that cannot
  # match reads nothing, whatever the plan says.
  def test_a_filter_that_cannot_match_reads_nothing
    statements, = Census.capture do
      @db.execute("SELECT * FROM passages WHERE ((document_id = 1) AND (1 = 0))")
      @db.execute("SELECT * FROM passages WHERE (1 = 0)")
      @db.execute("SELECT * FROM passages WHERE ((document_id = 1) OR (1 = 0))")
    end
    assert_equal([[], [], %w[passages]], statements.map { |s| Census.full_scans(s) })
  end

  # The plan's skeleton: which tables are read whole and which through
  # an index, aliases resolved; index choice and sorter lines dropped.
  def test_skeleton_names_each_tables_access
    statements, = Census.capture do
      @db.execute("SELECT p.id FROM passages AS p JOIN documents d ON d.id = p.document_id ORDER BY p.urn")
    end
    assert_equal ["SCAN passages", "SEARCH documents"], Census.skeleton(statements.first)
  end

  # A view named like a table (the links union) is read through a
  # co-routine: `SCAN links` then walks the view's own rows, which the
  # plan's other lines already account for.
  def test_a_scan_of_a_co_routine_is_not_a_scan_of_the_table
    # the live library's plan of `links URN` (2026-12-27), as SQLite printed it
    statement = Census::Statement.new(
      database: "links.sqlite3", sql: "SELECT * FROM `links` WHERE (`from_urn` = 'u')",
      plan: ["CO-ROUTINE links", "COMPOUND QUERY", "LEFT-MOST SUBQUERY",
             "SEARCH main.links USING INDEX links_from_urn_kind_index (from_urn=?)", "UNION ALL",
             "SEARCH l USING INDEX links_from_urn_kind_index (from_urn=?)",
             "SEARCH r USING INTEGER PRIMARY KEY (rowid=?)", "SCAN links"]
    )
    assert_empty Census.full_scans(statement)
    refute_includes Census.skeleton(statement), "SCAN links"
  end

  def test_a_virtual_table_is_a_scan_only_without_a_constraint
    statements, = Census.capture do
      @db.execute("SELECT rowid FROM passages_fts WHERE passages_fts MATCH ?", ["x"])
      @db.execute("SELECT rowid FROM passages_fts")
      @db.execute("SELECT max(rowid) AS max FROM passages_fts LIMIT 1") # the module's own min/max path
      @db.execute("SELECT rowid FROM passages_fts WHERE rowid > 5")
    end
    assert_equal([[], %w[passages_fts], [], []], statements.map { |s| Census.full_scans(s) })
  end

  def test_shapes_fold_literals_and_lists_so_a_query_per_row_repeats
    small, = Census.capture { per_row([1]) }
    large, = Census.capture { per_row([1, 2]) }
    growth = Census.growth(small, large)
    assert_equal 1, growth.size
    shape, before, after = growth.first
    assert_match(/WHERE id = \?/, shape[1])
    assert_equal [1, 2], [before, after]
    assert_empty Census.growth(large, small), "fewer statements on more rows is not growth"
    branch, = Census.capture { @db.execute("SELECT * FROM documents WHERE title = 'a'") }
    assert_empty Census.growth([], branch), "one statement on a path the smaller library did not take is no repeat"
    assert_equal 1, Census.growth([], branch + branch).size, "the same statement twice on the larger library is"

    bounded_small, = Census.capture { @db.execute("SELECT * FROM passages WHERE id IN (1)") }
    bounded_large, = Census.capture { @db.execute("SELECT * FROM passages WHERE id IN (1, 2, 3)") }
    assert_empty Census.growth(bounded_small, bounded_large), "a longer IN list is the same shape"
  end

  def test_read_only_capture_refuses_writes_but_allows_temp_tables_and_settings
    Dir.mktmpdir("plan-census") do |dir|
      db = SQLite3::Database.new(File.join(dir, "catalog.sqlite3"))
      db.execute_batch("CREATE TABLE passages(id INTEGER PRIMARY KEY, urn TEXT); INSERT INTO passages VALUES (1, 'u');")
      db.execute_batch("CREATE VIRTUAL TABLE passages_fts USING fts5(text)")
      statements, _, refused = Census.capture(read_only: true) do
        db.execute("PRAGMA cache_size = 100")
        db.execute("CREATE TEMP TABLE picked(id INTEGER)")
        db.execute("INSERT INTO picked VALUES (1)")
        db.execute("SELECT * FROM picked")
        db.execute("CREATE VIRTUAL TABLE IF NOT EXISTS temp.vocab USING fts5vocab('main', 'passages_fts', 'row')")
        @db.execute("CREATE TABLE scratch(x)") # an in-memory helper database: nothing reaches disk
        assert_raises(Census::WriteRefused) { db.execute("INSERT INTO passages VALUES (3, 'u:3')") }
        assert_raises(Census::WriteRefused) { db.execute("PRAGMA wal_checkpoint(TRUNCATE)") }
        assert_raises(Census::WriteRefused) { db.execute("DELETE FROM passages") }
      end
      assert_equal 6, statements.size
      assert_equal 3, refused.size
      assert_equal 1, db.get_first_value("SELECT count(*) FROM passages"), "nothing was written"
      assert_equal "catalog.sqlite3", statements.first.database
    ensure
      db&.close
    end
  end

  def test_run_keeps_the_commands_output_and_exit_status
    cli = Class.new do
      def self.start(argv)
        puts "hello #{argv.first}"
        exit 3
      end
    end
    run = Census.run(["x"], cli: cli)
    assert_equal "hello x\n", run.out
    assert_equal 3, run.status
    assert_nil run.error
  end

  private

  def per_row(ids)
    ids.each { |id| @db.execute("SELECT * FROM documents WHERE id = #{id}") }
  end
end
