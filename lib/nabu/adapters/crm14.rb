# frozen_string_literal: true

require "date"
require "digest"
require "fileutils"
require "json"

require_relative "../fetch/zip_fetch"
require_relative "../fetch/wiki_fetch"
require_relative "../normalize"
require_relative "../paced_crawl"
require_relative "source_read"

module Nabu
  module Adapters
    # crm14: the Corpus Van Reenen–Mulder (CRM14), the 14th-century Middle
    # Dutch charters — "ruim 3800 gedateerde en gelokaliseerde oorkonden"
    # from the whole Dutch-speaking area, 1300–1400, transcribed from
    # photographs of the originals in Dutch and Flemish archives (or taken
    # from charter editions), each word lemmatized and tagged by hand. Built
    # from 1983 by Pieter van Reenen and Maaike Mulder at the Vrije
    # Universiteit Amsterdam and later the Meertens Instituut; served with
    # the 13th-century Corpus Gysseling on middelnederlands.nl (Instituut
    # voor de Nederlandse Taal and Meertens Instituut), searched through
    # its MTAS/Solr application.
    #
    # == License (read first-hand 2027-01-01)
    #
    # NO licence is stated: the corpus page (/corpora/crm14/), the colophon
    # (/colofon/) and the search application name the builders, the
    # transcribers and the archives, but state no terms of use, grant or
    # reservation, and no download is offered; INT's taalmaterialen
    # catalogue and Zenodo hold no deposit of it. The charters are
    # pre-modern texts; the transcription, lemmas and tags are modern
    # scholarly work. Filed as the project files a no-licence corpus with a
    # modern annotation layer (pomic, nytud-uralic): research_private —
    # held for private research, credited, never republished.
    #
    # == Etiquette
    #
    # The host's robots file disallows /zoeken/ for every agent; the owner
    # ruled a robots file no bar to this fetcher (2026-12-31), and the
    # project opens no robots gate. No login, no challenge: the search
    # application's own JSON calls answer under the library's User-Agent.
    # DELAY is one second between requests, the house pace where upstream
    # documents none; requests are strictly serial.
    #
    # == Upstream's delivery grains (enumerated 2027-01-01)
    #
    # Everything is a POST of JSON to /zoeken/search/api/ (the calls the
    # search application itself makes, TexploSearch's SearchResult.js):
    # - the LISTING (type "documents", request f_collection ["CRM"], empty
    #   query): 1,000 charter rows per answer (title, subtitle "CRM -
    #   oorkonde", uniqueID) with the numFound total — TAKEN as the census,
    #   every page held verbatim under listing/<start>.json.
    # - the CHARTER (type "doc-content", request id <uniqueID>): the whole
    #   token stream of one charter, 2,000 positions per answer, with the
    #   charter's record (year, coordinates, type) — TAKEN as the document,
    #   every page held verbatim under charters/<uniqueID>/<start>.json.
    # - the doc-kwic, doc-metadata and doc-stats views, the hit lists, the
    #   group and map analyses — views of the same index, never fetched.
    # - the OTHER collection on the same site, CGR (the Corpus Gysseling,
    #   2,099 13th-century texts): excluded by the listing request's own
    #   collection filter, never served to the crawl; held through
    #   corpus-gysseling.
    # - the item page /zoeken/search/item/?id=<uniqueID>: an empty HTML
    #   shell that runs the doc-content call — carried as the permalink only.
    #
    # == Reconciliation (the whole listing, fetched 2027-01-01)
    #
    # numFound 3,856 (the collection facet agrees: CRM 3,856, all of type
    # oorkonde); the four listing pages (0, 1000, 2000, 3000) carried 3,856
    # unique uniqueIDs. The corpus statistics answer: 1,160,588 positions,
    # min 17, median 252, max 2,533 per charter — one charter only (Henis
    # 1397, 2,533 positions) needs a second doc-content page. A full read
    # is 4 listing requests + 3,856 charter requests + 1 second page =
    # 3,861 requests (FETCH_REQUESTS); one charter answers in 1.2–1.4 s.
    # Expected: 3,856 documents, nothing skipped by rule.
    #
    # == Documents and passages
    #
    # Document = charter. urn:nabu:crm14:<kloeke>-<number>, upstream's own
    # identification, the Kloeke code and the charter number of the title
    # ("… (P048p) - nr.1380-01" → p048p-1380-01). The title is not unique
    # everywhere: Breda K160p nr.1354-01 is listed twice under two uniqueIDs
    # (the two answers are the same size) — colliding slugs both take the
    # first block of their uniqueID (k160p-1354-01-7a1af79b).
    #
    # Passage = SENTENCE, the corpus's own division: every doc-content
    # answer carries "s" ranges (position spans) that tile the charter;
    # passages are urn …:s1, s2 … in position order. Tokens no sentence
    # covers (none in the fixtures) are kept, as passages u1, u2 … of
    # contiguous runs — never dropped. The clause ranges ("sc") and the
    # "part" sets also in the answer are not carried.
    #
    # Text = the ORIGINAL spelling (the t0 layer), tokens space-joined in
    # position order, verbatim: "_" is the transcription's mark of an
    # abbreviation ("l_ren", "en_"), "/" and "." the charter's own
    # punctuation tokens. Each token rides the passage's "tokens"
    # annotation: form (t0), expansion (the t layer, the abbreviation
    # written out — "letteren", "ende" — when it differs from the form),
    # lemma, pos (the word class: N, WW, VNW …), code (the corpus's
    # numeric tag, "Punc(ldk)" on punctuation) and the features under
    # upstream's own names (feat.getal, feat.form …). The lowercased
    # layers (t0_lc, t1, t_lc) are not carried; t1 is t0 lowercased.
    # Punctuation tokens carry the lemma "/" or "." upstream — they mint
    # no lemma key (Nabu::LemmaKeys row).
    #
    # == Axes (aggressive mining)
    #
    # - date — the record's year (upstream's year field, 1300–1401): a
    #   one-year envelope, :structured, no class (the charter's own date).
    # - place — the title's place label ("Halen, Limburg (BE)"; "… of
    #   omgeving" for a charter placed in a town's surroundings), with the
    #   record's localizationLatLng as the "geo" pair and the Kloeke code
    #   kept as upstream gives it (P048p; lowercase p place, r region, a/b
    #   variants). A title that gives the Kloeke code alone ("E109P") takes
    #   the place name another charter of the census gives that code
    #   (case-folded: E109p Amsterdam) — declared as place_from_kloeke.
    #   The province (the label after its last comma) facets.
    # - lect — dum on every document (the registry anchor; identity).
    # - kind — every document is a charter (config/kind_map.yml).
    class Crm14 < Nabu::Adapter
      SLUG = "crm14"
      HOST = "https://www.middelnederlands.nl"
      API_URL = "#{HOST}/zoeken/search/api/".freeze
      CORPUS_URL = "#{HOST}/corpora/crm14/".freeze
      ITEM_URL = "#{HOST}/zoeken/search/item/?id=%s".freeze
      URN_PREFIX = "urn:nabu:crm14:"
      LANGUAGE = "dum"
      COLLECTION = "CRM"

      LISTING_DIRNAME = "listing"
      CHARTERS_DIRNAME = "charters"
      CENSUS_STATE = ".crm14-census.json"
      LEDGER_FILE = ".crm14-crawl.json"
      FIRST_PAGE = "0000.json"

      # const: the rows one listing answer carries (upstream accepts 1,000,
      # measured 2027-01-01; the search application itself asks for 5)
      LISTING_PAGE = 1_000
      # const: the positions one doc-content answer carries (upstream serves
      # 2,000 at once, measured 2027-01-01)
      CHARTER_PAGE = 2_000
      # const: the house pace between requests (upstream documents no rate)
      DELAY = 1.0
      # const: the measured answer time of one doc-content call, rounded up
      # (1.2–1.4 s, 2027-01-01) — a read never sliced is priced
      # 3,856 × (1 + 1.5) s ≈ 2.7 h
      ANSWER_SECONDS = 1.5
      # census: 3861, 2027-01-01, requests of a full read — 4 listing pages
      # + 3,856 charters + the one charter past 2,000 positions
      FETCH_REQUESTS = 3_861
      # const: charters per sync — 1,000 × ~2.5 s ≈ 42 min; the cone is four slices
      SLICE = 1_000
      # const: attempts on one charter whose answer drops before it is ledgered
      TIMEOUT_ATTEMPTS = 3
      # const: seconds before the second attempt, doubling after
      TIMEOUT_BACKOFF = 30.0
      # const: consecutive dropped answers that mean the site is down
      OUTAGE_RUN = 3
      NOT_FOUND = "not-found"
      MALFORMED = "malformed"
      TOKENLESS = "tokenless"
      STUCK = "timeout-stuck"
      # The charter lane's declared schedule: the whole cone (four slices,
      # about 2.7 h with the answers) in one phase; a chained run stops after
      # three zero-yield slices.
      CHARTER_CRAWL = Nabu::PacedCrawl::Spec.new(
        name: "charters", ledger_file: LEDGER_FILE,
        classes: { denied: "denied", empty: TOKENLESS, timeout: STUCK },
        subclasses: { denied: [NOT_FOUND, MALFORMED] },
        delay: DELAY, slice: SLICE, timeout_attempts: TIMEOUT_ATTEMPTS, timeout_backoff: TIMEOUT_BACKOFF,
        outage_statuses: [:timeout], outage_run: OUTAGE_RUN, answer_seconds: ANSWER_SECONDS,
        schedule: Nabu::PacedCrawl::Schedule.new(cadence: :per_phase, slices_per_phase: 4, stop_after_zero_slices: 3)
      )
      LEDGER_CLASSES = CHARTER_CRAWL.class_names.freeze
      # const: the answers a charter call takes as a verdict on that id
      DENIED_STATUSES = [403, 404, 410].freeze
      SERVER_ERRORS = (500..599).to_a.freeze

      UNIQUE_ID = /\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/
      # "Oorkonde - 1380 - Halen, Limburg (BE) (P048p) - nr.1380-01", or
      # the Kloeke code alone in place of the label ("… - E109P - nr.…").
      KLOEKE = "[A-Z]\\d{3}[A-Za-z]?"
      TITLE_PLACE = "(?:(?<label>.+?) \\((?<kloeke>#{KLOEKE})\\)|(?<code>#{KLOEKE}))".freeze
      TITLE = /\A(?<type>\S+) - (?<year>\d{4}) - #{TITLE_PLACE} - nr\.(?<number>\S+)\z/

      CREDIT = "Corpus Van Reenen–Mulder (CRM14), Pieter van Reenen and Maaike Mulder (Vrije Universiteit " \
               "Amsterdam / Meertens Instituut); middelnederlands.nl, Instituut voor de Nederlandse Taal and " \
               "Meertens Instituut"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "CRM14 — Corpus Van Reenen–Mulder: 14th-century Middle Dutch charters, lemma + word class",
        license: "No licence stated (the corpus page, the colophon and the search application read " \
                 "2027-01-01: builders, transcribers and archives are named, no terms, grant or reservation; " \
                 "no download is offered). The charters are pre-modern texts; the transcription, lemmas and " \
                 "tags are Van Reenen and Mulder's scholarly work — held for private research, credited, " \
                 "never republished",
        license_class: "research_private",
        upstream_url: CORPUS_URL,
        parser_family: "crm14-mtas-json",
        credit: CREDIT
      )

      # One listing row; +rule+ names why a row is not crawled.
      Record = Data.define(:unique_id, :title, :subtitle, :rule) do
        def in_scope? = rule.nil?
      end

      def self.manifest = MANIFEST

      def self.fetch_declaration = { requests: FETCH_REQUESTS, delay: DELAY }

      def self.remote_probe_strategy = :http_zip

      # The API is POST-only; the corpus page answers liveness.
      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "crm14 corpus page", zip_url: CORPUS_URL, metadata_url: nil, state_subdir: "", liveness_only: true
        )]
      end

      # The listing request's JSON body for the page at +start+.
      def self.listing_body(start)
        JSON.generate({ "type" => "documents", "initial" => true,
                        "request" => { "type" => "simple", "prefix" => "lemma", "text" => "",
                                       "f_collection" => [COLLECTION] },
                        "settings" => { "start" => start, "number" => LISTING_PAGE } })
      end

      # The doc-content request's JSON body for +unique_id+ from +start+.
      def self.charter_body(unique_id, start)
        JSON.generate({ "type" => "doc-content", "initial" => true,
                        "request" => { "type" => "simple", "prefix" => "lemma", "id" => unique_id },
                        "settings" => { "start" => start, "number" => CHARTER_PAGE } })
      end

      # A listing answer → [numFound, [Record]] (upstream order).
      def self.listing_records(body)
        answer = JSON.parse(body)
        raise FetchError, "crm14 listing: status #{answer['status'].inspect}, not ok" unless answer["status"] == "ok"

        inner = answer.dig("response", "response")
        raise FetchError, "crm14 listing: no response.response — the shape changed" unless inner.is_a?(Hash)

        records = Array(inner["docs"]).map do |row|
          id = row["uniqueID"].to_s
          subtitle = row["subtitle"].to_s
          Record.new(unique_id: id, title: row["title"].to_s, subtitle: subtitle, rule: rule_for(id, subtitle))
        end
        [inner["numFound"], records]
      rescue JSON::ParserError => e
        raise FetchError, "crm14 listing is not JSON: #{e.message}"
      end

      def self.rule_for(unique_id, subtitle)
        return "no-id" unless unique_id.match?(UNIQUE_ID)
        return "other-collection" unless subtitle.start_with?("#{COLLECTION} - ")

        nil
      end

      # The title's parts, or nil for a title of another shape.
      def self.title_parts(title)
        match = TITLE.match(title.to_s.strip) or return nil

        { "type" => match[:type], "year" => Integer(match[:year], 10), "label" => match[:label],
          "kloeke" => match[:kloeke] || match[:code], "number" => match[:number] }
      end

      # The urn slug of a title: Kloeke code + number, downcased, every other
      # run a hyphen (P048p, 1380-01 → p048p-1380-01).
      def self.slug_for(title, unique_id)
        parts = title_parts(title) or return "id-#{unique_id[0, 8]}"

        "#{parts['kloeke']}-#{parts['number']}".downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-+|-+\z/, "")
      end

      # A doc-content answer → [status, ledger subclass or nil].
      def self.charter_verdict(body)
        answer = JSON.parse(body)
        return [:unserved, nil] if answer["status"] == "error"
        return [:denied, MALFORMED] unless answer["status"] == "ok"
        return [:denied, NOT_FOUND] if Array(answer.dig("response", "response", "docs")).empty?

        words = answer.dig("response", "mtas", "page", 0, "list", 0, "data", "word")
        words.is_a?(Hash) && !words.empty? ? [:ok, nil] : [:empty, nil]
      rescue JSON::ParserError
        [:denied, MALFORMED]
      end

      def initialize(delay: DELAY, slice: SLICE, http: Nabu::ZipFetch.default_http,
                     timeout_backoff: TIMEOUT_BACKOFF, sleeper: ->(seconds) { sleep(seconds) },
                     clock: -> { Time.now })
        super()
        @delay = delay
        @slice = slice
        @timeout_backoff = timeout_backoff
        @http = http
        @sleeper = sleeper
        @clock = clock
        @census = {}
      end

      # -- fetch -------------------------------------------------------------

      # +force+ is part of the fetch interface; nothing here ever deletes.
      def fetch(workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
        FileUtils.mkdir_p(workdir)
        census_note = ensure_census!(workdir, progress)
        crawl = charter_crawl(workdir, progress: progress)
        report = crawl.slice!
        lines = report.lines
        lines.each { |line| progress&.call("#{line}\n") }
        abort_outage!(report) if report.outage_aborted?
        Nabu::FetchReport.new(sha: crawl_sha(workdir, crawl.ledger), fetched_at: @clock.call,
                              notes: ([census_note] + lines).join("; "))
      end

      # The chain runner's seam: the one paced lane.
      def paced_crawls(workdir, progress: nil)
        { CHARTER_CRAWL.name => charter_crawl(workdir, progress: progress) }
      end

      # The crawl-list hook: a crawl started on a never-synced tree fetches
      # the listing first. The list's note, or nil when it was held.
      def ensure_crawl_census!(workdir, progress: nil)
        return nil if File.file?(File.join(workdir, CENSUS_STATE))

        FileUtils.mkdir_p(workdir)
        ensure_census!(workdir, progress)
      end

      def charter_crawl(workdir, progress: nil)
        Nabu::PacedCrawl::Engine.new(
          spec: CHARTER_CRAWL.with(delay: @delay, slice: @slice, timeout_backoff: @timeout_backoff),
          dir: workdir, progress: progress, sleeper: @sleeper,
          universe: -> { census(workdir).fetch(:in_scope).map(&:unique_id) },
          held: ->(id) { File.file?(first_page_path(workdir, id)) },
          fetch_one: ->(id) { fetch_charter!(workdir, id) }
        )
      end

      # The held census, offline: {count:, records:, in_scope:, rejected:,
      # by_id:, order:, places:} (empty shapes before the listing lands).
      # +places+ maps a case-folded Kloeke code to the first place label the
      # census gives it.
      def census(workdir)
        @census[workdir] ||= begin
          count = nil
          records = listing_pages(workdir).flat_map do |path|
            total, rows = self.class.listing_records(SourceRead.utf8_file(path, label: "crm14 listing"))
            count ||= total
            rows
          end.uniq(&:unique_id)
          { count: count, records: records, in_scope: records.select(&:in_scope?),
            rejected: records.reject(&:in_scope?),
            by_id: records.to_h { |record| [record.unique_id, record] },
            order: records.each_with_index.to_h { |record, index| [record.unique_id, index] },
            places: kloeke_places(records) }
        end
      end

      # -- discover ----------------------------------------------------------

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        scan(workdir).fetch(:refs).each(&block)
      end

      def discovery_skips(workdir)
        result = scan(workdir)
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: result.fetch(:skipped).size,
                                          unrecognized: result.fetch(:unrecognized).size,
                                          notes: result.fetch(:skipped) + result.fetch(:unrecognized))
      end

      # -- parse -------------------------------------------------------------

      def parse(document_ref)
        unique_id = document_ref.metadata.fetch("unique_id")
        charter = read_charter(File.dirname(document_ref.path), unique_id)
        record = charter.fetch(:record)
        title = record["title"].to_s
        document = Nabu::Document.new(
          urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
          title: Normalize.nfc(title), metadata: metadata_for(unique_id, record, charter, document_ref)
        )
        passages_of(charter).each do |passage|
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{passage[:id]}", language: LANGUAGE,
                                        text: passage[:text], sequence: document.size + 1,
                                        annotations: passage[:annotations])
        end
        raise ParseError, "#{document_ref.path}: the charter carries no tokens" if document.empty?

        document
      end

      private

      # -- census ------------------------------------------------------------

      def listing_pages(workdir)
        Dir.glob(File.join(workdir, LISTING_DIRNAME, "*.json")).sort_by { |path| File.basename(path, ".json").to_i }
      end

      def kloeke_places(records)
        records.each_with_object({}) do |record, places|
          parts = self.class.title_parts(record.title) or next
          next if parts["label"].nil?

          places[parts["kloeke"].downcase] ||= Normalize.nfc(parts["label"])
        end
      end

      # Every listing page, defended as a whole, before any page lands: each
      # answer ok, one numFound across them, and the unique ids equal to it.
      def ensure_census!(workdir, progress)
        fetched = false
        unless File.file?(File.join(workdir, CENSUS_STATE))
          pages = fetch_listing!(progress)
          pages.each { |start, body| write_atomic!(listing_path(workdir, start), body) }
          write_census_state!(workdir, pages)
          @census.delete(workdir)
          fetched = true
        end
        held = census(workdir)
        "census #{held[:records].size} charter(s) (upstream numFound #{held[:count]}) = " \
          "#{held[:in_scope].size} to crawl + #{held[:rejected].size} rejected by rule" \
          "#{fetched ? ' — listing fetched' : ' — held listing reused'}"
      end

      def fetch_listing!(progress)
        pages = {}
        start = 0
        total = nil
        loop do
          progress&.call("crm14 listing: start #{start}\n")
          @sleeper.call(@delay) if @delay.positive? && !pages.empty?
          body = post!(self.class.listing_body(start), what: "listing page #{start}")
          count, rows = self.class.listing_records(body)
          total ||= count
          raise FetchError, "crm14 listing: numFound #{count.inspect} at start #{start}, #{total} before" if
            count != total || !count.is_a?(Integer)

          pages[start] = body
          start += LISTING_PAGE
          break if rows.empty? || start >= total
        end
        defend_listing!(pages, total)
        pages
      end

      def defend_listing!(pages, total)
        ids = pages.values.flat_map { |body| self.class.listing_records(body).last.map(&:unique_id) }
        return if ids.uniq.size == total && total.positive?

        raise FetchError, "crm14 listing is TRUNCATED: upstream states numFound #{total}, the pages carry " \
                          "#{ids.uniq.size} unique id(s) (#{ids.size} rows) — retry"
      end

      def write_census_state!(workdir, pages)
        state = { "url" => API_URL, "collection" => COLLECTION, "fetched_on" => @clock.call.utc.to_date.iso8601,
                  "numFound" => self.class.listing_records(pages.fetch(0)).first,
                  "pages" => pages.to_h do |start, body|
                    [start.to_s, { "bytes" => body.bytesize, "sha256" => Digest::SHA256.hexdigest(body) }]
                  end }
        write_atomic!(File.join(workdir, CENSUS_STATE), "#{JSON.pretty_generate(state)}\n")
      end

      # -- the crawl ---------------------------------------------------------

      def abort_outage!(report)
        ids = report.outage[:ids]
        raise FetchError, "crm14 crawl aborted — upstream outage: #{ids.size} consecutive charter(s) failed " \
                          "(#{ids.join(', ')}); nothing ledgered for the run, the next sync resumes here"
      end

      # One charter → a PacedCrawl::Outcome: every doc-content page the
      # charter needs (a second one past CHARTER_PAGE positions), paced, the
      # pages landing together (tmp directory + rename). A held charter is
      # never overwritten.
      def fetch_charter!(workdir, id)
        pages = {}
        start = 0
        loop do
          @sleeper.call(@delay) if @delay.positive? && !pages.empty?
          response = post_response(self.class.charter_body(id, start))
          return halt(response) if response.status == 429
          return outcome(:denied, response) if DENIED_STATUSES.include?(response.status)
          return outcome(:unserved, response) if SERVER_ERRORS.include?(response.status)
          raise FetchError, "crm14 charter #{id}: HTTP #{response.status} for #{API_URL}" unless response.status == 200

          body = utf8(response.body)
          status, ledger_class = self.class.charter_verdict(body)
          return outcome(status, response, ledger_class: ledger_class) unless status == :ok

          pages[start] = body
          start += CHARTER_PAGE
          break if start > max_position(body)
        end
        store_charter!(workdir, id, pages)
        Nabu::PacedCrawl::Outcome.from_body(:ok, http_status: 200, body: pages.fetch(0))
      rescue Nabu::FetchError => e
        Nabu::PacedCrawl.timeout_outcome(e)
      end

      def max_position(body)
        Integer(JSON.parse(body).dig("response", "mtas", "page", 0, "list", 0, "documentMaxPosition"))
      rescue ArgumentError, TypeError
        -1
      end

      def post!(body, what:)
        response = post_response(body)
        raise FetchError, "crm14 #{what}: HTTP #{response.status} for #{API_URL}" unless response.status == 200

        utf8(response.body)
      end

      def post_response(body)
        @http.post(API_URL, body, { "User-Agent" => Nabu::WikiFetch::USER_AGENT,
                                    "Content-Type" => "application/json", "Accept" => "application/json" })
      rescue Faraday::Error => e
        # RedirectFollow's words for a transport failure, so the one shared
        # dropped-wire rule (Nabu::DroppedWire) reads this POST as it reads
        # every GET.
        raise FetchError, "crm14 POST: transport error for #{API_URL}: #{e.class}: #{e.message}"
      end

      def utf8(body) = body.to_s.dup.force_encoding(Encoding::UTF_8)

      def halt(response)
        Nabu::PacedCrawl::Outcome.halt(reason: "HTTP 429 (rate-limited) — the next sync resumes",
                                       evidence: { http_status: 429,
                                                   body_head: Nabu::PacedCrawl.body_head(response.body) })
      end

      def outcome(status, response, ledger_class: nil)
        Nabu::PacedCrawl::Outcome.from_body(status, http_status: response.status, body: response.body,
                                                    ledger_class: ledger_class)
      end

      def store_charter!(workdir, id, pages)
        target = charter_dir(workdir, id)
        return if File.file?(File.join(target, FIRST_PAGE))

        staging = "#{target}.tmp"
        FileUtils.rm_rf(staging)
        FileUtils.mkdir_p(staging)
        pages.each { |start, body| File.binwrite(File.join(staging, page_name(start)), body) }
        FileUtils.rm_rf(target)
        File.rename(staging, target)
      end

      def write_atomic!(target, body)
        FileUtils.mkdir_p(File.dirname(target))
        File.binwrite("#{target}.tmp", body)
        File.rename("#{target}.tmp", target)
      end

      def page_name(start) = format("%04d.json", start)
      def listing_path(workdir, start) = File.join(workdir, LISTING_DIRNAME, page_name(start))
      def charter_dir(workdir, id) = File.join(workdir, CHARTERS_DIRNAME, id)
      def first_page_path(workdir, id) = File.join(charter_dir(workdir, id), FIRST_PAGE)

      def held_ids(workdir)
        Dir.glob(File.join(workdir, CHARTERS_DIRNAME, "*", FIRST_PAGE)).map { |path| File.basename(File.dirname(path)) }
                                                                       .sort
      end

      def crawl_sha(workdir, ledger)
        listing = listing_pages(workdir).map { |path| Digest::SHA256.file(path).hexdigest }
        classes = LEDGER_CLASSES.map { |key| ledger.fetch(key, []).sort }
        Digest::SHA256.hexdigest(JSON.generate([listing, held_ids(workdir), *classes]))
      end

      # -- discovery ---------------------------------------------------------

      def scan(workdir)
        refs = []
        skipped = []
        unrecognized = []
        held = census(workdir)
        dirs = Dir.glob(File.join(workdir, CHARTERS_DIRNAME, "*")).select { |path| File.directory?(path) }
        dirs.sort_by { |path| [held[:order].fetch(File.basename(path), held[:order].size), path] }.each do |dir|
          id = File.basename(dir)
          record = held[:by_id][id]
          rel = "#{CHARTERS_DIRNAME}/#{id}"
          if !id.match?(UNIQUE_ID) || !File.file?(File.join(dir, FIRST_PAGE))
            unrecognized << "#{rel}: not a <uniqueID>/#{FIRST_PAGE} charter"
          elsif record.nil?
            unrecognized << "#{rel}: uniqueID #{id} is not in the held listing"
          elsif !record.in_scope?
            skipped << "#{rel}: #{record.title} (#{record.subtitle}) — #{record.rule}, skipped by rule"
          else
            refs << ref_for(dir, record)
          end
        end
        { refs: disambiguate(refs), skipped: skipped, unrecognized: unrecognized + stray_files(workdir) }
      end

      def ref_for(dir, record)
        Nabu::DocumentRef.new(source_id: SLUG,
                              id: "#{URN_PREFIX}#{self.class.slug_for(record.title, record.unique_id)}",
                              path: File.expand_path(File.join(dir, FIRST_PAGE)),
                              metadata: { "unique_id" => record.unique_id })
      end

      def disambiguate(refs)
        colliding = refs.group_by(&:id).select { |_, group| group.size > 1 }.keys
        refs.map do |ref|
          next ref unless colliding.include?(ref.id)

          ref.with(id: "#{ref.id}-#{ref.metadata.fetch('unique_id')[0, 8]}")
        end
      end

      def stray_files(workdir)
        Dir.glob(File.join(workdir, "**", "*"))
           .select { |path| File.file?(path) }
           .reject { |path| path.include?("/#{ATTIC_DIRNAME}/") || File.basename(path).start_with?(".") }
           .map { |path| path.delete_prefix("#{workdir}/") }
           .grep_v(%r{\A#{LISTING_DIRNAME}/\d{4,}\.json\z})
           .grep_v(%r{\A#{CHARTERS_DIRNAME}/[^/]+/\d{4,}\.json\z})
           .reject { |rel| ["README.md", "manifest.yml"].include?(rel) }
           .map { |rel| "#{rel}: non-corpus file" }
      end

      # -- parse internals ---------------------------------------------------

      # Every held page of one charter, merged by position: {record:, words:
      # {position => [[i, key, value] …]}, sentences: [[from, to] …]}.
      def read_charter(dir, unique_id)
        pages = Dir.glob(File.join(dir, "*.json")).sort_by { |path| File.basename(path, ".json").to_i }
        raise ParseError, "#{dir}: no doc-content page held" if pages.empty?

        words = {}
        sentences = []
        record = nil
        last = nil
        pages.each do |path|
          answer = parse_page(path)
          record ||= answer.dig("response", "response", "docs", 0)
          list = answer.dig("response", "mtas", "page", 0, "list", 0) || {}
          last = list["documentMaxPosition"]
          data = list["data"] || {}
          (data["word"] || {}).each { |position, layers| words[Integer(position, 10)] = layers }
          (data["range"] || {}).each_value do |ranges|
            ranges.each { |_id, span, kind, _value| sentences << span if kind == "s" }
          end
        end
        check_charter!(dir, unique_id, record, words, last)
        { record: record, words: words, sentences: sentences.uniq.sort }
      end

      def parse_page(path)
        answer = JSON.parse(SourceRead.utf8_file(path, label: "crm14 charter"))
        raise ParseError, "#{path}: answer status #{answer['status'].inspect}, not ok" unless answer["status"] == "ok"

        answer
      rescue JSON::ParserError => e
        raise ParseError, "#{path}: not JSON: #{e.message}"
      end

      def check_charter!(dir, unique_id, record, words, last)
        raise ParseError, "#{dir}: no charter record in the answer" unless record.is_a?(Hash)
        raise ParseError, "#{dir}: the answer is for #{record['uniqueID']}, not #{unique_id}" unless
          record["uniqueID"] == unique_id

        expected = last.is_a?(Integer) ? last + 1 : nil
        return if expected && words.size == expected && words.keys.minmax == [0, last]

        raise ParseError, "#{dir}: #{words.size} token(s) held of #{expected.inspect} — a doc-content page is missing"
      end

      # The sentences in position order, then any uncovered runs (u1 …) in
      # place; each → {id:, text:, annotations:}.
      def passages_of(charter)
        words = charter.fetch(:words)
        covered = {}
        spans = charter.fetch(:sentences).each_with_index.map do |(from, to), index|
          (from..to).each { |position| covered[position] = true }
          [from, to, "s#{index + 1}"]
        end
        spans += uncovered_runs(words.keys.sort, covered).each_with_index.map do |(from, to), index|
          [from, to, "u#{index + 1}"]
        end
        spans.sort_by { |from, to, _| [from, to] }.filter_map do |from, to, id|
          tokens = (from..to).filter_map { |position| words[position] && token_for(words[position]) }
          next if tokens.empty?

          { id: id, text: Normalize.nfc(tokens.map { |token| token["form"] }.join(" ")),
            annotations: { "tokens" => tokens, "positions" => "#{from}-#{to}" } }
        end
      end

      def uncovered_runs(positions, covered)
        positions.reject { |position| covered[position] }
                 .slice_when { |a, b| b != a + 1 }
                 .map { |run| [run.first, run.last] }
      end

      # One position's layers → the token hash (class note).
      def token_for(layers)
        values = layers.each_with_object({}) { |(_index, key, value), out| out[key] ||= value }
        form = Normalize.nfc(values["t0"].to_s)
        token = { "form" => form }
        expansion = values["t"].to_s
        token["expansion"] = Normalize.nfc(expansion) unless expansion.empty? || expansion == form.downcase
        %w[lemma pos code].each { |key| token[key] = Normalize.nfc(values[key]) if values[key] }
        # A feature upstream lists with no value (null) is left out.
        values.each { |key, value| token[key] = Normalize.nfc(value.to_s) if key.start_with?("feat.") && !value.nil? }
        token
      end

      def metadata_for(unique_id, record, charter, document_ref)
        parts = self.class.title_parts(record["title"]) || {}
        year = record["year"].is_a?(Integer) ? record["year"] : parts["year"]
        place = place_for(parts, record, File.dirname(document_ref.path, 3))
        province = place && place["ancient"].to_s[/,\s*([^,]+)\z/, 1]
        {
          "unique_id" => unique_id, "kloeke" => parts["kloeke"], "number" => parts["number"],
          "type" => record["type"], "collection" => record["sourceCollection"], "year" => year,
          "date" => year && { "not_before" => year, "not_after" => year, "raw" => year.to_s },
          "place" => place, "place_label" => parts["label"] && Normalize.nfc(parts["label"]),
          "place_from_kloeke" => place && parts["label"].nil? ? true : nil,
          "tokens" => charter.fetch(:words).size, "sentences" => charter.fetch(:sentences).size,
          "permalink" => format(ITEM_URL, unique_id),
          "facets" => province && { "province" => { "values" => [province] } }
        }.compact
      end

      # The place hash: the title's label (or, for a code-only title, the
      # label the census gives that Kloeke code), the record's coordinates,
      # the Kloeke code verbatim.
      def place_for(parts, record, workdir)
        kloeke = parts["kloeke"]
        label = parts["label"] || (kloeke && census(workdir)[:places][kloeke.downcase])
        geo = record["localizationLatLng"].to_s.strip
        return nil if label.nil? && geo.empty?

        { "ancient" => label && Normalize.nfc(label), "geo" => geo.empty? ? nil : geo, "kloeke" => kloeke }.compact
      end
    end
  end
end
