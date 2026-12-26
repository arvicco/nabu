# frozen_string_literal: true

# The numbered senses of a dictionary entry, and which sense each of its
# citations stands in — so a reader can ask for the attestations of ONE
# sense of a word (λόγος "computation, reckoning" with Hdt. 3.142, against
# λόγος "verbal expression" with Il. 15.393), not one flat list per entry.
#
# - dictionary_senses: one row per upstream <sense>, seq keeping entry
#   order. label is the numeral the dictionary prints ("VI", "a"; NULL for
#   an unnumbered sense), path the way down the sense tree ("VI.a"), level
#   its depth (upstream's own @level where given), gloss its opening words.
# - dictionary_citations.sense_seq: the seq of the sense the citation
#   stands in; NULL before the first sense, and on every shelf whose parser
#   reads no sense structure.
#
# Both are content of the entry (part of its content hash, appended only
# when present), replaced wholesale when the entry is revised. Derived: the
# whole table re-mints on rebuild; rows loaded before the sense-reading
# reparse simply carry no senses yet.
Sequel.migration do
  change do
    create_table(:dictionary_senses) do
      primary_key :id
      foreign_key :dictionary_entry_id, :dictionary_entries, null: false
      Integer :seq, null: false
      String :label
      String :path, null: false
      Integer :level, null: false
      String :gloss

      index %i[dictionary_entry_id seq], unique: true
    end

    alter_table(:dictionary_citations) do
      add_column :sense_seq, Integer
    end
  end
end
