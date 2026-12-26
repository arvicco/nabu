# frozen_string_literal: true

require "json"
require "test_helper"
require "tmpdir"

# `nabu show URN --context N`: the passage card, then the lines around it
# in document order with the passage marked — the command line's twin of
# nabu_show `context` (Query::Show#window, one reader) — and the
# document's own upstream address on the card where the catalogue holds
# one (config/document_addresses.yml).
class ShowContextCliTest < Minitest::Test
  DOC = "urn:nabu:cantus:poem"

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

  def with_library(&block)
    Dir.mktmpdir("nabu-show-context") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, "# none\n")
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: sources, config_path: File.join(root, "config", "nabu.yml"))
      FileUtils.mkdir_p(config.db_dir)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      seed(catalog)
      catalog.disconnect
      with_config(config, &block)
    end
  end

  def seed(catalog)
    source_id = catalog[:sources].insert(slug: "cantus", name: "Cantus", adapter_class: "TestAdapter",
                                         license_class: "attribution", enabled: true)
    document_id = catalog[:documents].insert(
      source_id: source_id, urn: DOC, title: "Poem", language: "lat", content_sha256: "x", revision: 1,
      metadata_json: JSON.generate("url" => "https://cantusdatabase.org/chant/7/")
    )
    (1..8).each do |line|
      catalog[:passages].insert(document_id: document_id, urn: "#{DOC}:#{line}", sequence: line, language: "lat",
                                text: "versus #{line}", text_normalized: "versus #{line}", annotations_json: "{}",
                                content_sha_raw: "x", revision: 1)
    end
  end

  def test_context_lists_the_lines_around_the_passage_with_it_marked
    with_library do
      out, err, status = run_cli(["show", "#{DOC}:5", "--context", "2"])
      assert_nil status, err

      assert_match(/^#{Regexp.escape(DOC)}:5 \[lat\]/, out, "the passage card comes first")
      assert_match(/context: 2 lines before and after \(2 more before, 1 more after\)/, out)
      listed = out.lines.grep(/versus/).drop(1).map(&:strip)
      assert_equal [":3  versus 3", ":4  versus 4", "» :5  versus 5", ":6  versus 6", ":7  versus 7"], listed
    end
  end

  def test_context_needs_a_passage_and_a_positive_count
    with_library do
      _out, err, status = run_cli(["show", DOC, "--context", "2"])
      assert_equal 1, status
      assert_match(/--context lists the lines around a passage/, err)

      _out, err, status = run_cli(["show", "#{DOC}:5", "--context", "0"])
      assert_equal 1, status
      assert_match(/--context takes a count from 1/, err)

      _out, err, status = run_cli(["show", "#{DOC}:5", "--context", "2", "--parallel"])
      assert_equal 1, status
      assert_match(/--context does not compose/, err)
    end
  end

  def test_the_card_names_the_documents_own_address_when_held
    with_library do
      out, = run_cli(["show", "#{DOC}:5"])
      assert_match(%r{^  address: https://cantusdatabase\.org/chant/7/$}, out)
    end
  end

  # A withdrawn document whose file upstream rewrote: the address line is
  # its file at the last commit that held it, not at the pin.
  def test_a_withdrawn_documents_address_is_the_last_commit_that_held_its_file
    Dir.mktmpdir("nabu-show-address") do |root|
      repo = "https://github.com/PerseusDL/canonical-latinLit"
      file = "data/phi0474/phi036/phi0474.phi036.perseus-lat1.xml"
      checkout = File.join(root, "canonical", "perseus-latin")
      held, pin = commits(checkout, file, %w[old new])
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: File.join(root, "sources.yml"), local_dir: File.join(root, "local"),
                                config_path: File.join(root, "config", "nabu.yml"))
      FileUtils.mkdir_p([config.db_dir, File.join(root, "local")])
      seed_withdrawn(config, repo, File.join(checkout, file))
      ledger = Nabu::Store::Ledger.connect(config.history_path)
      Nabu::Store::Ledger.migrate!(ledger)
      ledger[:pins].insert(source_slug: "perseus-latin", repo_url: repo, last_sync_sha: pin)
      ledger.disconnect
      with_config(config) do
        out, = run_cli(["show", "urn:cts:latinLit:phi0474.phi036.perseus-lat1:1.1"])
        assert_includes out, "  address: #{repo}/blob/#{held}/#{file}\n"
      end
    end
  end

  def commits(checkout, file, texts)
    FileUtils.mkdir_p(File.join(checkout, File.dirname(file)))
    git = ->(*args) { Nabu::Shell.run("git", "-C", checkout, "-c", "user.email=t@t", "-c", "user.name=t", *args) }
    git.call("init", "-q")
    texts.map do |text|
      File.write(File.join(checkout, file), text)
      git.call("add", file)
      git.call("commit", "-q", "-m", text)
      git.call("rev-parse", "HEAD").strip
    end
  end

  def seed_withdrawn(config, repo, path)
    catalog = Nabu::Store.connect(config.catalog_path)
    Nabu::Store.migrate!(catalog)
    Nabu::Store.setup!(catalog)
    source_id = catalog[:sources].insert(slug: "perseus-latin", name: "Perseus", adapter_class: "TestAdapter",
                                         license_class: "attribution", enabled: true, upstream_url: repo)
    urn = "urn:cts:latinLit:phi0474.phi036.perseus-lat1"
    document_id = catalog[:documents].insert(source_id: source_id, urn: urn, title: "In Catilinam", language: "lat",
                                             content_sha256: "x", revision: 1, canonical_path: path,
                                             withdrawn: true, withdrawn_at: Time.now + 60)
    catalog[:passages].insert(document_id: document_id, urn: "#{urn}:1.1", sequence: 0, language: "lat",
                              text: "quo usque", text_normalized: "quo usque", annotations_json: "{}",
                              content_sha_raw: "x", revision: 1, withdrawn: true)
    catalog.disconnect
  end
end
