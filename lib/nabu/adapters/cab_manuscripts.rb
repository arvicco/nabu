# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"

require_relative "cab_manuscript_parser"
require_relative "../fetch/zip_fetch"
require_relative "../redirect_follow"
require_relative "../paced_crawl"
require_relative "source_read"

module Nabu
  module Adapters
    # The CAB manuscript transliterations — the Avestan liturgical
    # manuscripts transliterated in full by the Corpus Avesticum
    # Berolinense (Alberto Cantera, Freie Universität Berlin; the Avestan
    # Digital Archive's manuscripts), ceremony by ceremony: the Yasna, the
    # Yasna Rapithwin, the Visperad, the Videvdad and the Vištāsp Yašt.
    # Each manuscript as written — its own spellings, its corrections, its
    # lacunae — with the Pahlavi ritual instructions (nērang) and, in the
    # manuscripts "with Pahlavi translation", the Pahlavi version beside the
    # Avestan. Parser family cab-ms (CabManuscriptParser).
    #
    # == Upstream (read 2026-12-21)
    #
    # https://cab.geschkult.fu-berlin.de/exist/apps/cab/pages/tools/manuscript_full_viewer.html
    # — the "Manuscript Transliteration Viewer". Its ceremony select names
    # five types (CEREMONIES); modules/get_manuscripts.xql?type=<type>
    # answers the type's manuscript numbers as <option>s (yasna 21,
    # vishtasp 13 read today; the desk census of 2026-12-10 read rapithwin
    # 5, visperad 17, videvdad 20 — 76 listings), and
    # modules/get_manuscripttranslit.xql?manuscript=<type>/<number> one
    # manuscript's whole transliteration (yasna/0005: 1,021,956 bytes in
    # 8.7 s; vishtasp/5010: 249,028 bytes in 3.2 s). A manuscript that
    # serves two ceremonies is listed (and transliterated) under each.
    #
    # == Grains + reconciliation
    #
    # Grains: the ceremony listing (a census, held under map/), the
    # manuscript transliteration (TAKEN: one document per ceremony and
    # number), and the viewer's per-passage selection (get-passage — the
    # same transliteration cut by stanza; not taken). Document =
    # urn:nabu:cab-manuscripts:<type>.<number>; passage = one <ab> block
    # (urn tail = its xml:id, else <stanza>.<language>, "#<n>" on a repeated
    # id — the cab-corpus rule); empty blocks are skipped by rule. The crawl
    # reconciles held + ledgered against the listings' 76.
    #
    # == Licence (read 2026-12-21)
    #
    # The site-wide notice (pages/misc/disclaimer.html), verbatim: "Corpus
    # Avesticum Berolinense © 2018 by Alberto Cantera is licensed under
    # Creative Commons Attribution-NonCommercial-ShareAlike 4.0
    # International" → class nc. The manuscripts are pre-modern; the
    # transliteration is CAB's scholarly work. robots.txt answers 404.
    #
    # == fetch: the paced-crawl rail (architecture §19)
    #
    # One sync GETs the five listings (DELAY apart) into map/listing.json,
    # then runs the "manuscripts" lane: one paced GET per listed manuscript
    # not yet held, manuscripts/<type>/<number>.xml. 5 + 76 = 81 requests;
    # upstream builds each answer for 3–9 s, so with the 2 s pause the cone
    # is ~15 minutes and ~80 MB, one slice.
    class CabManuscripts < Nabu::Adapter
      SLUG = "cab-manuscripts"
      BASE_URL = "https://cab.geschkult.fu-berlin.de/exist/apps/cab"
      LISTING_URL = "#{BASE_URL}/modules/get_manuscripts.xql?type=%s".freeze
      MANUSCRIPT_URL = "#{BASE_URL}/modules/get_manuscripttranslit.xql?manuscript=%s".freeze
      VIEWER_URL = "#{BASE_URL}/pages/tools/manuscript_full_viewer.html".freeze
      # The viewer's ceremony select, in its order → display names.
      CEREMONIES = {
        "yasna" => "Yasna", "rapithwin" => "Yasna Rapithwin", "visperad" => "Visperad",
        "videvdad" => "Videvdad", "vishtasp" => "Vištāsp Yašt"
      }.freeze
      MAP_DIRNAME = "map"
      LISTING_FILE = "listing.json"
      MANUSCRIPTS_DIRNAME = "manuscripts"
      LEDGER_FILE = ".cab-manuscripts-crawl.json"
      URN_PREFIX = "urn:nabu:cab-manuscripts:"
      # A listed manuscript id is "<type>/<number>"; a listing <option>:
      OPTION = %r{<option>\s*([0-9A-Za-z]+)\s*</option>}
      # const: crawl politeness pause, not a corpus claim.
      DELAY = 2.0
      # The whole cone (76) in one slice.
      SLICE = 100
      TIMEOUT_ATTEMPTS = 3
      TIMEOUT_BACKOFF = 10.0
      OUTAGE_RUN = 3
      STUCK = "timeout-stuck"
      MANUSCRIPT_CRAWL = Nabu::PacedCrawl::Spec.new(
        name: "manuscripts", ledger_file: LEDGER_FILE,
        classes: { denied: "denied", empty: "empty", timeout: STUCK },
        delay: DELAY, slice: SLICE, timeout_attempts: TIMEOUT_ATTEMPTS, timeout_backoff: TIMEOUT_BACKOFF,
        outage_statuses: [:timeout], outage_run: OUTAGE_RUN,
        schedule: Nabu::PacedCrawl::Schedule.new(cadence: :per_phase, slices_per_phase: 1, stop_after_zero_slices: 3)
      )
      LEDGER_CLASSES = MANUSCRIPT_CRAWL.class_names.freeze
      DENIED_STATUSES = [403, 404].freeze
      TIMEOUT_PATTERN = /transport error for .*(timeout|timed out|execution expired)/i

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "CAB manuscript transliterations — the Avestan liturgical manuscripts, Corpus Avesticum Berolinense",
        license: "CC BY-NC-SA 4.0 (class nc). Site-wide notice, verbatim (cab.geschkult.fu-berlin.de, " \
                 "read 2026-12-21): \"Corpus Avesticum Berolinense © 2018 by Alberto Cantera is licensed " \
                 "under Creative Commons Attribution-NonCommercial-ShareAlike 4.0 International\"",
        license_class: "nc",
        upstream_url: VIEWER_URL,
        parser_family: "cab-ms",
        credit: "Corpus Avesticum Berolinense (Alberto Cantera, Freie Universität Berlin) — manuscript " \
                "transliterations"
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "CAB manuscript listing", zip_url: format(LISTING_URL, "yasna"), metadata_url: nil,
          state_subdir: "", liveness_only: true
        )]
      end

      def initialize(delay: DELAY, slice: SLICE, http: Nabu::ZipFetch.default_http,
                     timeout_backoff: TIMEOUT_BACKOFF, sleeper: ->(seconds) { sleep(seconds) })
        super()
        @delay = delay
        @slice = slice
        @timeout_backoff = timeout_backoff
        @http = http
        @sleeper = sleeper
        @listing_ids = {}
      end

      # -- fetch -------------------------------------------------------------

      # +force+ is part of the fetch interface; nothing here ever deletes.
      def fetch(workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
        FileUtils.mkdir_p(workdir)
        write_listing!(workdir, walk_listings!(progress))
        crawl = manuscript_crawl(workdir, progress: progress)
        report = crawl.slice!
        lines = report.lines
        lines.each { |line| progress&.call("#{line}\n") }
        abort_outage!(report) if report.outage_aborted?
        Nabu::FetchReport.new(sha: crawl_sha(workdir, held_ids(workdir), crawl.ledger), fetched_at: Time.now,
                              notes: lines.join("; "))
      end

      def paced_crawls(workdir, progress: nil)
        { MANUSCRIPT_CRAWL.name => manuscript_crawl(workdir, progress: progress) }
      end

      # The crawl-list hook (PacedCrawl.seeds_census?): a crawl started on
      # a never-synced tree fetches the ceremony listings (one GET per ceremony) first; a held list is left to
      # the syncs. The list's note, or nil when it was held.
      def ensure_crawl_census!(workdir, progress: nil)
        return nil if File.file?(listing_path(workdir))

        FileUtils.mkdir_p(workdir)
        write_listing!(workdir, walk_listings!(progress))
        "listing: #{held_listing_ids(workdir).size} id(s)"
      end

      # The manuscripts lane: the held listing's ids in listing order, held
      # = manuscripts/<type>/<number>.xml, one paced GET per id.
      def manuscript_crawl(workdir, progress: nil)
        Nabu::PacedCrawl::Engine.new(
          spec: MANUSCRIPT_CRAWL.with(delay: @delay, slice: @slice, timeout_backoff: @timeout_backoff),
          dir: workdir, progress: progress,
          universe: -> { held_listing_ids(workdir) },
          held: ->(id) { File.file?(manuscript_path(workdir, id)) },
          fetch_one: ->(id) { fetch_manuscript!(workdir, id) }
        )
      end

      # -- discover ----------------------------------------------------------

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        CEREMONIES.each_key do |type|
          Dir.glob(File.join(workdir, MANUSCRIPTS_DIRNAME, type, "*.xml")).each do |path|
            number = File.basename(path, ".xml")
            yield Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{type}.#{number}",
                                        path: File.expand_path(path),
                                        metadata: { "ceremony" => type, "manuscript" => number })
          end
        end
      end

      def discovery_skips(workdir)
        files = Dir.glob(File.join(workdir, "**", "*")).select { |path| File.file?(path) }
        strays = files.reject { |path| expected_file?(path) }.map { |path| path.delete_prefix("#{workdir}/") }.sort
        Nabu::Adapter::DiscoverySkips.new(unrecognized: strays.size,
                                          notes: strays.map { |rel| "non-corpus file: #{rel}" })
      end

      # -- parse -------------------------------------------------------------

      def parse(document_ref)
        type = document_ref.metadata.fetch("ceremony")
        xml = SourceRead.utf8_file(document_ref.path, label: "cab-manuscripts")
        number, blocks = CabManuscriptParser.new.parse(xml,
                                                       label: document_ref.id)
        kept = blocks.select { |b| b.text.match?(/\p{L}/) }
        raise Nabu::ParseError, "#{SLUG}: #{document_ref.id} holds no text block" if kept.empty?

        number ||= document_ref.metadata.fetch("manuscript")
        document = Nabu::Document.new(
          urn: document_ref.id, language: majority_language(kept), canonical_path: document_ref.path,
          title: "Manuscript #{number} — #{CEREMONIES.fetch(type)} (CAB transliteration)",
          metadata: { "ceremony" => type, "manuscript" => number,
                      "empty_blocks" => blocks.size - kept.size,
                      "facets" => { "ceremony" => { "value" => type } } }
        )
        add_passages(document, kept)
        document
      end

      private

      def expected_file?(path)
        path.include?("/#{ATTIC_DIRNAME}/") || File.basename(path).start_with?(".") ||
          path.match?(%r{/#{MANUSCRIPTS_DIRNAME}/(#{CEREMONIES.keys.join('|')})/[^/]+\.xml\z}) ||
          path.match?(%r{/#{MAP_DIRNAME}/#{Regexp.escape(LISTING_FILE)}\z}) ||
          File.basename(path).casecmp("readme.md").zero?
      end

      def add_passages(document, blocks)
        seen = Hash.new(0)
        blocks.each_with_index do |block, sequence|
          base = block.id || [block.stanza || "block", block.upstream_language || "av"].join(".")
          occurrence = (seen[base] += 1)
          tail = occurrence > 1 ? "#{base}##{occurrence}" : base
          document << Nabu::Passage.new(urn: "#{document.urn}:#{tail}", language: block.language,
                                        text: block.text, sequence: sequence,
                                        annotations: annotations_for(block, occurrence))
        end
      end

      def annotations_for(block, occurrence)
        {
          "stanza" => block.stanza, "block" => block.id, "n" => block.n, "folio" => block.folio,
          "rend" => block.rend,
          "upstream_language" => %w[paz pes].include?(block.upstream_language) ? block.upstream_language : nil,
          "corrections" => block.corrections.empty? ? nil : block.corrections,
          "repetition" => occurrence > 1 ? occurrence : nil
        }.compact
      end

      def majority_language(blocks)
        blocks.map(&:language).tally.max_by { |language, count| [count, language == "ave" ? 1 : 0] }.first
      end

      # -- fetch internals ---------------------------------------------------

      def walk_listings!(progress)
        ids = CEREMONIES.keys.each_with_index.flat_map do |type, index|
          @sleeper.call(@delay) if index.positive?
          numbers = listing_numbers!(type)
          progress&.call("CAB #{type}: #{numbers.size} manuscript(s)\n")
          numbers.map { |number| "#{type}/#{number}" }
        end
        raise FetchError, "#{SLUG}: every ceremony listing came back empty — upstream shape changed" if ids.empty?

        { "ids" => ids }
      end

      def listing_numbers!(type)
        response, = Nabu::RedirectFollow.get(format(LISTING_URL, type), http: @http, error: Nabu::FetchError,
                                                                        headers: request_headers)
        response.body.to_s.scan(OPTION).flatten.uniq
      end

      def write_listing!(workdir, listing)
        target = listing_path(workdir)
        FileUtils.mkdir_p(File.dirname(target))
        File.write("#{target}.tmp", "#{JSON.pretty_generate(listing)}\n")
        File.rename("#{target}.tmp", target)
        @listing_ids.delete(workdir)
      end

      def listing_path(workdir) = File.join(workdir, MAP_DIRNAME, LISTING_FILE)

      def held_listing_ids(workdir)
        @listing_ids[workdir] ||= begin
          path = listing_path(workdir)
          if File.file?(path)
            Array(JSON.parse(SourceRead.utf8_file(path, label: "cab-manuscripts listing"))["ids"])
          else
            []
          end
        end
      end

      def abort_outage!(report)
        ids = report.outage[:ids]
        raise FetchError, "#{SLUG} crawl aborted — upstream outage: #{ids.size} consecutive manuscript(s) " \
                          "failed (#{ids.join(', ')}); nothing ledgered for the run, the next sync resumes here"
      end

      # One GET → an Outcome: :ok (a transliteration with blocks, stored),
      # :denied (403/404, or a 200 that is not the viewer fragment), :empty
      # (the fragment with no <ab>), :timeout (a transport timeout).
      def fetch_manuscript!(workdir, id)
        response, = Nabu::RedirectFollow.get(format(MANUSCRIPT_URL, id), http: @http, error: Nabu::FetchError,
                                                                         accept: [200, *DENIED_STATUSES],
                                                                         headers: request_headers)
        return outcome(:denied, response) if DENIED_STATUSES.include?(response.status)

        body = response.body.to_s
        verdict = if body.include?("manuscript_viewer") then body.include?("<ab") ? :ok : :empty
                  else :denied
                  end
        store!(manuscript_path(workdir, id), body) if verdict == :ok
        outcome(verdict, response)
      rescue Nabu::FetchError => e
        raise unless e.message.match?(TIMEOUT_PATTERN)

        Nabu::PacedCrawl::Outcome.new(status: :timeout, evidence: { body_head: Nabu::PacedCrawl.body_head(e.message) })
      end

      def outcome(status, response)
        Nabu::PacedCrawl::Outcome.from_body(status, http_status: response.status, body: response.body)
      end

      def request_headers = { "User-Agent" => Nabu::WikiFetch::USER_AGENT }

      def store!(target, body)
        return if File.file?(target)

        FileUtils.mkdir_p(File.dirname(target))
        File.binwrite("#{target}.tmp", body)
        File.rename("#{target}.tmp", target)
      end

      # "yasna/0005" → manuscripts/yasna/0005.xml (the id's slash nests it).
      def manuscript_path(workdir, id) = File.join(workdir, MANUSCRIPTS_DIRNAME, "#{id}.xml")

      def held_ids(workdir)
        root = File.join(workdir, MANUSCRIPTS_DIRNAME, "")
        Dir.glob(File.join(root, "**", "*.xml")).map { |path| path.delete_prefix(root).delete_suffix(".xml") }.sort
      end

      def crawl_sha(workdir, held, ledger)
        listing = listing_path(workdir)
        census = File.file?(listing) ? Digest::SHA256.file(listing).hexdigest : ""
        classes = LEDGER_CLASSES.map { |key| ledger.fetch(key, []).sort }
        Digest::SHA256.hexdigest(JSON.generate([census, held, *classes]))
      end
    end
  end
end
