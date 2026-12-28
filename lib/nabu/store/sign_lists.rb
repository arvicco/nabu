# frozen_string_literal: true

require "json"

require_relative "../sign_lists"
require_relative "../ucd"
require_relative "builder_write"

module Nabu
  module Store
    # The sign-list table (migration 080): every entry of every held sign
    # list (Nabu::SignLists) filed for the sign card, re-derived wholesale
    # from canonical/ — the lists' own assets, and the held UCD for the code
    # point each sign is encoded at. Built with the sign search index (one
    # step of Store::SignSearch.rebuild!, so `rake builders:sign_search` and
    # every builder refresh pick a new list up) and replaced through
    # Store::BuilderWrite: a build that finds no list where the table held
    # rows is an error that leaves the rows in place.
    module SignLists
      TABLE = :sign_list_entries
      BUILDER = "sign lists"
      COLUMNS = %i[list script number number_key codepoint name value fields attestations position].freeze

      module_function

      def available?(catalog) = catalog.table_exists?(TABLE)

      def built?(catalog) = available?(catalog) && !catalog[TABLE].empty?

      # Re-derive the table; the number of rows written. +ucd+: the
      # character database seam (default: the one held under
      # +canonical_dir+, nil when not held — the entries then carry no
      # code point).
      def rebuild!(catalog:, canonical_dir:, ucd: :held)
        return 0 unless available?(catalog)

        ucd = held_ucd(canonical_dir) if ucd == :held
        rows = canonical_dir ? Nabu::SignLists.each_entry(canonical_dir, ucd: ucd).map { |entry| row(entry) } : []
        BuilderWrite.replace!(catalog, builder: BUILDER, rows: -> { catalog[TABLE] }) do
          catalog[TABLE].delete
          catalog[TABLE].import(COLUMNS, rows) unless rows.empty?
        end
        rows.size
      end

      def held_ucd(canonical_dir)
        path = File.join(canonical_dir.to_s, Nabu::Ucd::SLUG, Nabu::Ucd::DUMP_FILE)
        File.file?(path) ? Nabu::Ucd.load(path) : nil
      end

      def row(entry)
        [entry.list, entry.script, entry.number, entry.number_key, entry.codepoint, entry.name, entry.value,
         JSON.generate(entry.fields), entry.attestations, entry.position]
      end
    end
  end
end
