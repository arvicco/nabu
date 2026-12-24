# frozen_string_literal: true

# Running-word counts for the lemma card's rate per million words.
#
# - lemma_rollup.tokens: the cell's running words of the lemma — every
#   token carrying it, a lemma repeated inside a passage counted each
#   time (the fulltext passage_lemmas.tokens column summed). occurrences
#   stays the passage grain (one per distinct lemma per passage).
# - lemma_denominators.tokens: the cell's running words over every lemma
#   — the denominator in the numerator's unit.
#
# NULL = not known: a rollup built off a lemma index that predates the
# token count (it arrives with the next full rebuild of the fulltext
# index), or a cell any of whose index rows lacks it. The card then keeps
# the passage-attestation rate and says so. Derived: re-derived with the
# lemma rollups (rebuild, builders:refresh, per source after a sync).
Sequel.migration do
  up do
    alter_table(:lemma_rollup) { add_column :tokens, Integer }
    alter_table(:lemma_denominators) { add_column :tokens, Integer }
  end

  down do
    alter_table(:lemma_denominators) { drop_column :tokens }
    alter_table(:lemma_rollup) { drop_column :tokens }
  end
end
