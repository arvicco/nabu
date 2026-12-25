# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "nokogiri"

require_relative "ecg_epidoc_parser"
require_relative "epidoc_inscription_adapter"
require_relative "../fetch/zip_fetch"
require_relative "../redirect_follow"
require_relative "../paced_crawl"
require_relative "source_read"

module Nabu
  module Adapters
    # The Epigraphic Corpus of Georgia (ECG) — the inscriptions of Georgia
    # and its historical neighbourhood (Tao-Klarjeti, Dagestan, the Holy
    # Land) in Georgian, Greek, Aramaic, Hebrew, Armenian and Latin, from
    # the Armazi bilingual and the 5th-century Bolnisi building inscription
    # to the late Middle Ages: one EpiDoc TEI record per inscription with
    # its edition (asomtavruli and nuskhuri transcribed to Mkhedruli,
    # abbreviations expanded, lemmatized words), Georgian and English
    # translations, commentary and bibliography. Built by the Institute of
    # Linguistic Studies of Ilia State University (epigraphy.iliauni.edu.ge).
    # Parser family epidoc-inscription, the EcgEpidocParser dialect.
    #
    # == Upstream and grains (read 2026-12-23)
    #
    # The site is static pages. browse.html lists the inscriptions — one
    # <article class="inscription-item" data-id="ECGnnn"> each, linking
    # inscriptions/ECGnnn.html, the total advertised in <span id="count">:
    # 510 listings naming 508 distinct ids (ECG01 and ECG1017 are each listed
    # twice, for two different inscriptions — one record each at most).
    # Grains:
    # - browse.html — the census, held whole as the crawl universe;
    # - xml/<id>.xml — the record: TAKEN, one document each (plus its
    #   translation siblings, -ka Georgian and -en English);
    # - inscriptions/<id>.html — the display page (the header as HTML and
    #   the edition div): REJECTED, never fetched — the XML is the whole
    #   record.
    # A path the server does not hold answers the home page (HTML, 200 —
    # robots.txt too). A zero-padded four-digit list id is served under its
    # three-digit spelling (the list's ECG0100 is xml/ECG100.xml, whose
    # idno still says ECG0100), so such an id whose own spelling is not a
    # record is asked once more under that spelling; an id served under no
    # spelling asked (the two ECG01 Aramaic listings: ECG01 and ECG001 both
    # answer the home page) is ledgered "no-record" and counted skipped by
    # rule. A record is filed under its LIST id, which is
    # the urn tail (urn:nabu:ecg:ecg0100).
    #
    # Reconciliation: 510 listings = held records + ledgered no-record ids
    # + 2 repeated listings — discovery_skips states all three.
    #
    # == Licence
    #
    # Every record's own <availability><licence target="http://
    # creativecommons.org/licenses/by-nc-sa/3.0/">, verbatim: "დოკუმენტი
    # ვრცელდება Creative Commons Attribution-NonCommercial-ShareAlike 3.0
    # ლიცენზიით." ("The document is distributed under the Creative Commons
    # Attribution-NonCommercial-ShareAlike 3.0 licence.") → class nc.
    #
    # == fetch: the paced-crawl rail (architecture §19)
    #
    # Every sync re-reads browse.html (a list naming no inscription, or fewer
    # than INDEX_FLOOR of the held list's ids, aborts before anything
    # lands), then the "records" lane takes one paced GET per listed id not
    # yet held or ledgered, in list order — two when the three-digit
    # spelling is asked too. A body that is not a TEI record (the home page)
    # is no record; 403/404/410 are refusals; a timeout after the retries
    # is ledgered timeout-stuck; a 5xx on one record is the engine's
    # unserved rule (asked once more, recorded, asked again at the next
    # sync). DELAY 3 s (no robots.txt is
    # served, so no stated delay), SLICE 260: about 520 requests, two syncs
    # of about 14 minutes each.
    class Ecg < Nabu::Adapter
      include EpidocInscriptionAdapter

      SLUG = "ecg"
      BASE_URL = "https://epigraphy.iliauni.edu.ge"
      BROWSE_URL = "#{BASE_URL}/browse.html".freeze
      RECORD_URL = "#{BASE_URL}/xml/%s.xml".freeze
      URN_PREFIX = "urn:nabu:ecg:"
      BROWSE_FILE = "browse.html"
      RECORDS_DIRNAME = "xml"
      LEDGER_FILE = ".ecg-crawl.json"
      # A list item's data-id: ECG and digits on every live item.
      LIST_ID = /\A[A-Za-z]*\d+\z/
      # A four-digit list id with a leading zero, served (when at all)
      # under its three-digit spelling: ECG0100 → xml/ECG100.xml.
      PADDED_ID = /\A(?<prefix>[A-Za-z]+)0+(?<number>\d{3,})\z/
      # const: crawl politeness pause, not a corpus claim — no robots.txt
      # is served; one request every three seconds.
      DELAY = 3.0
      # Half the census a slice: two syncs take the 508 ids.
      SLICE = 260
      TIMEOUT_ATTEMPTS = 3
      TIMEOUT_BACKOFF = 5.0
      OUTAGE_RUN = 3
      NO_RECORD = "no-record"
      STUCK = "timeout-stuck"
      # A re-read list naming fewer ids than this share of the held list's
      # is a broken page, never a corpus that shrank.
      INDEX_FLOOR = 0.9
      RECORD_CRAWL = Nabu::PacedCrawl::Spec.new(
        name: "records", ledger_file: LEDGER_FILE,
        classes: { denied: "denied", empty: NO_RECORD, timeout: STUCK },
        delay: DELAY, slice: SLICE, timeout_attempts: TIMEOUT_ATTEMPTS, timeout_backoff: TIMEOUT_BACKOFF,
        outage_statuses: [:timeout], outage_run: OUTAGE_RUN,
        schedule: Nabu::PacedCrawl::Schedule.new(cadence: :per_phase, slices_per_phase: 2, stop_after_zero_slices: 1)
      )
      LEDGER_CLASSES = RECORD_CRAWL.class_names.freeze
      DENIED_STATUSES = [403, 404, 410].freeze
      TIMEOUT_PATTERN = /transport error for .*(timeout|timed out|execution expired)/i

      CREDIT = "Epigraphic Corpus of Georgia (Ilia State University, Institute of Linguistic Studies; " \
               "epigraphy.iliauni.edu.ge)"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Epigraphic Corpus of Georgia — the inscriptions of Georgia (Ilia State University)",
        license: "CC BY-NC-SA 3.0, stated in every record's <availability><licence " \
                 "target=\"http://creativecommons.org/licenses/by-nc-sa/3.0/\">, verbatim: \"დოკუმენტი " \
                 "ვრცელდება Creative Commons Attribution-NonCommercial-ShareAlike 3.0 ლიცენზიით.\" (read " \
                 "2026-12-23)",
        license_class: "nc",
        upstream_url: BROWSE_URL,
        parser_family: "epidoc-inscription",
        credit: CREDIT
      )

      # The held list, parsed: ids in page order (repeats kept), the
      # advertised count.
      Listing = Data.define(:ids, :advertised) do
        def unique_ids = ids.uniq

        def repeats = ids.tally.select { |_id, count| count > 1 }
      end

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(label: "ECG inscription list", zip_url: BROWSE_URL, metadata_url: nil,
                                            state_subdir: "", liveness_only: true)]
      end

      # browse.html → Listing (a pure function of the page).
      def self.listing(html)
        doc = Nokogiri::HTML(html)
        ids = doc.css("article.inscription-item").filter_map do |item|
          id = item["data-id"].to_s.strip
          id if id.match?(LIST_ID)
        end
        advertised = doc.at_css("#count")&.text.to_s.strip
        Listing.new(ids: ids, advertised: advertised.match?(/\A\d+\z/) ? advertised.to_i : nil)
      end

      # The spellings a listed id is asked under, in order: its own, then
      # for a zero-padded four-digit id the three-digit one (ECG0100 →
      # ECG100).
      def self.spellings(id)
        match = id.match(PADDED_ID)
        match ? [id, "#{match[:prefix]}#{match[:number]}"] : [id]
      end

      def initialize(translations: true, delay: DELAY, slice: SLICE, http: Nabu::ZipFetch.default_http,
                     timeout_backoff: TIMEOUT_BACKOFF, sleeper: ->(seconds) { sleep(seconds) },
                     user_agent: Nabu::WikiFetch::USER_AGENT)
        super(translations: translations)
        @delay = delay
        @slice = slice
        @http = http
        @timeout_backoff = timeout_backoff
        @sleeper = sleeper
        @user_agent = user_agent
      end

      # -- fetch -------------------------------------------------------------

      # +force+ is part of the fetch interface; nothing here ever deletes.
      def fetch(workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
        note = refresh_listing!(workdir, progress)
        crawl = record_crawl(workdir, progress: progress)
        @sleeper.call(@delay) if @delay.positive?
        report = crawl.slice!
        lines = report.lines
        lines.each { |line| progress&.call("#{line}\n") }
        abort_outage!(report) if report.outage_aborted?
        Nabu::FetchReport.new(sha: crawl_sha(workdir, crawl.ledger), fetched_at: Time.now,
                              notes: ([note] + lines).join("; "))
      end

      # The chain runner's seam (rake crawl:chain): the one paced lane.
      def paced_crawls(workdir, progress: nil)
        { RECORD_CRAWL.name => record_crawl(workdir, progress: progress) }
      end

      # The crawl-list hook: a crawl started on a never-synced tree fetches
      # the list first; a held list is left to the syncs.
      def ensure_crawl_census!(workdir, progress: nil)
        return nil if held_listing(workdir)

        refresh_listing!(workdir, progress)
      end

      # The records lane: the held list's distinct ids in page order, held
      # = xml/<id>.xml, one paced GET per id (two when the three-digit
      # spelling is asked too).
      def record_crawl(workdir, progress: nil)
        Nabu::PacedCrawl::Engine.new(
          spec: RECORD_CRAWL.with(delay: @delay, slice: @slice, timeout_backoff: @timeout_backoff),
          dir: workdir, progress: progress, sleeper: @sleeper,
          universe: -> { held_listing(workdir)&.unique_ids || [] },
          held: ->(id) { File.file?(record_path(workdir, id)) },
          fetch_one: ->(id) { fetch_record!(workdir, id) }
        )
      end

      def held_listing(workdir)
        path = File.join(workdir, BROWSE_FILE)
        return nil unless File.file?(path)

        self.class.listing(SourceRead.utf8_file(path, label: "#{SLUG} list"))
      end

      # -- discover ----------------------------------------------------------

      def discovery_skips(workdir)
        scan = scan(workdir)
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: scan[:skipped].size, unrecognized: scan[:unrecognized].size,
                                          notes: scan[:skipped] + scan[:unrecognized])
      end

      private

      def parser
        @parser ||= EcgEpidocParser.new(urn_prefix: URN_PREFIX)
      end

      def record_paths(workdir) = scan(workdir)[:paths]

      # The held records the list names, and every listed id or file that
      # mints nothing, each with its reason.
      def scan(workdir)
        result = { paths: [], skipped: [], unrecognized: [] }
        listing = held_listing(workdir)
        files = Dir.glob(File.join(workdir, RECORDS_DIRNAME, "*.xml")).to_h do |path|
          [File.basename(path, ".xml"), path]
        end
        unless listing
          result[:unrecognized] << "#{BROWSE_FILE} absent — the list was never fetched" unless files.empty?
          return result
        end

        ledger = ledgered(workdir)
        listing.unique_ids.each do |id|
          if files.key?(id) then result[:paths] << files.delete(id)
          else result[:skipped] << unheld_note(id, ledger[id])
          end
        end
        listing.repeats.each do |id, count|
          result[:skipped] << "#{id}: listed #{count} times for different inscriptions — one record at most " \
                              "(#{count - 1} listing(s) mint nothing)"
        end
        files.each_key { |id| result[:unrecognized] << "#{RECORDS_DIRNAME}/#{id}.xml: not in the held list" }
        result
      end

      def unheld_note(id, ledger_class)
        case ledger_class
        when NO_RECORD then "#{id}: listed, but no record is served (#{self.class.spellings(id).join(', ')} " \
                            "answered the home page) — ledgered #{NO_RECORD}"
        when nil then "#{id}: awaiting the crawl"
        else "#{id}: ledgered #{ledger_class}"
        end
      end

      # id → its ledger class.
      def ledgered(workdir)
        path = File.join(workdir, LEDGER_FILE)
        return {} unless File.file?(path)

        raw = JSON.parse(SourceRead.utf8_file(path, label: "ecg ledger"))
        LEDGER_CLASSES.each_with_object({}) do |name, map|
          Array(raw[name]).each { |id| map[id.to_s] = name }
        end
      rescue JSON::ParserError
        {}
      end

      # -- the list ------------------------------------------------------------

      def refresh_listing!(workdir, progress)
        progress&.call("#{SLUG} list: #{BROWSE_URL}\n")
        response, = Nabu::RedirectFollow.get(BROWSE_URL, http: @http, error: Nabu::FetchError,
                                                         headers: { "User-Agent" => @user_agent })
        html = response.body.to_s.dup.force_encoding(Encoding::UTF_8)
        listing = self.class.listing(html)
        raise FetchError, "#{SLUG}: the list names no inscription — a reshaped or maintenance page" if
          listing.ids.empty?

        held = held_listing(workdir)&.unique_ids&.size
        if held && listing.unique_ids.size < (held * INDEX_FLOOR).floor
          raise FetchError, "#{SLUG}: the list names #{listing.unique_ids.size} ids against #{held} held " \
                            "— a truncated page, nothing written"
        end
        write_atomic!(File.join(workdir, BROWSE_FILE), html)
        "list: #{listing.ids.size} listings, #{listing.unique_ids.size} distinct ids " \
          "(advertised #{listing.advertised || 'nothing'})"
      end

      # -- the crawl -----------------------------------------------------------

      def abort_outage!(report)
        ids = report.outage[:ids]
        raise FetchError, "#{SLUG} crawl aborted — upstream outage: #{ids.size} consecutive record(s) failed " \
                          "(#{ids.join(', ')}); nothing ledgered for the run, the next sync resumes here"
      end

      # One id → a PacedCrawl::Outcome: :ok (a TEI record held under the
      # list id), :denied (a refusal), :empty (no spelling serves a record),
      # :timeout (a transport timeout). Any other answer raises: a 5xx is
      # read by the engine as this record not served (PacedCrawl::UNSERVED);
      # anything else stops the slice, the next sync resumes.
      def fetch_record!(workdir, id)
        response = nil
        self.class.spellings(id).each_with_index do |spelling, index|
          @sleeper.call(@delay) if index.positive? && @delay.positive?
          response, = Nabu::RedirectFollow.get(
            format(RECORD_URL, spelling), http: @http, error: Nabu::FetchError,
                                          accept: [200, *DENIED_STATUSES],
                                          headers: { "User-Agent" => @user_agent }
          )
          return outcome(:denied, response) if DENIED_STATUSES.include?(response.status)

          body = response.body.to_s.b
          next unless record?(body)

          write_atomic!(record_path(workdir, id), body)
          return outcome(:ok, response)
        end
        outcome(:empty, response)
      rescue Nabu::FetchError => e
        raise unless e.message.match?(TIMEOUT_PATTERN)

        Nabu::PacedCrawl::Outcome.new(status: :timeout, evidence: { body_head: Nabu::PacedCrawl.body_head(e.message) })
      end

      # A TEI record, never the home page the server answers for a path it
      # does not hold.
      def record?(body) = body.include?("<TEI") && body.include?("teiHeader")

      def outcome(status, response)
        Nabu::PacedCrawl::Outcome.from_body(status, http_status: response.status, body: response.body)
      end

      def write_atomic!(target, body)
        FileUtils.mkdir_p(File.dirname(target))
        File.binwrite("#{target}.tmp", body)
        File.rename("#{target}.tmp", target)
      end

      def record_path(workdir, id) = File.join(workdir, RECORDS_DIRNAME, "#{id}.xml")

      # The crawl identity: the held list and records, the ledgered classes.
      def crawl_sha(workdir, ledger)
        files = Dir.glob(File.join(workdir, BROWSE_FILE)) + Dir.glob(File.join(workdir, RECORDS_DIRNAME, "*.xml"))
        held = files.map { |path| [path.delete_prefix(workdir), Digest::SHA256.file(path).hexdigest] }.sort
        classes = LEDGER_CLASSES.map { |key| ledger.fetch(key, []).sort }
        Digest::SHA256.hexdigest(JSON.generate([held, *classes]))
      end
    end
  end
end
