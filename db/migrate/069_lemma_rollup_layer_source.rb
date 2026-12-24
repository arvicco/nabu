# frozen_string_literal: true

# The source that ASSERTED a lemma attestation, where it is not the
# passage's own (a lemma layer: one source's lemmas laid on another
# source's passages — the lemmatized Pāli canon on the SuttaCentral text).
#
# - lemma_rollup.layer_source_id: the layer source of the cell's index rows
#   (the fulltext passage_lemmas.layer_source_id); NULL = the passage's own
#   source asserted them, which is every row before the first layer. The
#   natural key gains the column, so a layer's attestations never merge
#   into the passage source's cell: each cell carries one licence, the
#   stricter of its passage source's and its layer's.
# - lemma_denominators.layer_source_id: the same split of the rate's
#   denominators.
#
# source_id keeps meaning the passage's source (the documents are there).
# Derived: re-derived with the lemma rollups (rebuild, builders:refresh,
# per source after a sync). Rows standing before the next re-derivation
# read NULL — the passage's own source — which is what every one of them is.
Sequel.migration do
  up do
    alter_table(:lemma_rollup) do
      add_column :layer_source_id, Integer # a sources.id; NULL = the passage's own source
      drop_index nil, name: :lemma_rollup_key
      add_index %i[lemma language century basis stage grade source_id layer_source_id], unique: true,
                                                                                        name: :lemma_rollup_key
    end
    alter_table(:lemma_denominators) { add_column :layer_source_id, Integer }
  end

  down do
    alter_table(:lemma_denominators) { drop_column :layer_source_id }
    alter_table(:lemma_rollup) do
      drop_index nil, name: :lemma_rollup_key
      drop_column :layer_source_id
      add_index %i[lemma language century basis stage grade source_id], unique: true, name: :lemma_rollup_key
    end
  end
end
