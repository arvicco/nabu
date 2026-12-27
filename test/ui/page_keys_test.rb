# frozen_string_literal: true

require "test_helper"
require "json"

module UI
  # The keys the pages read are the keys the tools emit. A real tool
  # answer goes through the real handler, and each key the read and
  # search screens draw from is asserted on both sides: present in the
  # answer, and read by app.js under that name. A renamed key fails here
  # instead of leaving a screen silently blank.
  class PageKeysTest < Minitest::Test
    include StoreTestDB

    Request = Nabu::MCP::HttpTransport::Request
    DOC = "urn:nabu:cantus:poem"
    APP_JS = File.read(File.join(Nabu::UI::App::PUBLIC_DIR, "app.js"), encoding: Encoding::UTF_8)

    # answer path => the expression app.js reads it by.
    SHOW_KEYS = {
      %w[window anchor] => "win.anchor",
      %w[window passages] => "win.passages",
      %w[window more_before] => "win.more_before",
      %w[window more_after] => "win.more_after",
      %w[citation] => "data.citation",
      %w[document_url] => "data.document_url"
    }.freeze
    # A hit's label strip (labelStrip reads any record as `record`).
    SEARCH_KEYS = {
      %w[date span] => "record.date.span",
      %w[date basis] => "record.date.basis",
      %w[language_name] => '"language_name"',
      %w[family] => "record.family",
      %w[license_class] => "record.license_class"
    }.freeze
    # The context the read screen asks for, as app.js names it.
    CONTEXT_ARGUMENT = "context: CONTEXT_LINES"

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      source = Nabu::Store::Source.create(slug: "cantus", name: "Cantus", adapter_class: "TestAdapter",
                                          license_class: "attribution", license: "CC BY-NC-SA 4.0", enabled: true)
      document = Nabu::Store::Document.create(
        source_id: source.id, urn: DOC, title: "Poem", language: "lat", content_sha256: "x", revision: 1,
        metadata_json: JSON.generate("url" => "https://cantusdatabase.org/chant/7/")
      )
      (1..6).each do |line|
        Nabu::Store::Passage.create(document_id: document.id, urn: "#{DOC}:#{line}", sequence: line, language: "lat",
                                    text: "versus #{line}", text_normalized: "versus #{line}", annotations_json: "{}",
                                    content_sha_raw: "x", revision: 1)
      end
      @catalog[:document_axes].insert(document_id: document.id, not_before: 801, not_after: 900,
                                      date_class: "artifact", axis_source: "test")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def teardown
      @fulltext.disconnect
    end

    def answer(endpoint, args)
      tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, lects: LabelRegistry.lects)
      app = Nabu::UI::App.new(tools: tools, port: 8790)
      request = Request.new(verb: "POST", path: "/api/#{endpoint}", body: JSON.generate(args),
                            headers: { "host" => "127.0.0.1:8790", "content-type" => "application/json" })
      JSON.parse(app.call(request).body).fetch("data")
    end

    def test_the_read_screen_reads_the_keys_the_show_tool_emits
      context = APP_JS[/const CONTEXT_LINES = (\d+);/, 1]
      refute_nil context, "app.js names the window it asks for"
      assert_includes APP_JS, CONTEXT_ARGUMENT

      data = answer("show", { "urn" => "#{DOC}:3", "context" => Integer(context, 10) })
      SHOW_KEYS.each do |path, expression|
        refute_nil data.dig(*path), "the show tool emits #{path.join('.')}"
        assert_includes APP_JS, expression, "app.js reads #{path.join('.')} as #{expression}"
      end
      line = data.dig("window", "passages", 0)
      %w[urn text language].each do |key|
        assert line.key?(key), "a window line carries #{key}"
        assert_includes APP_JS, "line.#{key}", "app.js reads a window line's #{key}"
      end
    end

    def test_the_search_screen_reads_the_date_the_search_tool_emits
      hit = answer("search", { "query" => "versus", "limit" => 20 }).fetch("matches").first
      SEARCH_KEYS.each do |path, expression|
        refute_nil hit.dig(*path), "the search tool emits #{path.join('.')}"
        assert_includes APP_JS, expression, "app.js reads #{path.join('.')} as #{expression}"
      end
    end

    # The concordance screen draws a line's three columns, its language
    # and date, and the counts above the lines, under the tool's names.
    CONCORD_ROW_KEYS = %w[left keyword right urn language source].freeze
    CONCORD_KEYS = {
      %w[counts over] => "counts.over",
      %w[counts language] => "counts.language",
      %w[counts century] => "counts.century",
      %w[counts source] => "counts.source",
      %w[total] => "data.total",
      %w[total_bounded] => "data.total_bounded"
    }.freeze

    def test_the_concordance_screen_reads_the_keys_the_concord_tool_emits
      data = answer("concord", { "query" => "versus", "limit" => 2, "offset" => 1 })
      CONCORD_KEYS.each do |path, expression|
        refute_nil data.dig(*path), "the concord tool emits #{path.join('.')}"
        assert_includes APP_JS, expression, "app.js reads #{path.join('.')} as #{expression}"
      end
      row = data.fetch("rows").first
      CONCORD_ROW_KEYS.each do |key|
        assert row.key?(key), "a concordance line carries #{key}"
        assert_includes APP_JS, "row.#{key}", "app.js reads a line's #{key}"
      end
      refute_nil row.dig("date", "span"), "a dated line carries its date"
      assert_includes APP_JS, "record.date.span", "the line's label reads the date"
      %w[language century source].each do |kind|
        refute_empty data.dig("counts", kind), "the counts carry #{kind}"
      end
      assert_includes APP_JS, "args.offset = offset", "the page asks for the next lines by offset"
    end

    # The descent screen draws the etymology tool's `descent` record under
    # its names: the line, the nodes with their parent, form, language,
    # band, counts and links, the edges with relation, tree flag and source.
    DESCENT_KEYS = %w[walked nodes edges not_drawn other_entries].freeze
    DESCENT_NODE_KEYS = %w[id form language parent walked reconstructed children_hidden].freeze
    DESCENT_EDGE_KEYS = %w[from to relation tree stated_by].freeze

    def test_the_descent_screen_reads_the_keys_the_etym_tool_emits
      seed_descent_shelf
      tree = answer("etym", { "lemma" => "pater", "lang" => "lat", "limit" => 10 }).fetch("descent")
      DESCENT_KEYS.each do |key|
        assert tree.key?(key), "the descent record carries #{key}"
        assert_includes APP_JS, "tree.#{key}", "app.js reads the record's #{key}"
      end
      node = tree.fetch("nodes").find { |n| n["form"] == "pater" } || flunk("pater is drawn")
      DESCENT_NODE_KEYS.each do |key|
        assert node.key?(key), "a node carries #{key}"
        assert_match(/\b(?:node|n|parent)\.#{key}\b/, APP_JS, "app.js reads a node's #{key}")
      end
      assert_equal "Latin", node["language_name"]
      edge = tree.fetch("edges").first
      DESCENT_EDGE_KEYS.each do |key|
        assert edge.key?(key), "an edge carries #{key}"
        assert_includes APP_JS, "edge.#{key}", "app.js reads an edge's #{key}"
      end
    end

    def seed_descent_shelf
      source = Nabu::Store::Source.create(slug: "wiktionary-recon", name: "Wiktionary", adapter_class: "TestAdapter",
                                          license_class: "attribution", license: "CC BY-SA", enabled: true)
      dictionary = @catalog[:dictionaries].insert(source_id: source.id, slug: "wiktionary-itc-pro",
                                                  title: "Wiktionary — Proto-Italic", language: "itc-pro")
      entry = @catalog[:dictionary_entries].insert(dictionary_id: dictionary, urn: "urn:nabu:dict:itc:pater",
                                                   entry_id: "patēr", key_raw: "patēr", headword: "patēr",
                                                   headword_folded: "pater", gloss: "father", body: "father",
                                                   content_sha256: "x")
      @catalog[:dictionary_reflexes].insert(dictionary_entry_id: entry, seq: 0, lang_code: "la", language: "lat",
                                            word: "pater", word_folded: "pater", borrowed: false, uncertain: false)
    end

    # The page quotes the tool's citation and builds none of its own.
    def test_the_page_builds_no_citation_of_its_own
      refute_includes APP_JS, "citeText"
      refute_match(/Cited from Nabu/, APP_JS)
    end
  end
end
