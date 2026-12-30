# frozen_string_literal: true

require "json"
require "test_helper"
require "tmpdir"

# The assistant's search and concordance carry the text-quality label and
# take the same restriction as the command line (architecture §5, "Text
# quality"): a hit not edited carries `text_quality`; `quality` and
# `min_quality` keep the sources asked for, in a library with a print tier
# and in one without; a lane that does not read it refuses it.
class McpSearchQualityTest < Minitest::Test
  include StoreTestDB

  SOURCES = <<~YAML
    poems:
      adapter: TestAdapter
      text_quality: edited
    scans:
      adapter: TestAdapter
      text_quality: raw-ocr
  YAML

  def setup
    @catalog = store_test_db
    seed
    @fulltext = Nabu::Store.connect_fulltext("sqlite:/")
    Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, alignments: nil)
  end

  def tools(yaml = SOURCES)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "sources.yml")
      File.write(path, yaml)
      return Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, registry: Nabu::SourceRegistry.load(path))
    end
  end

  def seed
    { "poems" => ["arma virumque cano"], "scans" => ["arma virumque cano reprinted"] }.each do |slug, texts|
      source = @catalog[:sources].insert(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: "open")
      document = @catalog[:documents].insert(source_id: source, urn: "urn:nabu:#{slug}:d", title: slug,
                                             language: "lat", content_sha256: slug, revision: 1, withdrawn: false)
      texts.each_with_index do |text, i|
        @catalog[:passages].insert(document_id: document, urn: "urn:nabu:#{slug}:d:#{i + 1}", sequence: i,
                                   language: "lat", text: text, text_normalized: text,
                                   content_sha_raw: "#{slug}#{i}", revision: 1, withdrawn: false,
                                   annotations_json: "{}")
      end
    end
  end

  def call(tool, args, with: tools)
    JSON.parse(with.call(tool, args).dig(:content, 0, :text))
  end

  def test_a_hit_not_edited_carries_its_label
    hits = call("nabu_search", { "query" => "virumque" })["matches"].to_h { |hit| [hit["urn"], hit] }
    assert_equal "raw-ocr", hits.fetch("urn:nabu:scans:d:1")["text_quality"]
    refute hits.fetch("urn:nabu:poems:d:1").key?("text_quality"), "edited text carries no label"
  end

  def test_quality_keeps_the_sources_asked_for
    page = call("nabu_search", { "query" => "virumque", "quality" => "edited" })
    assert_equal(["urn:nabu:poems:d:1"], page["matches"].map { |hit| hit["urn"] })
    page = call("nabu_search", { "query" => "virumque", "min_quality" => "raw-ocr" })
    assert_equal 2, page["matches"].size
    count = call("nabu_search", { "query" => "virumque", "quality" => "raw-ocr", "count" => true })
    assert_equal 1, count["count"]
  end

  def test_quality_rides_beside_a_print_tier
    yaml = "#{SOURCES}books:\n  adapter: TestAdapter\n  tier: print\n  " \
           "tier_reason: \"early-modern print: the books themselves\"\n  text_quality: raw-ocr\n"
    page = call("nabu_search", { "query" => "virumque", "quality" => "edited" }, with: tools(yaml))
    assert_equal(["urn:nabu:poems:d:1"], page["matches"].map { |hit| hit["urn"] })
  end

  def test_the_concordance_labels_and_restricts
    rows = call("nabu_concord", { "query" => "virumque" })["rows"].to_h { |row| [row["urn"], row] }
    assert_equal "raw-ocr", rows.fetch("urn:nabu:scans:d:1")["text_quality"]
    rows = call("nabu_concord", { "query" => "virumque", "quality" => "edited" })["rows"]
    assert_equal(["urn:nabu:poems:d:1"], rows.map { |row| row["urn"] })
  end

  def test_show_states_the_label_of_every_record
    assert_equal "raw-ocr", call("nabu_show", { "urn" => "urn:nabu:scans:d:1" })["text_quality"]
    assert_equal "edited", call("nabu_show", { "urn" => "urn:nabu:poems:d" })["text_quality"]
  end

  def test_an_unknown_value_and_a_lane_that_does_not_read_it_are_refused
    error = assert_raises(Nabu::MCP::Tools::InvalidArguments) do
      tools.call("nabu_search", { "query" => "virumque", "quality" => "ocr" })
    end
    assert_match(/quality must be one of edited/, error.message)
    assert_raises(Nabu::MCP::Tools::InvalidArguments) do
      tools.call("nabu_search", { "fuzzy" => true, "query" => "virumque", "quality" => "edited" })
    end
  end
end
