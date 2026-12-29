# frozen_string_literal: true

# The running words of the library per source and passage language, and
# the copies a word count reads once (Store::SourceWords): what the word
# commands (`freq`, `keywords`, `collocates --words`) take a scope's size
# from, exactly, instead of estimating it from a sample.
#
# source_words — one row per (source, passage language): the live
# passages of live documents the full-text index holds and their tokens
# (the index's own size record). An unset language is stored as "".
#
# source_word_stamps — each source's index state when its rows were
# counted (its last index refresh and member count): a source whose state
# has moved since is counted as it stands, copies and all, and its words
# estimated.
#
# word_copy_runs — runs of passage ids [lo, hi] that are copies of a text
# another holding carries: a document the work registry files as an
# edition of a work whose fullest edition in that language is another
# document, and a same-sentence copy that is not the counted one. Each
# run is of one source, one passage language and one copied source, and
# carries the passages and tokens the index holds inside it.
#
# century_term_words.source_id — the frequent terms' diachrony kept per
# source, so a source that moved since the build is counted alone at
# question time and the other sources' rows still answer. Rows built
# before this column hold NULL there, read as before (per language).
#
# Derived: re-derived wholesale by their builders in both rebuild
# flavours, every builder refresh and `rake builders:source_words`; empty
# tables are the honest "not built", answered as before the tables
# existed.
Sequel.migration do
  up do
    create_table(:source_words) do
      Integer :source_id, null: false
      String :language, null: false
      Integer :passages, null: false
      Integer :words, null: false
      primary_key %i[source_id language]
      index :language
    end

    create_table(:source_word_stamps) do
      Integer :source_id, primary_key: true
      String :refreshed_at
      Integer :members
      Integer :high_water, null: false
    end

    create_table(:word_copy_runs) do
      Integer :lo, primary_key: true
      Integer :hi, null: false
      Integer :source_id, null: false
      Integer :primary_source_id, null: false
      String :language, null: false
      Integer :passages, null: false
      Integer :words, null: false
      index :source_id
    end

    alter_table(:century_term_words) do
      add_column :source_id, Integer
    end
  end

  down do
    alter_table(:century_term_words) do
      drop_column :source_id
    end
    drop_table(:word_copy_runs)
    drop_table(:source_word_stamps)
    drop_table(:source_words)
  end
end
