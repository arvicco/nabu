# frozen_string_literal: true

# Each passage's document, readable without the passage row.
#
# A search under a date window, a place or another document-grain filter
# first learns which documents its candidate passages belong to, and only
# the passages of documents that pass those filters are probed in full
# (Query::Search#document_first). Read through the table, that first step
# visits one wide row per candidate — a common Greek word under a century
# window is some 77,000 random reads of 32 KB pages on a first run; read
# through this index, whose entries are a few bytes in passage-id order,
# the same ids sit a thousand to a page.
#
# Derived: an index on columns every load writes, so a rebuild recreates it
# with the table.
Sequel.migration do
  up do
    alter_table(:passages) { add_index %i[id document_id], name: :passages_id_document_index }
  end

  down do
    alter_table(:passages) { drop_index nil, name: :passages_id_document_index }
  end
end
