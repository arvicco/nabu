# frozen_string_literal: true

require "stringio"
require_relative "conllu_parser"
require_relative "source_read"
require_relative "../normalize"

module Nabu
  module Adapters
    # UD_Old_Serbian-DiaC (Vladimir Polomac, University of Kragujevac;
    # Zenodo record 19317842, doi:10.5281/zenodo.19317842, published
    # 2026-03-29): "Manually lemmatized and morphologically annotated
    # dataset from the oldest Old Serbian charters (a total of 8), dating
    # from the late 12th and early 13th centuries" — the Cyrillic charters
    # of the Nemanjić rulers, of Ban Kulin of Bosnia and of Prince Andrej of
    # Hum, edited diplomatically (titla, superscript letters, the scribes'
    # punctuation) with a hand-made lemma, UPOS and UD morphological
    # features on every token. A thin composition of the shared
    # ConlluParser (the damaskini newdoc-slice shape), one Zenodo file.
    #
    # == Upstream's delivery grains (censused 2026-12-21)
    #
    # The record carries ONE file, UD_Old_Serbian-DiaC.conllu (277,772 B,
    # md5 cf9969de364bbed94300c33651895b24). Inside it the grains are the
    # charter (`# newdoc id = <U+2116><n>. <heading> (<date>)`, 8 of them — THE
    # DOCUMENT), the sentence (`# sent_id = <U+2116><n>/<k>`, 142 — the passage)
    # and the token (3,531 rows, no multiword ranges, no empty nodes). The
    # file also carries 130 BARE `# newdoc` lines, each followed by a
    # `# newpar`, inside the charters: paragraph-level markers of the
    # edition, NOT document openers — only the id-bearing opener starts a
    # charter (the fixture pins one, and the test asserts it never splits).
    # Nothing is skipped: 8 charters accepted = the record's own "a total
    # of 8".
    #
    # == The document and the passage
    #
    # urn:nabu:old-serbian-diac:<n> per charter, <n> the editor's own
    # charter number; passages cite the sentence number inside the charter
    # (sent_id "<U+2116>2/3" → urn …:2:3). The heading rides verbatim as the
    # title; its date parenthetical is mined (below).
    #
    # == The annotation (a gold token layer)
    #
    # Every token carries its lemma (in modern Serbian Cyrillic
    # orthography: ѣзь → јаз, подьписахь → потписати), UPOS and FEATS, made
    # by hand — the lemma tier stays the gold default. The HEAD/DEPREL
    # columns are NOT a dependency analysis: 1,930 of 3,531 rows read
    # "0 root" (several roots per sentence), the rest "_" — a placeholder
    # upstream left in; carried verbatim, never repaired, and nothing here
    # claims a tree.
    #
    # == Dates and places (the aggressive-mining law)
    #
    # Each heading closes with the charter's date as the edition states it:
    # a day ("27. IX 1186", "4. II 1234") or a year span ("1198-1199",
    # "1214-1235") → metadata "date" {not_before, not_after, raw} — the
    # charter's own date (no class: these are the originals' dates, the
    # editions' datings). The headings name the RECIPIENT (Дубровнику — to
    # Dubrovnik; манастиру Хиландару — to the Hilandar monastery), never
    # the place of issue, so the recipient rides metadata "recipient" and
    # no "place" claim is minted.
    #
    # == Text
    #
    # The file is NFC throughout (checked byte-wise at the census); it
    # still passes the boundary (passage text and token columns). It
    # carries 112 lines with U+E003, a Private Use Area code point the
    # edition's font uses beside the superscript letters (ⷣ, ⷭ, ⷧ) —
    # kept verbatim: canonical means canonical. Heading 4 writes "Симеoна"
    # with a Latin o — verbatim too.
    #
    # == License
    #
    # The Zenodo record's metadata: license cc-by-4.0 (Creative Commons
    # Attribution 4.0 International) → attribution.
    class OldSerbianDiac < Nabu::Adapter
      RECORD_URL = "https://zenodo.org/records/19317842"
      URL = "#{RECORD_URL}/files/UD_Old_Serbian-DiaC.conllu".freeze
      FILENAME = "UD_Old_Serbian-DiaC.conllu"
      URN_PREFIX = "urn:nabu:old-serbian-diac:"
      LANGUAGE = "srp"
      # The numero sign upstream numbers its charters and sentences with.
      NUMERO = "\u2116"

      MANIFEST = Nabu::SourceManifest.new(
        id: "old-serbian-diac",
        name: "UD_Old_Serbian-DiaC — the oldest Old Serbian charters, lemmatized and morphologically " \
              "annotated (Vladimir Polomac)",
        license: "CC BY 4.0 — Zenodo record 19317842 (doi:10.5281/zenodo.19317842), license " \
                 "cc-by-4.0, \"Creative Commons Attribution 4.0 International\". Cite: Vladimir " \
                 "Polomac, UD_Old_Serbian-DiaC (2026).",
        license_class: "attribution",
        upstream_url: RECORD_URL,
        parser_family: "conllu"
      )

      # The charter opener: "# newdoc id = <U+2116>4. Повеља … (1198-1199)". A bare
      # "# newdoc" is a paragraph marker inside a charter (class note).
      OPENER = /\A# newdoc id = \u2116(\d+)\.\s*(.+?)\s*\z/
      # The heading's closing date parenthetical.
      DATED_HEADING = /\((?<raw>[^()]*\d{4}[^()]*)\)\s*\z/
      # "27. IX 1186" (a day: the year), "1198-1199" (a span).
      DAY = /\A\d{1,2}\.\s*[IVX]+\s+(?<year>\d{4})\z/
      SPAN = /\A(?<first>\d{4})\s*[-–]\s*(?<last>\d{4})\z/

      # The recipients the headings name, in their dative, → the name.
      RECIPIENTS = {
        "манастиру Хиландару" => "Hilandar monastery",
        "Дубровнику" => "Dubrovnik"
      }.freeze

      def self.manifest = MANIFEST

      # One HEAD on the Zenodo file URL against the FileFetch state.
      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: FILENAME, zip_url: URL, metadata_url: nil,
          state_subdir: "", state_file: Nabu::FileFetch::STATE_FILE
        )]
      end

      # The date envelope a heading states, or nil.
      def self.heading_date(heading)
        raw = heading[DATED_HEADING, :raw]&.strip or return nil
        if (day = DAY.match(raw))
          year = Integer(day[:year], 10)
          return { "not_before" => year, "not_after" => year, "raw" => raw }
        end
        span = SPAN.match(raw) or return nil
        { "not_before" => Integer(span[:first], 10), "not_after" => Integer(span[:last], 10), "raw" => raw }
      end

      def self.recipient(heading)
        RECIPIENTS.find { |dative, _name| heading.include?(dative) }&.last
      end

      # One ref per id-bearing charter opener, in file order.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = File.join(workdir, FILENAME)
        return unless File.file?(path)

        SourceRead.utf8_lines(path, label: "old-serbian-diac") do |line|
          opener = OPENER.match(line.chomp) or next
          yield Nabu::DocumentRef.new(
            source_id: MANIFEST.id, id: "#{URN_PREFIX}#{opener[1]}", path: File.expand_path(path),
            metadata: { "charter" => Integer(opener[1], 10), "heading" => Normalize.nfc(opener[2]) }
          )
        end
      end

      def parse(document_ref)
        number = document_ref.metadata.fetch("charter")
        heading = document_ref.metadata.fetch("heading")
        parsed = ConlluParser.new.parse(
          StringIO.new(charter_slice(document_ref.path, number)),
          urn: document_ref.id, language: LANGUAGE, title: heading, canonical_path: document_ref.path,
          metadata: charter_metadata(number, heading),
          citation: ->(sent_id) { citation(sent_id, number) }
        )
        nfc_tokens(parsed)
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "#{document_ref.path}: #{e.message}"
      end

      # One FileFetch single-file sync (the cigs shape).
      def fetch(workdir, progress: nil, force: false)
        result = Nabu::FileFetch.sync!(
          url: URL, dir: workdir, filename: FILENAME,
          attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress,
          guard: ->(doomed) { guard_mass_deletion!(workdir, doomed, force: force) }
        )
        FetchReport.new(sha: result.sha, fetched_at: Time.now,
                        notes: result.not_modified ? "already up to date" : nil)
      rescue Nabu::FileFetch::Error => e
        raise Nabu::FetchError, "old-serbian-diac fetch failed into #{workdir}: #{e.message}"
      end

      private

      def charter_metadata(number, heading)
        {
          "charter" => number,
          "date" => self.class.heading_date(heading),
          "recipient" => self.class.recipient(heading),
          "file" => FILENAME
        }.compact
      end

      # "<U+2116>2/3" → "3"; a sent_id outside its charter is damage.
      def citation(sent_id, number)
        prefix = "#{NUMERO}#{number}/"
        unless sent_id.start_with?(prefix)
          raise Nabu::ParseError, "#{FILENAME}: sent_id #{sent_id.inspect} is not in charter #{number}"
        end

        sent_id.delete_prefix(prefix)
      end

      # The lines of charter +number+ (after its opener, up to the next
      # id-bearing opener) for the streaming parser.
      def charter_slice(path, number)
        slice = +""
        inside = false
        SourceRead.utf8_lines(path, label: "old-serbian-diac") do |line|
          if (opener = OPENER.match(line.chomp))
            break if inside

            inside = Integer(opener[1], 10) == number
            next
          end
          slice << line if inside
        end
        raise Nabu::ParseError, "#{path}: charter #{number} not found" if slice.strip.empty?

        slice
      end

      def nfc_tokens(parsed)
        document = Nabu::Document.new(urn: parsed.urn, language: parsed.language, title: parsed.title,
                                      canonical_path: parsed.canonical_path, metadata: parsed.metadata)
        parsed.each { |passage| document << passage.with(annotations: deep_nfc(passage.annotations)) }
        document
      end

      def deep_nfc(value)
        case value
        when String then Normalize.nfc(value)
        when Hash then value.transform_values { |v| deep_nfc(v) }
        when Array then value.map { |v| deep_nfc(v) }
        else value
        end
      end
    end
  end
end
