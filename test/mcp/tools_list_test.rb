# frozen_string_literal: true

require "test_helper"

module MCP
  # nabu_list: a source's documents, the authors and the works the
  # library holds, paged with the exact total — the `nabu list`
  # enumerations for the assistant. Rows are real catalogue rows
  # (2026-12-27): Perseus' Homer and Plato beside one private holding,
  # which the tool never names or counts unless include_restricted.
  class ToolsListTest < Minitest::Test
    include StoreTestDB

    DOCS = [
      ["perseus-greek", "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2", "Iliad", "grc", "Homer"],
      ["perseus-greek", "urn:cts:greekLit:tlg0012.tlg001.perseus-eng4", "Iliad", "eng", "Homer"],
      ["perseus-greek", "urn:cts:greekLit:tlg0012.tlg002.perseus-grc2", "Odyssey", "grc", "Homer"],
      ["perseus-greek", "urn:cts:greekLit:tlg0059.tlg030.perseus-grc2", "Republic", "grc", "Plato"],
      ["adhoc", "urn:cts:greekLit:tlg0059.tlg030.adhoc-grc1", "Republic", "grc", "Plato Secretus"]
    ].freeze

    def setup
      @catalog = store_test_db
      sources = {}
      DOCS.each do |slug, urn, title, language, author|
        source = sources[slug] ||= Nabu::Store::Source.create(
          slug: slug, name: slug, adapter_class: "TestAdapter",
          license_class: slug == "adhoc" ? "research_private" : "open"
        )
        doc = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: title, language: language,
                                           content_sha256: "x", revision: 1)
        @catalog[:document_facets].insert(document_id: doc.id, facet: "author", value: author)
      end
      Nabu::Store::WorkRegistry.rebuild!(catalog: @catalog,
                                         declared: Nabu::Store::WorkRegistry::Declared.new(holders: []))
      @tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: nil)
    end

    def call(args)
      result = @tools.call("nabu_list", args)
      refute result[:isError], result.dig(:content, 0, :text)
      text = result.dig(:content, 0, :text)
      text.start_with?("{") ? JSON.parse(text) : text
    end

    def test_a_sources_documents_page_on_with_the_exact_total
      first = call({ "source" => "perseus-greek", "limit" => 2 })

      assert_equal "documents", first["browse"]
      assert_equal 4, first["total"]
      assert_equal(%w[urn:cts:greekLit:tlg0012.tlg001.perseus-eng4 urn:cts:greekLit:tlg0012.tlg001.perseus-grc2],
                   first["rows"].map { |row| row["urn"] })
      assert_match(/rows 1–2 of 4 — offset 2 reads the next 2/, first["note"])
      second = call({ "source" => "perseus-greek", "limit" => 2, "offset" => 2 })

      assert_equal(%w[Odyssey Republic], second["rows"].map { |row| row["title"] })
      assert_equal "open", second["rows"].first["license_class"]
      assert_equal 2, second["offset"]
    end

    def test_documents_filter_by_language
      rows = call({ "source" => "perseus-greek", "lang" => "eng" })["rows"]

      assert_equal(["urn:cts:greekLit:tlg0012.tlg001.perseus-eng4"], rows.map { |row| row["urn"] })
    end

    def test_authors_and_works_browse_the_whole_library_without_private_names
      authors = call({ "browse" => "authors" })

      assert_equal([["Homer", 3], ["Plato", 1]], authors["rows"].map { |row| [row["author"], row["documents"]] })
      refute_includes JSON.generate(authors), "Secretus"
      works = call({ "browse" => "works", "prefix" => "rep" })

      assert_equal([["Republic", 1]], works["rows"].map { |row| [row["title"], row["documents"]] })
    end

    def test_an_authors_works_name_the_author_and_how_it_matched
      exact = call({ "browse" => "works", "author" => "homer" })["rows"]
      assert(exact.all? { |row| row["author"] == "Homer" && row["match"] == "exact" })
      wider = call({ "browse" => "works", "author" => "hom" })["rows"]
      assert(wider.all? { |row| row["author"] == "Homer" && row["match"] == "contains" })
    end

    def test_a_private_source_is_withheld_unless_asked_for
      text = call({ "source" => "adhoc" })

      assert_kind_of String, text
      assert_match(/research_private/, text)
      opened = call({ "source" => "adhoc", "include_restricted" => true })

      assert_equal 1, opened["total"]
      assert_equal(["Plato Secretus"], call({ "browse" => "authors", "source" => "adhoc",
                                              "include_restricted" => true })["rows"].map { |row| row["author"] })
    end

    def test_refusals_name_what_works
      error = assert_raises(Nabu::MCP::Tools::InvalidArguments) { @tools.call("nabu_list", {}) }

      assert_match(/documents, authors, works/, error.message)
      error = assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        @tools.call("nabu_list", { "browse" => "authors", "century" => 5 })
      end

      assert_match(/century filter documents — not authors/, error.message)
      error = assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        @tools.call("nabu_list", { "source" => "perseus-gree" })
      end

      assert_match(/perseus-greek/, error.message)
    end

    def test_the_answer_carries_the_command_that_gives_the_same_rows
      payload = call({ "browse" => "authors", "source" => "perseus-greek", "limit" => 5, "offset" => 1 })

      assert_equal "nabu list perseus-greek --authors --offset 1 --limit 5", payload["command"]
      payload = call({ "source" => "perseus-greek" })

      assert_equal "nabu list perseus-greek --documents --limit 20", payload["command"]
    end
  end
end
