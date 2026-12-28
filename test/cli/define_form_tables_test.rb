# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# `nabu define` over the precompiled form tables (Query::FormTables): the
# LiLa variant fallback answers the same with or without the table, and
# the card says so in one line when it had to read the dump whole.
class DefineFormTablesTest < Minitest::Test
  LILA_FIXTURE = File.join(Nabu::TestSupport.fixtures("lila"), "rdf", "lemmaBank.ttl")
  LIGRE_FIXTURE = File.join(Nabu::TestSupport.fixtures("ligre"), "ttl", "ligre_lemmabank.ttl")

  def run_cli(argv)
    status = nil
    out, err = capture_io do
      Nabu::CLI.start(argv)
    rescue SystemExit => e
      status = e.status
    end
    [out, err, status]
  end

  def with_config(config)
    original = Nabu::Config.method(:load)
    Nabu::Config.define_singleton_method(:load) { |*, **| config }
    yield
  ensure
    Nabu::Config.define_singleton_method(:load, original)
  end

  # A catalog holding one Latin entry (the LiLa canonical eclipsans) and a
  # canonical tree holding the LiLa dump.
  def with_library
    Dir.mktmpdir("nabu-form-tables") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, "# none\n")
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: sources, config_path: File.join(root, "config", "nabu.yml"))
      FileUtils.mkdir_p(config.db_dir)
      FileUtils.mkdir_p(File.join(config.canonical_dir, "lila", "rdf"))
      FileUtils.cp(LILA_FIXTURE, File.join(config.canonical_dir, "lila", "rdf", "lemmaBank.ttl"))
      FileUtils.mkdir_p(File.join(config.canonical_dir, "ligre", "ttl"))
      FileUtils.cp(LIGRE_FIXTURE, File.join(config.canonical_dir, "ligre", "ttl", "ligre_lemmabank.ttl"))
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      source = catalog[:sources].insert(slug: "shelf", name: "Shelf", adapter_class: "X",
                                        license_class: "attribution")
      dict = catalog[:dictionaries].insert(source_id: source, slug: "test-lat", title: "Test Latin",
                                           language: "lat")
      catalog[:dictionary_entries].insert(
        dictionary_id: dict, entry_id: "eclipsans", urn: "urn:nabu:dict:test-lat:eclipsans", key_raw: "eclipsans",
        headword: "eclipsans", headword_folded: Nabu::Normalize.search_form("eclipsans", language: "lat"),
        gloss: "eclipsing", body: "eclipsans body", content_sha256: "x", withdrawn: false
      )
      catalog.disconnect
      with_config(config) { yield config }
    end
  end

  def test_without_the_table_the_card_answers_and_names_the_whole_file_read
    with_library do
      out, _err, status = run_cli(%w[define eclypsans])
      assert_nil status
      assert_match(/via LiLa: eclypsans → eclipsans/, out)
      assert_includes out, "note: #{Nabu::Query::FormTables.fallback_hint('lat', :unbuilt)}"
    end
  end

  def test_with_the_table_built_the_card_answers_the_same_without_the_note
    with_library do |config|
      Nabu::Query::FormTables.ensure!(path: config.form_tables_path, canonical_dir: config.canonical_dir)
      out, _err, status = run_cli(%w[define eclypsans])
      assert_nil status
      assert_match(/via LiLa: eclypsans → eclipsans/, out)
      refute_match(/note: /, out)
    end
  end

  def test_a_miss_through_the_unbuilt_table_carries_the_note
    with_library do
      out, _err, status = run_cli(%w[define zorblaxquint])
      assert_nil status
      assert_match(/no dictionary entry for zorblaxquint/, out)
      assert_includes out, "note: #{Nabu::Query::FormTables.fallback_hint('lat', :unbuilt)}"
    end
  end

  # A Greek word no dictionary holds, known to the Greek lemma bank: the
  # miss says so, with the bank's part of speech and its address.
  def test_a_greek_miss_names_the_lemma_bank_record
    with_library do |config|
      Nabu::Query::FormTables.ensure!(path: config.form_tables_path, canonical_dir: config.canonical_dir)
      out, _err, status = run_cli(%w[define αὐτοκράτωρ])
      assert_nil status
      assert_match(/no dictionary entry for αὐτοκράτωρ/, out)
      assert_includes out, "the Greek lemma bank (LiGre) holds it: αὐτοκράτωρ, noun, masculine — " \
                           "https://w3id.org/ligre/data/id/lemma/15308"
    end
  end

  def test_an_unbuilt_greek_table_says_it_was_not_consulted
    with_library do
      out, _err, status = run_cli(%w[define αὐτοκράτωρ])
      assert_nil status
      assert_includes out, "note: #{Nabu::Query::FormTables.unbuilt_skip_hint('grc', :unbuilt)}"
      refute_match(/lemma bank/, out)
    end
  end
end
