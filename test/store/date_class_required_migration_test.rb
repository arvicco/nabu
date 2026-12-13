# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "digest"
require "sequel/extensions/migration"

module Store
  # Migration 058: every document_axes row carries a date class. The NULL
  # rows (an extractor's own artifact/typed date) become "artifact", the
  # labeled classes stay, and the column refuses to hold NULL again: a
  # writer that omits the class or passes nil gets "artifact" (SQLite's
  # NOT NULL ON CONFLICT REPLACE falls back to the column default), so
  # no extractor can mint a classless row.
  class DateClassRequiredMigrationTest < Minitest::Test
    BEFORE = 57
    AFTER = 58

    def setup
      @dir = Dir.mktmpdir("nabu-058")
      @db = Sequel.sqlite(File.join(@dir, "catalog.sqlite3"))
      migrate(BEFORE)
      seed!
    end

    def teardown
      @db.disconnect
      FileUtils.remove_entry(@dir)
    end

    def test_null_rows_become_artifact_and_labeled_rows_keep_their_class
      migrate(AFTER)
      classes = @db[:document_axes].order(:id).select_map(%i[id axis_source date_class])
      assert_equal [[@ids[0], "hgv", "artifact"], [@ids[1], "perseus-latin", "edition"],
                    [@ids[2], "glaux", "composition"]], classes
    end

    def test_every_other_column_survives_the_copy
      before = @db[:document_axes].order(:id).all.map { |row| row.except(:date_class) }
      migrate(AFTER)
      assert_equal(before, @db[:document_axes].order(:id).all.map { |row| row.except(:date_class) })
    end

    def test_a_writer_omitting_or_nulling_the_class_gets_artifact
      migrate(AFTER)
      omitted = @db[:document_axes].insert(document_id: @document, not_before: 10, not_after: 20, axis_source: "x")
      nulled = @db[:document_axes].insert(document_id: @document, not_before: 10, axis_source: "x", date_class: nil)
      @db[:document_axes].multi_insert([{ document_id: @document, axis_source: "y", date_class: nil },
                                        { document_id: @document, axis_source: "y", date_class: "edition" }])
      assert_equal "artifact", @db[:document_axes].where(id: omitted).get(:date_class)
      assert_equal "artifact", @db[:document_axes].where(id: nulled).get(:date_class)
      assert_equal %w[artifact edition], @db[:document_axes].where(axis_source: "y").order(:id).select_map(:date_class)
      assert_equal 0, @db[:document_axes].where(date_class: nil).count
    end

    def test_the_indexes_and_the_id_sequence_survive
      migrate(AFTER)
      indexes = @db.indexes(:document_axes).values.map { |spec| spec[:columns] }
      assert_includes indexes, [:document_id]
      assert_includes indexes, %i[not_before not_after]
      assert_includes indexes, [:place_name]
      fresh = @db[:document_axes].insert(document_id: @document, axis_source: "z")
      assert_operator fresh, :>, @ids.max, "new ids continue past the copied rows"
    end

    def test_down_restores_a_nullable_class
      migrate(AFTER)
      migrate(BEFORE)
      id = @db[:document_axes].insert(document_id: @document, axis_source: "x", date_class: nil)
      assert_nil @db[:document_axes].where(id: id).get(:date_class)
      assert_equal "edition", @db[:document_axes].where(id: @ids[1]).get(:date_class)
    end

    private

    def migrate(version)
      Sequel::Migrator.run(@db, Nabu::Store::MIGRATIONS_DIR, target: version,
                                                             allow_missing_migration_files: true)
    end

    def seed!
      source = @db[:sources].insert(slug: "s", name: "S", adapter_class: "TestAdapter", license_class: "open")
      @document = @db[:documents].insert(source_id: source, urn: "urn:d", title: "d", language: "lat",
                                         content_sha256: Digest::SHA256.hexdigest("d"), revision: 1,
                                         withdrawn: false)
      @ids = [
        @db[:document_axes].insert(document_id: @document, not_before: -113, not_after: -113, precision: "exact",
                                   date_raw: "113 v.Chr.", place_name: "Oxyrhynchus", axis_source: "hgv"),
        @db[:document_axes].insert(document_id: @document, not_before: 1881, not_after: 1881, date_raw: "1881",
                                   axis_source: "perseus-latin", date_class: "edition"),
        @db[:document_axes].insert(document_id: @document, not_before: -800, not_after: -701, axis_source: "glaux",
                                   date_class: "composition", place_lat: 1.5, place_lon: 2.5,
                                   artifact_script: "Grek", passage_seq_from: 3, passage_seq_to: 4)
      ]
    end
  end
end
