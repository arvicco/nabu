# frozen_string_literal: true

require "json"
require_relative "../normalize"
require_relative "gloss_mend"
require_relative "language_aliases"

module Nabu
  module Query
    # A key from the inflected forms a lexicon lists under its entries to
    # those entries: the TAMILEX lexicon files each lemma with the forms
    # the annotated editions attest (its annotation "forms": yākkaikku
    # dat., yākka inf. … under (y)ākkai), and the editions' gold lemmas
    # are often those forms, so a lemma card matching headwords alone
    # found no entry for them. Read at question time from the stored
    # annotations of the listing dictionaries only (SHELVES — a few
    # thousand entries, read through their dictionary), folded on both
    # sides by the dictionary's language: no table, no migration.
    module ListedForms
      # const: the dictionaries whose entries list their inflected forms in
      # the annotation "forms" — a registry of shelves, not a census.
      SHELVES = %w[tamilex-lexicon].freeze

      module_function

      # The entries listing +form+ among their forms, as rows {entry_row_id,
      # slug, urn, headword, gloss, note}; +language+ (nil = any) keeps the
      # shelves of that language. [] on a catalog without the shelves.
      #
      # The form as typed is matched by one indexed read of the listing
      # dictionaries (their stored forms, verbatim); only a lookup that
      # names the shelf's language and finds nothing so walks the listed
      # forms folded (case and marks aside: yakkaikku → yākkaikku), so a
      # card in any other language never pays for the walk.
      def rows(catalog, form, language: nil)
        dictionaries = shelves(catalog, language)
        return [] if dictionaries.empty?

        typed = Nabu::Normalize.nfc(form.to_s)
        hits = exact(catalog, dictionaries.map(&:first), [typed, typed.downcase].uniq)
        hits = folded(catalog, dictionaries, typed) if hits.empty? && language
        GlossMend.rows(catalog, hits, id_key: :entry_row_id)
      end

      def exact(catalog, dictionary_ids, spellings)
        forms = Sequel.function(:json_each, Sequel[:dictionary_entries][:annotations_json], "$.forms").as(:listed)
        listed = Sequel.function(:json_extract, Sequel[:listed][:value], "$.form")
        catalog.from(Sequel[:dictionary_entries], forms)
               .join(:dictionaries, id: Sequel[:dictionary_entries][:dictionary_id])
               .where(Sequel[:dictionary_entries][:dictionary_id] => dictionary_ids,
                      Sequel[:dictionary_entries][:withdrawn] => false, listed => spellings)
               .select(Sequel[:dictionary_entries][:id].as(:entry_row_id), Sequel[:dictionaries][:slug],
                       Sequel[:dictionary_entries][:urn], Sequel[:dictionary_entries][:headword],
                       Sequel[:dictionary_entries][:gloss], Sequel[:listed][:value].as(:item))
               .all
               .uniq { |row| row.fetch(:entry_row_id) }
               .map { |row| row.except(:item).merge(note: note(JSON.parse(row.fetch(:item)))) }
      end

      def folded(catalog, dictionaries, typed)
        dictionaries.flat_map do |dictionary_id, shelf_language|
          wanted = Nabu::Normalize.search_form(typed, language: shelf_language)
          listings(catalog, dictionary_id).filter_map do |row, listed|
            match = listed.find do |item|
              Nabu::Normalize.search_form(item.fetch("form").to_s, language: shelf_language) == wanted
            end
            row.merge(note: note(match)) if match
          end
        end
      end

      # [[dictionary id, language]] of the listing shelves (of +language+).
      def shelves(catalog, language)
        return [] unless catalog.table_exists?(:dictionaries) && annotations?(catalog)

        found = catalog[:dictionaries].where(slug: SHELVES).select_map(%i[id language])
        return found unless language

        wanted = LanguageAliases.codes(language)
        found.select { |_, shelf_language| wanted.include?(shelf_language) }
      end

      # [[entry row, its listed forms]] of one dictionary's entries that
      # list any.
      def listings(catalog, dictionary_id)
        slug = catalog[:dictionaries].where(id: dictionary_id).get(:slug)
        catalog[:dictionary_entries]
          .where(dictionary_id: dictionary_id, withdrawn: false)
          .exclude(annotations_json: nil)
          .select(Sequel[:id].as(:entry_row_id), :urn, :headword, :gloss, :annotations_json)
          .all
          .filter_map do |row|
            listed = JSON.parse(row.fetch(:annotations_json))["forms"]
            [row.except(:annotations_json).merge(slug: slug), listed] if listed.is_a?(Array) && !listed.empty?
          end
      end

      def note(item)
        grammar = Array(item["grammar"]).join(" ")
        listed = grammar.empty? ? item.fetch("form") : "#{item.fetch('form')} (#{grammar})"
        "the lexicon lists #{listed} under this entry"
      end

      def annotations?(catalog)
        catalog.schema(:dictionary_entries).any? { |name, _| name == :annotations_json }
      rescue Sequel::Error
        false
      end
    end
  end
end
