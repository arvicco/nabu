# frozen_string_literal: true

module Nabu
  module Query
    # How a cuneiform sign's glyph is shown, defined once for the sign card
    # (`nabu char`, the sign tool, the Read panel), the sign search's
    # records and the `search --sign` header. The sign list writes a part
    # of a compound that Unicode does not encode as a Latin letter
    # (|AN.GU×KAK| is "𒀭X", its @useq x1202D.X): the letter is no
    # character and no code point of the sign, and the glyph shown is the
    # encoded part, marked partial.
    module SignGlyph
      PLACEHOLDER = /[A-Za-z]/

      module_function

      # The glyph with the placeholder letters taken out (nil when nothing
      # encoded is left).
      def shown(glyph)
        kept = glyph&.gsub(PLACEHOLDER, "")
        kept.nil? || kept.empty? ? nil : kept
      end

      # Whether part of the glyph has no character.
      def partial?(glyph) = glyph.to_s.match?(PLACEHOLDER)

      # The code points that name characters ("U+1202D"), the sign list's
      # placeholder entries left out; nil when none is left.
      def codepoints(list)
        kept = list&.grep(/\AU\+\h+\z/)
        kept.nil? || kept.empty? ? nil : kept
      end
    end
  end
end
