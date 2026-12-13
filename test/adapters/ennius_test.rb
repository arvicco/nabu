# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# Nabu::Adapters::Ennius: Quintus Ennius opera omnia (CIRCSE, LiLa) —
# every fragment of Ennius, lemmatized and part-of-speech tagged by hand,
# one document per subcorpus file, one passage per fragment under the
# corpus's own fragment number. The LiLa RDF of the same texts (ttl/) is
# skipped by rule. Fixtures: trimmed real files, test/fixtures/ennius/README.md.
class EnniusTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("ennius")
  ANNALES = "urn:nabu:ennius:annales"
  COMEDIES = "urn:nabu:ennius:comoediarumFragmenta"
  SATURA = "urn:nabu:ennius:satura"

  def conformance_adapter = Nabu::Adapters::Ennius.new

  def conformance_workdir = FIXTURES

  def conformance_expected_source_id = "ennius"

  def adapter = conformance_adapter

  def document(urn)
    ref = adapter.discover(FIXTURES).find { _1.id == urn } || flunk("no ref #{urn}")
    adapter.parse(ref)
  end

  # -- discover and the skipped RDF -------------------------------------------------------

  def test_discover_yields_one_document_per_subcorpus_by_its_doc_id
    assert_equal [ANNALES, COMEDIES, SATURA], adapter.discover(FIXTURES).map(&:id)
  end

  def test_the_rdf_files_are_skipped_by_rule
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 1, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert_match(/1 LiLa RDF file .*same texts/, skips.notes.join)
  end

  # -- documents ------------------------------------------------------------------------------

  def test_documents_are_ennius_works_in_old_latin
    annales = document(ANNALES)
    assert_equal "lat", annales.language
    assert_equal "Quintus Ennius — Annales", annales.title
    meta = annales.metadata
    assert_equal "Quintus Ennius", meta["author"]
    assert_equal "Annales", meta["work"]
    assert_equal "annales", meta["doc_id"]
    assert_equal "http://lila-erc.eu/data/authors/id/a174", meta["author_uri"]
    assert_equal "Fragments from Annales", meta["source_description"]
    assert_nil annales.license_override, "the source class (nc) governs"
  end

  # The author's life — Ennius, 239–169 BCE — is the composition date.
  def test_every_work_dates_by_the_authors_life
    expected = { "not_before" => -239, "not_after" => -169, "raw" => "Quintus Ennius (239–169 BCE)",
                 "class" => "composition" }
    [ANNALES, COMEDIES, SATURA].each { |urn| assert_equal expected, document(urn).metadata["date"], urn }
  end

  def test_fragments_are_passages_cited_by_their_number
    annales = document(ANNALES)
    assert_equal 29, annales.passages.size
    first = annales.passages.first
    assert_equal "#{ANNALES}:001", first.urn
    assert_equal "Musae, quae pedibus magnum pulsatis Olumpum,", first.text
    assert_equal "Liber 1, Fr. 001", first.annotations["citation"]
    assert_equal %w[Caupuncula Pancratiastes], document(COMEDIES).passages.map { _1.annotations["work"] }.uniq
    assert_equal(%w[700 701 702], document(SATURA).passages.map { _1.annotations["fragment"] })
  end

  def test_the_upstream_kind_key_rides_for_the_kind_fold
    assert_equal(%w[annales comoediarumFragmenta satura],
                 adapter.discover(FIXTURES).map { adapter.parse(_1).metadata["doc_id"] })
  end

  # -- store: gold lemmas end to end ---------------------------------------------------------

  def test_loads_idempotently_and_indexes_gold_lemmas
    db = store_test_db
    source = Nabu::Store::Source.create(slug: "ennius", name: "x", adapter_class: "Nabu::Adapters::Ennius",
                                        license_class: "nc")
    first = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal [3, 0], [first.added, first.errored]
    assert_equal 29 + 4 + 3, db[:passages].count
    second = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal 3, second.skipped
    assert_equal [1], db[:passages].distinct.select_map(:revision)

    fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
    Nabu::Store::Indexer.rebuild!(catalog: db, fulltext: fulltext, lemma_tiers: {})
    rows = fulltext[Nabu::Store::Indexer::LEMMA_TABLE]
    assert_equal ["gold"], rows.select_map(:tier).uniq
    assert_equal ["lat"], rows.select_map(:language).uniq
    lemmas = rows.select_map(:lemma_raw)
    assert_includes lemmas, "lacrimo"
    refute_includes lemmas, "?"
  ensure
    fulltext&.disconnect
    db&.disconnect
  end

  # -- fetch (local git only) ------------------------------------------------------------------

  def test_fetch_sparse_clones_only_the_conllu_cone
    Dir.mktmpdir("nabu-ennius-fetch") do |root|
      upstream = File.join(root, "upstream")
      build_upstream_repo(upstream)
      work = File.join(root, "canonical")
      ennius = adapter
      ennius.define_singleton_method(:repo_url) { upstream }
      report = ennius.fetch(work)
      assert_match(/\A[0-9a-f]{40}\z/, report.sha)
      assert File.file?(File.join(work, "conllu_documents", "Annales.conllu"))
      assert File.file?(File.join(work, "README.md")), "the licence statement is in the cone"
      refute File.exist?(File.join(work, "ttl")), "the RDF never materializes"
      assert_equal 3, ennius.discover(work).count
    end
  end

  private

  def build_upstream_repo(upstream)
    FileUtils.mkdir_p(upstream)
    Nabu::Shell.run("git", "init", "-q", upstream)
    FileUtils.cp_r(File.join(FIXTURES, "conllu_documents"), upstream)
    FileUtils.cp_r(File.join(FIXTURES, "ttl"), upstream)
    File.write(File.join(upstream, "README.md"), "repo readme (in the cone)")
    Nabu::Shell.run("git", "-C", upstream, "add", ".")
    Nabu::Shell.run("git", "-C", upstream, "-c", "user.email=test@test", "-c", "user.name=test", "commit", "-q",
                    "-m", "seed")
  end
end
