# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# The Saga Corpus adapter: the Árni Magnússon Institute's tagged and
# lemmatized Old Icelandic sagas (CLARIN-IS hdl 20.500.12537/32), one
# pinned zip. Fixtures are four real texts trimmed sentence by sentence
# with their headers whole (test/fixtures/saga-corpus/README.md), plus the
# corpus header as the rejected-grain specimen. Fetch runs against a
# WebMock stub of the bitstream URL with the sha pin overridden.
class SagaCorpusTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = File.join(Nabu::TestSupport.fixtures("saga-corpus"), "release")
  ZIP_URL = "https://repository.clarin.is/repository/xmlui/bitstream/handle/20.500.12537/32/" \
            "Saga%20Corpus.zip?sequence=1&isAllowed=y"
  URN = "urn:nabu:saga-corpus"
  DOC_URNS = %w[f0k f0t f1e f1g].map { |id| "#{URN}:#{id}" }.freeze

  def conformance_adapter
    Nabu::Adapters::SagaCorpus.new
  end

  def conformance_workdir
    FIXTURES
  end

  def conformance_expected_source_id
    "saga-corpus"
  end

  # --- manifest -----------------------------------------------------------------

  def test_manifest_carries_the_three_licence_statements
    manifest = Nabu::Adapters::SagaCorpus.manifest
    assert_equal "saga-corpus", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_equal "mim-xml", manifest.parser_family
    assert_includes manifest.license, "Creative Commons - Attribution 4.0 International (CC BY 4.0)"
    assert_includes manifest.license, "with the CC BY 3.0 license"
    assert_includes manifest.license, "CC_BY-SA_3.0"
  end

  def test_the_pin_is_the_bitstream
    assert_equal "8f148ce4ccf9991b633322b9c681079d46dd524e0ef350af1bafd13667fa50ce",
                 Nabu::Adapters::SagaCorpus::RELEASE_SHA256
    assert_equal ZIP_URL, Nabu::Adapters::SagaCorpus::ZIP_URL
  end

  # --- discover: grains ----------------------------------------------------------

  def test_discover_mints_one_document_per_text_file
    assert_equal DOC_URNS, Nabu::Adapters::SagaCorpus.new.discover(FIXTURES).map(&:id)
  end

  def test_the_corpus_header_is_skipped_by_rule_and_strays_are_unrecognized
    skips = Nabu::Adapters::SagaCorpus.new.discovery_skips(FIXTURES)
    assert_equal 1, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert(skips.notes.first.start_with?("sagHdr.xml: the corpus-level header"))
    with_copy do |dir|
      File.write(File.join(dir, "notes.txt"), "x")
      FileUtils.cp(File.join(dir, "F0T.xml"), File.join(dir, "F0T.xml.bak"))
      skips = Nabu::Adapters::SagaCorpus.new.discovery_skips(dir)
      assert_equal 2, skips.unrecognized
      assert_includes skips.notes, "notes.txt: not a release grain — unrecognized, review"
      assert_equal DOC_URNS, Nabu::Adapters::SagaCorpus.new.discover(dir).map(&:id)
    end
  end

  def test_discover_of_an_unfetched_workdir_yields_nothing
    Dir.mktmpdir do |dir|
      assert_empty Nabu::Adapters::SagaCorpus.new.discover(dir).to_a
    end
  end

  # --- parse: the sentence grain ---------------------------------------------------

  def test_one_passage_per_sentence_cited_part_chapter_paragraph_sentence
    assert_equal %W[#{URN}:f0t:1.1.1.1 #{URN}:f0t:1.1.1.2 #{URN}:f0t:1.1.3.1], urns("f0t")
    assert_equal %W[#{URN}:f1e:1.1.1.1 #{URN}:f1e:2.1.1.1], urns("f1e"), "the part is the div1 ordinal"
  end

  def test_non_numeric_chapter_labels_fold_to_a_urn_segment_and_ride_verbatim
    formali = parse("f0k").first
    assert_equal "#{URN}:f0k:1.formali.1.1", formali.urn
    assert_equal "Formáli", formali.annotations["chapter"]
    assert_equal "#{URN}:f1g:1.179_2.1.1", parse("f1g").passages.last.urn
    assert_equal "formali", Nabu::Adapters::SagaCorpus.urn_segment("Formáli")
    assert_equal "thorgils-saga", Nabu::Adapters::SagaCorpus.urn_segment("Þorgils saga")
  end

  def test_a_punctuation_only_sentence_mints_no_passage_and_is_counted
    document = parse("f1g")
    assert_equal %W[#{URN}:f1g:1.123.1.7 #{URN}:f1g:1.179_2.1.1], document.map(&:urn)
    assert_equal 1, document.metadata["punctuation_only_sentences"]
  end

  def test_the_surface_joins_tokens_with_the_punctuation_attachments
    f0t = parse("f0t")
    assert_equal "Jökli þótti nú illt verk sitt, reið því þegar í burt og til skips er þá var á Eyrarbakka og " \
                 "sigldi með Úlfi stýrimanni.", f0t.first.text
    assert_equal "«Nei,» segir Úlfur, «það dugir ekki.", f0t.passages.last.text
    assert_equal "Jörundur (háls) nam út frá Urðarvatni til Mógilslækjar og bjó á Grund undir Jörundarfelli; " \
                 "hans son var Már á Másstöðum.", parse("f1g").passages.last.text
  end

  def test_tokens_carry_lemma_and_the_tagset_string_verbatim
    tokens = parse("f0t").first.annotations.fetch("tokens")
    assert_equal({ "form" => "Jökli", "lemma" => "Jökull", "msd" => "nkeþ-s" }, tokens.first)
    assert_equal({ "form" => ",", "punct" => true }, tokens[6])
    assert_equal "main", parse("f0t").first.annotations["part"]
    assert_equal "Prologus (Frísbók)", parse("f1e").passages.last.annotations["part"]
  end

  # --- parse: document metadata ---------------------------------------------------------

  def test_the_header_is_mined_and_the_modern_spelling_declared
    document = parse("f1e")
    assert_equal "isl", document.language
    assert_equal "Heimskringla", document.title
    meta = document.metadata
    assert_equal "Snorri Sturluson", meta["author"]
    assert_equal "Heimskringla", meta["collection"]
    assert_equal ["Bergljót Kristjánsdóttir", "Bragi Halldórsson", "Jón Torfason", "Örnólfur Thorsson"], meta["editors"]
    assert_equal "Mál og menning", meta["publisher"]
    assert_equal "Reykjavík", meta["pub_place"]
    assert_equal "F1E", meta["mim_id"]
    assert_equal "modernized", meta["orthography"]
    assert_match(/normalized to Modern Icelandic spelling/, meta["rendering"])
    assert_equal 231_502, meta["declared_words"]
    refute meta.key?("place"), "the imprint place is the edition's, never a place claim"
  end

  def test_the_date_is_the_editions_imprint_year_class_edition
    assert_equal({ "not_before" => 1986, "not_after" => 1986, "raw" => "1986 (the edition's imprint)",
                   "class" => "edition" }, parse("f0t").metadata["date"])
    assert_equal 1968, parse("f1g").metadata["edition_year"]
  end

  def test_every_collection_folds_in_the_kind_map
    map = YAML.safe_load_file(File.expand_path("../../config/kind_map.yml", __dir__)).dig("sources", "saga-corpus")
    assert_equal "collection", map["metadata"]
    collections = %w[f0k f0t f1e f1g].map { |id| parse(id).metadata["collection"] }
    assert_equal ["Íslendingasögur I", "Íslendingasögur II", "Heimskringla", "Landnámabók - Sturlubók"], collections
    assert_empty collections - map["map"].keys
  end

  def test_a_header_id_that_disagrees_with_the_file_name_is_a_parse_error
    with_copy do |dir|
      path = File.join(dir, "F0T.xml")
      File.write(path, File.read(path).sub('<idno type="mim">F0T</idno>', '<idno type="mim">F0X</idno>'))
      adapter = Nabu::Adapters::SagaCorpus.new
      assert_raises(Nabu::ParseError) { adapter.parse(adapter.discover(dir).find { |r| r.id == "#{URN}:f0t" }) }
    end
  end

  def test_idempotent_two_parses_are_identical
    view = ->(document) { document.map { |p| [p.urn, p.text, p.annotations] } }
    assert_equal view.call(parse("f1e")), view.call(parse("f1e"))
  end

  # --- store: idempotent double-load -----------------------------------------------------

  def test_loads_idempotently_into_the_store
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "saga-corpus", name: "Saga Corpus",
                                        adapter_class: "Nabu::Adapters::SagaCorpus", license_class: "attribution")
    adapter = Nabu::Adapters::SagaCorpus.new
    first = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: FIXTURES, full: true)
    assert_equal 4, first.added
    assert_equal 0, first.errored
    assert_equal 9, catalog[:passages].count
    second = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: FIXTURES, full: true)
    assert_equal 0, second.errored
    assert_equal 4, second.skipped, "a byte-identical reload skips every document"
    assert_equal 9, catalog[:passages].count
    assert_equal [1], catalog[:passages].distinct.select_map(:revision)
  end

  # --- registry --------------------------------------------------------------------------

  def test_registry_resolves_saga_corpus_unwired_and_frozen
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["saga-corpus"]
    refute_nil entry, "saga-corpus must be registered in config/sources/"
    assert_equal Nabu::Adapters::SagaCorpus, entry.adapter_class
    assert_equal Nabu::Adapters::SagaCorpus.manifest, entry.manifest
    assert_equal "frozen", entry.sync_policy
    refute entry.wired, "wired: false until the first real sync is verified"
  end

  # --- fetch -----------------------------------------------------------------------------

  def test_fetch_downloads_verifies_the_pin_and_maps_the_top_directory
    body = zip_body
    stub_request(:get, ZIP_URL).to_return(status: 200, body: body, headers: { "Content-Type" => "application/zip" })
    Dir.mktmpdir do |dir|
      adapter = Nabu::Adapters::SagaCorpus.new(pin: Digest::SHA256.hexdigest(body))
      report = adapter.fetch(dir)
      assert_equal Digest::SHA256.hexdigest(body), report.sha
      assert File.exist?(File.join(dir, "F0T.xml")), "the zip's 'Saga Corpus/' directory maps onto the workdir"
      assert_equal DOC_URNS, adapter.discover(dir).map(&:id)
      assert_equal 0, adapter.discovery_skips(dir).unrecognized, "the fetch state file is not a grain"
    end
  end

  def test_fetch_rejects_a_sha_drift_loudly
    stub_request(:get, ZIP_URL).to_return(status: 200, body: zip_body, headers: { "Content-Type" => "application/zip" })
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) { Nabu::Adapters::SagaCorpus.new.fetch(dir) }
      assert_match(/pin/, error.message)
      assert_empty Dir.children(dir), "a failed pin never touches the tree"
    end
  end

  private

  def parse(id)
    adapter = Nabu::Adapters::SagaCorpus.new
    adapter.parse(adapter.discover(FIXTURES).find { |r| r.id == "#{URN}:#{id}" })
  end

  def urns(id) = parse(id).map(&:urn)

  def with_copy
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "."), dir)
      yield dir
    end
  end

  # A real-fixture zip shaped like the release: one top directory.
  def zip_body
    Dir.mktmpdir do |staging|
      FileUtils.cp_r(FIXTURES, File.join(staging, "Saga Corpus"))
      zip = File.join(staging, "release.zip")
      Nabu::Shell.run("zip", "-q", "-r", zip, "Saga Corpus", chdir: staging)
      File.binread(zip)
    end
  end
end
