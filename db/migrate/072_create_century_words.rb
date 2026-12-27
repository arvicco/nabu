# frozen_string_literal: true

# The words of the dated library, century by century: the denominator a
# rate per million words divides by in `vocab --by-century`.
#
# One row per (century, document language, passage language, licence
# class, source): how many dated documents and passages fall in that century and
# how many words their text holds. A word is a token of the full-text
# index (the index's own count of the passage's text, its document-size
# record), so the numerator — the matching words the same index finds —
# is counted on the same scale. The century is the one `vocab
# --by-century` buckets a document in: its earliest upstream year (an
# open start falling back to the end), the print year of an edition only
# when nothing else dates the text, silver estimates never.
#
# Derived: re-derived wholesale by its builder (Store::CenturyWords) in
# both rebuild flavours and every builder refresh; an empty table is the
# honest "not built yet" the command words plainly.
Sequel.migration do
  up do
    create_table(:century_words) do
      Integer :century, null: false
      String :document_language
      String :language
      String :license_class
      foreign_key :source_id, :sources, null: false
      Integer :documents, null: false
      Integer :passages, null: false
      Integer :words, null: false
      index %i[language century]
    end
  end

  down do
    drop_table(:century_words)
  end
end
