# frozen_string_literal: true

# The diachrony of the most frequent index terms, counted ahead: what
# `vocab --by-century WORD` prints for a very frequent word (καί, et, the)
# without grouping millions of the index's per-token rows at question
# time.
#
# - century_term_words: per (term, scope, document language, licence
#   class, century) the dated documents attesting the term and its tokens
#   there; scope 0 counts every passage of a document, scope 1 only its
#   passages in the document's own language (what --lang reads). A row
#   with no century carries the scope's totals: the distinct documents and
#   those whose dates span more than one century.
# - century_term_list: the terms counted, with the passages each was
#   found in; a term not listed is counted at question time.
# - century_term_sources: each source's state when the terms were counted
#   (its last index refresh, member count and a digest of its century
#   words). Any source whose state has moved since makes the command count
#   at question time.
#
# Derived: re-derived wholesale by its builder (Store::CenturyTermWords)
# in both rebuild flavours and every builder refresh; empty tables are
# the honest "not built", answered by the question-time count.
Sequel.migration do
  up do
    create_table(:century_term_words) do
      String :term, null: false
      Integer :same_language, null: false
      String :document_language
      String :license_class
      Integer :century
      Integer :documents, null: false
      Integer :words, null: false
      Integer :spanning, null: false, default: 0
      index %i[term same_language]
    end

    create_table(:century_term_list) do
      String :term, primary_key: true
      Integer :passages, null: false
    end

    create_table(:century_term_sources) do
      Integer :source_id, primary_key: true
      String :refreshed_at
      Integer :members
      String :century_words
    end
  end

  down do
    drop_table(:century_term_sources)
    drop_table(:century_term_list)
    drop_table(:century_term_words)
  end
end
