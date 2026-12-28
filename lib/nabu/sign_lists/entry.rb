# frozen_string_literal: true

module Nabu
  module SignLists
    # One sign of a held sign list, as the sign card shows it:
    #
    #   list          the list's slug (the source that holds it)
    #   script        the writing system, in words
    #   number        the sign's number or label in the list, as the list
    #                 writes it (AB08, A301, Θ, AL2v1)
    #   codepoint     the Unicode code point the sign is encoded at, or nil
    #   name          the sign's name in its tradition (alpha, OVIS), or nil
    #   value         its sound value or reading, or nil
    #   fields        the other facts the list gives, [[label, value], …] in
    #                 the list's order
    #   attestations  how often the list's own corpus attests the sign, or
    #                 nil where the list counts nothing
    #   position      the sign's place in the list (its sort order)
    Entry = Data.define(:list, :script, :number, :codepoint, :name, :value, :fields, :attestations,
                        :position) do
      def initialize(list:, script:, number:, codepoint: nil, name: nil, value: nil, fields: [],
                     attestations: nil, position: nil)
        super
      end

      # The number folded for lookup: case one way, the zeros a list pads
      # its numbers with dropped (AB08, ab8 and AB008 meet).
      def number_key = SignLists.number_key(number)
    end

    def self.number_key(text)
      text.to_s.strip.upcase.gsub(/(?<!\d)0+(?=\d)/, "")
    end
  end
end
