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
end
