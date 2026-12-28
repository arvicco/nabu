# frozen_string_literal: true

# The sign search index: what `nabu char --as component|sense|<language>`,
# the sign tool and the sign screen read to find signs by what they are
# made of, what they mean and how they are read — one indexed lookup,
# never a scan of the dictionary shelves at question time.
#
# sign_search — one row per (script, kind, key, sign, field):
#   script  cuneiform | hieroglyph | han
#   kind    component (key = a component the sign contains: a Han
#           character, an OSL sign name, a hieroglyph) | sense (key = one
#           word of a gloss, folded) | reading (key = a reading, folded;
#           field = the language: cantonese, korean, vietnamese,
#           middle-chinese, old-chinese)
#   sign    the sign itself: the Han character or hieroglyph, the OSL sign
#           name for cuneiform
#   glyph   the rendered glyph where one is encoded
#   field   which data answered (a gloss field, a reading's language)
#   text    what the reader is shown beside the sign (the gloss, the
#           reading as spelled, the decomposition)
#   depth   component: 1 = a direct component, 2 = inside a component;
#           sense: 0 = what the sign means, 1 = what it depicts
#   weight  how many held passages carry the glyph (the character postings
#           when the index was built): the order a long list is read in
#
# sign_search_stamps — what the build was made from (each input's size)
# and when.
#
# Derived: re-derived wholesale by its builder (Store::SignSearch) in both
# rebuild flavours, every builder refresh and `rake builders:sign_search`;
# empty tables are the honest "not built".
Sequel.migration do
  up do
    create_table(:sign_search) do
      String :script, null: false
      String :kind, null: false
      String :key, null: false
      String :sign, null: false
      String :glyph
      String :field
      String :text
      Integer :depth, null: false, default: 1
      Integer :weight, null: false, default: 0
      index %i[kind key]
    end

    create_table(:sign_search_stamps) do
      String :key, primary_key: true
      String :value, null: false
    end
  end

  down do
    drop_table(:sign_search_stamps)
    drop_table(:sign_search)
  end
end
