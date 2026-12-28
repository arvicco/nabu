# frozen_string_literal: true

require_relative "../normalize"
require_relative "../char_dispatch"
require_relative "sign_card"
require_relative "hiero_card"
require_relative "char"
require_relative "unicode_card"
require_relative "sign_search_lens"
require_relative "han_index_lens"
require_relative "sign_number_lens"
require_relative "sign_list_lens"

module Nabu
  module Query
    # The sign lookup: ONE dispatch behind `nabu char`, the assistants'
    # sign tool and the sign screen of `nabu server`. An input may mean
    # several things at once — "qi" is a value of the cuneiform sign KIN
    # and the Mandarin reading of 氣, 七, 其 … — so the lookup reads it
    # through every LENS that has an answer and returns them grouped and
    # counted, never only the first that matched. A QUALIFIER narrows the
    # reading to one lens (the closed vocabulary of QUALIFIERS; the command
    # line's --as, the tool's `as`, the page's control all use these words).
    #
    # Each group carries its lens's own record unchanged (the sign card,
    # the hieroglyph card, the Han card, the reading list), so a consumer
    # that knew one lens's shape reads it as before (#json_payload).
    class SignLookup
      class Error < Nabu::Error
      end

      # What the lookup reads from; any member may be nil (that lens is
      # then silent — absent data is an absent lens, never an error). The
      # data files a lens may not need (the Egyptian sign files, the
      # Unicode data) may be given as a callable, loaded only when a lens
      # asks for them: a lookup of "qi" never reads the Unicode names.
      Sources = Data.define(:sign_list, :readings, :fulltext, :catalog, :overlay,
                            :hieroglyphs, :jsesh, :ucd) do
        def initialize(sign_list: nil, readings: nil, fulltext: nil, catalog: nil, overlay: nil,
                       hieroglyphs: nil, jsesh: nil, ucd: nil)
          super
        end

        def sign_list = lazy(:sign_list)
        def readings = lazy(:readings)
        def overlay = lazy(:overlay)
        def hieroglyphs = lazy(:hieroglyphs)
        def jsesh = lazy(:jsesh)
        def ucd = lazy(:ucd)

        private

        def lazy(member)
          value = to_h[member]
          value.respond_to?(:call) ? value.call : value
        end
      end

      # One lens's answer. +lens+ = the lens id; +as+ = the qualifier that
      # narrows to exactly this answer; +label+ = what the input was read
      # as ("cuneiform value"); +count+ = how many signs or characters
      # answer; +summary+ = one line ("KIN", "34 Han characters read qi");
      # +payload+ = the lens's own JSON record; +result+ = the query object
      # the command line renders from.
      Group = Data.define(:lens, :as, :label, :count, :summary, :payload, :result)
      Answer = Data.define(:input, :qualifier, :groups)

      # const: the closed qualifier vocabulary (command line, tool, page).
      QUALIFIERS = {
        "any" => "every lens that answers, grouped and counted (the default)",
        "cuneiform-value" => "a cuneiform sign value (qi, szesz, idx)",
        "sign-name" => "a cuneiform sign name or sign-list number (KIN, |ŠEŠ.AB|, MZL815, 852)",
        "hieroglyph" => "an Egyptian hieroglyph or its Gardiner code (𓅃, G5)",
        "han" => "one Han character (水)",
        "han-reading" => "a Han reading: Mandarin pinyin with or without the tone (qi, qì, qi4) " \
                         "or a Japanese on/kun reading (タイ, ひと, TAI, hito)",
        "identity" => "the glyph itself: its code point and Unicode identity",
        "unicode-name" => "a Unicode code point or name, whole or by its words (U+10900, " \
                          "PHOENICIAN LETTER ALF, fehu)",
        "sign" => "any sign lens: a cuneiform glyph, name, value or list number, or a hieroglyph"
      }.merge(SignSearchLens::QUALIFIERS).merge(HanKeys::QUALIFIERS).freeze

      # Older and spoken forms of the same words.
      ALIASES = { "reading" => "han-reading", "pinyin" => "han-reading", "value" => "cuneiform-value",
                  "name" => "sign-name", "gardiner" => "hieroglyph", "character" => "han",
                  "unicode" => "unicode-name", "codepoint" => "unicode-name" }.merge(SignSearchLens::ALIASES)
                .merge(HanKeys::QUALIFIER_ALIASES).freeze

      # The readings the Han reading lens searches, and the ones held that
      # are searched when the reading is asked in their own language.
      READINGS_SEARCHED = "Mandarin pinyin (Unihan) · Japanese on and kun (KANJIDIC2)"
      READINGS_SHOWN_ONLY = "Cantonese, Korean, Vietnamese (Unihan) · Middle and Old Chinese (Baxter–Sagart) — " \
                            "each searched when the reading is asked as that language"

      # The tone marks of pinyin (after NFD), by tone number.
      TONE_MARKS = { "̄" => 1, "́" => 2, "̌" => 3, "̀" => 4 }.freeze

      # A qualifier word → its canonical form; nil/"" → "any". Case,
      # spaces and underscores fold ("Han reading" → han-reading).
      def self.qualifier(word)
        return "any" if word.nil? || word.to_s.strip.empty?

        key = word.to_s.strip.downcase.tr(" _", "--")
        key = ALIASES.fetch(key, key)
        return key if QUALIFIERS.key?(key)

        raise Error, "unknown qualifier #{word.inspect} — one of #{QUALIFIERS.keys.join(' · ')}"
      end

      def initialize(sources)
        @sources = sources
      end

      # The input read through every lens the qualifier names. +limit+ and
      # +offset+ page a long reading list (nil limit = all); +tone+ (1–5)
      # keeps the pinyin readings of one tone — a trailing tone digit on
      # the input (qi4) says the same.
      def run(input, as: nil, limit: nil, offset: 0, tone: nil)
        qualifier = self.class.qualifier(as)
        input = Nabu::Normalize.nfc(input.to_s.strip)
        groups = self.class.lenses.select { |lens| lens.serves?(qualifier) }.filter_map do |lens|
          lens.answer(input, @sources, qualifier: qualifier, limit: limit, offset: offset.to_i, tone: tone)
        end
        # Nothing answered "any": the searches (component, sense, the other
        # Han readings) are asked last.
        if groups.empty? && qualifier == "any"
          searches = self.class.lenses.select { |lens| lens.respond_to?(:fallback?) && lens.fallback? }
          groups = searches.filter_map do |lens|
            lens.answer(input, @sources, qualifier: qualifier, limit: limit, offset: offset.to_i)
          end
        end
        Answer.new(input: input, qualifier: qualifier, groups: groups)
      end

      # The machine record. One lens answering: that lens's record,
      # unchanged. Several: the first lens's record (so its keys keep their
      # shape) plus "groups" — every answer in order with its lens, label,
      # count, summary and its own record under "answer". A narrowed lookup
      # names its qualifier ("as"). +wrap+ turns a group into the record a
      # caller serves (the tool adds each answer's licence envelope).
      def self.json_payload(answer, wrap: :payload.to_proc)
        return {} if answer.groups.empty?

        payload = wrap.call(answer.groups.first).dup
        payload["as"] = answer.qualifier unless answer.qualifier == "any"
        if answer.groups.size > 1
          payload["groups"] = answer.groups.map { |group| group_record(group).merge("answer" => wrap.call(group)) }
        end
        payload
      end

      def self.group_record(group)
        { "lens" => group.lens, "as" => group.as, "label" => group.label, "count" => group.count,
          "summary" => group.summary }
      end

      # The tone of one pinyin syllable as the shelf spells it: 1–4 by its
      # mark, 5 for the neutral tone (no mark).
      def self.tone_of(syllable)
        syllable.unicode_normalize(:nfd).each_char { |ch| return TONE_MARKS[ch] if TONE_MARKS.key?(ch) }
        5
      end

      # -- the lenses ---------------------------------------------------------
      #
      # Each lens answers .serves?(qualifier) and .answer(input, sources,
      # qualifier:, limit:, offset:, tone:) → Group or nil.

      # The Oracc Sign List: a cuneiform glyph, a sign name, a value, a
      # sign-list number (Query::SignCard's lanes).
      module CuneiformLens
        LANES = { "any" => SignCard::LANES, "sign" => SignCard::LANES,
                  "cuneiform-value" => %i[value], "sign-name" => %i[name list] }.freeze
        LABELS = { glyph: "cuneiform sign", name: "cuneiform sign name", value: "cuneiform value",
                   list: "sign-list number" }.freeze
        NARROW = { glyph: "sign", name: "sign-name", value: "cuneiform-value", list: "sign-name" }.freeze

        def self.serves?(qualifier) = LANES.key?(qualifier)

        def self.answer(input, sources, qualifier:, **)
          list = sources.sign_list or return nil
          query = SignCard.new(sign_list: list, readings: sources.readings, fulltext: sources.fulltext,
                               catalog: sources.catalog, overlay: sources.overlay)
          result, lane = query.run_lanes(input, LANES.fetch(qualifier))
          return nil unless lane && (result.card || result.candidates.any?)

          count = result.card ? 1 : result.candidates.size
          summary = result.card&.name ||
                    "#{count} candidate signs: #{result.candidates.map(&:name).join(', ')}"
          Group.new(lens: "cuneiform", as: NARROW.fetch(lane), label: LABELS.fetch(lane), count: count,
                    summary: summary, payload: SignCard.json_payload(result), result: result)
        end
      end

      # Unikemet (and JSesh): an Egyptian hieroglyph or a Gardiner code.
      module HieroglyphLens
        def self.serves?(qualifier) = %w[any sign hieroglyph].include?(qualifier)

        # A code is printable ASCII (G5, nTrw, US1Z100EXT): any other input
        # that is no hieroglyph never loads the Egyptian sign files.
        CODE_SHAPE = /\A[\x21-\x7E]+\z/

        def self.answer(input, sources, **)
          glyph = Nabu::CharDispatch.lane(input) == :hieroglyphic
          return nil unless glyph || input.match?(CODE_SHAPE)

          signs = sources.hieroglyphs or return nil
          return nil unless glyph || HieroCard.code?(input, hieroglyphs: signs, jsesh: sources.jsesh)

          result = HieroCard.new(hieroglyphs: signs, catalog: sources.catalog, overlay: sources.overlay,
                                 jsesh: sources.jsesh).run(input)
          card = result.card or return nil
          Group.new(lens: "hieroglyph", as: "hieroglyph", label: glyph ? "hieroglyph" : "hieroglyph (Gardiner code)",
                    count: 1, summary: [card.glyph, card.jsesh || card.unik].compact.join(" "),
                    payload: HieroCard.json_payload(result), result: result)
        end
      end

      # The Han dictionary shelves: one Han character's card.
      module HanCharacterLens
        HAN = /\A\p{Han}\z/

        def self.serves?(qualifier) = %w[any han].include?(qualifier)

        def self.answer(input, sources, **)
          return nil unless input.match?(HAN)

          catalog = sources.catalog
          return nil unless catalog&.table_exists?(:dictionary_entries)

          query = Char.new(catalog: catalog, fulltext: sources.fulltext)
          held = query.held_cjk_sources
          return nil if held.empty?

          card = query.run(input) or return nil
          Group.new(lens: "han", as: "han", label: "Han character", count: 1, summary: input,
                    payload: { "kind" => "han" }.merge(Char.json_payload(input, card)),
                    result: { card: card, held_cjk: held })
        end
      end

      # The reverse reading lane: every Han character a reading names
      # (Query::Char#characters_for_reading), paged, with the tone as a
      # filter on the pinyin readings.
      module HanReadingLens
        TONE_DIGIT = /\A(?<base>\p{Latin}+)(?<tone>[1-5])\z/

        def self.serves?(qualifier) = %w[any han-reading].include?(qualifier)

        def self.answer(input, sources, limit: nil, offset: 0, tone: nil, **)
          return nil unless input.match?(Char::PINYIN_INPUT) || input.match?(Char::KANA_INPUT)

          catalog = sources.catalog
          return nil unless catalog&.table_exists?(:dictionary_entries)

          base = input
          if (digit = input.match(TONE_DIGIT))
            base = digit[:base]
            tone ||= digit[:tone]
          end
          all = Char.new(catalog: catalog).characters_for_reading(base)
          order = attestation(sources.fulltext, all.map(&:glyph).uniq)
          all = all.each_with_index.sort_by { |match, i| [-order.fetch(match.glyph, 0), i] }.map(&:first) if order.any?
          tones = all.select { |match| match.kind == "pinyin" }
                     .map { |match| SignLookup.tone_of(match.reading) }.tally
                     .sort.to_h { |number, count| [number.to_s, count] }
          tone = tone&.to_i
          kept = tone ? all.select { |m| m.kind == "pinyin" && SignLookup.tone_of(m.reading) == tone } : all
          return nil if kept.empty?

          page = limit ? kept.drop(offset).first(limit) : kept.drop(offset)
          payload = Char.reading_json_payload(input, page).merge(
            "kind" => "han-reading", "total" => kept.size, "offset" => offset, "limit" => limit,
            "tone" => tone, "tones" => tones, "order" => order.any? ? "attestation" : "codepoint",
            "kinds" => kept.map(&:kind).tally, "searched" => READINGS_SEARCHED,
            "shown_only" => READINGS_SHOWN_ONLY
          )
          Group.new(lens: "han-reading", as: "han-reading", label: "Han reading", count: kept.size,
                    summary: "#{kept.size} Han character#{'s' unless kept.size == 1} read #{input}",
                    payload: payload, result: { matches: page, all: kept })
        end

        # The order a long list is read in: the characters the library's
        # texts carry most first (the precompiled char postings, one
        # grouped read), the rest in code-point order. {} when the
        # postings are not built — the list then stays in code-point order.
        def self.attestation(fulltext, glyphs)
          table = Nabu::Store::Indexer::CHAR_POSTINGS_TABLE
          return {} if glyphs.empty? || !fulltext&.table_exists?(table)

          fulltext[table].where(char: glyphs).group(:char)
                         .select_map([:char, Sequel.function(:sum, :docs).as(:docs)]).to_h
        end
      end

      # The glyph itself: the universal card from the Unicode data when it
      # is held, else the reduced card (code point and script). Asked only
      # by its qualifier — every glyph has an identity, so "any" would
      # always answer with it.
      module IdentityLens
        def self.serves?(qualifier) = qualifier == "identity"

        def self.answer(input, sources, **)
          return nil unless input.each_char.one?

          universal = sources.ucd && Char.universal(input, sources.ucd)
          if universal
            summary = "#{universal.codepoint} #{universal.name}"
            payload = Char.universal_json_payload(input, universal)
          else
            reduced = Char.reduced(input)
            summary = [reduced.codepoint, reduced.script].compact.join(" ")
            payload = Char.reduced_json_payload(input, reduced)
          end
          Group.new(lens: "identity", as: "identity", label: "identity", count: 1, summary: summary,
                    payload: payload.merge("kind" => "identity"), result: universal || Char.reduced(input))
        end
      end

      # == The lenses, in order — THE REGISTRATION POINT ==
      #
      # "any" asks every lens here that serves it, in this order, and every
      # one that answers becomes a group. A new lens (a card for another
      # writing system) is a module in its own file answering .serves? and
      # .answer as above, required at the top of this file and named on ONE
      # line below. The command line renders a lens it does not know from
      # the lens's own .text_lines(group) when the lens defines it.
      LENSES = [
        CuneiformLens,
        HieroglyphLens,
        HanCharacterLens,
        HanReadingLens,
        IdentityLens,
        UnicodeLens,
        HanIndexLens,
        SignNumberLens,
        SignListLens,
        *SignSearchLens::LENSES
      ].freeze

      def self.lenses = LENSES
    end
  end
end
