# frozen_string_literal: true

require "test_helper"
require "json"

module UI
  # Every screen shows, under its form, the command that gives the same
  # answer in a terminal: the tool's `command` field, drawn by one shared
  # page function, never assembled in the page; a Copy button that says it
  # copied; a link to the Quickstart the README names.
  class CommandLineTest < Minitest::Test
    include StoreTestDB

    PUBLIC = Nabu::UI::App::PUBLIC_DIR
    APP_JS = File.read(File.join(PUBLIC, "app.js"), encoding: Encoding::UTF_8)
    APP_CSS = File.read(File.join(PUBLIC, "app.css"), encoding: Encoding::UTF_8)
    README = File.read(File.expand_path("../../README.md", __dir__), encoding: Encoding::UTF_8)
    SCREENS = %w[searchScreen readScreen defineScreen signScreen concordScreen descentScreen lemmaScreen
                 alignScreen placeScreen entityScreen languageScreen languagesScreen holdingsScreen
                 sourceScreen].freeze
    Request = Nabu::MCP::HttpTransport::Request

    def body_of(function)
      start = APP_JS.index("async function #{function}(") or flunk("app.js defines #{function}")
      finish = APP_JS.index(/\n  (?:async )?function /, start + 1)
      APP_JS[start...finish]
    end

    def test_every_screen_makes_a_slot_and_fills_it_from_the_answer
      SCREENS.each do |screen|
        body = body_of(screen)
        assert_includes body, "commandSlot()", "#{screen} makes its command slot under the form"
        assert_match(/showCommand\(command, body\.data\)/, body, "#{screen} fills it from the tool's answer")
      end
      assert_includes APP_JS, "showCommand(commandSlotNow, body.data)", "the translation beside a passage refills it"
    end

    def test_one_shared_function_draws_the_tools_command_and_note
      assert_equal 1, APP_JS.scan("function showCommand(").size
      assert_includes APP_JS, "data.command"
      assert_includes APP_JS, "data.command_note"
      refute_match(/["']nabu ["']\s*\+/, APP_JS, "the page never assembles a command of its own")
    end

    # DOM append() turns a null argument into the text "null" (el() skips
    # nulls; append does not), so the box once printed "null" under every
    # command that carried no note.
    def test_an_absent_note_draws_nothing
      start = APP_JS.index("function showCommand(") or flunk("app.js defines showCommand")
      body = APP_JS[start...APP_JS.index(/\n  (?:async )?function /, start + 1)]
      append = body[/slot\.append\((.*?)\);\n/m, 1] or flunk("showCommand fills the slot with append")
      refute_match(/:\s*null\s*\)?\s*\z/, append.strip,
                   "append is never handed a null: it would draw the text \"null\"")
    end

    def test_the_box_is_labelled_copies_and_links_the_quickstart
      assert_includes APP_JS, "The same from the command line"
      assert_includes APP_JS, '"aria-live": "polite"'
      assert_includes APP_JS, "navigator.clipboard.writeText(data.command)"
      quickstart = APP_JS[/const QUICKSTART_URL = "([^"]+)"/, 1]
      assert_includes README, "(#{quickstart})", "the page links the Quickstart the README names"
      assert_includes APP_JS, "How to run this"
    end

    def test_the_command_wraps_in_a_fixed_width_face_in_both_themes
      rule = APP_CSS[/code\.cmd \{[^}]*\}/m] or flunk("app.css styles code.cmd")
      assert_match(/monospace/, rule)
      assert_match(/overflow-wrap: anywhere/, rule)
      assert_match(/var\(--fg\)/, rule, "the colours are the theme's tokens")
      refute_match(/#[0-9a-f]{3,6}\b/i, APP_CSS[/\.cmdline \{.*\z/m], "no fixed colour in the command block")
    end

    def test_the_endpoint_answers_with_the_command_beside_the_hits
      catalog = store_test_db
      fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      source = Nabu::Store::Source.create(slug: "perseus-latin", name: "Perseus Latin", adapter_class: "TestAdapter",
                                          license_class: "open", enabled: true)
      document = Nabu::Store::Document.create(source_id: source.id, urn: "urn:cts:latinLit:phi0690.phi003",
                                              title: "Aeneid", language: "lat", content_sha256: "x", revision: 1)
      text = "Tantae molis erat Romanam condere gentem."
      Nabu::Store::Passage.create(document_id: document.id, urn: "#{document.urn}:1.33", sequence: 0, language: "lat",
                                  text: text, text_normalized: Nabu::Normalize.search_form(text, language: "lat"),
                                  annotations_json: "{}", content_sha_raw: "x", revision: 1)
      Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext)
      app = Nabu::UI::App.new(tools: Nabu::MCP::Tools.new(catalog: catalog, fulltext: fulltext), port: 8790)
      request = Request.new(verb: "POST", path: "/api/search",
                            body: JSON.generate("query" => "\"Tantae molis erat\"", "source" => "perseus-latin",
                                                "limit" => 3),
                            headers: { "host" => "127.0.0.1:8790", "content-type" => "application/json" })
      body = app.call(request).body
      assert_includes body, %q("command":"nabu search '\"Tantae molis erat\"' --source perseus-latin --limit 3")
    ensure
      fulltext&.disconnect
    end
  end
end
