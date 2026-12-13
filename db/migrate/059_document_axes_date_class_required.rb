# frozen_string_literal: true

# Every document_axes row carries a date class (architecture §15).
#
# Migration 034 added date_class as a labeling column where NULL meant
# "the source's own artifact/typed date", and every reader coalesced NULL
# to "artifact". That left a fourth, unnamed value on 2.4 M rows and made
# each new reader repeat the coalesce. Here the NULL rows become
# "artifact" and the column is rebuilt as
#
#   date_class varchar(255) NOT NULL ON CONFLICT REPLACE DEFAULT 'artifact'
#
# so a writer that omits the class, or passes nil, stores "artifact": the
# REPLACE resolution of a NOT NULL constraint substitutes the column
# default. No extractor has to change to stay valid, and no row can be
# classless again. The classes are artifact | composition | edition |
# silver (Nabu::Query::DateBasis::KNOWN).
#
# SQLite cannot alter a column constraint in place, so the table is
# copied: same columns, same ids (the AUTOINCREMENT sequence follows the
# copied maximum), same three indexes. The table is derived (rebuilt from
# canonical by every timeline pass), so the copy carries no unique data.
Sequel.migration do
  columns = "id, document_id, not_before, not_after, precision, date_raw, place_name, place_ref, axis_source, " \
            "passage_seq_from, passage_seq_to, artifact_script, artifact_script_note, place_lat, place_lon, date_class"

  # The migration DSL is a BasicObject, so Kernel#proc and #lambda are not in scope.
  rebuild = Proc.new do |db, date_class, select| # rubocop:disable Style/Proc
    db.run(<<~SQL)
      CREATE TABLE `document_axes_v2` (`id` integer NOT NULL PRIMARY KEY AUTOINCREMENT,
        `document_id` integer NOT NULL REFERENCES `documents`, `not_before` integer, `not_after` integer,
        `precision` varchar(255), `date_raw` varchar(255), `place_name` varchar(255), `place_ref` varchar(255),
        `axis_source` varchar(255) NOT NULL, `passage_seq_from` integer, `passage_seq_to` integer,
        `artifact_script` varchar(255), `artifact_script_note` varchar(255), `place_lat` double precision,
        `place_lon` double precision, `date_class` #{date_class})
    SQL
    db.run("INSERT INTO document_axes_v2 (#{columns}) SELECT #{select} FROM document_axes ORDER BY id")
    db.drop_table(:document_axes)
    db.rename_table(:document_axes_v2, :document_axes)
    db.alter_table(:document_axes) do
      add_index :document_id
      add_index %i[not_before not_after]
      add_index :place_name
    end
  end

  up do
    rebuild.call(self, "varchar(255) NOT NULL ON CONFLICT REPLACE DEFAULT 'artifact'",
                 columns.sub(/date_class\z/, "coalesce(date_class, 'artifact')"))
  end

  down do
    # The nullable 034 shape; the "artifact" labels stay (they read the
    # same through every coalescing reader).
    rebuild.call(self, "varchar(255)", columns)
  end
end
