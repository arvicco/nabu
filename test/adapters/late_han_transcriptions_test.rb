# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Baley's Late Han transcription dataset: the Chinese transcriptions of
# Indic Buddhist words by Ān Shìgāo, Kāng Mèngxiáng and Lokakṣema, each
# with its Sanskrit/Pāli/Gāndhārī source word and the reconstructions —
# one zho dictionary shelf keyed by the Chinese word. Dictionary-shaped;
# the passage conformance checks are mirrored here.
class LateHanTranscriptionsTest < Minitest::Test
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("late-han-transcriptions")
  URL = Nabu::Adapters::LateHanTranscriptions::FILE_URL

  def adapter = Nabu::Adapters::LateHanTranscriptions.new
  def document = adapter.parse(adapter.discover(FIXTURES).first)
  def gandhari = adapter.parse(adapter.discover(FIXTURES).to_a.last)
  def entry(id) = document.find { |e| e.entry_id == id } || flunk("#{id} missing")

  def test_manifest_records_the_zenodo_licence
    manifest = adapter.manifest
    assert_equal "late-han-transcriptions", manifest.id
    assert_match(/\ACC BY 4\.0/, manifest.license)
    assert_equal "attribution", manifest.license_class
    assert_equal "https://doi.org/10.5281/zenodo.14885154", manifest.upstream_url
    assert_equal :dictionary, Nabu::Adapters::LateHanTranscriptions.content_kind
  end

  def test_registry_row_is_wired
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["late-han-transcriptions"] || flunk("config/sources/ must register late-han-transcriptions")
    assert_equal Nabu::Adapters::LateHanTranscriptions, entry.adapter_class
    assert entry.wired, "wired after the verified first sync"
  end

  def test_one_entry_per_row_keyed_by_translator_and_chinese
    assert_equal "zho", document.language
    assert_equal 13, document.size
    assert_equal %w[an-shigao:佛 lokaksema:佛], document.map(&:entry_id).grep(/:佛\z/).sort
    assert_equal %w[lokaksema:般若波羅蜜 lokaksema:般若波羅蜜:2],
                 document.map(&:entry_id).grep(/般若波羅蜜/), "the repeated pair takes a positional id"
  end

  def test_the_indic_word_is_the_gloss_and_every_column_rides_the_body
    samadhi = entry("an-shigao:三昧")
    assert_equal "Skt. samādhi", samadhi.gloss
    assert_includes samadhi.body, "Gāndhārī: samasi"
    assert_includes samadhi.body, "Schuessler Late Hàn 2007/2009: sɑm/sɑmᶜ məs"
    assert_includes samadhi.body, "Coblin 1983 Glossary number: 108"
    refute_includes samadhi.body, "Spalte1"
  end

  def test_emendation_brackets_and_quoted_cells_stay_as_printed
    assert_equal "(屈/屋)[尼]然", entry("an-shigao:(屈/屋)[尼]然").headword
    chan = entry("lokaksema:禪")
    assert_includes chan.body, "Gāndhārī: j̄ana"
    assert_includes chan.body, "English translation (Karashima): translit. Of Middle Indic forms jhāna"
  end

  # The registry minted pgd Gāndhārī (2026-12-25) for these source words:
  # every row that names one is also an entry of its own pgd shelf, keyed
  # by the Gāndhārī form, glossed with the Chinese transcription.
  def test_the_gandhari_source_words_are_their_own_shelf
    refs = adapter.discover(FIXTURES).to_a
    assert_equal(%w[late-han-transcriptions late-han-gandhari], refs.map { |ref| ref.metadata["dictionary"] })
    assert_equal "pgd", gandhari.language
    assert_equal "late-han-gandhari", gandhari.slug
    assert_equal 8, gandhari.size, "the eight fixture rows that carry a Gāndhārī word"
    samasi = gandhari.find { |e| e.entry_id == "an-shigao:samasi" } || flunk("an-shigao:samasi missing")
    assert_equal %w[samasi samasi], [samasi.headword, samasi.key_raw]
    assert_equal "Chinese 三昧 · Skt. samādhi", samasi.gloss
    assert_includes samasi.body, "Gāndhārī IPA (tentative): samaːzi"
    assert_equal %w[lokaksema:praṃñaparamida lokaksema:praṃñaparamida:2],
                 gandhari.map(&:entry_id).grep(/praṃñaparamida/)
    assert_equal "iṣi+satama", gandhari.find { |e| e.entry_id == "lokaksema:iṣi+satama" }&.headword,
                 "upstream's compound mark stays as printed"
    gandhari.each { |e| assert e.headword.unicode_normalized?(:nfc) }
  end

  def test_output_is_nfc_and_ids_stable
    assert_equal document.map(&:entry_id), document.map(&:entry_id)
    document.each do |e|
      assert e.headword.unicode_normalized?(:nfc)
      assert e.body.unicode_normalized?(:nfc)
    end
  end

  def test_fetch_downloads_the_zenodo_file
    stub_request(:get, URL).to_return(status: 200, body: File.binread(adapter.discover(FIXTURES).first.path))
    Dir.mktmpdir do |workdir|
      assert_instance_of Nabu::FetchReport, adapter.fetch(workdir)
      assert_equal 2, adapter.discover(workdir).count, "the zho shelf and the pgd shelf"
    end
  end

  def test_loading_twice_is_idempotent_and_define_finds_the_transcription
    db = store_test_db
    source = Nabu::Store::Source.create(
      slug: "late-han-transcriptions", name: "Late Han transcriptions",
      adapter_class: "Nabu::Adapters::LateHanTranscriptions",
      license: "CC BY 4.0", license_class: "attribution", upstream_url: URL, enabled: false
    )
    loader = Nabu::Store::DictionaryLoader.new(db: db, source: source)
    assert_equal 21, loader.load_from(adapter, workdir: FIXTURES).added, "13 zho + 8 pgd"
    assert_equal 0, loader.load_from(adapter, workdir: FIXTURES).added

    results = Nabu::Query::Define.new(catalog: db, lila: nil).run("三昧", lang: "zho")
    assert_equal ["Skt. samādhi"], results.map(&:gloss).uniq
    assert_equal 2, results.size
    assert_equal ["Chinese 三昧 · Skt. samādhi"],
                 Nabu::Query::Define.new(catalog: db, lila: nil).run("samasi", lang: "pgd").map(&:gloss).uniq
  end
end
