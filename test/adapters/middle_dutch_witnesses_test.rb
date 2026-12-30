# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "digest"
require "support/adapter_conformance"

module Adapters
  # middle-dutch-witnesses — Witnessing Middle Dutch Textual Traditions
  # (Sofie Moors, Nicky Voorneveld; Zenodo 15064631, CC BY-SA): hyper-
  # diplomatic transcriptions of every witness of the Dietsche Catoen and
  # Karel ende Elegast and of five samples of Maerlant's Rijmbijbel, as MVN
  # TEI. One document per witness, one passage per verse, cited by the
  # editors' synoptic verse number.
  # Fixture: a verbatim-member trim of the real zip — Karel ende Elegast A
  # (the Delft incunable, whole), F and V; Dietsche Catoen Br, M (verses
  # written twice) and d1 (an undated print); Rijmbijbel O; and one specimen
  # of each rejected grain met in the Elegast folder plus the README.
  class MiddleDutchWitnessesTest < Minitest::Test
    include AdapterConformance
    include StoreTestDB

    FIXTURES = Nabu::TestSupport.fixtures("middle-dutch-witnesses")
    URN = "urn:nabu:middle-dutch-witnesses"
    ADAPTER = Nabu::Adapters::MiddleDutchWitnesses

    def conformance_adapter = ADAPTER.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "middle-dutch-witnesses"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(key) = documents.find { |d| d.urn == "#{URN}:#{key}" } || flunk("#{key} missing")

    def verse(key, citation)
      doc(key).find { |p| p.urn == "#{URN}:#{key}:#{citation}" } || flunk("#{key}:#{citation} missing")
    end

    # --- discover + the rejected grains ---------------------------------------

    def test_discovers_one_document_per_witness_file
      ids = conformance_adapter.discover(FIXTURES).map(&:id)
      assert_equal %W[#{URN}:catoen-Br #{URN}:catoen-M #{URN}:catoen-d1 #{URN}:elegast-A #{URN}:elegast-F
                      #{URN}:elegast-V #{URN}:scolastica-O], ids
    end

    def test_derived_and_working_files_are_skipped_by_rule
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal 6, skips.skipped_by_rule, "README, plain_txt, rich_txt, tmp, charDecl, simplehtml"
      assert_equal 0, skips.unrecognized
      assert(skips.notes.any? { |note| note.include?("karelendeelegast/data/plain_txt/V.txt") })
      assert(skips.notes.any? { |note| note.include?("rich_txt/txt_V.txt") && note.include?("working") })
    end

    def test_a_workdir_without_the_zip_discovers_nothing
      Dir.mktmpdir do |dir|
        assert_empty conformance_adapter.discover(dir).to_a
      end
    end

    # --- parse: the reading text and the diplomatic line ---------------------------

    def test_the_elegast_opening_reads_with_abbreviations_expanded
      # The standard editions open "Vraye historie ende al waer / Mach ic u
      # tellen, hoort naer"; the Delft print (A) spells FRaeye and writes
      # en̄ and tellē, expanded here.
      assert_equal "FRaeye historie ende al waer", verse("elegast-A", "KE_0001").text
      assert_equal "Mach ic v tellen hoort naer", verse("elegast-A", "KE_0002").text
      assert_equal "Het was op enen auontstont", verse("elegast-A", "KE_0003").text
      assert_equal "Tengelem op den rijn", verse("elegast-A", "KE_0005").text
      assert_equal "dum", verse("elegast-A", "KE_0001").language
    end

    def test_the_diplomatic_line_keeps_the_abbreviation_marks
      first = verse("elegast-A", "KE_0001")
      assert_equal "FRaeye historie en̅ al waer", first.annotations.fetch("diplomatic")
      second = verse("elegast-A", "KE_0024")
      assert_equal "Of ghi verliest lijf ende eere", second.text
      assert_equal "Of ghi vʼliest lijf en̅ eere", second.annotations.fetch("diplomatic")
      refute verse("elegast-A", "KE_0005").annotations.key?("diplomatic"), "no abbreviation, no second form"
    end

    def test_verses_carry_folio_and_line_on_the_page
      opening = verse("elegast-A", "KE_0001").annotations
      assert_equal "2r", opening.fetch("folio")
      assert_equal "1", opening.fetch("line")
      assert_equal "2v", verse("elegast-A", "KE_0029").annotations.fetch("folio")
    end

    def test_a_wholly_damaged_verse_reads_as_a_gap
      assert_equal "[...]", verse("elegast-A", "KE_1447").text
    end

    def test_deleted_letters_leave_the_reading_and_are_recorded
      line = verse("scolastica-O", "sample3_17635")
      assert_equal "gafmen Judit als ic las", line.text
      assert_equal ["w"], line.annotations.fetch("deleted")
    end

    def test_missing_verse_notes_mint_nothing_and_are_counted
      assert_equal 36, doc("elegast-F").size
      assert_equal 2, doc("elegast-F").metadata.fetch("verses_missing")
      assert_equal 21, doc("elegast-V").size
    end

    def test_a_verse_written_twice_keeps_both_copies
      first = verse("catoen-M", "I.11_0001")
      again = verse("catoen-M", "I.11_0001-2")
      assert_equal "Minne die ghene die dii minnen", first.text
      assert_equal first.text, again.text
      assert_equal "Dien du wel ions laet bekinnen", verse("catoen-M", "I.11_0002-2").text
      assert_equal 233, doc("catoen-M").size
      assert_equal "I,11", first.annotations.fetch("strophe")
      assert_equal "disticha", first.annotations.fetch("part")
    end

    def test_the_print_opens_with_the_censors_approbation
      approbation = verse("catoen-d1", "approbation_0001")
      assert_equal "Dit Boecxken is gheuisiteert ende gheapprobeert byden Eervveerdighen Heer Simon de Planen.",
                   approbation.text
      assert_equal "approbation", approbation.annotations.fetch("strophe")
    end

    # --- metadata: shelfmark, date, origin, lect -----------------------------------

    def test_witness_metadata_comes_from_the_msdesc
      meta = doc("elegast-A").metadata
      assert_equal "Karel ende Elegast", meta.fetch("work")
      assert_equal "A", meta.fetch("witness")
      assert_equal "The Hague, National Library of the Netherlands, 169 G 63", meta.fetch("shelfmark")
      assert_equal "incunable", meta.fetch("form")
      assert_equal "Delft", meta.fetch("orig_place")
      assert_equal "Karel ende Elegast — witness A (The Hague, National Library of the Netherlands, 169 G 63)",
                   doc("elegast-A").title
    end

    def test_dates_take_the_typed_bounds_and_else_read_the_wording
      assert_equal({ "not_before" => 1486, "not_after" => 1488, "raw" => "29/11/1486 - 26/06/1488" },
                   doc("elegast-A").metadata.fetch("date"))
      assert_equal({ "not_before" => 1430, "not_after" => 1440, "raw" => "1430-1440" },
                   doc("catoen-Br").metadata.fetch("date"))
      # V's typed bounds are half filled (notBefore 1325, notAfter empty):
      # the wording answers.
      assert_equal({ "not_before" => 1375, "not_after" => 1375, "raw" => "1375" },
                   doc("elegast-V").metadata.fetch("date"))
      refute doc("catoen-d1").metadata.key?("date"), "the print states no year"
    end

    def test_the_wording_parser_covers_every_form_upstream_uses
      {
        "1290" => [1290, 1290], "ca. 1478" => [1478, 1478], "Around 1400" => [1400, 1400],
        "c. 1530" => [1530, 1530], "1380-1400" => [1380, 1400], "1493-" => [1493, nil],
        "after 07/1496" => [1496, nil], "After 1350 or 1400-1450" => [1350, 1450],
        "ca. 1380 or 1400-1450" => [1380, 1450], "03/07/1496-1499" => [1496, 1499],
        "29/11/1486 - 26/06/1488" => [1486, 1488]
      }.each do |raw, bounds|
        assert_equal bounds, ADAPTER.year_bounds(raw), raw
      end
      assert_nil ADAPTER.year_bounds("")
    end

    def test_an_empty_origin_carries_no_place
      refute doc("scolastica-O").metadata.key?("orig_place")
      assert_equal "Brabant(?)", doc("catoen-Br").metadata.fetch("orig_place")
    end

    def test_lect_follows_the_witness_date
      assert_equal "dum", doc("catoen-M").language
      assert_equal "dum", doc("elegast-A").language, "printed 1486-1488, inside the Middle Dutch band"
      assert_equal "nl", doc("catoen-d1").language, "a later print, after the Middle Dutch ceiling"
      assert_equal "nl", verse("catoen-d1", "approbation_0001").language
    end

    def test_every_work_folds_through_the_kind_map
      kinds = Nabu::Kinds.load(classes_path: File.expand_path("../../config/kind_classes.yml", __dir__),
                               map_path: File.expand_path("../../config/kind_map.yml", __dir__))
      ADAPTER::WORKS.each_value do |work|
        folded = kinds.normalize("middle-dutch-witnesses", work.title)
        refute_includes folded, Nabu::Kinds::UNMAPPED, work.title
        refute_empty folded, work.title
      end
      assert_equal ["literary/wisdom"],
                   kinds.normalize("middle-dutch-witnesses", doc("catoen-M").metadata.fetch("work"))
    end

    def test_middle_dutch_witnesses_registers_the_structured_dating_lane
      assert_equal :structured,
                   Nabu::Store::TimelineBuilder::MetadataDates::SHAPES.fetch("middle-dutch-witnesses")
    end

    # --- manifest + registry ----------------------------------------------------

    def test_manifest_records_the_licence_and_the_doi
      manifest = ADAPTER.manifest
      assert_equal "middle-dutch-witnesses", manifest.id
      assert_equal "attribution", manifest.license_class
      assert_includes manifest.license, "CC BY-SA"
      assert_includes manifest.license, "10.5281/zenodo.15064631"
      assert_equal "mvn-tei", manifest.parser_family
    end

    def test_registry_row_is_unwired_and_manual
      registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
      entry = registry["middle-dutch-witnesses"]
      refute_nil entry
      refute entry.wired, "wired only after the first real sync is verified"
      assert_equal "manual", entry.sync_policy
      assert_equal ADAPTER, entry.adapter_class
    end

    def test_load_twice_is_idempotent
      db = store_test_db
      source = Nabu::Store::Source.create(slug: "middle-dutch-witnesses", name: "Middle Dutch witnesses",
                                          adapter_class: "Nabu::Adapters::MiddleDutchWitnesses",
                                          license_class: "attribution")
      first = Nabu::Store::Loader.new(db: db, source: source).load_from(conformance_adapter, workdir: FIXTURES)
      assert_equal 7, first.added
      total = documents.sum(&:size)
      assert_equal total, db[:passages].count
      second = Nabu::Store::Loader.new(db: db, source: source).load_from(conformance_adapter, workdir: FIXTURES)
      assert_equal 7, second.skipped
      assert_equal total, db[:passages].count
      assert_equal [1], db[:passages].distinct.select_map(:revision)
    ensure
      db&.disconnect
    end

    # --- fetch (WebMock only) ---------------------------------------------------

    def zip_body = @zip_body ||= File.binread(File.join(FIXTURES, ADAPTER::ZIP_NAME))

    def stub_zip
      stub_request(:get, ADAPTER::ZIP_URL)
        .to_return(status: 200, body: zip_body, headers: { "Last-Modified" => "Fri, 21 Mar 2025 10:00:00 GMT" })
    end

    def test_fetch_stores_the_zip_verbatim_md5_verified
      stub_zip
      Dir.mktmpdir do |workdir|
        report = ADAPTER.new(pin: Digest::MD5.hexdigest(zip_body)).fetch(workdir)
        assert_match(/md5 pin verified/, report.notes)
        assert_equal zip_body, File.binread(File.join(workdir, ADAPTER::ZIP_NAME))
        assert_equal 7, ADAPTER.new.discover(workdir).count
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
