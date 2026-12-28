# frozen_string_literal: true

require_relative "../normalize"
require_relative "match_mark"
require_relative "stored_snippet"

module Nabu
  module Query
    # The words of a query that a hit's snippet does not show.
    #
    # A plain query of several words requires every word in the passage
    # (FTS5's implicit AND; `search --help`). The snippet is a window of
    # about eighty characters, so in a long passage some of the words stand
    # outside it and the reader, seeing only the marked ones, takes the hit
    # for a match on fewer words (Celsus' preface for "Gallia est omnis
    # divisa": "medicina ⟪diuisa⟫ ⟪est⟫" in the window, Gallia and omnis
    # further on). The hit names them: each query word, or quoted phrase,
    # that no mark in the window carries, as the reader typed it.
    module SnippetElsewhere
      module_function

      # The units of +query+ (its quoted phrases, then its loose words, as
      # typed) that no mark in +snippet+ carries; [] for a query of one
      # unit or a snippet with no mark at all (a leading window).
      def words(snippet:, query:, language:)
        units = units(query)
        marks = snippet.to_s.scan(MatchMark::PATTERN).flatten
        return [] if units.size < 2 || marks.empty?

        shown = marks.map { |mark| fold(mark, language) }
        units.reject do |unit|
          needles = StoredSnippet.folded_needles(unit.delete("*"), language)
          needles.any? { |needle| shown.any? { |mark| mark.include?(needle) } }
        end
      end

      def units(query)
        text = query.to_s
        phrases = text.scan(/"([^"]+)"/).flatten.map(&:strip)
        loose = text.gsub(/"[^"]*"/, " ").split.reject { |word| word.delete("*").empty? }
        (phrases + loose).reject(&:empty?).uniq
      end

      def fold(mark, language)
        Nabu::Normalize.search_form(mark.gsub(StoredSnippet::SPLIT_MARK, ""), language: language)
      end
    end
  end
end
