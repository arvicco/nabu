# frozen_string_literal: true

module Nabu
  module Adapters
    # The niupepa page text's one decoding fault, mended at the adapter
    # boundary (a decoding repair, never a correction of the text).
    #
    # Seventy pages of one run (Te Pipiwharauroa, 1899–1903) serve their
    # text after the first line as a UTF-16LE byte stream read one byte out
    # of step: every Latin letter lands on a code point whose low byte is
    # zero ("HE" → U+4800 U+4500, a comma → U+2C00 Glagolitic, a carriage
    # return → U+0D00), and the high byte of each wider character slides
    # onto its neighbour (ŋ + a → K + š, an em dash → U+0014 + U+20xx). Read
    # as served, the page searches as CJK, Glagolitic and Georgian letters
    # filed under Māori. The fault is total and regular: re-reading the
    # run's code units as the byte stream they came from, one byte back in
    # step, returns the printed Māori exactly (verified on all seventy
    # pages, 2026-12-27).
    #
    # The run is found by rule: the page's characters whose code point is
    # at least U+0100 with a zero low byte (a shifted Latin letter) are
    # the majority of its non-space text. A page whose re-read does not
    # come back clean (a C0 control other than tab/newline, or a code
    # point in the scripts the fault fabricates) is left unread — the
    # caller drops it as undecodable rather than file garbage as Māori.
    module NiupepaText
      # Code points the fault fabricates and Māori print never carries:
      # CJK and Hangul (the shifted Latin letters), Glagolitic (the shifted
      # comma), Georgian, Malayalam (the shifted carriage return).
      FABRICATED = /[\u0D00-\u0D7F\u10A0-\u10FF\u2C00-\u2C5F\u3000-\u9FFF\uAC00-\uD7AF]/
      CONTROL = /[\u0000-\u0008\u000B\u000C\u000E-\u001F]/

      module_function

      # True when +text+ carries the shifted run.
      def shifted?(text)
        visible = text.each_char.grep_v(/\s/)
        return false if visible.empty?

        visible.count { |ch| shifted_unit?(ch.ord) } * 2 > visible.size
      end

      # +text+ with its shifted run re-read; returns [text, :mended],
      # [text, :clean] (no run) or [nil, :undecodable].
      def mend(text)
        return [text, :clean] unless shifted?(text)

        units = text.codepoints
        first = units.index { |cp| shifted_unit?(cp) }
        last = units.rindex { |cp| cp >= 0x100 }
        run = units[first..last]
        bytes = run.pack("v*").bytes.drop(1) << 0
        decoded = bytes.pack("C*").force_encoding(Encoding::UTF_16LE).encode(Encoding::UTF_8)
                       .gsub(/\r\n?/, "\n")
        return [nil, :undecodable] if decoded.match?(FABRICATED) || decoded.match?(CONTROL)

        [units[0...first].pack("U*") + decoded + units[(last + 1)..].pack("U*"), :mended]
      rescue EncodingError
        [nil, :undecodable]
      end

      def shifted_unit?(codepoint) = codepoint >= 0x100 && codepoint.nobits?(0xFF)
    end
  end
end
