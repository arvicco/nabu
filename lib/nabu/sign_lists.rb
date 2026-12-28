# frozen_string_literal: true

require "json"

require_relative "sign_lists/entry"
require_relative "sign_lists/sigla"
require_relative "sign_lists/wiki_characters"

module Nabu
  # The per-system sign lists the sign card reads beside the Unicode
  # Character Database: one reader per held list, each a pure function of
  # its canonical asset (and of the held UCD, for the code point a sign
  # number or a letter's name maps to). Store::SignLists files every
  # reader's entries into the sign_list_entries table (migration 080) when
  # the sign search index is built, so the card reads one indexed lookup;
  # Query::SignListFacts reads them back.
  #
  # A new list is a reader in lib/nabu/sign_lists/ answering .list, .label,
  # .script and .entries(canonical_dir, ucd:), named on one line in
  # READERS.
  module SignLists
    READERS = [
      SiglaSigns,
      WikiCharacters::Tir,
      WikiCharacters::Lexlep
    ].freeze

    # Every entry of every held list, in list order; a list whose asset is
    # not held gives nothing.
    def self.each_entry(canonical_dir, ucd: nil, &)
      return enum_for(:each_entry, canonical_dir, ucd: ucd) unless block_given?

      READERS.each { |reader| reader.entries(canonical_dir, ucd: ucd).each(&) }
    end

    # The reader of +list+ (its slug), or nil.
    def self.reader(list) = READERS.find { |reader| reader.list == list }

    # What the card says a list is (its title and whose it is).
    def self.label(list) = reader(list)&.label || list
  end
end
