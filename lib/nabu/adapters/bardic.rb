# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"

require_relative "bardic_page_parser"
require_relative "../fetch/wiki_fetch"
require_relative "../fetch/zip_fetch"
require_relative "../redirect_follow"
require_relative "../paced_crawl"
require_relative "source_read"

module Nabu
  module Adapters
    # The Bardic Poetry Database (bardic.celt.dias.ie) — Katharine Simms's
    # catalogue of the poems of the Irish and Scottish professional poets,
    # c.1200–1650 (Department of History, Trinity College Dublin; updated
    # and expanded by Mícheál Hoyne at the Dublin Institute for Advanced
    # Studies), married from 2017 with the texts of the TCD Bardic Poetry
    # project (Damian McManus; transcripts by Eoghan Ó Raghallaigh,
    # Catherine Saunders, Muiris Ó Raghallaigh and Eoin Mac Cárthaigh).
    # Each poem's page gives its period (thirds of a century), area,
    # class, poet and patron, the five earliest manuscripts, prints,
    # metre, motifs and apologues and, for most poems, the text: as
    # published where an edition existed, else the project's transcript
    # from a manuscript. Parser family bardic-html.
    #
    # == Upstream (read 2026-12-26)
    #
    # https://bardic.celt.dias.ie/?submit=submitted lists every poem by
    # first line: "1965 results", 1,965 links /poem/<id>, ids 1–2008 with
    # gaps. A poem page is 4–55 KB and answers in 0.7–1.1 s (gunicorn).
    # robots.txt answers 404 (no rules); no terms of use are stated.
    #
    # == Grains + reconciliation
    #
    # Taken: the poem page (document = poem, urn:nabu:bardic:<id>; passage
    # = one numbered stanza, …:<id>:<stanza>). The index is the census and
    # the about page the licence (both held under map/, never documents).
    # Rejected: the search form (/) and every filtered search over the same
    # records (/?submit=submit&<field>=<code>), and /poemredirect — query
    # views, never fetched; a held map/search.html (the fixture specimen)
    # is skipped by rule. Every listed poem is a document: a page whose
    # text block holds only "N" (1 of 31 in the 2026-12-26 sample; about
    # 13% by an earlier count) is a catalogue record held metadata-only
    # (text_layer none) — the catalogue IS this source's point (period,
    # area, poet, patron, manuscripts), the cdli universal-catalogue
    # precedent, not the edh text-stub skip. The crawl reconciles held +
    # ledgered against the index's 1,965.
    #
    # Reconciled 2026-12-26 after the full read: the index advertises
    # "1965 results"; 1,965 pages held, 1,965 documents, 0 skipped by
    # rule, 0 unserved. 1,806 carry text (49,462 stanza passages); 159 are
    # catalogue records — 158 pages whose text block reads "N" and one
    # (1708) that only points to an edition (Hoyne 2017).
    #
    # == Licence (read 2026-12-26)
    #
    # None stated. The about page, verbatim: "In the case of poems that
    # were edited prior to the TCD project beginning its work, the texts
    # are given as published. We are grateful to various publishers for
    # permission to make these texts available here. We have not
    # reproduced published translations, notes or commentary." →
    # research_private (held for private research, never published or
    # exported).
    #
    # == Twins
    #
    # Some poems are also held in celt (CELT's bardic collections). No
    # shared key exists (CELT cites neither the database's numbers nor the
    # other way round), and first lines differ in orthography: a match of
    # the first four normalized words finds 26 of the 1,965 in CELT's
    # held texts (2026-12-26). No twin note is minted.
    #
    # == fetch: the paced-crawl rail (architecture §19)
    #
    # One sync GETs the index into map/index.html and the about page into
    # map/about.html, then runs the "poems" lane: one paced GET per listed
    # poem not yet held, poems/<id>.html. 2 + 1,965 requests, DELAY apart:
    # about 2 h 45 m of pauses plus the answers, about 3 h 15 m in all,
    # three slices.
    class Bardic < Nabu::Adapter
      SLUG = "bardic"
      BASE_URL = "https://bardic.celt.dias.ie"
      INDEX_URL = "#{BASE_URL}/?submit=submitted".freeze
      ABOUT_URL = "#{BASE_URL}/about".freeze
      POEM_URL = "#{BASE_URL}/poem/%s".freeze
      MAP_DIRNAME = "map"
      INDEX_FILE = "index.html"
      ABOUT_FILE = "about.html"
      POEMS_DIRNAME = "poems"
      LEDGER_FILE = ".bardic-crawl.json"
      URN_PREFIX = "urn:nabu:bardic:"
      # Classical Gaelic (Early Modern Irish), the bardic language — the
      # code the held CELT bardic texts carry.
      LANGUAGE = "ghc"
      POEM_LINK = %r{href="/poem/(\d+)"}
      REJECTED_MAP_FILES = {
        "search.html" => "the search form (/), a query view over the same records; its filtered searches " \
                         "(/?submit=submit&<field>=<code>) are never fetched"
      }.freeze
      # const: crawl politeness pause, not a corpus claim. No robots rule
      # and no stated rate; the server answers in about a second — 5 s
      # keeps the read under one request in five seconds, the pace the
      # sample was read at.
      DELAY = 5.0
      # Requests per sync: about 1 h 15 m at DELAY; the whole read is
      # three slices.
      SLICE = 700
      TIMEOUT_BACKOFF = 30.0
      OUTAGE_RUN = 3
      DENIED_STATUSES = [403, 404, 410].freeze
      RATE_LIMITED = 429
      POEM_CRAWL = Nabu::PacedCrawl::Spec.new(
        name: "poems", ledger_file: LEDGER_FILE,
        classes: { denied: "denied", timeout: "timeout-stuck" },
        delay: DELAY, slice: SLICE, timeout_backoff: TIMEOUT_BACKOFF,
        outage_statuses: [:timeout], outage_run: OUTAGE_RUN,
        schedule: Nabu::PacedCrawl::Schedule.new(cadence: :per_phase, slices_per_phase: 3, stop_after_zero_slices: 3)
      )
      LEDGER_CLASSES = POEM_CRAWL.class_names.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Bardic Poetry Database — the catalogue and texts of Classical Irish bardic poetry",
        license: "No licence stated (class research_private). About page, verbatim (bardic.celt.dias.ie/about, " \
                 "read 2026-12-26): \"In the case of poems that were edited prior to the TCD project beginning " \
                 "its work, the texts are given as published. We are grateful to various publishers for " \
                 "permission to make these texts available here. We have not reproduced published translations, " \
                 "notes or commentary.\" Held for private research",
        license_class: "research_private",
        upstream_url: INDEX_URL,
        parser_family: "bardic-html",
        credit: "Bardic Poetry Database (bardic.celt.dias.ie), Katharine Simms, Trinity College Dublin; updated by " \
                "Mícheál Hoyne, Dublin Institute for Advanced Studies; texts of the TCD Bardic Poetry project " \
                "(Damian McManus) and of the editions named on each poem"
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(label: "Bardic Poetry Database index", zip_url: INDEX_URL,
                                            metadata_url: nil, state_subdir: "", liveness_only: true)]
      end

      # The index's poem ids, each once, in numeric order.
      def self.census_ids(html)
        html.scan(POEM_LINK).flatten.uniq.sort_by { |id| Integer(id, 10) }
      end

      def initialize(delay: DELAY, slice: SLICE, http: Nabu::ZipFetch.default_http,
                     timeout_backoff: TIMEOUT_BACKOFF)
        super()
        @delay = delay
        @slice = slice
        @timeout_backoff = timeout_backoff
        @http = http
      end

      # -- fetch -------------------------------------------------------------

      # +force+ is part of the fetch interface; nothing here ever deletes,
      # so it only says so in the notes.
      def fetch(workdir, progress: nil, force: false)
        FileUtils.mkdir_p(workdir)
        ids = write_index!(workdir)
        write_about!(workdir)
        progress&.call("Bardic Poetry Database index: #{ids.size} poem(s)\n")
        crawl = poem_crawl(workdir, progress: progress)
        report = crawl.slice!
        notes = ["index: #{ids.size} poem(s)", *report.lines]
        notes << "force: nothing to re-fetch (held pages are never deleted)" if force
        report.lines.each { |line| progress&.call("#{line}\n") }
        abort_outage!(report) if report.outage_aborted?
        Nabu::FetchReport.new(sha: crawl_sha(workdir, crawl.ledger), fetched_at: Time.now, notes: notes.join("; "))
      end

      def paced_crawls(workdir, progress: nil)
        { POEM_CRAWL.name => poem_crawl(workdir, progress: progress) }
      end

      # The crawl-list hook (PacedCrawl.seeds_census?): a crawl started on
      # a never-synced tree fetches the index first (one GET, defended as
      # #fetch defends it); a held index is left to the syncs.
      def ensure_crawl_census!(workdir, progress: nil)
        return nil if File.file?(index_path(workdir))

        FileUtils.mkdir_p(workdir)
        note = "index: #{write_index!(workdir).size} poem(s)"
        progress&.call("#{note}\n")
        note
      end

      # The poems lane: the held index's ids in numeric order, held =
      # poems/<id>.html, one paced GET per id.
      def poem_crawl(workdir, progress: nil)
        Nabu::PacedCrawl::Engine.new(
          spec: POEM_CRAWL.with(delay: @delay, slice: @slice, timeout_backoff: @timeout_backoff),
          dir: workdir, progress: progress,
          universe: -> { held_ids(workdir) },
          held: ->(id) { File.file?(poem_path(workdir, id)) },
          fetch_one: ->(id) { fetch_poem!(workdir, id) }
        )
      end

      # -- discover ----------------------------------------------------------

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        Dir.glob(File.join(workdir, POEMS_DIRNAME, "*.html"))
           .select { |path| File.basename(path, ".html").match?(/\A\d+\z/) }
           .sort_by { |path| Integer(File.basename(path, ".html"), 10) }.each do |path|
          yield Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{File.basename(path, '.html')}",
                                      path: File.expand_path(path), metadata: {})
        end
      end

      # The rejected-grain specimen skips by rule; strays inside the two
      # trees the fetch writes (poems/, map/) are unrecognized.
      def discovery_skips(workdir)
        rejected = REJECTED_MAP_FILES.filter_map do |file, why|
          "rejected grain: #{MAP_DIRNAME}/#{file} — #{why}" if File.file?(File.join(workdir, MAP_DIRNAME, file))
        end
        files = [POEMS_DIRNAME, MAP_DIRNAME].flat_map { |dir| Dir.glob(File.join(workdir, dir, "**", "*")) }
                                            .select { |path| File.file?(path) }
        strays = files.reject { |path| expected_file?(path) }.map { |path| path.delete_prefix("#{workdir}/") }.sort
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: rejected.size, unrecognized: strays.size,
                                          notes: rejected + strays.map { |rel| "non-corpus file: #{rel}" })
      end

      # -- parse -------------------------------------------------------------

      def parse(document_ref)
        html = SourceRead.utf8_file(document_ref.path, label: SLUG)
        BardicPageParser.new.parse(html, urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path)
      end

      private

      def expected_file?(path)
        return true if path.include?("/#{ATTIC_DIRNAME}/") || File.basename(path).start_with?(".")
        return true if path.match?(%r{/#{POEMS_DIRNAME}/\d+\.html\z})

        map_files = [INDEX_FILE, ABOUT_FILE, *REJECTED_MAP_FILES.keys]
        map_files.any? { |file| path.end_with?("/#{MAP_DIRNAME}/#{file}") }
      end

      def write_index!(workdir)
        body = get_page(INDEX_URL)
        ids = self.class.census_ids(body)
        raise FetchError, "#{SLUG}: the index names no poem — upstream shape changed" if ids.empty?

        store!(index_path(workdir), body, replace: true)
        ids
      end

      def write_about!(workdir)
        body = get_page(ABOUT_URL)
        raise FetchError, "#{SLUG}: the about page lost its licence paragraph" unless body.include?("publishers")

        store!(File.join(workdir, MAP_DIRNAME, ABOUT_FILE), body, replace: true)
      end

      def get_page(url)
        response, = Nabu::RedirectFollow.get(url, http: @http, error: Nabu::FetchError, headers: request_headers)
        response.body.to_s
      end

      def index_path(workdir) = File.join(workdir, MAP_DIRNAME, INDEX_FILE)

      def held_ids(workdir)
        path = index_path(workdir)
        File.file?(path) ? self.class.census_ids(SourceRead.utf8_file(path, label: "#{SLUG} index")) : []
      end

      def abort_outage!(report)
        ids = report.outage[:ids]
        raise FetchError, "#{SLUG} crawl aborted — upstream outage: #{ids.size} consecutive poem(s) " \
                          "failed (#{ids.join(', ')}); nothing ledgered for the run, the next sync resumes here"
      end

      # One GET → an Outcome: :ok (a poem page — with text or a catalogue
      # record — stored), :denied (403/404/410, or a 200 that is not this
      # poem's page), :timeout, or a halt on 429.
      def fetch_poem!(workdir, id)
        response, = Nabu::RedirectFollow.get(format(POEM_URL, id), http: @http, error: Nabu::FetchError,
                                                                   accept: [200, *DENIED_STATUSES, RATE_LIMITED],
                                                                   headers: request_headers)
        return rate_limited(response) if response.status == RATE_LIMITED
        return outcome(:denied, response) if DENIED_STATUSES.include?(response.status)

        body = response.body.to_s
        return outcome(:denied, response) unless body.include?(">Poem #{id}:") && body.include?("poemtext")

        store!(poem_path(workdir, id), body)
        outcome(:ok, response)
      rescue Nabu::FetchError => e
        Nabu::PacedCrawl.timeout_outcome(e)
      end

      def rate_limited(response)
        Nabu::PacedCrawl::Outcome.halt(reason: "HTTP 429 (rate limited)",
                                       evidence: { http_status: response.status,
                                                   retry_after: response.headers["retry-after"] }.compact)
      end

      def outcome(status, response)
        Nabu::PacedCrawl::Outcome.from_body(status, http_status: response.status, body: response.body)
      end

      def request_headers = { "User-Agent" => Nabu::WikiFetch::USER_AGENT }

      def store!(target, body, replace: false)
        return if !replace && File.file?(target)

        FileUtils.mkdir_p(File.dirname(target))
        File.binwrite("#{target}.tmp", body)
        File.rename("#{target}.tmp", target)
      end

      def poem_path(workdir, id) = File.join(workdir, POEMS_DIRNAME, "#{id}.html")

      def crawl_sha(workdir, ledger)
        listing = index_path(workdir)
        census = File.file?(listing) ? Digest::SHA256.file(listing).hexdigest : ""
        held = Dir.glob(File.join(workdir, POEMS_DIRNAME, "*.html")).map { |path| File.basename(path, ".html") }.sort
        classes = LEDGER_CLASSES.map { |key| ledger.fetch(key, []).sort }
        Digest::SHA256.hexdigest(JSON.generate([census, held, *classes]))
      end
    end
  end
end
