# frozen_string_literal: true

require "yaml"

require_relative "../reader_commands"
require_relative "../mcp/parity"

module Nabu
  module UI
    # The screens' column of the parity file (config/mcp_parity.yml,
    # `screens:`): what the pages of `nabu server` can be asked, held level
    # with the reader commands. For every reader command the file names
    # the screen that answers it and the routes that screen calls, the
    # command's options the screen offers, and every other option with the
    # reason no screen offers it — or gives the reason no screen answers
    # the command at all. Routes a screen calls that answer no reader
    # command are named under `screen_routes:` with what they answer.
    #
    # What is checked (test/ui/screen_parity_test.rb):
    # - every reader command has an entry (#unscreened);
    # - every option of the command that is the reader's (the options the
    #   file's `every_command:` lists — printing and running — are not) is
    #   offered or carries a reason (#undeclared);
    # - nothing declared has gone stale (#stale): an option the command no
    #   longer has, an option both offered and excused, an option offered
    #   that none of the entry's routes carries, a route that does not
    #   exist;
    # - every route of the server is called by a screen (#uncalled_routes):
    #   named in the file and called by the page's script.
    #
    # An offered option is CARRIED by a route when the route's allowlist
    # (UI::App::ENDPOINTS, UI::Desk::ENDPOINTS) or its default arguments
    # (UI::App::ENDPOINT_DEFAULTS) hold the tool argument standing for it:
    # the argument of the same name, the one the file's `pairs:` alias
    # names for the route's tool, or the one the entry's own `aliases:`
    # names (option → argument); or when the entry's `answered_by:` names
    # one of its routes as the option's answer (`rerun --list` is the
    # Saved sets screen's listing route). A gap's reason is its words, or
    # the key of a shared reason under `screen_reasons:`.
    class ScreenParity
      # One option of a command: +offered+ true when a screen offers it;
      # +reason+ the declared reason when not (nil = undeclared).
      Cell = Data.define(:command, :option, :offered, :reason)

      # A route of the server: its +tool+ (nil for a desk route) and the
      # arguments it carries.
      Route = Data.define(:name, :tool, :arguments)

      APP_JS = File.expand_path("public/app.js", __dir__)

      def self.load(path = MCP::Parity::CONFIG, commands: nil, reader_commands: nil, routes: nil, app_js: nil)
        new(YAML.safe_load_file(path), commands: commands || default_commands,
                                       reader_commands: reader_commands || ReaderCommands::NAMES,
                                       routes: routes || default_routes,
                                       app_js: app_js || File.read(APP_JS, encoding: Encoding::UTF_8))
      end

      def self.default_commands
        require_relative "../cli"
        Nabu::CLI.all_commands
      end
      private_class_method :default_commands

      # Every route the server answers: the tool routes with their
      # allowlists and defaults, then the desk's.
      def self.default_routes
        require_relative "app"
        tool_routes = App::ENDPOINTS.map do |name, (tool, arguments)|
          Route.new(name: name, tool: tool, arguments: arguments + App::ENDPOINT_DEFAULTS.fetch(name, {}).keys)
        end
        tool_routes + Desk::ENDPOINTS.map { |name, arguments| Route.new(name: name, tool: nil, arguments: arguments) }
      end
      private_class_method :default_routes

      # +config+: the parsed parity file; +commands+: name → Thor command;
      # +reader_commands+: the reader's command names; +routes+: Route
      # list; +app_js+: the page script's text.
      def initialize(config, commands:, reader_commands:, routes:, app_js:)
        @config = config
        @commands = commands
        @reader_commands = reader_commands
        @routes = routes.to_h { |route| [route.name, route] }
        @app_js = app_js
      end

      def screens = @config["screens"] || {}

      def screen_routes = @config["screen_routes"] || {}

      # Reader commands the file gives no entry.
      def unscreened
        (@reader_commands - screens.keys).map do |command|
          "nabu #{command}: no entry under screens: — name its screen and routes, or give `none:` with the " \
            "reason no screen answers it"
        end
      end

      # Every reader-facing option of every command a screen answers.
      def cells
        @cells ||= @reader_commands.flat_map do |command|
          entry = screens[command]
          next [] if entry.nil? || entry.key?("none")

          offers = Array(entry["offers"])
          gaps = entry["gaps"] || {}
          reader_options(command).map do |option|
            Cell.new(command: command, option: option, offered: offers.include?(option),
                     reason: reason(gaps[option]))
          end
        end
      end

      # Options neither offered nor excused, each named in words.
      def undeclared
        cells.select { |cell| !cell.offered && cell.reason.nil? }.map do |cell|
          "nabu #{cell.command} --#{dashed(cell.option)}: on no screen — offer it on a screen (and list it " \
            "under screens: #{cell.command}: offers:) or give the reason under screens: #{cell.command}: gaps:"
        end
      end

      # Declarations the command, the routes or the page no longer bear out.
      def stale
        problems = (screens.keys - @reader_commands).map { |command| "screens: #{command}: not a reader command" }
        screens.each do |command, entry|
          next if entry.key?("none")

          problems.concat(stale_routes(command, entry))
          problems.concat(stale_options(command, entry))
        end
        problems + (screen_routes.keys - @routes.keys).map do |name|
          "screen_routes: #{name}: the server has no such route"
        end
      end

      # Routes no screen calls: not named in the file, or never called by
      # the page's script; and routes the file names that the page never
      # calls.
      def uncalled_routes
        named = screens.values.flat_map { |entry| Array(entry["routes"]) } + screen_routes.keys
        @routes.keys.filter_map do |name|
          if !named.include?(name)
            "route /api/#{name}: no screen entry names it (screens: COMMAND: routes:, or screen_routes:)"
          elsif !called?(name)
            "route /api/#{name}: named in config/mcp_parity.yml, but no screen of app.js calls it"
          end
        end
      end

      # The column as Markdown: per reader command, its screen, routes,
      # the options offered, and each option not offered with its reason.
      def markdown
        lines = ["| Command | Screen | Routes | On the screen | Not on the screen |", "| --- | --- | --- | --- | --- |"]
        @reader_commands.each do |command|
          entry = screens[command]
          lines << if entry.nil? || entry.key?("none")
                     "| `nabu #{command}` | — | — | — | #{entry ? entry['none'] : '**undeclared**'} |"
                   else
                     row(command, entry)
                   end
        end
        lines.concat(gap_lines)
        "#{lines.join("\n")}\n"
      end

      private

      def reader_options(command)
        thor = @commands[command] or return []
        skip = (@config["every_command"] || {}).keys
        thor.options.keys.map { |key| key.to_s.tr("-", "_") } - skip
      end

      def stale_routes(command, entry)
        Array(entry["routes"]).reject { |name| @routes.key?(name) }.map do |name|
          "screens: #{command}: routes: #{name}: the server has no such route"
        end
      end

      def stale_options(command, entry)
        options = reader_options(command)
        offers = Array(entry["offers"])
        gaps = (entry["gaps"] || {}).keys
        problems = (offers + gaps - options).uniq.map { |option| "nabu #{command} --#{dashed(option)}: no such option" }
        problems.concat((offers & gaps).map do |option|
          "nabu #{command} --#{dashed(option)}: offered on a screen and excused under gaps: — drop the reason"
        end)
        (offers & options).reject { |option| carried?(entry, option) }.each do |option|
          problems << "nabu #{command} --#{dashed(option)}: listed as offered, but none of its routes " \
                      "(#{Array(entry['routes']).join(', ')}) carries it"
        end
        problems + stale_route_reasons(command, entry, options)
      end

      # The two shared reasons that speak of the route are checked against
      # it: `no_control` (the route carries it) and `route_lacks` (it does
      # not).
      def stale_route_reasons(command, entry, options)
        (entry["gaps"] || {}).filter_map do |option, given|
          next unless options.include?(option)

          if given == "no_control" && !carried?(entry, option)
            "nabu #{command} --#{dashed(option)}: excused as no_control, but no route of it carries it (route_lacks?)"
          elsif given == "route_lacks" && carried?(entry, option)
            "nabu #{command} --#{dashed(option)}: excused as route_lacks, but a route of it carries it now " \
              "(offer it, or no_control)"
          end
        end
      end

      # A gap's reason: its words, or the words of the shared reason it
      # names (screen_reasons:).
      def reason(given)
        return nil if given.nil?

        (@config["screen_reasons"] || {}).fetch(given, given)
      end

      # Whether one of the entry's routes carries the option's argument, or
      # the entry names the route whose answer IS the option (answered_by:,
      # a listing route with no arguments).
      def carried?(entry, option)
        answered = (entry["answered_by"] || {})[option]
        return Array(entry["routes"]).include?(answered) && @routes.key?(answered) if answered

        Array(entry["routes"]).any? do |name|
          route = @routes[name] or next false
          arguments_for(entry, route, option).intersect?(route.arguments)
        end
      end

      # The tool arguments that may stand for +option+ on +route+.
      def arguments_for(entry, route, option)
        names = [option, *Array((entry["aliases"] || {})[option])]
        aliases = route.tool ? (@config.dig("pairs", route.tool, "aliases") || {}) : {}
        aliases.each { |argument, options| names << argument if Array(options).include?(option) }
        names.uniq
      end

      # A route the page script calls: by name in a call (api("name", …)),
      # or as the first word of a dispatch table's row that a call reads
      # (["name", …], the statistics panels and the vocabulary modes).
      def called?(name)
        quoted = Regexp.escape(name)
        @app_js.match?(/\bapi\(\s*"#{quoted}"/) || @app_js.match?(/\[\s*"#{quoted}",/)
      end

      def row(command, entry)
        by = cells.select { |cell| cell.command == command }
        offered = by.select(&:offered).map { |cell| "`--#{dashed(cell.option)}`" }
        missing = by.reject(&:offered).map do |cell|
          "`--#{dashed(cell.option)}`#{'⚠' if cell.reason.nil?}"
        end
        routes = Array(entry["routes"]).map { |name| "`/api/#{name}`" }
        "| `nabu #{command}` | #{entry['screen']} | #{routes.join(', ')} | #{list(offered)} | #{list(missing)} |"
      end

      def gap_lines
        gaps = cells.reject(&:offered)
        return [] if gaps.empty?

        ["", "| Command | Not on the screen | Reason |", "| --- | --- | --- |"] + gaps.map do |cell|
          "| `nabu #{cell.command}` | `--#{dashed(cell.option)}` | #{cell.reason || '**undeclared**'} |"
        end
      end

      def list(items) = items.empty? ? "—" : items.join(", ")

      def dashed(option) = option.tr("_", "-")
    end
  end
end
