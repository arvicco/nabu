# frozen_string_literal: true

require "test_helper"

module Query
  # One fold for a Tibetan lemma across the readers: search and the lemma
  # card already take a lemma typed with or without its closing tsheg
  # (LemmaKeys.query_variants); the dictionary lookup, the gloss batch of
  # the search hits, the etymology walk and the name forms take it the same
  # way. The dictionaries store the citation form ཆོས; the lemma layers and
  # readers type ཆོས་ (the tsheg after the last syllable, as Tibetan writes).
  class TibetanTshegFoldTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      source = @catalog[:sources].insert(slug: "shelves", name: "Shelves", adapter_class: "Fixture",
                                         license_class: "attribution")
      dict = @catalog[:dictionaries].insert(source_id: source, slug: "e84000-glossary", title: "84000",
                                            language: "xct")
      { "ཆོས" => "dharma", "འགྲོ" => "to go" }.each do |headword, gloss|
        @catalog[:dictionary_entries].insert(
          dictionary_id: dict, urn: "urn:nabu:dict:e84000:#{gloss}", entry_id: gloss,
          key_raw: headword, headword: headword,
          headword_folded: Nabu::Normalize.search_form(headword, language: "xct"),
          gloss: gloss, body: "#{headword} — #{gloss}", content_sha256: "x", revision: 1, withdrawn: false
        )
      end
    end

    def define
      Nabu::Query::Define.new(catalog: @catalog, lects: nil, lila: nil, verb_lemma: nil, form_lemma: nil,
                              form_tables: nil)
    end

    def test_a_lemma_typed_with_its_closing_tsheg_finds_the_citation_form
      assert_equal ["urn:nabu:dict:e84000:dharma"], define.run("ཆོས་", lang: "xct").map(&:urn)
      assert_equal ["urn:nabu:dict:e84000:dharma"], define.run("ཆོས་").map(&:urn)
      assert_equal ["urn:nabu:dict:e84000:dharma"], define.run("ཆོས", lang: "xct").map(&:urn)
    end

    # The search hit's gloss: the lemma layer stores ཆོས་ and the shelf ཆོས.
    def test_the_gloss_batch_reads_a_tsheg_closed_lemma
      glosses = define.glosses([["ཆོས་", "xct"], ["འགྲོ་", "xct"]])
      assert_equal "dharma", glosses[["ཆོས་", "xct"]]
      assert_equal "to go", glosses[["འགྲོ་", "xct"]]
    end

    # vocab: a lemma written with and without its closing tsheg is one
    # lemma, and its corpus frequency is read from an index keyed either
    # way (today's index keys the tsheg-closed form, the next rebuild's the
    # citation form).
    def test_vocab_folds_the_closing_tsheg_and_reads_either_index
      fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      source = Nabu::Store::Source.create(slug: "classical-tibetan", name: "CT", adapter_class: "T",
                                          license_class: "open")
      doc = Nabu::Store::Document.create(source_id: source.id, urn: "urn:x:t", title: "T", language: "xct",
                                         content_sha256: "x", revision: 1, withdrawn: false)
      other = Nabu::Store::Document.create(source_id: source.id, urn: "urn:x:o", title: "O", language: "xct",
                                           content_sha256: "y", revision: 1, withdrawn: false)
      [[doc, %w[ཆོས་ ཆོས འགྲོ་]], [other, %w[ཆོས་ ཆོས་ མི་]]].each_with_index do |(document, lemmas), i|
        tokens = lemmas.map { |lemma| { "lemma" => lemma, "form" => lemma } }
        Nabu::Store::Passage.create(document_id: document.id, urn: "#{document.urn}:1", sequence: i, language: "xct",
                                    text: lemmas.join, text_normalized: lemmas.join,
                                    annotations_json: JSON.generate({ "tokens" => tokens }),
                                    content_sha_raw: "x#{i}", revision: 1, withdrawn: false)
      end
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: fulltext)
      profile = -> { Nabu::Query::Vocab.new(catalog: @catalog, fulltext: fulltext).run("urn:x:t") }
      fresh = profile.call
      assert_equal 2, fresh.distinct_lemmas, "ཆོས་ and ཆོས are one lemma"
      table = fulltext[Nabu::Store::Indexer::LEMMA_TABLE]
      table.where(lemma_folded: Nabu::LemmaKeys.fold("ཆོས", language: "xct"))
           .update(lemma_folded: Nabu::Normalize.search_form("ཆོས་", language: "xct"))
      read = ->(result) { result.distinctive.map { |entry| [entry.lemma, entry.corpus_freq] } }
      assert_equal read.call(fresh), read.call(profile.call)
    ensure
      fulltext&.disconnect
    end

    def test_other_scripts_fold_as_before
      assert_equal LemmaKeysFolds.query_forms("λόγος"), Nabu::LemmaKeys.query_variants("λόγος")
    end

    # The plain fold, as every non-Tibetan reader saw it.
    module LemmaKeysFolds
      def self.query_forms(form) = Nabu::Normalize.query_forms(form)
    end
  end
end
