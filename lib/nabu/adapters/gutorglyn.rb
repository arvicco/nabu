# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"

require_relative "gutorglyn_page_parser"
require_relative "../fetch/zip_fetch"
require_relative "../redirect_follow"
require_relative "../paced_crawl"
require_relative "source_read"

module Nabu
  module Adapters
    # Gwaith Guto'r Glyn — the complete poems of Guto'r Glyn (fl. c.1435–
    # 1493), with the poems that answer or mourn him, in the edition of the
    # Centre for Advanced Welsh and Celtic Studies (Ann Parry Owen, Dylan
    # Foster Evans, Barry J. Lewis, Eurig Salisbury and colleagues, 2013):
    # each poem's edited text, the editors' Modern Welsh paraphrase, an
    # English translation and notes. Parser family gutorglyn-html.
    #
    # == Upstream (read 2026-12-24)
    #
    # https://www.gutorglyn.net/gutorglyn/title-list links every poem as
    # /gutorglyn/poem/?poem-selection=<id>: 136 links — 126 numbered poems
    # (001–126), nine lettered (018a, 020a, 044a, 046a, 046b, 065a, 068a,
    # 068b, 101a: poems by others in the exchanges) and one bare
    # /gutorglyn/poem/ link that serves poem 1 again. 135 poems, so 135
    # documents. One poem page is 90–190 KB and takes about two seconds to
    # build. robots.txt answers 404 (no rules); no terms of use are stated.
    #
    # == Grains + reconciliation
    #
    # Taken: the poem page (document = poem, urn:nabu:gutorglyn:<id>;
    # passage = one numbered line of the edited text, …:<id>:<line>). The
    # title list is the census (held under map/, never a document). Not
    # fetched: the bare link (a duplicate of poem 1); the manuscript
    # transcriptions, images and stemmata a poem page loads by later
    # requests; the site's name, patron and manuscript indexes and essays.
    # The crawl reconciles held + ledgered against the title list's 135.
    #
    # == Licence (read 2026-12-24)
    #
    # Footer, verbatim: "©2013 Canolfan Uwchefrydiau Cymreig a Cheltaidd";
    # no licence stated → research_private (the edition is modern
    # scholarship; the poems are fifteenth-century).
    #
    # == fetch: the paced-crawl rail (architecture §19)
    #
    # One sync GETs the title list into map/title-list.html, then runs the
    # "poems" lane: one paced GET per listed poem not yet held,
    # poems/<id>.html. 1 + 135 = 136 requests, DELAY apart; about 12
    # minutes and 24 MB, one slice.
    class Gutorglyn < Nabu::Adapter
      SLUG = "gutorglyn"
      BASE_URL = "https://www.gutorglyn.net/gutorglyn"
      TITLE_LIST_URL = "#{BASE_URL}/title-list".freeze
      POEM_URL = "#{BASE_URL}/poem/?poem-selection=%s".freeze
      MAP_DIRNAME = "map"
      TITLE_LIST_FILE = "title-list.html"
      POEMS_DIRNAME = "poems"
      LEDGER_FILE = ".gutorglyn-crawl.json"
      URN_PREFIX = "urn:nabu:gutorglyn:"
      LANGUAGE = "wlm"
      POEM_LINK = %r{href="/gutorglyn/poem/\?poem-selection=([0-9]{3}[a-z]?)"}
      # const: crawl politeness pause, not a corpus claim.
      DELAY = 3.0
      # The whole cone (135) in one slice.
      SLICE = 200
      TIMEOUT_ATTEMPTS = 3
      TIMEOUT_BACKOFF = 10.0
      OUTAGE_RUN = 3
      STUCK = "timeout-stuck"
      POEM_CRAWL = Nabu::PacedCrawl::Spec.new(
        name: "poems", ledger_file: LEDGER_FILE,
        classes: { denied: "denied", empty: "empty", timeout: STUCK },
        delay: DELAY, slice: SLICE, timeout_attempts: TIMEOUT_ATTEMPTS, timeout_backoff: TIMEOUT_BACKOFF,
        outage_statuses: [:timeout], outage_run: OUTAGE_RUN,
        schedule: Nabu::PacedCrawl::Schedule.new(cadence: :per_phase, slices_per_phase: 1, stop_after_zero_slices: 3)
      )
      LEDGER_CLASSES = POEM_CRAWL.class_names.freeze
      DENIED_STATUSES = [403, 404].freeze
      TIMEOUT_PATTERN = /transport error for .*(timeout|timed out|execution expired)/i

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Gwaith Guto'r Glyn — the poems of Guto'r Glyn, edited text, paraphrase and translation",
        license: "No licence stated (class research_private). Site footer, verbatim (gutorglyn.net, read " \
                 "2026-12-24): \"©2013 Canolfan Uwchefrydiau Cymreig a Cheltaidd\" — the University of " \
                 "Wales Centre for Advanced Welsh and Celtic Studies edition; held for private research",
        license_class: "research_private",
        upstream_url: TITLE_LIST_URL,
        parser_family: "gutorglyn-html",
        credit: "Gwaith Guto'r Glyn (gutorglyn.net), Centre for Advanced Welsh and Celtic Studies, 2013"
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(label: "Guto'r Glyn title list", zip_url: TITLE_LIST_URL,
                                            metadata_url: nil, state_subdir: "", liveness_only: true)]
      end

      # The title list's poem ids in list order, each once ("001" … "126",
      # the lettered ones in place); the bare /poem/ link is not an id.
      def self.census_ids(html)
        html.scan(POEM_LINK).flatten.uniq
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

      # +force+ is part of the fetch interface; nothing here ever deletes.
      def fetch(workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
        FileUtils.mkdir_p(workdir)
        ids = write_title_list!(workdir)
        progress&.call("Guto'r Glyn title list: #{ids.size} poem(s)\n")
        crawl = poem_crawl(workdir, progress: progress)
        report = crawl.slice!
        lines = report.lines
        lines.each { |line| progress&.call("#{line}\n") }
        abort_outage!(report) if report.outage_aborted?
        Nabu::FetchReport.new(sha: crawl_sha(workdir, crawl.ledger), fetched_at: Time.now,
                              notes: lines.join("; "))
      end

      def paced_crawls(workdir, progress: nil)
        { POEM_CRAWL.name => poem_crawl(workdir, progress: progress) }
      end

      # The crawl-list hook (PacedCrawl.seeds_census?): a crawl started on
      # a never-synced tree fetches the title list first (one GET, defended
      # as #fetch defends it); a held list is left to the syncs.
      def ensure_crawl_census!(workdir, progress: nil)
        return nil if File.file?(title_list_path(workdir))

        FileUtils.mkdir_p(workdir)
        note = "title list: #{write_title_list!(workdir).size} poem(s)"
        progress&.call("#{note}\n")
        note
      end

      # The poems lane: the held title list's ids in list order, held =
      # poems/<id>.html, one paced GET per id.
      def poem_crawl(workdir, progress: nil)
        Nabu::PacedCrawl::Engine.new(
          spec: POEM_CRAWL.with(delay: @delay, slice: @slice, timeout_backoff: @timeout_backoff),
          dir: workdir, progress: progress,
          universe: -> { held_ids_from_title_list(workdir) },
          held: ->(id) { File.file?(poem_path(workdir, id)) },
          fetch_one: ->(id) { fetch_poem!(workdir, id) }
        )
      end

      # -- discover ----------------------------------------------------------

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        Dir.glob(File.join(workdir, POEMS_DIRNAME, "*.html")).each do |path|
          yield Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{File.basename(path, '.html')}",
                                      path: File.expand_path(path), metadata: {})
        end
      end

      # Strays inside the two trees the fetch writes (poems/, map/); nothing
      # else under the workdir is the crawl's.
      def discovery_skips(workdir)
        files = [POEMS_DIRNAME, MAP_DIRNAME].flat_map { |dir| Dir.glob(File.join(workdir, dir, "**", "*")) }
                                            .select { |path| File.file?(path) }
        strays = files.reject { |path| expected_file?(path) }.map { |path| path.delete_prefix("#{workdir}/") }.sort
        Nabu::Adapter::DiscoverySkips.new(unrecognized: strays.size,
                                          notes: strays.map { |rel| "non-corpus file: #{rel}" })
      end

      # -- parse -------------------------------------------------------------

      def parse(document_ref)
        html = SourceRead.utf8_file(document_ref.path, label: SLUG)
        GutorglynPageParser.new.parse(html, urn: document_ref.id, language: LANGUAGE,
                                            canonical_path: document_ref.path)
      end

      private

      def expected_file?(path)
        path.include?("/#{ATTIC_DIRNAME}/") || File.basename(path).start_with?(".") ||
          path.match?(%r{/#{POEMS_DIRNAME}/[0-9]{3}[a-z]?\.html\z}) ||
          path.end_with?("/#{MAP_DIRNAME}/#{TITLE_LIST_FILE}")
      end

      def write_title_list!(workdir)
        response, = Nabu::RedirectFollow.get(TITLE_LIST_URL, http: @http, error: Nabu::FetchError,
                                                             headers: request_headers)
        body = response.body.to_s
        ids = self.class.census_ids(body)
        raise FetchError, "#{SLUG}: the title list names no poem — upstream shape changed" if ids.empty?

        store!(title_list_path(workdir), body, replace: true)
        ids
      end

      def title_list_path(workdir) = File.join(workdir, MAP_DIRNAME, TITLE_LIST_FILE)

      def held_ids_from_title_list(workdir)
        path = title_list_path(workdir)
        File.file?(path) ? self.class.census_ids(SourceRead.utf8_file(path, label: "#{SLUG} title list")) : []
      end

      def abort_outage!(report)
        ids = report.outage[:ids]
        raise FetchError, "#{SLUG} crawl aborted — upstream outage: #{ids.size} consecutive poem(s) " \
                          "failed (#{ids.join(', ')}); nothing ledgered for the run, the next sync resumes here"
      end

      # One GET → an Outcome: :ok (a page with numbered edited lines,
      # stored), :empty (the edited-text block with no line), :denied
      # (403/404, or a 200 that is not a poem page), :timeout.
      def fetch_poem!(workdir, id)
        response, = Nabu::RedirectFollow.get(format(POEM_URL, id), http: @http, error: Nabu::FetchError,
                                                                   accept: [200, *DENIED_STATUSES],
                                                                   headers: request_headers)
        return outcome(:denied, response) if DENIED_STATUSES.include?(response.status)

        body = response.body.to_s
        verdict = if body.include?('id="edited-text"') then body.include?("-line-number") ? :ok : :empty
                  else :denied
                  end
        store!(poem_path(workdir, id), body) if verdict == :ok
        outcome(verdict, response)
      rescue Nabu::FetchError => e
        raise unless e.message.match?(TIMEOUT_PATTERN)

        Nabu::PacedCrawl::Outcome.new(status: :timeout, evidence: { body_head: Nabu::PacedCrawl.body_head(e.message) })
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
        listing = title_list_path(workdir)
        census = File.file?(listing) ? Digest::SHA256.file(listing).hexdigest : ""
        held = Dir.glob(File.join(workdir, POEMS_DIRNAME, "*.html")).map { |path| File.basename(path, ".html") }.sort
        classes = LEDGER_CLASSES.map { |key| ledger.fetch(key, []).sort }
        Digest::SHA256.hexdigest(JSON.generate([census, held, *classes]))
      end
    end
  end
end
