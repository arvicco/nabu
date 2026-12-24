# frozen_string_literal: true

# The lemma table as a fulltext file built BEFORE the lemma layers carries
# it (fts_lemma stage v2): no layer_source_id column, the four-column
# postings index, and no passage_lemma_layers table. Tests downgrade a
# freshly built index into that shape to pin that every reader and the
# slice-refresh write path keep answering exactly as before until the
# next full rebuild.
module OldLemmaShape
  module_function

  def downgrade!(fulltext)
    table = Nabu::Store::Indexer::LEMMA_TABLE
    rows = fulltext[table].all.map { |row| row.except(:layer_source_id) }
    fulltext.drop_table(table)
    fulltext.create_table(table) do
      String :lemma_folded, null: false
      String :lemma_raw, null: false
      Integer :passage_id, null: false
      String :language, null: false
      String :surface_forms, null: false
      String :tier, null: false
      Integer :tokens
    end
    fulltext[table].multi_insert(rows)
    fulltext.add_index(table, %i[lemma_folded tier passage_id language],
                       name: Nabu::Store::Indexer::LEMMA_POSTINGS_INDEX)
    fulltext.add_index(table, :passage_id)
    fulltext.add_index(table, :language)
    fulltext.drop_table?(Nabu::Store::LemmaLayers::LAYERS_TABLE)
    fulltext
  end
end
