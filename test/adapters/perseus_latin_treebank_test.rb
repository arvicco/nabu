# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# Nabu::Adapters::PerseusLatinTreebank: the Latin Dependency Treebank 2.1
# of the Perseus AGLDT (github.com/PerseusDL/treebank_data, v2.1/Latin) —
# hand-annotated lemma, morphology and dependency trees of twelve Latin
# works, one document per file, one passage per sentence, gold. The Greek
# files of the same release are skipped by rule. Fixtures: trimmed real
# v2.1 files, test/fixtures/perseus-latin-treebank/README.md.
class PerseusLatinTreebankTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("perseus-latin-treebank")
  CAESAR = "urn:cts:latinLit:phi0448.phi001.perseus-lat1.tb"
  TACITUS = "urn:cts:latinLit:phi1351.phi005.perseus-lat1.tb"
  VULGATE = "urn:cts:greekLit:tlg0031.tlg027.perseus-lat1.tb"

  def conformance_adapter = Nabu::Adapters::PerseusLatinTreebank.new

  def conformance_workdir = FIXTURES

  def conformance_expected_source_id = "perseus-latin-treebank"

  def adapter = conformance_adapter

  def document(urn)
    ref = adapter.discover(FIXTURES).find { _1.id == urn } || flunk("no ref #{urn}")
    adapter.parse(ref)
  end

  # -- discover and the skipped Greek ----------------------------------------------------

  def test_discover_yields_the_latin_files_by_their_treebank_cts_urn
    assert_equal [VULGATE, CAESAR, TACITUS], adapter.discover(FIXTURES).map(&:id), "sorted by urn"
  end

  def test_the_greek_files_are_skipped_by_rule
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 1, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert_match(/1 Greek treebank file .*ud.*GLAUx/, skips.notes.join)
  end

  # -- documents ---------------------------------------------------------------------------

  def test_documents_are_latin_gold_trees_with_the_readme_work
    caesar = document(CAESAR)
    assert_equal "lat", caesar.language
    assert_equal "Caesar — Commentarii de Bello Gallico", caesar.title
    assert_equal 4, caesar.passages.size
    meta = caesar.metadata
    assert_equal "phi0448.phi001", meta["cts_work"]
    assert_equal "urn:cts:latinLit:phi0448.phi001", meta["work_urn"]
    assert_equal "Caesar", meta["author"]
    assert_equal "2.1-2.3; 2.5; 2.7; 2.9; 2.14-2.18; 2.32-2.33", meta["extent"]
    assert_equal "Gaius Iulius Caesar", meta["bibl_author"]
    assert_equal "T. Rice Holmes", meta["editor"]
    assert_equal "aldt", meta["annotation_format"]
    assert_includes meta["annotators"], "Tufts students — annotators of the text"
  end

  # Upstream's own catalogue (the Latin README) names the Tacitus file
  # Historiae 1.1-21; its biblStruct says "Annales" (the PHI number is the
  # Annales'). The README's work rides as the title, the header verbatim.
  def test_the_readme_names_the_work_where_the_header_misnames_it
    tacitus = document(TACITUS)
    assert_equal "Tacitus — Historiae", tacitus.title
    assert_equal "Annales", tacitus.metadata["bibl_title"]
  end

  def test_the_edition_imprint_year_dates_a_prose_work
    assert_equal({ "not_before" => 1914, "not_after" => 1914, "raw" => "1914 (T. Rice Holmes, Oxford)",
                   "class" => "edition" }, document(CAESAR).metadata["date"])
    refute document(VULGATE).metadata.key?("date"), "the Vulgate file names no edition year"
  end

  def test_the_poets_take_the_mqdq_era_class_of_their_work
    date = Nabu::Adapters::PerseusLatinTreebank.date_for("phi0690.phi003", {})
    assert_equal({ "not_before" => -44, "not_after" => 37, "raw" => "3 aetas Augusti et Tiberii",
                   "class" => "composition" }, date)
  end

  def test_every_held_work_is_in_the_readme_table_and_four_are_unrevised
    works = Nabu::Adapters::PerseusLatinTreebank::WORKS
    assert_equal 12, works.size
    assert_equal %w[phi0631.phi001 phi0959.phi006 phi0972.phi001 tlg0031.tlg027],
                 works.select { |_id, work| work[:enclitics_precede] }.keys.sort
  end

  def test_the_unrevised_vulgate_joins_its_bare_que_to_the_following_word
    tokens = [{ "form" => "quia" }, { "form" => "que", "lemma" => "que1" }, { "form" => "ne", "lemma" => "ne1" },
              { "form" => "frigidus" }]
    assert_equal "quia neque frigidus", Nabu::Adapters::AgdtXmlParser.surface(tokens, enclitics_precede: true)
  end

  def test_passages_carry_the_sentence_id_the_citation_and_the_text
    passage = document(VULGATE).passages.find { _1.urn == "#{VULGATE}:13" }
    assert_equal "' quod vides scribe in libro et mitte septem ecclesiis:", passage.text
    assert_equal "1", passage.annotations["citation"]
  end

  def test_a_file_in_another_language_is_a_parse_error
    Dir.mktmpdir do |dir|
      path = File.join(dir, "v2.1", "Latin", "texts", "x.xml")
      FileUtils.mkdir_p(File.dirname(path))
      FileUtils.cp(File.join(FIXTURES, "v2.1", "Greek", "texts", "tlg0540.tlg015.perseus-grc1.tb.xml"), path)
      ref = adapter.discover(dir).first
      assert_raises(Nabu::ParseError) { adapter.parse(ref) }
    end
  end

  # -- store: gold lemmas end to end ---------------------------------------------------------

  def test_loads_idempotently_and_indexes_gold_lemmas
    db = store_test_db
    source = Nabu::Store::Source.create(slug: "perseus-latin-treebank", name: "x",
                                        adapter_class: "Nabu::Adapters::PerseusLatinTreebank",
                                        license_class: "attribution")
    first = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal [3, 0], [first.added, first.errored]
    assert_equal 13, db[:passages].count
    second = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal 3, second.skipped
    assert_equal [1], db[:passages].distinct.select_map(:revision)

    fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
    Nabu::Store::Indexer.rebuild!(catalog: db, fulltext: fulltext, lemma_tiers: {})
    rows = fulltext[Nabu::Store::Indexer::LEMMA_TABLE]
    assert_equal ["gold"], rows.select_map(:tier).uniq
    assert_equal ["lat"], rows.select_map(:language).uniq
    lemmas = rows.select_map(:lemma_raw)
    assert_includes lemmas, "sum"
    assert_includes lemmas, "que"
    refute_includes lemmas, "comma1"
    hits = Nabu::Query::LemmaSearch.new(catalog: db, fulltext: fulltext).run("Caesar")
    assert_equal ["#{CAESAR}:1"], hits.map(&:urn)
  ensure
    fulltext&.disconnect
    db&.disconnect
  end

  def test_the_postag_decodes_through_the_morph_facade
    token = document(CAESAR).passages.first.annotations["tokens"][1]
    features = Nabu::Query::MorphFacets.readings(token, source: "perseus-latin-treebank").first
    assert_equal({ "person" => ["3"], "number" => ["sing"], "tense" => ["impf"], "mood" => ["sub"],
                   "voice" => ["act"] },
                 features.slice("person", "number", "tense", "mood", "voice"))
  end

  # -- fetch (local git only) ----------------------------------------------------------------------

  def test_fetch_sparse_clones_only_the_latin_cone
    Dir.mktmpdir("nabu-ldt-fetch") do |root|
      upstream = File.join(root, "upstream")
      build_upstream_repo(upstream)
      work = File.join(root, "canonical")
      ldt = adapter
      ldt.define_singleton_method(:repo_url) { upstream }
      report = ldt.fetch(work)
      assert_match(/\A[0-9a-f]{40}\z/, report.sha)
      assert File.file?(File.join(work, "v2.1", "Latin", "texts", "phi0448.phi001.perseus-lat1.tb.xml"))
      assert File.file?(File.join(work, "README.md")), "the licence statement is in the cone"
      refute File.exist?(File.join(work, "v2.1", "Greek")), "the Greek half never materializes"
      refute File.exist?(File.join(work, "v1.6")), "older releases never materialize"
      assert_equal 3, ldt.discover(work).count
    end
  end

  private

  def build_upstream_repo(upstream)
    FileUtils.mkdir_p(upstream)
    Nabu::Shell.run("git", "init", "-q", upstream)
    FileUtils.cp_r(File.join(FIXTURES, "v2.1"), upstream)
    File.write(File.join(upstream, "README.md"), "repo readme (in the cone)")
    FileUtils.mkdir_p(File.join(upstream, "v1.6"))
    File.write(File.join(upstream, "v1.6", "old.xml"), "outside the cone")
    Nabu::Shell.run("git", "-C", upstream, "add", ".")
    Nabu::Shell.run("git", "-C", upstream, "-c", "user.email=test@test", "-c", "user.name=test", "commit", "-q",
                    "-m", "seed")
  end
end
