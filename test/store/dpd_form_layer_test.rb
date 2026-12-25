# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Store
  # Nabu::Store::DpdFormLayer — the Digital Pāḷi Dictionary's form lookup
  # laid on the held tipitaka-lk Pāli as a lemma layer (Store::LemmaLayers):
  # every word matched exactly against DPD's form table, every candidate
  # lemma kept, each row naming dpd as the source that asserted it. The rig:
  # the REAL tipitaka-lk fixture files parsed by their adapter and loaded as
  # passages (the Pāli roots and their Sinhala siblings), and the form table
  # built from the REAL cut of the pinned DPD release database
  # (test/fixtures/dpd-forms/README.md).
  class DpdFormLayerTest < Minitest::Test
    include StoreTestDB

    HELD = Nabu::TestSupport.fixtures("tipitaka-lk")
    FORMS = File.join(Nabu::TestSupport.fixtures("dpd-forms"), "dpd.db.tar.xz")

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @held = Nabu::Store::Source.create(slug: "tipitaka-lk", name: "tipitaka.lk", adapter_class: "TestAdapter",
                                         license_class: "research_private")
      @dpd = Nabu::Store::Source.create(slug: "dpd", name: "DPD", adapter_class: "TestAdapter",
                                        license_class: "nc")
      @dpd_dir = Dir.mktmpdir("dpd-form-layer")
      seed_held_passages
    end

    def teardown
      @fulltext.disconnect
      FileUtils.remove_entry(@dpd_dir)
    end

    def seed_held_passages
      adapter = Nabu::Adapters::TipitakaLk.new
      adapter.discover(HELD).each do |ref|
        parsed = adapter.parse(ref)
        document = Nabu::Store::Document.create(source_id: @held.id, urn: parsed.urn, title: parsed.urn,
                                                language: parsed.language, content_sha256: "x", revision: 1)
        parsed.passages.each_with_index do |passage, index|
          Nabu::Store::Passage.create(
            document_id: document.id, urn: passage.urn, sequence: index, language: parsed.language,
            text: passage.text, text_normalized: Nabu::Normalize.search_form(passage.text, language: parsed.language),
            content_sha_raw: "x", revision: 1
          )
        end
      end
    end

    def build_table!
      Nabu::DpdForms.build_from_archive!(archive: FORMS, out_path: Nabu::DpdForms.table_path(@dpd_dir),
                                         archive_sha256: "fixture")
    end

    def layers = Nabu::Store::LemmaLayers.layers_in({ "dpd" => @dpd_dir })

    def rebuild!
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, lemma_layers: layers)
    end

    def lemma_rows = @fulltext[Nabu::Store::Indexer::LEMMA_TABLE]

    def rows_of(urn)
      id = @catalog[:passages].where(urn: urn).get(:id)
      lemma_rows.where(passage_id: id).order(:lemma_folded).all
    end

    def test_dpd_is_a_registered_layer_on_the_held_tipitaka_lk_pali
      FileUtils.touch(File.join(@dpd_dir, "dpd.txt"))
      layer = layers.first
      assert_equal %w[dpd tipitaka-lk pli], [layer.slug, layer.target, layer.language]
    end

    def test_every_word_lays_its_candidate_lemmas_naming_dpd
      build_table!
      rebuild!
      rows = rows_of("urn:nabu:tipitaka-lk:kn-khp:2.8") # ධම්මං සරණං ගච්ඡාමි.
      assert_equal(%w[dhamma gacchati sarana], rows.map { |row| row[:lemma_folded] })
      assert(rows.all? { |row| row[:layer_source_id] == @dpd.id }, "every row names dpd")
      assert(rows.all? { |row| row[:tier] == "silver" }, "an automatic lookup is silver")
      assert_equal "ධම්මං", rows.first[:surface_forms], "the surface form is the HELD word"
      assert_equal [@dpd.id], Nabu::Store::LemmaLayers.layer_ids(@fulltext)
    end

    def test_an_ambiguous_word_keeps_every_candidate
      build_table!
      rebuild!
      # atta-an-11:1.8 holds අත්ථෙන (atthena): attha and the adverb atthena.
      folded = rows_of("urn:nabu:tipitaka-lk:atta-an-11:1.8").map { |row| row[:lemma_raw] }
      assert_includes folded, "attha"
      assert_includes folded, "atthena"
    end

    def test_a_compound_dpd_lists_only_by_its_splits_lays_every_part
      build_table!
      rebuild!
      raws = rows_of("urn:nabu:tipitaka-lk:atta-an-11:1.5").map { |row| row[:lemma_raw] }
      %w[sutta ādi vaṇṇanā].each { |lemma| assert_includes raws, lemma }
    end

    def test_the_sinhala_translation_and_unheld_forms_get_nothing
      build_table!
      rebuild!
      sinhala = @catalog[:passages].where(language: "si").select_map(:id)
      refute_empty sinhala
      assert_equal 0, lemma_rows.where(passage_id: sinhala).count, "the layer lies on the Pāli only"
      raws = rows_of("urn:nabu:tipitaka-lk:atta-an-11:21.13").flat_map { |row| row[:surface_forms].split(", ") }
      refute_includes raws, "තීහාධිකදියඩ්ඪසතප්පමාණමිති", "a form DPD does not list asserts no lemma"
    end

    def test_the_projection_reports_its_census
      build_table!
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, lemma_layers: nil)
      result = Nabu::Store::LemmaLayers.apply!(catalog: @catalog, fulltext: @fulltext, layers: layers).fetch("dpd")
      assert_equal lemma_rows.count, result.rows
      assert_operator result.passages, :>, 13
      assert_equal 0, result.mismatched
      assert_equal 0, result.gold_items
    end

    def test_without_the_form_table_the_layer_lays_nothing
      FileUtils.touch(File.join(@dpd_dir, "dpd.txt")) # the dictionary export held, the table not yet fetched
      rebuild!
      assert_equal 0, lemma_rows.count
    end

    def test_a_slice_refresh_lays_the_rows_again_and_twice_is_the_same
      build_table!
      rebuild!
      before = lemma_rows.count
      refute_predicate before, :zero?
      Nabu::Store::Indexer.refresh_source!(catalog: @catalog, fulltext: @fulltext, slug: "tipitaka-lk",
                                           lemma_layers: layers)
      assert_equal before, lemma_rows.count
      rebuild!
      assert_equal before, lemma_rows.count
    end

    def test_the_row_class_is_the_stricter_of_the_passage_and_dpd
      build_table!
      rebuild!
      query = Nabu::Query::LemmaLayers.new(catalog: @catalog, fulltext: @fulltext)
      assert_equal "research_private", query.row_class("research_private", @dpd.id)
      assert_equal "nc", query.row_class("open", @dpd.id), "an nc lemma never rides out as an open passage's"
    end
  end
end
