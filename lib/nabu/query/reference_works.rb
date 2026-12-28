# frozen_string_literal: true

require_relative "language_aliases"

module Nabu
  module Query
    # The reference works about a language that the library files under
    # it: a modern grammar, dictionary or word list (the kind axis' lexical
    # class — sign-list, word-list, glossary, grammar) written in another
    # language. Wright's Grammar of the Gothic Language (1910, English,
    # filed got + eng) is no Gothic text of the twentieth century, so the
    # diachrony of a Gothic word (`vocab --by-century --lang got`) leaves
    # it out and says so.
    #
    # Three conditions, all read from the catalogue: a lexical kind row;
    # a language facet other than the language asked about (the work's
    # own language beside the one it describes); a date from MODERN_YEAR
    # on — an ancient bilingual glossary (the Latin–Old English glosses
    # of the eighth century) is an attestation of both its languages and
    # stays. A reference work written wholly in the language it describes
    # (a Latin grammar in Latin) is that language's text and stays too.
    module ReferenceWorks
      KIND_FACET = "kind"
      LANGUAGE_FACET = "language"
      # The kind axis' head for words about words (config/kind_classes.yml).
      KIND_HEAD = "lexical"
      # const: the year from which a lexical work in another language is
      # a reference work rather than an attestation — the start of print,
      # the library's own early-print boundary (the print tier's 1500–1800).
      MODERN_YEAR = 1500
      # const: ids per IN-list read
      SLICE = 500

      module_function

      # The ids of the live documents filed under +lang+ (every spelling
      # of the code) that carry a lexical kind and a language facet other
      # than +lang+. Two indexed reads of the facets (the lexical kind
      # rows, then those documents' language rows) and one of documents.
      def ids(catalog, lang)
        return Set.new if lang.nil? || !catalog.table_exists?(:document_facets)

        variants = LanguageAliases.variants(lang)
        subclass = Sequel.&(Sequel[:value] > "#{KIND_HEAD}/", Sequel[:value] < "#{KIND_HEAD}0")
        lexical = catalog[:document_facets].where(facet: KIND_FACET)
                                           .where(Sequel.|({ value: KIND_HEAD }, subclass))
                                           .select_map(:document_id).uniq
        lexical.each_slice(SLICE).with_object(Set.new) do |slice, found|
          # by primary key, the language read in Ruby: a language condition
          # in SQL turns the planner to the language index (2.4 s for Latin)
          held = catalog[:documents].where(id: slice).select_map(%i[id language withdrawn])
                                    .filter_map { |id, language, gone| id if !gone && variants.include?(language) }
          next if held.empty?

          found.merge(catalog[:document_facets].where(document_id: held, facet: LANGUAGE_FACET)
                                               .exclude(value: variants).select_map(:document_id))
        end
      end

      # Whether a dated row (+year+ its earliest year) is modern enough
      # for its document to count as a reference work.
      def modern?(year) = !year.nil? && year >= MODERN_YEAR
    end
  end
end
