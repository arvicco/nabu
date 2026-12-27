# frozen_string_literal: true

require "test_helper"

module Store
  # Nabu::Store::BommFlamencaProjection — BOMM's lemmatised opening of
  # Flamenca laid on the held Carcassonne manuscript. The rig: the REAL
  # cometa fixture (pages 1–2 of BmC 34) parsed by the cometa adapter into
  # live passages, and the REAL trimmed BOMM tree (its first 400 tokens).
  class BommFlamencaProjectionTest < Minitest::Test
    include StoreTestDB

    LAYER_DIR = Nabu::TestSupport.fixtures("bomm")
    COMETA = Nabu::TestSupport.fixtures("cometa")
    URN = "urn:nabu:cometa:bmc-34"

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @cometa = Nabu::Store::Source.create(slug: "cometa", name: "COMETA", adapter_class: "TestAdapter",
                                           license_class: "attribution")
      @bomm = Nabu::Store::Source.create(slug: "bomm", name: "BOMM", adapter_class: "TestAdapter",
                                         license_class: "attribution")
      seed
    end

    def teardown
      @fulltext.disconnect
    end

    def seed
      adapter = Nabu::Adapters::Cometa.new
      ref = adapter.discover(COMETA).find { |candidate| candidate.id == URN }
      parsed = adapter.parse(ref)
      document = Nabu::Store::Document.create(source_id: @cometa.id, urn: URN, title: "Flamenca", language: "pro",
                                              content_sha256: "x", revision: 1)
      parsed.each_with_index do |passage, index|
        Nabu::Store::Passage.create(document_id: document.id, urn: passage.urn, sequence: index,
                                    language: passage.language, text: passage.text,
                                    text_normalized: passage.text_normalized, content_sha_raw: "x", revision: 1)
      end
    end

    def layers = Nabu::Store::LemmaLayers.layers_in({ "bomm" => LAYER_DIR })

    def apply = Nabu::Store::LemmaLayers.apply!(catalog: @catalog, fulltext: @fulltext, layers: layers).fetch("bomm")

    def rows_of(suffix)
      id = @catalog[:passages].where(urn: "#{URN}:#{suffix}").get(:id)
      @fulltext[Nabu::Store::Indexer::LEMMA_TABLE].where(passage_id: id).order(:lemma_folded).all
    end

    def test_the_layer_is_registered_on_cometa_in_old_occitan
      assert_equal ["bomm"], layers.map(&:slug)
      assert_equal "cometa", layers.first.target
      assert_equal "pro", layers.first.language
    end

    def test_the_first_verse_takes_its_lemmas_as_silver_layer_rows
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, lemma_layers: nil)
      apply
      rows = rows_of("p0001.r1.l1")
      assert_equal %w[apęrt dire pǫisas tọt ẹn lor].sort, rows.map { |row| row[:lemma_raw] }.sort
      assert(rows.all? { |row| row[:layer_source_id] == @bomm.id })
      assert(rows.all? { |row| row[:tier] == "silver" })
      assert_equal "poissas", rows.find { |row| row[:lemma_raw] == "pǫisas" }[:surface_forms]
    end

    def test_an_enclitic_cut_off_by_the_editors_lands_on_the_manuscripts_joined_word
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, lemma_layers: nil)
      apply
      lemmas = rows_of("p0001.r1.l2").map { |row| row[:lemma_raw] }
      assert_includes lemmas, "me", "no -m (BOMM) is the manuscript's nom"
      assert_includes lemmas, "nọṉ"
    end

    def test_the_census_counts_what_landed
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, lemma_layers: nil)
      result = apply
      assert_operator result.passages, :>=, 40, "the 400 tokens cover the first forty-odd verses"
      assert_operator result.mismatched, :<, 30
      assert_operator result.rows, :>, 200
    end
  end
end
