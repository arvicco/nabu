# frozen_string_literal: true

require_relative "edb_epidoc_parser"

module Nabu
  module Adapters
    # The EDB adapter: the Epigraphic Database Bari (edb.uniba.it; Carlo
    # Carletti, Antonio Enrico Felle et al., Università di Bari, since
    # 1988) — the inscriptions by Christians of ROME, 3rd–8th century,
    # most of them the Inscriptiones Christianae Urbis Romae, nova series
    # (ICVR I–X, Pontificio Istituto di Archeologia Cristiana, 1922–1992).
    # The third EAGLE founding database beside held EDH (the provinces)
    # and EDR (Italy): EDR and EDB both cover Rome, as separate
    # authorities and provenance-distinct witnesses — never deduped
    # (standing doctrine). A thin composition of the EdbEpidocParser
    # family with the EDR Zenodo-zip choreography.
    #
    # == The data release (census 2026-11-29)
    #
    # ONE Zenodo artifact: record 3575485 (concept DOI
    # 10.5281/zenodo.3575484), "EDB. Epigraphic Database Bari -
    # Inscriptions by Christians in Rome (3rd-8th cent. CE) EpiDoc files",
    # published 2019-12-14, creators Carletti, Felle, Rocco; EDB.zip,
    # 73,795,003 B, md5 0f2144b9838f7c60b7ee3588531ed9d0 (Zenodo-published,
    # verified on the census download). A dated, automated conversion: the
    # live site reports 42,333 items (its about page, read 2026-11-29);
    # this snapshot is frozen at 40,760.
    #
    # == Delivery grains (every member of the zip, enumerated)
    #
    #   EDB/                      the one top directory
    #   EDB/EDB<n>.xml            40,760 EpiDoc records — THE document grain
    #   __MACOSX/._EDB            1 AppleDouble member (220 B of Finder
    #                             metadata the archiver added) — skipped
    #                             by rule, counted in discovery_skips
    #
    # Nothing else (40,762 zip entries = 1 dir + 40,760 records + 1
    # AppleDouble). Two top-level entries, so ZipFetch unpacks the zip
    # root as the tree: <workdir>/EDB/… and <workdir>/__MACOSX/….
    #
    # == Reconciliation (whole-zip dry parse through the adapter, 2026-11-29)
    #
    # Upstream advertises no record count; the zip's own member list is
    # the count — 40,760 record files (ids 1–42024, gaps are EDB numbers
    # absent from the export), all well-formed, every localID equal to its
    # filename. Expect 40,760 documents / 97,861 passages / 0 parse
    # errors: 20 :text fallbacks (lacuna-only editions) and 1
    # metadata-only document (EDB34293 — its edition is one bare
    # certainty milestone, upstream's "((?))"); 1 skipped by rule (the
    # AppleDouble member), 0 unrecognized. Accepted 40,760 + skipped 1 =
    # the 40,761 file members. Languages: lat 37,315 docs (la 36,789 +
    # the 526 "la, grc") · grc 3,445; passages lat 88,858 · grc 9,003.
    # Dated 27,934; placed 40,760 (Rome, tm:2058); findspot locus 35,847
    # (94 distinct). Dry parse wall time ≈ 19 s single-process.
    #
    # == Identity (FROZEN minting)
    #
    # urn = urn:nabu:edb:<n> — the bare EDB number (the in-file localID,
    # the edb.uniba.it/epigraph/<n> page id); discover mints from the
    # filename EDB<n>.xml, parse cross-checks the localID.
    #
    # == License (three conflicting statements, the in-file one governs)
    #
    # - IN-FILE: every record's <licence target=".../by-nc-sa/3.0/"> says
    #   "This file is licensed under the Creative Commons Attribution-
    #   NonCommercial-ShareAlike 3.0 Unported license." — uniform across
    #   all 40,760, PINNED at parse (drift quarantines).
    # - Zenodo record license field: cc-by-4.0.
    # - edb.uniba.it site footer: CC BY-SA 4.0.
    # The statement the data files themselves carry is the narrowest and
    # the one every copy travels with → license_class "nc".
    #
    # == fetch / sync policy
    #
    # ZipFetch in STREAM mode with the phases hand-driven so the hard
    # sha256 pin is checked BETWEEN download and any tree mutation (the
    # EDR/rem mold). The unpacked zip IS upstream's tree — nothing is
    # materialized beside it (materialized_paths is empty, the dio-epidoc
    # declaration; the canonical tree is plain files, hashed whole).
    # sync_policy frozen: Zenodo files are immutable and the deposit is
    # dated — a new deposit is an owner re-pin of ZIP_URL + RELEASE_SHA256.
    class Edb < Nabu::Adapter
      RECORD_URL = "https://zenodo.org/records/3575485"
      ZIP_URL = "https://zenodo.org/api/records/3575485/files/EDB.zip/content"

      # sha256 of the 73,795,003-byte EDB.zip from the 2026-11-29 census
      # download; its md5 matches the Zenodo-published
      # 0f2144b9838f7c60b7ee3588531ed9d0.
      RELEASE_SHA256 = "4a3d7536510bb648b79fbb0171c9a581273184e1a1f93e7cf9b293492e745aa4"

      MANIFEST = Nabu::SourceManifest.new(
        id: "edb",
        name: "EDB — Epigraphic Database Bari (Christian inscriptions of Rome, EpiDoc data release)",
        license: "CC BY-NC-SA 3.0 Unported — the statement every file's own <licence> carries " \
                 "(\"This file is licensed under the Creative Commons Attribution-NonCommercial-" \
                 "ShareAlike 3.0 Unported license.\"), governing; the Zenodo record " \
                 "10.5281/zenodo.3575485 states cc-by-4.0 and the edb.uniba.it footer CC BY-SA 4.0 " \
                 "— recorded, not relied on",
        license_class: "nc",
        upstream_url: RECORD_URL,
        parser_family: "edb-epidoc"
      )

      RECORDS_DIR = "EDB"

      # A record file as the zip spells it (EDB10079.xml …).
      RECORD_FILENAME = /\AEDB(\d+)\.xml\z/

      # The archiver's Finder-metadata dir — the rejected grain.
      APPLEDOUBLE_DIR = "__MACOSX"

      def self.manifest
        MANIFEST
      end

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "EDB.zip", zip_url: ZIP_URL, metadata_url: nil,
          state_subdir: "", state_file: Nabu::ZipFetch::STATE_FILE
        )]
      end

      # The unpacked zip is upstream's own tree (class note).
      def self.materialized_paths = []

      # +pin+ overrides the release sha (tests; a future re-pin drill).
      def initialize(pin: RELEASE_SHA256)
        super()
        @pin = pin
      end

      # One DocumentRef per record file, sorted by urn; a workdir without
      # EDB/ yields nothing (the pre-fetch state).
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        document_refs(workdir).each(&block)
      end

      # Every non-record file under the workdir, classified: the
      # __MACOSX AppleDouble members by rule, anything else unrecognized
      # (fetch furniture — the state file, the attic — is neither).
      def discovery_skips(workdir)
        others = tree_files(workdir).reject { |rel| record_path?(rel) }
        appledouble, unknown = others.partition { |rel| rel.start_with?("#{APPLEDOUBLE_DIR}/") }
        notes = []
        if appledouble.any?
          notes << "#{appledouble.size} #{APPLEDOUBLE_DIR}/ AppleDouble member(s) (Finder metadata) skipped by rule"
        end
        notes.concat(unknown.map { |rel| "#{rel}: not an EDB record" })
        DiscoverySkips.new(skipped_by_rule: appledouble.size, unrecognized: unknown.size, notes: notes)
      end

      def parse(document_ref)
        EdbEpidocParser.new.parse(document_ref.path, urn: document_ref.id)
      end

      # Download (streamed) + verify the hard sha pin + unpack, the pin
      # check BETWEEN download and any tree mutation; a 304 replays the
      # stored pin and touches nothing.
      def fetch(workdir, progress: nil, force: false)
        fetch = Nabu::ZipFetch.new(url: ZIP_URL, dir: workdir, stream: true,
                                   attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress)
        begin
          fetch.prepare!
          verify_pin!(fetch)
          guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
          fetch.complete!
        ensure
          fetch.cleanup!
        end
        Nabu::FetchReport.new(sha: fetch.sha, fetched_at: Time.now, notes: fetch_notes(fetch, workdir))
      rescue ZipFetch::Error, Nabu::Shell::Error => e
        raise Nabu::FetchError, "edb fetch failed into #{workdir}: #{e.message}"
      end

      private

      def document_refs(workdir)
        Dir.glob(File.join(workdir, RECORDS_DIR, "EDB*.xml")).filter_map do |path|
          match = RECORD_FILENAME.match(File.basename(path)) or next
          Nabu::DocumentRef.new(
            source_id: manifest.id, id: "#{EdbEpidocParser::URN_PREFIX}#{match[1]}",
            path: File.expand_path(path)
          )
        end.sort_by(&:id)
      end

      def record_path?(rel)
        dir, name = rel.split("/", 2)
        dir == RECORDS_DIR && !name.include?("/") && RECORD_FILENAME.match?(name)
      end

      # Workdir-relative paths of every regular file INSIDE a top-level
      # directory (the zip's members all live under EDB/ or __MACOSX/);
      # dotfiles inside included (._EDB is one). Dot-dirs (the attic) and
      # loose top-level files are workdir furniture, never zip members —
      # the ZipFetch state file, and the fixture tree's README/manifest.
      def tree_files(workdir)
        return [] unless Dir.exist?(workdir)

        Dir.children(workdir).sort.flat_map do |top|
          dir = File.join(workdir, top)
          next [] if top.start_with?(".") || !File.directory?(dir)

          Dir.glob("**/*", File::FNM_DOTMATCH, base: dir).sort
             .select { |rel| File.file?(File.join(dir, rel)) }
             .map { |rel| File.join(top, rel) }
        end
      end

      def verify_pin!(fetch)
        return if fetch.not_modified? || fetch.sha == @pin

        raise Nabu::FetchError,
              "edb: downloaded artifact misses the release sha256 pin (expected #{@pin}, got " \
              "#{fetch.sha}) — Zenodo records are immutable, so this is corruption or an " \
              "unannounced re-release; verify #{RECORD_URL} and re-pin ZIP_URL + RELEASE_SHA256 " \
              "only after reading the record"
      end

      def fetch_notes(fetch, workdir)
        base =
          if fetch.not_modified?
            "not modified (304)"
          else
            records = Dir.glob(File.join(workdir, RECORDS_DIR, "EDB*.xml")).size
            "zenodo record 3575485 sha pin verified (#{records} records)"
          end
        [base, attic_notes(fetch.atticked)].compact.join("; ")
      end
    end
  end
end
