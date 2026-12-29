# frozen_string_literal: true

require_relative "../normalize"

module Nabu
  module Query
    # The Egyptian sign desk card (P65-2): `nabu char 𓅃` / `nabu char G5`
    # — one hieroglyph in (glyph or Gardiner-style code), the Unikemet
    # identity out: catalog code, description, function, phonetic value,
    # the JSesh/Hieroglyphica/IFAO concordances, core-vs-legacy — plus an
    # "in the wild" panel counting the sign's Gardiner code across the held
    # aes corpus's hiero_inventar token annotations. The `nabu char`
    # honesty rule binds: absent upstream fields are absent sections; no
    # catalog handle → no panel, never "—".
    class HieroCard
      # The card is the seam's Sign record plus the corpus panel
      # ({"passages" => n, "signs" => m}, {} when unprobed/empty) and
      # +code_history+ (the CODE_HISTORY notes for this sign, nil if none).
      Card = Data.define(:glyph, :codepoint, :cat, :unik, :core, :desc, :func,
                         :fval, :jsesh, :hg, :ifao, :alt_seq, :corpus, :didactic, :jsesh_sign,
                         :code_history)

      # The JSesh panel's credit line (the file's CC BY 4.0 grant).
      JSESH_ATTRIBUTION = "Sign data: JSesh signs_description.xml (Serge Rosmorduc) · CC BY 4.0"
      Result = Data.define(:input, :card)

      # JSesh codes whose codepoint changed between Unicode 17.0 and 18.0:
      # +was+ the 17.0 holder, +now+ the 18.0 holder (nil = 18.0 gives the
      # code to no codepoint). Source: the kEH_JSesh tokens of
      # Unikemet-17.0.0.txt (dated 2025-07-21) diffed against
      # Unikemet-18.0.0.txt (dated 2026-05-19), 2026-12-20 — 9 moved, 7
      # dropped that JSesh still describes (the case fixes M8i → M8I and
      # Aa18a → Aa18A stay out: neither old spelling is a JSesh code).
      # Corpora annotated under the 17.0 pairing count the code, the AED
      # postings count the glyph, so on these signs the card's two kinds
      # of counts may describe different signs: the note says so.
      CodeMove = Data.define(:code, :was, :now)
      CODE_HISTORY = [
        %w[F10 U+13108 U+13B83], %w[N37A U+1321A U+13F3C], %w[B1K U+136E8 U+136E9],
        %w[B1J U+136E9 U+136E8], %w[B28 U+13713 U+13712], %w[M3E U+13E12 U+13E11],
        %w[N36D U+13F34 U+13F3D], %w[O190 U+13FDC U+13277], %w[T60 U+14212 U+13316],
        ["B7", "U+13057", nil], ["E34B", "U+13246", nil], ["U23A", "U+1334C", nil],
        ["US1V33AEXTU", "U+133A5", nil], ["H44", "U+13D1F", nil], ["I70A", "U+13D99", nil],
        ["U13A", "U+1429C", nil]
      ].map { |code, was, now| CodeMove.new(code: code, was: was, now: now) }.freeze

      # Gardiner-style code shape (kEH_JSesh: A1, G43, Aa27D, P8h, O29v…).
      CODE = /\A[A-Z][A-Za-z]?\d{1,3}[A-Za-z]{0,2}\z/

      # Does +input+ ride the code lane? The Gardiner shape, or an exact
      # key of a held file: JSesh carries 45 codes outside the shape at the
      # 2026-11-29 pin (30 US-prefixed proposals US1A22VARA/US1Z100EXT, 11
      # VARA/EXTU-suffixed plain codes D26VARA/E16AEXTU, 2 four-digit
      # G1000/G1001, 2 lower-case MdC words nTrw/nn) and Unikemet's
      # kEH_JSesh a few more. Membership is a precompiled hash probe, never
      # a looser pattern — a code-like string no file names, or a Latin
      # word, stays off the lane. CODE itself stays the Gardiner grammar
      # the postings builder mirrors.
      def self.code?(input, hieroglyphs:, jsesh: nil)
        input.match?(CODE) || hieroglyphs.code?(input) || jsesh&.code?(input) || false
      end

      # census: P96 assumption audit (generalized P97-4) — each
      # hiero-annotated shelf carries its OWN annotation key and counting
      # shape; a new shelf adds a row here. The scan stays scoped to these
      # sources' documents so a desk card never walks the whole passages
      # table (8M+ rows; the unscoped LIKE scan measured in MINUTES).
      #   aes    — "hiero_inventar": semicolon-joined Gardiner codes
      #            (measured 2026-08-09).
      #   tla-hf — "hieroglyphs": rendered glyph runs with inline
      #            <g>CODE</g> escapes for signs without codepoints
      #            (3,606 annotated passages measured at the P96 audit).
      #   aed    — PRECOMPILED (P103-2): the hiero_postings table built
      #            from canonical/aed's 13,949 per-text stand-off files
      #            (Store::HieroPostingsBuilder); the card reads ONE row
      #            and reports it under its own additive aed_texts/
      #            aed_signs keys (plus aed_words — word tokens — and
      #            aed_unclear — damaged occurrences, migration 042)
      #            — text grain, never conflated with the
      #            passage-grain counts above. The glyph row first (the
      #            AED runs are plain U+13xxx); a sign AED writes only
      #            as a Gardiner-coded note reads its code-keyed row
      #            (migration 043).
      HIERO_SOURCES = { "aes" => :inventar, "tla-hf" => :glyph_run }.freeze

      # +overlay+ (P72-6): the Nabu::EdubbaOverlay read seam, or nil when
      # the module is unsynced — the card degrades to no didactic section.
      # +jsesh+: the Nabu::JseshSigns read seam, or nil when the
      # jsesh-signs module is unsynced — the card degrades to no JSesh panel
      # and the JSesh-only codes stay unresolved.
      def initialize(hieroglyphs:, catalog: nil, overlay: nil, jsesh: nil)
        @signs = hieroglyphs
        @catalog = catalog
        @overlay = overlay
        @jsesh = jsesh
      end

      def run(input)
        input = Nabu::Normalize.nfc(input.to_s.strip)
        code_lane = self.class.code?(input, hieroglyphs: @signs, jsesh: @jsesh)
        sign = if code_lane
                 @signs.sign_for_code(input) || jsesh_only_sign(input)
               else
                 @signs.sign_for_glyph(input)
               end
        Result.new(input: input, card: sign && card(sign, code_lane ? input : nil))
      end

      # The frozen JSON contract (the SignCard shape): input + card (null
      # when none); absent card fields are null. Existing keys never
      # change; additions are new keys.
      def self.json_payload(result)
        {
          "input" => result.input,
          "card" => result.card&.to_h&.transform_keys(&:to_s)
        }
      end

      private

      # +asked+ is the code the reader typed (nil on the glyph lane): on a
      # multi-coded sign (U+130C8 "D66 D245") it leads the sign's codes,
      # so `nabu char D245` shows D245's JSesh record.
      def card(sign, asked)
        codes = sign.jsesh_codes
        codes = [asked] | codes if codes.include?(asked)
        Card.new(
          glyph: sign.glyph, codepoint: sign.codepoint, cat: sign.cat,
          unik: sign.unik, core: sign.core, desc: sign.desc, func: sign.func,
          fval: sign.fval, jsesh: sign.jsesh, hg: sign.hg, ifao: sign.ifao,
          alt_seq: sign.alt_seq, corpus: corpus_panel(sign, codes),
          didactic: didactic_panel(sign, codes), jsesh_sign: jsesh_panel(codes),
          code_history: code_history(sign, codes)
        )
      end

      # One line per CODE_HISTORY row touching this sign — as the code's
      # 17.0 holder, its 18.0 holder, or by the code itself (a dropped
      # code's code-only card); nil when none.
      def code_history(sign, codes)
        notes = CODE_HISTORY.filter_map do |move|
          next unless (sign.codepoint && [move.was, move.now].include?(sign.codepoint)) ||
                      codes.include?(move.code)

          "code #{move.code} pointed at #{move.was} before Unicode 18 " \
            "(#{move.now ? "now #{move.now}" : 'no codepoint carries it now'})"
        end
        notes.empty? ? nil : notes
      end

      # A code Unicode never encoded but JSesh describes (A1A — 3,014 of
      # JSesh's 6,800 against Unicode 18.0, measured 2026-12-20): a sign
      # record carrying only the code, so the card's Unikemet fields are
      # null and the JSesh panel (and the code-keyed corpus counts) carry
      # it.
      def jsesh_only_sign(code)
        return nil unless @jsesh&.sign_for_code(code)

        Nabu::Hieroglyphs::Sign.new(**Nabu::Hieroglyphs::Sign.members.to_h { |member| [member, nil] }, jsesh: code)
      end

      # The JSesh sign-description panel for the card's first code JSesh
      # describes, a plain hash riding the JSON contract additively; nil =
      # no module or no record.
      def jsesh_panel(codes)
        record = @jsesh && codes.lazy.filter_map { |code| @jsesh.sign_for_code(code) }.first
        return nil unless record

        {
          "code" => record.code, "always_display" => record.always_display,
          "values" => record.values.map { |v| { "value" => v.value, "type" => v.type, "use" => v.use } },
          "variant_of" => record.variant_of.map do |v|
            { "code" => v.code, "similar" => v.similar, "linguistic" => v.linguistic }
          end,
          "variants" => record.variants, "contains" => record.contains, "part_of" => record.part_of,
          "tags" => record.tags, "descriptions" => record.descriptions,
          "attribution" => JSESH_ATTRIBUTION
        }
      end

      # The Edubba overlay for the sign's Gardiner code (P72-6): the
      # contract's stable fields as a plain hash (rides the JSON contract
      # additively). JOIN KEY correction (relayed to Edubba): their
      # `gardiner` matches our card's JSESH field (G43) — our `cat` is
      # the Gardiner-PLUS kEH_Cat shape (G-12-002). hg is the fallback.
      # nil = no overlay module or no entry — an absent section, never a
      # placeholder.
      def didactic_panel(sign, codes)
        return nil unless @overlay

        entry = codes.lazy.filter_map { |code| @overlay[code] }.first || (sign.hg && @overlay[sign.hg])
        entry && Nabu::Query::Char.serialize(entry).merge("attribution" => Nabu::EdubbaOverlay::ATTRIBUTION)
      end

      # Passage + token counts of the sign over every held hiero-annotated
      # shelf, each counted by its own shape (HIERO_SOURCES): aes's
      # semicolon-bounded Gardiner codes (N35 must never count N35A) and
      # tla-hf's glyph runs (the rendered codepoint plus the <g>CODE</g>
      # no-codepoint escape). Every code of a multi-coded sign counts — each
      # spells this one sign. SQL LIKE prefilters each scoped scan.
      # No catalog / no passages table / no code → {}.
      def corpus_panel(sign, codes)
        return {} unless codes.any? && @catalog&.table_exists?(:passages)

        passages = 0
        tokens = 0
        HIERO_SOURCES.each do |slug, shape|
          count_source(slug, shape, sign, codes) do |passage_tokens|
            passages += 1
            tokens += passage_tokens
          end
        end
        panel = passages.zero? ? {} : { "passages" => passages, "signs" => tokens }
        panel.merge(aed_panel(sign, codes))
      end

      # The precompiled AED postings row (P103-2) — additive keys on the
      # frozen corpus contract. The glyph-keyed row wins; a sign AED never
      # writes as a codepoint falls back to its code-keyed row (the
      # Gardiner-coded "Keine Entsprechung" notes, migration 043). No row
      # (unfetched cone, unattested sign) → no keys, never zero-filled.
      # A sign AED writes BOTH ways (N35: 2,025 texts as the glyph, 443 as
      # the coded note) carries the code-keyed row beside the glyph row,
      # under aed_coded_ keys with the code it was read under: each
      # occurrence is one or the other, but a text may hold both, so the
      # two rows are shown apart, never summed.
      def aed_panel(sign, codes)
        return {} unless @catalog&.table_exists?(:hiero_postings)

        postings = @catalog[:hiero_postings]
        glyph_row = sign.glyph && postings.first(glyph: sign.glyph)
        coded = codes.lazy.filter_map { |code| postings.first(code: code) }.first
        row = glyph_row || coded
        return {} unless row

        # The finer grain (migration 042): word-token attestations and
        # damaged (<unclear>) occurrences — further additive keys.
        panel = { "aed_texts" => row[:texts], "aed_signs" => row[:signs],
                  "aed_words" => row[:words], "aed_unclear" => row[:unclear] }
        return panel unless glyph_row && coded

        panel.merge("aed_coded_texts" => coded[:texts], "aed_coded_signs" => coded[:signs],
                    "aed_coded_words" => coded[:words], "aed_coded_unclear" => coded[:unclear],
                    "aed_coded_code" => coded[:code])
      end

      def count_source(slug, shape, sign, codes)
        key = shape == :inventar ? "hiero_inventar" : "hieroglyphs"
        # The tla-hf prefilter must OR both spellings: a sign upstream
        # lacked a codepoint for is written ONLY as its <g>CODE</g>
        # escape, never as the glyph Unikemet later assigned.
        needles = shape == :inventar ? codes : [sign.glyph, *codes.map { |code| "<g>#{code}</g>" }].compact
        spellings = needles.map do |needle|
          escaped = needle.gsub(/[%_\\]/) { |c| "\\#{c}" }
          Sequel.like(:annotations_json, "%#{escaped}%", escape: "\\")
        end
        source_ids = @catalog[:sources].where(slug: slug).select(:id)
        document_ids = @catalog[:documents].where(source_id: source_ids).select(:id)
        @catalog[:passages]
          .where(withdrawn: false, document_id: document_ids)
          .where(Sequel.like(:annotations_json, "%#{key}%", escape: "\\"))
          .where(Sequel.|(*spellings))
          .select_map(:annotations_json).each do |json|
          count = count_in(json.to_s, shape, sign, codes)
          yield count unless count.zero?
        end
      end

      # One passage's token count under the source's shape.
      def count_in(json, shape, sign, codes)
        if shape == :inventar
          json.scan(/"hiero_inventar":\s*"([^"]*)"/)
              .sum { |(value)| value.split(";").count { |token| codes.include?(token) } }
        else
          json.scan(/"hieroglyphs":\s*"((?:[^"\\]|\\.)*)"/).sum do |(value)|
            run = value.gsub(/\\u([0-9a-fA-F]{4})/) { [Regexp.last_match(1).hex].pack("U") }
            glyphs = sign.glyph ? run.scan(sign.glyph).size : 0
            glyphs + codes.sum { |code| run.scan("<g>#{code}</g>").size }
          end
        end
      end
    end
  end
end
