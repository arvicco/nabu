# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Adapters
  # Nabu::Adapters::Sdhk — the medieval charters of Svenskt Diplomatariums
  # huvudkartotek (SDHK) as Språkbanken Text serves them, one Korp XML file
  # per language part, over the sparv family. Document = one charter
  # (urn:nabu:sdhk:<SDHK number>), passage = one sentence (no paragraph
  # layer upstream). The Latin, Swedish, German and Norwegian parts load;
  # sdhk-ovrigt (the other-language and bilingual charters, most without a
  # language label) skips by rule. Fixtures: every part trimmed to one or
  # two charters (lines verbatim upstream, stored uncompressed).
  class SdhkTest < Minitest::Test
    include AdapterConformance
    include StoreTestDB

    FIXTURES = Nabu::TestSupport.fixtures("sdhk")
    ADAPTER = Nabu::Adapters::Sdhk

    def conformance_adapter = ADAPTER.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "sdhk"

    def parse_urn(urn)
      adapter = ADAPTER.new
      ref = adapter.discover(FIXTURES).find { |r| r.id == urn }
      refute_nil ref, "expected #{urn} in the discover set"
      adapter.parse(ref)
    end

    # -- registry / manifest --------------------------------------------------

    def test_registered_unwired_manual
      row = Nabu::RegistryTree.load(File.expand_path("../../config/sources", __dir__)).fetch("sdhk")
      assert_equal "Nabu::Adapters::Sdhk", row.fetch("adapter")
      assert_equal false, row.fetch("wired"), "unwired until the first real sync is verified"
      assert_equal "2026-12-08", row.fetch("adopted")
      assert_equal "manual", row.fetch("sync_policy")
      assert_equal %w[germanic romance], row.fetch("axes")
    end

    def test_manifest_is_cc_by_attribution_on_the_sparv_family
      manifest = ADAPTER.manifest
      assert_equal "attribution", manifest.license_class
      assert_includes manifest.license, "CC-BY-4.0"
      assert_equal "sparv", manifest.parser_family
    end

    def test_probe_and_fetch_cover_all_five_parts
      assert_equal %w[sdhk-latin sdhk-svenska sdhk-tyska sdhk-norska sdhk-ovrigt], ADAPTER::PARTS
      assert_equal ADAPTER::PARTS.map { |part| "https://sprakbanken.se/nedladdningar/#{part}.xml.bz2" },
                   ADAPTER.http_probe_targets.map(&:zip_url)
    end

    # -- discover and the skip rule -------------------------------------------

    def test_discover_yields_one_ref_per_charter_of_the_four_language_parts
      assert_equal %w[urn:nabu:sdhk:145 urn:nabu:sdhk:147 urn:nabu:sdhk:926 urn:nabu:sdhk:3635
                      urn:nabu:sdhk:2104], ADAPTER.new.discover(FIXTURES).map(&:id)
    end

    def test_the_other_languages_part_skips_by_rule_charter_by_charter
      skips = ADAPTER.new.discovery_skips(FIXTURES)
      assert_equal 1, skips.skipped_by_rule
      assert skips.clean?
      assert_equal ["sdhk-ovrigt/5106: skipped by rule — sdhk-ovrigt, the other-language and bilingual " \
                    "charters (language label \"latin + svenska (översättning)\")"], skips.notes
    end

    def test_discover_yields_nothing_from_a_workdir_without_the_files
      Dir.mktmpdir { |dir| assert_empty ADAPTER.new.discover(dir).to_a }
    end

    # -- documents ------------------------------------------------------------

    def test_a_latin_charter_of_832_reads_its_three_digit_year
      document = parse_urn("urn:nabu:sdhk:145")
      assert_equal "lat", document.language
      assert_equal "SDHK 145 (832)", document.title
      assert_equal({ "not_before" => 832, "not_after" => 832, "raw" => "832" }, document.metadata["date"])
      assert_equal "145", document.metadata["sdhk"]
      assert_equal "latin", document.metadata["language_label"]
      assert_equal({ "part" => { "value" => "sdhk-latin" } }, document.metadata["facets"])
      assert_nil document.metadata["place"]
      assert_equal %w[urn:nabu:sdhk:145:1 urn:nabu:sdhk:145:2], document.map(&:urn),
                   "no paragraph layer upstream: the sentence ordinal is the citation"
      assert_equal "bd4c6eb9-b7198831", document.first.annotations["sentence_id"]
    end

    def test_a_dated_and_placed_charter
      document = parse_urn("urn:nabu:sdhk:147")
      assert_equal "SDHK 147 (834, Aachen)", document.title
      assert_equal "Aachen", document.metadata["place"]
      assert_equal({ "not_before" => 834, "not_after" => 834, "raw" => "8340515" }, document.metadata["date"])
      assert_equal "In nomine Domini Dei & Salvatoris nostri Jesu Christi .", document.first.text
    end

    def test_the_languages_of_the_other_parts
      assert_equal "sv", parse_urn("urn:nabu:sdhk:926").language
      assert_equal "de", parse_urn("urn:nabu:sdhk:3635").language
      norwegian = parse_urn("urn:nabu:sdhk:2104")
      assert_equal "no", norwegian.language
      assert_equal "Tönsberg", norwegian.metadata["place"]
      assert_equal 1305, norwegian.metadata.dig("date", "not_before")
    end

    def test_sdhk_is_registered_for_the_structured_shape
      assert_equal :structured, Nabu::Store::TimelineBuilder::MetadataDates::SHAPES["sdhk"]
    end

    # -- fetch (WebMock only) -------------------------------------------------

    def test_fetch_lands_every_part_in_its_own_dir
      ADAPTER::PARTS.each do |part|
        stub_request(:get, "https://sprakbanken.se/nedladdningar/#{part}.xml.bz2")
          .to_return(status: 200, body: "bz-#{part}")
      end
      Dir.mktmpdir do |workdir|
        report = ADAPTER.new.fetch(workdir)
        ADAPTER::PARTS.each do |part|
          assert_equal "bz-#{part}", File.read(File.join(workdir, part, "#{part}.xml.bz2"))
        end
        assert_equal 5, report.repos.size
      end
    end

    # -- idempotency ----------------------------------------------------------

    def test_double_load_is_idempotent
      catalog = store_test_db
      source = Nabu::Store::Source.create(slug: "sdhk", name: "SDHK", adapter_class: "Nabu::Adapters::Sdhk",
                                          license_class: "attribution")
      first = Nabu::Store::Loader.new(db: catalog, source: source)
                                 .load_from(ADAPTER.new, workdir: FIXTURES, full: true)
      assert_equal 5, first.added
      assert_equal 0, first.errored
      counts = [catalog[:documents].count, catalog[:passages].count]
      Nabu::Store::Loader.new(db: catalog, source: source).load_from(ADAPTER.new, workdir: FIXTURES, full: true)
      assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
    end
  end
end
