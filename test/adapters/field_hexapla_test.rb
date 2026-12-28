# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "support/adapter_conformance"

module Adapters
  # field-hexapla: Frederick Field's Origenis Hexaplorum quae supersunt
  # (Oxford 1875) as transcribed by a language model from the Toronto scans
  # (I. M. Itkin, github.com/mitkin89/field-hexapla, tag 1.1.0 = Zenodo
  # 24519472). Fixtures: Ruth whole, trimmed Genesis / Psalms /
  # Ecclesiastes, and one specimen of each rejected grain — see
  # test/fixtures/field-hexapla/README.md.
  class FieldHexaplaTest < Minitest::Test
    include AdapterConformance
    include StoreTestDB

    FIXTURES = Nabu::TestSupport.fixtures("field-hexapla")
    URN = "urn:nabu:field-hexapla:"

    def conformance_adapter = Nabu::Adapters::FieldHexapla.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "field-hexapla"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(token) = documents.find { |d| d.urn == "#{URN}#{token}" } || flunk("#{token} missing")
    def verse(token, ref) = doc(token).passages.find { |p| p.urn == "#{URN}#{token}:#{ref}" } || flunk("#{ref} missing")

    # -- manifest and registry ------------------------------------------------

    def test_manifest_is_attribution_with_the_licence_verbatim_and_the_quality_stated
      manifest = Nabu::Adapters::FieldHexapla.manifest
      assert_equal "attribution", manifest.license_class
      assert_includes manifest.license, "Creative Commons Attribution 4.0 International License (CC BY 4.0)"
      assert_includes manifest.license, "is in the public domain"
      assert_includes manifest.credit, "doi:10.5281/zenodo.24519472"
    end

    def test_the_registry_row_is_wired_in_the_core_tier
      registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
      entry = registry["field-hexapla"]
      assert_equal Nabu::Adapters::FieldHexapla, entry.adapter_class
      assert entry.wired, "wired after the verified first sync of 2026-12-28"
    end

    # -- discovery: one document per book, the rejected grains counted -----------

    def test_one_document_per_book_under_the_house_book_tokens
      assert_equal %W[#{URN}ecc #{URN}gen #{URN}isa #{URN}psa #{URN}rut], documents.map(&:urn).sort
      assert_equal "Field, Hexapla — Genesis", doc("gen").title
      assert_equal "GEN", doc("gen").metadata["book_token"]
      assert_equal 2, doc("psa").metadata["volume"]
    end

    def test_the_rejected_grains_are_skipped_by_rule_and_named
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal [4, 0], [skips.skipped_by_rule, skips.unrecognized]
      joined = skips.notes.join(" | ")
      %w[transcription footnotes-en assessments morphology].each { |grain| assert_includes joined, grain }
    end

    def test_a_workdir_without_the_data_folder_yields_nothing
      Dir.mktmpdir { |dir| assert_empty conformance_adapter.discover(dir).to_a }
    end

    # -- passages: one per MT verse, the readings as printed ---------------------

    def test_one_passage_per_mt_verse_in_numeric_order
      ruth = doc("rut")
      assert_equal 39, ruth.passages.size, "Ruth's 39 verse keys"
      refs = ruth.passages.map { |p| p.urn.split(":").last.split(".").map(&:to_i) }
      assert_equal refs.sort, refs
      assert_equal "grc", ruth.passages.first.language
    end

    def test_symmachus_at_genesis_1_2_reads_as_field_prints_it
      # Field I, p. 7 (Gen. 1:2): Σ. ἡ δὲ γῆ ἐγένετο ἀργὸν καὶ ἀδιάκριτον.
      passage = verse("gen", "1.2")
      assert_includes passage.text, "Σ. ἡ δὲ γῆ ἐγένετο ἀργὸν καὶ ἀδιάκριτον."
      assert_includes passage.text, "’Α. ἡ δὲ γῆ ἦν κένωμα καὶ οὐθέν."
      refute_match(/\^\d/, passage.text, "footnote markers leave the reading text")
      symmachus = passage.annotations["units"].first["readings"].find { |r| r["translators"] == ["Symmachus"] }
      assert_equal "ἡ δὲ γῆ ἐγένετο ἀργὸν καὶ ἀδιάκριτον.", symmachus["text"]
      assert_equal ["Σ."], symmachus["sigla"]
    end

    def test_isaiah_7_14_carries_the_three_with_neanis
      # Field II, p. 443 (Isa. 7:14): for the LXX's ἡ παρθένος, "Ἀ. Σ. Θ. ἡ νεᾶνις".
      passage = verse("isa", "7.14")
      assert_includes passage.text, "ἡ παρθένος (Ἀ. Σ. Θ. ἡ νεᾶνις)"
      assert_equal ["Aquila", "LXX", "Symmachus", "Theodotion", "the Three"], passage.annotations["translators"]
      aquila = passage.annotations["units"].first["readings"].find { |r| r["translators"] == ["Aquila"] }
      assert_includes aquila["text"], "ἰδοὺ ἡ νεᾶνις ἐν γαστρὶ συλλαμβάνει"
    end

    def test_the_translators_are_a_passage_facet
      assert_equal ["Aquila", "LXX", "Symmachus", "Theodotion", "the Syrian"],
                   verse("gen", "1.2").annotations["translators"]
      assert_equal ["LXX", "the others", "Aquila", "Theodotion"].sort, verse("ecc", "1.2").annotations["translators"]
      grouped = verse("ecc", "1.2").annotations["units"].last["readings"].last
      assert_equal %w[Aquila Theodotion], grouped["translators"], "Ἀ. Θ. — one reading, two translators"
      assert_equal "ἀτμὶς ἀτμίδων (s. ἀτμὸς ἀτμῶν), τὰ πάντα ἀτμίς (s. ἀτμός).", grouped["text"]
    end

    def test_a_siglum_inside_parentheses_counts_for_the_facet_but_does_not_split_the_reading
      first = verse("gen", "1.1").annotations["units"].first
      assert_equal ["Aquila", "LXX", "Symmachus", "Theodotion", "the Hebrew"],
                   verse("gen", "1.1").annotations["translators"], "‘Εβρ. βρησίθ — the Hebrew in Greek letters"
      lxx = first["readings"].first
      assert_equal ["LXX"], lxx["translators"]
      assert lxx["text"].start_with?("ἐν ἀρχῇ (Σ. Θ. ἐν ἀρχῇ)"), lxx["text"]
    end

    def test_the_unit_keeps_the_hebrew_lemma_the_latin_the_page_and_the_notes
      unit = verse("gen", "1.2").annotations["units"].first
      assert_equal "וְהָאָרֶץ הָיְתָה תֹהוּ וָבֹהוּ", unit["hebrew"]
      assert_equal "_Terra autem erat vastum et vacuum._", unit["latin"]
      assert_equal [0, 3], unit["mt_words"]
      assert_equal({ "leaf" => "0119", "page" => "[7]" }, unit.slice("leaf", "page"))
      note = unit["notes"].find { |n| n["id"] == "0119.0.5" } || flunk("note 0119.0.5 missing")
      refute_empty note["la"]
      refute_empty note["en"]
    end

    def test_a_page_continuation_is_joined_into_the_verse
      passage = verse("gen", "1.2")
      assert_equal 3, passage.annotations["units"].size
      assert passage.annotations["units"].last["continued"]
      assert_includes passage.text, "Σ. . . καὶ πνεῦμα θεοῦ ἐπιφερόμενον ἐπὶ πρόσωπον ὑδάτων."
    end

    def test_field_numbering_rides_where_it_differs_from_the_masoretic
      passage = verse("psa", "23.1")
      assert_equal "22:1", passage.annotations["units"].first["field_verse"]
      assert_includes passage.text, "Ἀ. μελῴδημα τῷ Δαυίδ."
      assert_nil verse("gen", "1.2").annotations["units"].first["field_verse"]
    end

    def test_a_verse_with_no_greek_is_omitted_and_named
      refute(doc("ecc").passages.any? { |p| p.urn.end_with?(":1.14") })
      assert_equal ["1.14"], doc("ecc").metadata["omitted_verses"]
    end

    # -- axes ------------------------------------------------------------------

    def test_the_document_states_quality_date_and_translator_eras
      meta = doc("gen").metadata
      assert_match(/\Amachine transcription/, meta["text_quality"])
      assert_includes meta["text_quality"], "not proofread completely"
      assert_equal [-280, 400, "composition"], meta["date"].values_at("not_before", "not_after", "class")
      assert_equal :structured, Nabu::Store::TimelineBuilder::MetadataDates::SHAPES["field-hexapla"]
      assert_match(/130/, meta["translator_eras"]["Aquila"])
    end

    def test_the_alignment_registry_names_the_book_documents_masoretically
      registry = Nabu::AlignmentRegistry.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "alignments.yml"))
      ot = registry.work("ot").witnesses.find { |w| w.label.start_with?("Field's Hexapla") } || flunk("ot")
      oshb = registry.work("ot").witnesses.find { |w| w.label == "OSHB (WLC, Masoretic)" }
      assert_equal oshb.documents.values.sort, ot.documents.values.sort, "the OSHB conservative map, verbatim"
      assert_equal "GEN", ot.book_for("#{URN}gen")
      psalms = registry.work("psalms").witnesses.find { |w| w.label.start_with?("Field's Hexapla") } || flunk("psa")
      refute_nil psalms.numbering, "Masoretic psalm numbers remap into the Greek work vocabulary"
    end

    def test_double_load_is_idempotent
      catalog = store_test_db
      source = Nabu::Store::Source.create(slug: "field-hexapla", name: "Field's Hexapla",
                                          adapter_class: "Nabu::Adapters::FieldHexapla",
                                          license_class: "attribution")
      load = lambda {
        Nabu::Store::Loader.new(db: catalog, source: source).load_from(conformance_adapter, workdir: FIXTURES,
                                                                                            full: true)
      }
      assert_equal 5, load.call.added
      counts = [catalog[:documents].count, catalog[:passages].count]
      revisions = catalog[:documents].select_hash(:urn, :revision)
      load.call
      assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
      assert_equal revisions, catalog[:documents].select_hash(:urn, :revision)
    end
  end
end
