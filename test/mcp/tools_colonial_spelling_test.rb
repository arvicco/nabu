# frozen_string_literal: true

require "test_helper"

module MCP
  # The assistant's side of the colonial-spelling reading: a nabu_search hit
  # in Parra's letters carries `reading` (the CLI's "in standard letters"
  # line), and a nabu_show card of a document held only in its editors'
  # transliteration carries `spelling` (the CLI's "spelling:" line).
  class ToolsColonialSpellingTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      add("popolwuj", "urn:nabu:popolwuj:ximenez", "quc", "ARE V XE OHER Ꜩih varal Quiche vbi.", "p01", "{}")
      add("langas", "urn:nabu:langas:59", "qwc", "Runa Indio ñiŝqap machunkuna ñawpa pacha", "2",
          '{"text_layer":"transliteration"}')
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def teardown
      @fulltext&.disconnect
    end

    def call(tool, args)
      result = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext).call(tool, args)
      JSON.parse(result[:content].fetch(0).fetch(:text))
    end

    def test_a_parra_letter_hit_carries_its_reading
      hits = call("nabu_search", { "query" => "oher tzih", "lang" => "quc" }).fetch("matches")
      assert_equal(["urn:nabu:popolwuj:ximenez:p01"], hits.map { |hit| hit.fetch("urn") })
      assert_equal "ARE V XE ⟪OHER⟫ ⟪Tzih⟫ varal Quiche vbi.", hits.first.fetch("reading")
      hits = call("nabu_search", { "query" => "machoncuna ñaupa pacha", "lang" => "qwc" }).fetch("matches")
      assert_equal(["urn:nabu:langas:59:2"], hits.map { |hit| hit.fetch("urn") })
      refute hits.first.key?("reading"), "no Parra letter, no reading"
    end

    def test_the_card_names_the_held_spelling
      card = call("nabu_show", { "urn" => "urn:nabu:langas:59" })
      assert_match(/normalised transliteration/, card.fetch("spelling"))
      refute call("nabu_show", { "urn" => "urn:nabu:popolwuj:ximenez" }).key?("spelling")
    end

    private

    def add(slug, doc_urn, language, text, suffix, metadata)
      source = Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: "open")
      document = Nabu::Store::Document.create(source_id: source.id, urn: doc_urn, title: slug, language: language,
                                              content_sha256: "x", revision: 1, withdrawn: false,
                                              metadata_json: metadata)
      Nabu::Store::Passage.create(
        document_id: document.id, urn: "#{doc_urn}:#{suffix}", sequence: 0, language: language, text: text,
        text_normalized: Nabu::Normalize.search_form(text, language: language),
        content_sha_raw: "x", revision: 1, withdrawn: false
      )
    end
  end
end
