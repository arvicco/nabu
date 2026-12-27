# frozen_string_literal: true

require "sequel"
require_relative "../languages"
require_relative "language_aliases"
require_relative "language_kin"

module Nabu
  module Query
    # The one dictionary-language filter every dictionary-keyed lookup
    # shares (P153) — define's --lang, the passage-keyed gloss batch, the
    # lemma profile's dictionary hop, list's entry pages. Two folds, both
    # query-side (stored codes stay whatever the adapter minted):
    #
    # 1. Spelling: the code expands through .codes, the registry-derived
    #    alias table (Query::LanguageAliases) — GPC stores Welsh "cy" while the held
    #    Welsh text keys "wel" (eebo-tcp) and "cym" (cy-wikisource);
    #    before the fold a Welsh-keyed lookup never reached the
    #    89,386-entry shelf.
    # 2. Grain: the store keys ONE language per dictionary, but a shelf can
    #    carry entries of a second language (the OSHB lexicon's BDB and
    #    augmented-Strong shelves register hbo and hold 852 + 710 Aramaic
    #    entries). Such an entry records its own language as the
    #    annotation "language", and the filter matches it too — so arc
    #    reaches exactly the Aramaic entries, never the Hebrew ones.
    #
    # Lives in query/ on purpose: the fold is read-side only, so it stays
    # out of the shared derivation core (lib/nabu/languages.rb is in the
    # global fingerprint; an edit there would dirty every stamp).
    module DictionaryLanguage
      module_function

      # Every code of +code+'s language, symmetric: the registry-derived
      # alias table (Query::LanguageAliases) — a dictionary shelf may STORE
      # the two-letter tag while the passage keys the three-letter one, and
      # a lookup keyed by either must reach it.
      def codes(code)
        LanguageAliases.codes(code)
      end

      # The WHERE expression for +lang+ over a dataset joining
      # dictionary_entries to dictionaries.
      def filter(catalog, lang)
        wanted = codes(lang)
        shelf = { Sequel[:dictionaries][:language] => wanted }
        return shelf unless annotations_column?(catalog)

        entry = Sequel.function(:json_extract, Sequel[:dictionary_entries][:annotations_json], "$.language")
        Sequel.|(shelf, { entry => wanted })
      end

      # Whether +lang+ can answer on this catalog at all: its folded set
      # names a shelf language, or some entry carries it as its annotation
      # language. The entry probe runs only on the would-be-reject path, so
      # the common case stays set-membership.
      def held?(catalog, lang, shelf_languages)
        wanted = codes(lang)
        return true if wanted.intersect?(shelf_languages)
        # A language whose kin hold a shelf answers from it (LanguageKin).
        return true if LanguageKin.kin(lang).any? { |kin| kin.codes.intersect?(shelf_languages) }
        return false unless annotations_column?(catalog)

        entry = Sequel.function(:json_extract, Sequel[:dictionary_entries][:annotations_json], "$.language")
        !catalog[:dictionary_entries].where(entry => wanted).first.nil?
      end

      def annotations_column?(catalog)
        catalog.schema(:dictionary_entries).any? { |name, _| name == :annotations_json }
      rescue Sequel::Error
        false
      end
    end
  end
end
