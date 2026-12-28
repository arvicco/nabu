# frozen_string_literal: true

require "json"
require "test_helper"
require "tmpdir"

# Query::HeldLanguage — a search by a language the library holds no text
# in reads the language it descends from, by the registry's parent edge
# (the verbatim fixture copy of canonical/nabu-lects: bo → bod, Tibetan,
# whose parent is xct, Classical Tibetan), and says so. A language with
# text of its own is never widened.
class HeldLanguageTest < Minitest::Test
  include StoreTestDB

  CHOS = "ཆོས་ཀྱི་རྒྱལ་པོ།"

  def setup
    @catalog = store_test_db
  end

  def teardown
    @catalog.disconnect
  end

  def add(catalog, slug, urn, language, text)
    source = catalog[:sources].where(slug: slug).get(:id) ||
             catalog[:sources].insert(slug: slug, name: slug, adapter_class: "X", license_class: "open")
    document = catalog[:documents].insert(source_id: source, urn: urn, title: slug, language: language,
                                          content_sha256: urn, revision: 1, withdrawn: false)
    catalog[:passages].insert(document_id: document, urn: "#{urn}:1", sequence: 0, language: language, text: text,
                              text_normalized: Nabu::Normalize.search_form(text, language: language),
                              content_sha_raw: urn, revision: 1, withdrawn: false, annotations_json: "{}")
  end

  def test_bo_reads_classical_tibetan_when_no_modern_tibetan_text_is_held
    add(@catalog, "kangyur", "urn:x:k", "xct", CHOS)
    fallback = Nabu::Query::HeldLanguage.fallback(@catalog, "bo")
    assert_equal "xct", fallback.code
    assert_equal "no text is filed under Tibetan (bo); searched Classical Tibetan (xct), " \
                 "the language Tibetan descends from", fallback.note
    assert_equal "xct", Nabu::Query::HeldLanguage.fallback(@catalog, "tib").code
  end

  def test_a_language_with_text_of_its_own_is_never_widened
    add(@catalog, "kangyur", "urn:x:k", "xct", CHOS)
    add(@catalog, "modern", "urn:x:m", "bod", CHOS)
    assert_nil Nabu::Query::HeldLanguage.fallback(@catalog, "bo")
    assert_nil Nabu::Query::HeldLanguage.fallback(@catalog, "xct")
  end

  def test_no_ancestor_text_means_no_fallback
    assert_nil Nabu::Query::HeldLanguage.fallback(@catalog, "bo")
    assert_nil Nabu::Query::HeldLanguage.fallback(@catalog, "zzz")
    assert_nil Nabu::Query::HeldLanguage.fallback(@catalog, nil)
  end

  # A family is never a language's text: Old Tibetan's parent is the
  # Bodish family, so an Old Tibetan search with nothing held stays empty.
  def test_a_family_parent_is_never_searched_instead
    add(@catalog, "kangyur", "urn:x:k", "xct", CHOS)
    assert_nil Nabu::Query::HeldLanguage.fallback(@catalog, "otb")
  end
end

# The reader's task as typed: `search ཆོས --lang bo`.
class HeldLanguageCliTest < Minitest::Test
  def run_cli(argv)
    status = nil
    out, err = capture_io do
      Nabu::CLI.start(argv)
    rescue SystemExit => e
      status = e.status
    end
    [out, err, status]
  end

  def with_library
    Dir.mktmpdir("nabu-held-language") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, "# none\n")
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: sources, config_path: File.join(root, "config", "nabu.yml"))
      FileUtils.mkdir_p(config.db_dir)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      HeldLanguageTest.allocate.add(catalog, "kangyur", "urn:x:k", "xct", HeldLanguageTest::CHOS)
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext, alignments: nil)
      fulltext.disconnect
      catalog.disconnect
      original = Nabu::Config.method(:load)
      Nabu::Config.define_singleton_method(:load) { |*, **| config }
      begin
        yield
      ensure
        Nabu::Config.define_singleton_method(:load, original)
      end
    end
  end

  def test_search_by_bo_finds_the_classical_tibetan_text_and_says_so
    with_library do
      out, _err, status = run_cli(["search", "ཆོས", "--lang", "bo"])
      assert_nil status
      assert_match(/^no text is filed under Tibetan \(bo\); searched Classical Tibetan \(xct\)/, out)
      assert_match(/^urn:x:k:1 \[xct\]/, out)
    end
  end
end

# The assistant's side: nabu_search with lang bo answers the same hits and
# names the fallback in `language_note`.
class HeldLanguageToolTest < Minitest::Test
  include StoreTestDB

  def test_the_tool_reads_classical_tibetan_for_bo_and_says_so
    catalog = store_test_db
    fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
    HeldLanguageTest.allocate.add(catalog, "kangyur", "urn:x:k", "xct", HeldLanguageTest::CHOS)
    Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext)
    result = Nabu::MCP::Tools.new(catalog: catalog, fulltext: fulltext)
                             .call("nabu_search", { "query" => "ཆོས", "lang" => "bo" })
    payload = JSON.parse(result[:content].fetch(0).fetch(:text))
    assert_equal(["urn:x:k:1"], payload.fetch("matches").map { |hit| hit.fetch("urn") })
    assert_match(/\Ano text is filed under Tibetan \(bo\); searched Classical Tibetan/, payload.fetch("language_note"))
  ensure
    fulltext&.disconnect
  end
end
