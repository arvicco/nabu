# frozen_string_literal: true

require_relative "source_read"
require_relative "../xlsx"
require_relative "../fetch/file_fetch"

module Nabu
  module Adapters
    # The Pathyris Topography Database (Aneta Skalec and Łukasz Mikołaj
    # Suski; Zenodo record 23000789, published 2026-09-27) — the quarters,
    # streets, houses, plots, pigeon-houses, palm groves, temple precinct,
    # fortress and walls of the Ptolemaic town of Pathyris (modern Gebelein,
    # Upper Egypt) as its Greek and Demotic documents name them. Upstream:
    # "a systematic examination of more than 1,500 texts associated with
    # Pathyris (Gebelein) … 82 documents containing relevant topographical
    # information were identified. Every individual reference to a specific
    # location, property, or landmark was entered as a separate database
    # record, resulting in a dataset comprising 374 records." Only places
    # inside the town's peristasis are taken; fields outside it are not.
    #
    # == Upstream's delivery grains (census of the record, 2026-12-13)
    #
    # - Pathyris_Topography_Database.xlsx (207,609 B) — one sheet, one
    #   table: a header row and 374 RECORD rows (then 793 empty formatted
    #   rows, ignored). TAKEN.
    # - Pathyris_Topography_Database.CSV (252,345 B) — the same table in
    #   cp1250, which cannot hold the Demotic transliteration (ȝ, ḥ, ỉ …
    #   arrive as "?"), with multi-line cells splitting rows. REJECTED by
    #   rule (counted in discovery_skips when present; never fetched).
    # - README.txt — the dataset description. REJECTED by rule likewise.
    # Inside the workbook, the cells' hyperlink layer is not read: its
    # targets drift from the visible cell text (C83 shows text/2 but links
    # text/77), and the text carries every Trismegistos link it means.
    #
    # == The documents: one per Trismegistos text
    #
    #   urn:nabu:pathyris-topography:tm<TM number>        e.g. …:tm302
    #   urn:nabu:pathyris-topography:tm<TM number>:<record>  e.g. …:tm302:1
    #
    # The "Inventory number" is upstream's <document>.<record> (1.1 … 82.n);
    # each document number carries exactly one Trismegistos text (82 ↔ 82,
    # checked loudly: two TM numbers in one document, or one TM number in
    # two, is a ParseError). One record (73.2) leaves its TM link blank and
    # joins its document by the number. The document title is the
    # "Document" edition string as first written (spelling variants across
    # rows — "P. BM EA 10518" / "P. BM. EA 10518" — ride in "documents").
    #
    # Inventory numbers are xlsx strings except one stored as a float,
    # 5.0999999999999996: a value with more than three decimals is rounded
    # back to two ("5.1"); a written two-digit record ("61.10") is kept as
    # written. The record part is the passage suffix; a collision inside a
    # document is a ParseError.
    #
    # == The passages: one per record
    #
    # Text = the "Original term" verbatim — the Greek, or the Demotic in
    # Egyptological transliteration, with the edition's line reference
    # ("1–4: …", "(Demotic) 5: …; (Greek) 2: …"). Annotations: the English
    # "translation" (the TranslationKeys layer; a blank cell mints nothing),
    # the record's "location" in the town (its quarter, the tainia, the
    # temple enclosure, the fortress; upstream's "Not given" is an absence
    # and mints nothing), its "category" (the feature, with the document's
    # transaction in brackets: "House (sale)", "Vacant plot (neighbour)"),
    # "additional_information" (dimensions, prices, bibliography), "tags",
    # the Trismegistos person, place, archive and text ids every cell cites
    # ("tm_persons", "tm_places", "tm_archives", "tm_texts"), upstream's
    # "language_label", and the record's creator and edit dates.
    #
    # == Language, per record
    #
    # The excerpt's script decides: Greek letters only → grc; Egyptological
    # transliteration only → egy-Egyd (the Demotic held in Latin
    # transliteration — the papyri-ddbdp and elephantine code); both (13
    # bilingual excerpts quoting the Demotic and the Greek version) →
    # egy-Egyd, upstream's first-named language, with "languages" naming
    # both. The document's language is its label's first-named one
    # ("Demotic + Greek" → egy-Egyd).
    #
    # == Mined axes
    #
    # - Date: upstream's typed date_from/date_to (ISO, signed: "-0120-10-02")
    #   → the signed-year envelope, on every document; the "Date" label
    #   ("BC 120 Oct 2", "BC 155 Dec 19? BC 144 Dec 16?") rides raw. Day
    #   and month stay in the raw label and the verbatim ISO bounds.
    # - Place: Pathyris, every document — the dataset's own scope (the
    #   town inside its peristasis) — with Trismegistos Geo 1628 (Pathyris,
    #   Gebelein) as the ref. The per-record quarter rides "location", the
    #   document's quarters "locations"; the TM place ids each record cites
    #   ride "tm_places" verbatim (one cites a Hermonthis quarter, 11366,
    #   for Pathyris' northern quarter — kept as upstream wrote it).
    # - Kind: the transactions named in the categories' brackets (sale,
    #   testament, division, lease, guarantee, oath) → the "genre" facet,
    #   folded in config/kind_map.yml; "neighbour" is a role, not a
    #   transaction, and mints nothing. A document whose records name no
    #   transaction (quarters, streets only) carries no genre.
    #
    # == Reconciliation (whole-file dry parse of the pinned download, 2026-12-13)
    #
    # 374 records → 82 documents = upstream's "82 documents" and "374
    # records" exactly; passages grc 206 · egy-Egyd 168 (13 bilingual); 82
    # dated, 82 placed; CSV and README skipped by rule when present.
    #
    # == Licence
    #
    # The Zenodo record: license "cc-by-4.0" (Creative Commons Attribution
    # 4.0 International) → attribution; the files state no other terms.
    #
    # == fetch
    #
    # One FileFetch of the record's xlsx, sha256-pinned and verified BEFORE
    # the tree mutates (Zenodo md5 a646de2aed0970efc72f05f1fad6fff6 matched
    # at pin time). A new version is a new Zenodo record → a re-pin.
    class PathyrisTopography < Nabu::Adapter
      SLUG = "pathyris-topography"
      RECORD_URL = "https://zenodo.org/records/23000789"
      DATABASE_URL = "https://db.pathyris.iksio.pan.pl/"
      FILENAME = "Pathyris_Topography_Database.xlsx"
      FILE_URL = "https://zenodo.org/api/records/23000789/files/Pathyris_Topography_Database.xlsx/content"
      FILE_SHA256 = "cc22a2c7908df89dd662b69ff170c4562dc93b3ed0889333861471a304705d5a"
      URN_PREFIX = "urn:nabu:pathyris-topography:"
      # The record's other files — rejected grains (class comment).
      REJECTED = {
        "Pathyris_Topography_Database.CSV" => "the same table in cp1250, which destroys the Demotic " \
                                              "transliteration; the xlsx is read instead",
        "README.txt" => "the dataset description, not a record"
      }.freeze

      COLUMNS = {
        inventory: "Inventory number", document: "Document", tm: "TM link", date: "Date",
        from: "date_from", to: "date_to", language: "Language", location: "Location",
        original: "Original term", translation: "Translation", category: "Category",
        info: "Additional information", tags: "Tags", creator: "Creator's name",
        created: "Date of creation", modified: "Date of modification"
      }.freeze

      LANGUAGES = { "Demotic" => "egy-Egyd", "Greek" => "grc" }.freeze
      DEMOTIC = "egy-Egyd"
      GREEK = "grc"
      # Letters only the Egyptological transliteration uses.
      TRANSLIT = /[ȝꜣʿꜥḥḤḫḪẖỉỈṯḏḎšŠṱḳ]/
      NO_LOCATION = "Not given"
      TRANSACTIONS = %w[sale testament division lease guarantee oath].freeze
      TM_LINK = %r{(?:https?://)?www\.trismegistos\.org/(text|person|place|archive|georef)/(\d+)}
      ISO = /\A(-?)(\d{4})-\d\d-\d\d\z/

      PLACE = {
        "ancient" => "Pathyris", "modern" => "Gebelein",
        "ref" => "https://www.trismegistos.org/place/1628"
      }.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Pathyris Topography Database — quarters, streets and houses of Ptolemaic Pathyris " \
              "in Greek and Demotic documents",
        license: "CC BY 4.0 — the Zenodo record (#{RECORD_URL}): license cc-by-4.0 (Creative Commons " \
                 "Attribution 4.0 International); the files state no other terms",
        license_class: "attribution",
        upstream_url: RECORD_URL,
        parser_family: "pathyris-xlsx",
        credit: "Aneta Skalec and Łukasz Mikołaj Suski, Pathyris Topography Database (2026), " \
                "doi:10.5281/zenodo.23000789, CC BY 4.0 — Ptolemaic Pathyris Project " \
                "(NCN Polonez Bis 2, 2022/45/P/HS3/01807)"
      )

      Record = Data.define(:number, :record, :row)
      private_constant :Record

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: FILENAME, zip_url: FILE_URL, metadata_url: nil,
          state_subdir: "", state_file: Nabu::FileFetch::STATE_FILE
        )]
      end

      # +file_sha256+ exists for the WebMock'd fetch tests.
      def initialize(file_sha256: FILE_SHA256)
        super()
        @file_sha256 = file_sha256
        @documents = {}
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = workbook(workdir) or return
        documents(path).each do |urn, document|
          block.call(Nabu::DocumentRef.new(source_id: SLUG, id: urn, path: path,
                                           metadata: { "pathyris_document" => document.fetch(:number) }))
        end
      end

      def discovery_skips(workdir)
        rejected = REJECTED.select { |name, _| File.file?(File.join(workdir, name)) }
        notes = rejected.map { |name, why| "#{name}: skipped by rule — #{why}" }
        unknown = strays(workdir)
        notes.concat(unknown.map { |rel| "#{rel}: not a file of the Pathyris record — unrecognized, review" })
        DiscoverySkips.new(skipped_by_rule: rejected.size, unrecognized: unknown.size, notes: notes)
      end

      def parse(document_ref)
        document = documents(document_ref.path)[document_ref.id] or
          raise ParseError, "#{document_ref.path}: #{document_ref.id} not found"

        build(document_ref, document)
      end

      def fetch(workdir, progress: nil, force: false)
        fetch = FileFetch.new(url: FILE_URL, dir: workdir, filename: FILENAME,
                              attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress)
        fetch.prepare!
        verify_pin!(fetch)
        guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
        fetch.complete!
        FetchReport.new(sha: fetch.sha, fetched_at: Time.now, notes: attic_notes(fetch.atticked))
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "#{SLUG} fetch failed into #{workdir}: #{e.message}"
      end

      private

      # -- the workbook ----------------------------------------------------------

      def workbook(workdir)
        path = File.expand_path(File.join(workdir, FILENAME))
        File.file?(path) ? path : nil
      end

      def strays(workdir)
        return [] unless File.directory?(workdir)

        Dir.glob("**/*", File::FNM_DOTMATCH, base: workdir).sort.select do |rel|
          next false unless File.file?(File.join(workdir, rel))
          next false if rel == FILENAME || REJECTED.key?(rel) || File.basename(rel) == Nabu::FileFetch::STATE_FILE

          !rel.start_with?("#{ATTIC_DIRNAME}/")
        end
      end

      # { urn => { number:, tm:, records: [Record] } } in sheet order, cached.
      def documents(path)
        @documents[path] ||= read_documents(path)
      end

      def read_documents(path)
        rows = Nabu::Xlsx.rows(path)
        names = rows.fetch(0) { raise ParseError, "#{path}: the sheet has no header row" }.map { |n| n.to_s.strip }
        missing = COLUMNS.values - names
        raise ParseError, "#{path}: missing column(s) #{missing.join(', ')} — the schema drifted" unless missing.empty?

        records = rows.drop(1).filter_map do |row|
          next if row.compact.all? { |value| value.strip.empty? }

          record_of(path, names.each_with_index.to_h { |name, i| [name, row[i]] })
        end
        group(path, records)
      rescue Nabu::Xlsx::Error => e
        raise ParseError, "#{path}: #{e.message}"
      end

      def record_of(path, row)
        inventory = inventory(row[COLUMNS.fetch(:inventory)])
        number, record = inventory.split(".", 2)
        unless number&.match?(/\A\d+\z/) && record&.match?(/\A\d+\z/)
          raise ParseError, "#{path}: unreadable inventory number #{row[COLUMNS.fetch(:inventory)].inspect}"
        end

        Record.new(number: number, record: record, row: row.merge(COLUMNS.fetch(:inventory) => inventory))
      end

      # "1.1" stays; the float artefact "5.0999999999999996" → "5.1".
      def inventory(value)
        text = value.to_s.strip
        return text unless text.match?(/\A\d+\.\d{4,}\z/)

        format("%.2f", Float(text)).sub(/0\z/, "")
      end

      def group(path, records)
        by_number = records.group_by(&:number)
        out = {}
        by_number.each do |number, rows|
          tm = tm_of(path, number, rows)
          urn = "#{URN_PREFIX}tm#{tm}"
          raise ParseError, "#{path}: TM #{tm} carried by documents #{out[urn][:number]} and #{number}" if out.key?(urn)

          suffixes = rows.map(&:record)
          dup = suffixes.find { |s| suffixes.count(s) > 1 }
          raise ParseError, "#{path}: record #{number}.#{dup} recurs" if dup

          out[urn] = { number: number, tm: tm, records: rows }
        end
        out
      end

      def tm_of(path, number, rows)
        ids = rows.filter_map do |rec|
          rec.row[COLUMNS.fetch(:tm)].to_s.strip[%r{trismegistos\.org/text/(\d+)\z}, 1]
        end.uniq
        return ids.first if ids.size == 1

        raise ParseError, "#{path}: document #{number} carries #{ids.empty? ? 'no' : ids.join(' and ')} TM text link"
      end

      # -- the document ----------------------------------------------------------

      def build(document_ref, document)
        records = document.fetch(:records)
        first = records.first.row
        label = cell(first, :language).to_s
        language = LANGUAGES.fetch(label.split("+").first.to_s.strip) do
          raise ParseError, "#{document_ref.id}: unknown language label #{label.inspect}"
        end
        doc = Nabu::Document.new(urn: document_ref.id, language: language, title: cell(first, :document),
                                 canonical_path: document_ref.path,
                                 metadata: document_metadata(document, records))
        records.each_with_index do |rec, sequence|
          text = cell(rec.row, :original) or
            raise ParseError, "#{document_ref.id}: record #{rec.number}.#{rec.record} has no original term"
          own = cell(rec.row, :language) || label
          doc << Nabu::Passage.new(urn: "#{document_ref.id}:#{rec.record}", language: passage_language(text, own),
                                   text: text, annotations: annotations(rec, text, own), sequence: sequence)
        end
        doc
      end

      def document_metadata(document, records)
        rows = records.map(&:row)
        metadata = {
          "pathyris_document" => document.fetch(:number),
          "tm_number" => document.fetch(:tm),
          "tm_text" => "https://www.trismegistos.org/text/#{document.fetch(:tm)}",
          "documents" => distinct(rows, :document),
          "language_label" => distinct(rows, :language).join(" | "),
          "locations" => distinct(rows, :location) - [NO_LOCATION],
          "archives" => rows.flat_map { |row| links(row, "archive") }.uniq
                            .map { |id| "https://www.trismegistos.org/archive/#{id}" },
          "record_count" => rows.size,
          "date" => date_of(rows),
          "date_from" => cell(rows.first, :from),
          "date_to" => cell(rows.first, :to),
          "place" => PLACE.dup,
          "upstream_url" => RECORD_URL,
          "database_url" => DATABASE_URL
        }
        transactions = rows.flat_map { |row| transactions(cell(row, :category)) }.uniq
        metadata["facets"] = { "genre" => { "value" => transactions.join(" | ") } } unless transactions.empty?
        metadata.reject { |_, value| value.nil? || value == [] || value == "" }
      end

      # The categories' bracketed transactions, in TRANSACTIONS' vocabulary:
      # "Pigeon-house (testament), Courtyard (testament)" → ["testament"].
      def transactions(category)
        category.to_s.scan(/\(([^)]*)\)/).flatten.map { |t| t.strip.downcase } & TRANSACTIONS
      end

      # Upstream's typed bounds → signed years; every row of a document
      # carries the same date (a disagreement is loud).
      def date_of(rows)
        spans = rows.map { |row| [year(cell(row, :from)), year(cell(row, :to)), cell(row, :date)] }.uniq
        raise ParseError, "dates disagree inside one document: #{spans.inspect}" if spans.size > 1

        not_before, not_after, raw = spans.first
        return nil if not_before.nil? && not_after.nil?

        { "not_before" => not_before, "not_after" => not_after, "raw" => raw }.compact
      end

      def year(iso)
        match = iso.to_s.match(ISO) or return nil
        value = Integer(match[2], 10)
        match[1] == "-" ? -value : value
      end

      # -- one record ------------------------------------------------------------

      def passage_language(text, label)
        greek = text.match?(/\p{Greek}/)
        demotic = text.match?(TRANSLIT)
        return GREEK if greek && !demotic
        return DEMOTIC if demotic

        LANGUAGES.fetch(label.split("+").first.to_s.strip) do
          raise ParseError, "unknown language label #{label.inspect}"
        end
      end

      def annotations(rec, text, label)
        row = rec.row
        notes = { "inventory" => row[COLUMNS.fetch(:inventory)] }
        notes["languages"] = [DEMOTIC, GREEK] if text.match?(/\p{Greek}/) && text.match?(TRANSLIT)
        notes["translation"] = cell(row, :translation)
        location = cell(row, :location)
        notes["location"] = location unless location == NO_LOCATION
        notes["category"] = cell(row, :category)
        notes["additional_information"] = cell(row, :info)
        tags = cell(row, :tags).to_s.split(/\s*,\s*/).map(&:strip).reject(&:empty?)
        notes["tags"] = tags
        %w[person place archive text].each { |kind| notes["tm_#{kind}s"] = links(row, kind) }
        notes["language_label"] = label
        notes["creator"] = cell(row, :creator)
        notes["created"] = cell(row, :created)
        notes["modified"] = cell(row, :modified)
        notes.reject { |_, value| value.nil? || value == [] || (value.is_a?(String) && !value.match?(/\S/)) }
      end

      # The Trismegistos ids of one kind cited anywhere in the record's
      # text cells (the TM link column excepted — the document holds it).
      def links(row, kind)
        cells = %i[original translation info tags].map { |key| row[COLUMNS.fetch(key)].to_s }
        cells.flat_map { |text| text.scan(TM_LINK) }.filter_map { |k, id| id if k == kind }.uniq
      end

      # -- small helpers ---------------------------------------------------------

      def cell(row, key)
        value = row[COLUMNS.fetch(key)].to_s.strip
        value.empty? ? nil : nfc(value)
      end

      def distinct(rows, key)
        rows.filter_map { |row| cell(row, key) }.uniq
      end

      def nfc(text)
        SourceRead.nfc(text, language: nil, source: SLUG)
      end

      def verify_pin!(fetch)
        return if fetch.sha == @file_sha256

        raise Nabu::FetchError,
              "#{SLUG}: #{FILENAME} drifted — fetched sha256 #{fetch.sha} != pinned #{@file_sha256}; " \
              "review #{RECORD_URL} and re-pin (owner decision)"
      end
    end
  end
end
