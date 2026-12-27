# frozen_string_literal: true

require_relative "../normalize"
require_relative "../store/han_keys"

module Nabu
  module Query
    # The Han dictionary keys on the card and as ways in: where a character
    # stands in the great printed dictionaries (Kangxi zidian, Hanyu Da
    # Zidian, Morohashi, the Song-edition Guangyun, Karlgren's Grammata
    # Serica Recensa), its structure keys (Casey's phonetic series, Cangjie,
    # the four-corner code) and its Cantonese readings — all from the held
    # Unihan members, precompiled into han_keys (Store::HanKeys). One
    # indexed read per card; an absent or empty table is an absent block.
    #
    # The ways in: a dictionary's name and a number, "Morohashi 14913",
    # "GSR 535a", "Kangxi 531.150", "Guangyun 353.14", "HDZ 21237.070",
    # "phonetic 456", "Cangjie YITD", "four-corner 0090.4". One character
    # answers with its card; several (a Karlgren series, a Cangjie code
    # shared, a Kangxi page) answer as a counted list. A bare number is
    # never read this way — it stays a sign-list number.
    module HanKeys
      TABLE = Store::HanKeys::TABLE

      # One key as the card shows it: the Unihan +field+, its +label+ in
      # words, its +kind+ (dictionary position, structure key, reading) and
      # the +values+ as Unihan writes them.
      Key = Data.define(:field, :label, :kind, :values)
      # One character a key names.
      Match = Data.define(:glyph, :codepoint, :value)
      Result = Data.define(:input, :field, :label, :key, :matches, :total)

      POSITION = "dictionary position"
      STRUCTURE = "structure key"
      READING = "reading"

      # field → [label, kind, the words that name it on input]. The card
      # shows the fields in this order. The Cantonese readings are shown
      # but are not a way in here (the reading search takes readings).
      FIELDS = {
        "kKangXi" => ["Kangxi zidian (page.position)", POSITION, %w[kangxi kx]],
        "kHanYu" => ["Hanyu Da Zidian (volume and page.position)", POSITION,
                     ["hanyu da zidian", "hanyu dazidian", "hdz"]],
        "kMorohashi" => ["Morohashi, Dai Kan-Wa jiten", POSITION, ["morohashi", "dai kanwa", "dkw"]],
        "kSBGY" => ["Guangyun, Song edition (page.position)", POSITION, %w[guangyun sbgy]],
        "kGSR" => ["Karlgren, Grammata Serica Recensa", POSITION, ["gsr", "karlgren", "grammata serica"]],
        "kPhonetic" => ["phonetic series (Casey)", STRUCTURE, %w[phonetic casey]],
        "kCangjie" => ["Cangjie code", STRUCTURE, %w[cangjie]],
        "kFourCornerCode" => ["four-corner code", STRUCTURE, ["four-corner", "four corner", "4c"]],
        "kCantonese" => ["Cantonese (Jyutping)", READING, []]
      }.freeze

      # The sign lookup's qualifiers this module adds (merged into
      # SignLookup::QUALIFIERS): every key at once, or one dictionary, which
      # then takes the bare number ("576a" as karlgren).
      QUALIFIERS = {
        "han-index" => "a Han dictionary's name and number or code (Morohashi 14913, GSR 535a, " \
                       "Kangxi 531.150, Guangyun 353.14, HDZ 21237.070, phonetic 456, Cangjie YITD, " \
                       "four-corner 0090.4)",
        "karlgren" => "a number of Karlgren's Grammata Serica Recensa (576a; a bare series 576 lists it)",
        "morohashi" => "a number of Morohashi's Dai Kan-Wa jiten (6053)",
        "kangxi" => "a Kangxi zidian page.position (727.020; a bare page lists it)",
        "guangyun" => "a page.position of the Song-edition Guangyun (353.14)",
        "hanyu-da-zidian" => "a Hanyu Da Zidian volume-page.position (21237.070)",
        "phonetic-series" => "a phonetic series number (Casey) (456)",
        "cangjie" => "a Cangjie code (YITD)",
        "four-corner" => "a four-corner code (0090.4)"
      }.freeze
      QUALIFIER_ALIASES = { "gsr" => "karlgren", "dkw" => "morohashi", "sbgy" => "guangyun",
                            "hdz" => "hanyu-da-zidian", "casey" => "phonetic-series" }.freeze
      # A one-dictionary qualifier → its Unihan field.
      QUALIFIER_FIELDS = {
        "karlgren" => "kGSR", "morohashi" => "kMorohashi", "kangxi" => "kKangXi", "guangyun" => "kSBGY",
        "hanyu-da-zidian" => "kHanYu", "phonetic-series" => "kPhonetic", "cangjie" => "kCangjie",
        "four-corner" => "kFourCornerCode"
      }.freeze

      # const: display cap on a list a key answers with (a Kangxi page,
      # a phonetic series); a capped list says its full count.
      MATCH_CAP = 60

      # The input shapes: a naming word, then the number or code.
      VALUE = {
        "kKangXi" => /\A\d{1,4}(?:\.\d{2,3})?\z/,
        "kHanYu" => /\A\d{5}(?:\.\d{2,3})?\z/,
        "kMorohashi" => /\A(?:0*\d{1,5}'*|H\d{1,3})\z/i,
        "kSBGY" => /\A\d{1,4}(?:\.\d{1,2})?\z/,
        "kGSR" => /\A\d{1,4}[a-z]?'*\z/i,
        "kPhonetic" => /\A\d{1,4}[A-Z]?\z/i,
        "kCangjie" => /\A[A-Z]{1,5}\z/i,
        "kFourCornerCode" => /\A\d{4}(?:\.?\d)?\z/
      }.freeze

      module_function

      def table?(catalog) = catalog&.table_exists?(TABLE) && !catalog[TABLE].empty?

      # The card's keys for one glyph, in FIELDS order; [] when the table
      # is absent or holds nothing for it.
      def card_keys(catalog, glyph)
        return [] unless catalog&.table_exists?(TABLE)

        rows = catalog[TABLE].where(codepoint: glyph.to_s.each_char.first.ord).select_map(%i[field value])
        by_field = rows.group_by(&:first)
        FIELDS.filter_map do |field, (label, kind, _words)|
          values = by_field[field] or next
          Key.new(field: field, label: label, kind: kind, values: values.map(&:last))
        end
      end

      # The input read as "<dictionary> <number>": [field, typed value], or
      # nil when it names no dictionary or the value is not shaped like one.
      # Under a one-dictionary +qualifier+ the bare number is enough.
      def parse(input, qualifier: nil)
        text = Nabu::Normalize.nfc(input.to_s.strip)
        if (field = QUALIFIER_FIELDS[qualifier]) && VALUE[field].match?(text)
          return [field, text]
        end

        FIELDS.each do |field, (_label, _kind, words)|
          words.sort_by { |word| -word.size }.each do |word|
            next unless text.downcase.start_with?(word)

            rest = text[word.size..].to_s.sub(/\A\s*[:\s]?\s*/, "")
            return [field, rest] if VALUE[field]&.match?(rest)
          end
        end
        nil
      end

      def key?(input, qualifier: nil) = !parse(input, qualifier: qualifier).nil?

      # Every character the key names, with the full count.
      def lookup(catalog, input, qualifier: nil)
        field, typed = parse(input, qualifier: qualifier)
        return nil unless field && table?(catalog)

        rows = matching(catalog, field, typed)
        matches = rows.map do |(codepoint, value)|
          Match.new(glyph: Nabu::Normalize.nfc([codepoint].pack("U")), codepoint: format("U+%04X", codepoint),
                    value: value)
        end
        Result.new(input: input, field: field, label: FIELDS.fetch(field).first, key: typed,
                   matches: matches.first(MATCH_CAP), total: matches.size)
      end

      # The rows a typed value names: the exact key, or (a short form) every
      # key it opens — a GSR series number takes its members, a Kangxi or
      # Guangyun page its positions, a four-digit corner code its fifth
      # digits, a position without the trailing digit both of its forms.
      def matching(catalog, field, typed)
        rows = catalog[TABLE].where(field: field)
        exact = Store::HanKeys.fold(field, normalized(field, typed))
        found = rows.where(key: exact).order(:codepoint).select_map(%i[codepoint value])
        return found unless found.empty? || (field == "kFourCornerCode" && !exact.include?("."))

        prefix = prefix_of(field, exact) or return []
        rows.where(Sequel.like(:key, "#{prefix}%")).order(:codepoint).select_map(%i[codepoint value key])
            .select { |(_cp, _value, key)| opens?(field, prefix, key) }.map { |row| row.first(2) }
      end

      # What the reader typed, in the shape Unihan writes: a five-digit
      # corner code takes its dot back.
      def normalized(field, typed)
        return typed.sub(/\A(\d{4})(\d)\z/, '\1.\2') if field == "kFourCornerCode"

        typed
      end

      def prefix_of(field, key)
        case field
        when "kGSR" then key if key.match?(/\A\d+\z/)
        when "kKangXi", "kSBGY", "kHanYu" then key.include?(".") ? key : "#{key}."
        when "kFourCornerCode" then key.include?(".") ? nil : key
        end
      end

      def opens?(field, prefix, key)
        case field
        when "kGSR" then key.match?(/\A#{Regexp.escape(prefix)}[a-z]/)
        when "kFourCornerCode" then key == prefix || key.start_with?("#{prefix}.")
        else key.start_with?(prefix)
        end
      end

      # The command line's lines for the card block.
      def text_lines(keys)
        return [] if keys.empty?

        width = keys.map { |key| key.label.size }.max
        ["", "dictionary keys (Unihan):"] +
          keys.map { |key| "  #{key.label.ljust(width)}  #{key.values.join(' · ')}" }
      end

      def json_record(result)
        { "kind" => "han-index", "input" => result.input, "field" => result.field, "label" => result.label,
          "key" => result.key, "total" => result.total,
          "matches" => result.matches.map { |match| match.to_h.transform_keys(&:to_s) } }
      end
    end
  end
end
