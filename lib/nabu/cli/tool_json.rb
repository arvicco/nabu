# frozen_string_literal: true

require "json"

# Nabu::CLI — `--json` on the reading commands (search, concord, lemma,
# define, etym). Carved out of lib/nabu/cli.rb, the registry that loads it.
module Nabu
  class CLI < Thor
    # The machine-readable answer of a reading command is the record the
    # assistant tool gives for the same request — one shape for both, so a
    # script and an assistant read the same keys. The command's options are
    # turned into the tool's arguments by reading the command-line builder's
    # table backwards (MCP::EquivalentCommand::SPECS: tool argument →
    # switch), the tool is run on the same read-only stores the assistant
    # server opens, and its record is printed as JSON on stdout, with
    # nothing else there.
    #
    # Two differences from the assistant's call, both the command line's own
    # stance: every licence class is served (the command line reads the
    # library on the reader's own machine; the assistant tools withhold
    # private and restricted texts unless asked), and the page size is the
    # command's own default, within the tool's ceiling. An option the record
    # cannot carry is refused naming it, never dropped in silence; the
    # presentation switches (--display, --long) change only how a page
    # prints and are ignored.
    module ToolJson
      # const: the commands that print the assistant tool's record — code, not corpus
      TOOLS = { "search" => "nabu_search", "concord" => "nabu_concord", "lemma" => "nabu_lemma",
                "define" => "nabu_define", "etym" => "nabu_etym", "collocates" => "nabu_collocates",
                "keywords" => "nabu_keywords", "freq" => "nabu_freq" }.freeze

      # The lemma card has no line in the command-line builder's table
      # (the tool gives no command line); its one argument and switch.
      LEMMA_SPEC = { command: "lemma", positional: "lemma",
                     options: [{ arg: "language", switch: "--lang", kind: :value }.freeze] }.freeze

      # const: switches that change how a page prints, never what it holds
      # (--descent prints the line of descent the record always carries)
      PRESENTATION = %w[--display --long --descent].freeze

      OPTION_HELP = "Print the record the assistant tool gives for this request, as JSON on stdout " \
                    "(every licence class; options the record cannot carry are refused)"

      def self.spec(tool)
        tool == "nabu_lemma" ? LEMMA_SPEC : MCP::EquivalentCommand::SPECS.fetch(tool)
      end

      # The tool's arguments for a command line: +word+ is the command's
      # positional text (nil or empty when none), +options+ Thor's parsed
      # options, +table+ the command's option definitions. A value left at
      # the command's default is not passed, except a page size whose
      # default differs from the tool's (search prints 20 hits, the tool 10).
      def self.arguments(tool, word:, options:, table:, command:)
        spec = spec(tool)
        properties = MCP::Tools::TOOLS.fetch(tool).fetch(:input_schema).fetch(:properties)
        args = {}
        word = word.to_s.strip
        args[spec.fetch(:positional)] = word unless word.empty?
        used = []
        spec.fetch(:options).each do |opt|
          thor = table.values.find { |option| option.switch_name == opt[:switch] } or next
          used << thor.name
          value = options[thor.name]
          next if value.nil? || value == false
          next if value == thor.default && opt[:cli_default] == opt[:tool_default] && opt[:kind] != :flag

          args[opt[:arg]] = convert(opt, value, properties[opt[:arg].to_sym], command)
        end
        refuse_unsupported!(table, options, used, command)
        args["include_restricted"] = true if properties.key?(:include_restricted)
        args["total"] = true if tool == "nabu_search" && search_total?(args)
        args
      end

      # const: the search arguments under which the tool counts no total
      # beside its page (a count, a walk, near, words and the lanes)
      UNTOTALLED = %w[count scan near words similar_to sense fuzzy translations annotations exact word fold sign
                      charset signset radical strokes char_component gloss_lines].freeze

      # A search page carries its exact total, as the front end's does: a
      # plain query or lemma page, counted within the tool's time budget
      # (past it, `total_note` says so in place of the number).
      def self.search_total?(args)
        return false unless args["query"] || args["lemma"]
        return false if args["gloss"] && !args["lemma"]

        UNTOTALLED.none? { |key| args.key?(key) }
      end

      # The record a tool result carries: its JSON payload, or — for an
      # answer given in words (a corpus state: no index yet, rebuilding) —
      # {"note": text}. A refused request raises with the tool's words.
      def self.record(result)
        text = Array(result[:content]).first&.fetch(:text, nil).to_s
        raise Thor::Error, text if result[:isError]
        return { "note" => text } unless text.start_with?("{")

        JSON.parse(text)
      rescue JSON::ParserError
        { "note" => text }
      end

      def self.convert(opt, value, property, command)
        return facets(value, command) if opt[:kind] == :facets
        return true if opt[:kind] == :flag
        return Array(value).map(&:to_s) if opt[:kind] == :repeat

        case property && property[:type]
        when "integer" then integer(value, opt[:switch], command)
        when "number" then value
        else value.to_s
        end
      end

      def self.integer(value, switch, command)
        return value if value.is_a?(Integer)
        return value.to_i if value.is_a?(Float) && value == value.floor
        return Integer(value, 10) if value.is_a?(String) && value.match?(/\A-?\d+\z/)

        raise Thor::Error, "#{command}: #{switch} takes a whole number"
      end

      def self.facets(value, command)
        Array(value).to_h do |pair|
          name, pattern = pair.to_s.split("=", 2)
          raise Thor::Error, "#{command}: --facet takes NAME=PATTERN" if pattern.nil? || name.strip.empty?

          [name.strip, pattern.strip]
        end
      end

      def self.refuse_unsupported!(table, options, used, command)
        given = table.values.filter_map do |option|
          next if used.include?(option.name) || option.name == "json" || PRESENTATION.include?(option.switch_name)

          value = options[option.name]
          option.switch_name unless value.nil? || value == option.default || value == false
        end
        return if given.empty?

        raise Thor::Error, "#{command} --json does not take #{given.join(', ')}: the record the assistant tool " \
                           "gives has no place for it — drop it, or run the command without --json"
      end
      private_class_method :convert, :integer, :facets, :refuse_unsupported!, :search_total?
    end

    no_commands do
      # The --json answer of +command+ (search, concord, lemma, define,
      # etym) for the positional text +word+.
      def print_tool_json(command, word)
        tool = ToolJson::TOOLS.fetch(command)
        table = self.class.all_commands.fetch(command).options
        args = ToolJson.arguments(tool, word: word, options: options, table: table, command: command)
        result = mcp_tools(Nabu::Config.load, settle_vectors: false).call(tool, args)
        say JSON.pretty_generate(ToolJson.record(result))
      rescue Nabu::MCP::Tools::InvalidArguments => e
        raise Thor::Error, "#{command}: #{e.message}"
      end
    end
  end
end
