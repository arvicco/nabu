# frozen_string_literal: true

# Nabu::MCP::Tools — the nabu_char tool. A partial of
# lib/nabu/mcp/tools.rb, the registry that loads it.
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
        "in the library. Any other input that is no held sign answers a miss: card null, " \
        "`note` (\"No sign is held under …\"), `nearest` (the sign names nearest a mistyped " \
        "one, [] when none) and `takes` (what the tool takes). Absent data is null/[], never " \
        "a placeholder. Every card names its reference spine — `source`, `license_class`, " \
        "`license` (OSL CC0, Unikemet Unicode License, the Han dictionaries' own) — and " \
        "`attribution` lists every contributing dataset; PRESERVE them when quoting."

      # One Han character, by the Unicode script property: the only input
      # the Han lane takes.
      HAN_CHARACTER = /\A\p{Han}\z/

      # What the tool takes, said on a miss.
      CHAR_TAKES = "Give one hieroglyph (𓅃), one cuneiform sign (𒀭), one Han character (水), " \
                   "a sign name or reading (AN, szesz) or a catalogue code (S34, G5, MZL10)."

      CHAR_SCHEMA = {
        type: "object",
        properties: {
          query: { type: "string",
                   description: "A glyph (𒊬 · 𓅃 · 水), a sign name or spelled value (SAR · " \
                                "szesz · idx), a sign-list number (MZL535 · 852), or a " \
                                "Gardiner-style code (G5)." }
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
      def char_card(args)
        query = string_arg(args, "query") or
          raise InvalidArguments, "nabu_char needs a query (a glyph, sign name/value, " \
                                  "list number, or Gardiner-style code)"
        input = Nabu::Normalize.nfc(query.strip)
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
        extra = []
        if result.card&.jsesh_sign && (jsesh = reference_strings(Nabu::JseshSigns::SLUG))
          extra << jsesh.merge("role" => "sign descriptions")
        end
        json(char_envelope(Query::HieroCard.json_payload(result), "unikemet", extra: extra))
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
        return note(NO_SIGN_LIST_NOTE) if resolve_sign_list.nil? && resolve_hieroglyphs.nil?

        json(char_envelope(sign_miss_payload(input), resolve_sign_list ? "osl" : "unikemet"))
      end

      # The miss: the empty sign-card payload (its keys unchanged —
      # candidates stays the ambiguity list) plus the plain note, the sign
      # names nearest a mistyped one, and what the tool takes.
      def sign_miss_payload(input)
        empty = Query::SignCard::Result.new(input: input, card: nil, candidates: [])
        list = resolve_sign_list
        nearest = list ? sign_card_query(list).nearest(input) : []
        Query::SignCard.json_payload(empty).merge(
          "note" => format(NO_SIGN_NOTE, input: input),
          "nearest" => nearest.map do |candidate|
            { "name" => candidate.name, "codepoints" => candidate.codepoints || [],
              "glyph" => candidate.glyph, "form_of" => candidate.form_of }
          end,
          "takes" => CHAR_TAKES
        )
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
        extra = []
        if result.card && !result.card.senses.empty?
          shelf = dictionary_shelf_envelope(Query::SignCard::WIKTIONARY_SLUG)
          extra << shelf.merge("role" => "senses") if shelf
        end
        json(char_envelope(Query::SignCard.json_payload(result), "osl", extra: extra))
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

      def sign_card_query(list)
        Query::SignCard.new(sign_list: list, readings: resolve_readings,
                            fulltext: resolve(@fulltext), catalog: resolve(@catalog))
      end
    end
  end
end
