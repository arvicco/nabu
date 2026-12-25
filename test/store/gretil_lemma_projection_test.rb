# frozen_string_literal: true

require "test_helper"

module Store
  # Nabu::Store::GretilLemmaProjection — Hellwig's GRETIL lemmas laid on the
  # held gretil passages. The rig: the REAL held TEI of two works parsed by
  # the gretil parser into live passages (urn:nabu:gretil:<stem>, san-Latn),
  # and the REAL lemma tree of test/fixtures/gretil-lemmas as the layer.
  class GretilLemmaProjectionTest < Minitest::Test
    include StoreTestDB

    LAYER_DIR = Nabu::TestSupport.fixtures("gretil-lemmas")
    HELD = {
      "sa_bAdarAyaNa-brahmasUtra" => File.join(Nabu::TestSupport.fixtures("gretil"), "sa_bAdarAyaNa-brahmasUtra.xml"),
      "sa_antarvyAptisamarthana" => File.join(LAYER_DIR, "held", "sa_antarvyAptisamarthana.xml")
    }.freeze

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @gretil = Nabu::Store::Source.create(slug: "gretil", name: "GRETIL", adapter_class: "TestAdapter",
                                           license_class: "nc")
      @layer_source = Nabu::Store::Source.create(slug: "gretil-lemmas", name: "GRETIL lemmas",
                                                 adapter_class: "TestAdapter", license_class: "nc")
      HELD.each { |stem, path| seed(stem, path) }
    end

    def teardown
      @fulltext.disconnect
    end

    def seed(stem, path)
      urn = "urn:nabu:gretil:#{stem}"
      parsed = Nabu::Adapters::GretilParser.new.parse(path, urn: urn, language: "san-Latn", title: stem)
      document = Nabu::Store::Document.create(source_id: @gretil.id, urn: urn, title: stem, language: "san-Latn",
                                              content_sha256: "x", revision: 1)
      parsed.passages.each_with_index do |passage, index|
        Nabu::Store::Passage.create(document_id: document.id, urn: passage.urn, sequence: index,
                                    language: passage.language, text: passage.text,
                                    text_normalized: Nabu::Normalize.search_form(passage.text, language: "san"),
                                    content_sha_raw: "x", revision: 1)
      end
    end

    def layers = Nabu::Store::LemmaLayers.layers_in({ "gretil-lemmas" => LAYER_DIR })

    def rebuild!(lemma_layers: layers)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, lemma_layers: lemma_layers)
    end

    def lemma_rows = @fulltext[Nabu::Store::Indexer::LEMMA_TABLE]

    def rows_of(urn)
      id = @catalog[:passages].where(urn: urn).get(:id)
      lemma_rows.where(passage_id: id).order(:lemma_folded).all
    end

    def test_the_layer_is_registered_on_gretil_in_sanskrit
      assert_equal ["gretil-lemmas"], layers.map(&:slug)
      assert_equal "gretil", layers.first.target
    end

    def test_a_line_lands_its_lemmas_on_the_held_verse_as_silver_layer_rows
      rebuild!
      rows = rows_of("urn:nabu:gretil:sa_bAdarAyaNa-brahmasUtra:1,1.1")
      assert_equal %w[atas atha brahman jijñāsā], rows.map { |row| row[:lemma_raw] }.sort
      assert(rows.all? { |row| row[:layer_source_id] == @layer_source.id }, "every row names the layer source")
      assert(rows.all? { |row| row[:tier] == "silver" }, "upstream-automatic lemmas are silver")
      assert(rows.all? { |row| row[:language] == "san-Latn" }, "a row carries its passage's language")
      assert_equal "jijnasa", rows.find { |row| row[:lemma_raw] == "jijñāsā" }[:lemma_folded]
      assert_equal [""], rows.map { |row| row[:surface_forms] }.uniq, "upstream gives no surface forms"
    end

    def test_the_projection_reports_its_census_and_registers_the_layer
      rebuild!(lemma_layers: nil)
      result = Nabu::Store::LemmaLayers.apply!(catalog: @catalog, fulltext: @fulltext, layers: layers)
                                       .fetch("gretil-lemmas")
      # brahmasūtra: 545 of 545 lines on 545 verses; antarvyāptisamarthana:
      # 181 of 185 paired lines on 21 of 22 prose passages (4 lines differ
      # from the held TEI); maitreyavyākaraṇa-C names no held document.
      assert_equal 545 + 21, result.passages
      assert_equal 4, result.mismatched
      assert_equal lemma_rows.count, result.rows
      assert_equal 2776 + 1036, result.rows
      assert_equal [@layer_source.id], Nabu::Store::LemmaLayers.layer_ids(@fulltext)
    end

    def test_a_held_text_that_disagrees_lands_no_rows_for_that_line
      urn = "urn:nabu:gretil:sa_bAdarAyaNa-brahmasUtra:1,1.2"
      Nabu::Store::Passage.first(urn: urn).update(text: "yato vā imāni bhūtāni jāyante")
      rebuild!
      assert_empty rows_of(urn), "the line's text is checked against the held text, never forced"
      refute_empty rows_of("urn:nabu:gretil:sa_bAdarAyaNa-brahmasUtra:1,1.3"), "the next line still lands"
    end

    def test_a_slice_refresh_of_gretil_re_applies_the_layer
      rebuild!
      before = lemma_rows.exclude(layer_source_id: nil).count
      refute_predicate before, :zero?
      Nabu::Store::Indexer.refresh_source!(catalog: @catalog, fulltext: @fulltext, slug: "gretil",
                                           lemma_layers: layers)
      assert_equal before, lemma_rows.exclude(layer_source_id: nil).count
    end
  end
end
