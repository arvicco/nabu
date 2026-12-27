# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Store
  # Store::BuilderWrite — the one write step of every builder of a derived
  # table: replace in one transaction, inside the catalogue's write window,
  # retried on a busy catalogue, and an empty result where rows were held
  # rolled back as an error.
  class BuilderWriteTest < Minitest::Test
    Write = Nabu::Store::BuilderWrite

    def setup
      @db = Sequel.connect("sqlite::memory:")
      @db.create_table(:built) { Integer :n }
    end

    def teardown
      @db.disconnect
      Write.retry_seconds = nil
    end

    def replace(values, **)
      Write.replace!(@db, builder: "test rows", rows: -> { @db[:built] }, **) do
        @db[:built].delete
        values.each { |n| @db[:built].insert(n: n) }
        values.size
      end
    end

    def test_rows_are_replaced_and_the_blocks_value_returned
      assert_equal 2, replace([1, 2])
      assert_equal 1, replace([3])
      assert_equal [3], @db[:built].select_map(:n)
    end

    def test_an_empty_result_where_rows_were_held_rolls_back_and_fails
      replace([1, 2])
      error = assert_raises(Write::EmptyBuild) { replace([]) }
      assert_equal "test rows: the build found nothing to write where the last build held rows; " \
                   "the old rows are kept", error.message
      assert_equal [1, 2], @db[:built].select_map(:n)
    end

    def test_an_empty_result_on_an_empty_table_is_no_error
      assert_equal 0, replace([])
    end

    def test_a_declared_legitimate_empty_replaces
      replace([1])
      replace([], allow_empty: true)
      assert_empty @db[:built].all
    end

    def test_inside_a_callers_transaction_it_joins_it
      @db.transaction do
        replace([1])
        assert @db.in_transaction?
      end
      assert_equal [1], @db[:built].select_map(:n)
    end

    def test_a_writer_outside_the_window_past_the_wait_raises_locked
      Dir.mktmpdir do |dir|
        path = File.join(dir, "catalog.sqlite3")
        db = Sequel.connect("sqlite://#{path}", timeout: 50)
        db.create_table(:built) { Integer :n }
        holder = Sequel.connect("sqlite://#{path}", timeout: 50)
        holder.run("BEGIN IMMEDIATE")
        Write.retry_seconds = 0.05
        error = assert_raises(Write::Locked) do
          Write.write!(db, builder: "test rows", wait: 0.2) { db[:built].insert(n: 1) }
        end
        assert_match(/test rows: the catalogue stayed locked by another writer/, error.message)
        holder.run("ROLLBACK")
        assert_empty db[:built].all
        holder.disconnect
        db.disconnect
      end
    end

    def test_rows_of_an_absent_table_is_an_empty_dataset
      assert_empty Write.rows_of(@db, :absent)
      @db[:built].insert(n: 1)
      refute_empty Write.rows_of(@db, :built)
    end
  end
end
