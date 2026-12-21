# frozen_string_literal: true

# The loans posting: the per-passage loan-origin counts a language-contact
# source stores in its own annotations ("loans": {code => token count} —
# CopticTtParser tallies them from each token's lang) projected into one
# row per (code, passage). Until now the facet was read in place, a
# json_each probe per candidate passage — fine under a term or one shelf,
# but a term-less library-wide `search --loans CODE` had to walk every
# live passage's annotations before its first line. Here the code's
# passages are one primary-key range, in passage order.
#
# - code_key: the code downcased (the facet's case-insensitive house
#   rule — verbatim upstream names like "Akkadian" match as typed or
#   folded); code: the code verbatim, for the census.
# - document_id / source_id ride along so the per-source census and the
#   saturation enumeration read this table alone.
# - WITHOUT ROWID with (code_key, passage_id, code) as the key: the code's
#   range IS its passage list, sorted. No FK constraints (the
#   passage_facets reasoning: derived wholesale from rows the builder
#   just read).
#
# Rebuild-regenerated (Store::LoanIndex, from the loaded passages'
# annotations_json — itself f(canonical)); wholesale per source at sync.
# On an existing catalog this migration only creates the empty table and
# its index; the next rebuild fills it.
Sequel.migration do
  change do
    create_table(:passage_loans, without_rowid: true) do
      String :code_key, null: false
      Integer :passage_id, null: false
      String :code, null: false
      Integer :document_id, null: false
      Integer :source_id, null: false
      Integer :tokens, null: false
      primary_key %i[code_key passage_id code]

      index :source_id
    end
  end
end
