# frozen_string_literal: true

require_relative "../errors"
require_relative "../normalize"
require_relative "source_read"

module Nabu
  module Adapters
    # Reader for the Helsinki Corpus of English Texts in its original
    # COCOA-coded plain-text edition (diachronic part, Helsinki 1991; the
    # Oxford Text Archive deposit, one ASCII file of 242 text files run
    # together). A standalone, individually tested parser family the Helsinki
    # adapter composes; it owns the format, the adapter owns identity and the
    # mined axes.
    #
    # == The format (verified against the whole deposit file, 2026-12-20)
    #
    # Every coding item stands on a line of its own, `<X value>`:
    #
    #   <B CODOCU1>            a text file of the corpus begins (242)
    #   <Q O1 XX DOC HARM3>    a text begins: its reference code, the last
    #                          item being the abbreviated title — "the 'text
    #                          identifier'" (the Manual, Part Three) — 467
    #                          headers, 432 identifiers
    #   <N …> <A …> <C …> …    the text's parameter header, one item per line
    #                          (N name, A author, C period, O date of the
    #                          original, M date of the manuscript, K
    #                          contemporaneity, D dialect, V verse or prose,
    #                          T text type, G relation to a foreign original,
    #                          F its language, W relation to spoken language,
    #                          X sex of author, Y age, H social rank, U
    #                          audience, E participant relation, J
    #                          interactive or not, I formal or informal, Z
    #                          the prototypical text category); X = unknown
    #   <S SAMPLE 1>           a sample of the source text begins (692)
    #   <P 5> / <R 1>          the source edition's page and line (6,727 and
    #                          18,455), the citation of what follows
    #
    # A text identifier can recur inside its file: the header repeats when a
    # parameter changes mid-text (an interactive stretch of Harman's Caveat,
    # the two text types of Chaucer's Melibee) and the text resumes. The
    # repeats are ONE text — the same identifier never crosses files — and
    # their segments join in file order; the differing values are kept.
    #
    # == Text levels and character codes (the Manual, Part One §3.1)
    #
    # [^…^] "our comment" (the compilers': source references, omissions) and
    # [\…\] "editor's comment" are not the text — they leave the surface and
    # ride the passage's annotations. The other levels keep their text and
    # lose only their brackets: (^…^) another font, (\…\) foreign language,
    # (}…}) runes, [{…{] emendation, [}…}] heading. "=" brackets superscript
    # (M=r=) and "#" marks a line that continues: both leave the surface.
    # The letter codes decode — +a æ, +d ð, +t þ, +g ȝ, +e ę (e caudata),
    # +L £ and the capitals; +tt / +TT is the crossed thorn ꝥ / Ꝥ when it
    # stands as a word of its own (the abbreviation of þæt), and þ + t inside
    # a word (cwe+tt, ri+tt), where the two readings cannot be told apart.
    # "`" (accent) and "~" (abbreviation) mark a letter of the source without
    # saying which mark it bears: they stay verbatim. A "+" before a letter
    # outside the table stays verbatim and is counted.
    class HelsinkiCocoaParser
      # One segment of a text: the lines that follow one reference point.
      Segment = Data.define(:page, :line, :sample, :lines)

      # One text (the abbreviated title within its file): every header it
      # carries, in order, and its segments.
      Text = Data.define(:file, :abbr, :headers, :segments)

      # The parameter header's items (the reference code Q opens it).
      HEADER_CODES = %w[N A C O M K D V T G F W X Y H U E J I Z].freeze

      MARKER = /\A<([A-Z]) (.*)>\s*\z/

      LETTER_CODES = { "+a" => "æ", "+A" => "Æ", "+d" => "ð", "+D" => "Ð", "+t" => "þ", "+T" => "Þ",
                       "+g" => "ȝ", "+G" => "Ȝ", "+e" => "ę", "+L" => "£" }.freeze
      CROSSED_THORN = /(?<![[:alpha:]])\+(tt|TT|Tt)(?![[:alpha:]])/
      LETTER_CODE = /\+[A-Za-z]/
      COMMENTS = /\[\^(.*?)\^\]|\[\\(.*?)\\\]/m
      LEVEL_BRACKETS = /\(\^|\^\)|\(\\|\\\)|\(\}|\}\)|\[\{|\{\]|\[\}|\}\]/

      # The corpus file's texts, in first-appearance order. Raises
      # Nabu::ParseError on text before any reference code or a header item
      # outside a header.
      def texts(path)
        state = { file: nil, text: nil, header: nil, page: nil, line: nil, sample: nil, segment: nil }
        texts = {}
        SourceRead.utf8_lines(path, label: "helsinki").with_index(1) do |raw, number|
          line = raw.chomp
          if (marker = line.match(MARKER))
            code(marker[1], marker[2].sub(/>+\z/, "").strip, state, texts, number)
          else
            content(line, state, number)
          end
        end
        texts.values
      end

      # [surface text, comments] for a segment's raw lines.
      def self.surface(lines)
        comments = []
        joined = lines.map { |line| line.rstrip.delete("#") }.join("\n")
        joined = joined.gsub(COMMENTS) do
          comments << collapse(Regexp.last_match(1) || Regexp.last_match(2))
          " "
        end
        text = decode(joined.gsub(LEVEL_BRACKETS, "").delete("="))
        [Normalize.nfc(collapse(text)), comments.reject(&:empty?).map { |c| Normalize.nfc(decode(c)) }]
      end

      def self.decode(text)
        text.gsub(CROSSED_THORN) { Regexp.last_match(1) == "tt" ? "ꝥ" : "Ꝥ" }
            .gsub(LETTER_CODE) { |code| LETTER_CODES.fetch(code, code) }
      end

      # { "+E" => n } over decoded text: the codes the table does not define.
      def self.undefined_codes(texts)
        texts.flat_map { |text| text.scan(LETTER_CODE) }.tally
      end

      def self.collapse(text) = text.gsub(/\s+/, " ").strip

      private

      def code(letter, value, state, texts, number)
        case letter
        when "B" then state.merge!(file: value, text: nil, header: nil, page: nil, line: nil, sample: nil,
                                   segment: nil)
        when "Q" then open_text(value, state, texts, number)
        when "S" then state.merge!(sample: value.delete_prefix("SAMPLE").strip, header: nil, segment: nil)
        when "P" then state.merge!(page: value, line: nil, segment: nil, header: nil)
        when "R" then state.merge!(line: value, segment: nil, header: nil)
        else
          unless state[:header] && HEADER_CODES.include?(letter)
            raise Nabu::ParseError, "line #{number}: <#{letter}> outside a text header"
          end

          state[:header][letter] = value
        end
      end

      def open_text(value, state, texts, number)
        raise Nabu::ParseError, "line #{number}: a text code before any file code" unless state[:file]

        abbr = value.split.last
        text = texts[[state[:file], abbr]] ||= Text.new(file: state[:file], abbr: abbr, headers: [], segments: [])
        text.headers << { "Q" => value }
        state.merge!(text: text, header: text.headers.last, segment: nil)
      end

      def content(line, state, number)
        state[:header] = nil
        return if line.strip.empty? && state[:segment].nil?
        raise Nabu::ParseError, "line #{number}: text before any text code" unless state[:text]

        state[:segment] ||= Segment.new(page: state[:page], line: state[:line], sample: state[:sample], lines: [])
                                   .tap { |segment| state[:text].segments << segment }
        state[:segment].lines << line
      end
    end
  end
end
