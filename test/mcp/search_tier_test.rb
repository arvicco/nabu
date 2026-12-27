# frozen_string_literal: true

require "json"
require "test_helper"
require "tmpdir"

# The assistant's search reads the core by default, like the command line
# (architecture §5, "Index tiers"): `tier` widens or switches it, the
# record names the tier read, a short page points at the other tier once,
# and `tier` on another lane is refused.
class McpSearchTierTest < Minitest::Test
  include StoreTestDB

  def setup
    @catalog = store_test_db
    seed
    @fulltext = Nabu::Store.connect_fulltext("sqlite:/")
    Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, alignments: nil)
    @tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, registry: registry)
  end

  def registry
    Dir.mktmpdir do |dir|
      path = File.join(dir, "sources.yml")
      File.write(path, <<~YAML)
        books:
          adapter: TestAdapter
          tier: print
          tier_reason: "early-modern print: the books themselves"
        poems:
          adapter: TestAdapter
          tier: core
          tier_reason: "date line: all before 1500"
      YAML
      return Nabu::SourceRegistry.load(path)
    end
  end

  def seed
    { "poems" => ["arma virumque cano"], "books" => ["arma virumque cano reprinted", "of mans first disobedience"] }
      .each do |slug, texts|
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

  def search(args)
    JSON.parse(@tools.call("nabu_search", args).dig(:content, 0, :text))
  end

  def test_default_reads_the_core_and_points_at_print
    page = search("query" => "virumque")
    assert_equal(["urn:nabu:poems:d:1"], page["matches"].map { |hit| hit["urn"] })
    assert_equal "core", page["tier"]
    assert_match(/searched the core library/, page["note"])
    assert_match(/the print tier also has matches \(the printed books of 1500–1800\)/, page["note"])
  end

  def test_tier_print_all_and_no_matches
    assert_equal(["urn:nabu:books:d:1"], search("query" => "virumque", "tier" => "print")["matches"].map { _1["urn"] })
    assert_equal 2, search("query" => "virumque", "tier" => "all")["matches"].size
    miss = search("query" => "disobedience")
    assert_empty miss["matches"]
    assert_match(/\Ano matches in the core library/, miss["note"])
    assert_match(/print tier also has matches/, miss["note"])
  end

  def test_tier_beside_another_lane_is_refused
    error = assert_raises(Nabu::MCP::Tools::InvalidArguments) do
      @tools.call("nabu_search", { "lemma" => "arma", "tier" => "print" })
    end
    assert_match(/tier chooses the part of the library plain text search reads/, error.message)
  end
end
