# frozen_string_literal: true

require_relative "sheneset_tei_parser"

module Nabu
  module Adapters
    # Sheneset — a TEI edition of the Coptic texts of the Nag Hammadi
    # Codices (NHC I–XIII), deposited on Zenodo as the GitHub snapshot of
    # the project's site repository (record 24454947, DOI
    # 10.5281/zenodo.24454947, v0.1.0, 2026-11-23; Kokoa Nabatame,
    # University of Tsukuba, project lead). The full text of the codices,
    # divided into tractates, is one TEI P5 file per tractate under
    # source/nhc_fulltext_split/tei/ — 39 of them carrying an automatic,
    # unchecked draft of bound groups, POS, lemmata and glosses, 17 the
    # plain segmented text. ShenesetTeiParser reads them; the fetch is a
    # sha256-pinned ZipFetch (the AshLI shape: a Zenodo record is
    # immutable) unpacked through bsdtar, because four of the deposit's
    # member names (Japanese design PDFs) are UTF-8 bytes without the zip's
    # UTF-8 flag, which the system unzip cannot write on APFS (the
    # NOSCEMUS precedent).
    #
    # == The text and what it lacks
    #
    # The deposit's tractates come from a segmented plain-text file of the
    # whole corpus (its "Marcion segment ids") that the project split into
    # tractates, cleaned of conversion residue, and repaired: every ⲝ had
    # become ⲯ, and ⲍ and ⲯ had dropped out entirely; 744 words were
    # restored where form and context decide the word. The file carried
    # NO brackets, sublinear dots, supralinear strokes, punctuation or
    # page/line numbers, so the passages carry none either: the passage
    # reference is the segment's ordinal within the tractate (<s n>), the
    # source row id riding as the "segment" annotation, and the page/line
    # span the header gives for the tractate (stated there as the
    # conventional reference, "not taken from the source file") rides as
    # document metadata "pages". Lacunae are only the line/page losses the
    # source file noted (<gap>, 283 in all), carried as the house "[…]".
    # The header says the text has not been collated with the critical
    # editions; the Coptic text itself is public domain.
    #
    # == Identity
    #
    # urn:nabu:sheneset:nhc.<codex roman, lower>.<tractate> from the file
    # name (06-7_prayer-of-thanksgiving.xml → nhc.vi.7; XI,2a → nhc.xi.2a),
    # checked at parse against the file's own witness siglum
    # (<text n="NHC VI,7">) — a mismatch quarantines. Passages:
    # <urn>:<s/@n>.
    #
    # == Census (2026-12-20, the whole deposit, sha256 c9a9ba23…87d1)
    #
    # Delivery grains in the zip (357 files), and which the adapter takes:
    # - source/nhc_fulltext_split/tei/*.xml — 56 tractate files: TAKEN, one
    #   document each (13,301 segments).
    # - data/eugnostos_tei.xml, data/republic_tei.xml — the site's two
    #   hand-curated encodings of III,3 (with a V,1 frame) and VI,5, with
    #   checked morphology and Japanese/English/French translations: a
    #   SECOND encoding of two tractates the 56 already carry — REJECTED by
    #   rule (one tractate, one document).
    # - data/republic_greek.xml — the Greek of Plato, Republic 588b–589b
    #   aligned to VI,5: not a Nag Hammadi text — REJECTED by rule.
    # - data/lexicon.xml (3,828 Coptic entries), data/parallels.xml (the
    #   witness alignments), data/catalog.xml (the document list) —
    #   apparatus, REJECTED by rule.
    # - source/nhc_fulltext_split/tsv/*.tsv, txt/*.txt (56 + 56) and
    #   nhc_all.tsv — the same tractates serialized again — REJECTED by rule.
    # - the rest is the site and its tooling (HTML, JS, CSS, images, PDFs,
    #   Python scripts, review TSVs, change logs) — no text grain.
    #
    # Reconciliation: data/catalog.xml lists 58 documents = the 56 tractate
    # files + the 2 curated encodings; catalog.tsv lists the same 56 units.
    # Against the codices: the usual 52 tractates minus I,1 (the Prayer of
    # the Apostle Paul, absent from the project's source file, README §4.5)
    # = 51, with XI,2 split into its body and the five liturgical pieces
    # XI,2a–e (+5) = 56; the scribal note VI,7a rides at the end of VI,7
    # (README §9). Residue 0.
    #
    # == Overlap
    #
    # One tractate is already held: NHC II,2, the Gospel of Thomas, is
    # coptic-scriptorium's Dilley edition (urn:nabu:coptic-scriptorium:
    # nh.thomas.NHAM02:0-114). Both documents stay (two editions of the same
    # witness); the Sheneset one carries the other as "related", so the
    # links journal holds one reference edge between them (OVERLAPS).
    #
    # == License
    #
    # The Zenodo record's license is cc-by-4.0 (API-read 2026-12-20); its
    # description and every file's <licence>: "The Coptic text is in the
    # public domain. The TEI encoding and the preparation of the text …
    # are released under … CC BY 4.0" → attribution.
    class Sheneset < Nabu::Adapter
      SLUG = "sheneset"
      RECORD_URL = "https://zenodo.org/records/24454947"
      ZIP_URL = "https://zenodo.org/api/records/24454947/files/icecocoasince2003-create/" \
                "Nag-Hammadi-Library-v0.1.0.zip/content"
      RELEASE_SHA256 = "c9a9ba235c9567f2b857f6b07d21baca897bcef452cdfd51bc29b41d6e8087d1"
      URN_PREFIX = "urn:nabu:#{SLUG}:".freeze
      LANGUAGE = "cop"

      SPLIT_DIR = File.join("source", "nhc_fulltext_split")
      TEI_DIR = File.join(SPLIT_DIR, "tei")
      # 06-7_prayer-of-thanksgiving.xml → codex 6, tractate "7", work slug.
      TEI_FILE = /\A(\d{2})-(\d+[a-z]?)_([a-z0-9-]+)\.xml\z/

      ROMAN = %w[I II III IV V VI VII VIII IX X XI XII XIII].freeze

      # Every codex is named after the town near which it was found in
      # 1945 ("Nag Hammadi Codex VI", the header's msName); the header's
      # origPlace says only "Egypt". The find place is the place claim —
      # the string the places seam (nabu-places "Nag Hammadi") resolves.
      FINDSPOT = "Nag Hammadi"

      DATE_BASIS = "manufacture of the codices (the header's origDate)"

      # Tractates already held from another source — the declared
      # overlap: the urn becomes a "related" reference edge.
      OVERLAPS = {
        "nhc.ii.2" => { "source" => "coptic-scriptorium",
                        "urn" => "urn:nabu:coptic-scriptorium:nh.thomas.NHAM02:0-114",
                        "note" => "the same tractate (NHC II,2, the Gospel of Thomas) in Paul Dilley's edition" }
      }.freeze

      # The rejected grains (class note), workdir-relative globs → the
      # note's grain label.
      SKIP_GRAINS = [
        [["data/eugnostos_tei.xml", "data/republic_tei.xml"],
         "curated second encoding(s) of a held tractate (III,3, VI,5)"],
        [["data/republic_greek.xml"], "Greek parallel text(s) (Plato, Republic — not a Nag Hammadi text)"],
        [["data/lexicon.xml", "data/parallels.xml", "data/catalog.xml", "#{SPLIT_DIR}/catalog.tsv"],
         "apparatus file(s) (lexicon, parallels, catalogues)"],
        [["#{SPLIT_DIR}/tsv/*.tsv", "#{SPLIT_DIR}/txt/*.txt", "#{SPLIT_DIR}/nhc_all.tsv"],
         "alternate serialization(s) of the tractates (tsv / txt / nhc_all.tsv)"]
      ].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Sheneset — a TEI edition of the Nag Hammadi Codices",
        license: "Coptic text public domain; TEI encoding and text preparation CC BY 4.0 — the Zenodo " \
                 "record's license (cc-by-4.0, record 24454947, DOI 10.5281/zenodo.24454947) and every " \
                 "file's <licence>",
        license_class: "attribution",
        upstream_url: RECORD_URL,
        parser_family: "sheneset-tei",
        credit: "Sheneset: A Digital TEI Edition of the Nag Hammadi Codices, v0.1.0 (Kokoa Nabatame et al., " \
                "2026), doi:10.5281/zenodo.24454947, CC BY 4.0"
      )

      def self.manifest = MANIFEST

      def self.materialized_paths = [Nabu::ZipFetch::STATE_FILE]

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "Nag-Hammadi-Library-v0.1.0.zip", zip_url: ZIP_URL, metadata_url: nil,
          state_subdir: "", state_file: Nabu::ZipFetch::STATE_FILE
        )]
      end

      def self.reference_edges? = true

      def self.reference_producer(catalog:, journal:)
        LibraryReferences.new(catalog: catalog, journal: journal, producer: SLUG)
      end

      def self.parallel_parse? = true

      # +pin+ overrides the release sha (tests).
      def initialize(pin: RELEASE_SHA256)
        super()
        @pin = pin
      end

      # Download + verify the hard sha pin + unpack (prepare → pin →
      # mass-deletion breaker → complete); a 304 replays the stored pin.
      def fetch(workdir, progress: nil, force: false)
        fetch = Nabu::ZipFetch.new(url: ZIP_URL, dir: workdir, attic_dir: File.join(workdir, ATTIC_DIRNAME),
                                   progress: progress, archive: :zip_bsdtar)
        begin
          fetch.prepare!
          verify_pin!(fetch)
          guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
          fetch.complete!
        ensure
          fetch.cleanup!
        end
        Nabu::FetchReport.new(sha: fetch.sha, fetched_at: Time.now,
                              notes: [fetch.not_modified? ? "not modified (304)" : "zenodo sha pin verified",
                                      attic_notes(fetch.atticked)].compact.join("; "))
      rescue ZipFetch::Error, Nabu::Shell::Error => e
        raise Nabu::FetchError, "sheneset fetch failed into #{workdir}: #{e.message}"
      end

      # One ref per tractate file, in codex order.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        tei_files(workdir).filter_map { |path| ref_for(path) }.sort_by { |ref| order(ref) }.each(&block)
      end

      def discovery_skips(workdir)
        skipped = 0
        notes = []
        SKIP_GRAINS.each do |globs, label|
          count = globs.sum { |glob| Dir.glob(File.join(workdir, glob)).count { |path| File.file?(path) } }
          next if count.zero?

          skipped += count
          notes << "#{count} #{label} skipped by rule"
        end
        strays = tei_files(workdir).reject { |path| TEI_FILE.match?(File.basename(path)) }
        notes += strays.map { |path| "unrecognized tractate file name: #{path}" }
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: skipped, unrecognized: strays.size, notes: notes)
      end

      def parse(document_ref)
        result = parser.parse(SourceRead.utf8_file(document_ref.path, label: "sheneset"), label: document_ref.path)
        siglum = "#{result.codex},#{result.tractate}"
        expected = document_ref.metadata.fetch("nhc")
        unless siglum == expected
          raise ParseError, "#{document_ref.path}: the witness siglum NHC #{siglum} contradicts the file name " \
                            "(#{expected})"
        end
        document = build_document(document_ref, result)
        result.segments.each do |segment|
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{segment.n}", language: LANGUAGE,
                                        text: segment.text, annotations: segment.annotations,
                                        sequence: document.size)
        end
        raise ParseError, "#{document_ref.path}: no passages parsed" if document.empty?

        document
      rescue Nabu::ValidationError => e
        raise ParseError, "#{document_ref.path}: #{e.message}"
      end

      private

      def parser
        @parser ||= ShenesetTeiParser.new
      end

      def tei_files(workdir)
        Dir.glob(File.join(workdir, TEI_DIR, "*.xml"))
      end

      def ref_for(path)
        match = TEI_FILE.match(File.basename(path)) or return nil
        codex = ROMAN[Integer(match[1], 10) - 1] or return nil
        tractate = match[2]
        Nabu::DocumentRef.new(
          source_id: SLUG, id: "#{URN_PREFIX}nhc.#{codex.downcase}.#{tractate}", path: File.expand_path(path),
          metadata: { "nhc" => "#{codex},#{tractate}", "codex" => codex, "work" => match[3] }
        )
      end

      # Codex order, then tractate number, then its letter (XI,2 < XI,2a).
      def order(ref)
        codex = ROMAN.index(ref.metadata["codex"])
        number, letter = ref.metadata["nhc"].split(",").last.match(/\A(\d+)([a-z]?)\z/).captures
        [codex, Integer(number, 10), letter]
      end

      def build_document(document_ref, result)
        meta = document_ref.metadata.slice("nhc", "codex", "work")
        meta["titles"] = result.titles unless result.titles.empty?
        dialect = dialect_facet(result.dialect)
        meta["facets"] = { "dialect" => dialect } if dialect
        meta["date"] = result.date.merge("basis" => DATE_BASIS) if result.date
        meta["place"] = place(result, path: document_ref.path)
        meta["repository"] = result.repository if result.repository
        meta["pages"] = result.pages if result.pages
        meta["annotation"] = result.annotated ? "automatic draft" : "unannotated"
        overlap = OVERLAPS[document_ref.id.delete_prefix(URN_PREFIX)]
        if overlap
          meta["overlap"] = overlap
          meta["related"] = [overlap.fetch("urn")]
        end
        english = result.titles["en"]
        title = english ? "#{english} (NHC #{meta['nhc']})" : "NHC #{meta['nhc']}"
        Nabu::Document.new(urn: document_ref.id, language: LANGUAGE, title: title,
                           canonical_path: document_ref.path, metadata: meta)
      end

      # textLang "Coptic (Sahidic)" → value "Sahidic": the dialect is the
      # parenthesis (the lect rules strip parentheticals before matching),
      # the verbatim label rides as raw.
      def dialect_facet(raw)
        return nil if raw.nil?

        value = raw[/\(([^)]+)\)/, 1]&.strip
        value ? { "value" => value, "raw" => raw } : { "value" => raw }
      end

      def place(result, path:)
        unless result.ms_name.to_s.start_with?(FINDSPOT)
          raise ParseError, "#{path}: msName #{result.ms_name.inspect} does not name the #{FINDSPOT} codices"
        end

        { "ancient" => FINDSPOT, "orig_place" => result.orig_place }.compact
      end

      def verify_pin!(fetch)
        return if fetch.not_modified? || fetch.sha == @pin

        raise Nabu::FetchError,
              "sheneset: downloaded artifact misses the release sha256 pin (expected #{@pin}, got #{fetch.sha}) — " \
              "Zenodo records are immutable; verify #{RECORD_URL} before re-pinning"
      end
    end
  end
end
