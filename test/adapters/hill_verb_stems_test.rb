# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Hill's Lexicon of Tibetan Verb Stems (tibetan-nlp digital version): verb
# heads in Wylie with their tense stems, the grammars reporting them and the
# English meanings — one xct dictionary shelf. Dictionary-shaped, so the
# passage conformance suite does not apply; its checks are mirrored here.
class HillVerbStemsTest < Minitest::Test
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("hill-verb-stems")
  URL = Nabu::Adapters::HillVerbStems::FILE_URL

  def adapter = Nabu::Adapters::HillVerbStems.new
  def document = adapter.parse(adapter.discover(FIXTURES).first)
  def entry(id) = document.find { |e| e.entry_id == id } || flunk("#{id} missing")

  def test_manifest_records_the_open_licence_wording
    manifest = adapter.manifest
    assert_equal "hill-verb-stems", manifest.id
    assert_includes manifest.license, "\"Other (Open)\""
    assert_equal "attribution", manifest.license_class
    assert_equal :dictionary, Nabu::Adapters::HillVerbStems.content_kind
  end

  def test_registry_row_is_wired
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["hill-verb-stems"] || flunk("config/sources/ must register hill-verb-stems")
    assert_equal Nabu::Adapters::HillVerbStems, entry.adapter_class
    assert entry.wired, "wired after the verified first sync"
    assert_equal "manual", entry.sync_policy
  end

  def test_discover_yields_the_one_file_and_nothing_before_a_fetch
    assert_equal ["hill-verb-stems:dictionary.xml"], adapter.discover(FIXTURES).map(&:id)
    Dir.mktmpdir { |empty| assert_empty adapter.discover(empty).to_a }
  end

  def test_every_entry_is_read_wrapped_root_level_and_loose
    assert_equal "xct", document.language
    assert_equal %w[kum ker krang klan klas klub:1 klub:2 klog skyel skyel:2 snyom(s) 'dring 'drid].sort,
                 document.map(&:entry_id).sort
  end

  def test_kum_carries_stems_sources_and_the_english_meaning
    kum = entry("kum")
    assert_equal "(archaic) To die DS.", kum.gloss
    assert_equal <<~BODY.strip, kum.body
      Present: kum DS.
      Past: kum [DS].
      Future: kum [DS].
      Intransitive: DS.
      Meaning: (archaic) To die DS.
      Note: Compare 'gum.
    BODY
  end

  def test_subscripts_and_footnotes_render_inline
    klog = entry("klog")
    assert_includes klog.body, "Present: klog KY_T, KY_N, TD, LZ, CD, ND, DK, DS, TC."
    assert_includes klog.body, "[footnote: TD has bkrag bya as the future, but this is obviously a mistake.]"
    assert_equal "klub", entry("klub:2").headword
  end

  def test_the_loose_entry_and_the_auxiliary_without_meaning
    dring = entry("'dring")
    assert_includes dring.body, "Past: rings (Li 1959)."
    assert_match(/\A1\. To be distant/, dring.gloss)
    assert_nil entry("krang").gloss, "an auxiliary with a Function, no Meaning — nil is honest"
  end

  def test_ids_stable_and_nfc
    assert_equal document.map(&:entry_id), document.map(&:entry_id)
    document.each { |e| assert e.body.unicode_normalized?(:nfc) }
  end

  def test_fetch_pins_the_commit_raw_file
    assert_includes URL, Nabu::Adapters::HillVerbStems::COMMIT
    stub_request(:get, URL).to_return(status: 200, body: File.binread(File.join(FIXTURES, "dictionary.xml")))
    Dir.mktmpdir do |workdir|
      assert_instance_of Nabu::FetchReport, adapter.fetch(workdir)
      assert File.file?(File.join(workdir, "dictionary.xml"))
    end
    stub_request(:get, URL).to_return(status: 500)
    Dir.mktmpdir { |workdir| assert_raises(Nabu::FetchError) { adapter.fetch(workdir) } }
  end

  def test_loading_twice_is_idempotent_and_define_reaches_wylie_from_tibetan_script
    db = store_test_db
    source = Nabu::Store::Source.create(
      slug: "hill-verb-stems", name: "Hill verb stems", adapter_class: "Nabu::Adapters::HillVerbStems",
      license: "Other (Open)", license_class: "attribution", upstream_url: URL, enabled: false
    )
    loader = Nabu::Store::DictionaryLoader.new(db: db, source: source)
    assert_equal 13, loader.load_from(adapter, workdir: FIXTURES).added
    assert_equal 0, loader.load_from(adapter, workdir: FIXTURES).added

    define = Nabu::Query::Define.new(catalog: db, lila: nil)
    %w[ཀློག klog].each do |query|
      assert_equal ["urn:nabu:dict:hill-verb-stems:klog"], define.run(query, lang: "xct").map(&:urn)
    end
  end
end
