# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "support/adapter_conformance"

module Adapters
  # Capitularia (github.com/cceh/capitularia): the Frankish capitularies as
  # the Boretius–Krause text (one document per capitulary, from the
  # edition file) and as the project's manuscript transcriptions (one
  # document per witness). The fixture holds a trimmed edition file, four
  # witnesses whole, the register pages of the trimmed edition's
  # capitularies, and one specimen of each rejected grain.
  class CapitulariaTest < Minitest::Test
    include AdapterConformance

    FIXTURES = File.join(Nabu::TestSupport.fixtures("capitularia"), "repo")
    URN = "urn:nabu:capitularia"
    ADAPTER = Nabu::Adapters::Capitularia

    def conformance_adapter = ADAPTER.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "capitularia"

    def adapter = (@adapter ||= ADAPTER.new)

    def documents
      @documents ||= adapter.discover(FIXTURES).map { |ref| adapter.parse(ref) }
    end

    def doc(key) = documents.find { |d| d.urn == "#{URN}:#{key}" } || flunk("#{key} missing")

    def passage(document, suffix)
      document.find { |p| p.urn == "#{document.urn}:#{suffix}" } || flunk("#{suffix} missing in #{document.urn}")
    end

    def test_manifest_is_non_commercial_and_quotes_the_availability_statement
      manifest = ADAPTER.manifest
      assert_equal "nc", manifest.license_class
      assert_includes manifest.license, "frei zugänglich und nicht-kommerziell"
      assert_equal "capitularia-tei", manifest.parser_family
    end

    def test_discovers_one_document_per_live_capitulary_and_per_transcribed_witness
      expected = %w[bamberg-sb-can-12 bk-nr-001 bk-nr-013 bk-nr-068 bk-nr-077 bk-nr-127 bk-nr-156
                    paris-bn-lat-1458 paris-bn-lat-3851 vatikan-bav-reg-lat-1041].map { |k| "#{URN}:#{k}" }
      assert_equal expected, adapter.discover(FIXTURES).map(&:id)
      refute adapter.discover(FIXTURES).map(&:id).include?("#{URN}:bk-nr-171"),
             "a capitulary the project commented out is not text"
      assert_empty(Dir.mktmpdir { |empty| adapter.discover(empty).to_a })
    end

    def test_rejected_grains_are_skipped_by_rule_and_counted
      skips = adapter.discovery_skips(FIXTURES)
      assert_equal 8, skips.skipped_by_rule, "1 description-only manuscript + 6 register pages + 1 list"
      assert_equal 0, skips.unrecognized
      assert_includes skips.notes.join("\n"), "1 manuscript files are the description only"
      assert_includes skips.notes.join("\n"), "6 capitulary register pages"
      assert_includes skips.notes.join("\n"), "1 register lists"
    end

    def test_a_file_without_the_availability_statement_is_unrecognized_never_taken
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, "mss"))
        File.write(File.join(dir, "mss", "stray.xml"), "<TEI xmlns=\"http://www.tei-c.org/ns/1.0\"><text/></TEI>")
        assert_empty adapter.discover(dir).to_a
        assert_equal 1, adapter.discovery_skips(dir).unrecognized
      end
    end

    def test_an_edited_capitulary_carries_its_chapters_and_the_registers_dating
      d = doc("bk-nr-077")
      assert_equal "lat", d.language
      assert_equal "BK Nr. 077: Capitulare Aquisgranense", d.title
      assert_equal 41, d.size
      first = d.first
      assert_equal "#{URN}:bk-nr-077:77_prolog", first.urn
      assert first.text.start_with?("Karolus serenissimus imperator augustus, a Deo coronatus")
      assert_equal({ "type" => "text", "corresp" => "BK.77_prolog", "capitulary" => "BK.77",
                     "tei_id" => "BK_TXT.77_prolog" }, first.annotations)
      assert_equal({ "not_before" => 801, "not_after" => 813, "class" => "composition",
                     "raw" => "813 (Baluze); August oder September 813 (Pertz); 801-813 (Boretius/Krause); " \
                              "802-803 (Ganshof); 802-803 (Mordek)" }, d.metadata["date"])
      assert_equal "capitulare", d.metadata["genre"]
      refute d.metadata.key?("orig_place")
    end

    def test_the_first_capitulary_is_searchable_by_its_opening
      d = doc("bk-nr-001")
      assert_equal(%w[1_prolog 1], d.map { |p| p.urn.split(":").last })
      assert passage(d, "1").text.start_with?("Enuntiante fama quod actum fuerit vel praeceptum")
      assert_equal({ "not_before" => 507, "not_after" => 511, "class" => "composition",
                     "raw" => "507 (Sirmond); 507-511 (Boretius/Krause)" }, d.metadata["date"])
    end

    def test_a_witness_names_the_capitularies_it_carries_and_points_at_the_held_ones
      d = doc("bamberg-sb-can-12")
      assert_equal "Bamberg, Staatsbibliothek, Can. 12", d.title
      assert_equal %w[Ansegis.1 BK.156 Ansegis.4 BK.77 BK.184 BK.186 BK.191 BK.192 BK.193],
                   d.metadata["capitularies"]
      assert_equal ["#{URN}:bk-nr-156", "#{URN}:bk-nr-077"], d.metadata["related"],
                   "only the capitularies the edition holds become edges"
      assert_equal({ "not_before" => 901, "not_after" => 925,
                     "raw" => "10. Jh., 1. Viertel; 10. Jh., 1. oder 2. Drittel (Hoffmann); 10. Jh., 1. Hälfte" },
                   d.metadata["date"])
      assert_equal "Frankreich (Oberitalien?, Rätien?) (Hoffmann)", d.metadata["orig_place"]
      assert_equal ["Bamberg", "Staatsbibliothek", "Can. 12", "Ba"],
                   d.metadata.values_at("settlement", "repository", "idno", "siglum")
    end

    def test_witness_blocks_carry_folio_capitulary_and_reading_text
      d = doc("bamberg-sb-can-12")
      assert_equal 129, d.size
      rubric = passage(d, "3v-1")
      assert_equal "INCIPIUNT . CAPITULA ECCLESIASTICA . DOMPNI CAROLI . MAGNI INPERATORI .", rubric.text
      assert_equal({ "type" => "meta-text", "corresp" => "Ansegis.1_inscriptio_c", "capitulary" => "Ansegis.1",
                     "folio" => "3v", "tei_id" => "bamberg-sb-can-12-3v-1" }, rubric.annotations)
      # a word broken at a line end (lb break="no") runs on
      assert_equal "Ut comites unusquisque in suo comitatu carcerem habeant . et iudices atque uicarii " \
                   "patibulos habeant .", passage(d, "67v-6").text
      # a substitution reads its addition, the deletion dropped
      assert_includes passage(d, "68r-2").text, "in presentia regis ducantur . et rex super eos districtionem"
    end

    def test_abbreviations_read_expanded_and_the_indentation_inside_a_substitution_is_no_space
      d = doc("paris-bn-lat-1458")
      text = passage(d, "79vb-4").text
      assert text.start_with?("Enuntiante fama quod actum fuerit . uel praeceptum omni exercitui nostro priusquam")
      assert_includes text, "beatitudinem uestrae"
      assert_includes text, "tractos per episcoporum sacramenta constiterit"
    end

    def test_a_manuscript_in_parts_spans_its_parts_first_datings
      d = doc("paris-bn-lat-1458")
      assert_equal 801, d.metadata.dig("date", "not_before")
      assert_equal 1200, d.metadata.dig("date", "not_after")
      assert_equal "Nordfrankreich; Valence (?)", d.metadata["orig_place"]
      assert_equal ["#{URN}:bk-nr-001"], d.metadata["related"]
    end

    def test_a_witness_without_dating_or_origin_claims_neither
      d = doc("vatikan-bav-reg-lat-1041")
      refute d.metadata.key?("date")
      refute d.metadata.key?("orig_place")
      refute d.metadata.key?("related"), "BK 185b is not in the trimmed edition"
      assert_equal ["BK.185b"], d.metadata["capitularies"]
    end

    def test_placeholder_block_ids_fall_back_to_the_ordinal
      assert_equal "ab3", adapter.send(:witness_suffix, "admont-sb-712", "XXX", 2)
      assert_equal "ab1", adapter.send(:witness_suffix, "admont-sb-712", nil, 0)
      assert_equal "pertz_313-6", adapter.send(:witness_suffix, "strassburg-sb-c-v-6",
                                               "strassburg-sb-c-v-6_pertz_313-6", 0)
    end

    def test_bk_keys
      assert_equal "bk-nr-020a", ADAPTER.bk_key("BK.20a")
      assert_equal "bk-nr-156", ADAPTER.bk_key("BK.156")
      assert_nil ADAPTER.bk_key("Mordek.27")
    end

    def test_the_fetch_is_a_sparse_clone_of_the_text_directories
      assert_equal ["/mss/*.xml", "/capit/*/*.xml"], ADAPTER::SPARSE_PATHS
    end
  end
end
