# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "json"
require "fileutils"

# VNSK adapter tests: Varhaisnykysuomen korpus, the Corpus of Early Modern
# Finnish (Kotus via Kielipankki Korp, EUPL v1.2) — one document per landed
# Korp text. Fixtures: six texts in the KorpFetch landing shape built from
# real kwic rows recorded 2026-12-23 (Wikman's farewell of 1840 whole, a
# decree of 1882 whole, windows of Ahlman's lexicon of 1865, Kivi's
# undated prose, Æjmelæus's translated history of 1847 and Lönnrot's
# Kantele of 1829), plus the recorded API responses the fetch tests stub.
# No network.
class VnskTest < Minitest::Test
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("vnsk")
  BASE = "https://www.kielipankki.fi/korp/api8"
  DOC_URNS = %w[urn:nabu:vnsk:ahlman_sanastot.lexik1865 urn:nabu:vnsk:asetus.1882-_vp-_lopetuskasky
                urn:nabu:vnsk:kivi.akk1kev urn:nabu:vnsk:lonnrot.kantele1_1829
                urn:nabu:vnsk:muut.aejmelaeus_yhthist1847 urn:nabu:vnsk:wikman.jaahyvaisia1840].freeze

  # The adapter with the harvest narrowed to the two recorded corpora.
  class NarrowVnsk < Nabu::Adapters::Vnsk
    private

    def fetch_options = { corpora: %w[VNSK_EUROPAEUS VNSK_WIKMAN], page_size: 2, pause: 0 }
  end

  def conformance_adapter = Nabu::Adapters::Vnsk.new
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "vnsk"

  def test_manifest_records_the_eupl_grant_and_its_share_alike_rider
    manifest = Nabu::Adapters::Vnsk.manifest
    assert_equal "vnsk", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_match(/EUPL v\. 1\.2/, manifest.license)
    assert_match(/urn:nbn:fi:lb-2024082108/, manifest.license)
    assert_match(/share-alike/, manifest.license)
    assert_equal "korp-jsonl", manifest.parser_family
  end

  def test_the_scope_is_the_whole_corpus
    assert_equal 93, Nabu::Adapters::Vnsk::CORPORA.size
    assert(Nabu::Adapters::Vnsk::CORPORA.all? { |c| c.start_with?("VNSK_") })
  end

  def test_discover_mints_one_ref_per_landed_text
    assert_equal DOC_URNS, Nabu::Adapters::Vnsk.new.discover(FIXTURES).map(&:id)
  end

  def test_a_corpus_outside_the_scope_is_unrecognized
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "texts", "VNSK_ELSEWHERE"))
      skips = Nabu::Adapters::Vnsk.new.discovery_skips(dir)
      assert_equal 1, skips.unrecognized
      assert_equal ["corpus outside the VNSK scope: VNSK_ELSEWHERE"], skips.notes
    end
    assert_equal 0, Nabu::Adapters::Vnsk.new.discovery_skips(FIXTURES).unrecognized
  end

  def test_title_head_names_the_author
    metadata = parse_urn("urn:nabu:vnsk:wikman.jaahyvaisia1840").metadata
    assert_equal "Wikman", metadata["author"]
    assert_equal({ "not_before" => 1840, "not_after" => 1840 }, metadata["date"].slice("not_before", "not_after"))
    assert_equal "VNSK_WIKMAN", metadata["korp_corpus"]
    assert_equal "/korpus/1800/meta/wikman/jaahyvaisia1840_rdf.xml", metadata["vnsk_source"]
  end

  def test_a_surname_comma_given_head_is_an_author
    assert_equal "Ahlman, Ferd.", parse_urn("urn:nabu:vnsk:ahlman_sanastot.lexik1865").metadata["author"]
  end

  def test_a_suom_head_names_the_translator_not_the_author
    metadata = parse_urn("urn:nabu:vnsk:muut.aejmelaeus_yhthist1847").metadata
    assert_equal "K. Æjmelæus", metadata["translator"]
    refute metadata.key?("author")
  end

  def test_a_decree_title_names_no_author
    document = parse_urn("urn:nabu:vnsk:asetus.1882-_vp-_lopetuskasky")
    refute document.metadata.key?("author")
    assert_equal "1882 KÄSKY VALTIOPÄIVIEN PÄÄTTÄMISESTÄ", document.title
    assert_equal 1882, document.metadata.dig("date", "not_before")
  end

  # Kivi's texts carry no text_datefrom; the title's own "(1800-luku)"
  # ("the 1800s") is the only date upstream states — read as the century.
  def test_an_undated_text_falls_back_to_the_titles_century
    date = parse_urn("urn:nabu:vnsk:kivi.akk1kev").metadata["date"]
    assert_equal({ "not_before" => 1800, "not_after" => 1899 }, date.slice("not_before", "not_after"))
    assert_match(/1800-luku/, date["raw"])
  end

  def test_a_lexicon_is_one_passage_per_entry
    document = parse_urn("urn:nabu:vnsk:ahlman_sanastot.lexik1865")
    assert_equal 30, document.count
    assert_equal "urn:nabu:vnsk:ahlman_sanastot.lexik1865:s.s4", document.to_a[3].urn
    assert_equal "aakkoset *alfabet n.", document.to_a[3].text
  end

  def test_passages_are_finnish_and_cite_the_corpus_codes
    document = parse_urn("urn:nabu:vnsk:lonnrot.kantele1_1829")
    assert(document.all? { |p| p.language == "fi" })
    assert_equal "urn:nabu:vnsk:lonnrot.kantele1_1829:Kantele1_1829-23", document.first.urn
  end

  def test_fetch_harvests_and_discovers
    stub_api
    Dir.mktmpdir do |workdir|
      adapter = NarrowVnsk.new
      report = adapter.fetch(workdir)
      assert_match(/\A\h{64}\z/, report.sha)
      assert_includes report.notes, "harvested 6 sentences / 2 texts"
      assert_equal %w[urn:nabu:vnsk:europaeus.runonseppa1847 urn:nabu:vnsk:wikman.jaahyvaisia1840],
                   adapter.discover(workdir).map(&:id)
    end
  end

  def test_fetch_wraps_api_failure_in_fetch_error
    stub_request(:get, "#{BASE}/corpus_info").with(query: hash_including({})).to_return(status: 503)
    Dir.mktmpdir { |workdir| assert_raises(Nabu::FetchError) { NarrowVnsk.new.fetch(workdir) } }
  end

  def test_probe_checks_the_api_liveness_only
    targets = Nabu::Adapters::Vnsk.http_probe_targets
    assert_equal 1, targets.size
    assert targets.first.liveness_only
    assert_match(%r{/korp/api8/corpus_info\?corpus=VNSK_AEJMELAEUS,}, targets.first.zip_url)
  end

  def test_registry_resolves_vnsk_and_manifest_agrees
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["vnsk"]
    refute_nil entry, "vnsk must be registered in config/sources/"
    assert_equal Nabu::Adapters::Vnsk, entry.adapter_class
    assert_equal Nabu::Adapters::Vnsk.manifest, entry.manifest
    assert entry.wired, "wired since the verified first harvest (2026-12-24)"
  end

  private

  def parse_urn(urn)
    adapter = Nabu::Adapters::Vnsk.new
    ref = adapter.discover(FIXTURES).find { |r| r.id == urn }
    refute_nil ref, "expected discover to yield #{urn}"
    adapter.parse(ref)
  end

  def recorded(name) = JSON.parse(File.read(File.join(FIXTURES, "korp", name)))

  # The recorded pages verbatim; the corpus totals restated to the six
  # sentences served (see test/fetch/korp_fetch_test.rb).
  def stub_api
    info = recorded("corpus_info.json")
    info["corpora"]["VNSK_WIKMAN"]["info"]["Sentences"] = "4"
    info["corpora"]["VNSK_EUROPAEUS"]["info"]["Sentences"] = "2"
    stub_request(:get, "#{BASE}/corpus_info").with(query: hash_including({}))
                                             .to_return(status: 200, body: JSON.generate(info))
    { ["VNSK_WIKMAN", 0] => ["query_wikman_0-1.json", 4], ["VNSK_WIKMAN", 2] => ["query_wikman_2-3.json", 4],
      ["VNSK_EUROPAEUS", 0] => ["query_europaeus_0-1.json", 2] }.each do |(corpus, start), (file, total)|
      stub_request(:get, "#{BASE}/query")
        .with(query: hash_including("corpus" => corpus, "start" => start.to_s))
        .to_return(status: 200, body: JSON.generate(recorded(file).merge("hits" => total)))
    end
  end
end
