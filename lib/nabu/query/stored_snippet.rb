# frozen_string_literal: true

require_relative "../normalize"
require_relative "match_mark"
require_relative "fold_map"
require_relative "colonial_spelling"

module Nabu
  module Query
    # Build a search-result snippet from a passage's STORED text (P39-r3).
    #
    # The FTS index folds text into a per-language search skeleton
    # (Normalize.search_form): accents stripped, kana voicing marks gone
    # (だ→た, のである→のてある), CJK variants collapsed onto a traditional or
    # even archaic skeleton (学→學, 一→弌, 明→朙). SQLite's snippet() draws its
    # highlight from that folded column, so it renders glyphs the passage never
    # contained — tolerable-by-luck for lightly-folded Greek/Latin, incoherent
    # for CJK and kana (every jpn hit showed pseudo-text). The snippet is
    # therefore rebuilt HERE from the pristine stored text: text_normalized is
    # never shown to a user.
    #
    # == Locating the match (the fold is not length-preserving)
    #
    # The folded offsets do not carry back to the stored glyphs (mark-stripping
    # and 1→n folds change lengths), so we fold the stored text the SAME way the
    # index did but WITH a char-index map back to the stored glyphs
    # (Normalize.fold_with_map, the KWIC mechanism), find the folded query term
    # in that folded string, and map the span back onto the stored glyphs. The
    # map is exact and O(passage length) — run only per DISPLAYED hit (≤ limit),
    # never over the candidate set.
    #
    # --exact instead locates the query LITERALLY in the NFC stored text: its
    # whole point is the stored glyph, and a fold-located span could bracket a
    # variant that merely folds to the same skeleton (辨 where the user typed
    # 弁). Either way the brackets wrap STORED glyphs; when nothing locates
    # (defensive — a real hit always contains a matched term), a leading stored
    # window renders, never the folded form.
    #
    # == --word (P40-w): whole-word highlighting
    #
    # +word:+ narrows the located span to the earliest occurrence that stands as
    # a WHOLE WORD in the stored text — bounded by start/end of text or a
    # non-word character (a combining mark is word-INTERNAL, never a boundary).
    # Search only ever asks for a word snippet on a passage the word FILTER
    # already verified, so the located span exists; the defensive nil branch
    # still falls back to a leading window, never the folded form.
    #
    # == NFC-exempt display (P40-w, item 3)
    #
    # hbo/arc are stored byte-verbatim, NOT NFC (Masoretic combining-mark order;
    # architecture §3, Normalize.NFC_EXEMPT_LANGUAGES). Their snippet must show
    # those stored bytes, so the display text is NOT NFC-folded for them. The
    # locators still reconcile a divergent mark order by comparing NFC-both: the
    # literal locator searches an NFC copy of the display (Hebrew NFC only
    # REORDERS combining marks — it neither composes nor changes length — so an
    # index found in the NFC copy is a valid index into the stored display), and
    # the folded locator rides fold_with_map, which NFC-folds internally and
    # returns a map onto base-letter positions that survive the reorder.
    module StoredSnippet
      # Stored characters of context per side, mirroring Fuzzy::SNIPPET_CONTEXT
      # (the house windowed-snippet convention). Truncation is marked with … .
      # const: a display window width (a UX choice, not a corpus measurement) —
      # the sibling of the DEFAULT-exempt snippet knobs, pinned to the fuzzy value.
      CONTEXT = 40
      ELLIPSIS = "…"
      # A trailing combining mark that a fold dropped sits just outside the
      # mapped span — extend over \p{M} ONLY (never word characters, which would
      # swallow a whole space-free CJK run into the highlight).
      COMBINING_MARK = /\p{M}/
      # A word constituent for --word boundary detection: a letter OR a combining
      # mark (marks are word-internal — a diacritic never opens or closes a
      # word). Everything else — whitespace, punctuation, symbols — is a boundary.
      WORD_CHAR = /[\p{L}\p{M}]/
      # Scripts written without spaces between words: there a query word
      # stands inside a run of letters by nature, and is marked there.
      NO_WORD_BREAK = /[\p{Han}\p{Hiragana}\p{Katakana}\p{Thai}\p{Lao}\p{Khmer}\p{Myanmar}]/
      # In a script written with word breaks, the index matched the query
      # word as a whole word: where it also stands inside another word
      # ("thighe-ar-na" for ar, "T-a-thāgata" for a) that is no match. A
      # word shorter than this is never marked inside another word; a
      # longer one only when it stands nowhere alone (a fold that moved a
      # boundary).
      # const: a display rule on short words (one and two letters), not a census
      INSIDE_WORD_MIN = 3

      module_function

      # A windowed snippet of the STORED +text+ with every query word in the
      # window marked ⟪so⟫ (MatchMark). +terms+ are the pristine query
      # tokens to locate (a trailing * a prefix, marked to its word's end);
      # +exact+ switches to literal (NFC) location for the glyph-exact mode;
      # +word+ keeps whole-word occurrences only. +preferred+ (folded
      # mode): quoted phrases, marked whole and opening the window when one
      # locates; their words are not marked again inside them. The window
      # opens at the earliest located term — or, with +rarest_first+ (the
      # caller ranked +terms+ rarest first), at the first term that
      # locates, so a common word ("of") never takes the window from a
      # rare one.
      def build(text:, language:, terms:, exact: false, word: false, preferred: [], rarest_first: false)
        exempt = Nabu::Normalize.nfc_exempt?(language)
        display = normalized_display(text, exempt: exempt)
        chars = display.chars
        finder = occurrence_finder(display, chars, language, exact: exact, exempt: exempt)
        found = exact ? [] : preferred.zip(located(chars, finder, preferred, word: word, exact: exact, keep: true))
        found = found.reject { |_, spans| spans.empty? }
        phrases = found.map(&:last)
        terms = outside_phrases(terms, found.map(&:first), language) unless found.empty?
        words = located(chars, finder, terms, word: word, exact: exact)
        anchor = phrases.first&.first ||
                 (rarest_first ? words.first&.first : words.filter_map(&:first).min_by(&:first))
        return leading(display) unless anchor

        render_marked(chars, anchor, phrases + words)
      end

      # The query's "quoted phrases", each whole — the +preferred+ locators.
      def phrases(query)
        query.to_s.scan(/"([^"]+)"/).flatten.map { |phrase| phrase.strip.sub(/\*\z/, "") }.reject(&:empty?)
      end

      # +terms+ less the words of the quoted phrases: a phrase matched as a
      # whole, so its words are no match standing alone elsewhere ("to" in
      # "brothers according to the flesh").
      def outside_phrases(terms, phrases, language)
        fold = ->(word) { Nabu::Normalize.search_form(word.to_s.sub(/\*+\z/, ""), language: language) }
        inside = phrases.flat_map(&:split).map(&fold)
        terms.reject { |term| inside.include?(fold.call(term)) }
      end

      # Each locatable term's occurrence spans (sorted), the terms that
      # locate nowhere dropped (+keep+: kept as [], one entry per term), in
      # the order given. +chars+ is the display text's characters, read
      # once per snippet: every test below indexes them, never the string
      # (a character index into a UTF-8 string walks it from its start).
      def located(chars, finder, terms, word:, exact:, keep: false)
        terms.filter_map do |term|
          spans = term_spans(chars, finder, term.to_s, word: word, exact: exact)
          spans if keep || !spans.empty?
        end
      end

      # A term's [start, finish) spans in +display+: whole-word occurrences
      # where it has any (a prefix term: word-initial ones, each run to its
      # word's end); otherwise, unless +word+ asks for whole words only, the
      # occurrences inside other words that the script or the word's length
      # allows (NO_WORD_BREAK, INSIDE_WORD_MIN).
      def term_spans(chars, finder, term, word:, exact:)
        prefix = !exact && term.end_with?("*")
        stem = prefix ? term.sub(/\*+\z/, "") : term
        return [] if stem.empty?

        spans = finder.call(stem)
        spans = spans.map { |start, finish| [start, word_end(chars, finish)] } if prefix
        bounded = spans.select do |start, finish|
          prefix ? left_bounded?(chars, start) : word_bounded?(chars, start, finish)
        end
        return bounded if word || bounded.any?

        spans.select { |start, finish| finish - start >= INSIDE_WORD_MIN || chars[start].match?(NO_WORD_BREAK) }
      end

      # A callable: stem → every [start, finish) span of it in +display+,
      # located through the index's fold (mapped back onto the stored
      # glyphs) or, +exact+, literally in the NFC text.
      def occurrence_finder(display, chars, language, exact:, exempt:)
        if exact
          haystack = exempt ? Nabu::Normalize.nfc(display) : display
          lambda do |stem|
            needle = Nabu::Normalize.nfc(stem)
            occurrences(haystack, needle).map { |index| [index, index + needle.length] }
          end
        else
          folded, map = FoldMap.fold_with_map(display, language: language, nfc: !exempt)
          joined = nil
          lambda do |stem|
            needles = folded_needles(stem, language)
            spans = folded_spans(chars, folded, map, needles)
            next spans unless spans.empty?

            joined ||= without_split_marks(folded, map)
            folded_spans(chars, *joined, needles).map { |span| balanced(chars, span) }.uniq
          end
        end
      end

      # The folded forms of a query word the index may have matched: the
      # passage language's own fold, then every fold of the query
      # (Normalize.query_forms) — Greek capitals filed under another
      # language lower-case to a final σ only the Greek fold writes.
      # A passage held in Parra's colonial Mayan letters is also searched
      # for the word's Parra spellings (ColonialSpelling.parra_spellings):
      # the search read "tzih" as ꜩih there, so the snippet marks Ꜩih.
      # A word typed with a line stroke (Φρον/τείνου) is also looked for
      # joined, as the search read it (Normalize.join_split_words).
      def folded_needles(stem, language)
        parra = ColonialSpelling::PARRA_LANGUAGES.include?(Nabu::Normalize.primary_subtag(language))
        needles = [Nabu::Normalize.search_form(stem, language: language),
                   *Nabu::Normalize.query_forms(stem),
                   *(ColonialSpelling.parra_spellings(stem.downcase) if parra)]
        needles.flat_map { |needle| [needle, Nabu::Normalize.join_split_words(needle, language: language)] }
               .uniq.reject(&:empty?)
      end

      def folded_spans(chars, folded, map, needles)
        needles.flat_map do |needle|
          occurrences(folded, needle).map do |index|
            [map[index], extend_over_marks(chars, map[index + needle.length - 1] + 1)]
          end
        end.uniq.sort
      end

      # Marks a stored text may write inside a word — a slash (λ/όγος), an
      # editor's brackets round letters supplied or expanded ((λ)όγος,
      # λ(όγος)), a vertical bar. Read only when a word locates nowhere
      # whole.
      SPLIT_MARK = %r{[/|()\[\]⟨⟩{}]}
      OPENERS = { ")" => "(", "]" => "[", "⟩" => "⟨", "}" => "{" }.freeze

      # +folded+ and its +map+ with the split marks taken out.
      def without_split_marks(folded, map)
        kept = folded.each_char.with_index.reject { |char, _| char.match?(SPLIT_MARK) }
        [kept.map(&:first).join, kept.map { |_, index| map[index] }]
      end

      # A span read across split marks, widened so a bracket it opens or
      # closes is marked with its pair: (λ)όγος, never (⟪λ)όγος⟫.
      def balanced(chars, (start, finish))
        OPENERS.each do |closer, opener|
          inside = chars[start...finish]
          finish += 1 if inside.count(opener) > inside.count(closer) && chars[finish] == closer
          start -= 1 if inside.count(closer) > inside.count(opener) && start.positive? && chars[start - 1] == opener
        end
        [start, finish]
      end

      # Every character index at which +needle+ starts in +haystack+,
      # overlapping occurrences included, in order. Found by byte seeks and
      # turned into character indices in one forward pass, so the work is
      # linear in the text: a character offset handed to String#index on a
      # UTF-8 string is walked from the start at every call, which made a
      # common word in a book-length passage cost the length times the
      # occurrences (Greek καί in a chronicle of a million characters:
      # minutes). UTF-8 is self-synchronizing, so a byte match of a whole
      # needle always starts on a character.
      def occurrences(haystack, needle)
        return [] if needle.empty?

        step = needle[0].bytesize
        found = []
        byte = 0
        char = 0
        counted = 0
        while (at = haystack.byteindex(needle, byte))
          char += haystack.byteslice(counted, at - counted).length
          counted = at
          found << char
          byte = at + step
        end
        found
      end

      def left_bounded?(chars, start) = start.zero? || !word_char?(chars[start - 1])

      def word_end(chars, finish)
        finish += 1 while finish < chars.length && word_char?(chars[finish])
        finish
      end

      # The window round +anchor+ with every span inside it marked: claimed
      # in the order given (phrases, then the words), none overlapping one
      # already claimed.
      def render_marked(chars, anchor, groups)
        left = [anchor.first - CONTEXT, 0].max
        right = [anchor.last + CONTEXT, chars.length].min
        claimed = []
        groups.each do |spans|
          spans.each do |start, finish|
            next if start < left || finish > right
            next if claimed.any? { |from, to| start < to && finish > from }

            claimed << [start, finish]
          end
        end
        marked = +""
        cursor = left
        claimed.sort.each do |start, finish|
          marked << chars[cursor...start].join << MatchMark.wrap(chars[start...finish].join)
          cursor = finish
        end
        marked << chars[cursor...right].join
        "#{ELLIPSIS if left.positive?}#{marked}#{ELLIPSIS if right < chars.length}"
      end

      # Proximity (P40-w, item 2): a window of the STORED text with BOTH matched
      # terms in [brackets], the two-term contract carried onto the stored glyphs
      # (proximity used to ride the folded FTS snippet). +anchor_terms+ and
      # +near_terms+ are the two sides' locator forms (the anchor's query/surface
      # forms, the near term); each is folded and located exactly as a plain
      # snippet locates one. If a side can't be located (edge) the snippet falls
      # back to the located side, then to a leading window — never the folded form.
      def build_proximity(text:, language:, anchor_terms:, near_terms:)
        exempt = Nabu::Normalize.nfc_exempt?(language)
        display = normalized_display(text, exempt: exempt)
        anchor = locate_folded(display, anchor_terms, language)
        near = locate_folded(display, near_terms, language)
        render_pair(display, anchor, near)
      end

      # True when EVERY term has ≥1 whole-word occurrence in the stored text —
      # the --word FILTER predicate (P40-w). Mirrors the located-span logic, so a
      # snippet built with +word:+ on a passage this accepts always finds a span.
      def word_match?(text:, language:, terms:, exact:)
        exempt = Nabu::Normalize.nfc_exempt?(language)
        display = normalized_display(text, exempt: exempt)
        chars = display.chars
        if exact
          haystack = exempt ? Nabu::Normalize.nfc(display) : display
          terms.all? do |term|
            needle = Nabu::Normalize.nfc(term.to_s)
            needle.empty? || earliest_literal_span(chars, haystack, needle, word: true)
          end
        else
          folded, map = FoldMap.fold_with_map(display, language: language, nfc: !exempt)
          terms.all? do |term|
            needle = Nabu::Normalize.search_form(term, language: language)
            needle.empty? || earliest_folded_span(chars, folded, map, needle, word: true)
          end
        end
      end

      # The display text: byte-verbatim for the NFC-exempt languages (their
      # snippet must show the stored Masoretic bytes), NFC otherwise; whitespace
      # collapsed either way.
      def normalized_display(text, exempt:)
        base = exempt ? text.to_s : Nabu::Normalize.nfc(text.to_s)
        base.gsub(/\s+/, " ").strip
      end

      # [start, finish) char span of the earliest folded term in +display+,
      # mapped back through fold_with_map; nil when no term folds into the text
      # (or, under +word:+, when no occurrence stands as a whole word).
      def locate_folded(display, terms, language, word: false)
        folded, map = FoldMap.fold_with_map(display, language: language)
        chars = display.chars
        best = nil
        terms.each do |term|
          needle = Nabu::Normalize.search_form(term, language: language)
          next if needle.empty?

          span = earliest_folded_span(chars, folded, map, needle, word: word)
          best = span if span && (best.nil? || span.first < best.first)
        end
        best
      end

      # The earliest [start, finish) STORED span where +needle+ (a folded form)
      # occurs in +folded+, mapped back onto +display+; under +word:+ the
      # earliest such occurrence that stands as a whole word. nil when none.
      def earliest_folded_span(chars, folded, map, needle, word:)
        occurrences(folded, needle).each do |index|
          start = map[index]
          finish = extend_over_marks(chars, map[index + needle.length - 1] + 1)
          return [start, finish] if !word || word_bounded?(chars, start, finish)
        end
        nil
      end

      # [start, finish) char span of the earliest literal (NFC) query token in
      # +display+ (or its whole-word occurrence under +word:+); nil when none is
      # present (the --exact post-filter guarantees one for a real hit — the nil
      # branch is defensive only). +exempt+ (hbo/arc) reconciles a divergent
      # Masoretic mark order by locating in an NFC copy of the display.
      def locate_literal(display, terms, exempt:, word: false)
        haystack = exempt ? Nabu::Normalize.nfc(display) : display
        chars = display.chars
        best = nil
        terms.each do |term|
          needle = Nabu::Normalize.nfc(term.to_s)
          next if needle.empty?

          span = earliest_literal_span(chars, haystack, needle, word: word)
          best = span if span && (best.nil? || span.first < best.first)
        end
        best
      end

      # The earliest [start, finish) span where +needle+ occurs literally in
      # +haystack+ (an index into +display+); under +word:+ the earliest whole-
      # word occurrence. haystack may be an NFC copy of a byte-verbatim display,
      # but Hebrew NFC preserves length, so the index is a valid display index.
      def earliest_literal_span(chars, haystack, needle, word:)
        occurrences(haystack, needle).each do |index|
          finish = index + needle.length
          return [index, finish] if !word || word_bounded?(chars, index, finish)
        end
        nil
      end

      # A [start, finish) span stands as a whole word when neither side abuts a
      # word constituent — start/end of text or a non-word char on each flank.
      def word_bounded?(chars, start, finish)
        left_ok = start.zero? || !word_char?(chars[start - 1])
        right_ok = finish >= chars.length || !word_char?(chars[finish])
        left_ok && right_ok
      end

      def word_char?(char)
        char&.match?(WORD_CHAR) || false
      end

      # +chars+: the display's characters (read once by the caller).
      def extend_over_marks(chars, finish)
        finish += 1 while finish < chars.length && chars[finish].match?(COMBINING_MARK)
        finish
      end

      def window(display, (start, finish))
        chars = display.chars
        left = [start - CONTEXT, 0].max
        right = [finish + CONTEXT, chars.length].min
        "#{ELLIPSIS if left.positive?}#{chars[left...start].join}" \
          "#{MatchMark.wrap(chars[start...finish].join)}" \
          "#{chars[finish...right].join}#{ELLIPSIS if right < chars.length}"
      end

      # Two brackets, one window: the earlier span opens the window, the later
      # closes it, with the between-context ellipsized when the terms sit far
      # apart. Overlapping spans (defensive) collapse to a single merged bracket.
      def render_pair(display, span_a, span_b)
        spans = [span_a, span_b].compact
        return leading(display) if spans.empty?
        return window(display, spans.first) if spans.one?

        first, second = spans.sort_by(&:first)
        return window(display, [first.first, [first.last, second.last].max]) if second.first < first.last

        window_two(display, first, second)
      end

      def window_two(display, (s1, f1), (s2, f2))
        chars = display.chars
        left = [s1 - CONTEXT, 0].max
        right = [f2 + CONTEXT, chars.length].min
        middle = if s2 - f1 <= 2 * CONTEXT
                   chars[f1...s2].join
                 else
                   "#{chars[f1, CONTEXT].join}#{ELLIPSIS}#{chars[(s2 - CONTEXT)...s2].join}"
                 end
        "#{ELLIPSIS if left.positive?}#{chars[left...s1].join}" \
          "#{MatchMark.wrap(chars[s1...f1].join)}#{middle}#{MatchMark.wrap(chars[s2...f2].join)}" \
          "#{chars[f2...right].join}#{ELLIPSIS if right < chars.length}"
      end

      # No term located: a leading stored window, no highlight (still stored
      # text — the fold form is never a fallback).
      def leading(display)
        chars = display.chars
        return display if chars.length <= 2 * CONTEXT

        "#{chars[0, 2 * CONTEXT].join}#{ELLIPSIS}"
      end
    end
  end
end
