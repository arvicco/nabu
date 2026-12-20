# frozen_string_literal: true

require "cgi"

module Nabu
  module Adapters
    # Parser for STEPBible's brief lexicons of extended Strong numbers —
    # TBESH (Hebrew) and TBESG (Greek), Tyndale House Cambridge /
    # STEPBible.org (parser family "tbes-tsv"). One tab-separated row per
    # disambiguated Strong number after a documentation header.
    #
    # == The format (inspected first-hand, pinned commit 5de0a47f)
    #
    #   0 eStrong   H0430 — the extended Strong number (OpenScriptures'
    #               BDB-mapped extension; H9000+ are prefixes, suffixes
    #               and punctuation, G10000+ Greek forms of Hebrew names)
    #   1 dStrong   "H0430G = a Name of" — the disambiguated number (one
    #               per sub-meaning or per individual), then the relation
    #               to field 2 when there is one
    #   2 uStrong   H3068G — the unified number(s) linking spellings,
    #               Hebrew/Aramaic pairs and an individual's names
    #               (comma-separated, sometimes with a trailing comma)
    #   3 headword (pointed Hebrew / Greek)   4 transliteration
    #   5 morph     "H:N-M" — Language:Type-Gender-Extra (H Hebrew, A
    #               Aramaic, G Greek, N a name); prefix/suffix tags carry an
    #               ETCBC code with no language letter ("Sp3m")
    #   6 gloss     by Tyndale scholars
    #   7 meaning   TBESH: the abridged BDB of Online Bible; TBESG:
    #               Abbott-Smith, gaps filled from Middle Liddell — HTML
    #
    # Only rows that open with an H/G number are entries; the header's own
    # tables (the TBESG header's sample name records "Herod@Mat.2.1=…",
    # "- Named", "$=====") never do.
    #
    # == What a parse yields
    #
    # One DictionaryEntry per row: entry_id = the dStrong id ("H0430G" — the
    # id a TAHOT/TAGNT token carries as its root "strong"), key_raw = the
    # eStrong, headword = field 3, gloss = field 6, crossrefs = one per
    # uStrong id other than the entry's own (kind = field 1's relation, or
    # "unified" when it names none; a Greek entry's pointer to an H number
    # is a cross-dictionary pointer into tbesh, and the reverse into
    # tbesg). Body: the id line ("H0430G = a Name of H3068G"), the headword
    # with transliteration, morph and gloss, then — TBESG only — the
    # meaning as plain text (<br> to line breaks, tags dropped, entities
    # decoded).
    #
    # TBESH's meaning column is NOT taken: its header says the definitions
    # are "© Larry Pierce of OnlineBible.net … Permission should be gained
    # from Online Bible before these definitions are applied in any
    # project". The CC BY grant covers Tyndale's own data (ids, glosses,
    # morph, relations); the column stays in canonical/.
    #
    # Language: TBESH entries are hbo, A-morph entries arc (annotated
    # "language", the hebrew-lexicon precedent); TBESG entries are grc.
    # Hebrew is byte-verbatim (the hbo/arc NFC exemption), Greek NFC. A
    # repeated dStrong id is a ParseError (the loader's upsert key).
    class StepbibleLexiconParser
      ROW = /\A[HG]\d+[A-Za-z]?\t/
      MIN_FIELDS = 7

      BREAK = %r{<br\s*/?>}i
      TAG = /<[^>]*>/

      # +slug+ "tbesh" or "tbesg"; +shelf_language+ the dictionary's.
      def entries(path, slug:, shelf_language:)
        seen = {}
        entries = []
        SourceRead.utf8_lines(path, label: "stepbible-lexicons").with_index(1) do |line, lineno|
          next unless line.match?(ROW)

          entry = entry(line.chomp.split("\t", -1), slug: slug, shelf_language: shelf_language,
                                                    where: "#{path}:#{lineno}")
          if seen.key?(entry.entry_id)
            raise Nabu::ParseError, "#{path}:#{lineno}: repeated entry id #{entry.entry_id} " \
                                    "(first at line #{seen[entry.entry_id]})"
          end

          seen[entry.entry_id] = lineno
          entries << entry
        end
        entries
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "stepbible-lexicons: #{path}: #{e.message}"
      end

      private

      def entry(fields, slug:, shelf_language:, where:)
        raise Nabu::ParseError, "#{where}: #{fields.size} fields, expected >= #{MIN_FIELDS}" if fields.size < MIN_FIELDS

        id, relation = fields[1].split("=", 2).map { |part| part.to_s.strip }
        raise Nabu::ParseError, "#{where}: no dStrong id in #{fields[1].inspect}" if id.empty?

        language = language(fields[5].strip, slug: slug, shelf_language: shelf_language)
        text = ->(s) { Normalize.nfc_exempt?(language) ? s : Normalize.nfc(s) }
        headword = text.call(fields[3].strip)
        headword = id if headword.empty?
        unified = fields[2].split(",").map(&:strip).reject(&:empty?) - [id]
        gloss = text.call(fields[6].strip)
        Nabu::DictionaryEntry.new(
          entry_id: id, key_raw: fields[0].strip, language: language,
          headword: headword, headword_folded: folded(headword, id, language),
          gloss: gloss.empty? ? nil : gloss,
          body: text.call(body(fields, id: id, relation: relation, unified: unified, slug: slug)),
          crossrefs: unified.map { |target| crossref(target, relation, slug) },
          annotations: language == shelf_language ? {} : { "language" => language }
        )
      end

      def language(morph, slug:, shelf_language:)
        return shelf_language unless slug == "tbesh"

        morph.start_with?("A:") ? "arc" : shelf_language
      end

      def folded(headword, id, language)
        folded = Normalize.search_form(headword, language: language).to_s
        folded.empty? ? Normalize.nfc(id.downcase) : folded
      end

      def body(fields, id:, relation:, unified:, slug:)
        head = [id, ("= #{relation}" unless relation.empty?), unified.join(", ")].compact.reject(&:empty?)
        lines = [head.join(" ")]
        word = [fields[3].strip, ("(#{fields[4].strip})" unless fields[4].strip.empty?)].compact.join(" ")
        lines << [word, fields[5].strip, fields[6].strip].reject(&:empty?).join(" · ")
        lines << meaning(fields[7].to_s) if slug == "tbesg" && !fields[7].to_s.strip.empty?
        lines.reject(&:empty?).join("\n")
      end

      def meaning(html)
        CGI.unescapeHTML(html.gsub(BREAK, "\n").gsub(TAG, ""))
           .lines.map { |l| l.gsub(/[ \t]+/, " ").strip }.reject(&:empty?).join("\n")
      end

      def crossref(target, relation, slug)
        home = target.start_with?("H") ? "tbesh" : "tbesg"
        kind = relation.empty? ? "unified" : relation
        Nabu::DictionaryCrossref.new(kind: kind, label: "#{kind} #{target}", target: target, target_id: target,
                                     to_dictionary: home == slug ? nil : home)
      end
    end
  end
end
