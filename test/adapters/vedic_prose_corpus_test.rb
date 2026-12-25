# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# Nabu::Adapters::VedicProseCorpus — Oliver Hellwig's Vedic Prose Corpus
# (github.com/OliverHellwig/sanskrit, corpus/VPC/): 58 Vedic prose texts and
# commentaries, one sentence per line under the corpus's own citation ids,
# each line's automatic lemmas in a parallel JSON file. One document per
# text, one passage per citation line, the lemmas as SILVER tokens of the
# passage itself; the line-aligned English renderings as -en siblings.
class VedicProseCorpusTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = File.join(Nabu::TestSupport.fixtures("vedic-prose-corpus"), "tree")
  PREFIX = "urn:nabu:vedic-prose-corpus:"

  APGS = "#{PREFIX}apgs".freeze
  DARILA = "#{PREFIX}kauss-darila".freeze
  MAITRU = "#{PREFIX}maitru".freeze
  PB = "#{PREFIX}pb".freeze

  def conformance_adapter = Nabu::Adapters::VedicProseCorpus.new(translations: true)

  def conformance_workdir = FIXTURES

  def conformance_expected_source_id = "vedic-prose-corpus"

  def adapter = conformance_adapter

  # -- discover ---------------------------------------------------------------

  def test_discover_yields_each_text_and_its_line_aligned_translations
    ids = adapter.discover(FIXTURES).map(&:id)
    assert_equal [APGS, "#{APGS}-en", "#{APGS}-en-oldenberg", DARILA, MAITRU,
                  PB, "#{PB}-en", "#{PB}-en-caland"], ids
  end

  def test_without_the_translations_flag_only_the_texts_are_discovered
    ids = Nabu::Adapters::VedicProseCorpus.new.discover(FIXTURES).map(&:id)
    assert_equal [APGS, DARILA, MAITRU, PB], ids
  end

  def test_the_commentary_translations_skip_by_rule
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 1, skips.skipped_by_rule
    assert_match(/1 commentary translation/, skips.notes.join(" "))
    refute(adapter.discover(FIXTURES).any? { |ref| ref.path.include?("Dārila-mt") })
  end

  # -- texts --------------------------------------------------------------------

  def test_a_text_is_one_document_of_its_citation_lines
    document = parse(PB)
    assert_equal "san", document.language
    assert_equal "Pañcaviṃśabrāhmaṇa", document.title
    urns = document.map(&:urn)
    assert_equal "#{PB}:10.4.5", urns.first
    assert_equal "#{PB}:10.5.11", urns.last
    assert_equal 14, urns.size, "16 lines, two of them empty placeholders"
    assert_equal "chandāṃsy evāsyās tṛtīyaṃ trirātraṃ vahanti", document.to_a.last.text
  end

  def test_empty_placeholder_lines_are_counted_never_passages
    document = parse(PB)
    refute(document.any? { |passage| passage.urn.include?("<PB") })
    assert_equal ["<PB 10.5.3>", "<PB 10.5.4>"], document.metadata["empty_lines"]
  end

  def test_each_line_carries_its_lemmas_as_tokens
    passage = parse(PB).find { |p| p.urn == "#{PB}:10.5.11" }
    lemmas = passage.annotations.fetch("tokens").map { |token| token["lemma"] }
    assert_equal %w[chandas eva idam tṛtīya tri rātra vah], lemmas
  end

  def test_lines_after_the_placeholders_pair_with_their_own_lemmas
    passage = parse(PB).find { |p| p.urn == "#{PB}:10.5.5" }
    assert_equal "tejas", passage.annotations.fetch("tokens").first["lemma"]
    assert_equal({ "lines" => 14, "paired" => 14, "unconfirmed" => 0, "text_unpaired" => 0,
                   "lemma_unpaired" => 0 }, parse(PB).metadata["lemma_pairing"])
  end

  def test_a_repeated_citation_mints_an_occurrence_suffix
    urns = parse(APGS).map(&:urn)
    assert_includes urns, "#{APGS}:1.1"
    assert_includes urns, "#{APGS}:1.1#2"
    assert_equal urns.uniq, urns
  end

  def test_header_metadata_section_twin_and_date
    metadata = parse(PB).metadata
    assert_equal "Caland", metadata["edition"]
    assert_equal "M. Kümmel, A. Griffiths, M. Kobayashi", metadata["data_entry"]
    assert_equal "Brahmana texts", metadata["section"]
    assert_equal({ "value" => "Brahmana texts", "raw" => "Brahmana texts" }, metadata.dig("facets", "genre"))
    assert_equal({ "title" => "Pañcaviṃśabrāhmaṇa", "text_id" => 435 }, metadata["dcs_twin"])
    date = metadata.fetch("date")
    assert_equal [-1000, -1, "composition"], [date["not_before"], date["not_after"], date["class"]]
    assert_match(/first millennium BCE/, date["raw"])
  end

  def test_a_text_the_gold_corpus_lacks_names_no_twin
    assert_nil parse(MAITRU).metadata["dcs_twin"]
  end

  def test_a_commentary_names_its_author_and_root_text_and_carries_no_vedic_date
    metadata = parse(DARILA).metadata
    assert_equal "Dārila", metadata["author"]
    assert_equal "Kauśikasūtra", metadata["comments_on"]
    assert_equal "Grhya commentaries", metadata["section"]
    assert_nil metadata["date"], "the corpus readme's era is Vedic prose, not its medieval commentaries"
    assert_equal({ "title" => "Kauśikasūtradārilabhāṣya", "text_id" => 256 }, metadata["dcs_twin"])
    assert_equal "#{DARILA}:1.1.1.[1]", parse(DARILA).first.urn
  end

  # -- translations ---------------------------------------------------------------

  def test_the_mt_rendering_is_the_en_sibling_keyed_by_citation
    document = parse("#{PB}-en")
    assert_equal "eng", document.language
    assert_equal "translation", document.metadata["kind"]
    assert_equal "mt", document.metadata["translation"]
    assert_includes document.map(&:urn), "#{PB}-en:10.5.5"
    refute(document.any? { |passage| passage.annotations.key?("tokens") })
  end

  def test_a_named_translation_is_its_own_sibling
    document = parse("#{PB}-en-caland")
    assert_equal "Caland", document.metadata["translation"]
    assert_equal "#{PB}-en-caland:4.1.1", document.first.urn
  end

  def test_an_identical_repeated_translation_line_is_dropped_and_counted
    Dir.mktmpdir("nabu-vpc-repeat") do |root|
      FileUtils.cp_r(File.join(FIXTURES, "."), root)
      path = File.join(root, "corpus", "VPC", "Grhya texts", "translation", "ĀpGS-mt.txt")
      first = File.readlines(path).first
      File.write(path, File.read(path) + first)
      ref = Nabu::Adapters::VedicProseCorpus.new(translations: true).discover(root).find { |r| r.id == "#{APGS}-en" }
      document = Nabu::Adapters::VedicProseCorpus.new(translations: true).parse(ref)
      assert_equal 10, document.count
      assert_equal 1, document.metadata["repeated_lines"]
    end
  end

  # -- store ------------------------------------------------------------------------

  def test_loads_idempotently_into_the_store
    db = store_test_db
    source = create_source
    first = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal 8, first.added
    assert_equal 0, first.errored
    count = db[:passages].count
    second = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal 0, second.errored
    assert_equal count, db[:passages].count
    assert_equal [1], db[:passages].distinct.select_map(:revision)
  ensure
    db&.disconnect
  end

  def test_lemma_rows_index_as_silver_in_san
    db = store_test_db
    Nabu::Store::Loader.new(db: db, source: create_source).load_from(adapter, workdir: FIXTURES)
    fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
    Nabu::Store::Indexer.rebuild!(catalog: db, fulltext: fulltext,
                                  lemma_tiers: { "vedic-prose-corpus" => "silver" })
    rows = fulltext[Nabu::Store::Indexer::LEMMA_TABLE]
    assert_equal ["silver"], rows.select_map(:tier).uniq
    assert_equal ["san"], rows.select_map(:language).uniq
    assert_includes rows.select_map(:lemma_raw), "rātra"
  ensure
    fulltext&.disconnect
    db&.disconnect
  end

  # -- fetch: a sparse cone of the repository (local git, no network) ---------------

  def test_fetch_sparse_clones_only_the_vpc_cone
    Dir.mktmpdir("nabu-vpc-fetch") do |root|
      upstream = File.join(root, "upstream")
      FileUtils.mkdir_p(upstream)
      Nabu::Shell.run("git", "init", "-q", upstream)
      FileUtils.cp_r(File.join(FIXTURES, "corpus"), upstream)
      FileUtils.mkdir_p(File.join(upstream, "corpus", "GRETIL"))
      File.write(File.join(upstream, "corpus", "GRETIL", "readme.md"), "gretil")
      FileUtils.mkdir_p(File.join(upstream, "dcs", "data"))
      File.write(File.join(upstream, "dcs", "data", "readme.md"), "dcs")
      Nabu::Shell.run("git", "-C", upstream, "add", ".")
      Nabu::Shell.run("git", "-C", upstream, "-c", "user.email=test@test", "-c", "user.name=test",
                      "commit", "-q", "-m", "seed")
      fetcher = adapter
      fetcher.define_singleton_method(:repo_url) { upstream }
      work = File.join(root, "canonical")
      report = fetcher.fetch(work)
      assert_match(/\A[0-9a-f]{40}\z/, report.sha)
      assert File.file?(File.join(work, "corpus", "VPC", "readme.md"))
      refute File.exist?(File.join(work, "corpus", "GRETIL")), "the GRETIL texts are outside the cone"
      refute File.exist?(File.join(work, "dcs")), "the DCS data is outside the cone"
      assert_equal 8, fetcher.discover(work).count
      assert_match(/4 texts, 4 lemma files, 5 translations/, report.notes)
    end
  end

  # -- registry ---------------------------------------------------------------------

  def test_registry_row_is_wired_and_carries_the_posture
    entry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))["vedic-prose-corpus"]
    refute_nil entry
    assert entry.wired, "wired after the verified first sync"
    assert_equal "silver", entry.lemma_tier
    assert entry.translations
    assert_equal "nc", entry.manifest.license_class
    assert_match(/no licence stated/i, entry.manifest.license)
  end

  private

  def parse(urn)
    ref = adapter.discover(FIXTURES).find { |r| r.id == urn } || flunk("no ref #{urn}")
    adapter.parse(ref)
  end

  def create_source
    Nabu::Store::Source.create(
      slug: "vedic-prose-corpus", name: "Vedic Prose Corpus",
      adapter_class: "Nabu::Adapters::VedicProseCorpus", license_class: "nc"
    )
  end
end
