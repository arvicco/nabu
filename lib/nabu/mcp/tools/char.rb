# frozen_string_literal: true

# Nabu::MCP::Tools — the nabu_char tool. A partial of
# lib/nabu/mcp/tools.rb, the registry that loads it.
require_relative "../../query/sign_lookup"

module Nabu
  module MCP
    class Tools
      CHAR_DESCRIPTION =
        "The sign/character desk card: ONE glyph or sign identity in, the full held " \
        "identity out — the same cards `nabu char --json` prints. Dispatch by input: a " \
        "CUNEIFORM glyph (𒊬, compounds included) or sign name/value/list number (SAR · szesz " \
        "· idx — trailing x reads as ₓ · MZL535 · bare 852 across every held list) serves the " \
        "Oracc Sign List card: name, @aka, MZL/LAK/ABZL/HZL/ŠL concordances, values by " \
        "language, CDLI meaning glosses, Wiktionary senses, variant forms, corpus counts; an " \
        "ambiguous value lists ALL candidate signs, never one silently. An EGYPTIAN HIEROGLYPH " \
        "(𓅃) or Gardiner-style code (G5, N35) serves the Unikemet card: catalog code, " \
        "description, function, phonetic value, JSesh/Hieroglyphica/IFAO concordances, aes " \
        "attestation — plus, when held, JSesh's sign descriptions (MdC values, variant and " \
        "part relations, tags, notes; a JSesh code Unicode never encoded still answers). " \
        "ONE HAN CHARACTER (水) serves the Han card (kind: \"han\"): radical, strokes, " \
        "decomposition, variants, readings (Mandarin/Korean/Vietnamese/Japanese), meanings, " \
        "Old and Middle Chinese, the dictionaries that hold it (held_shelves) and its counts " \
        "in the library. A HAN READING (qi · qì · qi4 · ひと · TAI) serves every character " \
        "read so (kind: \"han-reading\"): matches paged by limit/offset, the most attested " \
        "first, `tones` counted and `tone` as a filter. An input may mean several things — " \
        "qi is a cuneiform value of KIN AND a Mandarin reading: with `as` any (default) EVERY " \
        "lens that answers is served, the first lens's record at top level and all of them " \
        "under `groups` (lens, label, count, summary, answer); `as` narrows to one lens. " \
        "ANY OTHER ENCODED CHARACTER (𐤀 · ა · ᚠ · 𐎠), a code point (U+10900) or a whole " \
        "Unicode name (PHOENICIAN LETTER ALF) serves the Unicode card from the character " \
        "database (kind: \"unicode\", the card under `unicode`): identity (name, category, " \
        "script, other scripts that use it, block, the Unicode version that encoded it, formal " \
        "aliases, numeric value, decomposition), the code charts' aliases, notes and " \
        "cross-references, related signs (case pairs, the same letter's other encoded forms), " \
        "direction where right to left, and attestation (held passages carrying it, by " \
        "language); where held, `translingual` (English Wiktionary's Translingual entry for " \
        "the sign: definition, the letter's names, values and descent) and `texts` (held texts " \
        "about the script — In Lebor Ogaim for ogham, the Old English, Norwegian and Icelandic Rune Poems " \
        "(each link's `stanza` and `translation` where held) at the rune's " \
        "stanza). A word of a Unicode name (fehu) or words several signs share (`matches`, " \
        "`total`) answer under `as` unicode-name, and also when no other lens answers. " \
        "SIGNS ARE ALSO SEARCHED (kind: \"sign-search\", one counted list grouped by script under " \
        "`scripts`, each with `count` and its `hits` — sign, glyph, field, text — paged by limit/offset, " \
        "`as` naming the lens that opens each sign's card): `as` component — every Han character, " \
        "cuneiform compound or hieroglyph containing ALL the components given (氵青 · AN · ŠEŠ KI · N35); " \
        "`as` sense — every cuneiform sign, hieroglyph and Han character one of whose glosses carries the " \
        "words (water); `as` cantonese · korean · vietnamese · middle-chinese · old-chinese — every Han " \
        "character read so (seoi2 · 수 · thuỷ · syijX · *s.turʔ). Under `as` any these searches answer " \
        "only when no other lens did. " \
        "The Unicode card's `name_fields` are what the sign's Unicode name states (Linear B " \
        "Bennett number and value, letter names, rune names, Old Turkic vowel class, Laroche " \
        "numbers and logogram names), each with its `source`. Its `sign_lists` give what the held " \
        "sign lists say of the sign (SigLA for Linear A — the Linear B counterpart resolved, the " \
        "count in SigLA's corpus; the Raetic and Lepontic character pages for Old Italic letters): " \
        "per list its `number`, `name`, `value`, `fields`, `attestations` and `source`; a list number " \
        "no Unicode character encodes (A1000) answers kind \"sign-list\". The Han card's `unihan_keys` give " \
        "its dictionary positions (Kangxi, Hanyu Da Zidian, Morohashi, Guangyun, Karlgren GSR), " \
        "structure keys (phonetic series, Cangjie, four-corner) and Cantonese readings; a " \
        "dictionary's name and number (Morohashi 14913, GSR 535a, Cangjie YITD; `as` han-index) " \
        "opens the one character's Han card (with `key`) or lists those sharing it (kind: " \
        "\"han-index\", `matches`, `total`). " \
        "Any other input that is no held sign answers a miss: card null, " \
        "`note` (\"No sign is held under …\"), `nearest` (the sign names nearest a mistyped " \
        "one, [] when none) and `takes` (what the tool takes). Absent data is null/[], never " \
        "a placeholder. Every card names its reference spine — `source`, `license_class`, " \
        "`license` (OSL CC0, Unikemet and the character database the Unicode License, the " \
        "Han dictionaries' own) — and `attribution` lists every contributing dataset; " \
        "PRESERVE them when quoting."

      # One Han character, by the Unicode script property: the only input
      # the Han lane takes.
      HAN_CHARACTER = /\A\p{Han}\z/

      # What the tool takes, said on a miss (the command line's own words).
      CHAR_TAKES = Query::SignCard::TAKES

      # The unicode-name qualifier as the sign screen labels it, named by a
      # miss on a single Latin letter (the screen shows the tool's words).
      CHAR_UNICODE_CHOICE = "\"Unicode code point or name\""

      # The default page of a Han reading list (a reading many characters
      # share), and the largest page a caller may ask for.
      CHAR_READING_PAGE = 60
      CHAR_READING_MAX = 500

      # The qualifiers as the tool explains them: every word but "any".
      CHAR_LENSES = Query::SignLookup::QUALIFIERS.except("any").map { |word, text| "#{word}: #{text}" }.join(". ")

      CHAR_SCHEMA = {
        type: "object",
        properties: {
          query: { type: "string",
                   description: "A glyph (𒊬 · 𓅃 · 水), a sign name or spelled value (SAR · " \
                                "szesz · idx), a sign-list number (MZL535 · 852), a " \
                                "Gardiner-style code (G5), a Han reading (qi · qì · qi4 · ひと · TAI), a " \
                                "code point (U+10900) or a Unicode name (PHOENICIAN LETTER ALF · fehu)." },
          as: { type: "string", enum: Query::SignLookup::QUALIFIERS.keys,
                description: "Which lens the query is read in. any (default): every lens that " \
                             "answers, grouped and counted — the first lens's record at top level, " \
                             "all of them under `groups`. #{CHAR_LENSES}." },
          limit: { type: "integer", minimum: 1, maximum: CHAR_READING_MAX,
                   description: "Han reading lists and sign searches: characters (per script) per page " \
                                "(default #{CHAR_READING_PAGE})." },
          offset: { type: "integer", minimum: 0,
                    description: "Han reading lists and sign searches: characters (per script) to skip." },
          tone: { type: "integer", minimum: 1, maximum: 5,
                  description: "Han reading lists: keep the pinyin readings of one tone (5 = neutral); " \
                               "a trailing tone digit on the query (qi4) says the same." },
          descent: { type: "boolean",
                     description: "A letter's descent across scripts instead of its card (kind " \
                                  "\"letter-descent\"): `up`, the chain to the earliest letter the held " \
                                  "English Wiktionary character entries name (Translingual and every held " \
                                  "language section); `down`, the letters derived from it with their depth; " \
                                  "each step with its relation, `uncertain` where the entry hedges, and " \
                                  "`sources` (the shelf, the entry, its urn, read from its descendants list " \
                                  "or its etymology's wording); `attribution`, every shelf cited; `descent`, " \
                                  "the same as a drawable tree; " \
                                  "`limits`: a step is what the cited entry says, not a ruling." }
        },
        required: ["query"]
      }.freeze

      private

      # nabu_signs (P53-2): the sign desk — Query::Signs unchanged under the
      # MCP shape, serving the SAME frozen JSON contract as the CLI's --json
      # (one serializer, Query::Signs.json_payload). Degradation split: an
      # absent sign list / absent corpus is a corpus STATE (note — the owner
      # syncs osl, not the caller); urn-XOR-text and a bad dialect are
      # caller-fixable (InvalidArguments, SEP-1303). Urn mode passes the
      # restricted-exclusion gate; raw text touches no catalog.
      # The sign/character card: the `nabu char --json` cards served
      # verbatim — SignCard for cuneiform, HieroCard for hieroglyphs,
      # Query::Char for one Han character (the command line's own card
      # code). Everything else takes the name lane (OSL name/value first,
      # then a Gardiner-style code), whose miss is said plainly with the
      # nearest sign names: a single non-Han letter (v, a, λ) is a name
      # like any other, never a Han question.
      #
      # Since the qualifiers: every lens is asked through Query::SignLookup
      # (the command line's own dispatch); with `as` any, every lens that
      # answers is served, grouped. Only when no lens answers does the
      # lane dispatch below say what is missing (a module not held, the
      # plain miss).
      def char_card(args)
        query = string_arg(args, "query") or
          raise InvalidArguments, "nabu_char needs a query (a glyph, sign name/value, " \
                                  "list number, or Gardiner-style code)"
        input = Nabu::Normalize.nfc(query.strip)
        return char_letter_descent(input) if args["descent"] == true

        answer = sign_lookup.run(input, as: char_qualifier_arg(args), **char_page_args(args))
        unless answer.groups.empty?
          return json(Query::SignLookup.json_payload(answer, wrap: method(:char_group_record)))
        end
        return char_lane_payload(input) if answer.qualifier == "any"

        char_narrowed_miss(input, answer.qualifier)
      end

      def char_qualifier_arg(args)
        Query::SignLookup.qualifier(string_arg(args, "as"))
      rescue Query::SignLookup::Error => e
        raise InvalidArguments, e.message
      end

      def char_page_args(args)
        limit = int_arg(args, "limit") || CHAR_READING_PAGE
        offset = int_arg(args, "offset") || 0
        tone = int_arg(args, "tone")
        raise InvalidArguments, "limit must be 1–#{CHAR_READING_MAX}" unless limit.between?(1, CHAR_READING_MAX)
        raise InvalidArguments, "offset must be 0 or more" if offset.negative?
        raise InvalidArguments, "tone must be 1–5 (5 = the neutral tone)" if tone && !tone.between?(1, 5)

        { limit: limit, offset: offset, tone: tone }
      end

      def sign_lookup
        Query::SignLookup.new(Query::SignLookup::Sources.new(
                                sign_list: resolve_sign_list, readings: resolve_readings,
                                fulltext: resolve(@fulltext), catalog: resolve(@catalog),
                                hieroglyphs: -> { resolve_hieroglyphs }, jsesh: -> { resolve_jsesh_signs },
                                ucd: -> { resolve_ucd }
                              ))
      end

      # One group's record as the tool serves it: the lens's own payload
      # under the licence envelope of the data that answered.
      def char_group_record(group)
        case group.lens
        when "cuneiform" then sign_card_record(group.result)
        when "hieroglyph" then hiero_card_record(group.result)
        when "han" then han_envelope(group.payload, Array(group.result[:card]&.held_shelves))
        when "han-reading"
          shelves = group.result[:matches].map { |m| m.kind == "pinyin" ? "unihan" : "kanjidic2" }.uniq
          han_envelope(group.payload, shelves.empty? ? ["unihan"] : shelves)
        when "unicode" then char_envelope(group.payload, "ucd", extra: translingual_attribution(group.payload))
        when *Query::SignSearchLens.ids then sign_search_record(group.payload)
        else group.payload
        end
      end

      # A sign search (component, sense, a Han reading by language): the
      # list as the lookup made it, with every dataset that answered named
      # under `attribution` and the first as the spine.
      def sign_search_record(payload)
        envelopes = Array(payload["sources"]).filter_map do |row|
          envelope = if row["kind"] == "module"
                       reference_strings(row["slug"])
                     else
                       dictionary_shelf_envelope(row["slug"])
                     end
          envelope&.merge("role" => row["kind"] == "module" ? "sign list" : "dictionary")
        end
        attribution = envelopes.uniq { |row| row["source"] }
        spine = attribution.first or return payload

        payload.merge("source" => spine["source"], "license_class" => spine["license_class"],
                      "license" => spine["license"], "attribution" => attribution)
      end

      # A narrowed lookup no lens answered: the data the lens needs is
      # named when it is not held; otherwise the plain miss, saying which
      # lens was asked.
      def char_narrowed_miss(input, qualifier)
        case qualifier
        when "cuneiform-value", "sign-name"
          return note(NO_SIGN_LIST_NOTE) unless resolve_sign_list
        when "hieroglyph"
          return note(NO_UNIKEMET_NOTE) unless resolve_hieroglyphs
        when "unicode-name"
          return note(NO_UCD_NOTE) unless resolve_ucd

          return json(sign_miss_payload(input).merge("as" => qualifier))
        when "han", "han-reading"
          catalog = resolve(@catalog)
          unless catalog&.table_exists?(:dictionary_entries) &&
                 Query::Char.new(catalog: catalog).held_cjk_sources.any?
            return note(HAN_SHELF_NOTE)
          end
        end
        json(sign_miss_payload(input).merge("as" => qualifier))
      end

      # The lane dispatch of the miss: what is not held, or the plain miss.
      def char_lane_payload(input)
        case Nabu::CharDispatch.lane(input)
        when :cuneiform then cuneiform_char_payload(input)
        when :hieroglyphic then hieroglyphic_char_payload(input)
        else input.match?(HAN_CHARACTER) ? han_char_payload(input) : name_char_payload(input)
        end
      end

      # -- the nabu_char lanes --------------------------------------------------

      def resolve_readings
        slot = resolve(@readings)
        slot == :auto ? Nabu::CdliSignReadings.load_default : slot
      end

      def resolve_hieroglyphs
        slot = resolve(@hieroglyphs)
        slot == :auto ? Nabu::Hieroglyphs.load_default : slot
      end

      def cuneiform_char_payload(input)
        list = resolve_sign_list or return note(NO_SIGN_LIST_NOTE)
        sign_card_json(sign_card_query(list).run(input))
      end

      def resolve_jsesh_signs
        slot = resolve(@jsesh_signs)
        slot == :auto ? Nabu::JseshSigns.load_default : slot
      end

      def hieroglyphic_char_payload(input)
        signs = resolve_hieroglyphs or return note(NO_UNIKEMET_NOTE)
        hiero_card_json(hiero_card_query(signs).run(input))
      end

      def hiero_card_query(signs)
        Query::HieroCard.new(hieroglyphs: signs, catalog: resolve(@catalog), jsesh: resolve_jsesh_signs)
      end

      # The Egyptian card under the reference envelope; a card whose JSesh
      # panel joined also attributes the jsesh-signs dataset.
      def hiero_card_json(result)
        json(hiero_card_record(result))
      end

      def hiero_card_record(result)
        extra = []
        if result.card&.jsesh_sign && (jsesh = reference_strings(Nabu::JseshSigns::SLUG))
          extra << jsesh.merge("role" => "sign descriptions")
        end
        char_envelope(Query::HieroCard.json_payload(result), "unikemet", extra: extra)
      end

      def name_char_payload(input)
        if (list = resolve_sign_list)
          result = sign_card_query(list).run(input)
          return sign_card_json(result) if result.card || result.candidates.any?
        end
        signs = resolve_hieroglyphs
        if signs && Query::HieroCard.code?(input, hieroglyphs: signs, jsesh: resolve_jsesh_signs)
          hiero = hiero_card_query(signs).run(input)
          return hiero_card_json(hiero) if hiero.card
        end
        # No lens answered under "any": a word of a Unicode name (fehu) or
        # words several signs share are the unicode-name lens's, asked last.
        unless Query::UnicodeLens.latin_start?(input)
          named = sign_lookup.run(input, as: "unicode-name")
          return json(Query::SignLookup.json_payload(named, wrap: method(:char_group_record))) if named.groups.any?
        end
        return note(NO_SIGN_LIST_NOTE) if resolve_sign_list.nil? && resolve_hieroglyphs.nil? && resolve_ucd.nil?

        json(char_envelope(sign_miss_payload(input), resolve_sign_list ? "osl" : "unikemet"))
      end

      # The miss: the empty sign-card payload (its keys unchanged —
      # candidates stays the ambiguity list) plus the plain note, the sign
      # names nearest a mistyped one, and what the tool takes. Where the
      # sign list has none near, the nearest Unicode names
      # ("PHOENICIAN LETTER ALEF").
      def sign_miss_payload(input)
        list = resolve_sign_list
        nearest = list ? sign_card_query(list).nearest(input) : []
        miss = Query::SignCard.miss_payload(input, nearest: nearest)
        if Query::UnicodeLens.latin_start?(input) && resolve_ucd
          return miss.merge("hint" => Query::UnicodeLens.latin_hint(input, choice: CHAR_UNICODE_CHOICE))
        end
        return miss unless nearest.empty? && (ucd = resolve_ucd)

        rows = Query::UnicodeCard.new(ucd: ucd).run(input).nearest
        miss.merge("nearest" => Query::UnicodeCard.nearest_records(rows))
      end

      def resolve_ucd
        slot = resolve(@ucd)
        slot == :auto ? Nabu::Ucd.load_default : slot
      end

      # `descent`: a letter's descent across scripts — the record `nabu
      # char --descent --json` prints (Query::LetterDescent), which carries
      # its own source and licence.
      def char_letter_descent(input)
        catalog = resolve(@catalog)
        return note("No catalogue is open: the letter-descent index lives in it.") unless catalog

        json(Query::LetterDescent.new(catalog: catalog, ucd: resolve_ucd).run(input))
      end

      # The Han card: the very payload `nabu char 水 --json` prints, plus
      # (additive) kind "han" and the reference envelope — the Unihan
      # spine's licence top-level, every held dictionary that answered in
      # `attribution`.
      def han_char_payload(input)
        catalog = resolve(@catalog)
        return note(HAN_SHELF_NOTE) unless catalog&.table_exists?(:dictionary_entries)

        query = Query::Char.new(catalog: catalog, fulltext: resolve(@fulltext))
        return note(HAN_SHELF_NOTE) if query.held_cjk_sources.empty?

        card = query.run(input)
        payload = { "kind" => "han" }.merge(Query::Char.json_payload(input, card))
        json(han_envelope(payload, Array(card&.held_shelves)))
      end

      def han_envelope(payload, shelves)
        attribution = shelves.filter_map do |slug|
          shelf = dictionary_shelf_envelope(slug) or next
          shelf.merge("role" => "dictionary")
        end
        attribution = attribution.uniq { |row| row["source"] }
        spine = attribution.find { |row| row["source"] == "unihan" } || attribution.first
        return payload unless spine

        payload.merge("source" => spine["source"], "license_class" => spine["license_class"],
                      "license" => spine["license"], "attribution" => attribution)
      end

      # The cuneiform card under the reference envelope; a card whose
      # Wiktionary senses joined also attributes that shelf.
      def sign_card_json(result)
        json(sign_card_record(result))
      end

      def sign_card_record(result)
        extra = []
        if result.card && !result.card.senses.empty?
          shelf = dictionary_shelf_envelope(Query::SignCard::WIKTIONARY_SLUG)
          extra << shelf.merge("role" => "senses") if shelf
        end
        char_envelope(Query::SignCard.json_payload(result), "osl", extra: extra)
      end

      # The reference envelope on a frozen char contract (string keys, the
      # contract's own style): the answering spine's source/license_class/
      # license top-level — additive keys only — and `attribution`, every
      # contributing dataset (the spine first).
      def char_envelope(payload, slug, extra: [])
        spine = reference_strings(slug) or return payload
        payload.merge("source" => spine["source"], "license_class" => spine["license_class"],
                      "license" => spine["license"],
                      "attribution" => [spine.merge("role" => CHAR_SPINE_ROLES.fetch(slug))] + extra)
      end

      # Envelope.reference with the string keys the frozen sign contracts use.
      # Split note: also read by nabu_signs (tools/signs.rb); kept with its primary user.
      def reference_strings(slug)
        Envelope.reference(slug)&.transform_keys(&:to_s)
      end

      # A catalog dictionary shelf's source envelope (slug, class, verbatim
      # license string), or nil when the shelf is not held.
      def dictionary_shelf_envelope(dictionary_slug)
        catalog = resolve(@catalog)
        return nil unless catalog&.table_exists?(:dictionaries)

        row = catalog[:dictionaries].join(:sources, id: Sequel[:dictionaries][:source_id])
                                    .where(Sequel[:dictionaries][:slug] => dictionary_slug)
                                    .select(Sequel[:sources][:slug], Sequel[:sources][:license_class],
                                            Sequel[:sources][:license]).first
        row && { "source" => row[:slug], "license_class" => row[:license_class], "license" => row[:license] }
      end

      # The Translingual shelf among a Unicode card's sources, when its
      # entry is on the card.
      def translingual_attribution(payload)
        return [] if Array(payload.dig("unicode", "translingual")).empty?

        shelf = dictionary_shelf_envelope(Query::SignNotes::SHELF) or return []
        [shelf.merge("role" => "letter names, values and descent")]
      end

      def sign_card_query(list)
        Query::SignCard.new(sign_list: list, readings: resolve_readings,
                            fulltext: resolve(@fulltext), catalog: resolve(@catalog))
      end
    end
  end
end
