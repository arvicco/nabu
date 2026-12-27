# frozen_string_literal: true

# The prepared strata of the live passages: what `export passages
# --stratum ...` draws its seeded sample from without reading every
# passage of the scope.
#
# passage_strata_cells — one row per fine cell (source, language,
# century, script, raw-OCR flag, licence class, unproofread document,
# unproofread page) with its live passage count (population) and how
# many of its passages the pool keeps (pooled).
#
# passage_strata — the pool: per fine cell, the passages with the lowest
# seed-independent pool ranks (a hash of the urn), at most the builder's
# cap per cell; a cell under the cap is held whole.
#
# passage_strata_documents — the document counts the sample's manifest
# notes report (raw-OCR and unproofread documents left out), per source
# and licence class, so a draw never scans the documents table for them.
#
# passage_strata_stamps — what the build was made from (each source's
# last sync and replay, the passage high-water mark, a checksum of the
# timeline's document dates, the builder's code and cap): a mismatch
# reads as stale and the command falls back to its full scan, saying so.
#
# Derived: re-derived by its builder (Store::PassageStrata) in both
# rebuild flavours and by `rake builders:passage_strata`; empty tables
# are the honest "not built".
Sequel.migration do
  up do
    create_table(:passage_strata_cells) do
      primary_key :id
      Integer :source_id, null: false
      String :language
      Integer :century
      String :script
      TrueClass :ocr, null: false
      String :license_class
      TrueClass :unproofread_document, null: false
      TrueClass :unproofread_page, null: false
      Integer :population, null: false
      Integer :pooled, null: false
      index :language
      index :source_id
    end

    create_table(:passage_strata) do
      Integer :cell_id, null: false
      Integer :pool_rank, null: false
      String :urn, null: false
      index %i[cell_id pool_rank]
    end

    create_table(:passage_strata_documents) do
      Integer :source_id, null: false
      String :license_class
      Integer :ocr, null: false
      Integer :unproofread, null: false
    end

    create_table(:passage_strata_stamps) do
      String :key, primary_key: true
      String :value, null: false
    end
  end

  down do
    drop_table(:passage_strata_stamps)
    drop_table(:passage_strata_documents)
    drop_table(:passage_strata)
    drop_table(:passage_strata_cells)
  end
end
