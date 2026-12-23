# frozen_string_literal: true

require_relative "../normalize"
require_relative "source_read"

module Nabu
  module Adapters
    # kytexts — Kolyma Yukaghir Texts (github.com/kytexts/kytexts.github.io;
    # published as Nagasaki 2015, Materials of the Language of Kolyma
    # Yukaghir, and Nagasaki 2023, Kolyma Yukaghir Texts). 35 narratives
    # (folk tales, family stories, songs of the land) told by three
    # speakers and recorded 1997–2007 in Kolymskoe (Magadan Region) and
    # Nelemnoe (Sakha Republic), transcribed in a Latin script, segmented
    # and glossed by hand, written again in Cyrillic, and translated into
    # Russian, English and Japanese. Modern documentation of a language of
    # the small Yukaghir family, spoken by a few dozen people: the
    # recording dates are the documents' dates, and nothing here is older
    # than 1997.
    #
    # == License
    #
    # The repository's LICENSE is the CC0 1.0 Universal legal code
    # ("Creative Commons Legal Code / CC0 1.0 Universal", read 2026-12-23;
    # GitHub reports CC0-1.0) → license_class open. Credit Iku Nagasaki.
    #
    # == Grains (the repository's tree)
    #
    # KYT_all.csv ACCEPTED — the data page's CSV, tab-separated, no header,
    # one row per sentence: reference id (<n>_<text id>), Latin
    # transcription, segmented transcription, English gloss, Cyrillic
    # transcription, Russian, English and Japanese translations, and the
    # page/item number in Nagasaki (2015). The table has no field names, so
    # the annotation keys are the data page's own item labels, spelled as
    # keys (segmentation, gloss, cyrillic, translation_ru/_en/_ja,
    # nagasaki_2015).
    # metadata.txt — the text list (id, title, "Recorded on <date> from
    # <speaker>, in the village of <village>, <region>."), read as the
    # documents' metadata, not a document.
    # KYT_all_sf.txt REJECTED — the same rows in SIL Standard Format (\ref
    # \t \m \g \orth \ftr \fte \ftj \n): a second rendering of the table,
    # counted by discovery_skips, never ingested.
    # The two published PDFs (8.1 MB and 2.4 MB) and the site's HTML pages
    # sit outside the fetch cone (GIT_SPARSE): the books print the same
    # texts, the pages describe them.
    #
    # Document = one text (35, in table order); passage = one sentence
    # (urn :s<n>, upstream's own sentence number, which restarts at 1 in
    # every text). Upstream reconciliation (the data page lists 35 texts):
    # the table holds 2,849 sentence rows over 35 text ids, every id named
    # by metadata.txt — 35 documents, 2,849 passages, nothing skipped.
    #
    # == Axes
    #
    # date: the text list's "Recorded on" date, a one-year envelope. The
    # text id also names its session (ShAG20021022T4 = 22 October 2002,
    # carried as session_date); three texts disagree with their list line
    # (11, 17, 22), and where the years differ (17: session 2002, list 2003
    # — the list repeats text 18's date) the envelope widens to cover both,
    # the prose kept as raw. place: the village (Kolymskoe,
    # Nelemnoe) as a bare name, the region riding beside it.
    # No genre field exists anywhere in the asset (kind unclassified).
    class Kytexts < Nabu::Adapter
      REPO_URL = "https://github.com/kytexts/kytexts.github.io"
      TABLE_FILE = "KYT_all.csv"
      LIST_FILE = "metadata.txt"
      SFM_FILE = "KYT_all_sf.txt"
      GIT_SPARSE = [TABLE_FILE, LIST_FILE, SFM_FILE, "LICENSE", "README.md"].freeze
      URN_PREFIX = "urn:nabu:kytexts:"
      LANGUAGE = "yux"

      COLUMNS = %w[ref text segmentation gloss cyrillic translation_ru translation_en
                   translation_ja nagasaki_2015].freeze
      REF = /\A(?<n>\d+)_(?<text>\S+)\z/
      # "ShAG19970727T2_01 Arnūjādie (Росомаха / Wolverine) Recorded on 27
      # July 1997 from Agaf'ya Grigor'evna Shadrina, in the village of
      # Kolymskoe, the Magadan Region." (one line lacks the comma before
      # "the").
      LIST_LINE = /\A(?<id>\S+)\s+(?<title>.+?)\s+
                   (?<raw>Recorded\son\s(?<day>\d{1,2})\s(?<month>[A-Z][a-z]+)\s(?<year>\d{4}))
                   \s+from\s+(?<speaker>.+?),\s+in\s+the\s+village\s+of\s+(?<village>[^,\s]+),?\s+(?<region>.+?)\.?\z/x
      SESSION = /(?<date>\d{8})T/

      MANIFEST = Nabu::SourceManifest.new(
        id: "kytexts",
        name: "Kolyma Yukaghir Texts (Nagasaki 2015, 2023; kytexts.github.io)",
        license: "CC0 1.0 Universal (the repository's LICENSE: \"Creative Commons Legal Code / " \
                 "CC0 1.0 Universal\", read 2026-12-23). Credit Iku Nagasaki, Kolyma Yukaghir Texts " \
                 "(2023) and Materials of the Language of Kolyma Yukaghir (2015)",
        license_class: "open",
        upstream_url: "https://kytexts.github.io",
        parser_family: "glossed-csv"
      )

      def self.manifest = MANIFEST

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: REPO_URL, workdir: workdir, progress: progress, force: force, sparse: GIT_SPARSE)
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = File.join(workdir, TABLE_FILE)
        return unless File.file?(path)

        texts(path).each_key do |text_id|
          yield Nabu::DocumentRef.new(
            source_id: MANIFEST.id, id: "#{URN_PREFIX}#{text_id.downcase}",
            path: File.expand_path(path), metadata: { "text_id" => text_id }
          )
        end
      end

      def discovery_skips(workdir)
        return Nabu::Adapter::DiscoverySkips.new unless File.file?(File.join(workdir, SFM_FILE))

        Nabu::Adapter::DiscoverySkips.new(
          skipped_by_rule: 1,
          notes: ["the same sentence table in SIL Standard Format, not ingested: #{SFM_FILE}"]
        )
      end

      def parse(document_ref)
        text_id = document_ref.metadata.fetch("text_id")
        rows = texts(document_ref.path)[text_id] or
          raise Nabu::ParseError, "#{document_ref.id}: text #{text_id.inspect} not in #{TABLE_FILE} (stale ref?)"

        entry = text_list(File.join(File.dirname(document_ref.path), LIST_FILE))[text_id]
        document = Nabu::Document.new(
          urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
          title: entry ? Normalize.nfc(entry[:title]) : text_id,
          metadata: metadata_for(text_id, entry)
        )
        rows.each_with_index { |row, index| document << passage(document_ref.id, row, index) }
        document
      end

      private

      # text id → its sentence rows (column arrays) in file order, memoized
      # per (path, mtime): 35 parses must not re-read the table each time.
      def texts(path)
        key = [path, File.mtime(path)]
        return @texts if @texts_key == key

        @texts_key = key
        lines = SourceRead.utf8_lines(path, label: "kytexts")
        @texts = lines.each_with_index.with_object({}) do |(line, index), by_text|
          next if line.strip.empty?

          cells = line.chomp.split("\t", -1)
          unless cells.size == COLUMNS.size && (ref = REF.match(cells.first))
            raise Nabu::ParseError, "#{path}:#{index + 1}: expected #{COLUMNS.size} tab-separated cells " \
                                    "led by <n>_<text id>, got #{cells.size}"
          end
          (by_text[ref[:text]] ||= []) << [ref[:n], cells]
        end
      end

      # text id → the parsed text-list line (nil when the list is absent).
      def text_list(path)
        return {} unless File.file?(path)

        SourceRead.utf8_lines(path, label: "kytexts list").each_with_object({}) do |line, list|
          match = LIST_LINE.match(line.strip) or next
          list[match[:id]] = match.named_captures.transform_keys(&:to_sym)
        end
      end

      def metadata_for(text_id, entry)
        meta = { "text_id" => text_id, "text_number" => text_id[/_(\d+)\z/, 1] }
        session = text_id[SESSION, :date]
        meta["session_date"] = "#{session[0, 4]}-#{session[4, 2]}-#{session[6, 2]}" if session
        return meta.compact unless entry

        years = [Integer(entry[:year], 10), session && Integer(session[0, 4], 10)].compact
        meta.merge(
          "speaker" => Normalize.nfc(entry[:speaker]),
          "date" => { "not_before" => years.min, "not_after" => years.max, "raw" => entry[:raw] },
          "place" => entry[:village],
          "region" => entry[:region]
        ).compact
      end

      def passage(urn, (number, cells), index)
        annotations = COLUMNS.zip(cells).drop(2).to_h { |key, value| [key, Normalize.nfc(value.strip)] }
                                                .reject { |_key, value| value.empty? }
        Nabu::Passage.new(
          urn: "#{urn}:s#{number}", language: LANGUAGE, text: Normalize.nfc(cells[1].strip),
          sequence: index + 1, annotations: annotations
        )
      end
    end
  end
end
