# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "json"
require "fileutils"

# Agricola adapter tests: the Morpho-Syntactic Database of Mikael
# Agricola's Works (University of Turku and Kotus, via Kielipankki Korp,
# CC BY-ND 4.0) — one document per landed Korp text file, the token layer
# (lemma, part of speech, morphology, function, language) carried
# verbatim. Fixtures: three texts in the KorpFetch landing shape built
# from real kwic rows recorded 2026-12-23, plus the recorded API responses
# the fetch tests stub. No network.
class AgricolaTest < Minitest::Test
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("agricola")
  BASE = "https://www.kielipankki.fi/korp/api8"
  DOC_URNS = %w[urn:nabu:agricola:abckiria.abc urn:nabu:agricola:rucouskiria.rk
                urn:nabu:agricola:sewsitestamenti.1kor].freeze

  class NarrowAgricola < Nabu::Adapters::Agricola
    private

    def fetch_options = { corpora: %w[AGRICOLA_ABCKIRIA AGRICOLA_MESSU], page_size: 2, pause: 0 }
  end

  def conformance_adapter = Nabu::Adapters::Agricola.new
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "agricola"

  def test_manifest_records_the_no_derivatives_grant_as_research_private
    manifest = Nabu::Adapters::Agricola.manifest
    assert_equal "agricola", manifest.id
    assert_equal "research_private", manifest.license_class, "the ND posture (the Freising precedent)"
    assert_match(/CC BY-ND 4\.0/, manifest.license)
    assert_match(/urn:nbn:fi:lb-2021120231/, manifest.license)
    assert_equal "korp-jsonl", manifest.parser_family
  end

  def test_the_scope_is_the_nine_works_of_the_current_version
    assert_equal 9, Nabu::Adapters::Agricola::CORPORA.size
    refute(Nabu::Adapters::Agricola::CORPORA.any? { |c| c.match?(/_(TEST|V1)_/) })
  end

  def test_discover_mints_one_ref_per_landed_text
    assert_equal DOC_URNS, Nabu::Adapters::Agricola.new.discover(FIXTURES).map(&:id)
  end

  def test_an_old_version_corpus_dir_is_unrecognized
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "texts", "AGRICOLA_V1_ABCKIRIA"))
      skips = Nabu::Adapters::Agricola.new.discovery_skips(dir)
      assert_equal 1, skips.unrecognized
      assert_equal ["corpus outside the Agricola scope: AGRICOLA_V1_ABCKIRIA"], skips.notes
    end
  end

  def test_text_metadata_names_the_work_the_book_and_the_date
    document = parse_urn("urn:nabu:agricola:sewsitestamenti.1kor")
    assert_equal "Ensimmäinen kirje korinttilaisille", document.title
    assert_equal "Se Wsi Testamenti", document.metadata["work"]
    assert_equal "Mikael Agricola", document.metadata["author"]
    assert_equal({ "not_before" => 1548, "not_after" => 1548 },
                 document.metadata["date"].slice("not_before", "not_after"))
  end

  def test_a_passage_is_a_paragraph_with_its_verse_and_tokens
    passage = parse_urn("urn:nabu:agricola:sewsitestamenti.1kor").first
    assert_equal "urn:nabu:agricola:sewsitestamenti.1kor:168", passage.urn
    assert_equal ["1Kor-7:19"], passage.annotations["refs"]
    assert_equal "ympärileikkaus", passage.annotations["tokens"].first["lemma"]
    assert passage.text.start_with?("Ymberileicka9 ei miten ole /")
  end

  def test_passages_are_finnish
    assert(parse_urn("urn:nabu:agricola:abckiria.abc").all? { |p| p.language == "fi" })
  end

  def test_fetch_harvests_verbatim_and_discovers
    stub_api
    Dir.mktmpdir do |workdir|
      adapter = NarrowAgricola.new
      report = adapter.fetch(workdir)
      assert_includes report.notes, "harvested 6 sentences / 2 texts"
      assert_equal %w[urn:nabu:agricola:abckiria.abc urn:nabu:agricola:messu.messu], adapter.discover(workdir).map(&:id)
      line = JSON.parse(File.readlines(File.join(workdir, "texts", "AGRICOLA_ABCKIRIA", "abc_GM.jsonl")).first)
      assert_equal Nabu::Adapters::Agricola::ATTRS.size, line["tokens"].first.size
    end
  end

  def test_fetch_wraps_api_failure_in_fetch_error
    stub_request(:get, "#{BASE}/corpus_info").with(query: hash_including({})).to_return(status: 503)
    Dir.mktmpdir { |workdir| assert_raises(Nabu::FetchError) { NarrowAgricola.new.fetch(workdir) } }
  end

  def test_registry_resolves_agricola_and_manifest_agrees
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["agricola"]
    refute_nil entry
    assert_equal Nabu::Adapters::Agricola, entry.adapter_class
    assert_equal Nabu::Adapters::Agricola.manifest, entry.manifest
    assert entry.wired, "wired once the first real harvest was verified"
  end

  private

  def parse_urn(urn)
    adapter = Nabu::Adapters::Agricola.new
    ref = adapter.discover(FIXTURES).find { |r| r.id == urn }
    refute_nil ref, "expected discover to yield #{urn}"
    adapter.parse(ref)
  end

  def recorded(name) = JSON.parse(File.read(File.join(FIXTURES, "korp", name)))

  def stub_api
    info = recorded("corpus_info.json")
    info["corpora"]["AGRICOLA_ABCKIRIA"]["info"]["Sentences"] = "4"
    info["corpora"]["AGRICOLA_MESSU"]["info"]["Sentences"] = "2"
    stub_request(:get, "#{BASE}/corpus_info").with(query: hash_including({}))
                                             .to_return(status: 200, body: JSON.generate(info))
    { ["AGRICOLA_ABCKIRIA", 0] => ["query_abckiria_0-1.json", 4],
      ["AGRICOLA_ABCKIRIA", 2] => ["query_abckiria_2-3.json", 4],
      ["AGRICOLA_MESSU", 0] => ["query_messu_0-1.json", 2] }.each do |(corpus, start), (file, total)|
      stub_request(:get, "#{BASE}/query")
        .with(query: hash_including("corpus" => corpus, "start" => start.to_s))
        .to_return(status: 200, body: JSON.generate(recorded(file).merge("hits" => total)))
    end
  end
end
