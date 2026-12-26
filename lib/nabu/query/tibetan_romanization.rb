# frozen_string_literal: true

require_relative "../normalize"

module Nabu
  module Query
    # A query typed in Wylie, read the way some Tibetan columns of the
    # Bibliotheca Polyglotta (polyglotta-tlb) are romanized: the older
    # Indological transliteration writes ṅ ñ ś ź where Wylie writes ng ny
    # sh zh (v1119-xct1: "las gaṅ źe na | … las kyi mtshan ñid"), and the
    # index folds the marks away, so those columns are held as "gan ze na",
    # "mtshan nid". Other columns of the same source are in Wylie itself,
    # so the query as typed is always kept; the a-chung (' and ’) already
    # folds alike. Query-side only: the index is untouched and the reading
    # answers on the live library at once.
    #
    # Scoped: a search confined to the source, or asserting a Tibetan
    # language. Unscoped, the bare letters are other languages' words
    # (English "shine" would become Latin "sine").
    module TibetanRomanization
      # census: the one source whose Tibetan columns use the older
      # romanization (2026-12-26); a new one is added when it is loaded.
      SOURCES = %w[polyglotta-tlb].freeze
      # const: the Tibetan language codes (Classical, modern, Old).
      LANGUAGES = %w[xct bod otb].freeze
      # Wylie digraph → the bare letter the folded index holds for the
      # older transliteration's ṅ ñ ś ź. tsh is ts + h (tsha), never ś.
      DIGRAPHS = [[/ng/, "n"], [/ny/, "n"], [/(?<!t)sh/, "s"], [/zh/, "z"]].freeze

      module_function

      def scope?(lang:, source:, sources:)
        listed = Array(sources)
        SOURCES.include?(source) || (listed.any? && (listed - SOURCES).empty?) ||
          LANGUAGES.include?(lang.to_s.downcase.split(/[-_]/).first)
      end

      # The query with Wylie's digraphs read as the bare letters, or nil
      # when it has none (or is not in Latin letters).
      def reading(query)
        src = Nabu::Normalize.nfc(query.to_s).downcase
        return nil unless src.match?(/\p{Latin}/) && DIGRAPHS.any? { |pattern, _| src.match?(pattern) }

        DIGRAPHS.reduce(src) { |text, (pattern, letter)| text.gsub(pattern, letter) }
      end
    end
  end
end
