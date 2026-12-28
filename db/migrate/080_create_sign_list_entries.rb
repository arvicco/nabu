# frozen_string_literal: true

# The per-system sign lists, precompiled for the sign card: every sign of
# every held list (Nabu::SignLists — the SigLA Linear A sign list, the
# Raetic and Lepontic character pages …), one row per (list, sign), so the
# card of a Unicode sign and the lookup of a list number read ONE indexed
# lookup, never the list's file at question time.
#
#   list          the list's slug (the source that holds it)
#   script        the writing system, in words
#   number        the sign's number or label in the list, as it writes it
#   number_key    the number folded for lookup (case, padding zeros)
#   codepoint     the Unicode code point the sign is encoded at, or NULL
#   name          the sign's name in its tradition, or NULL
#   value         its sound value or reading, or NULL
#   fields        the list's other facts, a JSON array of [label, value]
#   attestations  how often the list's own corpus attests it, or NULL
#   position      its place in the list
#
# Derived: re-derived wholesale with the sign search index (the sign search
# builder, Store::SignLists) — a pure function of canonical/ and the held
# UCD; empty is the honest "not built".
Sequel.migration do
  change do
    create_table(:sign_list_entries) do
      String :list, null: false
      String :script, null: false
      String :number, null: false
      String :number_key, null: false
      Integer :codepoint
      String :name
      String :value
      String :fields, text: true
      Integer :attestations
      Integer :position
      index :codepoint
      index :number_key
    end
  end
end
