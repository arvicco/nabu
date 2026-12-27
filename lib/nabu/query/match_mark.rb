# frozen_string_literal: true

module Nabu
  module Query
    # The mark a search snippet puts round a matched word: ⟪wrath⟫.
    #
    # Square brackets were the mark until they collided with the texts' own
    # editorial brackets — a restored [λόγος] and a matched [λόγος] read the
    # same, and the page's highlighter coloured the editor's restorations as
    # matches. The double angle brackets (U+27EA, U+27EB) belong to no
    # editorial convention (Leiden's erasure is ⟦ ⟧, its addition ⟨ ⟩) and
    # occur in no stored passage of a 800,400-passage sample of the live
    # catalogue (2026-12-27), where « stood in 45,975, ⟦ in 102 and 【 in
    # 447. Every snippet producer marks through this module; the terminal
    # renders a mark as a highlight when it paints in colour, and the pages
    # split on PATTERN — one mark, read the same way everywhere.
    module MatchMark
      OPEN = "⟪"
      CLOSE = "⟫"
      # A marked run: its text in group 1 (marks never nest).
      PATTERN = /⟪([^⟪⟫]*)⟫/

      module_function

      def wrap(text) = "#{OPEN}#{text}#{CLOSE}"

      # The text with every mark taken out — what the snippet shows unmarked.
      def strip(text) = text.to_s.gsub(PATTERN, '\1')
    end
  end
end
