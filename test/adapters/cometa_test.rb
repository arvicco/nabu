# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "digest"
require "support/adapter_conformance"

module Adapters
  # cometa — COMETA, Corpus de l'occitan médiéval comparatif et annoté:
  # Provence et Languedoc (ed. Marinus Wiedner, Zenodo 15300719, CC BY
  # 4.0): Old Occitan prose and verse from 17 manuscripts, transcribed by
  # a Transkribus model and corrected by hand. One document per
  # manuscript from the record's page-xml.zip, read in-process (the zip
  # names six manuscript folders in CP850 bytes); verse manuscripts cite
  # p<page>.r<region>.l<line>, prose manuscripts p<page>.r<region>.
  # Fixture: a verbatim-member trim of the real zip — Harley 3041 whole
  # (prose layout), Latin 901 pp. 1–2 and BmC 34 pp. 1–2 (verse), and
  # Français 25425 p. 1 (the CP850-named folder), with metadata.xml /
  # mets.xml members as the rejected grain's specimens.
  class CometaTest < Minitest::Test
    include AdapterConformance
    include StoreTestDB

    FIXTURES = Nabu::TestSupport.fixtures("cometa")
    URN = "urn:nabu:cometa"
    ADAPTER = Nabu::Adapters::Cometa

    def conformance_adapter = ADAPTER.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "cometa"
    def conformance_search_source(passage) = ADAPTER.search_source(passage.text)

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(key) = documents.find { |d| d.urn == "#{URN}:#{key}" } || flunk("#{key} missing")

    def passage(key, citation)
      doc(key).find { |p| p.urn == "#{URN}:#{key}:#{citation}" } || flunk("#{key}:#{citation} missing")
    end

    # --- discover + the rejected grain ----------------------------------------

    def test_discovers_one_document_per_manuscript_folder_including_the_cp850_names
      ids = conformance_adapter.discover(FIXTURES).map(&:id)
      assert_equal %W[#{URN}:bmc-34 #{URN}:francais-25425 #{URN}:harley-3041 #{URN}:latin-901], ids
    end

    def test_transkribus_document_metadata_members_are_skipped_by_rule
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal 6, skips.skipped_by_rule, "4 metadata.xml + 2 mets.xml members"
      assert_equal 0, skips.unrecognized
      assert(skips.notes.any? { |note| note.include?("Français_25425/metadata.xml") },
             "the CP850 folder name is decoded in the note")
    end

    def test_a_workdir_without_the_zip_discovers_nothing
      Dir.mktmpdir do |dir|
        assert_empty conformance_adapter.discover(dir).to_a
      end
    end

    # --- parse: verse lines, prose regions ------------------------------------

    def test_verse_manuscripts_cite_page_region_and_line
      flamenca = passage("bmc-34", "p0001.r1.l11")
      assert_equal "Que Flamenca penra sim voil", flamenca.text
      assert_equal "pro", flamenca.language
      assert_equal 58, doc("bmc-34").size, "58 written lines over the two fixture pages"
      assert_equal 60, doc("latin-901").size
      assert_equal "Planh sobre planh dol sobre dolor", passage("latin-901", "p0001.r1.l3").text
    end

    def test_a_second_region_on_a_page_counts_from_one_in_reading_order
      assert_equal "Per gran forssa lo fezetz tressurar", passage("latin-901", "p0002.r2.l1").text
    end

    def test_the_cp850_named_manuscript_parses_its_verse
      croisade = doc("francais-25425")
      assert_equal "El nom del payre e del filh e del sant esperit", croisade.passages.first.text
      assert_equal "#{URN}:francais-25425:p0001.r1.l1", croisade.passages.first.urn
      assert_equal 27, croisade.size
    end

    def test_prose_layout_manuscripts_mint_one_passage_per_region_with_line_breaks_kept
      tenso = doc("harley-3041")
      assert_equal 1, tenso.size, "the one page's one region"
      region = tenso.passages.first
      assert_equal "#{URN}:harley-3041:p0001.r1", region.urn
      assert region.text.start_with?("Si paradis et enfernz son aital amics Girard q on tot ior auzem dir. in qual\n")
      assert_includes region.text, "la far si q on hom sai apren. autres affars demandan e vezen.\nAycard"
      assert_equal 32, region.annotations.fetch("lines")
    end

    def test_the_search_form_rejoins_words_split_at_a_line_end
      region = passage("harley-3041", "p0001.r1")
      assert_includes region.text, "infer-\nnal", "the pristine text keeps the hyphen and the break"
      assert_includes region.text_normalized, "infernal"
      assert_equal "a b", ADAPTER.search_source("a\nb")
      assert_equal "chausir lo", ADAPTER.search_source("chau-\nsir lo")
      assert_equal "verse line", ADAPTER.search_source("verse line")
    end

    # --- document metadata ----------------------------------------------------

    def test_documents_carry_shelfmark_works_and_the_transcription_status
      flamenca = doc("bmc-34")
      assert_equal "pro", flamenca.language
      assert_equal "Carcassonne, Bibliothèque municipale, 34 — Le Roman de Flamenca", flamenca.title
      meta = flamenca.metadata
      assert_equal "Le Roman de Flamenca", meta.fetch("works")
      assert_equal "verse-lines", meta.fetch("layout")
      assert_equal 2, meta.fetch("pages")
      assert_equal "BmC-34", meta.fetch("upstream_folder")
      assert_match(/corrected by hand/, meta.fetch("transcription"))
      refute meta.key?("place"), "the holding library is never an origin claim"
    end

    # --- catalogue dates and origins ------------------------------------------

    def test_each_manuscript_carries_its_catalogue_copying_date_as_worded
      date = doc("bmc-34").metadata.fetch("date")
      assert_equal({ "not_before" => 1275, "not_after" => 1300, "raw" => "Fin du XIIIe siècle" }, date)
      refute date.key?("class"), "a codex's copying date is the artifact date, never composition"
      assert_equal({ "not_before" => 1350, "not_after" => 1399, "raw" => "2nd half of the 14th century" },
                   doc("harley-3041").metadata.fetch("date"))
      assert_equal({ "not_before" => 1250, "not_after" => 1300, "raw" => "XIIIe siècle (1275)" },
                   doc("francais-25425").metadata.fetch("date"))
      assert_equal 1301, doc("latin-901").metadata.fetch("date").fetch("not_before")
      assert_match %r{\Ahttps://ccfr\.bnf\.fr/}, doc("bmc-34").metadata.fetch("date_source")
    end

    def test_an_origin_stated_by_the_catalogue_rides_orig_place_and_only_then
      assert_equal "Toulouse", doc("francais-25425").metadata.fetch("orig_place")
      assert_equal "Southern France", doc("harley-3041").metadata.fetch("orig_place")
      refute doc("bmc-34").metadata.key?("orig_place"), "the Carcassonne catalogue states no origin"
      refute doc("latin-901").metadata.key?("orig_place"), "the BnF record states no origin"
    end

    def test_the_catalogue_table_dates_all_seventeen_manuscripts_from_a_cited_statement
      table = ADAPTER::CATALOGUE
      assert_equal ADAPTER::MANUSCRIPTS.map(&:folder).sort, table.keys.sort
      table.each do |folder, entry|
        date = entry.fetch(:date)
        assert_operator date.fetch("not_before"), :<=, date.fetch("not_after"), folder
        assert (1200..1400).cover?(date.fetch("not_before")), folder
        refute_empty date.fetch("raw"), folder
        assert_match %r{\Ahttps://}, entry.fetch(:source), folder
      end
      placed = table.select { |_, entry| entry[:place] }.keys.sort
      assert_equal %w[Additional_10323 Additional_21218 Français_2232 Français_25425 Harley_3041 Harley_7403],
                   placed
    end

    def test_cometa_registers_the_structured_dating_lane
      assert_equal :structured, Nabu::Store::TimelineBuilder::MetadataDates::SHAPES.fetch("cometa")
    end

    def test_multi_work_manuscripts_list_upstreams_titles_for_the_kind_fold
      works = ADAPTER::MANUSCRIPTS.find { |m| m.folder == "Harley_7403" }.works
      assert_equal 6, works.size
      assert_equal "doctrinal", works.last
      assert_equal "prose-regions", doc("harley-3041").metadata.fetch("layout")
    end

    def test_every_work_title_folds_through_the_kind_map
      kinds = Nabu::Kinds.load(classes_path: File.expand_path("../../config/kind_classes.yml", __dir__),
                               map_path: File.expand_path("../../config/kind_map.yml", __dir__))
      ADAPTER::MANUSCRIPTS.each do |manuscript|
        folded = kinds.normalize("cometa", manuscript.works.join("; "))
        refute_includes folded, Nabu::Kinds::UNMAPPED, "#{manuscript.folder} needs a kind_map fold per title"
        refute_empty folded, "#{manuscript.folder} folds to a class"
      end
      assert_equal ["literary/narrative/novel"], kinds.normalize("cometa", doc("bmc-34").metadata.fetch("works"))
    end

    def test_the_manuscript_table_covers_all_seventeen_upstream_folders
      assert_equal 17, ADAPTER::MANUSCRIPTS.size
      assert_equal 17, ADAPTER::MANUSCRIPTS.map(&:key).uniq.size
    end

    # --- manifest + registry --------------------------------------------------

    def test_manifest_records_the_licence_and_the_doi
      manifest = ADAPTER.manifest
      assert_equal "cometa", manifest.id
      assert_equal "attribution", manifest.license_class
      assert_includes manifest.license, "CC BY 4.0"
      assert_includes manifest.license, "10.5281/zenodo.15300719"
      assert_equal "page-xml", manifest.parser_family
    end

    def test_registry_row_is_wired_and_manual
      registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
      entry = registry["cometa"]
      refute_nil entry
      assert entry.wired, "wired after the verified first sync of 2026-12-13"
      assert_equal "manual", entry.sync_policy
      assert_equal ADAPTER, entry.adapter_class
    end

    def test_load_twice_is_idempotent
      db = store_test_db
      source = Nabu::Store::Source.create(slug: "cometa", name: "COMETA",
                                          adapter_class: "Nabu::Adapters::Cometa",
                                          license_class: "attribution")
      first = Nabu::Store::Loader.new(db: db, source: source).load_from(conformance_adapter, workdir: FIXTURES)
      assert_equal 4, first.added
      assert_equal 146, db[:passages].count
      second = Nabu::Store::Loader.new(db: db, source: source).load_from(conformance_adapter, workdir: FIXTURES)
      assert_equal 4, second.skipped
      assert_equal 146, db[:passages].count
      assert_equal [1], db[:passages].distinct.select_map(:revision)
    ensure
      db&.disconnect
    end

    # --- fetch (WebMock only) -------------------------------------------------

    def zip_body = @zip_body ||= File.binread(File.join(FIXTURES, ADAPTER::ZIP_NAME))

    def stub_zip
      stub_request(:get, ADAPTER::ZIP_URL)
        .to_return(status: 200, body: zip_body, headers: { "Last-Modified" => "Thu, 01 May 2025 09:37:27 GMT" })
    end

    def test_fetch_stores_the_zip_verbatim_md5_verified
      stub_zip
      Dir.mktmpdir do |workdir|
        report = ADAPTER.new(pin: Digest::MD5.hexdigest(zip_body)).fetch(workdir)
        assert_match(/\A\h{64}\z/, report.sha)
        assert_match(/md5 pin verified/, report.notes)
        assert_equal zip_body, File.binread(File.join(workdir, ADAPTER::ZIP_NAME))
        assert_equal 4, ADAPTER.new.discover(workdir).count
      end
    end

    def test_an_md5_mismatch_aborts_before_the_tree_mutates
      stub_zip
      Dir.mktmpdir do |workdir|
        error = assert_raises(Nabu::FetchError) { ADAPTER.new(pin: "0" * 32).fetch(workdir) }
        assert_match(/misses the record's published md5/, error.message)
        refute File.exist?(File.join(workdir, ADAPTER::ZIP_NAME))
      end
    end

    def test_fetch_wraps_http_failure_in_fetch_error
      stub_request(:get, ADAPTER::ZIP_URL).to_return(status: 500)
      Dir.mktmpdir do |workdir|
        assert_raises(Nabu::FetchError) { ADAPTER.new.fetch(workdir) }
      end
    end
  end
end
