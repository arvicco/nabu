# frozen_string_literal: true

# The distinct findspot texts of the id-less documents, for the place
# card's unlinked tail (Query::Place#unlinked): `nabu place NAME` counts,
# per source, the live documents without a gazetteer id whose captured
# findspot text contains the name. A substring cannot seek, so the card
# walked the whole id-less findspot index at each call (migration 060:
# about 810,000 entries on the live library, 2026-12-28); the distinct
# texts are about a tenth of that.
#
# findspot_texts — one row per (source, folded findspot text): the four
# captured texts ($.place.ancient, $.place.modern, $.place.settlement,
# $.findspot), each lowered as the card lowers it (SQLite lower()) and
# joined by the unit separator (char 31, which no query term carries), and
# the number of live id-less documents of that source carrying exactly
# those texts. A document matches a term when one of its texts contains
# it, which is when the joined text contains it.
#
# findspot_texts_stamps — what the build covered: the builder's code, and
# per source its live document count at the build (a source whose count
# moved since, or whose sync changed its documents, reads live).
#
# Derived: re-derived by its builder (Store::FindspotTexts) in both
# rebuild flavours, the builder refresh and `rake builders:findspot_texts`;
# empty tables are the honest "not built", and the card then walks the
# index as before.
Sequel.migration do
  up do
    create_table(:findspot_texts) do
      Integer :source_id, null: false
      String :folded, text: true, null: false
      Integer :documents, null: false
    end

    create_table(:findspot_texts_stamps) do
      String :key, primary_key: true
      String :value, null: false
    end
  end

  down do
    drop_table(:findspot_texts_stamps)
    drop_table(:findspot_texts)
  end
end
