# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "yaml"

# `search|concord … --save NAME` and `nabu rerun`: a saved, citable,
# re-runnable result set, on an on-disk catalog with a built index. The
# lines are real: Caesar's Gallic War 1.1.1, the Vulgate's John 1.1 and
# Genesis 1.1, cut to a clause; the change is a Sallust sentence loaded
# after the save.
class SavedSetCliTest < Minitest::Test
  LINES = [
    ["urn:d:vulg:gen:1", "in principio creavit Deus caelum et terram"],
    ["urn:d:vulg:jn:1", "in principio erat Verbum et Verbum erat apud Deum"],
    ["urn:d:caes:1", "Gallia est omnis divisa in partes tres"]
  ].freeze
  ADDED = ["urn:d:sall:1", "omnis homines qui sese student praestare ceteris animalibus"].freeze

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

  def with_library
    Dir.mktmpdir("nabu-saved") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, "# none\n")
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                local_dir: File.join(root, "local"),
                                sources_path: sources, config_path: File.join(root, "config", "nabu.yml"))
      FileUtils.mkdir_p(config.db_dir)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      @source = catalog[:sources].insert(slug: "latin", name: "Latin", adapter_class: "X", license_class: "open",
                                         last_ingest_identity: "tree-1")
      LINES.each_with_index { |(urn, text), index| add_passage(catalog, urn, text, index) }
      reindex(config, catalog)
      catalog.disconnect
      saved = ENV.delete(Nabu::SavedSetShelf::DIR_ENV)
      begin
        with_config(config) { yield config }
      ensure
        ENV[Nabu::SavedSetShelf::DIR_ENV] = saved if saved
      end
    end
  end

  def add_passage(catalog, urn, text, index)
    document = catalog[:documents].insert(source_id: @source, urn: urn.sub(/:\d+\z/, ""), title: urn,
                                          language: "lat", content_sha256: "x", revision: 1, withdrawn: false)
    catalog[:passages].insert(document_id: document, urn: urn, sequence: index, language: "lat", text: text,
                              text_normalized: Nabu::Normalize.search_form(text, language: "lat"),
                              annotations_json: "{}", content_sha_raw: "x", revision: 1, withdrawn: false)
  end

  def reindex(config, catalog)
    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
    Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext, alignments: nil)
    fulltext.disconnect
  end

  # A sync: one more passage, and the source's tree identity moves.
  def change_library(config)
    catalog = Nabu::Store.connect(config.catalog_path)
    add_passage(catalog, *ADDED, 9)
    catalog[:sources].where(slug: "latin").update(last_ingest_identity: "tree-2")
    reindex(config, catalog)
    catalog.disconnect
  end

  def saved_dir(config) = File.join(config.local_dir, "saved-sets")

  def test_search_save_writes_the_query_filters_state_total_and_addresses_under_local
    with_library do |config|
      out, err, status = run_cli(%w[search omnis --lang lat --limit 5 --save gallia])
      assert_nil status, err
      assert_match(/^urn:d:caes:1 /, out, "the hits print as without --save")
      assert_match(/^saved "gallia": 1 hit · library state \h{16}/, out)
      assert_match(/^cite: Nabu result set "gallia": nabu search omnis --lang lat --limit 5/, out)

      path = File.join(saved_dir(config), "gallia.yml")
      assert File.file?(path), "the set lives under local/saved-sets"
      data = YAML.safe_load_file(path)
      assert_equal "search", data["command"]
      assert_equal ["omnis"], data["arguments"]
      assert_equal({ "lang" => "lat", "limit" => 5 }, data["options"])
      assert_equal ["urn:d:caes:1"], data["addresses"]
      assert_equal 1, data["total"]
      assert_match(/\A\h{16}\z/, data["state_id"])
      assert_empty Dir.glob(File.join(config.db_dir, "**", "*.yml")), "nothing saved under db/"
    end
  end

  def test_two_reruns_on_an_unchanged_library_are_identical_and_say_so
    with_library do
      run_cli(%w[search omnis --lang lat --save gallia])
      first, err, status = run_cli(%w[rerun gallia])
      assert_nil status, err
      second, = run_cli(%w[rerun gallia])
      assert_equal first, second
      assert_match(/library state \h{16}/, first)
      assert_match(/^  total: 1 → 1$/, first)
      assert_match(/^unchanged:/, first)
      assert_match(/^cite: Nabu result set "gallia"/, first)
    end
  end

  def test_after_a_change_the_rerun_lists_the_difference_and_both_states
    with_library do |config|
      run_cli(%w[search omnis --lang lat --save gallia])
      before = YAML.safe_load_file(File.join(saved_dir(config), "gallia.yml"))["state_id"]
      change_library(config)
      out, err, status = run_cli(%w[rerun gallia])
      assert_nil status, err
      refute_match(/^unchanged/, out)
      assert_match(/^changed: 1 added, 0 gone$/, out)
      assert_match(/^  \+ urn:d:sall:1$/, out)
      assert_match(/^  total: 1 → 2$/, out)
      assert_match(/library state #{before}\b.*→ \h{16}/, out)
      refute_match(/state #{before} → #{before}/, out)
      assert_equal before, YAML.safe_load_file(File.join(saved_dir(config), "gallia.yml"))["state_id"],
                   "a rerun compares; it never overwrites what was saved"
    end
  end

  # A query that starts with "-" was typed after "--"; the rerun and the
  # printed command line keep it there, or the query is read as an option.
  def test_a_query_that_starts_with_a_dash_reruns_as_typed
    with_library do
      out, err, status = run_cli(["search", "--lang", "lat", "--save", "dash", "--", "-omnis"])
      assert_nil status, err
      assert_match(/^cite: Nabu result set "dash": nabu search --lang lat -- -omnis\b/, out)
      rerun, err, status = run_cli(%w[rerun dash])
      assert_nil status, err
      assert_match(/^rerun "dash": nabu search --lang lat -- -omnis$/, rerun)
      assert_match(/^unchanged:/, rerun)
    end
  end

  def test_concord_saves_its_total_of_matching_passages
    with_library do
      out, err, status = run_cli(%w[concord principio --limit 1 --save prin])
      assert_nil status, err
      assert_match(/^saved "prin": 2 matching passages/, out)
      rerun, = run_cli(%w[rerun prin])
      assert_match(/^unchanged:/, rerun)
    end
  end

  def test_list_and_cite_read_without_running
    with_library do
      run_cli(%w[search omnis --save gallia])
      run_cli(%w[concord principio --save prin])
      out, = run_cli(%w[rerun --list])
      assert_match(/^gallia  nabu search omnis  · 1 hit · library state \h{16}.* · saved \d{4}-\d\d-\d\d$/, out)
      assert_match(/^prin  nabu concord principio/, out)
      cite, = run_cli(%w[rerun gallia --cite])
      assert_equal 1, cite.lines.size
      assert_match(/\ANabu result set "gallia": nabu search omnis — 1 hit, library state \h{16}/, cite)
    end
  end

  def test_refusals_name_the_problem_and_write_nothing
    with_library do |config|
      _out, err, status = run_cli(["search", "omnis", "--save", "../x"])
      assert_equal 1, status
      assert_match(/name is one word/, err)
      refute File.directory?(saved_dir(config))

      _out, err, status = run_cli(%w[rerun nothing])
      assert_equal 1, status
      assert_match(/no saved result set named "nothing"/, err)

      _out, err, status = run_cli(%w[rerun])
      assert_equal 1, status
      assert_match(/name a saved set, or pass --list/, err)

      _out, err, status = run_cli(%w[lemma --save x])
      assert_equal 1, status
      assert_match(/"\S+ lemma" was called with no arguments/, err, "a missing argument reads as without --save")
      refute File.directory?(saved_dir(config))
    end
  end

  def test_the_environment_redirects_the_save_area
    with_library do |config|
      Dir.mktmpdir do |elsewhere|
        ENV[Nabu::SavedSetShelf::DIR_ENV] = elsewhere
        run_cli(%w[search omnis --save gallia])
        assert File.file?(File.join(elsewhere, "gallia.yml"))
        refute File.directory?(saved_dir(config))
      ensure
        ENV.delete(Nabu::SavedSetShelf::DIR_ENV)
      end
    end
  end
end
