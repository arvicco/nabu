# frozen_string_literal: true

require_relative "manroto_parser"
require_relative "manroto_dates"
require_relative "../fetch/file_fetch"

module Nabu
  module Adapters
    # MANROTO — the Manchu Studies Group's romanized transliteration of the
    # Manbun rōtō (滿文老檔, Manwen laodang), the Old Manchu Archive: the
    # Qing founders' own chancery record in Manchu, 1607–1636 — Nurhaci's
    # campaigns and edicts, Hong Taiji's Tiancong years, the first year of
    # Chongde. The whole archive (180 fascicles) in romanized Manchu, shared
    # by its makers with Mark Elliott and published by the Manchu Studies
    # Group as one text file. A composition of
    # the manroto-lines family (ManrotoParser) and the record-date reader
    # (ManrotoDates); the adapter owns identity, dating and the fetch.
    #
    # == Identity and grain
    #
    #   document urn  urn:nabu:manroto:<reign>.<fascicle>   taizu.01 … taizu.81,
    #                                                       tiancong.01 … .61,
    #                                                       chongde.01 … .38
    #   passage urn   <document-urn>:<locator>              the record's first
    #                                                       line's nine-digit
    #                                                       locator
    #
    # The fascicle (冊) is the archive's own volume — the file's locator
    # names it on every line and each opens with the archive's heading —
    # and the record ("# ", most dated in their opening clause) is the
    # passage: one per record, plus the heading block that opens a
    # fascicle. The locator is upstream's own citation (reign, fascicle,
    # page, line), kept verbatim even where it is out of sequence
    # (150000001, 243000001, 306069501 — page numbers mistyped upstream).
    #
    # == Dating
    #
    # Every record whose opening clause states a date carries it as
    # "entry_date" (ManrotoDates: the clause raw, the Gregorian year its
    # sexagenary or regnal year names, the Manchu month, leap flag and
    # day). The document carries the fascicle's year envelope (:structured
    # lane, no class — the archive is the record of its own days): the
    # records are in chronological order within a reign, so a fascicle's
    # records lie between the year in force when it opens (the last year a
    # record stated before it; the reign part's first year before any) and
    # the next year any record states after it (the reign part's last year
    # when none follows). Reign parts as the file supports them: Taizu
    # 1607–1626 (the first record narrates the battle of the sheep year,
    # 丁未, 1607; Nurhaci died in 1626), Tiancong 1627–1632 (the latest
    # Tiancong year the records name is the sixth, 壬申 1632), Chongde 1636
    # (every Chongde year the fascicles name is the first, 丙子). Years are
    # the Gregorian years in which the Manchu years begin (ManrotoDates).
    #
    # == Reconciliation (dry parse of the whole file, 2026-12-13)
    #
    # 180 documents (81 Taizu · 61 Tiancong · 38 Chongde — the census
    # 2026-12-10 counted the same) / 3,809 passages (3,630 records + 179
    # heading blocks; fascicle 243 opens on a record) over all 38,803
    # lines, 223 of them overflow lines joined to the line before;
    # 409,395 space-separated tokens (the census's ~409,400 words), 396,960
    # of them Manchu words (the rest record marks, page turns, lacunae).
    # 1,768 records state a date in their opening clause (45 a year, 234 a
    # month, 1,688 a day). 0 skipped: the file is the one grain upstream
    # serves (the landing page links it; the English translation beside it
    # is a separate publication under its own terms).
    #
    # == Fetch and license
    #
    # One file GET (FileFetch) under a hard sha256 pin, verified between
    # download and any tree mutation; the file's Last-Modified is
    # 2026-03-16; the file itself is served to a plain client. The landing
    # page (manchustudiesgroup.org, "Transliteration of the Manbun rōtō")
    # says the transliteration was "shared with Mark Elliott on a CD, with
    # no copyright restrictions" and "We now make this .txt document
    # available to all researchers in Manchu Studies" (read 2026-12-10; on
    # 2026-12-13 the page answered a non-browser client with a bot
    # challenge and was not re-read) → open. The text itself is the Qing
    # court's own record of 1607–1636.
    class Manroto < Nabu::Adapter
      SLUG = "manroto"
      LANGUAGE = "mnc"
      URN_PREFIX = "urn:nabu:manroto:"
      FILE = "MANROTO.txt"
      FILE_URL = "https://www.manchustudiesgroup.org/wp-content/uploads/2026/03/MANROTO.txt"
      LANDING_URL = "https://www.manchustudiesgroup.org/translations/lao-manwen-dang/" \
                    "transliteration-of-the-manbun-roto/"
      # The file as read 2026-12-13 (2,838,445 bytes, 38,803 lines).
      FILE_SHA256 = "801ebead2309d44c5030bd9617a6ab5a625ea273a5d8c9974afad240e7e12dca"

      # The file's reign digit → the urn segment, the title's name, and the
      # years the reign part covers (see Dating).
      REIGNS = {
        1 => { key: "taizu", name: "Taizu (太祖)", span: [1607, 1626] },
        2 => { key: "tiancong", name: "Taizong, Tiancong (天聰)", span: [1627, 1632] },
        3 => { key: "chongde", name: "Taizong, Chongde (崇德)", span: [1636, 1636] }
      }.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "MANROTO — the Manbun rōtō (滿文老檔) in romanized Manchu",
        license: "No copyright restrictions: the transliteration was \"shared with Mark Elliott on a CD, " \
                 "with no copyright restrictions\" and is made \"available to all researchers in Manchu " \
                 "Studies\" (Manchu Studies Group landing page, read 2026-12-10); credit the Manchu " \
                 "Studies Group",
        license_class: "open",
        upstream_url: LANDING_URL,
        parser_family: "manroto-lines",
        credit: "Manbun rōtō transliteration (MANROTO), published by the Manchu Studies Group " \
                "(manchustudiesgroup.org)."
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: FILE, zip_url: FILE_URL, metadata_url: nil,
          state_subdir: "", state_file: Nabu::FileFetch::STATE_FILE
        )]
      end

      # +pin+ overrides the file sha (tests; a future re-pin drill).
      def initialize(pin: FILE_SHA256)
        super()
        @pin = pin
        @parsed = {}
      end

      # One ref per fascicle, in file order. Discover reads the file once
      # (shared with every parse through the memo).
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = File.join(workdir, FILE)
        return unless File.file?(path)

        archive(File.expand_path(path))[:fascicles].each_value do |fascicle|
          yield Nabu::DocumentRef.new(source_id: SLUG, id: self.class.urn_for(fascicle),
                                      path: File.expand_path(path),
                                      metadata: { "fascicle" => fascicle_code(fascicle) })
        end
      end

      def self.urn_for(fascicle)
        "#{URN_PREFIX}#{REIGNS.fetch(fascicle.reign)[:key]}.#{format('%02d', fascicle.number)}"
      end

      def parse(document_ref)
        archive = archive(document_ref.path)
        code = document_ref.metadata.fetch("fascicle")
        fascicle = archive[:fascicles].fetch(code) do
          raise ParseError, "#{document_ref.path}: no fascicle #{code}"
        end
        reign = REIGNS.fetch(fascicle.reign)
        document = Nabu::Document.new(
          urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
          title: "Manbun rōtō — #{reign[:name]}, fascicle #{fascicle.number}",
          metadata: metadata(fascicle, reign, archive[:envelopes].fetch(code))
        )
        fascicle.records.each_with_index { |record, index| document << passage(document_ref.id, index, record) }
        document
      rescue Nabu::ValidationError => e
        raise ParseError, "#{document_ref.path}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        # The host answers an unnamed library client with 403 and the
        # house client name with the file: the request names its client.
        fetch = Nabu::FileFetch.new(url: FILE_URL, dir: workdir, filename: FILE,
                                    attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress,
                                    headers: { "User-Agent" => Nabu::WikiFetch::USER_AGENT })
        begin
          fetch.prepare!
          verify_pin!(fetch)
          guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
          fetch.complete!
        ensure
          fetch.cleanup!
        end
        Nabu::FetchReport.new(sha: fetch.sha, fetched_at: Time.now, notes: fetch_notes(fetch))
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "manroto fetch failed into #{workdir}: #{e.message}"
      end

      private

      def fascicle_code(fascicle)
        "#{fascicle.reign}#{format('%02d', fascicle.number)}"
      end

      def passage(urn, sequence, record)
        annotations = { "locator" => record.locator, "heading" => (true if record.heading),
                        "entry_date" => (ManrotoDates.entry(record.text) unless record.heading) }.compact
        Nabu::Passage.new(urn: "#{urn}:#{record.locator}", language: LANGUAGE, sequence: sequence,
                          text: record.text, annotations: annotations)
      end

      def metadata(fascicle, reign, envelope)
        low, high, stated = envelope
        {
          "reign" => reign[:name], "fascicle" => fascicle.number, "lines" => fascicle.lines,
          "records" => fascicle.records.count { |record| !record.heading },
          "romanization" => "Möllendorff (ASCII U\" S\" Z\" transcoded to Ū Š Ž)",
          "facets" => { "genre" => { "value" => "dangse", "raw" => "TONGKI FUKA SINDAHA HERGEN I DANGSE" } },
          "date" => { "not_before" => low, "not_after" => high,
                      "raw" => date_raw(stated, low, high) }
        }
      end

      def date_raw(stated, low, high)
        said = stated.empty? ? "no record states a year" : "records state #{stated.uniq.join(', ')}"
        "#{said}; the fascicle lies between #{low} and #{high} in the reign's chronological order"
      end

      # The parsed file + every fascicle's envelope, memoized per path+mtime.
      def archive(path)
        stamp = File.mtime(path)
        cached = @parsed[path]
        return cached.last if cached&.first == stamp

        fascicles = ManrotoParser.new.parse_file(path)
        value = { fascicles: fascicles, envelopes: envelopes(fascicles) }
        @parsed[path] = [stamp, value]
        value
      end

      # code => [not_before, not_after, [stated years]] (see Dating).
      def envelopes(fascicles)
        fascicles.values.group_by(&:reign).each_with_object({}) do |(reign, list), out|
          first, last = REIGNS.fetch(reign)[:span]
          stated = list.map { |fascicle| record_years(fascicle) }
          in_force = first
          list.each_with_index do |fascicle, index|
            years = stated[index]
            following = stated[(index + 1)..].flatten.compact.first || last
            low = [in_force, *years.compact].min
            tail_open = years.last.nil?
            high = [in_force, *years.compact, (following if tail_open)].compact.max
            out[fascicle_code(fascicle)] = [low, high, years.compact]
            in_force = years.compact.last || in_force
          end
        end
      end

      # The stated year of every record in order (nil = none stated).
      def record_years(fascicle)
        fascicle.records.reject(&:heading).map { |record| ManrotoDates.entry(record.text)&.fetch("year", nil) }
      end

      def verify_pin!(fetch)
        return if fetch.not_modified? || fetch.sha == @pin

        raise Nabu::FetchError,
              "manroto: downloaded #{FILE} misses the sha256 pin (expected #{@pin}, got #{fetch.sha}) — " \
              "the file changed upstream; read it and the landing page, then re-pin"
      end

      def fetch_notes(fetch)
        base = fetch.not_modified? ? "not modified (304)" : "sha pin verified"
        [base, attic_notes(fetch.atticked)].compact.join("; ")
      end
    end
  end
end
