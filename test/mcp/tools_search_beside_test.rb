# frozen_string_literal: true

require "test_helper"

module MCP
  # nabu_search's `beside`: a hit on a Masorah note carries the verse the
  # note stands beside — the same anchors the command line prints under the
  # hit (Query::HitAnchors). Shapes from the live catalogue (Codex Parma
  # 3289 fol. 33r, note 22, on Genesis 31:26).
  class ToolsSearchBesideTest < Minitest::Test
    include StoreTestDB

    VERSE = "וַיֹּאמֶר לָבָן לְיַעֲקֹב"

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      oshb = source("oshb")
      passage(document(oshb, "urn:nabu:oshb:gen"), "urn:nabu:oshb:gen:31.26", VERSE)
      note = document(source("corpus-masoreticum"), "urn:nabu:corpus-masoreticum:codex-parma-3289:fol-033r")
      passage(note, "urn:nabu:corpus-masoreticum:codex-parma-3289:fol-033r.22", "כשביות לית",
              annotations: { "on" => [{ "ref" => "Genesis 31:26", "urn" => "urn:nabu:oshb:gen:31.26" }] })
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      @tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext)
    end

    def teardown
      @fulltext.disconnect
    end

    def test_a_note_hit_carries_the_verse_it_stands_beside
      matches = search("query" => "כשביות").fetch("matches")
      note = matches.find { |hit| hit["urn"].include?("corpus-masoreticum") }
      assert_equal [{ "ref" => "Genesis 31:26", "urn" => "urn:nabu:oshb:gen:31.26", "text" => VERSE }],
                   note.fetch("beside")
    end

    def test_an_ordinary_hit_carries_no_beside_field
      matches = search("query" => "לבן").fetch("matches")
      refute_empty matches
      matches.each { |hit| refute hit.key?("beside"), hit["urn"] }
    end

    private

    def search(args)
      JSON.parse(@tools.call("nabu_search", args).dig(:content, 0, :text))
    end

    def source(slug)
      Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: "open",
                                 enabled: true)
    end

    def document(source, urn)
      Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: "hbo",
                                   content_sha256: "x", revision: 1)
    end

    def passage(document, urn, text, annotations: {})
      Nabu::Store::Passage.create(document_id: document.id, urn: urn, sequence: 0, language: "hbo", text: text,
                                  text_normalized: Nabu::Normalize.search_form(text, language: "hbo"),
                                  annotations_json: JSON.generate(annotations), content_sha_raw: "x", revision: 1)
    end
  end
end
