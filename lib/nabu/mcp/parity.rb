# frozen_string_literal: true

require "yaml"

module Nabu
  module MCP
    # The parity of the command line and the assistant's tools, generated
    # from the two option lists: each tool's input schema against the Thor
    # options of the command that answers the same question
    # (config/mcp_parity.yml pairs them). Every option one side has and the
    # other lacks is a gap; a gap is DECLARED when the file gives its
    # reason. test/mcp/parity_test.rb fails on an undeclared gap, and
    # `rake mcp:parity` prints the table as Markdown for the tooling board.
    class Parity
      CONFIG = File.expand_path("../../../config/mcp_parity.yml", __dir__)

      # One option compared: +side+ :both, :cli (the command only) or
      # :tool (the tool only); +reason+ the declared reason of a gap (nil
      # when undeclared, or on :both).
      Cell = Data.define(:tool, :command, :name, :side, :reason)
      # A gap declared in the file that the two lists no longer show.
      Stale = Data.define(:tool, :side, :name)

      def self.load(path = CONFIG, commands: nil, tools: nil)
        new(YAML.safe_load_file(path), commands: commands || default_commands, tools: tools || Tools::TOOLS)
      end

      def self.default_commands
        require_relative "../cli"
        Nabu::CLI.all_commands
      end
      private_class_method :default_commands

      # +config+: the parsed file; +commands+: name → Thor command;
      # +tools+: the tool table (name → {input_schema:, …}).
      def initialize(config, commands:, tools:)
        @config = config
        @commands = commands
        @tools = tools
      end

      def pairs = @config.fetch("pairs")

      # Every compared option, tool by tool, in table order.
      def cells
        @cells ||= @tools.keys.flat_map { |tool| tool_cells(tool) }
      end

      # The gaps the file gives no reason for.
      def undeclared = cells.select { |cell| cell.side != :both && cell.reason.nil? }

      # Tools the file pairs with no command, or pairs with a command that
      # does not exist.
      def unpaired
        @tools.keys.reject { |tool| pairs.key?(tool) && @commands.key?(pairs.dig(tool, "command").to_s) }
      end

      # Reader commands no tool answers and the file does not name.
      def commands_without_reason(reader_commands)
        answered = pairs.values.map { |pair| pair["command"] }
        reader_commands - answered - (@config["no_tool"] || {}).keys
      end

      # Declared gaps the lists no longer show (closed since).
      def stale
        declared = (@config["gaps"] || {}).flat_map do |tool, sides|
          sides.flat_map { |side, names| names.keys.map { |name| [tool, side.to_sym, name] } }
        end
        open = cells.reject { |cell| cell.side == :both }.map { |cell| [cell.tool, cell.side, cell.name] }
        (declared - open).map { |tool, side, name| Stale.new(tool: tool, side: side, name: name) }
      end

      # The table as Markdown: per tool, the shared options, then each gap
      # with its reason; the reader commands no tool answers at the end.
      def markdown(reader_commands: [])
        lines = ["| Tool | Command | Both | Command only | Tool only |", "| --- | --- | --- | --- | --- |"]
        cells.group_by(&:tool).each do |tool, rows|
          by_side = rows.group_by(&:side)
          lines << "| `#{tool}` | `nabu #{pairs.dig(tool, 'command')}` | #{names(by_side[:both])} | " \
                   "#{names(by_side[:cli], dash: true)} | #{names(by_side[:tool])} |"
        end
        lines.concat(gap_lines)
        lines.concat(no_tool_lines(reader_commands))
        "#{lines.join("\n")}\n"
      end

      private

      def tool_cells(tool)
        pair = pairs[tool] or return []
        command = pair["command"]
        cli = cli_options(command)
        params = @tools.fetch(tool).fetch(:input_schema).fetch(:properties).keys.map(&:to_s)
        params -= Array(pair["positional"])
        aliases = pair["aliases"] || {}
        matched_cli = []
        cells = params.map do |param|
          wanted = Array(aliases.fetch(param, param))
          hit = wanted & cli
          matched_cli.concat(hit)
          next cell(tool, command, param, :both) unless hit.empty?

          cell(tool, command, param, :tool)
        end
        cells + (cli - matched_cli).map { |option| cell(tool, command, option, :cli) }
      end

      def cli_options(command)
        thor = @commands[command.to_s] or return []
        thor.options.keys.map { |key| key.to_s.tr("-", "_") }
      end

      def cell(tool, command, name, side)
        Cell.new(tool: tool, command: command, name: name, side: side, reason: reason(tool, name, side))
      end

      def reason(tool, name, side)
        return nil if side == :both
        return @config.dig("every_tool", name) if side == :tool && @config.dig("every_tool", name)
        return @config.dig("every_command", name) if side == :cli && @config.dig("every_command", name)

        @config.dig("gaps", tool, side.to_s, name)
      end

      def names(cells, dash: false)
        list = Array(cells).map do |cell|
          name = dash ? "--#{cell.name.tr('_', '-')}" : cell.name
          "`#{name}`#{'⚠' if cell.side != :both && cell.reason.nil?}"
        end
        list.empty? ? "—" : list.join(", ")
      end

      def gap_lines
        gaps = cells.reject { |cell| cell.side == :both }
        return [] if gaps.empty?

        ["", "| Tool | Gap | Reason |", "| --- | --- | --- |"] + gaps.map do |cell|
          name = cell.side == :cli ? "--#{cell.name.tr('_', '-')} (command only)" : "#{cell.name} (tool only)"
          "| `#{cell.tool}` | `#{name}` | #{cell.reason || '**undeclared**'} |"
        end
      end

      def no_tool_lines(reader_commands)
        without = reader_commands - pairs.values.map { |pair| pair["command"] }
        return [] if without.empty?

        ["", "| Command with no tool | Reason |", "| --- | --- |"] +
          without.map { |command| "| `nabu #{command}` | #{@config.dig('no_tool', command) || '**undeclared**'} |" }
      end
    end
  end
end
