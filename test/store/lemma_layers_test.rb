# frozen_string_literal: true

require "test_helper"
require "json"

module Store
  # Nabu::Store::LemmaLayers — one source's lemmas laid on another source's
  # passages, each row naming the source that asserted it. The rig: the REAL
  # held SuttaCentral root files of the suttacentral fixtures loaded as
  # passages (urn:nabu:suttacentral:<segment>, pli), and the REAL trimmed
  # pali-canon-lemmas tree as the layer — the same texts on both sides
  # (test/fixtures/pali-canon-lemmas/README.md).
  class LemmaLayersTest < Minitest::Test
    include StoreTestDB

    LAYER_DIR = Nabu::TestSupport.fixtures("pali-canon-lemmas")
    HELD_ROOT = File.join(Nabu::TestSupport.fixtures("suttacentral"), "root", "pli", "ms")

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @sutta = Nabu::Store::Source.create(slug: "suttacentral", name: "SC", adapter_class: "TestAdapter",
                                          license_class: "open")
      @layer_source = Nabu::Store::Source.create(slug: "pali-canon-lemmas", name: "Pali lemmas",
                                                 adapter_class: "TestAdapter", license_class: "nc")
      seed_held_passages
    end

    def teardown
      @fulltext.disconnect
    end

    # Every non-blank held segment as a live pli passage, one document per
    # held root file.
    def seed_held_passages
      Dir.glob(File.join(HELD_ROOT, "**", "*_root-pli-ms.json")).each do |path|
        stem = File.basename(path).split("_").first
        document = Nabu::Store::Document.create(source_id: @sutta.id, urn: "urn:nabu:suttacentral:#{stem}",
                                                title: stem, language: "pli", content_sha256: "x", revision: 1)
        JSON.parse(File.read(path)).each_with_index do |(segment, text), index|
          next if text.strip.empty?

          Nabu::Store::Passage.create(
            document_id: document.id, urn: "urn:nabu:suttacentral:#{segment}", sequence: index, language: "pli",
            text: text, text_normalized: Nabu::Normalize.search_form(text, language: "pli"),
            content_sha_raw: "x", revision: 1
          )
        end
      end
    end

    def layers = Nabu::Store::LemmaLayers.layers_in(LAYER_DIR.then { |dir| { "pali-canon-lemmas" => dir } })

    def rebuild!(lemma_layers: layers)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, lemma_layers: lemma_layers)
    end

    def lemma_rows = @fulltext[Nabu::Store::Indexer::LEMMA_TABLE]

    def rows_of(segment)
      id = @catalog[:passages].where(urn: "urn:nabu:suttacentral:#{segment}").get(:id)
      lemma_rows.where(passage_id: id).order(:lemma_folded).all
    end

    def test_layer_rows_carry_the_asserting_source_and_keep_the_held_forms
      rebuild!
      rows = rows_of("sn1.45:0.1")
      assert_equal(%w[nikāya saṃyutta], rows.map { |row| row[:lemma_raw] })
      assert(rows.all? { |row| row[:layer_source_id] == @layer_source.id }, "every row names the layer source")
      assert(rows.all? { |row| row[:tier] == "silver" }, "upstream-automatic lemmas are silver")
      assert_equal "Saṁyutta", rows.find { |row| row[:lemma_raw] == "saṃyutta" }[:surface_forms],
                   "the surface form is the HELD word (case and ṁ as held)"
      assert_equal "samyutta", rows.find { |row| row[:lemma_raw] == "saṃyutta" }[:lemma_folded]
    end

    def test_a_hand_judgment_is_gold_and_replaces_the_automatic_lemma_of_its_token
      rebuild!
      rows = rows_of("dhp25:3")
      kayira = rows.find { |row| row[:lemma_raw] == "kayirā" }
      refute_nil kayira, "DPD's editor's headword for the token"
      assert_equal "gold", kayira[:tier]
      assert_equal "kayirātha", kayira[:surface_forms]
      assert_nil(rows.find { |row| row[:lemma_raw] == "karoti" },
                 "the automatic lemma the editor overruled is not asserted beside the gold one")
      assert_equal %w[gold], rows_of("dhp21:1").map { |row| row[:tier] }.uniq
    end

    def test_a_sandhi_token_asserts_each_component_and_a_judged_component_is_gold
      rebuild!
      rows = rows_of("dhp28:5").to_h { |row| [row[:lemma_raw], row] }
      assert_equal %w[bhūmaṭṭha iva pabbataṭṭha], rows.keys.sort
      assert_equal "gold", rows.fetch("pabbataṭṭha")[:tier], "comp_idx 0 judged by the editor"
      assert_equal "silver", rows.fetch("iva")[:tier], "the unjudged component stays automatic"
      assert_equal "Pabbataṭṭhova", rows.fetch("iva")[:surface_forms], "a component is attested by the held word"
      assert_equal 1, rows.fetch("iva")[:tokens]
    end

    def test_the_projection_reports_its_census_and_registers_the_layer
      rebuild!(lemma_layers: nil)
      assert_empty Nabu::Store::LemmaLayers.layer_ids(@fulltext)
      result = Nabu::Store::LemmaLayers.apply!(catalog: @catalog, fulltext: @fulltext, layers: layers)
                                       .fetch("pali-canon-lemmas")
      assert_equal 95, result.passages, "every held segment of the fixture texts joins"
      assert_equal 0, result.mismatched
      assert_equal lemma_rows.count, result.rows
      assert_equal 62, result.gold_items, "every located gold line on a held segment lands"
      assert_equal [@layer_source.id], Nabu::Store::LemmaLayers.layer_ids(@fulltext)
    end

    def test_a_word_order_disagreement_lands_no_rows_for_that_segment
      passage = Nabu::Store::Passage.first(urn: "urn:nabu:suttacentral:sn1.45:0.1")
      passage.update(text: "Nikāya Saṁyutta 1.45")
      rebuild!
      assert_empty rows_of("sn1.45:0.1"), "parity is asserted per segment, never forced"
      refute_empty rows_of("dhp21:1")
    end

    def test_own_rows_keep_a_null_source_and_come_out_unchanged
      document = Nabu::Store::Document.create(source_id: @sutta.id, urn: "urn:d:own", title: "own",
                                              language: "grc", content_sha256: "x", revision: 1)
      Nabu::Store::Passage.create(document_id: document.id, urn: "urn:d:own:1", sequence: 0, language: "grc",
                                  text: "λέγει", text_normalized: "λεγει", content_sha_raw: "x", revision: 1,
                                  annotations_json: JSON.generate({ "tokens" => [{ "lemma" => "λέγω",
                                                                                   "form" => "λέγει" }] }))
      rebuild!(lemma_layers: nil)
      own = lemma_rows.where(lemma_raw: "λέγω").first
      assert_nil own[:layer_source_id], "NULL = asserted by the passage's own source"
      assert_equal 1, lemma_rows.count, "no layer given: no layer rows"
      assert_empty Nabu::Store::LemmaLayers.layer_ids(@fulltext)
    end

    def test_a_slice_refresh_of_the_target_source_re_applies_the_layer
      rebuild!
      before = lemma_rows.exclude(layer_source_id: nil).count
      refute_predicate before, :zero?
      Nabu::Store::Indexer.refresh_source!(catalog: @catalog, fulltext: @fulltext, slug: "suttacentral",
                                           lemma_layers: layers)
      assert_equal before, lemma_rows.exclude(layer_source_id: nil).count,
                   "the slice delete strips the layer rows of its passages; the refresh lays them again"
    end

    def test_layers_in_takes_only_registered_layers_with_a_tree
      Dir.mktmpdir do |dir|
        assert_empty Nabu::Store::LemmaLayers.layers_in({ "pali-canon-lemmas" => File.join(dir, "absent") })
        assert_empty Nabu::Store::LemmaLayers.layers_in({ "suttacentral" => LAYER_DIR })
      end
      assert_equal ["pali-canon-lemmas"], layers.map(&:slug)
      assert_equal "suttacentral", layers.first.target
    end
  end
end
