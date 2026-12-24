# frozen_string_literal: true

# Plant one lemma-layer row (Store::LemmaLayers) on a passage: a lemma
# asserted by +layer+ (a Store::Source) rather than the passage's own
# source, written through the layer writer so the index records the layer.
# The readers' licence tests lay a non-commercial layer row on an open
# passage with it.
module LemmaLayerRows
  module_function

  def plant(fulltext, passage, lemma:, form:, layer:, tier: "silver")
    Nabu::Store::LemmaLayers.insert_rows!(fulltext, [{
                                            lemma_folded: Nabu::Normalize.search_form(lemma,
                                                                                      language: passage.language),
                                            lemma_raw: lemma, passage_id: passage.id, language: passage.language,
                                            surface_forms: form, tier: tier, tokens: 1,
                                            layer_source_id: layer.id
                                          }])
  end
end
