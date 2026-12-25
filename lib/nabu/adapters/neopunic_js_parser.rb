# frozen_string_literal: true

require "nokogiri"
require_relative "../errors"
require_relative "../normalize"

module Nabu
  module Adapters
    # The jongeling-js family: K. Jongeling's Neo-Punic pages
    # (punic.co.uk/phoenician/neopunic-inscr/nptxts/) carry their texts as
    # JavaScript calls the page's own textsscript.js renders —
    #
    #   place('Lepcis Magna');
    #   text('Lepcis Magna N 4 ');
    #   plaat('Lepcis-MagnaN4');                  a line drawing (a GIF link)
    #   comment('KefBeziounN2','200');             a commentary page
    #   puntxt("1) #brkt! bt #b`lSlk! ... <br>" +  the Neo-Punic, in the ASCII
    #          "2) ...");                           of the "Transcript Times" font
    #   lattxt("1) BYRYCTH ...");  grktxt("1) burucq ...");  libtxt("1) ZNN ...");
    #   info("unreadable");
    #
    # and the bibliography pages the same way (place('<siglum>');
    # litt('<references>');). This class reads those calls — never runs
    # them — and decodes each lane exactly as upstream's script does.
    #
    # == The transliteration (textsscript.js puntxt, verbatim mapping)
    #
    # '#' and '!' open and close a personal name (the script drops them;
    # here they are dropped from the text and the names kept), T ṭ, H ḥ,
    # S š, '+' a combining ring above (U+030A — a doubtful letter), '`' ᶜ
    # (U+1D9C, ʿayin), "'" ᵓ (U+1D53, ʾalef), '$' ṣ. This is the rendering
    # upstream's page shows, and the one the IRT edition prints its
    # Neo-Punic in (irt0654: "bdᶜlqrt hmqrty qlᶜᵓy hrbᵓ"), so the two
    # search alike. Spans the page sets in Times New Roman ("unreadable",
    # "(punic ??)", "CRES.") and <em>/<i> spans ("(c. 20 signs)") are the
    # editor's words, not the transcription: they leave the line and ride
    # as notes. Greek (grktxt) decodes through the script's own letter
    # table (j final sigma, x xi, c chi, q theta, y psi, w omega).
    class NeopunicJsParser
      STRING = /"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'/m
      CALLS = %w[place text plaat comment puntxt lattxt grktxt libtxt info litt].freeze
      CALL = /\b(#{CALLS.join('|')})\(\s*((?:#{STRING}\s*\+?\s*)*)\s*(?:,\s*#{STRING}\s*)?\)/m

      Entry = Data.define(:siglum, :place, :calls)
      Line = Data.define(:tail, :text, :phoenician)

      PUNIC = { "T" => "ṭ", "H" => "ḥ", "S" => "š", "+" => "̊", "`" => "ᶜ", "'" => "ᵓ", "$" => "ṣ" }.freeze
      NAME_MARKS = /[#!]/
      # The 22 letters in the font's ASCII → the Phoenician block.
      PHOENICIAN = {
        "'" => "𐤀", "b" => "𐤁", "g" => "𐤂", "d" => "𐤃", "h" => "𐤄", "w" => "𐤅", "z" => "𐤆",
        "H" => "𐤇", "T" => "𐤈", "y" => "𐤉", "k" => "𐤊", "l" => "𐤋", "m" => "𐤌", "n" => "𐤍",
        "s" => "𐤎", "`" => "𐤏", "p" => "𐤐", "$" => "𐤑", "q" => "𐤒", "r" => "𐤓", "S" => "𐤔", "t" => "𐤕"
      }.freeze
      GREEK = {
        "x" => "ξ", "a" => "α", "b" => "β", "g" => "γ", "d" => "δ", "e" => "ε", "z" => "ζ", "h" => "η",
        "q" => "θ", "i" => "ι", "k" => "κ", "l" => "λ", "m" => "μ", "n" => "ν", "o" => "ο", "p" => "π",
        "r" => "ρ", "s" => "σ", "j" => "ς", "t" => "τ", "u" => "υ", "f" => "φ", "c" => "χ", "y" => "ψ",
        "w" => "ω"
      }.freeze
      NOTE_SPAN = %r{<font\s+face=["']?Times[^>]*>(.*?)</font>|<em>(.*?)</em>|<i>(.*?)</i>}im
      BREAK = %r{<br\s*/?>}i
      MARKER = /(?<![\w\])])(\d{1,2}[a-z]?)\)\s*/
      BLOCK = /\bblock\s+([A-Z])\b\s*/

      # The calls of one page, in order: [[name, decoded-argument], …].
      def self.calls(source)
        body = source.sub(/\A.*?(?=\b(?:#{CALLS.join('|')})\()/m, "")
        body.scan(CALL).map do |name, args|
          [name, args.scan(STRING).map { |s| s[1..-2].gsub(/\\(.)/m, '\1') }.join]
        end
      end

      # The text page's entries, one per text() call, each with the place
      # heading above it and the calls that follow it.
      def self.entries(source)
        place = nil
        entries = []
        calls(source).each do |name, value|
          case name
          when "place" then place = clean(value)
          when "text" then entries << Entry.new(siglum: clean(value), place: place, calls: [])
          else entries.last&.calls&.push([name, value])
          end
        end
        entries
      end

      # The bibliography page: siglum → [reference, …] (a siglum listed
      # twice gathers both).
      def self.bibliography(source)
        current = nil
        calls(source).each_with_object({}) do |(name, value), out|
          case name
          when "place" then current = clean(value)
          when "litt"
            next if current.nil?

            (out[current] ||= []).concat(references(value))
          end
        end
      end

      def self.references(value)
        plain(value.gsub(BREAK, ";")).split(";").map { |ref| ref.strip.sub(/\.\z/, "").strip }.reject(&:empty?)
      end

      # Tags dropped, entities decoded, whitespace collapsed.
      def self.plain(html)
        Nokogiri::HTML::DocumentFragment.parse(html.to_s).text.gsub(/[[:space:]]+/, " ").strip
      end

      def self.clean(value) = plain(value)

      # A puntxt argument → { lines: [Line], notes: [..], names: [..] }.
      # Lines carry the decoded transliteration; Phoenician script rides
      # on a line only when every letter in it is one of the 22.
      def self.punic(value)
        notes = []
        stripped = value.gsub(NOTE_SPAN) do
          note = plain(Regexp.last_match.captures.compact.first)
          notes << note unless note.empty?
          " "
        end
        ascii = plain(stripped.gsub(BREAK, " ").gsub(/<[^>]*>/, " "))
        names = ascii.scan(/#([^#!]*)!/).map { |(name)| decode_punic(name.delete("[]")) }.reject(&:empty?).uniq
        lines = split_lines(ascii).filter_map do |tail, raw|
          text = decode_punic(raw)
          Line.new(tail: tail, text: text, phoenician: phoenician(raw)) unless text.empty?
        end
        { lines: lines, notes: notes, names: names }
      end

      def self.decode_punic(ascii)
        Normalize.nfc(ascii.gsub(NAME_MARKS, "").gsub(/[THS+`'$]/, PUNIC).gsub(/[[:space:]]+/, " ").strip)
      end

      # The font ASCII of one line → Phoenician letters, or nil when the
      # line carries anything but the 22 letters, word space, brackets,
      # the alternative slash, the doubt ring and name marks.
      def self.phoenician(ascii)
        bare = ascii.gsub(NAME_MARKS, "").strip
        return nil if bare.empty? || bare.match?(%r{[^'bgdhwzHTyklmnsp`$qrSt\s\[\]/+.?]})
        return nil unless bare.match?(%r{[^\s\[\]/+.?]})

        Normalize.nfc(bare.gsub(/[a-zA-Z'`$]/) { |ch| PHOENICIAN.fetch(ch) }.gsub("+", "̊").gsub(/\s+/, " "))
      end

      # [[tail, ascii]] — cut at the "n)" line numbers (a "block A" label
      # prefixes the tails of its lines); a text with no numbers is one
      # line, tail "text".
      def self.split_lines(ascii)
        blocks = ascii.split(BLOCK)
        sections = blocks.size > 1 ? blocks.drop(1).each_slice(2).map { |label, rest| [label.downcase, rest.to_s] } : []
        sections.unshift([nil, blocks.first.to_s]) unless blocks.first.to_s.strip.empty? && sections.any?
        seen = Hash.new(0)
        sections.flat_map do |label, text|
          pieces = text.split(MARKER)
          lead = pieces.shift.to_s
          pairs = pieces.each_slice(2).map { |number, rest| [number, rest.to_s] }
          pairs.unshift(["text", lead]) if pairs.empty? || !lead.strip.empty?
          pairs.map do |number, rest|
            tail = [label, number].compact.join(".")
            seen[tail] += 1
            tail = "#{tail}.#{seen[tail]}" if seen[tail] > 1
            [tail, rest.strip]
          end
        end
      end

      # A Latin / Libyan / Greek argument → [[tail, text]] lines (Greek
      # decoded through the page script's letter table first).
      def self.other_lines(value, greek: false)
        notes = []
        stripped = value.gsub(NOTE_SPAN) do
          note = plain(Regexp.last_match.captures.compact.first)
          notes << note unless note.empty?
          " … "
        end
        text = plain(stripped.gsub(BREAK, " ").gsub(/<[^>]*>/, " "))
        text = text.gsub(/[a-z]/) { |ch| GREEK.fetch(ch, ch) } if greek
        lines = split_lines(text).map { |tail, raw| [tail, Normalize.nfc(raw.gsub(/\s+/, " ").strip)] }
        [lines.reject { |_tail, line| line.empty? }, notes]
      end
    end
  end
end
