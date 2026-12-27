# frozen_string_literal: true

# The Han dictionary keys: the Unihan fields the dictionary shelf does not
# carry, precompiled from the held Unihan members (canonical/unihan) so the
# Han character card and the sign lookup read ONE indexed lookup — the
# positions of a character in the great printed dictionaries (Kangxi
# zidian, Hanyu Da Zidian, Morohashi's Dai Kan-Wa jiten, the Song-edition
# Guangyun, Karlgren's Grammata Serica Recensa), its structure keys
# (Casey's phonetic series, the Cangjie code, the four-corner code) and its
# Cantonese readings. One row per (character, field, value):
#
# - codepoint: the character's code point (integer)
# - field:     the Unihan field name (kMorohashi, kGSR, kCantonese, …)
# - value:     one item of the field, verbatim ("14913:E0101", "0535a")
# - key:       the item folded for lookup (leading zeros and variation
#              selector tags dropped, letters cased one way)
#
# Written by Store::HanKeys (drop-and-reproject, a pure function of
# canonical/unihan — the derivability law).
Sequel.migration do
  change do
    create_table(:han_keys) do
      Integer :codepoint, null: false
      String :field, null: false
      String :value, null: false
      String :key, null: false
      index %i[field key]
      index :codepoint
    end
  end
end
