# frozen_string_literal: true

require "test_helper"
require "support/adapter_conformance"
require "digest"
require "fileutils"
require "tmpdir"

module Adapters
  # oic-htr: the OICEN corpus of Old Icelandic/Norse parchment manuscripts
  # 1150–1450 (NKCZ/oicen-corpus-parchment-1150-1450, tag v0.1) — the
  # uncorrected OICEN-HTR transcription, taken from the deposit's own
  # text-line table (TextLinesData/textlines.csv) and joined to its
  # manuscript list (manuscripts_before_1450.csv, ONP dating + Handrit
  # catalogue path). Fixtures (README): five manuscripts cut from the
  # line table (one per join rule and image provider), the matching
  # catalogue rows plus two with no text, and the rejected grains — a
  # trimmed PAGE XML page and the parquet twin's LFS pointer.
  class OicHtrTest < Minitest::Test
    include AdapterConformance
    include StoreTestDB

    FIXTURES = Nabu::TestSupport.fixtures("oic-htr")
    Adapter = Nabu::Adapters::OicHtr
    PREFIX = "urn:nabu:oic-htr:"
    AM173 = "#{PREFIX}am-173-d-a-10-13-4to".freeze
    AM325 = "#{PREFIX}am-325-xi-2-o-4to".freeze
    HOLM7 = "#{PREFIX}holm-perg-7-4to".freeze
    AM233 = "#{PREFIX}am-233-iv-8o".freeze
    AM315 = "#{PREFIX}am-315-e-f-fol".freeze

    def conformance_adapter = Adapter.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "oic-htr"

    def adapter = conformance_adapter

    def refs = @refs ||= adapter.discover(FIXTURES).to_a

    def document(urn)
      ref = refs.find { |r| r.id == urn } || flunk("no ref #{urn}")
      adapter.parse(ref)
    end

    # -- manifest -------------------------------------------------------------

    def test_manifest_is_attribution_under_cc_by_sa
      manifest = adapter.manifest
      assert_equal "oic-htr", manifest.id
      assert_equal "attribution", manifest.license_class
      assert_includes manifest.license, "CC BY-SA 4.0"
      assert_includes manifest.credit, "Czindrity"
      assert_equal "https://github.com/NKCZ/oicen-corpus-parchment-1150-1450", manifest.upstream_url
    end

    # -- discover -------------------------------------------------------------

    def test_discover_yields_one_document_per_manuscript_folder_in_file_order
      assert_equal [AM173, AM325, HOLM7, AM233, AM315], refs.map(&:id)
      assert_equal(["AM 173 d A 10, 13 4to", "AM 325 XI 2 o 4to", "Holm perg 7 4to", "AM 233 IV 8o",
                    "AM 315 e-f fol"], refs.map { |ref| ref.metadata["shelfmark"] })
    end

    def test_discover_yields_nothing_before_the_fetch
      Dir.mktmpdir { |empty| assert_empty adapter.discover(empty).to_a }
    end

    def test_shelfmark_slugs_spell_out_greek_letters_and_thorn
      assert_equal "am-567-xxiii-alpha-og-beta-4to", Adapter.slug("AM 567 XXIII α og β 4to")
      assert_equal "am-162-a-theta-fol", Adapter.slug("AM 162 A þeta fol")
      assert_equal "am-650-a-4to-under-rest", Adapter.slug("AM 650 a 4to (Under rest)")
      assert_equal "am-173-d-a-10-13-4to", Adapter.slug("AM 173 d A 10, 13 4to")
    end

    def test_a_manuscript_split_across_the_table_is_read_from_every_run
      Dir.mktmpdir("nabu-oic-htr-split") do |root|
        FileUtils.mkdir_p(File.join(root, "TextLinesData"))
        lines = File.binread(File.join(FIXTURES, "TextLinesData/textlines.csv")).lines
        header = lines.first
        body = lines.drop(1)
        am325 = body.select { |line| line.include?("AM 325 XI 2 o 4to") }
        rest = body - am325
        File.binwrite(File.join(root, "TextLinesData/textlines.csv"),
                      [header, *am325.first(14), *rest, *am325.drop(14)].join)
        found = adapter.discover(root).to_a
        assert_equal 5, found.size
        doc = adapter.parse(found.find { |ref| ref.id == AM325 })
        assert_equal 2, doc.size
        assert_equal 26, doc.metadata["line_count"]
      end
    end

    def test_a_foreign_header_is_a_parse_error_never_a_silent_misread
      Dir.mktmpdir("nabu-oic-htr-header") do |root|
        FileUtils.mkdir_p(File.join(root, "TextLinesData"))
        File.write(File.join(root, "TextLinesData/textlines.csv"), "a,b,c\r\n1,2,3\r\n")
        assert_raises(Nabu::ParseError) { adapter.discover(root).to_a }
      end
    end

    # -- discovery skips: the rejected grains -----------------------------------

    def test_the_page_xml_tree_and_the_table_twins_are_skipped_by_rule
      skips = adapter.discovery_skips(FIXTURES)
      assert_equal 0, skips.unrecognized
      assert_equal 3, skips.skipped_by_rule, "one PAGE XML page + the parquet twin + the readme"
      assert_match(/PAGE XML/, skips.notes.join)
      assert_match(/textlines\.parquet/, skips.notes.join)
    end

    def test_an_unexpected_top_level_entry_is_unrecognized
      Dir.mktmpdir("nabu-oic-htr-stray") do |root|
        FileUtils.cp_r(File.join(FIXTURES, "TextLinesData"), root)
        FileUtils.mkdir_p(File.join(root, "stray"))
        skips = adapter.discovery_skips(root)
        assert_equal 1, skips.unrecognized
        assert_match(/stray/, skips.notes.join)
      end
    end

    # -- the passage grain ------------------------------------------------------

    def test_one_passage_per_page_lines_joined_in_the_tables_reading_order
      doc = document(AM325)
      assert_equal "non", doc.language
      assert_equal %W[#{AM325}:1 #{AM325}:2], doc.map(&:urn)
      first = doc.first
      assert first.text.start_with?("haꞇ hurmna ꝺ a\nþa mll kı ꝼang halꝼa ſe anꞇuı h̅ ſaꞇeraa g̅"), first.text[0, 60]
      assert_equal 14, first.text.lines.size
      assert_equal "AM04-0325-XI-2-o-0001r", first.annotations["page"]
      assert_equal 0.4611, first.annotations["line_conf"].first
      assert_equal 14, first.annotations["line_conf"].size
      assert_in_delta 0.6224, first.annotations["conf_mean"], 0.0001
    end

    def test_line_edges_are_trimmed_and_inner_spacing_kept
      text = document(AM233).first.text
      assert_equal "þ e̅ sᷓ", text, "upstream's ' þ e̅ sᷓ' — segmentation whitespace at the line edge goes"
      assert(document(AM325).all? { |p| p.text.lines.none? { |l| l.chomp != l.chomp.strip } })
    end

    def test_pages_sort_naturally_not_by_upstreams_string_order
      doc = document(HOLM7)
      assert_equal(["Holm perg 7 4to_f. 1r", "Holm perg 7 4to_f. 1v", "Holm perg 7 4to_f. 2r",
                    "Holm perg 7 4to_f. 10r"], doc.map { |p| p.annotations["page"] })
      assert_equal "#{HOLM7}:4", doc.passages.last.urn
    end

    def test_every_document_declares_the_uncorrected_htr
      [AM173, AM325, HOLM7, AM233, AM315].each do |urn|
        meta = document(urn).metadata
        assert_equal "machine-htr", meta["text_nature"], urn
        assert_includes meta["text_note"], "Post-HTR correction: none"
      end
    end

    def test_document_counts_and_mean_confidence
      meta = document(AM233).metadata
      assert_equal 2, meta["page_count"]
      assert_equal 39, meta["line_count"]
      assert_equal "Sprogsamlinger", meta["collection"]
      assert_equal "sprogsamlinger.ku.dk", meta["image_provider"]
      assert_kind_of Float, meta["conf_mean"]
    end

    # -- the catalogue join: dates and repository ---------------------------------

    def test_an_exact_name_join_dates_by_onp_and_places_the_holding_library
      doc = document(AM325)
      meta = doc.metadata
      assert_equal "AM 325 XI 2 o 4to", doc.title
      assert_equal "name", meta["join_basis"]
      assert_equal({ "not_before" => 1350, "not_after" => 1400, "raw" => "c1350-1400" }, meta["date"])
      assert_equal "onp_dating", meta["date_basis"]
      assert_equal "Den Arnamagnæanske Samling", meta["repository"]
      assert_equal "Copenhagen", meta["settlement"]
      assert_equal 1, meta["onp_records"].size
      record = meta["onp_records"].first
      assert_equal "https://onp.ku.dk/onp/onp.php?m9447", record["onp_url"]
      assert_equal "c1350-1400", record["dating"]
      assert_equal [1350, 1399], record.values_at("handrit_not_before", "handrit_not_after")
    end

    def test_a_compound_folder_joins_every_record_under_its_handrit_number
      meta = document(AM173).metadata
      assert_equal "handrit_idno", meta["join_basis"]
      assert_equal(["AM 173 d A 10 4to", "AM 173 d A 13 4to"], meta["onp_records"].map { |r| r["name"] })
      assert_equal [1350, 1400], meta["date"].values_at("not_before", "not_after")
      assert_equal "Stofnun Árna Magnússonar", meta["repository"]
      assert_equal "Reykjavík", meta["settlement"]
    end

    def test_a_whole_codex_folder_joins_its_parts_as_an_envelope
      meta = document(AM233).metadata
      assert_equal "parts", meta["join_basis"]
      assert_equal(["AM 233 IV 1 8°", "AM 233 IV e 8°"], meta["onp_records"].map { |r| r["name"] })
      assert_equal({ "not_before" => 1350, "not_after" => 1350, "raw" => "c1350" }, meta["date"])
    end

    def test_a_stockholm_folder_names_the_royal_library_by_its_shelfmark
      meta = document(HOLM7).metadata
      assert_equal "Kungliga biblioteket", meta["repository"]
      assert_equal "Stockholm", meta["settlement"]
      assert_equal "shelfmark", meta["repository_basis"]
      assert_equal [1300, 1325], meta["date"].values_at("not_before", "not_after")
      assert_equal "manuscripta.se", meta["image_provider"]
    end

    def test_an_unjoined_folder_dates_by_the_corpus_window_only
      meta = document(AM315).metadata
      assert_nil meta["join_basis"]
      assert_nil meta["onp_records"]
      assert_equal [1150, 1449], meta["date"].values_at("not_before", "not_after")
      assert_equal "corpus_scope", meta["date_basis"]
      assert_nil meta["repository"]
    end

    def test_onp_dating_strings_envelope_every_year_they_name
      assert_equal [1387, 1500], Adapter.years_envelope(["c1387-1395, c1450-1500"])
      assert_equal [1350, 1450], Adapter.years_envelope(["c1350, c1450", "c1400"])
      assert_nil Adapter.years_envelope(["div. dat."])
    end

    def test_catalogue_rows_without_text_are_never_documents
      assert(refs.none? { |ref| ref.metadata["shelfmark"] == "AM 132 fol" })
      assert(refs.none? { |ref| ref.metadata["shelfmark"] == "AM 325 I 4to" })
    end

    # -- fetch (WebMock only) -----------------------------------------------------

    def bodies
      { lines: File.binread(File.join(FIXTURES, "TextLinesData/textlines.csv")),
        catalog: File.binread(File.join(FIXTURES, "catalog/manuscripts_before_1450.csv")) }
    end

    def pinned_adapter(found)
      Adapter.new(pins: found.transform_values { Digest::SHA256.hexdigest(_1) })
    end

    def stub_all(found)
      stub_request(:get, Adapter::LINES_URL).to_return(status: 200, body: found[:lines])
      stub_request(:get, Adapter::CATALOG_URL).to_return(status: 200, body: found[:catalog])
    end

    def test_fetch_lands_the_line_table_and_the_catalogue_under_their_pins
      found = bodies
      stub_all(found)
      Dir.mktmpdir do |workdir|
        fetcher = pinned_adapter(found)
        report = fetcher.fetch(workdir)
        assert_equal Digest::SHA256.hexdigest(found[:lines]), report.sha
        assert_equal [AM173, AM325, HOLM7, AM233, AM315], fetcher.discover(workdir).map(&:id)
        assert_equal found[:catalog], File.binread(File.join(workdir, "catalog/manuscripts_before_1450.csv"))
        fetcher.fetch(workdir)
        assert File.file?(File.join(workdir, "TextLinesData/textlines.csv")), "a re-fetch keeps both files"
        assert_equal 0, fetcher.discovery_skips(workdir).unrecognized
      end
    end

    def test_fetch_aborts_on_a_pin_mismatch_with_the_tree_untouched
      found = bodies
      stub_all(found)
      Dir.mktmpdir do |workdir|
        error = assert_raises(Nabu::FetchError) { Adapter.new.fetch(workdir) }
        assert_match(/textlines\.csv.*pin/, error.message)
        assert_empty(Dir.children(workdir).reject { |name| name.start_with?(".") })
      end
    end

    def test_the_live_pins_are_the_v0_1_tag_bytes
      assert_equal "9399cd15e20f5dde1fdecf355d57f007f856af8a9792326f15d5051096525ec1", Adapter::PINS[:lines],
                   "the LFS pointer's own oid at tag v0.1"
      assert_includes Adapter::LINES_URL, Adapter::COMMIT
      assert_includes Adapter::CATALOG_URL, Adapter::COMMIT
      refute_includes Adapter::LINES_URL, "zenodo"
    end

    def test_fetch_wraps_http_failure
      stub_request(:get, Adapter::LINES_URL).to_return(status: 500)
      Dir.mktmpdir do |workdir|
        assert_raises(Nabu::FetchError) { Adapter.new.fetch(workdir) }
      end
    end

    # -- idempotency ----------------------------------------------------------------

    def test_loading_the_fixture_set_twice_is_idempotent
      db = store_test_db
      source = Nabu::Store::Source.create(slug: "oic-htr", name: "OICEN HTR", adapter_class: Adapter.name,
                                          license_class: "attribution")
      first = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
      assert_equal 5, first.added
      assert_equal 0, first.errored
      assert_equal 12, db[:passages].count
      second = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
      assert_equal 5, second.skipped
      assert_equal 12, db[:passages].count
      assert_equal [1], db[:passages].distinct.select_map(:revision)
    end
  end
end
