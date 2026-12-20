# frozen_string_literal: true

module Nabu
  module Adapters
    # Parser for one TAHOT data file — STEPBible-Data's "Translators
    # Amalgamated Hebrew OT" (Tyndale House Cambridge / STEPBible.org): the
    # Leningrad codex (WLC 4.20 via OpenScriptures, checked against BHS and
    # corrected towards the codex), word per row, tab-separated, every word
    # tagged with disambiguated extended Strong numbers for each prefix,
    # root and suffix and with ETCBC morphology. The sibling of
    # StepbibleTagntParser (same file layout), a standalone, individually
    # tested parser family the StepbibleTahot adapter composes.
    #
    # == The format (inspected first-hand, pinned commit 5de0a47f)
    #
    # A documentation header of 76-77 lines (licence block, field descriptions,
    # the text-type and variant abbreviations), then one block per ENGLISH
    # verse: "#"-prefixed summary rows (the verse ten words to a line with
    # translation and grammar — a derived restatement of the word rows, not
    # ingested), a per-verse column-header row, then the word rows. A word
    # row's fields:
    #
    #    0 ref=type   Gen.31.55(32.1)#01=L — the NRSV (English) ref, the
    #                 Hebrew ref in brackets when it differs, the word
    #                 number (an inserted word gets four digits: #0501),
    #                 the text type
    #    1 Hebrew     בְ/אֶֽרֶץ\־ — pointed and accented, "/" between
    #                 prefix, root and suffix, "\" before punctuation
    #    2 transliteration   3 English translation ("/" mirrors field 1)
    #    4 dStrongs   H9003/{H0776G}\H9014 — one tag per element, the root
    #                 in braces ("+" after a tag: it also covers the next
    #                 word)
    #    5 Grammar    HR/Ncfsc — ETCBC morphology in the OpenScriptures
    #                 code shape; the first letter is the language (H
    #                 Hebrew, A Aramaic)
    #    6 meaning variants   K= … (the Ketiv), B= / A= / C= … readings
    #    7 spelling variants  L= … (Leningrad's letters with the Qere's
    #                 points), A= / B= / H= / P= …
    #    8 root dStrong+instance  9 alternative Strongs  10 conjoin word
    #   11 expanded tags   H9003=ב=in/{H0776G=אֶ֫רֶץ=: country…»land:…}
    #                 — each tag with its lexical form and gloss; a name's
    #                 gloss ends in its unique individual id
    #                 (Cain»Cain@Gen.4.1-Jud)
    #   12-16 empty in every row read
    #
    # == Text type (upstream's own choices, taken as upstream prints them)
    #
    # The data is the text translators use: L = Leningrad; Q = the Qere,
    # with the Ketiv as a meaning variant ("K= …") and Leningrad's form as a
    # spelling variant ("L= …"); R = text restored from a parallel (Jos
    # 21:36-37 from 1 Chr 6, Neh 7:67b from Ezra 2:66); X = words preserved
    # in the LXX, put back into Hebrew as in the BHS/BHK apparatus (Gen 4:8
    # "let us go into the field" and some thirty more). Bracketed letters
    # after the type name sources that read otherwise (LBH(a): Leningrad,
    # BHS and Ben Chaim agree, Aleppo differs slightly). Every word row is
    # in the running text — Qere read, Ketiv in the token; the type rides
    # every token, so an X or R word is always marked. This is the place
    # where TAHOT's text differs from the held OSHB/BHSA (which keep the
    # Ketiv in the running text and print no X words); the variant columns
    # are kept verbatim, never resolved.
    #
    # == What a parse yields
    #
    # One book = one document. One HEBREW verse = one passage, urn
    # <doc-urn>:<C>.<V> on the Masoretic grid — the bracketed Hebrew ref
    # when there is one, else the ref itself — so the passages line up with
    # the held OSHB and BHSA books verse for verse (Psalm titles are verse
    # 1, Malachi has 3 chapters, Gen 31:55 is Hebrew 32:1). Annotations:
    # "citation" (the Hebrew ref in upstream's book code, "Gen.32.1"),
    # "english" (the English refs whose words make up the verse, only when
    # they differ from the Hebrew one), "tokens".
    #
    # Passage text = the verse's words in row order with upstream's two
    # segmentation marks removed: "/" (between morphemes — markup, like
    # OSHB's) and "\" (before punctuation); a paseq keeps a space before
    # it, a word ending in maqqef binds to the next one. The Hebrew bytes
    # are otherwise verbatim: hbo/arc text is never NFC-normalized
    # (Normalize::NFC_EXEMPT_LANGUAGES — the Masoretic mark order is not
    # NFC-stable), tokens included.
    #
    # == Tokens — the passage "tokens" contract
    #
    # "id" (field 0's ref, brackets verbatim), "type", "form" (the word
    # without its punctuation segments and "/" — the lemma index's surface
    # form), "segmented" (field 1 verbatim), "translit", "gloss",
    # "strongs" (field 4 verbatim), "strong" (the ROOT's extended Strong id,
    # "H0776G" — the key of the TBESH entries), "morph" (field 5), "lang"
    # (hbo/arc from the morph prefix; any other prefix is a ParseError),
    # "lemma" (the root's lexical form from field 11, "אֶ֫רֶץ") and
    # "lemma_gloss", "name" (the unique individual id of a proper name,
    # "Cain@Gen.4.1-Jud" — the key of upstream's proper-name index), and
    # when present "meaning_variants", "spelling_variants".
    #
    # DECLARED-DEFERRED columns: root dStrong+instance (8 — the root id is
    # already "strong"; the instance letter is a tagging aid), alternative
    # Strongs (9) and conjoin word (10, "not yet implemented" upstream).
    # They stay in canonical/ and can join the tokens later without a
    # re-fetch.
    #
    # == Language
    #
    # Per token from the morph prefix; a passage takes the majority of its
    # tokens (Dan 2:4 opens in Hebrew and turns Aramaic: arc), the document
    # the majority of all its tokens; ties go to hbo.
    class StepbibleTahotParser
      # Field 0 of a word row.
      WORD_REF = /\A(?<book>[1-3]?[A-Z][a-z]+)\.(?<chapter>\d+)\.(?<verse>\d+)
                  (?:\((?<hchapter>\d+)\.(?<hverse>\d+)\))?\#(?<n>\d+)=(?<type>\S+)\z/x

      # A line that LOOKS like a word row (book.chapter.verse lead) — one
      # that then fails WORD_REF is upstream drift, never skipped silently.
      ROW_LEAD = /\A[1-3]?[A-Z][a-z]+\.\d+\.\d+/

      LANGUAGE_BY_MORPH_PREFIX = { "H" => "hbo", "A" => "arc" }.freeze

      MAQQEF = "\u05BE"
      PASEQ = "\u05C0"

      # The root tag of field 4 and of field 11.
      ROOT = /\{([^}]*)\}/

      # A name's unique individual id at the end of its gloss.
      NAME_ID = /»([^»]*@[^»]*)\z/

      MIN_FIELDS = 12

      # The book codes a file carries, in file order (unique). The
      # adapter's discover peek: a line scan, no row parsing.
      def books(path)
        found = []
        each_line(path) do |line|
          next unless (lead = line[ROW_LEAD])

          book = lead[/\A[1-3]?[A-Z][a-z]+/]
          found << book unless found.include?(book)
        end
        found
      end

      # Parse +book+'s word rows out of +path+ into a Document.
      def parse(path, book:, urn:, title:)
        verses = verses(path, book)
        raise ParseError, "#{path}: no word rows for book #{book}" if verses.empty?

        built = verses.map { |key, rows| build_verse(key, rows, book) }
        language = majority(built.flat_map { |verse| verse[:tokens] })
        document = Nabu::Document.new(urn: urn, language: language, title: title,
                                      canonical_path: File.expand_path(path),
                                      metadata: { "book" => book })
        built.each_with_index { |verse, sequence| document << passage(urn, verse, sequence, language) }
        document
      rescue Nabu::ValidationError => e
        raise ParseError, "#{path}: #{book}: #{e.message}"
      end

      private

      # Line by line through the encoding belt (a 24 MB file is never held
      # whole); invalid bytes quarantine the book, never abort the sync.
      def each_line(path)
        return enum_for(:each_line, path) unless block_given?

        SourceRead.utf8_lines(path, label: "stepbible-tahot") { |line| yield line.chomp }
      end

      # Hebrew "C.V" => [[fields, ref, lineno], …] in file order. Books are
      # contiguous upstream: lines of other books are skipped on a prefix
      # test, and the scan stops at the first row after +book+'s run.
      def verses(path, book)
        verses = {}
        prefix = "#{book}."
        seen = false
        each_line(path).with_index(1) do |line, lineno|
          unless line.start_with?(prefix)
            break if seen && line.match?(ROW_LEAD)

            next
          end
          next unless line.match?(ROW_LEAD)

          seen = true
          fields = line.split("\t", -1)
          ref = WORD_REF.match(fields[0]) ||
                raise(ParseError, "#{path}:#{lineno}: unreadable word ref #{fields[0].inspect}")
          if fields.size < MIN_FIELDS
            raise ParseError, "#{path}:#{lineno}: #{fields.size} fields, expected >= #{MIN_FIELDS}"
          end

          key = ref[:hchapter] ? "#{ref[:hchapter]}.#{ref[:hverse]}" : "#{ref[:chapter]}.#{ref[:verse]}"
          (verses[key] ||= []) << [fields, ref, lineno]
        end
        verses
      end

      def build_verse(key, rows, book)
        citation = "#{book}.#{key}"
        tokens = rows.map { |fields, ref, lineno| token(fields, ref, "#{citation} (line #{lineno})") }
        english = rows.map { |_, ref, _| "#{book}.#{ref[:chapter]}.#{ref[:verse]}" }.uniq
        { key: key, citation: citation, english: english == [citation] ? nil : english,
          words: rows.map { |fields, _, _| display(fields[1]) }, tokens: tokens }
      end

      def passage(urn, verse, sequence, fallback)
        annotations = { "citation" => verse[:citation] }
        annotations["english"] = verse[:english] if verse[:english]
        annotations["tokens"] = verse[:tokens]
        Nabu::Passage.new(
          urn: "#{urn}:#{verse[:key]}",
          language: majority(verse[:tokens], fallback: fallback),
          text: join(verse[:words]),
          sequence: sequence,
          annotations: annotations
        )
      end

      # The word as running text: "/" dropped, "\" dropped, a paseq set
      # apart by one space.
      def display(word)
        word.strip.delete("/").gsub("\\#{PASEQ}", " #{PASEQ}").delete("\\")
      end

      # Words joined by one space; a maqqef binds its word to the next.
      def join(words)
        words.each_with_index.with_object(+"") do |(word, i), text|
          text << word
          text << " " unless i == words.size - 1 || word.end_with?(MAQQEF)
        end
      end

      def token(fields, ref, where)
        word = fields[1].strip
        morph = fields[5].strip
        hash = {
          "id" => fields[0].split("=", 2).first,
          "type" => ref[:type],
          "form" => word.split("\\").first.to_s.delete("/").strip,
          "segmented" => word,
          "translit" => fields[2].strip,
          "gloss" => fields[3].strip,
          "strongs" => fields[4].strip,
          "strong" => fields[4][ROOT, 1].to_s.strip,
          "morph" => morph,
          "lang" => language(morph, where)
        }.merge(root_entry(fields[11])).merge(
          "meaning_variants" => fields[6].strip,
          "spelling_variants" => fields[7].strip
        )
        hash.reject { |_, v| v.nil? || v.empty? }
      end

      # Field 11's root tag "{H0776G=אֶ֫רֶץ=: country…»land:…}" → lemma,
      # lemma_gloss and, for a name, its unique individual id.
      def root_entry(field)
        inner = field.to_s[ROOT, 1]
        return {} if inner.nil?

        _id, lemma, gloss = inner.split("=", 3)
        { "lemma" => lemma.to_s.strip, "lemma_gloss" => gloss.to_s.strip,
          "name" => gloss.to_s[NAME_ID, 1].to_s }
      end

      def language(morph, where)
        return nil if morph.empty?

        LANGUAGE_BY_MORPH_PREFIX.fetch(morph[0]) do
          raise ParseError, "#{where}: unknown language prefix in grammar #{morph.inspect}"
        end
      end

      # The majority language over +tokens+' votes; ties and no votes go to
      # +fallback+ (hbo for a document).
      def majority(tokens, fallback: "hbo")
        votes = tokens.filter_map { |t| t["lang"] }.tally
        return fallback if votes.empty?

        best = votes.values.max
        leaders = votes.select { |_, n| n == best }.keys
        leaders.include?(fallback) ? fallback : leaders.min
      end
    end
  end
end
