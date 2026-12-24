# frozen_string_literal: true

require_relative "../normalize"

module Nabu
  module Adapters
    # The tolerant reader for Bollée's half-converted Bṛhatkalpabhāṣya
    # glossary (the `bollee-glossary` family): Andrew Ollett's
    # EditedGlossary-Brhatkalpabhasya.txt, Willem Bollée's LaTeX glossary
    # (1998) mid-way through a regex conversion into CSV rows.
    #
    # == What it reads, and what it leaves
    #
    # A line is READ only when it is a whole row of double-quoted fields
    # separated by commas (an empty unquoted field allowed, as in
    # `"x",,"y"`): `"aï","","","","{\em ati}","","3761 (cty: {\em atīva})"`.
    # Everything else is left UNREAD and counted, never guessed at — the
    # half-converted lines (`-āe  dative m. sg. ending …`), lines whose
    # quoting broke mid-conversion (`"antaga",""  {\em antaka}\ …`), the
    # LaTeX comment lines (`%…`) and the header. Blank lines are neither.
    #
    # == Columns (censused whole-file 2026-12-24)
    #
    # The first five positions are stable across every read row: lemma,
    # cross-reference, dictionary notes, explanation of form, etymology
    # (the Sanskrit equivalent, `{\em …}`, `ts.` or `[d.]` in 4,265 of the
    # 4,932 rows that reach it). After the fifth the layout drifts (7-field
    # rows put the verse citations sixth-plus-one, 8-field rows one later),
    # so fields six onward ride unlabelled, in file order, under "Further".
    #
    # - entry_id: the lemma as printed (homograph superscripts kept), a
    #   positional ":<n>" on a repeat (accha ×2, vāha ×3 …).
    # - headword: the lemma without its homograph superscript.
    # - gloss: the etymology field (the Sanskrit equivalent), nil when empty.
    # - a cross-reference cell "see X" becomes a `see` crossref to X.
    #
    # The LaTeX of Bollée's source is decoded for display only: {\em x} → x,
    # \footnote{x} → (note: x), $<$ → <, stray backslash spacers dropped.
    class BolleeGlossaryParser
      # What one pass found: the entries plus the 1-based line numbers left
      # unread (header and blanks excluded).
      Result = Data.define(:entries, :unread_lines)

      ROW = /\A"[^"]*"(?:,(?:"[^"]*")?)*\z/
      FIELD = /(?:\A|,)("[^"]*"|)/
      HEADER = /\A"LEMMA"/
      SUPERSCRIPTS = /\A[¹²³⁴⁵⁶⁷⁸⁹⁰]+/
      LABELS = [nil, "Cross-reference", "Dictionaries", "Explanation", "Etymology"].freeze
      SEE = /\Asee\s+(.+)\z/

      def initialize(language:)
        @language = language
      end

      def read(path)
        entries = []
        unread = []
        occurrences = Hash.new(0)
        SourceRead.utf8_lines(path, label: "bollee glossary").with_index(1) do |raw, number|
          line = raw.chomp.rstrip
          next if line.strip.empty? || (number == 1 && line.match?(HEADER))

          fields = row_fields(line)
          if fields.nil? || fields.first.strip.empty?
            unread << number
          else
            entries << entry(fields, occurrences)
          end
        end
        Result.new(entries: entries, unread_lines: unread)
      end

      private

      def row_fields(line)
        return nil unless line.match?(ROW)

        line.scan(FIELD).flatten.map { |field| field.delete_prefix('"').delete_suffix('"') }
      end

      def entry(fields, occurrences)
        printed = Normalize.nfc(fields.first.strip)
        occurrences[printed] += 1
        entry_id = occurrences[printed] > 1 ? "#{printed}:#{occurrences[printed]}" : printed
        headword = printed.sub(SUPERSCRIPTS, "")
        headword = printed if headword.empty?
        etymology = decode(fields[4].to_s)

        Nabu::DictionaryEntry.new(
          entry_id: entry_id, key_raw: printed, language: @language,
          headword: headword,
          headword_folded: Normalize.search_form(headword, language: @language),
          gloss: etymology.empty? ? nil : etymology,
          body: body(fields),
          crossrefs: crossrefs(fields[1].to_s)
        )
      end

      def body(fields)
        lines = LABELS.each_with_index.filter_map do |label, index|
          next unless label

          text = decode(fields[index].to_s)
          "#{label}: #{text}" unless text.empty?
        end
        further = fields.drop(LABELS.size).map { |field| decode(field) }.reject(&:empty?)
        lines << "Further: #{further.join(' | ')}" unless further.empty?
        lines = ["(no further detail in the glossary)"] if lines.empty?
        Normalize.nfc(lines.join("\n"))
      end

      def crossrefs(cell)
        target = decode(cell)[SEE, 1]
        return [] unless target

        [Nabu::DictionaryCrossref.new(kind: "see", label: "see #{target}", target: target,
                                      target_folded: Normalize.search_form(target, language: @language))]
      end

      # Bollée's LaTeX markup, decoded for display (innermost groups first,
      # so a footnote's own {\em …} reads too).
      def decode(text)
        out = Normalize.nfc(text)
        loop do
          decoded = out.gsub(/\{\\em\s*([^{}]*)\}/, '\1').gsub(/\\footnote\{([^{}]*)\}/, ' (note: \1)')
          break if decoded == out

          out = decoded
        end
        out.gsub("$<$", "<").gsub("$>$", ">").gsub("$[$", "[").gsub("$]$", "]")
           .gsub(/\\(?=[\s,.;:)\]]|\z)/, "").gsub(/\s+/, " ").strip
      end
    end
  end
end
