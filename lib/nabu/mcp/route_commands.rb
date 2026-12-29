# frozen_string_literal: true

# EquivalentCommand is read at call time: the tool table (mcp/tools.rb)
# loads it after the tools whose constants it reads.
module Nabu
  module MCP
    # The one box's decision (Query::Route) as a record: the screen and the
    # arguments its address takes, what the input was taken for, and for
    # the chosen reading and every other one the command a reader could
    # type for the same answer — built by EquivalentCommand from the
    # arguments that screen hands its tool, so the line is the one the
    # screen itself shows under its answer.
    module RouteCommands
      # const: screen → [tool, screen arguments → the tool arguments that screen sends]
      TOOLS = {
        "read" => ["nabu_show", ->(a) { { "urn" => a["urn"] } }],
        "define" => ["nabu_define", ->(a) { { "lemma" => a["w"], "lang" => a["lang"] }.compact }],
        "sign" => ["nabu_char", ->(a) { { "query" => a["q"] } }],
        "search" => ["nabu_search", ->(a) { { "query" => a["q"], "limit" => 20 } }],
        "place" => ["nabu_place", ->(a) { { "query" => a["q"] } }],
        "language" => ["nabu_language", ->(a) { { "code" => a["code"] } }],
        "source" => ["nabu_list", ->(a) { { "browse" => "card", "source" => a["slug"] } }],
        "lemma" => ["nabu_lemma", ->(a) { { "lemma" => a["w"], "language" => a["lang"] }.compact }],
        "descent" => ["nabu_etym", ->(a) { { "lemma" => a["w"], "limit" => 10 }.merge(a.slice("lang")) }],
        "align" => ["nabu_align", ->(a) { { "ref" => a["ref"], "work" => a["work"] }.compact }],
        "signs" => ["nabu_signs", ->(a) { { a["q"].to_s.start_with?("urn:") ? "urn" : "text" => a["q"] } }]
      }.freeze

      module_function

      # The command line for one reading; nil for no screen.
      def command(screen, args)
        tool, arguments = TOOLS[screen]
        return nil unless tool

        EquivalentCommand.build(tool, arguments.call(args))&.command
      end

      # The record: screen, args, took_as, rule, command, also (each
      # screen, args, label, command).
      def payload(decision)
        {
          screen: decision.screen, args: decision.args, took_as: decision.took_as, rule: decision.rule,
          command: command(decision.screen, decision.args),
          also: decision.also.map do |choice|
            { screen: choice.screen, args: choice.args, label: choice.label,
              command: command(choice.screen, choice.args) }
          end
        }
      end
    end
  end
end
