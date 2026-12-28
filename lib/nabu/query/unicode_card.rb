# frozen_string_literal: true

require_relative "../normalize"
require_relative "../ucd"
require_relative "../char_dispatch"
require_relative "../sign_name_grammar"
require_relative "../sign_values"
require_relative "../store/indexer"
require_relative "char"
require_relative "sign_notes"
require_relative "sign_list_facts"

module Nabu
  module Query
    # The generic sign card: what every encoded character gets from the
    # Unicode Character Database (the ucd module, canonical/ucd), so that no
    # writing system answers with a bare code point. Cuneiform, Egyptian
    # hieroglyphs and Han keep their own richer cards; this lens is the card
    # for Phoenician ALF, Georgian AN, runic FEHU, Old Persian A, Ogham
    # BEITH, Linear B A, Glagolitic AZU and everything else Unicode encodes.
    #
    # One lens, three readers: `nabu char` on the command line, the sign
    # tool for assistants and the sign screen of `nabu server` all take
    # #run and .json_payload from here.
    #
    # The card:
    # - +identity+ — Query::Char.universal's record (name, category in
    #   words, script, block, the Unicode version that encoded it, formal
    #   aliases, numeric value, decomposition, the code charts' aliases,
    #   notes and cross-references each resolved to its sign);
    # - +script_extensions+ — the other scripts that use the sign, by name;
    # - +bidi+ — the direction class, said only for the right-to-left and
    #   Arabic-number classes (left to right goes unsaid);
    # - +related+ — case mappings both ways and the same letter's other
    #   encoded forms (Ⴀ ↔ ⴀ, ა ↔ Ა, and across the four Georgian forms);
    # - +attestation+ — how many held passages carry the sign, by language,
    #   from the character postings index (instant: an indexed lookup on
    #   one character). nil when that index is not built. The earliest dated
    #   passage is NOT given: the postings carry no date, and finding it
    #   would mean scanning passages; a per-(source, character) earliest
    #   date column written by the indexer would make it instant.
    # - +translingual+, +texts+ — the library's own notes on the sign
    #   (Query::SignNotes): the Translingual Wiktionary entry (name, value,
    #   descent) and the held texts about its script; [] without a
    #   catalogue.
    # - +sign_lists+ — what the held per-system sign lists say about the
    #   sign (Query::SignListFacts): its number, name and value in each list
    #   that holds it, the list's other facts and its corpus count, each row
    #   naming its list; [] without the sign-list table.
    #
    # Entry points (#run): the glyph; a code point written U+10900 or
    # 0x10900 (a bare number stays a sign-list number); a Unicode name or
    # alias, whole ("PHOENICIAN LETTER ALF") or by its words ("fehu",
    # "georgian an" — several signs answer as a list); a near miss answers
    # the nearest names.
    class UnicodeCard
      Related = Data.define(:relation, :codepoint, :glyph, :name)
      Match = Data.define(:codepoint, :glyph, :name, :script)
      LanguageCount = Data.define(:code, :name, :passages)
      Attestation = Data.define(:passages, :languages)
      Card = Data.define(:identity, :script_extensions, :bidi, :related, :attestation, :translingual, :texts,
                         :name_fields, :sign_lists)
      Result = Data.define(:input, :card, :matches, :total, :nearest)

      SOURCE = "ucd"

      # A code point typed as such: U+10900, u+10900, 0x10900.
      CODEPOINT_INPUT = /\A(?:[Uu]\+|0[xX])(\h{4,6})\z/

      # const: display caps (a list of names, the nearest names, the related
      # signs) — render choices, not census claims; a capped list says its
      # full count.
      MATCH_CAP = 25
      NEAREST_CAP = 5
      RELATED_CAP = 12

      # The bidirectional classes worth a line on the card, in words.
      BIDI_LABELS = {
        "R" => "right to left",
        "AL" => "right to left (Arabic letter)",
        "AN" => "Arabic number (right-to-left context)"
      }.freeze

      def self.codepoint_input?(input) = input.to_s.strip.match?(CODEPOINT_INPUT)

      # +ucd+: the Nabu::Ucd seam. +fulltext+: the search index handle (for
      # attestation; nil = no attestation line). +languages+: anything
      # answering #name(code) (Nabu::Languages), to name the languages.
      # +catalog+: the catalogue handle, for the sign's notes (nil = none).
      def initialize(ucd:, fulltext: nil, languages: nil, catalog: nil)
        @ucd = ucd
        @fulltext = fulltext
        @languages = languages
        @notes = SignNotes.new(catalog: catalog)
        @lists = SignListFacts.new(catalog: catalog, ucd: ucd)
      end

      def run(input)
        text = Nabu::Normalize.nfc(input.to_s.strip)
        if (cp = direct_codepoint(text))
          card = card_for(cp)
          return Result.new(input: text, card: card, matches: [], total: card ? 1 : 0, nearest: [])
        end

        names = @ucd.name_index
        found = names.matching(text)
        return run(format("U+%04X", found.first)).with(input: text) if found.one?

        nearest = found.empty? ? names.nearest(text, limit: NEAREST_CAP) : []
        Result.new(input: text, card: nil, matches: found.first(MATCH_CAP).map { |code| match(code) },
                   total: found.size, nearest: nearest.map { |code| match(code) })
      end

      # The card for one code point, or nil when Unicode assigns it nothing.
      def card_for(codepoint)
        char = @ucd.lookup(codepoint) or return nil
        return nil if char.glyph.nil?

        identity = Query::Char.universal(char.glyph, @ucd) or return nil
        Card.new(
          identity: identity,
          script_extensions: @ucd.script_extensions(codepoint).map { |code| @ucd.script_name(code) },
          bidi: BIDI_LABELS[char.bidi]&.then { |label| { class: char.bidi, label: label } },
          related: related(char),
          attestation: attestation(char.glyph),
          translingual: @notes.translingual(char.glyph),
          texts: @notes.texts(glyph: char.glyph, script_code: identity.script_code),
          name_fields: Nabu::SignNameGrammar.fields(identity.name, aliases: identity.chart_aliases) +
                       Nabu::SignValues.fields(codepoint),
          sign_lists: @lists.for_codepoint(codepoint)
        )
      end

      # The machine shape: kind "unicode", the identity card under
      # "unicode" (the rich systems keep "card"), or the name list
      # ("matches", "total") or the nearest names on a miss.
      def self.json_payload(result)
        payload = { "kind" => "unicode", "input" => result.input, "card" => nil }
        payload["unicode"] = Query::Char.serialize(result.card) if result.card
        unless result.card
          payload["matches"] = Query::Char.serialize(result.matches)
          payload["total"] = result.total
          payload["nearest"] = Query::Char.serialize(result.nearest)
        end
        payload
      end

      # Nearest-name rows in the shape of a sign miss's "nearest" list.
      def self.nearest_records(rows)
        rows.map do |row|
          { "name" => row.name, "codepoints" => [row.codepoint], "glyph" => row.glyph, "form_of" => nil }
        end
      end

      private

      def direct_codepoint(text)
        return Integer(Regexp.last_match(1), 16) if text.match(CODEPOINT_INPUT)
        return text.ord if text.each_char.one?

        @ucd.name_index.exact(text)
      end

      def match(codepoint)
        char = @ucd.lookup(codepoint)
        Match.new(codepoint: format("U+%04X", codepoint), glyph: char&.glyph,
                  name: char&.display_name, script: @ucd.script(codepoint)&.name)
      end

      # Case mappings (own and pointing back) first, then the same letter's
      # other encoded forms; never the sign itself, never twice.
      def related(char)
        rows = []
        add = lambda do |relation, code|
          next if code.nil? || code == char.codepoint || rows.any? { |row| row.codepoint == hex(code) }

          other = @ucd.lookup(code)
          rows << Related.new(relation: relation, codepoint: hex(code), glyph: other&.glyph,
                              name: other&.display_name)
        end
        add.call("uppercase", char.uppercase)
        add.call("lowercase", char.lowercase)
        add.call("titlecase", char.titlecase)
        @ucd.name_index.same_letter(char.codepoint).sort.each do |code|
          other = @ucd.lookup(code)
          relation = if other&.lowercase == char.codepoint then "uppercase"
                     elsif other&.uppercase == char.codepoint then "lowercase"
                     else "same letter"
                     end
          add.call(relation, code)
        end
        rows.first(RELATED_CAP)
      end

      def hex(code) = format("U+%04X", code)

      # The held passages carrying the sign, by language, from the character
      # postings (Store::Indexer); the same folded forms search uses. nil when
      # the index is absent, or was built before it took every non-ASCII
      # character (an honest unknown, never a false zero). ASCII characters
      # are not posted, so they carry no attestation line.
      def attestation(glyph)
        return nil unless glyph.match?(Nabu::Store::Indexer::POSTED)

        table = Nabu::Store::Indexer::CHAR_POSTINGS_TABLE
        return nil unless @fulltext&.table_exists?(table)

        stamp = @fulltext[table].where(source_id: Nabu::Store::Indexer::POSTINGS_CLASS_SOURCE).get(:language)
        counts = @fulltext[table].where(char: Nabu::Normalize.query_forms(glyph))
                                 .exclude(source_id: Nabu::Store::Indexer::POSTINGS_CLASS_SOURCE)
                                 .group(:language)
                                 .select_map([:language, Sequel.function(:sum, :docs).as(:docs)])
        return nil if counts.empty? && stamp.nil?

        rows = counts.sort_by { |(code, docs)| [-docs, code.to_s] }.map do |(code, docs)|
          LanguageCount.new(code: code, name: code && @languages&.name(code), passages: docs)
        end
        Attestation.new(passages: rows.sum(&:passages), languages: rows)
      end
    end

    # The sign lookup's lens over the Unicode card (registered on one line
    # in SignLookup::LENSES). Under "any" it answers a single glyph no
    # richer lens holds (not cuneiform, not a hieroglyph, not Han), a code
    # point (U+10900) and a whole Unicode name or alias; a name several
    # signs share, a word of a name (fehu) and the nearest names are the
    # "unicode-name" qualifier's — the command line and the tool fall back
    # to it when no lens answered, so a sign value like AN is never buried
    # under the hundreds of Unicode names that carry the word.
    module UnicodeLens
      HAN = /\A\p{Han}\z/

      # One Basic Latin letter or digit: what a reader types as the start
      # of a reading or a name, not a sign asked about. "any" leaves it to
      # the other lenses (a miss when none answers); the unicode-name
      # qualifier and the code point (U+0076) still give its card.
      LATIN_START = /\A[A-Za-z0-9]\z/

      def self.id = "unicode"

      def self.latin_start?(input) = input.to_s.match?(LATIN_START)

      # The words a miss on such an input adds: the character's own card,
      # and the +choice+ that gives it (the page's label, the command
      # line's option).
      def self.latin_hint(input, choice:)
        kind = input.match?(/\d/) ? "digit" : "Latin letter"
        "\"#{input}\" is also the #{kind} #{input}: its own Unicode card is given when the input " \
          "is read as #{choice}."
      end

      def self.serves?(qualifier) = %w[any unicode-name identity].include?(qualifier)

      def self.answer(input, sources, qualifier:, **)
        return nil unless shaped?(input, qualifier)

        ucd = sources.ucd or return nil
        return nil unless asked?(input, ucd, qualifier)

        languages = sources.catalog && Nabu::Languages.new(catalog: sources.catalog)
        result = UnicodeCard.new(ucd: ucd, fulltext: sources.fulltext, languages: languages,
                                 catalog: sources.catalog).run(input)
        return nil unless result.card || (result.matches.any? && qualifier != "identity")

        payload = UnicodeCard.json_payload(result)
        if (card = result.card)
          identity = card.identity
          return SignLookup::Group.new(lens: id, as: "unicode-name", label: "Unicode character", count: 1,
                                       summary: "#{identity.glyph} #{identity.codepoint} #{identity.name}",
                                       payload: payload, result: result)
        end
        SignLookup::Group.new(lens: id, as: "unicode-name", label: "Unicode name", count: result.total,
                              summary: "#{result.total} Unicode characters named #{result.input}",
                              payload: payload, result: result)
      end

      # The cheap test before the Unicode data is read: a glyph, a code
      # point, or (outside the unicode-name qualifier) a name of more than
      # one word — so a lookup of a sign value never loads the names.
      def self.shaped?(input, qualifier)
        qualifier == "unicode-name" || input.each_char.one? ||
          UnicodeCard.codepoint_input?(input) || input.include?(" ")
      end

      # Which inputs the lens takes under each qualifier: the glyph under
      # "any" only when no richer lens holds it (under "identity" the
      # identity lens answers a glyph); a code point always; a name under
      # "unicode-name", and under "any"/"identity" only when whole.
      def self.asked?(input, ucd, qualifier)
        return true if UnicodeCard.codepoint_input?(input)

        if input.each_char.one?
          return true if qualifier == "unicode-name"

          qualifier == "any" && !input.match?(HAN) && !latin_start?(input) &&
            !%i[cuneiform hieroglyphic].include?(Nabu::CharDispatch.lane(input))
        else
          qualifier == "unicode-name" || !ucd.name_index.exact(input).nil?
        end
      end

      # The command line's lines for a group (SignLookup's unknown-lens
      # renderer): the card, or the list of names.
      def self.text_lines(group)
        result = group.result
        return list_lines(result) unless result.card

        card = result.card
        identity = card.identity
        lines = ["#{identity.glyph}  #{identity.codepoint}#{"  ·  #{identity.script}" if identity.script}", "",
                 "#{identity.name} — #{identity.category}"]
        lines << "block: #{identity.block}" if identity.block
        lines << "script: #{identity.script} (#{identity.script_code})" if identity.script_code
        lines << "in Unicode since #{identity.age}" if identity.age
        lines << "also used in: #{card.script_extensions.join(' · ')}" if card.script_extensions.any?
        lines << "numeric value: #{identity.numeric}" if identity.numeric
        lines << "direction: #{card.bidi[:label]}" if card.bidi
        identity.aliases.each { |row| lines << "#{row.type} alias: #{row.name}" }
        if (decomp = identity.decomposition)
          parts = decomp.parts.map { |part| "#{part.glyph} (#{part.codepoint}#{" #{part.name}" if part.name})" }
          lines << "#{decomp.kind ? "decomposes (#{decomp.kind})" : 'decomposes'}: #{parts.join(' + ')}"
        end
        related = card.related.map { |row| "#{row.glyph} #{row.codepoint} (#{row.relation})" }
        lines << "related: #{related.join(' · ')}" if related.any?
        lines.concat(name_field_lines(card.name_fields))
        identity.chart_aliases.each { |name| lines << "charts: = #{name}" }
        identity.chart_notes.first(Char::CHART_NOTE_CAP).each { |note| lines << "charts: * #{note}" }
        identity.see_also.first(Char::CHART_SEE_ALSO_CAP).each do |ref|
          lines << "see also: #{"#{ref.glyph} " if ref.glyph}#{ref.codepoint} #{ref.text}".rstrip
        end
        lines.concat(attestation_lines(card.attestation, identity.glyph))
        lines.concat(SignNotes.text_lines(translingual: card.translingual, texts: card.texts))
        lines.concat(SignListFacts.text_lines(card.sign_lists))
      end

      # The fields the sign's name gives (Nabu::SignNameGrammar), each with
      # its source.
      def self.name_field_lines(fields)
        fields.map { |field| "#{field.label}: #{field.value} (#{field.source})" }
      end

      def self.list_lines(result)
        lines = ["#{result.input}: #{result.total} Unicode characters carry this in their name"]
        result.matches.each do |row|
          lines << "  #{row.glyph}  #{row.codepoint}  #{row.name}#{"  ·  #{row.script}" if row.script}"
        end
        if result.total > result.matches.size
          lines << "  … #{result.total - result.matches.size} more — give more of the name"
        end
        lines
      end

      def self.attestation_lines(attestation, glyph)
        return [] unless attestation
        return ["", "in the library: no passage carries it"] if attestation.passages.zero?

        counts = attestation.languages.map do |row|
          "#{row.name ? "#{row.name} (#{row.code})" : row.code} #{row.passages}"
        end
        ["", "in the library: #{attestation.passages} passages — #{counts.join(' · ')}",
         "search: nabu search #{glyph}"]
      end
    end
  end
end
