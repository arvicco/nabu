# frozen_string_literal: true

require "date"
require "digest"
require "fileutils"
require "json"
require "nokogiri"

require_relative "../fetch/zip_fetch"
require_relative "../redirect_follow"
require_relative "../fetch/wiki_fetch"
require_relative "../normalize"
require_relative "../paced_crawl"
require_relative "coptot_tei_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # coptot: the Digital Edition of the Coptic Old Testament of the
    # Niedersächsische Akademie der Wissenschaften zu Göttingen
    # ("Digitale Gesamtedition und Übersetzung des koptisch-sahidischen
    # Alten Testaments"), served from its Virtual Manuscript Room
    # (coptot.manuscriptroom.com) — the same VMR software as the Münster NT
    # room (ntvmr): a Liste of every catalogued witness and, per witness,
    # the published page-by-page, verse-by-verse transcription in TEI. The
    # witnesses are Coptic Old Testament manuscripts, Sahidic above all
    # (the sa sigla), with Bohairic, Akhmimic, Lycopolitan, Mesokemic and
    # Fayyumic ones, the White Monastery codex leaves (MONB.*) and
    # uncatalogued fragments.
    #
    # == License (verified first-hand on every fixture transcript, 2027-01-01)
    #
    # Every transcript/get TEI header's availability carries, verbatim:
    # "(C) 2027 Niedersächsische Akademie der Wissenschaften zu Göttingen"
    # over "Digitale Gesamtedition und Übersetzung des koptisch-sahidischen
    # Alten Testaments", "This work is licensed under a Creative Commons
    # Attribution-ShareAlike 4.0 International License" linking
    # https://creativecommons.org/licenses/by-sa/4.0/, and the transcribers'
    # line ("Transcribers: …; Revisors: …") → attribution (CC BY-SA). The
    # project's data plan had been read as CC BY; the files themselves say
    # BY-SA, and the files are what is taken. A held transcript whose header
    # carries no Creative Commons statement is not admitted (ParseError →
    # quarantine). Page images are never fetched.
    #
    # == Etiquette (read first-hand 2027-01-01)
    #
    # robots.txt asks bulk consumers to get in touch for an export and
    # names Crawl-delay 10 for every agent; the owner has ruled a robots
    # file no bar to this fetcher, and the project opens no robots gate. The
    # API's own usage pages state no rate. A plain GET under the library's
    # User-Agent is answered (HTTP 200, no login, no challenge). DELAY is
    # one second between requests, the house pace where upstream documents
    # none; transcript/get assembles a whole manuscript per request, so the
    # requests are strictly serial (the next waits for the answer).
    #
    # == Upstream's delivery grains (enumerated 2027-01-01)
    #
    # - the LISTE (metadata/liste/get/): ONE XML document, <manuscripts
    #   count="1680"> with one empty <manuscript> per catalogued record
    #   (docID, gaNum — the siglum —, orig — the date —, lang "grc" on all
    #   1,680, origEarly/origLate 0 on all). Held whole as liste.xml: the
    #   census.
    # - the MANUSCRIPT (transcript/get/?docID=<id>&pageID=ALL&format=teiraw):
    #   the whole published transcription, TEI — TAKEN as the document. An
    #   untranscribed record answers HTTP 200 with <error code="1"
    #   message="No Transcription Available for GA: Boe 1 page: ALL"/>
    #   (ledgered no-transcript); error code 300 is an unknown docID.
    # - the PAGE / verse-range cuts of the same TEI, transcript/export (SWORD
    #   imp), the v11n tables — never fetched (subsumed or not text).
    # - the Liste's NON-MANUSCRIPT records — REJECTED by rule, never crawled:
    #   the room's editorial base texts (seven-digit docIDs 16xxxxx–19xxxxx:
    #   Sa, SahidicBible, Bo, Ach, Fa, LXX, Ethiopic and Arabic base texts —
    #   the Sahidic reading text is held already through coptic-scriptorium's
    #   sahidic.ot, which names CoptOT as its source), the working records
    #   99944xx (copies named by another record's docID, anaphora and
    #   antiphonary working editions, a versification table, "test",
    #   "YYY"), and records with no siglum.
    # - a crawled transcription whose header language is not a Coptic
    #   dialect (a Greek LXX siglum, an Arabic lectionary) — skipped by rule
    #   at discover, counted with its language; an error answer found on
    #   disk likewise.
    #
    # == Reconciliation (the whole Liste, fetched 2027-01-01, 278,500 B)
    #
    # Upstream advertises count="1680" and lists 1,680 records: 1,634 to
    # crawl (sa 822, Uncat 345, Boe 324, bo 33, MONB 22, Var 21, mae 8, fa 8,
    # LXX-family sigla 18, ac 3, ar 3, ly 2, pbo 1, cw 1 and the rest) + 46
    # rejected by rule (12 base texts, 31 working records, 3 more with no
    # siglum). 296 of the 1,634 carry a date, 293 read to an envelope. How
    # many of the 1,634 carry a
    # published transcription is known only at the cone's end (probed:
    # sa 6, pbo 2, ac 201 do; Boe 1, MONB.BA, sa 16L Hymns, mae 1, fa 1,
    # bo 3000L, ar 1L and four Uncat/Pierpont records do not): expected
    # held + no-transcript + not-found (+ denied) = 1,634.
    #
    # == Documents and passages
    #
    # Document = manuscript, urn urn:nabu:coptot:<siglum slug> (sa-6, pbo-2,
    # ac-201, monb-ba; an "Uncat - …" fragment is uncat-<docID>); two
    # records sharing a slug (Boe 302 twice) both take -d<docID>. Passage =
    # verse (…:sa-6:ps.1.1) or the page where an ab carries no key. Text
    # policy: NtvmrTeiParser's (the first hand, restorations read through;
    # corrections, margins, Leiden counts and per-word tokens ride
    # annotations). Language cop on every document; the dialect is the
    # header's langUsage ident (sa, bo, ach, ly, mae, fa).
    #
    # == Axes (aggressive mining)
    #
    # - lect — the header's dialect → the `dialect` facet (Sahidic …) →
    #   config/lect_facet_rules.yml coptot-dialect onto cop/sah, cop/boh …
    # - date — the Liste's orig field (date_for): Roman centuries (VI/VII,
    #   VII-VIII, XII(?), XIa, and Coptic letters typed for Roman ones,
    #   Ⲭ/ⲬⲒ), years (848, 1273 AD, 982/992, "992 or 982", 927/928-939/940;
    #   an "AM" Martyrs'-era year is dropped beside its AD year), ordinal
    #   centuries ("13th/14th century"). "Before N" readings and unreadable
    #   numerals (IIX-XI) mint no envelope; the raw rides liste_date.
    # - place — none: msIdentifier is the present holding (every one the
    #   header lists rides metadata holdings), not an origin.
    # - kind — every document is a witness of the Old Testament.
    class Coptot < Nabu::Adapter
      SLUG = "coptot"
      HOST = "https://coptot.manuscriptroom.com"
      API = "#{HOST}/community/vmr/api".freeze
      LISTE_URL = "#{API}/metadata/liste/get/".freeze
      TRANSCRIPT_URL = "#{API}/transcript/get/?docID=%s&pageID=ALL&format=teiraw".freeze
      WORKSPACE_URL = "#{HOST}/manuscript-workspace?docID=%s".freeze
      URN_PREFIX = "urn:nabu:coptot:"
      LANGUAGE = "cop"

      LISTE_FILE = "liste.xml"
      CENSUS_STATE = ".coptot-census.json"
      TRANSCRIPTS_DIRNAME = "transcripts"
      LEDGER_FILE = ".coptot-crawl.json"

      # const: the house pace between requests (upstream documents no rate)
      DELAY = 1.0
      # const: the measured answer time of one transcript/get, rounded up —
      # 0.6 s for an error answer, 1–5 s for a transcription (2027-01-01) —
      # so a read never sliced is priced 1,634 × (1 + 2) s ≈ 82 min
      ANSWER_SECONDS = 2.0
      # Records per sync: 400 × ~3 s ≈ 20 min; the whole cone is five slices.
      SLICE = 400
      TIMEOUT_ATTEMPTS = 3
      TIMEOUT_BACKOFF = 30.0
      OUTAGE_RUN = 3
      NO_TRANSCRIPT = "no-transcript"
      TEXTLESS = "textless"
      NOT_FOUND = "not-found"
      MALFORMED = "malformed"
      STUCK = "timeout-stuck"
      SERVER_ERROR = "server-error"
      # The transcript lane's declared schedule: the whole cone (five
      # slices, about 82 min) in one phase; a chained run stops after three
      # zero-yield slices (the Boe and Uncat ranges are likely deserts).
      TRANSCRIPT_CRAWL = Nabu::PacedCrawl::Spec.new(
        name: "transcripts", ledger_file: LEDGER_FILE,
        classes: { denied: "denied", empty: NO_TRANSCRIPT, timeout: STUCK },
        subclasses: { denied: [NOT_FOUND, MALFORMED], empty: [TEXTLESS], timeout: [SERVER_ERROR] },
        unserved_from: [SERVER_ERROR],
        delay: DELAY, slice: SLICE, timeout_attempts: TIMEOUT_ATTEMPTS, timeout_backoff: TIMEOUT_BACKOFF,
        outage_statuses: [:timeout], outage_run: OUTAGE_RUN, answer_seconds: ANSWER_SECONDS,
        schedule: Nabu::PacedCrawl::Schedule.new(cadence: :per_phase, slices_per_phase: 5, stop_after_zero_slices: 3)
      )
      LEDGER_CLASSES = TRANSCRIPT_CRAWL.class_names.freeze
      DENIED_STATUSES = [403, 404, 410].freeze
      SERVER_ERRORS = (500..599).to_a.freeze

      # The Liste's non-manuscript docID classes (see the header).
      BASE_TEXT = /\A1[6-9]\d{5}\z/
      WORKING_RECORD = /\A99944\d{2}\z/
      DOC_ID = /\A\d+\z/
      ERROR_ANSWER = /\A\s*(?:<\?xml[^>]*\?>\s*)?<error\b/
      ERROR_ANSWER_MAX_BYTES = 1024
      HEADER_LANGUAGE = /<language\s+ident="([^"]*)"/
      # The header's langUsage ident → the dialect (the facet value the
      # coptot-dialect rule reads). "ac" is the room's siglum prefix for
      # Akhmimic; "ach" its header ident.
      DIALECTS = { "sa" => "Sahidic", "bo" => "Bohairic", "ach" => "Akhmimic", "ac" => "Akhmimic",
                   "ly" => "Lycopolitan", "mae" => "Mesokemic", "fa" => "Fayyumic" }.freeze

      CREDIT = "Niedersächsische Akademie der Wissenschaften zu Göttingen — Digitale Gesamtedition und " \
               "Übersetzung des koptisch-sahidischen Alten Testaments (coptot.manuscriptroom.com)"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "CoptOT — the Göttingen Coptic Old Testament: published Coptic OT manuscript transcriptions",
        license: "Creative Commons Attribution-ShareAlike 4.0 (every transcript TEI header: \"This work is " \
                 "licensed under a Creative Commons Attribution-ShareAlike 4.0 International License\", " \
                 "https://creativecommons.org/licenses/by-sa/4.0/; \"(C) Niedersächsische Akademie der " \
                 "Wissenschaften zu Göttingen\"). Credit the Academy's Coptic Old Testament project and the " \
                 "transcribers each header names. Transcriptions only — no page image is used",
        license_class: "attribution",
        upstream_url: HOST,
        parser_family: "coptot-tei",
        credit: CREDIT
      )

      # One Liste record; +rule+ names why a record is not crawled.
      Record = Data.define(:doc_id, :siglum, :orig, :rule) do
        def in_scope? = rule.nil?
      end

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "coptot home", zip_url: "#{HOST}/", metadata_url: nil, state_subdir: "", liveness_only: true
        )]
      end

      # The Liste XML → [Record], upstream's order.
      def self.liste_records(xml)
        root = Nokogiri::XML(xml).root
        raise FetchError, "coptot Liste: no <manuscripts> root — the shape changed" unless root&.name == "manuscripts"

        root.xpath("./manuscript").map do |node|
          doc_id = node["docID"].to_s
          siglum = node["gaNum"].to_s.strip
          Record.new(doc_id: doc_id, siglum: siglum, orig: node["orig"].to_s.strip, rule: rule_for(doc_id, siglum))
        end
      end

      def self.rule_for(doc_id, siglum)
        return "base-text" if doc_id.match?(BASE_TEXT)
        return "working-record" if doc_id.match?(WORKING_RECORD)
        return "no-siglum" if siglum.empty? || !doc_id.match?(DOC_ID)

        nil
      end

      def self.liste_count(xml)
        value = Nokogiri::XML(xml).root&.[]("count")
        value&.match?(/\A\d+\z/) ? Integer(value, 10) : nil
      end

      # The urn slug of a siglum: accents folded, downcased, every other run
      # a hyphen; an uncatalogued fragment ("Uncat - <holding>") is named by
      # its docID.
      def self.siglum_slug(siglum, doc_id)
        return "uncat-#{doc_id}" if siglum.start_with?("Uncat")

        slug = siglum.unicode_normalize(:nfkd).gsub(/\p{Mn}/, "").downcase.gsub(/[^a-z0-9]+/, "-")
        slug = slug.gsub(/\A-+|-+\z/, "")
        slug.empty? ? "d#{doc_id}" : slug
      end

      # Coptic capitals typed for Roman numerals in the date field (Ⲭ/ⲬⲒ).
      COPTIC_ROMAN = { "Ⲓ" => "I", "ⲓ" => "I", "Ⲭ" => "X", "ⲭ" => "X" }.freeze
      ROMAN = { "I" => 1, "V" => 5, "X" => 10 }.freeze
      ROMAN_TOKEN = /(?<![A-Za-z])([IVX]+)(?![A-Z])/
      ORDINAL_CENTURY = /(?<!\d)(\d{1,2})(?:st|nd|rd|th)\b/
      YEAR = %r{(?<!\d)(\d{3,4})(?:\s*[/-]\s*(\d{1,4}))?(?!\d)}
      MARTYRS_ERA = /\(?\s*\d+\s*AM\s*\)?/
      # "Before 1443 AD" bounds one side only — no envelope ("before
      # Patriarchal Reform" beside a century is a note, not a bound).
      TERMINUS_ANTE_QUEM = /\bbefore\s+\d/i

      # The Liste's orig field → {"not_before", "not_after", "raw"} or nil.
      def self.date_for(orig)
        raw = orig.to_s.strip
        return nil if raw.empty? || raw.match?(TERMINUS_ANTE_QUEM)

        text = raw.gsub(MARTYRS_ERA, " ").gsub(/[ⲒⲓⲬⲭ]/) { |char| COPTIC_ROMAN.fetch(char) }
        bounds = year_bounds(text)
        bounds = century_bounds(text) if bounds.empty?
        return nil if bounds.nil? || bounds.empty?

        { "not_before" => bounds.min, "not_after" => bounds.max, "raw" => raw }
      end

      def self.year_bounds(text)
        text.scan(YEAR).flat_map do |first, second|
          start = Integer(first, 10)
          finish = second ? expand_year(first, second) : start
          [start, [finish, start].max]
        end.grep(100..1900)
      end

      # Ordinal and Roman centuries; nil when a Roman token is no numeral
      # (IIX) — no honest envelope.
      def self.century_bounds(text)
        numbers = text.scan(ORDINAL_CENTURY).map { |(digits)| Integer(digits, 10) }
        romans = text.scan(ROMAN_TOKEN).map { |(token)| century(token) }
        return nil if romans.include?(nil)

        (numbers + romans).grep(1..20).flat_map { |n| [((n - 1) * 100) + 1, n * 100] }
      end

      def self.expand_year(first, second)
        return Integer(second, 10) if second.length >= first.length

        Integer(first[0, first.length - second.length] + second, 10)
      end

      def self.century(token)
        values = token.chars.map { |char| ROMAN.fetch(char) }
        total = values.each_with_index.sum do |value, index|
          following = values[index + 1]
          following && following > value ? -value : value
        end
        total.between?(1, 20) && roman(total) == token ? total : nil
      end

      def self.roman(number)
        [[10, "X"], [9, "IX"], [5, "V"], [4, "IV"], [1, "I"]].each_with_object(+"") do |(value, mark), out|
          while number >= value
            out << mark
            number -= value
          end
        end
      end

      # A 200 body → [status, ledger subclass or nil] (the ntvmr verdicts).
      def self.transcript_verdict(body)
        if body.match?(ERROR_ANSWER)
          code = Nokogiri::XML(body).root&.[]("code")
          return [:empty, nil] if code == "1"
          return [:denied, NOT_FOUND] if code == "300"

          return [:denied, nil]
        end
        result = CoptotTeiParser.parse(body, label: "coptot transcript")
        result.verses.empty? ? [:empty, TEXTLESS] : [:ok, nil]
      rescue ParseError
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
        crawl = transcript_crawl(workdir, progress: progress)
        report = crawl.slice!
        lines = report.lines
        lines.each { |line| progress&.call("#{line}\n") }
        abort_outage!(report) if report.outage_aborted?
        Nabu::FetchReport.new(sha: crawl_sha(workdir, held_ids(workdir), crawl.ledger), fetched_at: @clock.call,
                              notes: ([census_note] + lines).join("; "))
      end

      # The chain runner's seam: the one paced lane.
      def paced_crawls(workdir, progress: nil)
        { TRANSCRIPT_CRAWL.name => transcript_crawl(workdir, progress: progress) }
      end

      # The crawl-list hook: a crawl started on a never-synced tree fetches
      # the Liste (one GET) first. The list's note, or nil when held.
      def ensure_crawl_census!(workdir, progress: nil)
        return nil if File.file?(File.join(workdir, LISTE_FILE))

        FileUtils.mkdir_p(workdir)
        ensure_census!(workdir, progress)
      end

      def transcript_crawl(workdir, progress: nil)
        Nabu::PacedCrawl::Engine.new(
          spec: TRANSCRIPT_CRAWL.with(delay: @delay, slice: @slice, timeout_backoff: @timeout_backoff),
          dir: workdir, progress: progress, sleeper: @sleeper,
          universe: -> { census(workdir).fetch(:in_scope).map(&:doc_id) },
          held: ->(id) { File.file?(transcript_path(workdir, id)) },
          fetch_one: ->(id) { fetch_transcript!(workdir, id) }
        )
      end

      # The held census, offline: {count:, records:, in_scope:, rejected:,
      # by_id:, order:} (empty shapes when liste.xml is absent).
      def census(workdir)
        @census[workdir] ||= begin
          path = File.join(workdir, LISTE_FILE)
          xml = File.file?(path) ? SourceRead.utf8_file(path, label: "coptot Liste") : nil
          records = xml ? self.class.liste_records(xml) : []
          { count: xml && self.class.liste_count(xml), records: records,
            in_scope: records.select(&:in_scope?), rejected: records.reject(&:in_scope?),
            by_id: records.to_h { |record| [record.doc_id, record] },
            order: records.each_with_index.to_h { |record, index| [record.doc_id, index] } }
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
        xml = read_transcript(document_ref.path)
        result = CoptotTeiParser.parse(xml, label: document_ref.path)
        header = result.header
        unless header.license_url
          raise ParseError, "#{document_ref.path}: no Creative Commons statement in the TEI header — not admitted"
        end

        doc_id = document_ref.metadata.fetch("doc_id")
        record = census(File.dirname(document_ref.path, 2))[:by_id][doc_id]
        holdings = holdings_of(xml)
        document = Nabu::Document.new(
          urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
          title: title_for(document_ref.metadata.fetch("siglum"), holdings),
          metadata: metadata_for(doc_id, document_ref.metadata.fetch("siglum"), record, result, xml, holdings)
        )
        result.verses.each do |verse|
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{verse.urn_tail}", language: LANGUAGE,
                                        text: verse.text, sequence: document.size + 1,
                                        annotations: verse.annotations)
        end
        raise ParseError, "#{document_ref.path}: the transcription carries no lettered verse or page" if document.empty?

        document
      end

      private

      # -- census ------------------------------------------------------------

      def ensure_census!(workdir, progress)
        path = File.join(workdir, LISTE_FILE)
        fetched = false
        unless File.file?(path)
          progress&.call("coptot census: #{LISTE_URL}\n")
          response, = Nabu::RedirectFollow.get(LISTE_URL, http: @http, error: Nabu::FetchError,
                                                          headers: { "User-Agent" => Nabu::WikiFetch::USER_AGENT })
          body = response.body.to_s.dup.force_encoding(Encoding::UTF_8)
          defend_liste!(body)
          write_atomic!(path, body)
          write_census_state!(workdir, body)
          @census.delete(workdir)
          fetched = true
          @sleeper.call(@delay) if @delay.positive?
        end
        held = census(workdir)
        "census #{held[:records].size} Liste record(s) (upstream count #{held[:count]}) = " \
          "#{held[:in_scope].size} to crawl + #{held[:rejected].size} rejected by rule " \
          "(#{rejected_tally(held[:rejected])})#{fetched ? ' — Liste fetched' : ' — held Liste reused'}"
      end

      def rejected_tally(records)
        records.group_by(&:rule).map { |rule, group| "#{rule} #{group.size}" }.join(", ")
      end

      # The truncation defense: the advertised count must equal the records.
      def defend_liste!(body)
        records = self.class.liste_records(body)
        count = self.class.liste_count(body)
        raise FetchError, "coptot Liste states no record count — upstream shape changed" if count.nil?
        return if count == records.size && records.any?(&:in_scope?)

        raise FetchError, "coptot Liste is TRUNCATED: upstream states count=#{count}, the answer lists " \
                          "#{records.size} record(s) — retry"
      end

      def write_census_state!(workdir, body)
        state = { "url" => LISTE_URL, "fetched_on" => @clock.call.utc.to_date.iso8601,
                  "count" => self.class.liste_count(body), "bytes" => body.bytesize,
                  "sha256" => Digest::SHA256.hexdigest(body) }
        write_atomic!(File.join(workdir, CENSUS_STATE), "#{JSON.pretty_generate(state)}\n")
      end

      # -- the crawl ---------------------------------------------------------

      def abort_outage!(report)
        ids = report.outage[:ids]
        raise FetchError, "coptot crawl aborted — upstream outage: #{ids.size} consecutive docID(s) failed " \
                          "(#{ids.join(', ')}); nothing ledgered for the run, the next sync resumes here"
      end

      # One GET → a PacedCrawl::Outcome. A held transcript is never
      # overwritten.
      def fetch_transcript!(workdir, id)
        response, = Nabu::RedirectFollow.get(
          format(TRANSCRIPT_URL, id), http: @http, error: Nabu::FetchError,
                                      accept: [200, 429, *DENIED_STATUSES, *SERVER_ERRORS],
                                      headers: { "User-Agent" => Nabu::WikiFetch::USER_AGENT }
        )
        return halt(response) if response.status == 429
        return outcome(:denied, response) if DENIED_STATUSES.include?(response.status)
        return outcome(:unserved, response) if SERVER_ERRORS.include?(response.status)

        body = response.body.to_s.dup.force_encoding(Encoding::UTF_8)
        status, ledger_class = self.class.transcript_verdict(body)
        store!(transcript_path(workdir, id), body) if status == :ok
        outcome(status, response, ledger_class: ledger_class)
      rescue Nabu::FetchError => e
        Nabu::PacedCrawl.timeout_outcome(e)
      end

      def halt(response)
        Nabu::PacedCrawl::Outcome.halt(reason: "HTTP 429 (rate-limited) — the next sync resumes",
                                       evidence: { http_status: 429,
                                                   body_head: Nabu::PacedCrawl.body_head(response.body) })
      end

      def outcome(status, response, ledger_class: nil)
        Nabu::PacedCrawl::Outcome.from_body(status, http_status: response.status, body: response.body,
                                                    ledger_class: ledger_class)
      end

      def store!(target, body)
        return if File.file?(target)

        write_atomic!(target, body)
      end

      def write_atomic!(target, body)
        FileUtils.mkdir_p(File.dirname(target))
        File.binwrite("#{target}.tmp", body)
        File.rename("#{target}.tmp", target)
      end

      def transcript_path(workdir, id) = File.join(workdir, TRANSCRIPTS_DIRNAME, "#{id}.xml")

      def held_ids(workdir)
        Dir.glob(File.join(workdir, TRANSCRIPTS_DIRNAME, "*.xml")).map { |path| File.basename(path, ".xml") }.sort
      end

      def crawl_sha(workdir, held, ledger)
        liste = File.join(workdir, LISTE_FILE)
        census = File.file?(liste) ? Digest::SHA256.file(liste).hexdigest : ""
        classes = LEDGER_CLASSES.map { |key| ledger.fetch(key, []).sort }
        Digest::SHA256.hexdigest(JSON.generate([census, held, *classes]))
      end

      # -- discovery ---------------------------------------------------------

      def scan(workdir)
        refs = []
        skipped = []
        unrecognized = []
        held = census(workdir)
        paths = Dir.glob(File.join(workdir, TRANSCRIPTS_DIRNAME, "*")).select { |path| File.file?(path) }
        paths.sort_by { |path| [held[:order].fetch(File.basename(path, ".xml"), held[:order].size), path] }
             .each do |path|
          name = File.basename(path)
          id = name.delete_suffix(".xml")
          record = held[:by_id][id]
          rel = "#{TRANSCRIPTS_DIRNAME}/#{name}"
          if !name.end_with?(".xml") || !id.match?(DOC_ID)
            unrecognized << "#{rel}: not a <docID>.xml transcript"
          elsif record.nil?
            unrecognized << "#{rel}: docID #{id} is not in the held Liste"
          elsif !record.in_scope?
            skipped << "#{rel}: docID #{id} (#{record.siglum}) is a #{rule_words(record.rule)} — skipped by rule"
          elsif error_answer?(path)
            skipped << "#{rel}: an upstream error answer (no published transcription), not a TEI — skipped by rule"
          elsif (language = header_language(path)) && !DIALECTS.key?(language)
            skipped << "#{rel}: docID #{id} (#{record.siglum}) is in language #{language}, not a Coptic dialect " \
                       "— skipped by rule"
          else
            refs << ref_for(path, record)
          end
        end
        { refs: disambiguate(refs), skipped: skipped, unrecognized: unrecognized + stray_files(workdir) }
      end

      def rule_words(rule)
        { "base-text" => "room base text (an editorial reading text, not a manuscript)",
          "working-record" => "room working record", "no-siglum" => "record with no siglum" }.fetch(rule)
      end

      def ref_for(path, record)
        slug = self.class.siglum_slug(record.siglum, record.doc_id)
        Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{slug}",
                              path: File.expand_path(path),
                              metadata: { "doc_id" => record.doc_id, "siglum" => record.siglum })
      end

      def disambiguate(refs)
        colliding = refs.group_by(&:id).select { |_, group| group.size > 1 }.keys
        refs.map do |ref|
          next ref unless colliding.include?(ref.id)

          ref.with(id: "#{ref.id}-d#{ref.metadata.fetch('doc_id')}")
        end
      end

      def error_answer?(path)
        File.size(path) < ERROR_ANSWER_MAX_BYTES &&
          SourceRead.utf8_file(path, label: "coptot transcript").match?(ERROR_ANSWER)
      rescue ParseError
        false
      end

      # The header's langUsage ident, read from the file's head (the header
      # precedes the body; 16 KB covers every fixture header twice over).
      def header_language(path)
        head = SourceRead.binary_file(path) { |io| io.read(16_384) }.to_s.force_encoding(Encoding::UTF_8).scrub("")
        head[HEADER_LANGUAGE, 1]
      end

      def stray_files(workdir)
        Dir.glob(File.join(workdir, "**", "*"))
           .select { |path| File.file?(path) }
           .reject { |path| path.include?("/#{ATTIC_DIRNAME}/") || File.basename(path).start_with?(".") }
           .reject { |path| path.start_with?(File.join(workdir, TRANSCRIPTS_DIRNAME, "")) }
           .map { |path| path.delete_prefix("#{workdir}/") }
           .reject { |rel| [LISTE_FILE, "README.md", "manifest.yml"].include?(rel) }
           .map { |rel| "#{rel}: non-corpus file" }
      end

      # -- parse internals ---------------------------------------------------

      def read_transcript(path)
        SourceRead.utf8_file(path, label: "coptot transcript")
      rescue Errno::ENOENT => e
        raise ParseError, "#{path}: unreadable transcript: #{e.message}"
      end

      # Every msIdentifier the header lists (a manuscript scattered over two
      # libraries carries one sourceDesc each) — the present holdings.
      def holdings_of(xml)
        header = xml[%r{<teiHeader\b.*?</teiHeader>}m] or return []
        doc = Nokogiri::XML(header)
        doc.remove_namespaces!
        doc.xpath("//msIdentifier").filter_map do |ident|
          fields = %w[country settlement repository idno].to_h do |field|
            [field, clean(ident.at_xpath(field)&.text)]
          end.compact
          fields.empty? ? nil : fields
        end
      end

      def clean(value)
        text = value.to_s.gsub(/[[:space:]]+/, " ").strip
        text.empty? ? nil : Normalize.nfc(text)
      end

      def title_for(siglum, holdings)
        first = holdings.first || {}
        holding = first.values_at("settlement", "repository", "idno").compact.join(", ")
        Normalize.nfc(holding.empty? ? siglum : "#{siglum} (#{holding})")
      end

      # The availability paragraph naming the transcribers and revisors.
      def credits_of(xml)
        line = xml[/Transcribers:[^\]<]*/] or return nil
        clean(line)
      end

      def metadata_for(doc_id, siglum, record, result, xml, holdings)
        header = result.header
        dialect = DIALECTS[header.language.to_s]
        date = record && self.class.date_for(record.orig)
        {
          "siglum" => siglum, "doc_id" => doc_id, "dialect" => dialect, "language_ident" => header.language,
          "liste_date" => record && !record.orig.empty? ? Normalize.nfc(record.orig) : nil,
          "date" => date, "date_uncertain" => date && record.orig.include?("?") ? true : nil,
          "holdings" => holdings.empty? ? nil : holdings,
          "hands" => header.hands.empty? ? nil : header.hands,
          "books" => books(result), "verses" => result.verses.count(&:key),
          "page_passages" => result.page_passages.zero? ? nil : result.page_passages,
          "verses_letterless" => result.letterless.zero? ? nil : result.letterless,
          "credits" => credits_of(xml), "copyright" => header.copyright,
          "license_statement" => header.license_statement, "license_url" => header.license_url,
          "permalink" => format(WORKSPACE_URL, doc_id),
          "facets" => dialect ? { "dialect" => { "values" => [dialect] } } : nil
        }.compact
      end

      def books(result)
        list = result.verses.filter_map { |verse| verse.key && CoptotTeiParser::ALL_BOOKS.fetch(verse.key.first)[1] }
        list.uniq.then { |stems| stems.empty? ? nil : stems }
      end
    end
  end
end
