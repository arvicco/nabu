# frozen_string_literal: true

require "test_helper"
require "support/adapter_conformance"
require "fileutils"
require "tmpdir"

module Adapters
  # The Uralic old-text databases of the Budapest Research Institute for
  # Linguistics (no licence stated → research_private): Munkácsi's and
  # Wichmann's Udmurt, Paasonen's and Steinitz's Khanty, Lehtisalo's
  # Nenets, one document per sentence-aligned merged file. Fixtures: the
  # five listings, one merged file per collection (Steinitz trimmed), and
  # three rejected-grain specimens (test/fixtures/nytud-uralic/README.md).
  class NytudUralicTest < Minitest::Test
    include AdapterConformance

    FIXTURES = Nabu::TestSupport.fixtures("nytud-uralic")
    CANONICAL = File.join(FIXTURES, "canonical")
    N = Nabu::Adapters::NytudUralic
    BASE = "https://corpus.nytud.hu/people/eszter/uralic_preerc"

    def conformance_adapter = N.new
    def conformance_workdir = CANONICAL
    def conformance_expected_source_id = "nytud-uralic"

    def quiet_adapter = N.new(delay: 0, sleeper: ->(_) {})

    def documents
      @documents ||= conformance_adapter.discover(CANONICAL).to_h do |ref|
        [ref.id.delete_prefix("urn:nabu:nytud-uralic:"), conformance_adapter.parse(ref)]
      end
    end

    def doc(id) = documents.fetch(id) { flunk("#{id} missing") }
    def passage(id, number) = doc(id).find { |p| p.urn == "urn:nabu:nytud-uralic:#{id}:#{number}" }

    def test_manifest_states_the_missing_licence
      manifest = N.manifest
      assert_equal "research_private", manifest.license_class
      assert_includes manifest.license, "No licence stated"
      assert_equal "nytud-merged", manifest.parser_family
    end

    def test_one_document_per_merged_file
      assert_equal %w[lehtisalo:7 munkacsi:iii4 paasonen:1314a steinitz:4 wichmann:23], documents.keys.sort
      assert_equal([10, 13, 18, 42, 15],
                   %w[munkacsi:iii4 wichmann:23 paasonen:1314a steinitz:4 lehtisalo:7].map { |id| doc(id).count })
    end

    def test_the_collectors_transcription_is_the_text_and_the_other_layers_annotate
      first = passage("munkacsi:iii4", 1)
      assert_equal "udm", first.language
      assert_equal "ki̊šno-murtlän śɵli̊kez.", first.text
      assert_equal "кышно муртлэн сьӧлыкез.", first.annotations["cyrillic"]
      assert_equal "kɯʃno murtlen ɕəlɯkez.", first.annotations["ipa"]
      assert_equal "the women's sin.", first.annotations["translation_en"]
      assert_equal "Az asszonynak bűne.", first.annotations["translation_hu"]
      refute first.annotations.key?("transcription")
    end

    def test_paasonen_reads_the_ipa_with_four_translations
      first = passage("paasonen:1314a", 1)
      assert_equal "kca", first.language
      assert_equal "piːʧiŋɣəliən oːpisɐːən", first.text
      assert_equal "The Little Bird and his Sister", first.annotations["translation_en"]
      assert_equal "Птичка и его старшая сестра", first.annotations["translation_ru"]
      assert_equal %w[translation_de translation_en translation_hu translation_ru], first.annotations.keys.sort
    end

    def test_steinitz_keeps_its_transliteration_and_the_full_stop_quirk
      second = passage("steinitz:4", 2)
      assert second.text.start_with?("imeŋən ikeŋən ū̬lləŋn̥"), "Steinitz's own transcription"
      assert second.annotations["transliteration"].start_with?("imeŋən ikeŋən ulləŋn̥")
      assert passage("steinitz:4", 41).annotations["translation_en"].start_with?("They called for kaj's wife")
      refute passage("steinitz:4", 41).annotations.key?("misnumbered"), "\"41.\" is the same number"
    end

    def test_lehtisalo_reads_hajdus_transliteration_numbered_from_zero
      zero = passage("lehtisalo:7", 0)
      assert_equal "yrk", zero.language
      assert_equal 0, zero.sequence
      refute_nil zero.annotations["transliteration"], "Mus's transliteration rides beside"
      refute_nil zero.annotations["cyrillic"]
    end

    def test_text_is_nfc_at_the_boundary
      # Wichmann 23, sentence 11: upstream ž + U+0323; NFC composes ẓ + U+030C.
      raw = File.read(File.join(CANONICAL, "wichmann", "wichmann23_merged.txt"))
      refute raw.unicode_normalized?(:nfc)
      text = passage("wichmann:23", 11).text
      assert text.unicode_normalized?(:nfc)
      assert_includes text, "ẓ̌"
      refute_includes text, "ẓ̌"
    end

    def test_the_metadata_tables_and_collection_facts_are_mined
      meta = doc("munkacsi:iii4").metadata
      assert_equal "the women's sin (Munkácsi 1887, III/4)", doc("munkacsi:iii4").title
      assert_equal "III/4", meta["text_number"]
      assert_equal "53-54", meta["pages"]
      assert_equal "Sarapul", meta["place"]
      assert_equal({ "collection" => "munkacsi", "dialect" => "Udmurt", "genre" => "folklore, legend fragment",
                     "subdialect" => "Sarapul, Southern dialect" }, meta["facets"])
      assert_equal 1885, meta.dig("date", "not_before")
      assert_equal 1887, meta.dig("date", "not_after")
      assert_includes meta["edition"], "Votják népköltészeti hagyományok"
      assert_equal "Munkácsi's transcription", meta.dig("layers", "transcription")
    end

    def test_places_come_from_the_collection_or_the_dialect_column
      assert_equal "Yugan", doc("paasonen:1314a").metadata["place"]
      assert_equal "Synja", doc("steinitz:4").metadata["place"]
      assert_equal "Malmyzh", doc("wichmann:23").metadata["place"]
      assert_nil doc("lehtisalo:7").metadata["place"], "the table says n.a."
      assert_equal "Surgut Khanty", doc("paasonen:1314a").metadata.dig("facets", "dialect")
      assert_equal "Synja Khanty", doc("steinitz:4").metadata.dig("facets", "dialect")
      assert_equal "Tundra Nenets", doc("lehtisalo:7").metadata.dig("facets", "dialect")
    end

    def test_discovery_counts_the_unheld_listings_and_the_rejected_grains
      skips = conformance_adapter.discovery_skips(CANONICAL)
      assert_equal 35, skips.skipped_by_rule, "40 listed, 5 held"
      assert_equal 0, skips.unrecognized
      assert_includes skips.notes, "munkacsi/munkacsiX_merged.txt: listed upstream, not held — awaiting the fetch"
      Dir.mktmpdir do |dir|
        FileUtils.cp_r("#{CANONICAL}/.", dir)
        rejected = File.join(FIXTURES, "rejected")
        FileUtils.cp(File.join(rejected, "munkacsiIII4_udm.txt.munkacsi"), File.join(dir, "munkacsi"))
        FileUtils.cp(File.join(rejected, "munkacsi_III4_morf.txt"), File.join(dir, "munkacsi"))
        FileUtils.mkdir_p(File.join(dir, "okotetto"))
        FileUtils.cp(File.join(rejected, "route_description_II_merged.txt"), File.join(dir, "okotetto"))
        File.write(File.join(dir, "munkacsi", "stray.bin"), "x")
        skips = conformance_adapter.discovery_skips(dir)
        assert_equal 38, skips.skipped_by_rule
        assert_equal 1, skips.unrecognized
        assert(skips.notes.any? { |n| n.start_with?("munkacsi/munkacsi_III4_morf.txt: the morphological analysis") })
        assert(skips.notes.any? { |n| n.start_with?("munkacsi/munkacsiIII4_udm.txt.munkacsi: a single-layer file") })
        assert(skips.notes.any? { |n| n.start_with?("okotetto/route_description_II_merged.txt: not one of the five") })
        assert_equal 5, conformance_adapter.discover(dir).count, "the rejected grains mint nothing"
      end
    end

    def test_the_listing_names_the_merged_files
      html = File.read(File.join(CANONICAL, "lehtisalo", "listing.html"))
      names = N.listed_files(html)
      assert_equal 13, names.size
      assert_includes names, "lehtisalo79_merged.txt"
    end

    # -- fetch -----------------------------------------------------------------

    def stub_listings!(except: nil)
      N::COLLECTIONS.each do |collection|
        body = if collection.key == except
                 "<html>maintenance</html>"
               else
                 File.read(File.join(CANONICAL, collection.key, "listing.html"))
               end
        stub_request(:get, N.listing_url(collection)).to_return(status: 200, body: body)
      end
    end

    def test_fetch_reads_the_listings_then_the_missing_merged_files
      stub_listings!
      asked = []
      stub_request(:get, %r{\A#{Regexp.escape(BASE)}/.+_merged\.txt\z}).to_return do |request|
        asked << File.basename(request.uri.path)
        { status: 200, body: "1 a\n1 b\n\n" }
      end
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, "munkacsi"))
        FileUtils.cp(File.join(CANONICAL, "munkacsi", "munkacsiIII4_merged.txt"), File.join(dir, "munkacsi"))
        report = quiet_adapter.fetch(dir)
        refute_nil report.sha
        assert_equal 39, asked.size, "40 listed, one already held"
        refute_includes asked, "munkacsiIII4_merged.txt"
        assert File.file?(File.join(dir, "lehtisalo", "listing.html"))
        assert File.file?(File.join(dir, "steinitz", "steinitz1_merged.txt"))
        assert_equal 0, quiet_adapter.discovery_skips(dir).skipped_by_rule
      end
    end

    def test_a_listing_that_names_nothing_aborts_before_any_write
      stub_listings!(except: "paasonen")
      Dir.mktmpdir do |dir|
        assert_raises(Nabu::FetchError) { quiet_adapter.fetch(dir) }
        assert_empty Dir.children(dir)
      end
    end

    def test_an_error_page_is_never_written_as_a_text
      stub_listings!
      stub_request(:get, /_merged\.txt\z/).to_return(status: 200, body: "<html>error</html>")
      Dir.mktmpdir do |dir|
        assert_raises(Nabu::FetchError) { quiet_adapter.fetch(dir) }
        assert_empty Dir.glob(File.join(dir, "**", "*_merged.txt"))
      end
    end
  end
end
