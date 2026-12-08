# frozen_string_literal: true

# The same-sentence link (Store::SameSentenceLinks) and the count-once
# columns of lemma_rollup.
#
# - same_sentence_links: one row per gold passage that belongs to a group
#   of identical gold sentences (same language, same normalized text) held
#   in more than one source. group_key is the sha256 head of the
#   normalized text; words its whitespace-token length; gold_lemmas the
#   passage's gold passage_lemmas rows at build time. linked is false for
#   a group below the length floor (recorded so the report can measure
#   it, never discounted); counted is false for a copy discounted in
#   favour of the group's primary copy (the declared source precedence).
#   A passage in no group has no row — it counts.
# - lemma_rollup.occurrences_once / documents_once: the occurrences and
#   documents of the row with discounted copies left out — what
#   library-wide gold figures read. occurrences / documents stay every
#   copy (the per-source desk view). NULL = the rollup predates this
#   migration and has not been re-derived since; the readers refuse it.
#
# Derived: rebuilt wholesale with the lemma rollups.
Sequel.migration do
  change do
    create_table(:same_sentence_links) do
      Integer :passage_id, null: false, primary_key: true
      foreign_key :source_id, :sources, null: false
      String :language, null: false
      String :group_key, null: false
      Integer :words, null: false
      Integer :gold_lemmas, null: false
      TrueClass :linked, null: false
      TrueClass :counted, null: false
      index %i[language group_key]
    end

    alter_table(:lemma_rollup) do
      add_column :occurrences_once, Integer
      add_column :documents_once, Integer
    end
  end
end
