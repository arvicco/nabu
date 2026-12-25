# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# Nabu::Adapters::Oedt — the Old English Dependency Treebank of the Nerthus
# Project (Universidad de La Rioja), as published on Hugging Face
# (Nerthus-Project/UD_Old_English-OEDT): about 55,000 words of Old English
# prose in Universal Dependencies annotation, shipped as CoNLL-U rows inside
# semicolon-separated CSV files. One document per text (Orosius, Mark,
# Ælfric's Catholic Homilies I, the Chronicle A and E, the Laws, the
# Benedictine Rule, Boethius, the Martyrology), one passage per sentence,
# read through the shared CoNLL-U reader. Gold lemmas: "Lemmas: manual
# native" (the UD release metadata).
class OedtTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = File.join(Nabu::TestSupport.fixtures("oedt"), "tree")
  PREFIX = "urn:nabu:oedt:"

  def conformance_adapter = Nabu::Adapters::Oedt.new

  def conformance_workdir = FIXTURES

  def conformance_expected_source_id = "oedt"

  def adapter = conformance_adapter

  def test_discover_yields_one_document_per_text_division
    ids = adapter.discover(FIXTURES).map { |ref| ref.id.delete_prefix(PREFIX) }
    assert_equal %w[aehom1 asca asce beru boet laws mark mart oros], ids
  end

  def test_the_plain_text_files_skip_by_rule
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 1, skips.skipped_by_rule
    assert_match(/plain-text/, skips.notes.join(" "))
  end

  def test_sentences_of_all_three_splits_gather_in_citation_order
    document = parse("mark")
    assert_equal "ang", document.language
    assert_equal "Gospel of Mark", document.title
    assert_equal(%w[MARK.001.001.001 MARK.001.002.001 MARK.001.002.002 MARK.006.045.001],
                 document.map { |passage| passage.urn.delete_prefix("#{PREFIX}mark:") })
    assert_equal({ "train" => 3, "dev" => 2 }, document.metadata["splits"], "upstream rows, the repeat included")
  end

  def test_an_identical_repeated_sentence_is_dropped_and_counted
    assert_equal 1, parse("mark").metadata["repeated_sentences"]
  end

  def test_a_differing_repeat_takes_an_occurrence_suffix
    urns = parse("oros").map(&:urn)
    assert_includes urns, "#{PREFIX}oros:OROS.001.029.001"
    assert_includes urns, "#{PREFIX}oros:OROS.001.029.001#2"
  end

  def test_the_doubled_sent_id_prefix_is_read_through
    assert_equal ["#{PREFIX}beru:BERU.002.009.004"], parse("beru").map(&:urn)
  end

  def test_lemmas_are_headwords_and_the_raw_cell_rides_in_misc
    tokens = parse("asca").first.annotations.fetch("tokens")
    to = tokens.find { |token| token["form"] == "to" }
    assert_equal "tō", to["lemma"]
    assert_match(/LemmaRaw=tō ‘to, into’ \(PREP\)/, to["misc"])
    her = tokens.find { |token| token["form"] == "Her" }
    assert_equal "hēr", her["lemma"]
    refute_match(/LemmaRaw/, her["misc"].to_s, "a bare headword needs no raw copy")
  end

  def test_the_headword_fold
    fold = Nabu::Adapters::Oedt.method(:headword)
    assert_equal "tō", fold.call("tō ‘to, into’ (PREP)")
    assert_equal "and", fold.call("and 'and' (CONJ)")
    assert_equal "se-sēo-ðæt", fold.call("se-sēo-ðæt (DEM)")
    assert_equal "timbran", fold.call("timbran(ge)")
    assert_equal "gēar", fold.call("gēar ")
    assert_equal "bēon/wesan/sēon", fold.call("bēon/wesan/sēon ‘to be’")
    assert_equal "and", fold.call("and·'and'")
    assert_equal "ōðer", fold.call("ōðer ‘one of two’(NUM)")
    assert_equal ",", fold.call(",")
    assert_equal "_", fold.call("")
  end

  def test_the_english_rides_as_a_translation
    passage = parse("laws").first
    assert_match(/every man shall abide carefully by his oath/, passage.annotations.dig("translations", "text_en"))
  end

  def test_the_laws_gather_their_codes_and_twins_are_named
    metadata = parse("laws").metadata
    assert_equal ["LAWSAF"], metadata["text_codes"]
    assert_includes metadata["twins"], "urn:nabu:ycoe:colawaf.o2"
    assert_includes parse("oros").metadata["twins"], "urn:nabu:ycoe:coorosiu.o2"
  end

  def test_loads_idempotently_into_the_store
    db = store_test_db
    source = create_source
    first = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal 9, first.added
    assert_equal 0, first.errored
    assert_equal 16, db[:passages].count, "17 sentence blocks, one identical repeat dropped"
    second = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal 0, second.errored
    assert_equal 16, db[:passages].count
    assert_equal [1], db[:passages].distinct.select_map(:revision)
  ensure
    db&.disconnect
  end

  def test_lemma_rows_index_as_gold_in_ang
    db = store_test_db
    Nabu::Store::Loader.new(db: db, source: create_source).load_from(adapter, workdir: FIXTURES)
    fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
    Nabu::Store::Indexer.rebuild!(catalog: db, fulltext: fulltext)
    rows = fulltext[Nabu::Store::Indexer::LEMMA_TABLE]
    assert_equal ["gold"], rows.select_map(:tier).uniq
    assert_includes rows.where(language: "ang").select_map(:lemma_raw), "fēran"
  ensure
    fulltext&.disconnect
    db&.disconnect
  end

  def test_fetch_clones_the_dataset_repo
    Dir.mktmpdir("nabu-oedt-fetch") do |root|
      upstream = File.join(root, "upstream")
      FileUtils.cp_r(FIXTURES, upstream)
      Nabu::Shell.run("git", "init", "-q", upstream)
      Nabu::Shell.run("git", "-C", upstream, "add", ".")
      Nabu::Shell.run("git", "-C", upstream, "-c", "user.email=test@test", "-c", "user.name=test",
                      "commit", "-q", "-m", "seed")
      fetcher = adapter
      fetcher.define_singleton_method(:repo_url) { upstream }
      report = fetcher.fetch(File.join(root, "canonical"))
      assert_match(/\A[0-9a-f]{40}\z/, report.sha)
      assert_equal 9, fetcher.discover(File.join(root, "canonical")).count
    end
  end

  def test_registry_row_is_wired
    entry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))["oedt"]
    refute_nil entry
    assert entry.wired, "wired after the verified first sync"
    assert_equal "gold", entry.lemma_tier
    assert_equal "attribution", entry.manifest.license_class
    assert_match(/CC BY-SA 4\.0/, entry.manifest.license)
  end

  private

  def parse(slug)
    ref = adapter.discover(FIXTURES).find { |r| r.id == "#{PREFIX}#{slug}" } || flunk("no ref #{slug}")
    adapter.parse(ref)
  end

  def create_source
    Nabu::Store::Source.create(slug: "oedt", name: "OEDT", adapter_class: "Nabu::Adapters::Oedt",
                               license_class: "attribution")
  end
end
