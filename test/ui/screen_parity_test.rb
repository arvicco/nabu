# frozen_string_literal: true

require "test_helper"
require "nabu/mcp/tools"
require "nabu/ui/app"
require "nabu/ui/screen_parity"

module UI
  # The screens of `nabu server` held level with the reader commands
  # (Nabu::UI::ScreenParity, config/mcp_parity.yml `screens:`): every
  # reader command and every option of it that is the reader's has its
  # screen and route, or a declared reason for none; no declaration
  # outlives what it declares; every route of the server is called by a
  # screen.
  class ScreenParityTest < Minitest::Test
    def parity = @parity ||= Nabu::UI::ScreenParity.load

    def test_every_reader_command_has_a_screen_entry
      assert_empty parity.unscreened
    end

    def test_every_reader_option_is_on_a_screen_or_says_why_not
      assert_empty parity.undeclared, "offer each option on a screen or give its reason in config/mcp_parity.yml"
    end

    def test_no_declaration_is_stale
      assert_empty parity.stale
    end

    def test_every_route_is_called_by_a_screen
      assert_empty parity.uncalled_routes
    end

    def test_the_by_century_table_is_on_the_vocabulary_screen
      vocab = parity.cells.select { |cell| cell.command == "vocab" && cell.offered }.map(&:option)

      assert_includes vocab, "by_century"
      assert_includes vocab, "license"
    end

    def test_the_column_is_markdown_with_every_reader_command
      table = parity.markdown

      Nabu::ReaderCommands::NAMES.each { |command| assert_includes table, "| `nabu #{command}` |" }
      refute_includes table, "**undeclared**"
    end

    # -- the law itself, on a small synthetic file -----------------------------------

    Option = Struct.new(:name)
    Command = Struct.new(:options)

    def commands(**options)
      options.transform_keys(&:to_s).transform_values do |names|
        Command.new(names.to_h do |n|
          [n.to_sym, Option.new(n)]
        end)
      end
    end

    def routes
      [Nabu::UI::ScreenParity::Route.new(name: "search", tool: "nabu_search", arguments: %w[query lang similar_to]),
       Nabu::UI::ScreenParity::Route.new(name: "notes", tool: nil, arguments: %w[topic])]
    end

    def law(config, commands:, app_js: 'api("search", a); api("notes", b);')
      base = { "pairs" => { "nabu_search" => { "aliases" => { "similar_to" => "similar" } } },
               "every_command" => { "json" => "printing" } }
      Nabu::UI::ScreenParity.new(base.merge(config), commands: commands, reader_commands: commands.keys,
                                                     routes: routes, app_js: app_js)
    end

    def test_a_new_option_with_no_screen_is_named_exactly
      fresh = law({ "screens" => { "search" => { "screen" => "Search", "routes" => ["search"],
                                                 "offers" => %w[lang similar] } },
                    "screen_routes" => { "notes" => "the notes" } },
                  commands: commands(search: %w[lang similar json quality]))

      assert_equal 1, fresh.undeclared.size
      assert_match(/\Anabu search --quality: on no screen/, fresh.undeclared.first)
      assert_empty fresh.stale
      assert_empty fresh.uncalled_routes
    end

    def test_a_command_with_no_entry_is_named
      fresh = law({ "screens" => {}, "screen_routes" => { "notes" => "x", "search" => "y" } },
                  commands: commands(person: []))

      assert_match(/\Anabu person: no entry under screens:/, fresh.unscreened.first)
    end

    def test_stale_declarations_are_named
      fresh = law({ "screens" => { "search" => { "routes" => %w[search gone], "offers" => %w[lang width],
                                                 "gaps" => { "lang" => "why", "old" => "why" } } },
                    "screen_routes" => { "notes" => "x" } },
                  commands: commands(search: %w[lang width old_no]))
      stale = fresh.stale.join("\n")

      assert_match(/routes: gone: the server has no such route/, stale)
      assert_match(/nabu search --old: no such option/, stale)
      assert_match(/nabu search --lang: offered on a screen and excused/, stale)
      assert_match(/nabu search --width: listed as offered, but none of its routes \(search, gone\) carries it/, stale)
    end

    # The shared reasons that speak of the route are held to the route.
    def test_a_reason_about_the_route_is_checked_against_it
      fresh = law({ "screens" => { "search" => { "routes" => ["search"], "offers" => [],
                                                 "gaps" => { "lang" => "route_lacks", "width" => "no_control",
                                                             "similar" => "no_control" } } },
                    "screen_reasons" => { "route_lacks" => "not carried", "no_control" => "carried" },
                    "screen_routes" => { "notes" => "x" } },
                  commands: commands(search: %w[lang width similar]))

      assert_equal ["nabu search --lang: excused as route_lacks, but a route of it carries it now " \
                    "(offer it, or no_control)",
                    "nabu search --width: excused as no_control, but no route of it carries it (route_lacks?)"],
                   fresh.stale
      assert_equal "carried", fresh.cells.find { |cell| cell.option == "similar" }.reason
    end

    def test_a_route_no_screen_calls_is_named
      unnamed = law({ "screens" => { "search" => { "routes" => ["search"], "offers" => [] } } },
                    commands: commands(search: []))
      uncalled = law({ "screens" => { "search" => { "routes" => ["search"], "offers" => [] } },
                       "screen_routes" => { "notes" => "x" } },
                     commands: commands(search: []), app_js: 'api("search", a);')

      assert_equal ["route /api/notes: no screen entry names it (screens: COMMAND: routes:, or screen_routes:)"],
                   unnamed.uncalled_routes
      assert_match(%r{route /api/notes: named in config/mcp_parity.yml, but no screen of app.js calls it},
                   uncalled.uncalled_routes.first)
    end
  end
end
