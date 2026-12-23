# frozen_string_literal: true

# Relative frequency for the lemma card: the language stage on
# lemma_rollup, and the denominators a rate per million words divides by.
#
# - lemma_rollup.stage: the lect stage of the attesting document
#   ("grc:koi", "lat:cla" — the anchor:stage head of the document's
#   materialized lect resolution, variety/script/ortho dropped), set only
#   when the attestation's passage language is the document's own code or
#   the stage's anchor; NULL = unstaged. The natural key gains the column.
# - lemma_denominators: the lemmatized words of each (language, century,
#   basis, stage, grade, source) cell — the sum of lemma_rollup's
#   occurrences over every lemma (attestations_once the sum of the
#   count-once column). A word is one lemma attestation, the index grain:
#   one distinct lemma in one passage. A few thousand rows, so the card
#   reads a rate's denominator by index, never by summing the rollup at
#   question time.
#
# Derived: both are re-derived wholesale with the lemma rollups (rebuild,
# builders:refresh) and per source after a sync. Rows standing before the
# next re-derivation read stage NULL and no denominators — the card says
# so and names the refresh.
Sequel.migration do
  up do
    alter_table(:lemma_rollup) do
      add_column :stage, String
      drop_index nil, name: :lemma_rollup_key
      add_index %i[lemma language century basis stage grade source_id], unique: true, name: :lemma_rollup_key
    end

    create_table(:lemma_denominators) do
      String :language, null: false
      Integer :century
      String :basis
      String :stage
      String :grade, null: false
      foreign_key :source_id, :sources, null: false
      Integer :attestations, null: false
      Integer :attestations_once
      index %i[language grade century]
      index :source_id
    end
  end

  down do
    drop_table(:lemma_denominators)
    alter_table(:lemma_rollup) do
      drop_index nil, name: :lemma_rollup_key
      drop_column :stage
      add_index %i[lemma language century basis grade source_id], unique: true, name: :lemma_rollup_key
    end
  end
end
