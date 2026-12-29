# frozen_string_literal: true

require_relative "../normalize"

module Nabu
  module Query
    # Exact consonants where the transliteration's marks ARE consonants.
    #
    # The library's search fold is diacritic-blind on purpose (ἦ finds η,
    # kṛṣṇa finds krsna). In the consonantal transliteration of Ugaritic
    # and its alphabetic neighbours the mark is a phoneme: ḫ, ḥ and h are
    # three consonants, as are t and ṯ, s, ṣ and š (J. Tropper,
    # Ugaritische Grammatik, 2000, §21–§32). Folded, ḫlm "dream" finds
    # hlm "strike" and ḥlm. So for those texts a hit stands only when the
    # word is held with the consonants as typed (case aside); the fold is
    # the fallback, never lost:
    #
    # - a passage of another language is never judged (the fold stands);
    # - a judged passage where the typed term cannot be found as a word
    #   even under the fold (it matched through a bridge) is kept;
    # - a passage that holds the term only under the fold is SET ASIDE and
    #   counted by the form it holds, so the reader is told what the fold
    #   would add (and --fold adds it back);
    # - when nothing holds the term as typed, the folded hits are served,
    #   said so.
    #
    # Query-side only: the index is untouched, so it answers on the live
    # library at once.
    class ConsonantExact
      # const: the languages written in a consonantal transliteration whose
      # marks are phonemes — Ugaritic, Hurrian in the Ugaritic alphabet,
      # Phoenician and Punic, Ancient North Arabian, Old South Arabian
      LANGUAGES = %w[uga xhu phn xpu xna xsa].freeze
      # const: sources whose every line is such a transliteration, whatever
      # language the line is filed under (the CUC's undetermined lines)
      SOURCES = %w[cuc].freeze
      WORD = /[[:alpha:]\p{M}\p{N}]+/
      EDGE = /\A[^[:alpha:]\p{M}\p{N}]+|[^[:alpha:]\p{M}\p{N}]+\z/
      # FTS operators a reader may type between terms.
      OPERATORS = %w[and or not near].freeze

      attr_reader :terms, :set_aside, :forms

      # nil unless +query+ carries a Latin letter (nothing else is judged).
      def self.for(query)
        terms = query_terms(query)
        terms.empty? ? nil : new(terms)
      end

      # The typed words, NFC and lower case, a trailing * kept (a prefix).
      def self.query_terms(query)
        text = Nabu::Normalize.nfc(query.to_s).downcase
        return [] unless text.match?(/\p{Latin}/)

        text.tr('"()', "   ").split(/\s+/).filter_map do |token|
          prefix = token.end_with?("*")
          core = token.delete_suffix("*").gsub(EDGE, "")
          next if core.empty? || OPERATORS.include?(core)

          prefix ? "#{core}*" : core
        end
      end

      # Whether a scope (a --lang, a --source or source list) is all such
      # text: the search then reads its candidates through #keep?.
      def self.scope?(lang:, source:, sources:)
        return true if LANGUAGES.include?(Nabu::Normalize.primary_subtag(lang.to_s.downcase))

        listed = Array(sources) | Array(source)
        listed.any? && (listed - SOURCES).empty?
      end

      def initialize(terms)
        @terms = terms
        @set_aside = 0
        @forms = Hash.new(0)
        @verdicts = {}
      end

      # Whether a hit row ({language:, urn:, text:}) stands; a row set
      # aside is counted under the forms it holds.
      # A row is judged once (a page and its completion walk may both ask).
      def keep?(row)
        return true unless judged?(row[:language], row[:urn])

        key = row[:urn] || row[:text]
        return @verdicts[key] if @verdicts.key?(key)

        held = folded_forms(row[:text].to_s, row[:language], row[:urn])
        unless held.nil?
          @set_aside += 1
          held.each { |form| @forms[form] += 1 }
        end
        @verdicts[key] = held.nil?
      end

      def any_set_aside? = @set_aside.positive?

      # The reader's line, or nil when nothing was set aside. +served+:
      # the hits that stood; +fallback+: none stood, the fold was served.
      def note(fallback: false)
        return nil unless any_set_aside?

        typed = @terms.join(" ")
        held = @forms.sort_by { |form, count| [-count, form] }.first(5).map { |form, count| "#{form} #{count}" }
        if fallback
          "no passage read holds #{typed} with these consonants; shown under the fold, which reads " \
            "#{held.join(', ')} as the same word"
        else
          "the consonants as typed: #{plural(@set_aside)} holding only a like word under the fold " \
            "(#{held.join(', ')}) set aside — --fold includes them"
        end
      end

      private

      def plural(count) = count == 1 ? "1 passage" : "#{count} passages"

      def judged?(language, urn)
        LANGUAGES.include?(Nabu::Normalize.primary_subtag(language.to_s)) ||
          SOURCES.include?(Nabu::Normalize.urn_source(urn))
      end

      # nil when every term is held as typed, or some term is not found
      # even folded (a bridge matched it: not judged); else the folded
      # forms the passage holds in place of the typed ones. A word is read
      # across an editor's bracket inside it exactly as the index joins it
      # (Normalize.join_split_words): ḥ[l]m is ḥlm, [ḫ]lm is ḫlm.
      def folded_forms(text, language, urn)
        joined = Nabu::Normalize.join_split_words(Nabu::Normalize.nfc(text).downcase, language: language, urn: urn)
        words = joined.scan(WORD).uniq
        held = []
        @terms.each do |term|
          exact = words.select { |word| hit?(word, term) }
          next unless exact.empty?

          folded = words.select { |word| hit?(fold(word, language), fold(term, language)) }
          return nil if folded.empty?

          held.concat(folded)
        end
        held.empty? ? nil : held.uniq
      end

      def hit?(word, term)
        term.end_with?("*") ? word.start_with?(term.delete_suffix("*")) : word == term
      end

      def fold(text, language)
        prefix = text.end_with?("*")
        folded = Nabu::Normalize.search_form(text.delete_suffix("*"), language: language)
        prefix ? "#{folded}*" : folded
      end
    end
  end
end
