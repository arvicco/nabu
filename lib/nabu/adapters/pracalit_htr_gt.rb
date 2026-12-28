# frozen_string_literal: true

require_relative "page_xml_parser"
require_relative "source_read"
require_relative "../fetch/file_fetch"
require_relative "../normalize"
require_relative "../zip_reader"

module Nabu
  module Adapters
    # pracalit-htr-gt — "OCR model for Pracalit for Sanskrit and Newar MSS
    # 16th to 19th C., Ground Truth" (Alexander O'Neill, SOAS University of
    # London; Zenodo record 6967421, 2022-08-05): the hand-keyed ground
    # truth of a Transkribus handwriting model, in Unicode Newa script
    # ("transcripts into Pracalit Unicode"). The library takes the Berlin
    # Vetālapañcaviṃśati (Staatsbibliothek zu Berlin, Hs. Or. 6414), the
    # Newar retelling of the twenty-five tales of the Vetāla, copied in 1675.
    #
    # == What the text is (the record, read first-hand 2026-12-27)
    #
    # "Originally trained on Transkribus with a PyLaia model created from
    # ground truth data based on transcripts into Pracalit Unicode of four
    # Nepalese manuscripts … Vetālapañcaviṃśati (HS. Or. 6414) (Newar dating
    # to 1675) … Transcription was performed by Dr Alexander O'Neill (SOAS
    # University of London). Transcription of the Vetālapañcaviṃśati (HS. Or.
    # 6414) and Madhyamasvayaṃbhūpurāṇa (RAS Hodgson MS 23) was aided by
    # unpublished materials provided by Dr Felix Otter (Philipps-Universität
    # Marburg)". Ground truth, so keyed by hand line by line, diplomatic: the
    # manuscript's scriptio continua with its commas as word dividers ("This
    # model does not recognise spacing … Newar word divider markers may not
    # be represented or may be transcribed as virama"). The lines are taken
    # as given, trailing blanks trimmed — nothing else touched.
    #
    # == Delivery grains (the record's one file, censused 2026-12-27)
    #
    # export_job_3435367.zip (503,947,549 B, md5 the record's own), a
    # Transkribus export of document 1097629, 1,784 members: under
    # page/ one PAGE 2013 XML per page image (441 — the record's "441
    # pages", and the export's metadata.xml nrOfPages 441), beside the page
    # images themselves (441 .jpg/.png), the document's metadata.xml and
    # mets.xml, the export's log.txt, macOS furniture (.DS_Store and the
    # __MACOSX/ resource forks of every member) and directory entries.
    # ACCEPTED: the page XMLs of the Vetāla, "MS B Vetala 6414-<NNNN>.xml"
    # (213 pages, images 0008–0221). SKIPPED BY RULE, each counted in
    # discovery_skips:
    # - other_manuscript: the page XMLs of the three other manuscripts — the
    #   Hitopadeśa (Berlin MIK I 4851, Newar and Sanskrit mixed, 1561; 29),
    #   the Madhyamasvayaṃbhūpurāṇa (RAS Hodgson MS 23, Newar and Sanskrit,
    #   c. 1800; 102) and the Avalokiteśvaraguṇakāraṇḍavyūha (Cambridge MS
    #   Add. 1322, Sanskrit, 18th c.; 97, "p<NNN>.xml"). Two mix Newar and
    #   Sanskrit line by line and the ground truth marks no language, so a
    #   passage could not be given its language; the third is Sanskrit;
    # - page_image: the scans (the text is the XML);
    # - document_record: metadata.xml / mets.xml (Transkribus records: doc
    #   id, uploader, page list — no dates, places or folio labels);
    # - archive_furniture: log.txt, .DS_Store, __MACOSX/.
    # Anything else is unrecognized (loud).
    #
    # == Identity, passages
    #
    # urn:nabu:pracalit-htr-gt:berlin-hs-or-6414 — one document, the
    # manuscript. One passage per page image, cited p<NNNN> (the image
    # sequence of upstream's file name — not a folio number), its lines in
    # the page's reading order joined by line breaks. The search form joins
    # the lines without a space: a line end in scriptio continua is no word
    # boundary.
    #
    # == Axes
    #
    # Language nwx (Middle Newar): the record dates the manuscript 1675,
    # inside the registry's band [1500, 1769] — the rule the Wikisource Newar
    # manuscripts follow (NewarWikisource.ladder_stage). 1675 = NS 795/796.
    # Date: 1675 (the copying, no class). Place: the record calls the four
    # "Nepalese manuscripts" → orig_place Nepal; the holding library rides
    # repository. Script: Newa (Unicode Pracalit), per passage. Kind: the
    # tale collection (kind_map). Held beside it: DACON's Vetāla text
    # (IAST, cut at 10,000 lines), very likely the same manuscript — a
    # different layer (romanized, annotated) of one witness; both are kept.
    #
    # == License (read first-hand 2026-12-27)
    #
    # The record's license field is cc-by-4.0 (Creative Commons Attribution
    # 4.0 International) → attribution. Cite: O'Neill, Alexander (2022): OCR
    # model for Pracalit for Sanskrit and Newar MSS 16th to 19th C., Ground
    # Truth, https://zenodo.org/records/6967421.
    class PracalitHtrGt < Nabu::Adapter
      LANGUAGE = "nwx"
      SCRIPT = "Newa"
      URN_PREFIX = "urn:nabu:pracalit-htr-gt:"
      KEY = "berlin-hs-or-6414"
      RECORD = "6967421"
      ZIP_NAME = "export_job_3435367.zip"
      ZIP_URL = "https://zenodo.org/api/records/#{RECORD}/files/#{ZIP_NAME}/content".freeze
      # The record's own published checksum (503,947,549 B).
      ZIP_MD5 = "76d464a6b656482b7c0594c0cb37fb18"

      DOCUMENT = "export_job_3435367/1097629/" \
                 "Copy_of_HTR_Train_Set_'Pracalit_for_Sanskrit_and_Newar_MSS_16th_to_19th_C_'/"
      VETALA_PAGE = %r{\A#{Regexp.escape(DOCUMENT)}page/MS B Vetala 6414-(\d{4})\.xml\z}
      OTHER_PAGES = {
        %r{\A#{Regexp.escape(DOCUMENT)}page/Hitopadesa Berlin 01-\d{4}\.xml\z} =>
          "Hitopadeśa, Berlin MIK I 4851 (Newar and Sanskrit, 1561)",
        %r{\A#{Regexp.escape(DOCUMENT)}page/Madhyama Svayambhupurana rashodgson23_pages-to-jpg-\d{4}\.xml\z} =>
          "Madhyamasvayaṃbhūpurāṇa, RAS Hodgson MS 23 (Newar and Sanskrit, c. 1800)",
        %r{\A#{Regexp.escape(DOCUMENT)}page/p\d{3}\.xml\z} =>
          "Avalokiteśvaraguṇakāraṇḍavyūha, Cambridge MS Add. 1322 (Sanskrit, 18th c.)"
      }.freeze
      PAGE_IMAGE = %r{\A#{Regexp.escape(DOCUMENT)}[^/]+\.(?:jpg|jpeg|png|tif)\z}i
      DOCUMENT_RECORD = /\A#{Regexp.escape(DOCUMENT)}(?:metadata|mets)\.xml\z/
      FURNITURE = %r{\A(?:__MACOSX/|export_job_3435367/(?:.*/)?\.DS_Store\z|export_job_3435367/log\.txt\z)}

      RULE_NOTES = {
        other_manuscript: "page XML(s) of the other three manuscripts — Newar and Sanskrit mixed line by " \
                          "line without a language mark, or Sanskrit",
        page_image: "page image(s) — the scans; the text is the PAGE XML",
        document_record: "Transkribus document record(s) (metadata.xml / mets.xml)",
        archive_furniture: "archive furniture (log.txt, .DS_Store, __MACOSX/ resource forks)"
      }.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "pracalit-htr-gt",
        name: "Pracalit HTR ground truth (O'Neill) — the Berlin Vetālapañcaviṃśati, Newar, 1675",
        license: "CC BY 4.0 — the Zenodo record's license field (cc-by-4.0), read 2026-12-27. Cite: " \
                 "O'Neill, Alexander (2022): OCR model for Pracalit for Sanskrit and Newar MSS 16th to 19th " \
                 "C., Ground Truth, https://zenodo.org/records/6967421. Page images not ingested.",
        license_class: "attribution",
        upstream_url: "https://zenodo.org/records/#{RECORD}",
        parser_family: "page-xml"
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(label: ZIP_NAME, zip_url: ZIP_URL, metadata_url: nil,
                                            state_subdir: "", state_file: Nabu::FileFetch::STATE_FILE)]
      end

      # Scriptio continua: a line end is no word boundary.
      def self.search_source(text) = text.delete("\n")

      # +pin+ overrides the zip's md5 (tests; a re-pin on a new record version).
      def initialize(pin: ZIP_MD5)
        super()
        @pin = pin
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = zip_path(workdir) or return
        return if census(path)[:pages].empty?

        yield Nabu::DocumentRef.new(source_id: MANIFEST.id, id: "#{URN_PREFIX}#{KEY}", path: File.expand_path(path),
                                    metadata: { "manuscript" => KEY })
      end

      def discovery_skips(workdir)
        path = zip_path(workdir) or return DiscoverySkips.new
        census = census(path)
        DiscoverySkips.new(
          skipped_by_rule: RULE_NOTES.keys.sum { |klass| census[klass].size },
          unrecognized: census[:strays].size,
          notes: RULE_NOTES.filter_map { |klass, note| "#{census[klass].size} #{note}" unless census[klass].empty? } +
                 census[:other_manuscript].map { |_, label| label }.tally.map { |label, n| "  #{n} × #{label}" } +
                 census[:strays].map { |name| "#{name}: not a member of a known kind" }
        )
      end

      def parse(document_ref)
        census = census(document_ref.path)
        reader = reader_for(document_ref.path)
        document = Nabu::Document.new(
          urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
          title: "Vetālapañcaviṃśati (Newar), Staatsbibliothek zu Berlin, Hs. Or. 6414",
          metadata: metadata_for(census[:pages].size)
        )
        census[:pages].each do |sequence, entry|
          page = PageXmlParser.new.parse_xml(SourceRead.utf8_member(reader, entry, label: document_ref.path),
                                             label: "Vetāla page #{sequence}")
          append_page(document, sequence, page)
        end
        raise Nabu::ParseError, "#{document_ref.id}: no transcribed lines" if document.empty?

        document
      rescue Nabu::ZipReader::Error, Nabu::ValidationError => e
        raise Nabu::ParseError, "#{document_ref.path}: #{e.message}"
      end

      # One zip, md5-verified against the record BETWEEN download and any
      # tree mutation; a 304 replays the stored pin and touches nothing.
      def fetch(workdir, progress: nil, force: false)
        fetch = Nabu::FileFetch.new(url: ZIP_URL, dir: workdir, filename: ZIP_NAME,
                                    attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress)
        fetch.prepare!
        verify_pin!(fetch)
        guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
        fetch.complete!
        notes = fetch.not_modified? ? "not modified (304)" : "md5 pin verified, sha256 #{fetch.sha}"
        Nabu::FetchReport.new(sha: fetch.sha, fetched_at: Time.now,
                              notes: [notes, attic_notes(fetch.atticked)].compact.join("; "))
      rescue Nabu::FileFetch::Error => e
        raise Nabu::FetchError, "pracalit-htr-gt fetch failed into #{workdir}: #{e.message}"
      end

      private

      def zip_path(workdir)
        path = File.join(workdir, ZIP_NAME)
        File.file?(path) ? path : nil
      end

      def reader_for(path)
        @readers ||= {}
        @readers[[path, File.mtime(path)]] ||= SourceRead.zip_file(path)
      end

      def census(path)
        @censuses ||= {}
        @censuses[[path, File.mtime(path)]] ||= build_census(reader_for(path))
      end

      # {pages: [[sequence, entry]] in page order, <rule class>: [...], strays: [names]}.
      def build_census(reader)
        census = { pages: [], strays: [] }.merge(RULE_NOTES.keys.to_h { |klass| [klass, []] })
        reader.entries.each do |entry|
          name = entry.name.b.dup.force_encoding(Encoding::UTF_8).scrub
          next if name.end_with?("/")

          classify(census, name, entry)
        end
        census[:pages].sort_by!(&:first)
        census
      end

      def classify(census, name, entry)
        if (match = VETALA_PAGE.match(name)) then census[:pages] << [match[1], entry]
        elsif (label = OTHER_PAGES.find { |pattern, _| pattern.match?(name) }&.last)
          census[:other_manuscript] << [name, label]
        elsif FURNITURE.match?(name) then census[:archive_furniture] << name
        elsif PAGE_IMAGE.match?(name) then census[:page_image] << name
        elsif DOCUMENT_RECORD.match?(name) then census[:document_record] << name
        else census[:strays] << name
        end
      end

      def metadata_for(page_count)
        {
          "shelfmark" => "Hs. Or. 6414",
          "repository" => "Staatsbibliothek zu Berlin",
          "work" => "Vetālapañcaviṃśati (Newar)",
          "genre" => "tale collection",
          "date" => { "not_before" => 1675, "not_after" => 1675,
                      "raw" => "1675 (the record: \"Newar dating to 1675\") = NS 795/796" },
          "orig_place" => "Nepal",
          "lect_rule" => "nwx: the copying year 1675 inside Middle Newar's band [1500, 1769]",
          "script" => SCRIPT,
          "transcription" => "Transkribus ground truth keyed by hand by Alexander O'Neill (with Felix Otter's " \
                             "unpublished materials), diplomatic, scriptio continua, Unicode Newa",
          "pages" => page_count,
          "zenodo_record" => RECORD
        }
      end

      def append_page(document, sequence, page)
        lines = page.regions.flat_map(&:lines).map { |line| line.text.strip }.reject(&:empty?)
        return if lines.empty?

        text = Normalize.nfc(lines.join("\n"))
        document << Nabu::Passage.new(
          urn: "#{document.urn}:p#{sequence}", language: LANGUAGE, text: text,
          text_normalized: Normalize.search_form(self.class.search_source(text), language: LANGUAGE),
          annotations: { "lines" => lines.size, "image" => page.image_filename, "script" => SCRIPT },
          sequence: document.size
        )
      end

      def verify_pin!(fetch)
        return if fetch.not_modified? || fetch.md5 == @pin

        raise Nabu::FetchError,
              "pracalit-htr-gt: #{ZIP_NAME} misses the record's published md5 (expected #{@pin}, got " \
              "#{fetch.md5}) — read https://zenodo.org/records/#{RECORD} and re-pin ZIP_MD5 only after re-censusing"
      end
    end
  end
end
