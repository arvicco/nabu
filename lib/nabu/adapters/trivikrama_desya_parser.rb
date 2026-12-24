# frozen_string_literal: true

require_relative "../normalize"

module Nabu
  module Adapters
    # Trivikrama's list of dēśya words (the `trivikrama-desya` family): the
    # 846 regional words of sūtra 3.4.72 of his Prākṛtānuśāsana (13th c.,
    # P. L. Vaidya's 1954 edition), as Andrew Ollett keyed them into two
    # files joined by Vaidya's serial numbers:
    #
    #   trivikrama-words.txt     "<n>. <word> <Sanskrit gloss>" — one line
    #                            per word, the gloss absent on 245 lines
    #   trivikrama-dēśyā-ISO.csv "<n>", "<DNM reference>", "<variants>" —
    #                            the cross-reference to Hēmacandra's
    #                            Dēśīnāmamālā and the manuscript variants
    #                            Vaidya records
    #
    # Census 2026-12-24: 847 lines in each file — the serials 1–846 plus
    # Vaidya's 462A — and the two files carry the same 847 serials. The
    # word is the first token after the serial (the Prakrit words carry no
    # spaces; the Sanskrit gloss follows). The CSV is hand-spaced (`"30",
    # "",…`), so its quoted fields are scanned rather than CSV-parsed; five
    # rows carry only two fields (the DNM reference, no variants).
    #
    # A words line not of the "<n>. <word>" shape is left unread and
    # counted (none in the census file); a serial with no CSV row simply
    # carries no DNM lane.
    class TrivikramaDesyaParser
      Result = Data.define(:entries, :unread_lines)

      WORD_LINE = /\A(?<serial>\d+[A-Z]?)\.\s+(?<word>\S+)(?:\s+(?<gloss>.*?))?\s*\z/
      QUOTED = /"([^"]*)"/

      def initialize(language:)
        @language = language
      end

      def read(words_path, sidecar_path)
        notes = sidecar(sidecar_path)
        entries = []
        unread = []
        SourceRead.utf8_lines(words_path, label: "trivikrama desya").with_index(1) do |raw, number|
          line = raw.chomp
          next if line.strip.empty?

          match = WORD_LINE.match(line)
          match ? entries << entry(match, notes[match[:serial]]) : unread << number
        end
        Result.new(entries: entries, unread_lines: unread)
      end

      private

      # serial => [DNM reference, variants]
      def sidecar(path)
        return {} unless path && File.file?(path)

        SourceRead.utf8_lines(path, label: "trivikrama desya").each_with_object({}) do |line, out|
          serial, dnm, variants = line.scan(QUOTED).flatten
          out[serial] = [dnm, variants] if serial
        end
      end

      def entry(match, note)
        word = Normalize.nfc(match[:word])
        gloss = match[:gloss].to_s.strip
        gloss = gloss.empty? ? nil : Normalize.nfc(gloss)
        dnm, variants = note

        lines = ["Trivikrama, Prākṛtānuśāsana 3.4.72, no. #{match[:serial]}"]
        lines << "Sanskrit: #{gloss}" if gloss
        lines << "Dēśīnāmamālā: #{dnm.strip}" unless dnm.to_s.strip.empty?
        lines << "Variants: #{variants.strip}" unless variants.to_s.strip.empty?

        Nabu::DictionaryEntry.new(
          entry_id: match[:serial], key_raw: word, language: @language,
          headword: word, headword_folded: Normalize.search_form(word, language: @language),
          gloss: gloss, body: Normalize.nfc(lines.join("\n"))
        )
      end
    end
  end
end
