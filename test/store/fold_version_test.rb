# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Nabu::Store::FoldVersion — the query folds the way the store it reads
# was built. A library built before the fold rules changed (fold version
# 1: every nonspacing mark stripped, ĉ folded to c, the old tokenizer)
# answers with the new code exactly as it answered before; a rebuilt one
# (version 2) answers with the new rules. The texts are held upstream
# bytes: the two Tamil lines are Project Madurai lines verbatim
# (pm_etexts/utf8/pmuni0009_03.html line 139, pmuni0979.html line 1235),
# the LANGAS passages as in Query::ColonialSpellingTest, and the two
# Tamil Lexicon entries are fixture files (madras-lexicon/fold-pair).
class FoldVersionTest < Minitest::Test
  include StoreTestDB

  FOLD = Nabu::Store::FoldVersion
  NITI_LINE = "நேரென ஈராறு நீதி நெடும் போகங்"
  NATI_LINE = "தில்லைச் சிதம்பரமும் நதி"
  HUAROCHIRI_2 = "Runa Indio ñiŝqap machunkuna ñawpa pacha qillqakta yaĉanman karqan chayqa, hinantin " \
                 "kawsaŝqankunapaŝ manam kanankamapaŝ chinkaykuq hinachu kanman."
  PAIR = File.join(Nabu::TestSupport.fixtures("madras-lexicon"), "fold-pair")

  def teardown
    Nabu::Normalize.fold_version = Nabu::Normalize::FOLD_VERSION
  end

  # -- the record --------------------------------------------------------

  def test_a_new_file_records_the_current_version_and_an_unrecorded_one_is_legacy
    Dir.mktmpdir do |dir|
      path = File.join(dir, "catalog.sqlite3")
      db = Nabu::Store.connect(path)
      assert_equal Nabu::Normalize::FOLD_VERSION, FOLD.of(db), "a new file is built with the current fold"
      db.create_table(:t) { Integer :a }
      FOLD.record!(db, 0) # a library written before the record existed
      db.disconnect
      db = Nabu::Store.connect(path)
      assert_equal Nabu::Normalize::LEGACY_FOLD_VERSION, FOLD.of(db), "reopening never restamps an old file"
      db.disconnect
    end
  end

  def test_adopting_a_store_sets_the_process_fold
    db = Nabu::Store.connect("sqlite::memory:")
    FOLD.record!(db, 1)
    FOLD.adopt!(db)
    assert Nabu::Normalize.legacy_fold?
    assert_equal "நதி", Nabu::Normalize.search_form("நீதி", language: "ta")
    assert_equal "paca", Nabu::Normalize.search_form("paĉa", language: "qwc")
  end

  # A lost index re-created beside an old catalog (a new file, so stamped
  # current at connect) takes the catalog's version from the indexer: it
  # is derived from the catalog's old-fold index forms.
  def test_an_index_built_from_an_old_catalog_is_old
    catalog = store_test_db
    FOLD.record!(catalog, 1)
    fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
    assert_equal 2, FOLD.of(fulltext)
    Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext)
    assert_equal 1, FOLD.of(fulltext)
    ddl = fulltext[:sqlite_master].where(name: "passages_fts").get(:sql)
    refute_includes ddl, "categories", "the old tokenizer"
  end

  # -- passages search ----------------------------------------------------

  def test_tamil_search_on_an_old_library_answers_as_before
    catalog, fulltext = library(version: 1, passages: tamil_passages)
    assert_equal %w[urn:nabu:madurai:pmuni0009_03:139 urn:nabu:madurai:pmuni0979:1235],
                 search(catalog, fulltext, "நீதி").map(&:urn).sort,
                 "today's answer: நீதி and நதி fold to one word"
    assert_equal 2, search(catalog, fulltext, "நதி").size
  end

  def test_tamil_search_on_a_rebuilt_library_keeps_the_words_apart
    catalog, fulltext = library(version: 2, passages: tamil_passages)
    assert_equal %w[urn:nabu:madurai:pmuni0009_03:139], search(catalog, fulltext, "நீதி").map(&:urn)
    assert_equal %w[urn:nabu:madurai:pmuni0979:1235], search(catalog, fulltext, "நதி").map(&:urn)
    assert_empty search(catalog, fulltext, "நத"), "the word is one token, not cut at its vowel sign"
  end

  # -- the LANGAS variant drop --------------------------------------------

  def test_langas_on_an_old_library_answers_as_before
    catalog, fulltext = library(version: 1, passages: langas_passages)
    assert_equal 3, search(catalog, fulltext, "pacha", source: "langas").size,
                 "today's answer: pacha read as paĉa, folded paca, takes in the paça entries"
    assert_equal 2, search(catalog, fulltext, "paĉa", source: "langas").size, "today's answer: ĉ meets ç"
    assert_equal 1, search(catalog, fulltext, "yaĉanman", source: "langas").size
  end

  def test_langas_on_a_rebuilt_library_keeps_c_circumflex_apart
    catalog, fulltext = library(version: 2, passages: langas_passages)
    assert_equal 1, search(catalog, fulltext, "pacha", source: "langas").size
    assert_empty search(catalog, fulltext, "paĉa", source: "langas")
    assert_equal 1, search(catalog, fulltext, "yaĉanman", source: "langas").size
  end

  # -- dictionary headword keys --------------------------------------------

  def test_define_on_an_old_library_answers_as_before
    catalog = dictionary(version: 1)
    define = define(catalog)
    assert_equal %w[நதி நீதி], define.run("நீதி", limit: nil).map(&:headword).sort,
                 "today's answer: the two share a key"
  end

  def test_define_on_a_rebuilt_library_keeps_the_headwords_apart
    catalog = dictionary(version: 2)
    assert_equal %w[நீதி], define(catalog).run("நீதி", limit: nil).map(&:headword)
    assert_equal %w[நதி], define(catalog).run("நதி", limit: nil).map(&:headword)
  end

  # -- a sync into an old library -------------------------------------------

  # A sync opens the catalog it writes through the CLI's opener, which
  # adopts the catalog's fold: rows re-parsed before the rebuild are
  # folded by the old rules, beside the rows they join, so nothing found
  # before is lost; the rebuild rewrites them all.
  def test_a_sync_into_an_old_library_writes_its_rows_in_the_old_fold
    Dir.mktmpdir do |dir|
      config = Struct.new(:catalog_path).new(File.join(dir, "catalog.sqlite3"))
      cli = Nabu::CLI.new
      db = cli.send(:open_or_create_catalog, config)
      assert_equal Nabu::Normalize::FOLD_VERSION, Nabu::Normalize.fold_version, "a new catalog folds by the new rules"
      FOLD.record!(db, 0)
      db.disconnect
      db = cli.send(:open_or_create_catalog, config)
      assert Nabu::Normalize.legacy_fold?
      passage = Nabu::Passage.new(urn: "urn:nabu:madurai:pmuni0009_03:139", language: "tam", text: NITI_LINE,
                                  sequence: 0)
      assert_includes passage.text_normalized, "நதி", "the old library's own form of நீதி"
      db.disconnect
    end
  end

  private

  def tamil_passages
    [["madurai", "urn:nabu:madurai:pmuni0009_03", "tam", NITI_LINE, "139"],
     ["madurai", "urn:nabu:madurai:pmuni0979", "tam", NATI_LINE, "1235"]]
  end

  def langas_passages
    [["langas", "urn:nabu:langas:59", "qwc", HUAROCHIRI_2, "2"],
     ["langas", "urn:nabu:langas:57", "qwc", "+ Paça.", "3352"],
     ["langas", "urn:nabu:langas:104", "qwc", "Passa,o paça", "2814"]]
  end

  # A catalog and an index built under fold +version+, as a library built
  # by that code would be.
  def library(version:, passages:)
    catalog = store_test_db
    fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
    [catalog, fulltext].each { |db| FOLD.record!(db, version) }
    Nabu::Normalize.with_fold_version(version) do
      passages.each { |slug, doc_urn, language, text, suffix| add(slug, doc_urn, language, text, suffix) }
      Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext)
    end
    [catalog, fulltext]
  end

  def dictionary(version:)
    catalog = store_test_db
    FOLD.record!(catalog, version)
    source = Nabu::Store::Source.create(slug: "madras-lexicon", name: "Tamil Lexicon (University of Madras)",
                                        adapter_class: "Nabu::Adapters::MadrasLexicon", license_class: "nc")
    Nabu::Normalize.with_fold_version(version) do
      Nabu::Store::DictionaryLoader.new(db: catalog, source: source)
                                   .load_from(Nabu::Adapters::MadrasLexicon.new, workdir: PAIR)
    end
    catalog
  end

  def search(catalog, fulltext, query, **)
    Nabu::Query::Search.new(catalog: catalog, fulltext: fulltext).run(query, **)
  end

  def define(catalog)
    Nabu::Query::Define.new(catalog: catalog, lila: nil, form_lemma: nil, verb_lemma: nil, lects: nil)
  end

  def add(slug, doc_urn, language, text, suffix)
    source = Nabu::Store::Source.find(slug: slug) ||
             Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: "open")
    document = Nabu::Store::Document.find(urn: doc_urn) ||
               Nabu::Store::Document.create(source_id: source.id, urn: doc_urn, title: slug, language: language,
                                            content_sha256: "x", revision: 1, withdrawn: false)
    Nabu::Store::Passage.create(
      document_id: document.id, urn: "#{doc_urn}:#{suffix}", sequence: 0, language: language, text: text,
      text_normalized: Nabu::Normalize.search_form(text, language: language),
      content_sha_raw: "x", revision: 1, withdrawn: false
    )
  end
end
