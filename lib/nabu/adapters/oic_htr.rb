# frozen_string_literal: true

require "csv"
require_relative "../fetch/file_fetch"
require_relative "source_read"

module Nabu
  module Adapters
    # oic-htr — the OICEN corpus of Old Icelandic/Norse parchment manuscripts
    # and fragments 1150–1450 (N. K. Czindrity; github.com/NKCZ/oicen-corpus-
    # parchment-1150-1450, release v0.1 of 2026-12-06, the same release
    # deposited as doi:10.5281/zenodo.24891727): every parchment manuscript
    # in the Arnamagnæan (AM), Old Royal (GKS) and Stockholm (Holm perg)
    # collections whose ONP dating midpoint falls in 1150–1449, photographed
    # by Handrit.is, Sprogsamlinger.dk or manuscripta.se, and transcribed
    # line by line by the OICEN-HTR model (a CATMuS Medieval fine-tune for
    # Old Norse hands) — sagas, kings' sagas, laws, homilies, saints' lives,
    # Flateyjarbók (GKS 1005 fol) and the AM 162/173/238/240 fragment bundles.
    # Manuscripts that already have a Menota, EAE or EMROON edition are left
    # out by upstream "(with exceptions)".
    #
    # == The text is UNCORRECTED machine HTR — declared on every document
    #
    # The README, verbatim: "automatically transcribed with OICEN-HTR (v1.0)"
    # … "Post-HTR correction: none (yet)." … "Transcription quality varies
    # considerably." Every document carries text_nature "machine-htr" and
    # that wording as text_note (the noscemus mold). The transcription is
    # graphemic — MUFI-range letter forms (ſ ꝺ ꞇ ꝼ ʀ), Tironian ⁊, combining
    # abbreviation marks (h̅ k̅gr v͛) — and rides verbatim (NFC); nothing is
    # expanded or corrected here. Each line keeps the model's confidence
    # (line_conf); the README warns the measure is model-dependent.
    #
    # == License (read first-hand 2026-12-11)
    #
    # README "License": "The license of the corpus is CC BY-SA 4.0. Images
    # are not distributed in this repository." → attribution. The medieval
    # texts are public domain; the deposit's grant covers the transcription.
    #
    # == Route (no Zenodo request)
    #
    # The Zenodo record refuses this network; the author's own GitHub
    # repository carries the same release (tag v0.1 → commit 2874bf0),
    # and two files of it are fetched, each pinned to that commit and its
    # sha256: TextLinesData/textlines.csv (297,347,826 bytes, a Git LFS
    # object — media.githubusercontent.com serves the payload, verified
    # against the pointer's own oid) and manuscripts_before_1450.csv
    # (121,354 bytes, landed under catalog/ so the two FileFetch state
    # files never see each other's file as doomed).
    #
    # == Delivery grains (census of tag v0.1, 2026-12-11)
    #
    # - <Collection>/<shelfmark>/oicen_catmus/<page>.xml — PAGE XML, one per
    #   page image: 374 manuscript folders in the tree (Handrit 255,
    #   Sprogsamlinger 87, Holm 32; the README's table says 375 / 88), each
    #   page ~170–900 KB of glyph and word coordinates — the bulk of the
    #   release's ~2.6 GB (no images are distributed). REJECTED: the same
    #   text the line table carries, never fetched (one trimmed page pinned;
    #   discovery_skips counts any that land, by rule).
    # - TextLinesData/textlines.{csv,xlsx,parquet} — the author's extraction
    #   of every text line from the PAGE XML ("the easiest way to use the
    #   corpus"): source_file, collection, manuscript_folder, page_id,
    #   textline_id, conf, text. The CSV is TAKEN; the xlsx/parquet twins
    #   are REJECTED (same rows; their LFS pointer is pinned).
    # - the manuscript folder — TAKEN: the DOCUMENT, one shelfmark
    #   (urn:nabu:oic-htr:<slug of the folder name>, Greek letters and þ
    #   spelled out: "AM 567 XXIII α og β 4to" → am-567-xxiii-alpha-og-beta-
    #   4to). Rows are contiguous per folder in the table; discover records
    #   each folder's byte ranges (several, should a folder ever recur), so
    #   parse reads only its own rows.
    # - the page — TAKEN: the PASSAGE, cited by its 1-based ordinal in
    #   natural page order (urn:…:am-325-xi-2-o-4to:1); text = the page's
    #   lines in the table's order (= the PAGE XML's TextLine order,
    #   checked on AM 325 XI 2 o 4to 1r), joined by newline, each line's
    #   edge whitespace (a segmentation artefact) trimmed, inner spacing
    #   kept; annotations page (the image id), line_conf, conf_mean. The
    #   text regions are not in the table and are not reconstructed.
    #   Page order: natural sort of the page id (Holm's "f. 1r … f. 10r",
    #   Sprogsamlinger's range groups "1-5 … 14-19"). Declared coarse:
    #   Handrit's "bis" leaves sort before their base leaf, and
    #   Sprogsamlinger's brightness-twin photographs ("(farve)",
    #   "(sort_hvidt)") ride as their own pages — upstream: "duplicate
    #   images that differ only in brightness … not yet de-duplicated".
    # - the text line — inside the passage, never its own unit.
    # - manuscripts_before_1450.csv — TAKEN as the metadata join: 470 ONP
    #   manuscript rows (dating, nick, ONP link, Handrit TEI path, Handrit
    #   origDate). Rows with no folder in the table (the Menota/EAE/EMROON
    #   exclusions, the 14 manuscripts upstream found no images for) are
    #   metadata about nothing held — never documents.
    # Reconciliation: the table holds 373 folders / 25,792 pages / 1,259,635
    # lines (the README's post-filter line count exactly); the tree's 374th
    # folder, AM 325 I 4to (36 PAGE XML pages), is absent from the table
    # upstream; the README's 375 / 25,903 images count one more
    # Sprogsamlinger folder than the tree holds.
    #
    # == The catalogue join, dating and repository (the aggressive-mining law)
    #
    # A folder joins the catalogue rows (names normalized: Greek letters
    # and alfa→alpha spelled, 4°→4to, edge stops and "(Under rest)" dropped)
    # by, in order: the ONP name (348 folders); the Handrit idno, which may
    # carry several ONP rows — "AM 173 d A 10, 13 4to", "AM 162 C fol"
    # (15); the PARTS rule — a whole-codex folder takes every row whose
    # name extends its stem in the same format ("AM 238 fol" → AM 238 I …
    # XXVIII fol; 8). Two folders join nothing (AM 315 e-f fol, AM 595 b
    # 4to). Each joined row rides in onp_records (name, ONP dating, nick,
    # ONP link, Handrit idno and origDate bounds); upstream's own
    # mis-joins ride verbatim (AM 567 XXIII's Handrit idno also names AM
    # 567 XVII ß). The DATE is the envelope of every year the joined ONP
    # datings name ("c1387-1395, c1450-1500" → 1387–1500 — the later hands
    # of a codex included), raw = the dating strings, date_basis
    # "onp_dating" — the manuscript IS the document. An unjoined folder
    # takes the corpus's own selection window 1150–1449 (date_basis
    # "corpus_scope"). REPOSITORY = the holding institution named by the
    # Handrit TEI path (Den Arnamagnæanske Samling → Copenhagen; Stofnun
    # Árna Magnússonar → Reykjavík), or the Royal Library in Stockholm for
    # a Holm shelfmark (repository_basis "shelfmark"); a present location,
    # never an origin claim. The asset names no place of writing, no
    # language variety (Icelandic vs Norwegian hands — "Old Icelandic/
    # Norse" is its whole claim; language non) and no work titles.
    # Dry parse of the full v0.1 table (2026-12-11): 373 documents / 25,792
    # passages, 0 errors; dates 1150–1700 (later hands in the envelope);
    # repository named on 364.
    #
    # == Overlap (recorded, not deduplicated — witnesses)
    #
    # Eleven manuscripts here are also held as diplomatic editions in
    # menota (AM 1056 IX 4to, AM 162 B α fol, AM 279 a 4to, AM 383 I 4to,
    # AM 544 4to — Vǫluspá only there, AM 619 4to, Holm perg 4 fol, 6 fol,
    # 17 4to, 30 4to, 34 4to), two of them also in menotec (AM 619 4to,
    # Holm perg 34 4to): there a scholar's transcription, here the machine
    # reading of the whole codex.
    class OicHtr < Nabu::Adapter
      SLUG = "oic-htr"
      LANGUAGE = "non"
      URN_PREFIX = "urn:nabu:oic-htr:"
      REPO_URL = "https://github.com/NKCZ/oicen-corpus-parchment-1150-1450"
      COMMIT = "2874bf08a7d2ebd0f661556c5321203847864155" # tag v0.1
      LINES_DIR = "TextLinesData"
      LINES_FILE = "textlines.csv"
      CATALOG_DIR = "catalog"
      CATALOG_FILE = "manuscripts_before_1450.csv"
      LINES_URL = "https://media.githubusercontent.com/media/NKCZ/oicen-corpus-parchment-1150-1450/" \
                  "#{COMMIT}/#{LINES_DIR}/#{LINES_FILE}".freeze
      CATALOG_URL = "https://raw.githubusercontent.com/NKCZ/oicen-corpus-parchment-1150-1450/" \
                    "#{COMMIT}/#{CATALOG_FILE}".freeze
      # sha256 of the two files at tag v0.1 (the line table's = its LFS
      # pointer oid), downloaded and matched 2026-12-11.
      PINS = { lines: "9399cd15e20f5dde1fdecf355d57f007f856af8a9792326f15d5051096525ec1",
               catalog: "28f9c8c75e23ef7da3ef5fb3b143b7833776930b77dcd99bdda110739057d4aa" }.freeze

      HEADER = "source_file,collection,manuscript_folder,page_id,textline_id,conf,text"
      PAGE_XML_MARK = "\\oicen_catmus\\"
      PAGE_XML_TREES = %w[Handrit Sprogsamlinger Holm].freeze
      # The repository's own top-level docs and tooling (readme, notebooks,
      # scripts, the xlsx twin of the manuscript list) — rejected grains.
      # A loose top-level file of a data shape nobody accounts for is a
      # defect; other loose files (bookkeeping) are not content.
      DATA_FILE = /\.(?:csv|tsv|xml|json|parquet|xlsx|txt)\z/i
      REPO_TOOLING = /\A(?:readme\.md|.+\.ipynb|.+\.py|manuscripts_before_1450\.xlsx)\z/i
      IMAGE_PROVIDERS = { "Handrit" => "handrit.is", "Sprogsamlinger" => "sprogsamlinger.ku.dk",
                          "Holm" => "manuscripta.se" }.freeze
      REPOSITORIES = { "Den Arnamagnæanske Samling" => "Copenhagen",
                       "Stofnun Árna Magnússonar" => "Reykjavík" }.freeze
      STOCKHOLM = { "repository" => "Kungliga biblioteket", "settlement" => "Stockholm",
                    "repository_basis" => "shelfmark" }.freeze
      CORPUS_WINDOW = { "not_before" => 1150, "not_after" => 1449,
                        "raw" => "1150 up to, but not including, 1450 (the corpus's selection window: " \
                                 "the ONP dating midpoint)" }.freeze
      FORMATS = %w[fol 4to 8vo 12mo].freeze
      GREEK = { "α" => "alpha", "β" => "beta", "ß" => "beta", "γ" => "gamma", "δ" => "delta",
                "ε" => "epsilon", "ζ" => "zeta", "η" => "eta", "θ" => "theta", "ι" => "iota",
                "κ" => "kappa", "λ" => "lambda", "μ" => "my", "ν" => "ny", "ξ" => "xi", "ο" => "omikron",
                "π" => "pi", "ρ" => "rho", "σ" => "sigma", "τ" => "tau", "υ" => "ypsilon", "φ" => "phi",
                "χ" => "chi", "ψ" => "psi", "ω" => "omega" }.freeze
      # Norse letters inside a word: spelled in place, no word break.
      NORSE = { "þ" => "th", "ð" => "d", "æ" => "ae", "ø" => "o" }.freeze

      TEXT_NOTE = "Uncorrected HTR. The corpus README (NKCZ/oicen-corpus-parchment-1150-1450 v0.1): " \
                  "\"automatically transcribed with OICEN-HTR (v1.0)\"; \"Post-HTR correction: none " \
                  "(yet).\"; \"Transcription quality varies considerably. Although quality correlates " \
                  "with the confidence measure, the measure is strongly model-dependent.\""

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "OICEN corpus — Old Icelandic/Norse parchment manuscripts 1150–1450 (HTR)",
        license: "CC BY-SA 4.0 — oicen-corpus-parchment-1150-1450 v0.1, N. K. Czindrity (README " \
                 "\"License\": \"The license of the corpus is CC BY-SA 4.0\", read 2026-12-11; " \
                 "release also deposited as doi:10.5281/zenodo.24891727). The medieval texts are " \
                 "public domain; the grant covers the machine transcription. Attribution, share-alike",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "oicen-textlines",
        credit: "Czindrity, N. K. (2026), oicen-corpus-parchment-1150-1450 v0.1: Corpus of HTR-Transcribed " \
                "Old Icelandic/Norse Manuscripts and Fragments from 1150 up to 1450, " \
                "doi:10.5281/zenodo.24891727; transcribed with OICEN-HTR v1.0 (doi:10.5281/zenodo.23018274) " \
                "from images by Handrit.is, Sprogsamlinger.dk and manuscripta.se; dating from ONP."
      )

      def self.manifest = MANIFEST

      # #parse reads only its ref's byte ranges of the line table; no state.
      def self.parallel_parse? = true

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(label: "#{LINES_DIR}/#{LINES_FILE}", zip_url: LINES_URL,
                                            metadata_url: nil, state_subdir: LINES_DIR,
                                            state_file: Nabu::FileFetch::STATE_FILE)]
      end

      # The URN token for a folder name: Greek letters and þ/ð/æ spelled
      # out, accents folded, every other run of non-alphanumerics a hyphen.
      def self.slug(folder)
        spelled = GREEK.reduce(Normalize.nfc(folder)) { |text, (letter, name)| text.gsub(letter, " #{name} ") }
        spelled = NORSE.reduce(spelled) { |text, (letter, name)| text.gsub(letter, name) }
        spelled.unicode_normalize(:nfkd).gsub(/\p{Mn}/, "").downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-|-\z/, "")
      end

      # The join key: the slug's words with alfa → alpha, the format terms
      # normalized (4° → 4to), an edge stop and "(Under rest)" dropped.
      def self.join_key(name)
        text = name.to_s.strip.delete_suffix(".").sub(/\s*\(under rest\.?\)\s*/i, " ")
        text = text.gsub("12°", " 12mo").gsub("8°", " 8vo").gsub("4°", " 4to").gsub(/\bfol\./, " fol")
        slug(text).tr("-", " ").gsub(/\balfa\b/, "alpha").gsub(/\b8o\b/, "8vo").gsub(/\b4o\b/, "4to")
      end

      # [min, max] over every four-digit year the ONP dating strings name;
      # nil when none names a year.
      def self.years_envelope(datings)
        years = datings.flat_map { |dating| dating.to_s.scan(/(?<!\d)\d{4}(?!\d)/) }.map { |y| Integer(y, 10) }
        years.empty? ? nil : years.minmax
      end

      # The natural page order: digit runs compare as numbers.
      def self.page_key(page_id)
        page_id.scan(/\d+|\D+/).map { |run| run.match?(/\A\d/) ? [0, Integer(run, 10), run] : [1, run] }
      end

      def initialize(pins: PINS)
        super()
        @pins = pins
      end

      def discover(workdir)
        return enum_for(:discover, workdir) unless block_given?

        lines = File.join(workdir, LINES_DIR, LINES_FILE)
        return unless File.file?(lines)

        catalog = Catalog.read(File.join(workdir, CATALOG_DIR, CATALOG_FILE))
        folder_runs(lines).each do |folder, info|
          metadata = { "shelfmark" => folder, "collection" => info[:collection], "ranges" => info[:ranges] }
          yield Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{self.class.slug(folder)}",
                                      path: File.expand_path(lines), metadata: metadata.merge(catalog.join(folder)))
        end
      end

      # The rejected grains, counted by rule when they land: PAGE XML pages
      # under the three collection trees, the line table's xlsx/parquet
      # twins. Anything else beside the two fetched files is unrecognized.
      def discovery_skips(workdir)
        return Nabu::Adapter::DiscoverySkips.new unless Dir.exist?(workdir)

        by_rule = 0
        notes = []
        strays = []
        Dir.children(workdir).sort.each do |name|
          next if name.start_with?(".") || name == CATALOG_DIR

          path = File.join(workdir, name)
          if name == LINES_DIR
            twins = Dir.children(path).reject { |n| n.start_with?(".") || n == LINES_FILE }.sort
            by_rule += twins.size
            notes << "line-table twins (same rows, rejected): #{twins.join(', ')}" unless twins.empty?
          elsif File.file?(path) && name.match?(REPO_TOOLING)
            by_rule += 1
            notes << "#{name}: repository documentation/tooling, rejected"
          elsif PAGE_XML_TREES.include?(name) && File.directory?(path)
            pages = Dir.glob(File.join(path, "**", "*.xml")).size
            by_rule += pages
            notes << "#{name}/: #{pages} PAGE XML page(s) — the same text with coordinates, rejected" if pages.positive?
          elsif File.directory?(path) || name.match?(DATA_FILE)
            strays << name
          end
        end
        notes << "unrecognized top-level entries: #{strays.join(', ')}" unless strays.empty?
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: by_rule, unrecognized: strays.size, notes: notes)
      end

      def parse(document_ref)
        meta = document_ref.metadata
        pages = pages_for(document_ref)
        passages = pages.filter_map do |page_id, lines|
          kept = lines.reject { |line| line[:text].empty? }
          [page_id, kept] unless kept.empty?
        end
        raise Nabu::DocumentSkipped.new(reason: "no transcribed text (every line blank)") if passages.empty?

        document = Nabu::Document.new(urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
                                      title: title(meta), metadata: document_metadata(meta, passages))
        passages.each_with_index do |(page_id, lines), index|
          confs = lines.map { |line| line[:conf] }
          document << Nabu::Passage.new(
            urn: "#{document_ref.id}:#{index + 1}", language: LANGUAGE, sequence: index,
            text: lines.map { |line| line[:text] }.join("\n"),
            annotations: { "page" => page_id, "line_conf" => confs, "conf_mean" => mean(confs) }
          )
        end
        document
      rescue ArgumentError, CSV::MalformedCSVError, Nabu::ValidationError => e
        raise Nabu::ParseError, "#{SLUG}: #{document_ref.id}: #{e.class}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        attic = File.join(workdir, ATTIC_DIRNAME)
        lines = Nabu::FileFetch.new(url: LINES_URL, dir: File.join(workdir, LINES_DIR), filename: LINES_FILE,
                                    attic_dir: File.join(attic, LINES_DIR), progress: progress, stream: true)
        catalog = Nabu::FileFetch.new(url: CATALOG_URL, dir: File.join(workdir, CATALOG_DIR),
                                      filename: CATALOG_FILE, attic_dir: File.join(attic, CATALOG_DIR),
                                      progress: progress)
        begin
          lines.prepare!
          verify_pin!(LINES_FILE, lines, @pins[:lines])
          catalog.prepare!
          verify_pin!(CATALOG_FILE, catalog, @pins[:catalog])
          guard_mass_deletion!(workdir, lines.doomed_paths + catalog.doomed_paths, force: force)
          lines.complete!
          catalog.complete!
        ensure
          lines.cleanup!
        end
        Nabu::FetchReport.new(sha: lines.sha, fetched_at: Time.now, notes: fetch_notes(lines, catalog))
      rescue Nabu::FileFetch::Error => e
        raise Nabu::FetchError, "#{SLUG} fetch failed into #{workdir}: #{e.message}"
      end

      private

      # One pass over the line table: each folder's collection and the byte
      # ranges of its rows. A run is a stretch of rows sharing the
      # source_file prefix up to "\oicen_catmus\"; only a run's first row is
      # CSV-parsed (the folder name may be quoted: "AM 173 d A 10, 13 4to").
      def folder_runs(path)
        runs = {}
        offset = 0
        key = nil
        range = nil
        SourceRead.utf8_lines(path, label: SLUG) do |line|
          if offset.zero?
            unless line.delete_prefix("﻿").chomp == HEADER
              raise Nabu::ParseError, "#{SLUG}: #{path}: unexpected line-table header #{line.chomp[0, 120].inspect}"
            end

            offset = line.bytesize
            next
          end
          line_key = run_key(line, path)
          if line_key != key
            key = line_key
            folder, collection = folder_of(line, path)
            entry = runs[folder] ||= { collection: collection, ranges: [] }
            range = [offset, 0]
            entry[:ranges] << range
          end
          offset += line.bytesize
          range[1] = offset - range[0]
        end
        runs
      end

      def run_key(line, path)
        index = line.index(PAGE_XML_MARK) or
          raise Nabu::ParseError, "#{SLUG}: #{path}: a row without its PAGE XML path: #{line[0, 80].inspect}"
        line[0, index]
      end

      def folder_of(line, path)
        row = CSV.parse_line(line)
        raise Nabu::ParseError, "#{SLUG}: #{path}: a row of #{row&.size.to_i} fields" unless row&.size == 7

        [Normalize.nfc(row[2]), row[1]]
      end

      # The document's rows grouped by page, pages in natural order, rows in
      # table order.
      def pages_for(document_ref)
        folder = document_ref.metadata.fetch("shelfmark")
        pages = {}
        SourceRead.binary_file(document_ref.path) do |file|
          document_ref.metadata.fetch("ranges").each do |offset, length|
            chunk = SourceRead.utf8_at(file, offset: offset, length: length, label: "#{SLUG}: #{document_ref.path}")
            CSV.parse(chunk) do |row|
              raise ArgumentError, "a row of #{row.size} fields" unless row.size == 7
              unless Normalize.nfc(row[2]) == folder
                raise ArgumentError,
                      "a row of #{row[2].inspect} inside #{folder}'s range"
              end

              page = Normalize.nfc(row[3]).delete_suffix(".jpg")
              (pages[page] ||= []) << { conf: Float(row[5]), text: Normalize.nfc(row[6].to_s).strip }
            end
          end
        end
        pages.sort_by { |page_id, _| self.class.page_key(page_id) }
      end

      def mean(values) = values.empty? ? nil : (values.sum / values.size).round(4)

      def title(meta)
        nick = Array(meta["onp_records"]).filter_map { |record| record["nick"] }.find { |n| !n.start_with?("(") }
        nick ? "#{meta['shelfmark']} (#{nick})" : meta["shelfmark"]
      end

      def document_metadata(meta, passages)
        confs = passages.flat_map { |_page, lines| lines.map { |line| line[:conf] } }
        {
          "text_nature" => "machine-htr", "text_note" => TEXT_NOTE,
          "shelfmark" => meta["shelfmark"], "collection" => meta["collection"],
          "image_provider" => IMAGE_PROVIDERS[meta["collection"]],
          "page_count" => passages.size, "line_count" => confs.size, "conf_mean" => mean(confs),
          "join_basis" => meta["join_basis"], "onp_records" => meta["onp_records"],
          "date" => meta["date"], "date_basis" => meta["date_basis"],
          "repository" => meta["repository"], "repositories" => meta["repositories"],
          "settlement" => meta["settlement"], "repository_basis" => meta["repository_basis"],
          "attribution" => "oicen-corpus-parchment-1150-1450 v0.1 (Czindrity 2026), CC BY-SA 4.0"
        }.compact
      end

      def verify_pin!(label, fetch, pin)
        return if fetch.not_modified? || fetch.sha == pin

        raise Nabu::FetchError,
              "#{SLUG}: downloaded #{label} sha256 #{fetch.sha} misses the pin #{pin} — the fetch is pinned " \
              "to tag v0.1 (#{COMMIT}); read #{REPO_URL}/releases and re-pin only after reading it"
      end

      def fetch_notes(lines, catalog)
        [lines.not_modified? ? "#{LINES_FILE} not modified (304)" : "#{LINES_FILE} sha256 pin verified (v0.1)",
         catalog.not_modified? ? "#{CATALOG_FILE} not modified (304)" : "#{CATALOG_FILE} sha256 pin verified"]
          .join("; ")
      end

      # manuscripts_before_1450.csv, read once per discover: the join of a
      # folder name onto its ONP rows, with the date envelope and the
      # holding institution.
      class Catalog
        def self.read(path)
          return new([]) unless File.file?(path)

          text = SourceRead.utf8_file(path, label: "#{SLUG} catalog").delete_prefix("\uFEFF")
          new(CSV.parse(text, headers: true).map(&:to_h))
        end

        def initialize(rows)
          @rows = rows.map { |row| row.transform_values { |v| v.nil? ? nil : Normalize.nfc(v) } }
          @by_name = @rows.group_by { |row| OicHtr.join_key(row["name"]) }
          @by_idno = @rows.select { |row| row["handrit_idno"] }.group_by { |row| OicHtr.join_key(row["handrit_idno"]) }
        end

        def join(folder)
          rows, basis = match(folder)
          return unjoined(folder) if rows.empty?

          { "join_basis" => basis, "onp_records" => rows.map { |row| record(row) } }
            .merge(dating(rows)).merge(repository(folder, rows))
        end

        private

        def match(folder)
          key = OicHtr.join_key(folder)
          return [@by_name[key], "name"] if @by_name.key?(key)
          return [@by_idno[key], "handrit_idno"] if @by_idno.key?(key)

          words = key.split
          return [[], nil] unless FORMATS.include?(words.last) && words.size > 1

          stem = "#{words[0..-2].join(' ')} "
          parts = @rows.select do |row|
            name = OicHtr.join_key(row["name"])
            name.start_with?(stem) && name.split.last == words.last
          end
          [parts, "parts"]
        end

        def unjoined(folder)
          { "date" => CORPUS_WINDOW, "date_basis" => "corpus_scope" }
            .merge(folder.start_with?("Holm ") ? STOCKHOLM : {})
        end

        def record(row)
          {
            "name" => row["name"], "dating" => row["dating"], "nick" => blank(row["nick"]),
            "onp_url" => blank(row["url"]), "handrit_idno" => blank(row["handrit_idno"]),
            "handrit_not_before" => year(row["orig_date_not_before"]),
            "handrit_not_after" => year(row["orig_date_not_after"])
          }.compact
        end

        def dating(rows)
          datings = rows.filter_map { |row| blank(row["dating"]) }.uniq
          bounds = OicHtr.years_envelope(datings)
          return { "date" => CORPUS_WINDOW, "date_basis" => "corpus_scope" } if bounds.nil?

          { "date" => { "not_before" => bounds.first, "not_after" => bounds.last, "raw" => datings.join(" | ") },
            "date_basis" => "onp_dating" }
        end

        def repository(folder, rows)
          institutions = rows.filter_map { |row| row["handrit_xml_path"].to_s.split("\\")[1] }.uniq
          return folder.start_with?("Holm ") ? STOCKHOLM : {} if institutions.empty?
          return { "repositories" => institutions, "repository_basis" => "handrit_catalogue" } if institutions.size > 1

          { "repository" => institutions.first, "settlement" => REPOSITORIES[institutions.first],
            "repository_basis" => "handrit_catalogue" }.compact
        end

        def year(value)
          match = value.to_s.match(/\A(\d{4})(?:\.0)?\z/)
          match && Integer(match[1], 10)
        end

        def blank(value) = value.nil? || value.strip.empty? ? nil : value.strip
      end
    end
  end
end
