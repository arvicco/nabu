# frozen_string_literal: true

require_relative "../lila"
require_relative "form_tables"
require_relative "published_form_lemma"
require_relative "language_aliases"

module Nabu
  module Query
    # Which lemmas are closed-class words (prepositions, conjunctions,
    # determiners, pronouns, particles, numerals, interjections), for the
    # languages whose part of speech the library holds precompiled:
    #
    # - Latin, through the LiLa form table (Query::FormTables, the "lat"
    #   lane): a lemma is closed-class when one of LiLa's lemmas (not a
    #   hypolemma) spelled as it is carries one of those parts of speech —
    #   `et`, a conjunction there, is closed though LiLa also lists a noun
    #   `et`;
    # - Ancient Greek, through the published GLAUx form–lemma table
    #   (Query::PublishedFormLemma, the "grc" lane — the treebank's own
    #   AGDT tags): a lemma is closed-class when the word class most
    #   attested for the lemma spelled as it is, is one of GREEK_CLOSED
    #   (καί a conjunction, ὁ the article, γάρ a particle). The negations
    #   οὐ and μή are adverbs in those tags and stay.
    #
    # Every other language answers held? false, and the reader says that
    # no part of speech was held.
    class WordClasses
      # const: LiLa's closed-class parts of speech — the Universal Dependencies closed classes, by LiLa's names
      CLOSED = %w[adposition coordinating_conjunction subordinating_conjunction determiner pronoun particle
                  numeral interjection].freeze

      # const: the AGDT word classes (PublishedFormLemma::AGDT_CLASSES names) that are closed
      GREEK_CLOSED = %w[article conjunction particle preposition pronoun numeral interjection exclamation].freeze

      # +latin+ a resolver answering #lookup(form) with Lila::Record values
      # (FormTables::LatinResolver), or nil when the table is not built;
      # +greek+ one answering #lemma_class(key) (PublishedFormLemma::Resolver),
      # or nil.
      def initialize(latin: nil, greek: nil)
        @latin = latin
        @greek = greek
      end

      # For one language, over the instance's form-table shelf: the Latin
      # table is opened (and its freshness checked) only for Latin, the
      # Greek one only for Greek; a lane not fresh holds nothing.
      def self.load_for(language, config: nil)
        case LanguageAliases.canonical(language)
        when "lat"
          config ||= Nabu::Config.load
          new(latin: FormTables.resolver("lat", path: config.form_tables_path, canonical_dir: config.canonical_dir))
        when "grc"
          config ||= Nabu::Config.load
          new(greek: PublishedFormLemma.resolver("grc", path: config.form_tables_path,
                                                        canonical_dir: config.canonical_dir))
        else new
        end
      end

      def held?(language)
        case LanguageAliases.canonical(language)
        when "lat" then !@latin.nil?
        when "grc" then !@greek.nil?
        else false
        end
      end

      def closed?(language, key)
        return false unless held?(language)
        return GREEK_CLOSED.include?(@greek.lemma_class(key)) if LanguageAliases.canonical(language) == "grc"

        folded = Nabu::Lila.fold(key)
        @latin.lookup(key).any? do |record|
          !record.hypolemma && Nabu::Lila.fold(record.form.to_s) == folded && CLOSED.include?(record.pos)
        end
      end
    end
  end
end
