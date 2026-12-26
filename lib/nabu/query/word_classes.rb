# frozen_string_literal: true

require_relative "../lila"
require_relative "form_tables"
require_relative "language_aliases"

module Nabu
  module Query
    # Which lemmas are closed-class words (prepositions, conjunctions,
    # determiners, pronouns, particles, numerals, interjections), for the
    # languages whose part of speech the library holds precompiled. Today
    # that is Latin, through the LiLa form table (Query::FormTables, the
    # "lat" lane): a lemma is closed-class when one of LiLa's lemmas (not a
    # hypolemma) spelled as it is carries one of those parts of speech —
    # `et`, a conjunction there, is closed though LiLa also lists a noun
    # `et`. Every other language answers held? false, and the reader says
    # that no part of speech was held.
    class WordClasses
      # const: LiLa's closed-class parts of speech — the Universal Dependencies closed classes, by LiLa's names
      CLOSED = %w[adposition coordinating_conjunction subordinating_conjunction determiner pronoun particle
                  numeral interjection].freeze

      # +latin+ a resolver answering #lookup(form) with Lila::Record values
      # (FormTables::LatinResolver), or nil when the table is not built.
      def initialize(latin: nil)
        @latin = latin
      end

      # For one language, over the instance's form-table shelf: the Latin
      # table is opened (and its freshness checked) only for Latin; a lane
      # not fresh holds nothing.
      def self.load_for(language, config: nil)
        return new unless LanguageAliases.canonical(language) == "lat"

        config ||= Nabu::Config.load
        new(latin: FormTables.resolver("lat", path: config.form_tables_path, canonical_dir: config.canonical_dir))
      end

      def held?(language)
        !@latin.nil? && LanguageAliases.canonical(language) == "lat"
      end

      def closed?(language, key)
        return false unless held?(language)

        folded = Nabu::Lila.fold(key)
        @latin.lookup(key).any? do |record|
          !record.hypolemma && Nabu::Lila.fold(record.form.to_s) == folded && CLOSED.include?(record.pos)
        end
      end
    end
  end
end
