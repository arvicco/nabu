# frozen_string_literal: true

require_relative "unicode_card"

module Nabu
  module Query
    # The sign lookup's lens over the sign-list numbers the Unicode names
    # carry (registered on one line in SignLookup::LENSES): a Linear B
    # Bennett number (B008, B8, B100), a Linear A GORILA number — of a sign
    # shared with Linear B (AB001, SigLA's AB01) or of Linear A's own
    # (A301, A701) — and a Cypro-Minoan number (CM001) open
    # that sign's Unicode card, whose fields then give its value or sense
    # (SignNameGrammar). Read under "any" only; under "unicode-name" the
    # name's words already reach the same card.
    module SignNumberLens
      # The list, its prefix in the input, and the start of the names that
      # carry its numbers.
      LISTS = {
        "B" => ["Bennett number", ["LINEAR B SYLLABLE ", "LINEAR B SYMBOL ", "LINEAR B IDEOGRAM ",
                                   "LINEAR B MONOGRAM "]],
        "AB" => ["GORILA number", ["LINEAR A SIGN "]],
        "A" => ["GORILA number", ["LINEAR A SIGN "]],
        "CM" => ["Cypro-Minoan sign number", ["CYPRO-MINOAN SIGN "]]
      }.freeze
      INPUT = /\A(AB|A|B|CM)\s*0*(\d{1,3})([A-Z]?)\z/i

      def self.id = "sign-number"

      def self.serves?(qualifier) = qualifier == "any"

      def self.answer(input, sources, **)
        match = input.match(INPUT) or return nil
        prefix = match[1].upcase
        token = format("%<prefix>s%<number>03d%<suffix>s", prefix: prefix, number: match[2].to_i,
                                                           suffix: match[3].upcase)
        ucd = sources.ucd or return nil
        label, starts = LISTS.fetch(prefix)
        found = ucd.name_index.matching(token).select do |codepoint|
          name = ucd.lookup(codepoint)&.display_name.to_s
          starts.any? { |start| name.start_with?(start) } && name.split.include?(token)
        end
        return nil unless found.one?

        group = UnicodeLens.answer(format("U+%04X", found.first), sources, qualifier: "any") or return nil
        group.with(label: "#{label} #{token}")
      end
    end
  end
end
