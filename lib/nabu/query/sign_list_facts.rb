# frozen_string_literal: true

require "json"

require_relative "../sign_lists"

module Nabu
  module Query
    # What the held sign lists say about a sign (Nabu::SignLists, filed in
    # the sign_list_entries table by the sign search build): one row per
    # list that holds the sign, each with the list it comes from — the
    # sign's number or label there, its name, its value, the list's other
    # facts, how often the list's corpus attests it, and for a sign shared
    # with another script its counterpart resolved to that script's sign.
    #
    # One indexed lookup by code point (the sign card) or by folded number
    # (the lookup by a list's number); [] when the table is not built.
    # One code path: the command line, the assistant tool and the sign
    # screen read the card's +sign_lists+ from here.
    class SignListFacts
      Fact = Data.define(:list, :source, :script, :number, :codepoint, :name, :value, :fields, :attestations,
                         :counterpart)
      # A counterpart sign in another script (Linear A AB01 → Linear B B001).
      Counterpart = Data.define(:label, :number, :codepoint, :glyph, :name)

      TABLE = :sign_list_entries

      # The field whose value names a Linear B sign by Bennett's number.
      COUNTERPART_FIELD = "Linear B counterpart"
      COUNTERPART_NAMES = ["LINEAR B SYLLABLE ", "LINEAR B SYMBOL ", "LINEAR B IDEOGRAM ",
                           "LINEAR B MONOGRAM "].freeze

      # +catalog+: the catalogue handle (nil: no facts). +ucd+: the
      # character database seam, to resolve a counterpart's sign (nil: the
      # counterpart is given by its number alone).
      def initialize(catalog:, ucd: nil)
        @catalog = catalog
        @ucd = ucd
      end

      def built? = !@catalog.nil? && @catalog.table_exists?(TABLE)

      def for_codepoint(codepoint)
        return [] unless built?

        rows(@catalog[TABLE].where(codepoint: codepoint))
      end

      # The rows whose number folds to +input+'s (AB08, ab8, A301).
      def for_number(input)
        return [] unless built?

        key = Nabu::SignLists.number_key(input)
        return [] if key.empty?

        rows(@catalog[TABLE].where(number_key: key))
      end

      # The card's lines: each list's facts, then the sources line naming
      # the list every fact came from.
      def self.text_lines(facts)
        return [] if facts.empty?

        lines = ["", "sign lists:"]
        facts.each do |fact|
          head = [fact.number, fact.name, fact.value].compact.uniq.join(" · ")
          lines << "  #{fact.script} — #{head} (#{fact.list})"
          fact.fields.each { |label, value| lines << "    #{label}: #{field_value(fact, label, value)}" }
          lines << "    attested: #{fact.attestations} times in the list's corpus" if fact.attestations
        end
        lines << "sources: #{facts.map { |fact| "#{fact.list} — #{fact.source}" }.uniq.join(' · ')}"
      end

      def self.field_value(fact, label, value)
        counterpart = fact.counterpart
        return value unless label == COUNTERPART_FIELD && counterpart&.glyph

        "#{counterpart.glyph} #{counterpart.codepoint} #{counterpart.name}"
      end

      private

      def rows(dataset)
        dataset.order(:list, :position, :number).all.map { |row| fact(row) }
      end

      def fact(row)
        fields = JSON.parse(row[:fields] || "[]")
        Fact.new(list: row[:list], source: Nabu::SignLists.label(row[:list]), script: row[:script],
                 number: row[:number], codepoint: row[:codepoint] && format("U+%04X", row[:codepoint]),
                 name: row[:name], value: row[:value], fields: fields, attestations: row[:attestations],
                 counterpart: counterpart(fields))
      end

      def counterpart(fields)
        number = fields.to_h[COUNTERPART_FIELD] or return nil
        code = linear_b(number)
        char = code && @ucd.lookup(code)
        Counterpart.new(label: COUNTERPART_FIELD, number: number, codepoint: code && format("U+%04X", code),
                        glyph: char&.glyph, name: char&.name)
      end

      def linear_b(number)
        return nil unless @ucd

        found = @ucd.name_index.matching(number).select do |code|
          name = @ucd.lookup(code)&.name.to_s
          COUNTERPART_NAMES.any? { |start| name.start_with?(start) } && name.split.include?(number)
        end
        found.one? ? found.first : nil
      end
    end
  end
end
