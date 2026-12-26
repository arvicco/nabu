# frozen_string_literal: true

require "fileutils"
require "json"

require_relative "ebl_atf_parser"
require_relative "ebl_museums"
require_relative "cdli"
require_relative "source_read"
require_relative "../fetch/file_fetch"
require_relative "../fetch/wiki_fetch"
require_relative "../fetch/zip_fetch"
require_relative "../paced_crawl"
require_relative "../redirect_follow"

module Nabu
  module Adapters
    # The eBL Fragmentarium adapter (P31-3): the Electronic Babylonian
    # Library's transliterated museum fragments — the Kuyunjik/Babylon
    # tablet mass behind the eBL Fragmentarium (ebl.badw.de, formerly
    # ebl.lmu.de) — through the atf family's eBL-ATF dialect
    # (EblAtfParser).
    #
    # == Upstream: the citable Zenodo snapshot, honestly 2023-10-18
    #
    # Bootstrap = Zenodo record 10018951 (DOI 10.5281/zenodo.10018951,
    # published 2023-10-18): ONE fragments.json (73,854,507 B, Zenodo md5
    # 71538e2d86c8ba6d47f499892bb3e5d3 verified byte-for-byte at fixture
    # time, sha256-pinned below) — a single-line JSON array of 23,289
    # fragment objects, every one carrying a non-empty eBL-ATF "atf" field
    # (the record packages TRANSLITERATED fragments only; the live
    # Fragmentarium had 37,296 at scout time). The record's companion zip is
    # the MIT-licensed retrieval code, not data — never fetched.
    #
    # == The refresh: the paced "batches" lane (architecture §19)
    #
    # The live API's retrieve-all endpoint
    # (https://ebl.badw.de/api/fragments/retrieve-all?skip=N, the route the
    # snapshot was built from) answers {"totalCount", "fragments"}: at most
    # 1000 transliterated fragments from offset N, the guest view —
    # restricted fragments are left out (totalCount 39,884 on 2026-12-26
    # against the statistics page's 40,351 transliterated: 467 restricted).
    # No sort, no date filter: the API offers no incremental read, so a
    # refresh is a whole read. Each answer takes minutes (one measured 188 s
    # for 7 MB — the server re-renders every fragment's ATF and asks its
    # photo store once per fragment); it failed over HTTP/2 at 64 s, and
    # gateways have dropped a slow answer with an empty reply at 150–200 s.
    # Net::HTTP speaks HTTP/1.1; the lane reads with a READ_TIMEOUT of
    # 20 min. robots.txt: "User-agent: * Crawl-delay: 10 Allow: /" → 10 s.
    #
    # The lane's items are the skips 0, 1000, … below totalCount, each held
    # as refresh/batches/skip-<NNNNNN>.json (upstream's body byte-verbatim,
    # tmp+rename, never deleted; refresh/ and the lane's ledger
    # .ebl-batches-crawl.json are declared in materialized_paths). The census is the first batch itself: its
    # totalCount fixes the read's item count, so the crawl-list hook
    # (ensure_crawl_census!) fetches skip 0 and nothing else. A batch
    # answering 5xx is the engine's unserved rule (asked once more,
    # recorded, asked again at the next run); a read timeout or a dropped
    # answer is a :timeout, retried after a backoff, and two in a row stop
    # the slice unledgered (the outage breaker); a 200 that is not a batch
    # envelope is not served. A new read later starts from a fresh refresh/
    # tree (the held one moved aside), since the census is the held first
    # batch.
    #
    # discover/parse read BOTH shapes: the snapshot as before, and every
    # held batch on top — a fragment held in a batch is read from it (the
    # newer edition), every other snapshot fragment from the snapshot, so a
    # partial read (the wider sample, a stopped run) only refreshes and adds
    # and never drops a held fragment. With no batch held the snapshot
    # parses exactly as it always did. A read of two hours over an unsorted
    # collection can skip or repeat fragments: a fragment met again in a
    # later batch is skipped by rule (first wins) and named, and once every
    # batch is held the read's unique fragments are reconciled against the
    # census totalCount (discovery_skips states the gap).
    #
    # == License: eBL's own statement, the deposit's two claims
    #
    # eBL's About page (the Library tab, https://ebl.badw.de/about/library;
    # its text in the project's frontend source, src/about/ui/
    # fragmentarium.tsx, read 2026-12-26): "The editions in the Library are
    # published under a Creative Commons Attribution-NonCommercial-
    # ShareAlike 4.0 International License, which allows the non-commercial
    # redistribution of material as long as appropriate credit is given."
    # The JOHD data paper (10.5334/johd.148, 2024) License section agrees:
    #   "eBL fragments Python code: MIT License
    #    Data (fragments.json): Attribution-NonCommercial-ShareAlike 4.0
    #    International (CC BY-NC-SA 4.0)."
    # The Zenodo record's own license field said cc-by-4.0. Class nc;
    # photographs need per-institution consent and are entirely out of
    # scope (never fetched).
    #
    # == Identity and grain
    #
    # Document = the museum-number fragment: urn:nabu:ebl:k.11360 (urn_for
    # is the ONE minting rule — NFC, downcased, whitespace → "." for the
    # one "U.7321 ?" id; "," and "?" ride verbatim). Both shapes carry the
    # museum number as "_id", so a fragment keeps its urn across snapshot
    # and refresh. Passage = the line within face/column, the family
    # grain. The one byte-identical duplicate _id at the snapshot (K.5808)
    # skips by rule, first wins. 66 fragments whose atf carries only
    # state/structure lines parse to zero-passage documents ("text_layer"
    # => "none", the metadata-only precedent); upstream's three workflow
    # test fragments (Test.Fragment &c.) are catalogued as the data
    # honestly is.
    #
    # == The live API's shapes (the refreshed fragments)
    #
    # Read off the first retrieve-all batch (2026-12-26): "accession" is now
    # an object ({"prefix", "number", "suffix"}) beside "accessionLegacy",
    # the snapshot's string — the string is kept (accessionLegacy, else the
    # object joined "prefix.number" + suffix, the museum-number rule);
    # "museum" is now a code ("THE_BRITISH_MUSEUM") — EblMuseums maps it to
    # the name the snapshot used, so a held fragment's museum facet does not
    # change. "archaeology" ({"site", "excavationNumber", "findspotId",
    # "isRegularExcavation", "date"}, 129 of the first 1000) gives the
    # find-site: "site" rides as metadata "findspot" (the place lane) and
    # the excavation number verbatim; its "date" is the EXCAVATION's (1847,
    # 1878–1882), never the tablet's — left out. The "date" object gained
    # the Assyrian eponym ({"eponym": {"date": "648", "name"}}, read by the
    # timeline) and, for a king, carries only {"orderGlobal"} where the
    # snapshot named the king and his reign — the timeline then bands such
    # a date by its period. Deliberately coarse (not carried): "dateLegacy"
    # (empty, or "Unknown Ruler"), "colophon" (owners and scribes, often
    # broken: prose for a future people lane), "namedEntities" (ids and
    # types only, no names), "ocredSigns" (machine sign readings, the
    # "signs" stance), "hasPhoto"/"mediaSummary"/"cdliImages" (photographs
    # are out of scope), "acquisitions" (the modern purchase: supplier,
    # year, words), "traditionalReferences"/"fincke" (catalogue
    # references), "realia"/"realiaInfo", "isInteresting", "subcollection"
    # (empty), "museumLegacy", and the top-level "period" (a sort key only).
    #
    # == Catalog metadata → metadata, facets, edges
    #
    # script.period (closed 14-value vocabulary, "None" = upstream's
    # no-value sentinel) / genres (hierarchical category paths, first path
    # facets as "A/B/C") / collection / museum → facets. The structured
    # king-year "date" field (39 fragments) and "datesInText" ride
    # verbatim (the timeline reads "date": the Seleucid era, a named king's
    # reign, an eponym year, else the period band). externalNumbers ride
    # verbatim; edges minted per the P25-1
    # edge-worthiness rule: cdliNumber (18,610 = 79.9% of fragments) →
    # urn:nabu:cdli:p… through Cdli.urn_for (dangling-but-stable into the
    # P31-2 space), editedInOraccProject + cdliNumber → urn:nabu:oracc:
    # <project>:<P> (the ORACC id IS the CDLI number), bdtnsNumber →
    # "bdtns:<n>" (the CDLI concordance space); unschemed numbers
    # (bmIdNumber &c.) stay metadata. NOT carried: "record" (edit-workflow
    # history), "signs" (the sign-reading layer is NOT reliably
    # line-aligned — 2,169 of 23,222 misalign against the text lines, so
    # per-line attachment would lie; it stays in canonical for a future
    # enrichment), "joins" (empty on every snapshot fragment).
    #
    # == Language and lemma honesty
    #
    # No language field exists; eBL-ATF's own default is Akkadian, and the
    # first text line's %-shift decides sux docs (EblAtfParser class note).
    # #lem exists on ONE fragment (71 lines, BM.47447) — carried verbatim
    # as line annotations, nothing reaches the lemma index; sources.yml
    # pins lemma_tier: silver defensively (the cdli discipline).
    class Ebl < Nabu::Adapter
      SNAPSHOT_URL = "https://zenodo.org/records/10018951/files/fragments.json"
      FILENAME = "fragments.json"

      # sha256 of the 73,854,507-byte fragments.json, computed from the
      # 2026-07-19 census download whose md5 matched the Zenodo record's
      # published checksum (71538e2d86c8ba6d47f499892bb3e5d3) exactly.
      SNAPSHOT_SHA256 = "4e970d8713315ca9559fb9dfd79956d5b19b1debb9941c22f8bed0339745d753"

      URN_PREFIX = "urn:nabu:ebl:"

      # The refresh lane (class note).
      RETRIEVE_ALL_URL = "https://ebl.badw.de/api/fragments/retrieve-all?skip=%d"
      REFRESH_DIRNAME = "refresh"
      BATCHES_DIRNAME = "batches"
      LEDGER_FILE = ".ebl-batches-crawl.json"
      # The skip of the first batch: the census (its totalCount).
      FIRST = "000000"
      # const: upstream's batch size (RETRIEVE_ALL_LIMIT in the eBL API's
      # fragment repository) — the skips step by it
      BATCH_SIZE = 1000
      # const: robots.txt "Crawl-delay: 10"
      DELAY = 10.0
      # const: the measured time one batch takes to answer (188 s,
      # 2026-12-26), rounded up — the price of a read never sliced
      ANSWER_SECONDS = 190.0
      # const: the read timeout of one batch (a 7 MB answer that takes
      # minutes; the measuring read asked at least 15 min)
      READ_TIMEOUT = 20 * 60
      OPEN_TIMEOUT = 60
      # const: five batches a slice (about 17 min at the measured pace)
      SLICE = 5
      TIMEOUT_ATTEMPTS = 2
      TIMEOUT_BACKOFF = 60.0
      DENIED_STATUSES = [403].freeze
      TIMEOUT_PATTERN = /transport error for .*(timeout|timed out|execution expired|end of file|EOFError)/i
      BATCH_CRAWL = Nabu::PacedCrawl::Spec.new(
        name: "batches", ledger_file: LEDGER_FILE,
        classes: { denied: "denied", empty: "empty", timeout: "timeout-stuck" },
        delay: DELAY, slice: SLICE, timeout_attempts: TIMEOUT_ATTEMPTS, timeout_backoff: TIMEOUT_BACKOFF,
        outage_statuses: [:timeout], outage_run: 2, answer_seconds: ANSWER_SECONDS,
        # One whole read (40 batches, about 2 h 15 min) a phase at most; it
        # loads at its end only (a load re-reads the whole source).
        schedule: Nabu::PacedCrawl::Schedule.new(cadence: :per_phase, slices_per_phase: 8, stop_after_zero_slices: 2,
                                                 periodic_load: nil)
      )

      # The upstream license statements, verbatim (class note).
      LICENSE_EBL = "The editions in the Library are published under a Creative Commons " \
                    "Attribution-NonCommercial-ShareAlike 4.0 International License, which allows the " \
                    "non-commercial redistribution of material as long as appropriate credit is given."
      LICENSE_JOHD = "Data (fragments.json): Attribution-NonCommercial-ShareAlike 4.0 " \
                     "International (CC BY-NC-SA 4.0)."
      MANIFEST = Nabu::SourceManifest.new(
        id: "ebl",
        name: "eBL Fragmentarium — Electronic Babylonian Library transliterated fragments " \
              "(Zenodo 10018951 snapshot, 2023-10-18; refreshed from the live API)",
        license: "CC BY-NC-SA 4.0 (class nc). eBL's About page (Library), verbatim, read 2026-12-26: " \
                 "\"#{LICENSE_EBL}\" The JOHD data paper (10.5334/johd.148) License section agrees: " \
                 "\"#{LICENSE_JOHD}\" The Zenodo record 10018951 license field said cc-by-4.0. " \
                 "Photographs out of scope entirely",
        license_class: "nc",
        upstream_url: "https://doi.org/10.5281/zenodo.10018951",
        parser_family: "atf"
      )

      # %-shift codes → stored codes (the ebl-atf.md shift table; consulted
      # only for a first text line's LEADING shift — EblAtfParser class
      # note). Every Akkadian variety folds to akk; %sux and %es (Emesal, a
      # Sumerian register with no ISO code of its own) to sux; the Greek-
      # script varieties keep their language. Unmapped (%su typo, 1
      # fragment) falls to the akk default, verbatim kept.
      SHIFT_LANGUAGES = {
        "sux" => "sux", "SUX" => "sux", "es" => "sux", "suxgrc" => "sux",
        "n" => "akk", "ma" => "akk", "mb" => "akk", "na" => "akk", "nb" => "akk",
        "lb" => "akk", "sb" => "akk", "a" => "akk", "akk" => "akk", "eakk" => "akk",
        "oakk" => "akk", "ur3akk" => "akk", "oa" => "akk", "ob" => "akk",
        "akkgrc" => "akk"
      }.freeze

      # Catalog string fields carried into document metadata verbatim
      # (non-empty, NFC); accession and museum are read through their own
      # rules (the live API's shapes, class note).
      STRING_FIELDS = %w[description publication collection].freeze

      # Upstream's explicit no-value sentinel in script fields.
      NONE_SENTINEL = "None"

      def self.manifest
        MANIFEST
      end

      # urn:nabu:ebl:k.11360 from the museum-number _id — the ONE minting
      # rule (NFC, downcase, whitespace runs → ".").
      def self.urn_for(id)
        "#{URN_PREFIX}#{Normalize.nfc(id.to_s.strip).downcase.gsub(/\s+/, '.')}"
      end

      # cdliNumber / editedInOraccProject / bdtnsNumber concordances
      # (class note).
      def self.reference_edges? = true

      def self.reference_producer(catalog:, journal:)
        LibraryReferences.new(catalog: catalog, journal: journal, producer: "ebl")
      end

      # HEAD the Zenodo artifact: reachability + Last-Modified drift against
      # the .file-fetch.json pin. metadata_url nil — the Zenodo API body
      # carries volatile stats that would false-alarm (the tlhdig/diorisis
      # lesson); the license field re-reads at any real refetch.
      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: FILENAME, zip_url: SNAPSHOT_URL, metadata_url: nil,
          state_subdir: "", state_file: Nabu::FileFetch::STATE_FILE
        )]
      end

      # The batches lane's tree and ledger beside the snapshot (the
      # declared-materializations rule, architecture §5).
      def self.materialized_paths = [REFRESH_DIRNAME, LEDGER_FILE]

      # +pin+ overrides the snapshot sha (tests; a deliberate owner re-pin).
      # +delay+ / +slice+ / +timeout_backoff+ / +http+: the batches lane's
      # knobs (tests).
      def initialize(pin: SNAPSHOT_SHA256, delay: DELAY, slice: SLICE, timeout_backoff: TIMEOUT_BACKOFF, http: nil)
        super()
        @pin = pin
        @delay = delay
        @slice = slice
        @timeout_backoff = timeout_backoff
        @http = http
        @index_cache = {}
        @fragments = {}
      end

      # One ref per fragment: the snapshot's not held in a batch, sorted by
      # urn, then each held batch's in batch order, sorted by urn within
      # (parse then reads one batch at a time). With no batch held these are
      # the snapshot's refs exactly as before. The K.5808 byte-identical
      # twin and a fragment met again in a later batch skip by rule (first
      # wins). A pre-fetch workdir yields nothing.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        index(workdir)[:refs].each(&block)
      end

      def discovery_skips(workdir)
        found = index(workdir)
        notes = found[:repeated].map { |id, (first, again)| "#{id}: met again in #{again} (first in #{first})" }
        notes.concat(reconciliation_notes(workdir, found))
        DiscoverySkips.new(skipped_by_rule: found[:duplicates] + found[:repeated].size, notes: notes)
      end

      def parse(document_ref)
        fragment = fragment_for(document_ref)
        parser.parse(
          fragment.fetch("atf").to_s, urn: document_ref.id, path: document_ref.path,
                                      title_fallback: Normalize.nfc(fragment.fetch("_id")),
                                      metadata: fragment_metadata(fragment)
        )
      rescue ValidationError => e
        raise ParseError, "#{document_ref.path}: #{document_ref.id}: #{e.message}"
      end

      # FileFetch with the phases driven by hand so the sha pin is checked
      # BETWEEN download and any tree mutation (the tlhdig choreography); a
      # 304 replays the stored pin and touches nothing. The refresh tree is
      # the batches lane's, never an upstream deletion of the snapshot's;
      # the lane runs as a crawl (paced_crawls), never here.
      def fetch(workdir, progress: nil, force: false)
        fetch = Nabu::FileFetch.new(url: SNAPSHOT_URL, dir: workdir, filename: FILENAME,
                                    attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress,
                                    keep: self.class.materialized_paths)
        fetch.prepare!
        verify_pin!(fetch)
        guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
        fetch.complete!
        Nabu::FetchReport.new(sha: fetch.sha, fetched_at: Time.now, notes: fetch_notes(fetch))
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "ebl fetch failed into #{workdir}: #{e.message}"
      end

      # The paced lanes (the chain and trickle seam): the batches lane.
      def paced_crawls(workdir, progress: nil)
        { BATCH_CRAWL.name => batch_crawl(workdir, progress: progress) }
      end

      # The crawl-list hook (PacedCrawl.seeds_census?): the census is the
      # first batch (its totalCount), fetched here when not held — one
      # request of a few minutes; a held first batch is left as it is.
      def ensure_crawl_census!(workdir, progress: nil)
        return nil if File.file?(batch_path(workdir, FIRST))

        outcome = fetch_batch!(workdir, FIRST)
        unless outcome.ok?
          status = [outcome.status, outcome.http_status && "HTTP #{outcome.http_status}"].compact.join(" ")
          raise FetchError, "ebl: the first retrieve-all batch (the census) was not served (#{status})"
        end

        note = "census: totalCount #{census_total(workdir)} → #{universe(workdir).size} batch(es)"
        progress&.call("#{note}\n")
        note
      end

      # The batches lane: the skips below the census totalCount, in order.
      def batch_crawl(workdir, progress: nil)
        Nabu::PacedCrawl::Engine.new(
          spec: BATCH_CRAWL.with(delay: @delay, slice: @slice, timeout_backoff: @timeout_backoff),
          dir: workdir, progress: progress,
          universe: -> { universe(workdir) },
          held: ->(skip) { File.file?(batch_path(workdir, skip)) },
          fetch_one: ->(skip) { fetch_batch!(workdir, skip) }
        )
      end

      # The census totalCount the held first batch carries (nil before it),
      # read once per file state (the engine asks its universe often).
      def census_total(workdir)
        path = batch_path(workdir, FIRST)
        return nil unless File.file?(path)

        stat = File.stat(path)
        @census ||= {}
        @census[[path, stat.size, stat.mtime]] ||= begin
          total = batch_envelope(path)["totalCount"]
          total.is_a?(Integer) && !total.negative? ? total : nil
        end
      end

      # Where the batch of +skip+ ("001000") is held.
      def batch_path(workdir, skip) = File.join(refresh_dir(workdir), BATCHES_DIRNAME, "skip-#{skip}.json")

      private

      def verify_pin!(fetch)
        return if fetch.not_modified? || fetch.sha == @pin

        raise Nabu::FetchError,
              "ebl: downloaded fragments.json misses the sha256 pin (expected #{@pin}, " \
              "got #{fetch.sha}) — the Zenodo versioned deposit is immutable, so this is " \
              "corruption or tampering; verify #{SNAPSHOT_URL} against the record before re-pinning"
      end

      def fetch_notes(fetch)
        base = fetch.not_modified? ? "not modified (304)" : "Zenodo 10018951 sha pin verified"
        [base, attic_notes(fetch.atticked)].compact.join("; ")
      end

      # -- discovery index ------------------------------------------------------

      def snapshot_path(workdir) = File.expand_path(File.join(workdir, FILENAME))

      def refresh_dir(workdir) = File.join(workdir, REFRESH_DIRNAME)

      # The census skips, zero-padded ("000000", "001000", …): empty before
      # the first batch is held.
      def universe(workdir)
        total = census_total(workdir) or return []

        (0...[total, 1].max).step(BATCH_SIZE).map { |skip| format("%06d", skip) }
      end

      # The held batches, in skip order: [[skip, absolute path]].
      def held_batches(workdir)
        Dir.glob(File.join(refresh_dir(workdir), BATCHES_DIRNAME, "skip-*.json")).map do |path|
          [File.basename(path, ".json").delete_prefix("skip-"), File.expand_path(path)]
        end.sort
      end

      def index(workdir)
        snapshot = snapshot_path(workdir)
        batches = held_batches(workdir)
        @index_cache[[snapshot, File.file?(snapshot), batches]] ||= build_index(snapshot, batches)
      end

      def build_index(snapshot, batches)
        refs = {}
        duplicates = 0
        if File.file?(snapshot)
          fragments(snapshot).each_with_index do |fragment, position|
            urn = self.class.urn_for(fragment.fetch("_id"))
            if refs.key?(urn)
              duplicates += 1 # first block wins, the house rule
            else
              refs[urn] = ref_for(urn, snapshot, position)
            end
          end
        end
        fresh, repeated = batch_refs(batches)
        order = batches.each_with_index.to_h { |(_, path), position| [path, position] }
        held = refs.reject { |urn, _| fresh.key?(urn) }.values.sort_by!(&:id)
        { refs: held + fresh.values.sort_by { |ref| [order.fetch(ref.path), ref.id] },
          duplicates: duplicates, repeated: repeated, unique: fresh.size,
          read: fresh.size + repeated.size, batches: batches.map(&:first) }
      end

      # Every held batch's fragments, first wins: [{urn => ref}, {_id =>
      # [the batch it was first in, the batch it was met again in]}].
      def batch_refs(batches)
        fresh = {}
        first_in = {}
        repeated = {}
        batches.each do |skip, path|
          batch_envelope(path)["fragments"].each_with_index do |fragment, position|
            id = fragment.fetch("_id")
            urn = self.class.urn_for(id)
            if fresh.key?(urn)
              repeated[id] = [first_in.fetch(urn), "skip-#{skip}"]
            else
              fresh[urn] = ref_for(urn, path, position)
              first_in[urn] = "skip-#{skip}"
            end
          end
        end
        [fresh, repeated]
      end

      def ref_for(urn, path, position)
        Nabu::DocumentRef.new(source_id: manifest.id, id: urn, path: path, metadata: { "index" => position })
      end

      # The read against its census: the batches held of the census, and —
      # once every batch is held — the unique fragments read against
      # totalCount (a read without a sort can skip fragments).
      def reconciliation_notes(workdir, found)
        total = census_total(workdir)
        return [] if total.nil?

        expected = universe(workdir)
        missing = expected - found[:batches]
        line = "refresh read: #{found[:batches].size} of #{expected.size} batch(es) held; " \
               "#{found[:read]} fragment(s) read, #{found[:repeated].size} met again, #{found[:unique]} unique; " \
               "census totalCount #{total}"
        return ["#{line}; read in progress (#{missing.size} batch(es) not held)"] unless missing.empty?

        gap = total - found[:unique]
        return ["#{line} — reconciles"] if gap.zero?

        words = if gap.positive?
                  "#{gap} fragment(s) the read did not return (upstream serves no sort)"
                else
                  "#{-gap} fragment(s) more than the census"
                end
        ["#{line} — #{words}"]
      end

      # The snapshot array (73.9 MB, read once per sync and kept) or a
      # batch's fragments (only the last batch kept: parse reads them in
      # batch order).
      def fragments(path)
        return @fragments[path] if @fragments.key?(path)

        if File.basename(path) == FILENAME
          @fragments[path] = parse_json(path)
        else
          @fragments.delete_if { |held, _| File.basename(held) != FILENAME }
          @fragments[path] = batch_envelope(path)["fragments"]
        end
      end

      def batch_envelope(path)
        envelope = parse_json(path)
        raise ParseError, "#{path}: not a retrieve-all batch (no fragments array)" unless
          envelope.is_a?(Hash) && envelope["fragments"].is_a?(Array)

        envelope
      end

      def parse_json(path)
        JSON.parse(SourceRead.utf8_file(path, label: "ebl"))
      rescue JSON::ParserError => e
        raise ParseError, "#{path}: not valid JSON: #{e.message}"
      end

      def fragment_for(document_ref)
        fragments(document_ref.path).fetch(document_ref.metadata.fetch("index"))
      end

      def parser
        EblAtfParser.new(language_map: SHIFT_LANGUAGES, default_language: "akk")
      end

      # -- the batches lane -----------------------------------------------------

      # One GET → an Outcome: :ok (a batch envelope with fragments, stored
      # byte-verbatim), :empty (an envelope with none — the census shrank),
      # :denied (403), :unserved (a 200 that is no envelope), :timeout (a
      # read timeout or a dropped answer). A 5xx raises through
      # RedirectFollow — the engine's unserved rule; anything else (a 429
      # past its one Retry-After, a 3xx loop) stops the read.
      def fetch_batch!(workdir, skip)
        response, = Nabu::RedirectFollow.get(format(RETRIEVE_ALL_URL, Integer(skip, 10)),
                                             http: http, error: Nabu::FetchError,
                                             accept: [200, *DENIED_STATUSES], headers: request_headers)
        return outcome(:denied, response) if DENIED_STATUSES.include?(response.status)

        body = response.body.to_s.b
        envelope = batch_body(body)
        return outcome(:unserved, response) if envelope.nil?
        return outcome(:empty, response) if envelope["fragments"].empty?

        store!(batch_path(workdir, skip), body)
        outcome(:ok, response)
      rescue Nabu::FetchError => e
        raise unless e.message.match?(TIMEOUT_PATTERN)

        Nabu::PacedCrawl::Outcome.new(status: :timeout, evidence: { body_head: Nabu::PacedCrawl.body_head(e.message) })
      end

      # The parsed envelope of a batch body, nil when it is none.
      def batch_body(body)
        envelope = JSON.parse(body.dup.force_encoding(Encoding::UTF_8))
        envelope.is_a?(Hash) && envelope["fragments"].is_a?(Array) ? envelope : nil
      rescue JSON::ParserError
        nil
      end

      def outcome(status, response)
        Nabu::PacedCrawl::Outcome.from_body(status, http_status: response.status, body: response.body)
      end

      # The lane's own connection: the vendored certificate store, HTTP/1.1
      # (Net::HTTP), and a read timeout long enough for one batch.
      def http
        @http ||= Faraday.new(ssl: { verify: true, cert_store: Nabu::ZipFetch.extra_cert_store },
                              request: { timeout: READ_TIMEOUT, open_timeout: OPEN_TIMEOUT })
      end

      def request_headers = { "User-Agent" => Nabu::WikiFetch::USER_AGENT, "Accept" => "application/json" }

      def store!(target, body)
        return if File.file?(target)

        FileUtils.mkdir_p(File.dirname(target))
        File.binwrite("#{target}.tmp", body)
        File.rename("#{target}.tmp", target)
      end

      # -- catalog metadata -----------------------------------------------------

      def fragment_metadata(fragment)
        metadata = {}
        string_fields(fragment, metadata)
        script_fields(fragment, metadata)
        structured_fields(fragment, metadata)
        archaeology_fields(fragment, metadata)
        facets = build_facets(fragment)
        metadata["facets"] = facets unless facets.empty?
        related = related_edges(fragment)
        metadata["related"] = related unless related.empty?
        metadata
      end

      # The order of the snapshot's keys is kept (description, publication,
      # collection, museum, accession, notes, introduction).
      def string_fields(fragment, metadata)
        STRING_FIELDS.each do |field|
          value = fragment[field].to_s.strip
          metadata[field] = Normalize.nfc(value) unless value.empty?
        end
        museum = EblMuseums.name(fragment["museum"])
        metadata["museum"] = Normalize.nfc(museum) if museum
        accession = accession_of(fragment)
        metadata["accession"] = Normalize.nfc(accession) unless accession.empty?
        notes = fragment.dig("notes", "text").to_s.strip
        metadata["notes"] = Normalize.nfc(notes) unless notes.empty?
        introduction = fragment.dig("introduction", "text").to_s.strip
        metadata["introduction"] = Normalize.nfc(introduction) unless introduction.empty?
      end

      # The snapshot's string; the live API's accessionLegacy string, else
      # its {"prefix", "number", "suffix"} object joined as a museum number.
      def accession_of(fragment)
        value = fragment["accession"]
        return value.to_s.strip unless value.is_a?(Hash)

        legacy = fragment["accessionLegacy"].to_s.strip
        return legacy unless legacy.empty?

        prefix, number, suffix = value.values_at("prefix", "number", "suffix").map { |part| part.to_s.strip }
        return "" if prefix.empty? && number.empty?

        "#{[prefix, number].reject(&:empty?).join('.')}#{suffix}"
      end

      def script_fields(fragment, metadata)
        script = fragment["script"] || {}
        period = script["period"].to_s.strip
        metadata["period"] = period unless period.empty? || period == NONE_SENTINEL
        modifier = script["periodModifier"].to_s.strip
        metadata["period_modifier"] = modifier unless modifier.empty? || modifier == NONE_SENTINEL
        metadata["script_uncertain"] = true if script["uncertain"] == true
      end

      def structured_fields(fragment, metadata)
        metadata["genres"] = fragment["genres"] unless Array(fragment["genres"]).empty?
        metadata["projects"] = fragment["projects"] unless Array(fragment["projects"]).empty?
        oracc = fragment["editedInOraccProject"].to_s.strip
        metadata["edited_in_oracc"] = oracc unless oracc.empty?
        metadata["date"] = fragment["date"] if fragment["date"]
        metadata["dates_in_text"] = fragment["datesInText"] unless Array(fragment["datesInText"]).empty?
        numbers = external_numbers(fragment)
        metadata["external_numbers"] = numbers unless numbers.empty?
        dimensions = dimensions_of(fragment)
        metadata["dimensions"] = dimensions unless dimensions.empty?
      end

      # The live API's find-site (class note): the site as "findspot", the
      # excavation number verbatim; the excavation's own date never.
      def archaeology_fields(fragment, metadata)
        archaeology = fragment["archaeology"]
        return unless archaeology.is_a?(Hash)

        site = archaeology["site"].to_s.strip
        metadata["findspot"] = Normalize.nfc(site) unless site.empty?
        number = archaeology["excavationNumber"]
        metadata["excavation_number"] = number if number.is_a?(Hash) && number.values.any? { |part| !part.to_s.empty? }
      end

      def external_numbers(fragment)
        (fragment["externalNumbers"] || {}).reject { |_scheme, value| value.to_s.strip.empty? }
      end

      def dimensions_of(fragment)
        %w[width length thickness].each_with_object({}) do |side, dimensions|
          value = fragment.dig(side, "value")
          dimensions[side] = value if value
        end
      end

      def build_facets(fragment)
        facets = {}
        museum = EblMuseums.name(fragment["museum"])
        { "period" => period_facet(fragment), "genre" => genre_facet(fragment),
          "collection" => fragment["collection"], "museum" => museum }.each do |facet, value|
          value = value.to_s.strip
          facets[facet] = { "value" => Normalize.nfc(value) } unless value.empty?
        end
        facets
      end

      def period_facet(fragment)
        period = fragment.dig("script", "period").to_s.strip
        period == NONE_SENTINEL ? nil : period
      end

      # The first genre's category path, the corpus's own hierarchy
      # ("ARCHIVAL/Administrative/Receipts"); all genres ride metadata.
      def genre_facet(fragment)
        first = Array(fragment["genres"]).first
        first && Array(first["category"]).join("/")
      end

      # The P25-1 edge-worthiness rule (class note): schemed concordances
      # mint edges, bare strings stay metadata.
      def related_edges(fragment)
        numbers = external_numbers(fragment)
        related = []
        if (cdli = numbers["cdliNumber"])
          related << Cdli.urn_for(cdli)
          oracc = fragment["editedInOraccProject"].to_s.strip
          related << "urn:nabu:oracc:#{oracc}:#{cdli}" unless oracc.empty?
        end
        related << "bdtns:#{numbers['bdtnsNumber']}" if numbers["bdtnsNumber"]
        related.uniq
      end
    end
  end
end
