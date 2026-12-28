# frozen_string_literal: true

require_relative "sign_list_facts"

module Nabu
  module Query
    # The sign lookup's lens over the held sign lists' numbers for the signs
    # Unicode does not encode (registered on one line in SignLookup::LENSES):
    # SigLA's A1000 and A1001 (composite signs the database numbered) and
    # N800 (the abstract number sign) answer with what the list says of
    # them. A number whose sign Unicode encodes is the sign-number lens's —
    # it opens that sign's Unicode card, which carries the same facts.
    # Read under "any" only, for an input shaped like a list number.
    module SignListLens
      INPUT = /\A[A-Za-z]{1,3}\s*\d{1,4}[A-Za-z]?\z/

      def self.id = "sign-list"

      def self.serves?(qualifier) = qualifier == "any"

      def self.answer(input, sources, **)
        return nil unless input.to_s.strip.match?(INPUT)

        ucd = sources.ucd
        facts = SignListFacts.new(catalog: sources.catalog, ucd: ucd).for_number(input).reject(&:codepoint)
        return nil if facts.empty?

        payload = { "kind" => id, "input" => input, "sign_lists" => Query::Char.serialize(facts) }
        summary = facts.map { |fact| [fact.script, fact.number, fact.name].compact.join(" ") }.join(" · ")
        SignLookup::Group.new(lens: id, as: "any", label: "sign-list number", count: facts.size, summary: summary,
                              payload: payload, result: facts)
      end

      # The command line's lines for the group.
      def self.text_lines(group)
        ["#{group.result.size} sign#{'s' unless group.result.one?} no Unicode character encodes, " \
         "by the list's number"] + SignListFacts.text_lines(group.result)
      end
    end
  end
end
