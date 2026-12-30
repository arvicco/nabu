# frozen_string_literal: true

require_relative "page_xml_parser"
require_relative "../fetch/file_fetch"
require_relative "../zip_reader"

module Nabu
  module Adapters
    # antwerp-deeds — "The Little Hands of Antwerp: Unsupervised Writer
    # Identification in a Visual Corpus of Vernacular Aldermen Deeds (ca.
    # 1300-1350) — code, data and model", Mike Kestemont, Jan Burgers, Bram
    # Caers, Godfried Croenen, Els De Paermentier, Jeroen Deploige, Gernot A.
    # Fink, Tim Raven, Remco Sleiderink, Caroline Vandyck, Malamatenia
    # Vlachou Efstathiou, Georg Vogeler and Robin Waeytens; Zenodo record
    # 23840544 (DOI 10.5281/zenodo.23840544, v1.0.1, 2026-10-31). The deeds
    # of the aldermen (schepenen) of Antwerp written in Middle Dutch between
    # 1300 and 1357: sales, rents, annuities and gifts to the city's
    # hospitals and churches, each opening "Wi … scepenen in Antwerpen maken
    # cond …" and closing with its dating clause. The Gysseling corpus stops
    # at 1300; these continue the Brabant charter record into the fourteenth
    # century.
    #
    # == What the text is (the record and its code README, read 2026-12-30)
    #
    # Transkribus transcriptions made with the project's own model, "Hand of
    # Antwerp v10 (Transkribus model ID 545597; Middle Dutch; 2.62% character
    # error rate on its validation set)". The deposit does not say which
    # deeds were corrected by hand. Most read as careful diplomatic
    # transcriptions: abbreviation marks kept as written (en̄, scepenē,
    # Antwʼpen, ꝓchie), line ends and line-end hyphens as on the parchment,
    # "unclear" tags on doubtful readings. But the damaged deeds read as
    # uncorrected machine output ("indeaetteleke Janne", "@nhen"); upstream's
    # own data/exclude.txt (in the record's code archive) lists eight of them
    # as "excluded from clustering (e.g. damaged/illegible deeds)". They are
    # kept and marked "upstream_excluded" (EXCLUDED). The lines are taken
    # exactly as given, nothing cleaned.
    #
    # == Delivery grains (the record's eight files, censused 2026-12-30)
    #
    # ACCEPTED: transcriptions.zip (2,589,256 B), the one text artifact. It
    # holds 940 members: deeds-page/deeds-page/<id>.xml (470 PAGE 2013 pages,
    # one per deed image) and deeds-txt/deeds-txt/<id>.txt (470 plain-text
    # extractions of the same lines, made by the code's 04-linguistic
    # notebook). The .txt files carry no region or line grain and are
    # skipped by rule; so is a page with no line text (one: 0468, a blank
    # transcription whose .txt is empty too). Never fetched: images-deeds.zip
    # and images-flanders.zip (the photographs, 2.3 and 1.5 GB), the ViT
    # checkpoint, the embeddings, the clustering spreadsheet, the UMAP page
    # and the code archive — none is text.
    #
    # == Identity: document = deed
    #
    # urn:nabu:antwerp-deeds:<id>, upstream's file stem verbatim:
    # NNNN_DD_MM_YYYY-NN — a running number, the deed's day, month and year
    # (XX where the day and month are not known; four deeds), and a counter
    # for deeds of the same day. One page per deed. Passages: one per text
    # region in reading order, cited r<n>, its lines joined by line breaks
    # (the cometa prose-regions rule — a deed is running prose, its lines
    # are the scribe's, not the sentence's). 469 deeds have one region, one
    # has two. A blank line mints nothing.
    #
    # Search form (conventions §9): text_normalized is minted over
    # ::search_source — a hyphen at a line end joins the two halves
    # ("vier-\ntech" → "viertech"), other breaks become spaces.
    #
    # == Reconciliation (the full zip, 2026-12-30)
    #
    # 470 pages = the record's "470 deeds" (desk census; 0001–0470) → 469
    # documents + 1 blank page skipped by rule; 470 .txt members skipped by
    # rule; 0 unrecognized. 470 passages, 120,228 whitespace tokens — deed
    # for deed exactly the token count of upstream's .txt exports (the
    # desk's "~120k words").
    #
    # == Axes
    #
    # Language dum (Middle Dutch, the registry anchor; 1300–1357 sits inside
    # its band). Date: the file name's day, month and year, as "date"
    # (:structured, no class — the deed's own date) and "date_iso" when the
    # day is known. The file names give the year in the modern style: deed
    # 0005 dates itself "M . CCC . en viertech op onser vrouwen avont ter
    # lichtmissen" (the eve of Candlemas 1340 in the Brabant Easter style)
    # and is filed 01_02_1341; deed 0001, "M . CCC . een ende dertech in
    # jaersdaghe", is filed 01_01_1332. Place: Antwerp for every deed — the
    # record names the corpus as Antwerp's aldermen's deeds, and the issuing
    # formula names the aldermen "scepenen in Antwerpen" (446 of the 470
    # transcriptions spell the town out; the rest abbreviate it or are
    # damaged). Kind legal (kind_map source_kind).
    #
    # == License (read first-hand 2026-12-30)
    #
    # The record's license field is cc-by-4.0, and its description:
    # "Licensed under CC BY 4.0, with two exceptions" — the deed images
    # (Public Domain Mark) and the pretraining code (Apache 2.0); neither is
    # fetched. → attribution.
    class AntwerpDeeds < Nabu::Adapter
      LANGUAGE = "dum"
      URN_PREFIX = "urn:nabu:antwerp-deeds:"
      RECORD = "23840544"
      DOI = "10.5281/zenodo.23840544"
      ZIP_NAME = "transcriptions.zip"
      ZIP_URL = "https://zenodo.org/api/records/#{RECORD}/files/#{ZIP_NAME}/content".freeze
      # The record's own published checksum (2026-12-30 download).
      ZIP_MD5 = "5af28c755acd17eee8bcdaaa188d4fed"

      PLACE = "Antwerp"
      TRANSCRIPTION = "Transkribus HTR with the project's model Hand of Antwerp v10 (CER 2.62% on its " \
                      "validation set); diplomatic, abbreviation marks kept; the deposit does not say " \
                      "which deeds were corrected by hand"

      PAGE_MEMBER = %r{\Adeeds-page/deeds-page/((\d{4})_(\d{2}|XX)_(\d{2}|XX)_(\d{4})-(\d{2}))\.xml\z}
      TEXT_MEMBER = %r{\Adeeds-txt/deeds-txt/\d{4}_(?:\d{2}|XX)_(?:\d{2}|XX)_\d{4}-\d{2}\.txt\z}
      LINE_TEXT = %r{<Unicode>[^<]*\S[^<]*</Unicode>}

      # Upstream's data/exclude.txt (little-hands-code.zip, v1.0.1), verbatim:
      # the deeds left out of the writer clustering, "e.g. damaged/illegible".
      EXCLUDED = %w[15_01_1335-01 XX_XX_1348-01 22_02_1331-01 12_01_1339-01 15_10_1319-01
                    13_08_1337-01 XX_XX_1347-01 18_05_1349-01].freeze
      EXCLUDED_NOTE = "on upstream's exclusion list (data/exclude.txt: damaged or illegible deeds, " \
                      "left out of the writer clustering)"

      MONTHS = %w[January February March April May June July August September October November
                  December].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "antwerp-deeds",
        name: "The Little Hands of Antwerp — Middle Dutch aldermen's deeds of Antwerp, 1300–1357",
        license: "CC BY 4.0 — the Zenodo record's license field (cc-by-4.0), read 2026-12-30; the deed " \
                 "images (Public Domain Mark) are not ingested. Cite: Kestemont, M., Burgers, J., Caers, " \
                 "B. et al. (2026): The Little Hands of Antwerp — code, data and model, v1.0.1, " \
                 "https://zenodo.org/records/23840544, doi:10.5281/zenodo.23840544.",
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

      # The search derivation (conventions §9): a line-end hyphen joins the
      # word's halves, every other line break reads as a space.
      def self.search_source(text) = text.gsub("-\n", "").tr("\n", " ")

      # +pin+ overrides the zip's md5 (tests; a re-pin on a new record version).
      def initialize(pin: ZIP_MD5)
        super()
        @pin = pin
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = zip_path(workdir) or return
        census(path)[:deeds].map do |id, _entry|
          Nabu::DocumentRef.new(source_id: MANIFEST.id, id: "#{URN_PREFIX}#{id}",
                                path: File.expand_path(path), metadata: { "deed" => id })
        end.each(&block)
      end

      def discovery_skips(workdir)
        path = zip_path(workdir) or return DiscoverySkips.new
        census = census(path)
        DiscoverySkips.new(
          skipped_by_rule: census[:exports].size + census[:blank].size, unrecognized: census[:strays].size,
          notes: census[:exports].map { |name| "#{name}: plain-text export of a deed page (no line grain)" } +
                 census[:blank].map { |name| "#{name}: no transcribed text on the page" } +
                 census[:strays].map { |name| "#{name}: not a deed page" }
        )
      end

      def parse(document_ref)
        id = document_ref.metadata.fetch("deed")
        entry = census(document_ref.path)[:deeds].to_h.fetch(id)
        page = PageXmlParser.new.parse_xml(SourceRead.utf8_member(reader_for(document_ref.path), entry,
                                                                  label: document_ref.path),
                                           label: "deed #{id}")
        date = self.class.date_of(id)
        document = Nabu::Document.new(
          urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
          title: "#{PLACE}, aldermen's deed, #{date[:title]}",
          metadata: metadata_for(id, page, date)
        )
        append_regions(document, page)
        raise Nabu::ParseError, "#{document_ref.id}: no transcribed lines" if document.empty?

        document
      rescue Nabu::ZipReader::Error, Nabu::ValidationError => e
        raise Nabu::ParseError, "#{document_ref.path}: #{e.message}"
      end

      # The deed's date from its file stem: {date:, iso:, title:}.
      def self.date_of(id)
        match = PAGE_MEMBER.match("deeds-page/deeds-page/#{id}.xml") or
          raise Nabu::ParseError, "#{id}: not a deed id"
        _, _, day, month, year, = match.captures
        year = Integer(year, 10)
        if day == "XX" || month == "XX"
          return { date: { "not_before" => year, "not_after" => year, "raw" => year.to_s },
                   iso: nil, title: year.to_s }
        end

        iso = format("%<y>04d-%<m>s-%<d>s", y: year, m: month, d: day)
        { date: { "not_before" => year, "not_after" => year, "raw" => iso }, iso: iso,
          title: "#{Integer(day, 10)} #{MONTHS.fetch(Integer(month, 10) - 1)} #{year}" }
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
        raise Nabu::FetchError, "antwerp-deeds fetch failed into #{workdir}: #{e.message}"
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

      # {deeds: [[id, entry], …] in id order, exports:, blank:, strays: [names]}.
      def census(path)
        @censuses ||= {}
        @censuses[[path, File.mtime(path)]] ||= build_census(path, reader_for(path))
      end

      def build_census(path, reader)
        deeds = []
        exports = []
        blank = []
        strays = []
        reader.entries.each do |entry|
          name = entry.name.dup.force_encoding(Encoding::UTF_8)
          next if name.end_with?("/")

          if (match = PAGE_MEMBER.match(name))
            xml = SourceRead.utf8_member(reader, entry, label: path)
            xml.match?(LINE_TEXT) ? deeds << [match[1], entry] : blank << name
          elsif TEXT_MEMBER.match?(name)
            exports << name
          else
            strays << name
          end
        end
        { deeds: deeds.sort_by(&:first), exports: exports.sort, blank: blank.sort, strays: strays.sort }
      end

      def metadata_for(id, page, date)
        short = id.sub(/\A\d{4}_/, "")
        {
          "upstream_id" => id,
          "image" => page.image_filename,
          "date" => date[:date],
          "date_iso" => date[:iso],
          "orig_place" => PLACE,
          "upstream_excluded" => (EXCLUDED_NOTE if EXCLUDED.include?(short)),
          "transcription" => TRANSCRIPTION,
          "zenodo_record" => RECORD,
          "doi" => DOI
        }.compact
      end

      def append_regions(document, page)
        page.regions.each_with_index do |region, ordinal|
          lines = region.lines.reject { |line| line.text.strip.empty? }
          next if lines.empty?

          annotations = { "region_id" => region.id, "lines" => lines.size }
          unclear = lines.flat_map(&:spans).select { |span| span.tag == "unclear" }.map(&:form)
          annotations["unclear"] = unclear unless unclear.empty?
          append(document, "r#{ordinal + 1}", lines.map(&:text).join("\n"), annotations)
        end
      end

      def append(document, citation, text, annotations)
        text = Normalize.nfc(text)
        urn = "#{document.urn}:#{citation}"
        document << Nabu::Passage.new(
          urn: urn, language: LANGUAGE, text: text,
          text_normalized: Normalize.passage_form(self.class.search_source(text), language: LANGUAGE, urn: urn),
          annotations: annotations, sequence: document.size
        )
      end

      def verify_pin!(fetch)
        return if fetch.not_modified? || fetch.md5 == @pin

        raise Nabu::FetchError,
              "antwerp-deeds: #{ZIP_NAME} misses the record's published md5 (expected #{@pin}, got " \
              "#{fetch.md5}) — Zenodo files are immutable, so this is corruption or a new record " \
              "version; read https://doi.org/#{DOI} and re-pin ZIP_MD5 only after re-censusing"
      end
    end
  end
end
