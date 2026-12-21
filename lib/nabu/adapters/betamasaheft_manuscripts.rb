# frozen_string_literal: true

require_relative "betamasaheft_authority"
require_relative "betamasaheft_ms_parser"
require_relative "betamasaheft_works"
require_relative "source_read"

module Nabu
  module Adapters
    # Beta maṣāḥǝft Manuscripts — the catalogue of Ethiopian and Eritrean
    # manuscripts of the Hiob-Ludolf-Zentrum (Univ. Hamburg): one TEI
    # record per manuscript (and per inscription, scroll, leaf), under one
    # directory per holding collection (`EMML/`, `LondonBritishLibrary/`,
    # `ES/`, `RIE/` …). The sister of the held `betamasaheft-works`: the
    # works are the texts, these are their witnesses. A thin composition
    # of the `betamasaheft-ms-tei` parser family (BetamasaheftMsParser);
    # the adapter owns identity, the selection rule, the licence gate and
    # the fetch.
    #
    # == Identity
    #
    # The filename stem IS the record id (== the TEI/@xml:id, "BLorient739";
    # unique across the repository — censused), so:
    #
    #   document urn  urn:nabu:betamasaheft-manuscripts:<stem>
    #   passage urn   <document-urn>:<citation>   (…:BLorient739:ms_i2.1.incipit)
    #
    # == Grains (census of the repository at 2026-12-20, 20,757 XML files)
    #
    #   20,553  manuscript records with the in-file CC BY-SA grant → documents
    #      193  files that are not records: the repo's packaging (build.xml,
    #           expath-pkg.xml, repo.xml), and per-manuscript sidecars —
    #           facsimile.xml image lists, transkribus*.xml HTR exports,
    #           <id>text.xml / edition.xml transcription fragments, one
    #           msDesc.xml fragment (the root is not a TEI record) → skipped
    #           by rule. Two records pull a sidecar in by XInclude
    #           (EMML4398, BMLacq720); the include is not resolved — their
    #           sidecar text (HTR output, no in-file licence) is not taken.
    #       10  John Rylands (Manchester) records whose metadata licence is
    #           CC BY-NC 4.0 ("Metadata made available for download is
    #           licensed under … CC BY-NC 4.0") → skipped by rule, named
    #    1      a record carrying any OTHER licence (or none) is UNRECOGNIZED,
    #           loudly — a licence drift upstream must never skip silently
    #
    # Of the 20,553: 2,687 quote the manuscript in Ethiopic script — 13,328
    # incipits (1.24M Ethiopic characters), 3,722 explicits (359k), 650
    # colophons (110k), 3,121 additions (270k), and 206 records with a
    # transcription in the body (1.58M); the other 17,866 are catalogue-only
    # documents (`text_layer: none`, the hmml-reading-room precedent: the
    # description IS the record). Typed origDate on 12,403 records; an
    # origPlace on 1,564 (1,384 with an id, INS 1,060 / LOC 520 / wd 7);
    # a repository id on 20,434; 6,043 records point 31,358 item titles at
    # 5,000-odd works.
    #
    # == Declared coarseness
    #
    # - Ethiopic-script units only (the Gǝʿǝz shelf's rule). Not taken: the
    #   Greek of five Aksumite inscriptions (RIE 270/271/275/185, 2,533
    #   Greek letters) and the Latin-transliterated Sabaic of 15 RIE
    #   editions — a later lane with their own language claims.
    # - Units in Tigrinya (ti → tir, 33) and Tigre (tig, 64) are taken
    #   since the lect registry holds the two languages (dry parse of
    #   2026-12-21: 23,477 passages on 2,685 documents, up 97 from 23,380
    #   on 2,682). Of the 19 units then on stray tags, 17 are taken since
    #   2026-12-21, each tag read from its records (the parser's LANGUAGES):
    #   "Gez" and "get" (a slip) are Gǝʿǝz, and ar 8 / grc 3 / he 1 tag
    #   Arabic, Greek and Hebrew written in Ethiopic script (→ ara, grc,
    #   heb) — expected 23,494 passages on 2,687 documents. Two still skip
    #   by rule, named per document: "cop" on a text that is not Coptic,
    #   "sv" on a Swedish sentence.
    # - The project's period keywords (Aks, PreAks, Paks1, Paks2, ZaMa, Gon,
    #   MoPe) ride metadata `periods`; they band no date (no ruled table).
    # - Hand dates (`handNote/date`) and the dates inside additions ride
    #   nowhere yet; only origDate dates the document.
    # - The repository (where the manuscript is now) is never the origin.
    #
    # == The authorities and the work links
    #
    # origPlace and repository refs resolve through the Places (LOC…) and
    # Institutions (INS…) records, fetched beside the manuscripts as
    # authority/places and authority/institutions (BetamasaheftAuthority).
    # Each record's work ids become metadata `related` — the works' own
    # urns (urn:nabu:betamasaheft-works:<LIT id>) — and the reference
    # producer turns them into kind=reference edges, so `nabu links` on a
    # held work shows its witnesses; a work held without text renders
    # "(not in catalog)" honestly.
    #
    # == License
    #
    # The PER-DOCUMENT in-file grant governs (the betamasaheft-works
    # D46-a stance): `<licence target="http://creativecommons.org/licenses/
    # by-sa/4.0/">` on 20,553 records (three spell the target with a stray
    # leading "#") → class attribution. The repositories carry no LICENSE
    # file; the Places and Institutions records carry the same grant.
    #
    # == fetch / sync policy
    #
    # Three sparse GitFetch clones scoped to `**/*.xml`: Manuscripts at the
    # root, Places and Institutions under authority/ (materialized_paths —
    # each with its own attic under .attic/authority/<name> and its own
    # mass-deletion breaker over its record files). A living catalogue
    # (pushed weekly) → sync_policy manual, wired: false until the first
    # real sync.
    class BetamasaheftManuscripts < Nabu::Adapter
      REPO_URL = "https://github.com/BetaMasaheft/Manuscripts"
      PLACES_URL = "https://github.com/BetaMasaheft/Places"
      INSTITUTIONS_URL = "https://github.com/BetaMasaheft/Institutions"

      SPARSE_PATHS = ["**/*.xml"].freeze
      AUTHORITY_DIR = "authority"
      PLACES_DIR = "places"
      INSTITUTIONS_DIR = "institutions"

      URN_PREFIX = "urn:nabu:betamasaheft-manuscripts:"

      BY_SA_TARGET = %r{creativecommons\.org/licenses/by-sa/}
      NONCOMMERCIAL = /Attribution-NonCommercial|CC BY-NC/
      TEI_ROOT = /<TEI[\s>]/
      MS_DESC = /<msDesc[\s>]/

      MANIFEST = Nabu::SourceManifest.new(
        id: "betamasaheft-manuscripts",
        name: "Beta maṣāḥǝft Manuscripts — the catalogue of Ethiopian manuscripts (Hiob-Ludolf-Zentrum, Hamburg)",
        license: "CC BY-SA 4.0 — the per-document in-file grant governs (<licence " \
                 "target=\"http://creativecommons.org/licenses/by-sa/4.0/\"> on every record taken; the " \
                 "10 John Rylands records licensed CC BY-NC 4.0 in-file are not taken). The Places and " \
                 "Institutions authority records carry the same grant. Cite Beta maṣāḥǝft " \
                 "(betamasaheft.eu), Hiob-Ludolf-Zentrum für Äthiopistik, Hamburg",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "betamasaheft-ms-tei"
      )

      def self.manifest = MANIFEST

      def self.upstream_repo_urls = [REPO_URL, PLACES_URL, INSTITUTIONS_URL]

      def self.materialized_paths = [AUTHORITY_DIR]

      # Parse is pure per ref: the only state is the per-workdir authority
      # memo (records read once, pure functions of the tree), which each
      # forked worker builds for itself. ~28 ms a record serially.
      def self.parallel_parse? = true

      # The work-witness edges (class note).
      def self.reference_edges? = true

      def self.reference_producer(catalog:, journal:)
        LibraryReferences.new(catalog: catalog, journal: journal, producer: "betamasaheft-manuscripts")
      end

      # One DocumentRef per BY-SA manuscript record, sorted by urn.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        scan(workdir).refs.each(&block)
      end

      def discovery_skips(workdir)
        scan(workdir).skips
      end

      def parse(document_ref)
        parser_for(document_ref.path).parse(document_ref.path, urn: document_ref.id)
      end

      def fetch(workdir, progress: nil, force: false)
        report = git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force,
                            sparse: SPARSE_PATHS)
        notes = [report.notes]
        { PLACES_DIR => places_url, INSTITUTIONS_DIR => institutions_url }.each do |name, url|
          result = fetch_authority!(workdir, name, url, progress: progress, force: force)
          notes << "#{name} #{result.sha[0, 12]}" << attic_notes(result.atticked)
        end
        report.with(notes: notes.compact.reject(&:empty?).join("; "))
      end

      private

      # Seams for tests (the house local-git pattern).
      def repo_url = REPO_URL
      def places_url = PLACES_URL
      def institutions_url = INSTITUTIONS_URL

      def fetch_authority!(workdir, name, url, progress:, force:)
        dir = File.join(workdir, AUTHORITY_DIR, name)
        GitFetch.sync!(repo_url: url, dir: dir,
                       attic_dir: File.join(workdir, ATTIC_DIRNAME, AUTHORITY_DIR, name),
                       progress: progress, sparse: SPARSE_PATHS,
                       guard: ->(doomed) { guard_authority_deletions!(dir, doomed, force: force) })
      rescue Shell::Error => e
        raise FetchError, "betamasaheft-manuscripts: the #{name} authority fetch failed for #{url}: #{e.message}"
      end

      # The breaker for an authority clone: its deletions never touch what
      # discover yields, so the shared guard cannot see them — the same
      # threshold over its record files instead (the aes ORAEC precedent).
      def guard_authority_deletions!(dir, doomed, force:)
        return if force || doomed.empty?

        held = Dir.glob(File.join(dir, "**", "*.xml")).size
        return if doomed.size <= MASS_DELETION_THRESHOLD * held

        raise SyncAborted.new(existing_count: held, would_withdraw_count: doomed.size,
                              threshold: MASS_DELETION_THRESHOLD)
      end

      # One parser per workdir: the authority index belongs to the tree the
      # record sits in (the attic walk parses against the live authorities —
      # the record's workdir is the one holding authority/).
      def parser_for(path)
        workdir = workdir_of(path)
        @parsers ||= {}
        @parsers[workdir] ||= BetamasaheftMsParser.new(authority: authority(workdir))
      end

      def authority(workdir)
        BetamasaheftAuthority.new(
          [File.join(workdir, AUTHORITY_DIR, PLACES_DIR), File.join(workdir, AUTHORITY_DIR, INSTITUTIONS_DIR)]
        )
      end

      # The source root a record path sits under: the nearest ancestor
      # holding authority/, else the record's top directory's parent.
      def workdir_of(path)
        dir = File.dirname(File.expand_path(path))
        loop do
          return dir if File.directory?(File.join(dir, AUTHORITY_DIR))

          parent = File.dirname(dir)
          return File.dirname(File.expand_path(path)) if parent == dir

          dir = parent
        end
      end

      Scan = Data.define(:refs, :skips)
      private_constant :Scan

      # One pass over every record file: cheap string peeks, no XML parsing.
      def scan(workdir)
        refs = []
        counts = Hash.new(0)
        unrecognized = []
        record_files(workdir).each do |path|
          verdict = classify(SourceRead.utf8_file(path, label: manifest.id))
          case verdict
          when :record then refs << ref_for(path)
          when :unrecognized
            unrecognized << "#{File.basename(path)}: in-file <licence> is neither the BY-SA grant nor the " \
                            "known CC BY-NC metadata licence"
          else counts[verdict] += 1
          end
        end
        Scan.new(refs: refs.sort_by(&:id), skips: skips(counts, unrecognized))
      end

      def skips(counts, unrecognized)
        notes = []
        if counts[:not_a_record].positive?
          notes << "#{counts[:not_a_record]} files that are not manuscript records (packaging, facsimile, " \
                   "HTR and transcription sidecars)"
        end
        notes << "#{counts[:noncommercial]} records licensed CC BY-NC in-file (not taken)" if
          counts[:noncommercial].positive?
        DiscoverySkips.new(skipped_by_rule: counts.values.sum, unrecognized: unrecognized.size,
                           notes: notes + unrecognized)
      end

      # Every XML under the workdir except the authority clones (Dir.glob's
      # `**` never enters dotdirs, so .attic stays out of live discovery).
      def record_files(workdir)
        authority = File.join(File.expand_path(workdir), AUTHORITY_DIR, "")
        Dir.glob(File.join(workdir, "**", "*.xml")).reject { |path| File.expand_path(path).start_with?(authority) }
      end

      def classify(content)
        return :not_a_record unless content.match?(TEI_ROOT) && content.match?(MS_DESC)

        target = content[/<licence\s[^>]*target="([^"]+)"/, 1]
        return :record if target&.match?(BY_SA_TARGET)
        return :noncommercial if content[%r{<licence[\s>].*?</licence>}m].to_s.match?(NONCOMMERCIAL)

        :unrecognized
      end

      def ref_for(path)
        stem = File.basename(path, ".xml")
        Nabu::DocumentRef.new(
          source_id: manifest.id, id: "#{URN_PREFIX}#{stem}", path: File.expand_path(path),
          metadata: { "stem" => stem, "collection_dir" => File.dirname(path).split(File::SEPARATOR).last }
        )
      end
    end
  end
end
