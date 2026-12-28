# frozen_string_literal: true

module Nabu
  module Adapters
    # The wikitext of the Middle Korean prose works on Korean Wikisource
    # (the Sŏkpo sangjŏl, the Wŏrin sŏkpo, the Hunmin chŏngŭm ŏnhae, the
    # Naehun, the Kugŭppang ŏnhae, the Tusi ŏnhae) rendered to text and
    # split into the print's layers. Census of the markup, read first-hand
    # 2026-12-28 on the work pages and their scan pages (페이지:):
    #
    #   漢{{*|reading}}     {{*}} redirects to {{할주}}, the print's small
    #                       type: after a hanja it is the hanja's reading in
    #                       the Tongguk chŏngun spelling (法{{*|법〮}}); after a
    #                       stretch of Chinese it is the kugyŏl particle
    #                       (曰{{*|호ᄃᆡ}}); in the Kugŭppang it wraps the whole
    #                       vernacular rendering, set small in the print. One
    #                       syllable right after a hanja is its reading: it
    #                       leaves the bare text (法) and stays in the keyed
    #                       form (法법〮); other small type stays in the text.
    #   {{더크게|…}}          the print's large type: the main text, where the
    #                       keyers mark it (the scan pages of the Sŏkpo sangjŏl
    #                       vol. 23, the Wŏrin sŏkpo vol. 25, the Hunmin chŏngŭm
    #                       ŏnhae); everything else on those pages is the
    #                       small-type interlinear commentary (협주).
    #   【…】                 the interlinear commentary where the keyers bracket
    #                       it (the Sŏkpo sangjŏl vols. 20–21 from the Sejong
    #                       Korean Classics; the Tusi ŏnhae, whose brackets hold
    #                       the gloss, then ○, then the vernacular rendering).
    #   {{작게|…}}            small-type commentary (the Naehun).
    #   {{복원|…}}            text restored where the print is lost: kept.
    #   {{SIC|shown|print}}  the keyer's reading with the print's literal form;
    #                       the shown form is kept, the print's rides "sic".
    #   {{?}} {{판독 불가}}    an illegible character: □ (the template's own sign).
    #   <ref>…</ref>         the wiki editors' notes (modern Korean): "editorial".
    #
    # Tone dots (U+302E/U+302F), archaic conjoining jamo and the old letters
    # pass through byte for byte; nothing here normalizes (NFC is the
    # adapter boundary's job).
    class KoWikisourceMkMarkup
      # Marks a text can never carry (control characters): the layer
      # classifier reads them, the cleaner drops them.
      SMALL_OPEN = "\u0011"
      SMALL_CLOSE = "\u0012"
      LARGE_OPEN = "\u0013"
      LARGE_CLOSE = "\u0014"
      NOTE_OPEN = "\u0015"
      NOTE_CLOSE = "\u0016"
      READING_OPEN = "\u0017"
      READING_CLOSE = "\u0018"
      UNIT_SEP = "\u0001"
      MARKS = [SMALL_OPEN, SMALL_CLOSE, LARGE_OPEN, LARGE_CLOSE, NOTE_OPEN, NOTE_CLOSE,
               READING_OPEN, READING_CLOSE, UNIT_SEP].join

      BRACKET_OPEN = "【"
      BRACKET_CLOSE = "】"
      CIRCLE = "○"
      ILLEGIBLE = "□"

      # The rendered layers of one unit (hanja bare, as a reader searches
      # them), the same layers as keyed (each hanja followed by its small-
      # type reading), and the by-products.
      Layers = Data.define(:main, :hanmun, :note, :keyed)
      Rendered = Data.define(:text, :sic, :editorial)

      SMALL = %w[* 할주].freeze
      LARGE = %w[더크게 크게].freeze
      NOTE = %w[작게].freeze
      ILLEGIBLE_NAMES = ["?", "판독 불가"].freeze
      # Templates whose text is their first argument, shown as is.
      INLINE = ["복원", "옛한글 인라인", "문자 주석", "tooltip"].freeze
      SECOND_ARG = ["왼쪽 여백"].freeze
      # Templates that carry no text of the work: page furniture, wiki
      # notices, licences, the header (its fields are read apart).
      DROPPED = ["nop", "upe", "여백", "옛한글/시작", "옛한글/끝", "옛한글쪽 시작", "옛한글쪽 끝",
                 "옛한글 알림", "이체자 알림", "머리말", "판본 머리말", "다른 판본", "다른 뜻 설명",
                 "보조 목차", "위키백과", "위키백과 인용", "줄바꿈", "clear"].freeze

      # Hangul in any of its blocks: conjoining jamo (and their extensions
      # A and B, where the old letters live), compatibility jamo, syllables.
      HANGUL = /[\u1100-\u11FF\u3130-\u318F\uA960-\uA97F\uAC00-\uD7A3\uD7B0-\uD7FF]/
      # One hangul syllable with its tone dot — a hanja's reading: a
      # precomposed syllable (with any trailing old final), or an initial-
      # vowel-final stack of conjoining jamo.
      PRECOMPOSED = /[\uAC00-\uD7A3][\u11A8-\u11FF\uD7CB-\uD7FB]*/
      STACK = /[\u1100-\u115F\uA960-\uA97C]+[\u1160-\u11A7\uD7B0-\uD7C6]+[\u11A8-\u11FF\uD7CB-\uD7FB]*/
      SYLLABLE = /\A(?:#{PRECOMPOSED}|#{STACK})[\u302E\u302F]?\z/
      LAYERS = %i[main hanmun note].freeze
      HAN = /\p{Han}/

      # +wikitext+ rendered: templates expanded (with layer marks), tags and
      # link markup gone, line-start list/indent markup stripped. Lines are
      # kept (the caller cuts units on them).
      def render(wikitext)
        sic = []
        editorial = []
        text = wikitext.gsub(/<!--.*?-->/m, "")
                       .gsub(%r{<noinclude>.*?</noinclude>}m, "")
                       .gsub(%r{<ref(?:\s[^>]*)?/>}, "")
        text = text.gsub(%r{<ref(?:\s[^>]*)?>(.*?)</ref>}m) do
          editorial << strip_marks(expand(Regexp.last_match(1), [])).strip
          ""
        end
        text = expand(text, sic)
        text = text.gsub(%r{<br\s*/?>}i, "\n")
                   .gsub(%r{</?(?:sub|sup|big|small|span|div|center|poem)(?:\s[^>]*)?>}i, " ")
                   .gsub(%r{<(?:section|references|templatestyles|pages)[^>]*/?>}i, "")
                   .gsub(/\[\[(?:분류|Category|파일|File|그림):[^\]]*\]\]/, "")
                   .gsub(/\[\[(?:[^\]|]*\|)?([^\]]*)\]\]/, '\1')
                   .gsub(%r{\[(?:https?:)?//\S+\s([^\]]*)\]}, '\1')
                   .gsub(/'{2,}/, "")
        text = text.lines.map { |line| line.sub(/\A[:*#;]+/, "").sub(/\A=+[ \t]*(.*?)[ \t]*=+[ \t]*$/, '\1') }.join
        Rendered.new(text: text, sic: sic, editorial: editorial.reject(&:empty?))
      end

      # The layers of a document's units, in unit order. +units+ are rendered
      # texts; +layout+ picks the rule:
      #   :prose          【】 and {{작게}} are the commentary, the rest the main text
      #   :large_type     {{더크게}} is the main text, the rest the commentary
      #   :gugyeol_lines  :prose, and a line with no hangul outside the small
      #                   type (Chinese with kugyŏl) is the Chinese original
      #   :hangul_blocks  :prose, and the Chinese original is what carries no
      #                   hangul: a small-type block with hangul is the
      #                   vernacular, a line with hangul outside small type too
      #   :tusi           outside 【】 the Chinese verse; inside, the gloss up
      #                   to the last ○, the vernacular rendering after it (a
      #                   block without ○ is all rendering)
      # A bracket block may run across units (a scan page ends mid-note): the
      # units are classified as one stream.
      def layers(units, layout:)
        chars = units.join(UNIT_SEP).chars
        collect(chars, classify(chars, layout), units.size)
      end

      private

      # -- templates ---------------------------------------------------------------

      # Innermost-out expansion with a brace matcher (templates nest:
      # {{복원|菩{{*|뽕}}薩}}).
      # +before+ is the character the text follows (a template's argument
      # follows what preceded the template).
      def expand(text, sic, before = nil)
        out = +""
        last = before
        i = 0
        while (start = text.index("{{", i))
          segment = text[i...start]
          out << segment
          last = segment[-1] unless segment.empty?
          stop = matching_close(text, start)
          if stop.nil?
            out << text[start..]
            return out
          end
          expanded = template(text[(start + 2)...stop], sic, last)
          out << expanded
          last = strip_marks(expanded)[-1] || last
          i = stop + 2
        end
        out << text[i..]
        out
      end

      def matching_close(text, start)
        depth = 0
        i = start
        while i < text.length - 1
          pair = text[i, 2]
          if pair == "{{"
            depth += 1
            i += 2
          elsif pair == "}}"
            depth -= 1
            return i if depth.zero?

            i += 2
          else
            i += 1
          end
        end
        nil
      end

      def template(body, sic, before)
        name, *args = split_args(body)
        name = name.to_s.strip
        key = name.sub(/\A(\S)/) { Regexp.last_match(1).upcase }
        positional = args.grep_v(/\A\s*[^=|{}\[\]]+=/)
        first = expand(positional[0].to_s, sic, before)
        case key
        when *SMALL then small(first, before)
        when *LARGE then "#{LARGE_OPEN}#{first}#{LARGE_CLOSE}"
        when *NOTE then "#{NOTE_OPEN}#{first}#{NOTE_CLOSE}"
        when *ILLEGIBLE_NAMES then ILLEGIBLE
        when "SIC", "Sic" then sic_form(first, positional[1], sic)
        when *SECOND_ARG then expand(positional[1].to_s, sic)
        when *DROPPED, /\APD-/, %r{\A옛한글/} then ""
        else first # INLINE, and any template not censused: its text argument
        end
      end

      # Small type: one syllable right after a hanja is that hanja's reading
      # (marked apart, so the hanja can be read bare); anything else small
      # (a kugyŏl ending, a rendering set small) stays small text.
      def small(content, before)
        reading = before&.match?(HAN) && strip_marks(content).match?(SYLLABLE)
        reading ? "#{READING_OPEN}#{content}#{READING_CLOSE}" : "#{SMALL_OPEN}#{content}#{SMALL_CLOSE}"
      end

      def sic_form(shown, printed, sic)
        printed = strip_marks(expand(printed.to_s, [])).strip
        sic << "#{strip_marks(shown)} [sic #{printed}]" unless printed.empty?
        shown
      end

      # Top-level | splits (nested templates and links keep theirs).
      def split_args(body)
        args = [+""]
        depth = 0
        i = 0
        while i < body.length
          pair = body[i, 2]
          if ["{{", "[["].include?(pair)
            depth += 1
            args.last << pair
            i += 2
          elsif ["}}", "]]"].include?(pair)
            depth -= 1
            args.last << pair
            i += 2
          elsif body[i] == "|" && depth.zero?
            args << +""
            i += 1
          else
            args.last << body[i]
            i += 1
          end
        end
        args
      end

      def strip_marks(text) = text.delete(MARKS)

      # -- layers --------------------------------------------------------------------
      #
      # Everything below works on the stream as an Array of characters
      # (indexing a UTF-8 String is linear in Ruby).

      def classify(chars, layout)
        case layout
        when :large_type then large_type(chars)
        when :tusi then tusi(chars)
        else
          classes = prose(chars)
          refine_lines(chars, classes, blocks: layout == :hangul_blocks) if %i[gugyeol_lines
                                                                               hangul_blocks].include?(layout)
          classes
        end
      end

      # One class per stream character: :main, :hanmun, :note or nil (a
      # mark or bracket, never emitted).
      def prose(chars)
        depth = 0
        chars.map do |char|
          case char
          when BRACKET_OPEN, NOTE_OPEN then (depth += 1) && nil
          when BRACKET_CLOSE, NOTE_CLOSE then (depth = [depth - 1, 0].max) && nil
          else depth.positive? ? :note : :main
          end
        end
      end

      def large_type(chars)
        large = 0
        note = 0
        chars.map do |char|
          case char
          when LARGE_OPEN then (large += 1) && nil
          when LARGE_CLOSE then (large = [large - 1, 0].max) && nil
          when BRACKET_OPEN, NOTE_OPEN then (note += 1) && nil
          when BRACKET_CLOSE, NOTE_CLOSE then (note = [note - 1, 0].max) && nil
          else large.positive? && note.zero? ? :main : :note
          end
        end
      end

      # The Chinese/vernacular split over the :main characters, line by line
      # (a unit boundary ends a line too).
      def refine_lines(chars, classes, blocks:)
        small = small_depths(chars)
        line_spans(chars).each do |from, to|
          vernacular_blocks = blocks ? hangul_small_blocks(chars, small, from, to) : []
          vernacular = (from...to).any? do |i|
            classes[i] == :main && small[i].zero? && chars[i].match?(HANGUL)
          end
          (from...to).each do |i|
            next unless classes[i] == :main
            next if vernacular_blocks.any? { |range| range.cover?(i) }

            classes[i] = :hanmun unless vernacular
          end
        end
      end

      # The small-type depth AT each character (the marks themselves count
      # as inside their own block).
      def small_depths(chars)
        depth = 0
        chars.map do |char|
          depth += 1 if [SMALL_OPEN, READING_OPEN].include?(char)
          here = depth
          depth -= 1 if [SMALL_CLOSE, READING_CLOSE].include?(char) && depth.positive?
          here
        end
      end

      def line_spans(chars)
        spans = []
        from = 0
        chars.each_with_index do |char, i|
          next unless ["\n", UNIT_SEP].include?(char)

          spans << [from, i]
          from = i + 1
        end
        spans << [from, chars.length]
      end

      # Top-level small-type blocks of a line whose text carries hangul (the
      # Kugŭppang's vernacular), as index ranges.
      def hangul_small_blocks(chars, small, from, to)
        ranges = []
        start = nil
        (from...to).each do |i|
          start = i if chars[i] == SMALL_OPEN && small[i] == 1
          next unless chars[i] == SMALL_CLOSE && small[i] == 1 && start

          ranges << (start..i) if chars[start..i].any? { |char| char.match?(HANGUL) }
          start = nil
        end
        ranges
      end

      # Outside brackets the verse (Chinese); inside, gloss to the last ○,
      # rendering after it. A stream that opens on a closing bracket starts
      # inside one (the block began on a page not held).
      def tusi(chars)
        classes = Array.new(chars.length)
        first_close = chars.index(BRACKET_CLOSE)
        depth = first_close && first_close < (chars.index(BRACKET_OPEN) || chars.length) ? 1 : 0
        block_start = 0
        chars.each_with_index do |char, i|
          if char == BRACKET_OPEN
            depth += 1
            block_start = i + 1
          elsif char == BRACKET_CLOSE
            tusi_block(chars, classes, block_start, i) if depth.positive?
            depth = [depth - 1, 0].max
          elsif depth.zero? && !MARKS.include?(char)
            classes[i] = :hanmun
          end
        end
        tusi_block(chars, classes, block_start, chars.length) if depth.positive?
        classes
      end

      def tusi_block(chars, classes, from, to)
        circle = chars[from...to].rindex(CIRCLE)
        (from...to).each do |i|
          next if MARKS.include?(chars[i])

          classes[i] = circle && i <= from + circle ? :note : :main
        end
        classes[from + circle] = nil if circle
      end

      # Per unit and layer two buffers: the bare text (a hanja's reading
      # left out — except in the Chinese original, where small type is the
      # kugyŏl and stays) and the text as keyed (readings in).
      def collect(chars, classes, count)
        buffers = Array.new(count) { LAYERS.to_h { |layer| [layer, [+"", +""]] } }
        unit = 0
        last = nil
        reading = false
        chars.each_with_index do |char, i|
          case char
          when UNIT_SEP then (unit += 1) && (last = nil)
          when "\n" then buffers[unit].each_value { |pair| pair.each { |buffer| buffer << "\n" } } && (last = nil)
          when READING_OPEN then reading = true
          when READING_CLOSE then reading = false
          else
            layer = classes[i]
            next if layer.nil? || MARKS.include?(char)

            append(buffers[unit][layer], char, gap: last && last != layer, bare: !reading || layer == :hanmun)
            last = layer
          end
        end
        buffers.map { |b| layers_of(b) }
      end

      # Text of another layer came between: the two stretches of this one
      # are separate words, never glued.
      def append(pair, char, gap:, bare:)
        pair.each_with_index do |buffer, i|
          next if i.zero? && !bare

          buffer << " " if gap && !buffer.empty? && !buffer.end_with?(" ", "\n")
          buffer << char
        end
      end

      def layers_of(buffers)
        bare = buffers.transform_values { |pair| clean(pair[0]) }
        keyed = buffers.transform_values { |pair| clean(pair[1]) }
        Layers.new(main: bare[:main], hanmun: bare[:hanmun], note: bare[:note], keyed: keyed)
      end

      # Each line trimmed and its runs of blanks made one space; empty lines
      # dropped. Nothing else is touched.
      def clean(text)
        text.lines.map { |line| line.gsub(/[ \t　]+/, " ").strip }.reject(&:empty?).join("\n")
      end
    end
  end
end
