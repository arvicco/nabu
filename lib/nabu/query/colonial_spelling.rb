# frozen_string_literal: true

require_relative "../normalize"

module Nabu
  module Query
    # Query-side readings of two colonial American orthographies, so a
    # reader who types a text the way printed transcriptions give it
    # reaches the held text without a re-fold of the index (the index
    # stays as it is; only what the reader typed is expanded — it answers
    # on the live library at once).
    #
    # == The Parra letters (K'iche', Kaqchikel)
    #
    # Ximénez's Popol Wuj (popolwuj) and Brinton's Annals of the
    # Cakchiquels (brinton) are held in the colonial letters Francisco de
    # la Parra devised for the K'ichean ejectives. Their values, read off
    # the held text itself: ꜩ = tz (ꜩih "word", modern tzij; quiꜩih
    # "true"), ꜯ = tzʼ (ꜯutuhile, the Tzʼutujil; ꜯiquin "bird", tzʼikin),
    # ꜫ = qʼ (ꜫaꜫ "fire", qʼaqʼ; amaꜫ "nation", amaqʼ), ꜭ = kʼ (ꜭux
    # "heart", kʼuxʼ; ꜭahol "son", kʼajol). A query in the standard
    # letters (tz, tzʼ, qʼ, kʼ — or q and k with the glottal mark left off,
    # as many printed editions do) is also read with the Parra letter at
    # every such place, in every combination, since one passage can mix
    # them (the Annals write plain tz beside ꜯ).
    #
    # == Colonial Quechua spelling against a normalised transliteration
    #
    # LANGAS serves some Quechua records (the Huarochirí manuscript among
    # them) only in its editors' normalised transliteration: three vowels,
    # k and q kept apart, w for the glide, ŝ and ĉ for the second sibilant
    # and affricate. A reader quoting the manuscript's own spelling
    # ("machoncuna ñaupa pacha") is read the other way: at each place where
    # colonial spelling differs from the transliteration the alternatives
    # the held text uses are tried (QUECHUA_SITES, each line justified
    # there), the candidates are folded the way the index folds Quechua,
    # and only candidates the index actually holds are kept — so the
    # expansion stays a handful of real words, never a blind product.
    module ColonialSpelling
      # The scopes: a search confined to these sources, or asserting one of
      # these languages, reads the query in the colonial spelling too.
      # The Quechua reading is never unscoped: its candidates are real
      # words of other languages too (an o→u swap finds Spanish). The full
      # Parra reading would multiply every k/q/tz query library-wide; with
      # no scope named only its held, lettered forms are tried
      # (#parra_held_forms).
      # census: 2026-12-25 — the held sources and languages that carry the
      # colonial Mayan letters and colonial Quechua spelling; a new source of
      # either kind joins its list.
      PARRA_SOURCES = %w[popolwuj brinton].freeze
      PARRA_LANGUAGES = %w[quc cak].freeze
      QUECHUA_SOURCES = %w[langas].freeze
      QUECHUA_LANGUAGES = %w[qwc que].freeze

      APOSTROPHE = "['ʼ’‘`´]"
      # Standard spelling → the Parra letter(s) the same sound is held in.
      # First match wins at each place (tzʼ before tz, qʼ before q).
      # Beside the letters, the period's u/v: a word opening in u is held
      # with v (vbi, vꜩ — 2,688 words open in v, 52 in u, in the held
      # K'iche'; 782 to 63 in the Kaqchikel).
      PARRA_SITES = [
        [/(?<!\p{L})u/, %w[v]],
        [/tz#{APOSTROPHE}/o, %w[ꜯ]],
        [/tz/, %w[ꜩ ꜯ]],
        [/q#{APOSTROPHE}/o, %w[ꜫ]],
        [/q(?!u)/, %w[ꜫ]],
        [/k#{APOSTROPHE}/o, %w[ꜭ]],
        [/k/, %w[ꜭ]],
        # The modern alphabet (the Guatemalan academy's, 1987): j where
        # the colonial text writes h (ojer tzij → oher ꜩih; ajaw → ahau),
        # w where it writes v before a vowel and u after one (waral →
        # varal, winaq → vinac). The held K'iche' and Kaqchikel carry no w
        # (1 passage of 155, none of 229) and j only in Spanish words.
        [/j/, %w[h]],
        [/w/, %w[v u]]
      ].freeze
      # The Parra letters spelled out in the standard letters, for the
      # reading line a hit in them carries.
      PARRA_READING = {
        "Ꜩ" => "Tz", "ꜩ" => "tz", "Ꜯ" => "Tzʼ", "ꜯ" => "tzʼ",
        "Ꜫ" => "Qʼ", "ꜫ" => "qʼ", "Ꜭ" => "Kʼ", "ꜭ" => "kʼ"
      }.freeze
      PARRA_LETTERS = /[#{PARRA_READING.keys.join}]/

      # Colonial spelling → the transliteration's spellings at that place
      # (the colonial spelling itself is always kept: names and Spanish
      # loans stay in colonial spelling in the transliteration —
      # Pariacaca, Huiracocha, porque). What the held Huarochirí text
      # (1,495 segments) shows:
      #   qu before e/i  → k or q   quillca → qillqa; the held text has no
      #                             Spanish "qu" outside loans
      #   ch             → ĉ        yachan → yaĉan (ĉ, 731 times)
      #   c before e/i   → s        ce/ci as s, cf. "sapa", "sisa"
      #   c elsewhere    → k or q   cuna → kuna, carca → karqa (k 7,207,
      #                             q 6,507 times; c only in names/loans)
      #   ç, z           → s        cauçay → kawsay
      #   s, ss          → ŝ or s   ñiscap → ñiŝqap, causascan → kawsaŝqan
      #                             (ŝ, the second sibilant, is a letter of
      #                             its own inside the index: Normalize::
      #                             KEPT_LETTERS)
      #   x              → ŝ        the transliteration's second sibilant
      #   hu, gu + vowel → w        huaca → waka, huañu → wañu (w 1,787)
      #   u after a vowel, before a consonant → w   ñaupa → ñawpa
      #   o              → u        machon → machun (o only in loans/names)
      #   e              → i        (e 285 times, all in loans/names)
      #   y off a vowel  → i        yndio → Indio
      QUECHUA_SITES = [
        [/qu(?=[eiéí])/, %w[k q]],
        [/ch/, %w[ĉ]],
        [/c(?=[eiéí])/, %w[s]],
        [/c/, %w[k q]],
        [/[çz]/, %w[s]],
        [/ss?/, %w[ŝ s]],
        [/x/, %w[ŝ]],
        [/[hg]u(?=[aeiouáéíóú])/, %w[w]],
        [/(?<=[aeiouáéíóú])u(?![aeiouáéíóú])/, %w[w]],
        [/[oó]/, %w[u]],
        [/[eé]/, %w[i]],
        [/(?<![aeiouáéíóú])y(?![aeiouáéíóú])/, %w[i]]
      ].freeze
      QUECHUA_LANGUAGE = "qwc"
      # const: bounds on the expansion (a cap on work done per query, not a
      # corpus census): spellings tried per word, whole-query variants kept.
      MAX_CANDIDATES = 512
      MAX_VARIANTS = 32
      # A token carrying FTS syntax (a phrase, a prefix, a column filter,
      # a boolean operator) is the reader's own power query: left alone.
      SYNTAX = /["*:()^]|\A(?:AND|OR|NOT|NEAR)\z/

      module_function

      def parra_scope?(lang:, source:, sources:)
        scoped?(PARRA_SOURCES, PARRA_LANGUAGES, lang: lang, source: source, sources: sources)
      end

      def quechua_scope?(lang:, source:, sources:)
        scoped?(QUECHUA_SOURCES, QUECHUA_LANGUAGES, lang: lang, source: source, sources: sources)
      end

      def scoped?(slugs, languages, lang:, source:, sources:)
        listed = Array(sources)
        slugs.include?(source) || (listed.any? && (listed - slugs).empty?) ||
          languages.include?(lang.to_s.downcase.split(/[-_]/).first)
      end

      # The query re-spelled with the Parra letters, every combination of
      # the standard-letter places (the query as typed excluded); [] when
      # it has no such place. Too many places to combine: every place in
      # its first Parra letter only.
      def parra_forms(query)
        src = Nabu::Normalize.nfc(query.to_s).downcase
        return [] if src.split.any? { |token| token.match?(SYNTAX) }

        parts = segments(src, PARRA_SITES)
        choices = parts.map { |part| part.is_a?(Array) ? part : [part] }
        size = choices.reduce(1) { |product, options| product * options.size }
        forms = if size <= MAX_VARIANTS
                  combine(choices)
                else
                  [parts.map { |part| part.is_a?(Array) ? part[1] : part }.join]
                end
        forms - [src]
      end

      # The library-wide Parra reading (a search with no source, source
      # list or language named): whole-query forms in the index's folded
      # form, each word replaced by its Parra spellings the index holds
      # (+frequencies+ as for #quechua_forms), keeping only forms that
      # carry a Parra letter. Such a form reaches only text written in the
      # letters — by the census below, the two colonial Mayan shelves and
      # the tz ligature (ꜩ) of early German print, which reads the same —
      # so the reading adds no noise elsewhere; a query whose held
      # readings carry no Parra letter is left as typed.
      # census: 2026-12-26 — where the Parra letters occur in the library
      # (the index's character census): popolwuj (ꜩ ꜫ ꜭ), brinton (ꜫ ꜭ ꜯ),
      # hab-edoc (ꜩ, 20 German documents) and okhc (ꜫ, 1 document).
      def parra_held_forms(query, frequencies:)
        tokens = Nabu::Normalize.nfc(query.to_s).downcase.split
        return [] if tokens.empty? || tokens.any? { |token| token.match?(SYNTAX) }

        per_token = tokens.map { |token| parra_spellings(token) }
        return [] unless per_token.flatten.any? { |term| term.match?(PARRA_LETTERS) }

        counts = frequencies.call(per_token.flatten.uniq) or return []
        held = tokens.each_with_index.map do |token, index|
          kept = per_token[index].select { |term| counts.fetch(term, 0).positive? }.sort_by { |term| -counts[term] }
          kept.empty? ? [parra_fold(token)] : kept
        end
        forms = trim(held).then { |lists| lists.first.product(*lists.drop(1)) }.map { |words| words.join(" ") }
        forms.grep(PARRA_LETTERS) - [tokens.map { |token| parra_fold(token) }.join(" ")]
      end

      # Every Parra spelling of one word, as typed included, folded the way
      # the index folds K'iche' (bounded by MAX_CANDIDATES).
      def parra_spellings(token)
        choices = segments(token, PARRA_SITES).map { |part| part.is_a?(Array) ? part : [part] }
        spellings = [""]
        choices.each do |options|
          spellings = spellings.flat_map { |head| options.map { |option| head + option } }.first(MAX_CANDIDATES)
        end
        spellings.map { |spelling| parra_fold(spelling) }.uniq
      end

      def parra_fold(text)
        Nabu::Normalize.search_form(text, language: PARRA_LANGUAGES.first)
      end

      # +text+ with the Parra letters spelled out, or nil when it has none.
      def parra_reading(text)
        return nil unless text.to_s.match?(PARRA_LETTERS)

        text.gsub(PARRA_LETTERS, PARRA_READING)
      end

      # The query read as colonial Quechua: whole-query variants in the
      # index's folded form, each word replaced by the transliteration
      # spellings the index holds (+frequencies+: terms → {term => df}, the
      # index vocabulary; nil from it = no vocabulary, no expansion). [] when
      # no word has a held alternative.
      def quechua_forms(query, frequencies:)
        tokens = Nabu::Normalize.nfc(query.to_s).downcase.split
        return [] if tokens.empty? || tokens.any? { |token| token.match?(SYNTAX) }

        per_token = tokens.map { |token| quechua_candidates(token) }
        counts = frequencies.call(per_token.flatten.uniq) or return []
        held = tokens.each_with_index.map do |token, index|
          kept = per_token[index].select { |term| counts.fetch(term, 0).positive? }
                                 .sort_by { |term| -counts[term] }
          kept.empty? ? [fold(token)] : kept
        end
        held = trim(held)
        plain = tokens.map { |token| fold(token) }.join(" ")
        held.first.product(*held.drop(1)).map { |words| words.join(" ") } - [plain]
      end

      # Every colonial-to-transliteration spelling of one word, folded the
      # way the index folds Quechua (bounded by MAX_CANDIDATES).
      def quechua_candidates(token)
        parts = segments(token, QUECHUA_SITES).map { |part| part.is_a?(Array) ? part : [part] }
        spellings = [""]
        parts.each do |options|
          spellings = spellings.flat_map { |head| options.map { |option| head + option } }
                               .first(MAX_CANDIDATES)
        end
        spellings.map { |spelling| fold(spelling) }.uniq
      end

      def fold(text)
        Nabu::Normalize.search_form(text, language: QUECHUA_LANGUAGE)
      end

      # +text+ cut at the places +sites+ name: plain strings between, and at
      # each place an Array [as typed, *alternatives]. The first site (in
      # order) matching at the leftmost place wins; lookarounds see the
      # whole word.
      def segments(text, sites)
        union = Regexp.union(sites.map(&:first))
        parts = []
        position = 0
        while (match = union.match(text, position))
          start = match.begin(0)
          parts << text[position...start] if start > position
          options = sites.find { |pattern, _| pattern.match(text, start)&.begin(0) == start }.last
          parts << [match[0], *options]
          position = match.end(0)
        end
        parts << text[position..] if position < text.length
        parts
      end

      # Cartesian product of +choices+ (each an Array of strings), each
      # combination concatenated.
      def combine(choices)
        choices.reduce([""]) { |heads, options| heads.flat_map { |head| options.map { |option| head + option } } }
      end

      # Per-word lists cut (rarest-held last) until their product fits.
      def trim(held)
        held = held.map(&:dup)
        while held.reduce(1) { |product, list| product * list.size } > MAX_VARIANTS
          longest = held.max_by(&:size)
          longest.pop
        end
        held
      end
    end
  end
end
