# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "uri"

require_relative "rhyddiaith_parser"
require_relative "../fetch/zip_fetch"
require_relative "../redirect_follow"
require_relative "../paced_crawl"
require_relative "source_read"

module Nabu
  module Adapters
    # Welsh Prose 1300–1425 (Rhyddiaith Gymraeg 1300–1425; Diana Luft,
    # Peter Wynn Thomas and D. Mark Smith, eds., School of Welsh, Cardiff
    # University, 2013): diplomatic transcriptions, keyed by hand from
    # microfilm and checked against the originals, of the Middle Welsh
    # prose manuscripts written between about 1275 and 1450 — law, the
    # chronicles, the tales and romances, religious and medical prose,
    # the bardic grammar. Parser family rhyddiaith-html.
    #
    # == Upstream (read 2026-12-25)
    #
    # https://www.rhyddiaithganoloesol.caerdydd.ac.uk/en/manuscripts.php
    # lists 57 manuscript links under Daniel Huws's date bands (the prose
    # above them says "The 54 manuscripts": three manuscripts are listed
    # in parts — Peniarth 8 i/ii, Cotton Cleopatra B V i/ii/iii). Each
    # manuscript has a home page (title, "contains N words in M pages",
    # its texts with genre), a rendered TEI header, and one transcription
    # page per manuscript page (ms-page.php?ms=<id>&page=<label>). The
    # census of the 57 home pages (2026-12-25) counts 2,802,992 words on
    # 10,881 pages (Jesus119's 62,794 words on 286 pages among them). robots.txt names AI agents only and asks
    # "Crawl-delay: 10" of every agent; the fetch keeps it. There is no
    # bulk download (the project page's one sample XML link answers 404).
    #
    # == Grains + reconciliation
    #
    # Taken: the manuscript (document = manuscript,
    # urn:nabu:rhyddiaith:<id>), its pages fetched one by one; passage =
    # one manuscript line, folio, column and line kept. Its URN follows
    # how the site cites a line ("p79v:452:1" — page, column, line):
    #
    #   …:<id>:<page>:<line>           one column on the page (…:Pen16i:5r:3)
    #   …:<id>:<page><letter>:<line>   two columns counted on each page, the
    #                                  column as its letter (…:Pen20:12a:3)
    #   …:<id>:<page>:<col>:<line>     columns numbered through the whole
    #                                  book, as these manuscripts are cited
    #                                  (the Red Book of Hergest by column):
    #                                  the manuscript's own column number
    #                                  (…:Pen4:79v:452:1, Culhwch ac Olwen)
    #
    # Which of the last two is read off the manuscript: a column number
    # above PAGE_COLUMNS anywhere in it means running columns, and then
    # every columned page of it takes the running form. Census of the held
    # pages (2026-12-26): no page carries more than two columns; eight
    # manuscripts run their columns — Jesus111 (to 1142), Pen4 (488), Pen5
    # (372), Pen7 (241), Pen19 (676), NLW20143 (452), Phil8680 (191) and
    # Crd3242 (columns 1–10 on pages 2–6 only); Pen20, Pen21, Pen35, Pen37
    # and CCleoBv.iii count 1 and 2 on each page. A running column number
    # can recur on two pages (Jesus111 heads 1,099 columns with 1,071
    # numbers): the page stays in the URN, which keeps it unique.
    # Upstream sometimes repeats a line id on one page (75 times on 52 of
    # the 10,707 pages, in 24 manuscripts — a fortieth line tagged "l30",
    # an eighth "l7"): the number stays upstream's, and each further
    # occurrence of the id on the page carries it after a dot
    # (…:Pen4:46r:181:30.2, annotation line_repeat 2) — never renumbered
    # by position. The
    # manuscript is the site's own grain: texts begin and
    # end inside pages (a text is "p69v :17" — page and line), so the
    # text grain is carried as the line's text_starts annotation and the
    # document's texts list. Rejected: texts.php (the same texts indexed
    # across manuscripts), search.php and wordlist.php (derived), the
    # Welsh-language twin pages under /cy/ (the same transcriptions), the
    # dead sample XML. Held as census/metadata, never documents: the index
    # and the project page (map/), each manuscript's home and TEI header.
    # Skipped by rule: Jesus119 (Oxford, Jesus College MS 119), held as
    # the source llyfr-ancr from this very transcription (TWINS). Count:
    # 57 listed = 56 crawled + 1 twin.
    #
    # == Licence (read 2026-12-25, en/project.php#copyright)
    #
    # "All material on this website is protected by copyright and other
    # intellectual property rights. Duplication of all or any part of the
    # website or data is not permitted except that data may be duplicated
    # for non-commercial research and educational purposes in print form.
    # Permission must be obtained for any other use." Held for private
    # research (owner ruling 2026-12-24) → research_private.
    #
    # == fetch: the paced-crawl rail (architecture §19)
    #
    # Each sync GETs the index and the project page into map/, then runs
    # the one "pages" lane. Its universe, manuscript by manuscript in
    # index order: "home:<id>", "tei:<id>", then "page:<id>" (the bare
    # transcription link, which serves the first page) until a page is
    # held, after which the held page's select names every page as
    # "page:<id>:<label>". The universe grows as first pages land, so a
    # sync re-slices with the budget left (the korpus16 shape). DELAY is
    # the robots crawl delay, between every two requests. A full read is
    # 2 + 56 × 2 (home, TEI header) + 10,595 pages (the bare link lands
    # as its page) = 10,709 requests ≈ 29.7 hours at 10 s; SLICE is one
    # hour of it.
    #
    # == Axes
    #
    # date — the Huws band the index files the manuscript under (the
    # copy's date, no class). places — unplaced (custody — the TEI
    # header's settlement and repository — rides metadata, never a place
    # of writing). kind — the site's genre labels on the texts, folded in
    # config/kind_map.yml. lect wlm.
    class Rhyddiaith < Nabu::Adapter
      SLUG = "rhyddiaith"
      HOST = "https://www.rhyddiaithganoloesol.caerdydd.ac.uk"
      BASE_URL = "#{HOST}/en".freeze
      INDEX_URL = "#{BASE_URL}/manuscripts.php".freeze
      PROJECT_URL = "#{BASE_URL}/project.php".freeze
      HOME_URL = "#{BASE_URL}/ms-home.php?ms=%s".freeze
      TEI_URL = "#{BASE_URL}/tei-header.php?ms=%s".freeze
      FIRST_PAGE_URL = "#{BASE_URL}/ms-page.php?ms=%s".freeze
      PAGE_URL = "#{BASE_URL}/ms-page.php?ms=%<ms>s&page=%<page>s".freeze
      MAP_DIRNAME = "map"
      INDEX_FILE = "manuscripts.html"
      PROJECT_FILE = "project.html"
      MSS_DIRNAME = "manuscripts"
      HOME_FILE = "home.html"
      TEI_FILE = "tei-header.html"
      PAGES_DIRNAME = "pages"
      LEDGER_FILE = ".rhyddiaith-crawl.json"
      URN_PREFIX = "urn:nabu:rhyddiaith:"
      LANGUAGE = "wlm"
      # const: the most columns one page carries (census of the 10,707 held
      # pages, 2026-12-26: two). A manuscript with a column number above it
      # numbers its columns through the book.
      PAGE_COLUMNS = 2
      COLUMN_LETTERS = %w[a b].freeze
      # Value errors raised while a manuscript is built: its ParseError.
      VALUE_ERRORS = [ArgumentError, RangeError, TypeError, IndexError].freeze
      NO_HOME = RhyddiaithParser::Home.new(title: nil, words: nil, pages: nil, texts: []).freeze
      TEXT_NATURE = "diplomatic transcription keyed by hand"
      # Manuscripts held from another edition of this same transcription:
      # skipped by rule, never crawled. Compared 2026-12-25 on page 5r: the
      # same readings word for word; llyfr-ancr carries the Marburg
      # re-encoding (ỽ normalized to w, word division re-cut, sentence units
      # with part-of-speech tags, no folio or line).
      TWINS = { "Jesus119" => "llyfr-ancr" }.freeze
      # Rejected grains the crawl never fetches; a specimen held under map/
      # (the fixture pins one) is skipped by rule, named.
      REJECTED_MAP_FILES = {
        "texts.html" => "texts.php, the genre index of texts across manuscripts (each links back to a " \
                        "manuscript page and line), not a transcription"
      }.freeze

      # const: the robots.txt Crawl-delay (10 s for every agent). Never lower.
      DELAY = 10.0
      # Requests per sync: one hour at DELAY. The whole read is 10,709.
      SLICE = 360
      TIMEOUT_BACKOFF = 30.0
      OUTAGE_RUN = 3
      DENIED_STATUSES = [403, 404, 410].freeze
      RATE_LIMITED = 429
      TIMEOUT_PATTERN = /transport error for .*(timeout|timed out|execution expired)/i
      PAGE_CRAWL = Nabu::PacedCrawl::Spec.new(
        name: "pages", ledger_file: LEDGER_FILE,
        classes: { denied: "denied", empty: "not-reading", timeout: "timeout-stuck" },
        delay: DELAY, slice: SLICE, timeout_backoff: TIMEOUT_BACKOFF,
        outage_statuses: [:timeout], outage_run: OUTAGE_RUN,
        schedule: Nabu::PacedCrawl::Schedule.new(cadence: :per_phase, slices_per_phase: 3, stop_after_zero_slices: 3)
      )
      LEDGER_CLASSES = PAGE_CRAWL.class_names.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Welsh Prose 1300–1425 (Rhyddiaith Gymraeg 1300–1425) — diplomatic transcriptions of the " \
              "Middle Welsh prose manuscripts",
        license: "All rights reserved; held for private research (class research_private). Project page, " \
                 "verbatim (read 2026-12-25): \"Duplication of all or any part of the website or data is not " \
                 "permitted except that data may be duplicated for non-commercial research and educational " \
                 "purposes in print form. Permission must be obtained for any other use.\"",
        license_class: "research_private",
        upstream_url: INDEX_URL,
        parser_family: "rhyddiaith-html",
        credit: "Luft, Diana, Peter Wynn Thomas and D. Mark Smith, eds. 2013. Rhyddiaith Gymraeg 1300-1425. " \
                "http://www.rhyddiaithganoloesol.caerdydd.ac.uk (School of Welsh, Cardiff University)"
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(label: "Welsh Prose 1300–1425 manuscript index", zip_url: INDEX_URL,
                                            metadata_url: nil, state_subdir: "", liveness_only: true)]
      end

      # A page label as a file name (labels are folios "5r" or page
      # numbers "15"; anything else is percent-escaped).
      def self.page_file(label) = "#{label.gsub(/[^0-9A-Za-z._-]/) { |char| format('%%%02X', char.ord) }}.html"

      # +manuscripts+ narrows the crawl to the named ids (the tests' seam).
      def initialize(delay: DELAY, slice: SLICE, http: Nabu::ZipFetch.default_http,
                     timeout_backoff: TIMEOUT_BACKOFF, manuscripts: nil, sleeper: ->(seconds) { sleep(seconds) })
        super()
        @delay = delay
        @slice = slice
        @http = http
        @timeout_backoff = timeout_backoff
        @only = manuscripts&.map(&:to_s)
        @sleeper = sleeper
      end

      # -- fetch -------------------------------------------------------------

      # +force+ is part of the fetch interface; nothing here ever deletes.
      def fetch(workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
        FileUtils.mkdir_p(workdir)
        listed = refresh_map!(workdir)
        progress&.call("Welsh Prose 1300–1425 index: #{listed.size} manuscript(s)\n")
        reports = crawl_slices!(workdir, progress)
        notes = [census_note(workdir, listed), *reports.last.lines]
        notes.each { |line| progress&.call("#{line}\n") }
        abort_outage!(reports.last) if reports.last.outage_aborted?
        Nabu::FetchReport.new(sha: crawl_sha(workdir), fetched_at: Time.now, notes: notes.join("; "))
      end

      def paced_crawls(workdir, progress: nil)
        { PAGE_CRAWL.name => page_crawl(workdir, progress: progress) }
      end

      # The crawl-list hook (PacedCrawl.seeds_census?): the crawl's list is
      # every page of every manuscript, and a manuscript's page labels are
      # only in a transcription page's select. So a crawl start reads the
      # index (when none is held) and then, DELAY apart, the bare first
      # page of every crawled manuscript that has none held — 56 GETs on a
      # fresh tree, about ten minutes — after which the universe names
      # every page and the read is priced from it (pages × DELAY). A tree
      # already seeded is left to the crawl (nil).
      def ensure_crawl_census!(workdir, progress: nil)
        FileUtils.mkdir_p(workdir)
        notes = []
        notes << "index: #{refresh_map!(workdir).size} manuscript(s)" unless File.file?(index_path(workdir))
        unseeded = crawl_set(workdir).select { |manuscript| held_pages(workdir, manuscript.id).empty? }
        unless unseeded.empty?
          seeded = 0
          unseeded.each_with_index do |manuscript, index|
            pause unless index.zero?
            outcome = fetch_one!(workdir, "page:#{manuscript.id}")
            break if outcome.halt? # a 429: the crawl's bare ids pick the rest up

            seeded += 1 if outcome.ok?
          end
          notes << "page lists: #{seeded}/#{unseeded.size} manuscript(s) seeded"
        end
        return nil if notes.empty?

        note = notes.join("; ")
        progress&.call("#{note}\n")
        note
      end

      def page_crawl(workdir, progress: nil, slice: @slice)
        Nabu::PacedCrawl::Engine.new(
          spec: PAGE_CRAWL.with(delay: @delay, slice: slice, timeout_backoff: @timeout_backoff),
          dir: workdir, progress: progress,
          universe: -> { universe(workdir) },
          held: ->(id) { held?(workdir, id) },
          fetch_one: ->(id) { fetch_one!(workdir, id) }
        )
      end

      # -- discover ----------------------------------------------------------

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        ledgered = ledgered_ids(workdir)
        listed(workdir).each do |manuscript|
          next if TWINS.key?(manuscript.id) || !complete?(workdir, manuscript.id, ledgered)

          block.call(ref_for(workdir, manuscript.id))
        end
      end

      def discovery_skips(workdir)
        ledgered = ledgered_ids(workdir)
        ids = listed(workdir).map(&:id)
        notes = ids.filter_map do |id|
          next "twin: #{id} is held as the source #{TWINS[id]} (the same transcription)" if TWINS.key?(id)

          "partial: #{id} — its crawl is not complete yet" if Dir.exist?(ms_dir(workdir, id)) &&
                                                              !complete?(workdir, id, ledgered)
        end
        REJECTED_MAP_FILES.each do |file, why|
          notes << "rejected grain: #{MAP_DIRNAME}/#{file} — #{why}" if File.file?(File.join(workdir, MAP_DIRNAME,
                                                                                             file))
        end
        held_dirs = Dir.exist?(File.join(workdir, MSS_DIRNAME)) ? Dir.children(File.join(workdir, MSS_DIRNAME)) : []
        strays = (held_dirs - ids).sort
        Nabu::Adapter::DiscoverySkips.new(
          skipped_by_rule: notes.size, unrecognized: strays.size,
          notes: notes + strays.map { |id| "manuscript directory not in the index: #{MSS_DIRNAME}/#{id}" }
        )
      end

      # -- parse -------------------------------------------------------------

      def parse(document_ref)
        id = document_ref.metadata.fetch("manuscript")
        workdir = File.dirname(document_ref.path, 3)
        manuscript = listed(workdir).find { |listed| listed.id == id } or
          raise ParseError, "#{SLUG}: #{id} is not in the held index"
        # A load's ref always has its home page (discover); a wider sample's
        # may not yet, and builds its pages all the same.
        home = File.file?(document_ref.path) ? RhyddiaithParser.home(read(document_ref.path)) : NO_HOME
        tei = File.file?(tei_path(workdir, id)) ? RhyddiaithParser.tei_header(read(tei_path(workdir, id))) : {}
        labels = page_labels(workdir, id)
        pages = labels.filter_map do |label|
          path = page_path(workdir, id, label)
          File.file?(path) ? RhyddiaithParser.page(read(path)) : nil
        end
        untranscribed = pages.select { |page| page.lines.none? { |line| !line.text.empty? } }
                             .to_h { |page| [page.label, page.note || "no line"] }
        meta = metadata(manuscript, home, tei)
               .merge("pages_held" => pages.size, "untranscribed_pages" => (untranscribed.empty? ? nil : untranscribed))
               .compact
        document = Nabu::Document.new(urn: document_ref.id, language: LANGUAGE, title: home.title || manuscript.label,
                                      canonical_path: document_ref.path, metadata: meta)
        lines = pages.flat_map(&:lines)
        running = self.class.running_columns?(lines)
        seen = Hash.new(0)
        lines.each do |line|
          occurrence = seen[[line.page, line.column, line.number]] += 1
          document << passage(document, line, running: running, occurrence: occurrence) unless line.text.empty?
        end
        raise ParseError, "#{document_ref.path}: no page carries a transcribed line" if document.empty?

        document
      rescue Nabu::ValidationError => e
        raise ParseError, "#{document_ref.path}: #{e.message}"
      rescue *VALUE_ERRORS => e
        # A value the page carries that this code cannot build into a
        # passage is this manuscript's failure (quarantined by the loader),
        # never the end of the load; the class is named for the fix.
        raise ParseError, "#{document_ref.path}: #{e.class}: #{e.message}"
      end

      # Whether the manuscript numbers its columns through the whole book
      # (any column above PAGE_COLUMNS) rather than on each page.
      def self.running_columns?(lines) = lines.any? { |line| line.column > PAGE_COLUMNS }

      # The wider sample's hook (PacedCrawl::Sample): the manuscripts that
      # +fresh+ files (the pages a sample just stored) belong to, as refs
      # the load would build — complete or not, so a sample builds their
      # passages before the read, never only their lines.
      def sample_refs(workdir, fresh)
        root = File.expand_path(File.join(workdir, MSS_DIRNAME))
        ids = fresh.filter_map { |path| File.expand_path(path).delete_prefix("#{root}/")[%r{\A([^/]+)/}, 1] }.uniq
        listed(workdir).select { |manuscript| ids.include?(manuscript.id) && !TWINS.key?(manuscript.id) }
                       .map { |manuscript| ref_for(workdir, manuscript.id) }
      end

      private

      def ref_for(workdir, id)
        Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{id}", path: File.expand_path(home_path(workdir, id)),
                              metadata: { "manuscript" => id })
      end

      # A line's place: the page alone in a one-column manuscript (5r:3);
      # the page and the column's letter where columns count on each page
      # (5ra:3); the page and the manuscript's own column number where
      # columns run through the book, as the site cites it ("p79v:452:1"
      # → 79v:452:1).
      # A line id the page repeats (+occurrence+ above 1) keeps upstream's
      # number with its occurrence after a dot (…:12v:20.2).
      def passage(document, line, running:, occurrence: 1)
        place = if line.column.zero? then line.page
                elsif running then "#{line.page}:#{line.column}"
                else "#{line.page}#{COLUMN_LETTERS.fetch(line.column - 1)}"
                end
        repeat = occurrence > 1 ? occurrence : nil
        annotations = { "page" => line.page, "column" => (line.column.zero? ? nil : line.column),
                        "line" => line.number, "line_repeat" => repeat,
                        "text_starts" => (line.starts.empty? ? nil : line.starts),
                        "sic" => (line.sic.empty? ? nil : line.sic) }.compact
        number = repeat ? "#{line.number}.#{repeat}" : line.number.to_s
        Nabu::Passage.new(urn: "#{document.urn}:#{place}:#{number}", language: LANGUAGE,
                          text: line.text, sequence: document.size, annotations: annotations)
      end

      def metadata(manuscript, home, tei)
        years = RhyddiaithParser.band_years(manuscript.band)
        genres = home.texts.filter_map(&:genre).uniq
        {
          "manuscript" => manuscript.id, "shelfmark" => manuscript.label, "huws_band" => manuscript.band,
          "date" => years && { "not_before" => years[0], "not_after" => years[1], "raw" => manuscript.band },
          "words" => home.words, "pages" => home.pages,
          "texts" => home.texts.map do |text|
            { "title" => text.title, "genre" => text.genre,
              "start" => text.page && "#{text.page}:#{text.line}" }.compact
          end,
          "genre" => genres.empty? ? nil : genres.join("; "),
          "permalink" => format(HOME_URL, manuscript.id), "text_nature" => TEXT_NATURE
        }.merge(tei).compact
      end

      # -- fetch internals ---------------------------------------------------

      def refresh_map!(workdir)
        body = get_page(INDEX_URL)
        manuscripts = RhyddiaithParser.manuscripts(body)
        raise FetchError, "#{SLUG}: the index lists no manuscript — upstream shape changed" if manuscripts.empty?

        store!(index_path(workdir), body, replace: true)
        pause
        store!(File.join(workdir, MAP_DIRNAME, PROJECT_FILE), get_page(PROJECT_URL), replace: true)
        pause
        manuscripts
      end

      def get_page(url)
        response, = Nabu::RedirectFollow.get(url, http: @http, error: Nabu::FetchError, headers: request_headers)
        response.body.to_s
      end

      def pause = @delay.positive? && @sleeper.call(@delay)

      def crawl_slices!(workdir, progress)
        budget = @slice
        reports = []
        loop do
          report = page_crawl(workdir, progress: progress, slice: budget).slice!
          reports << report
          budget -= report.attempted
          break if report.halted? || report.outage_aborted? || budget <= 0 || report.attempted.zero? ||
                   report.remaining[:after].zero?
        end
        reports
      end

      def crawl_set(workdir)
        listed(workdir).reject { |manuscript| TWINS.key?(manuscript.id) }
                       .select { |manuscript| @only.nil? || @only.include?(manuscript.id) }
      end

      def universe(workdir)
        crawl_set(workdir).flat_map do |manuscript|
          id = manuscript.id
          labels = page_labels(workdir, id)
          pages = labels.empty? ? ["page:#{id}"] : labels.map { |label| "page:#{id}:#{label}" }
          ["home:#{id}", "tei:#{id}", *pages]
        end
      end

      def split(id)
        kind, manuscript, label = id.split(":", 3)
        [kind, manuscript, label]
      end

      def held?(workdir, id)
        kind, manuscript, label = split(id)
        case kind
        when "home" then File.file?(home_path(workdir, manuscript))
        when "tei" then File.file?(tei_path(workdir, manuscript))
        else label ? File.file?(page_path(workdir, manuscript, label)) : !held_pages(workdir, manuscript).empty?
        end
      end

      # One GET → an Outcome: :ok (stored), :empty (a 200 of the wrong
      # shape), :denied (403/404/410), :timeout; a 429 is the clean stop.
      def fetch_one!(workdir, id)
        kind, manuscript, label = split(id)
        url = case kind
              when "home" then format(HOME_URL, manuscript)
              when "tei" then format(TEI_URL, manuscript)
              else if label
                     format(PAGE_URL, ms: manuscript, page: URI.encode_www_form_component(label))
                   else
                     format(FIRST_PAGE_URL, manuscript)
                   end
              end
        response, = Nabu::RedirectFollow.get(url, http: @http, error: Nabu::FetchError, headers: request_headers,
                                                  accept: [200, *DENIED_STATUSES, RATE_LIMITED])
        return rate_limited(response) if response.status == RATE_LIMITED
        return outcome(:denied, response) if DENIED_STATUSES.include?(response.status)

        body = response.body.to_s
        target = target_for(workdir, kind, manuscript, label, body)
        return outcome(:empty, response) if target.nil?

        store!(target, body)
        outcome(:ok, response)
      rescue Nabu::FetchError => e
        raise unless e.message.match?(TIMEOUT_PATTERN)

        Nabu::PacedCrawl::Outcome.new(status: :timeout, evidence: { body_head: Nabu::PacedCrawl.body_head(e.message) })
      end

      # Where a body of the expected shape lands, or nil (the wrong shape).
      def target_for(workdir, kind, manuscript, label, body)
        case kind
        when "home" then body.include?("ms-page.php?ms=") ? home_path(workdir, manuscript) : nil
        when "tei" then body.include?('class="teiHeader"') ? tei_path(workdir, manuscript) : nil
        else
          return nil unless RhyddiaithParser.reading_page?(body)

          served = RhyddiaithParser.page(body).label
          return nil if served.empty? || (label && served != label)

          page_path(workdir, manuscript, served)
        end
      end

      def rate_limited(response)
        Nabu::PacedCrawl::Outcome.halt(reason: "HTTP 429 (rate limited)",
                                       evidence: { http_status: response.status,
                                                   retry_after: response.headers["retry-after"] }.compact)
      end

      def outcome(status, response)
        Nabu::PacedCrawl::Outcome.from_body(status, http_status: response.status, body: response.body)
      end

      def abort_outage!(report)
        ids = report.outage[:ids]
        raise FetchError, "#{SLUG} crawl aborted — upstream outage: #{ids.size} consecutive request(s) " \
                          "failed (#{ids.join(', ')}); the next sync resumes here"
      end

      def census_note(workdir, listed)
        crawled = crawl_set(workdir)
        complete = crawled.count { |manuscript| complete?(workdir, manuscript.id, ledgered_ids(workdir)) }
        twins = listed.count { |manuscript| TWINS.key?(manuscript.id) }
        "index lists #{listed.size} manuscript(s): #{crawled.size} crawled, #{twins} twin(s) skipped by rule; " \
          "#{complete}/#{crawled.size} complete"
      end

      def request_headers = { "User-Agent" => Nabu::WikiFetch::USER_AGENT }

      def store!(target, body, replace: false)
        return if !replace && File.file?(target)

        FileUtils.mkdir_p(File.dirname(target))
        File.binwrite("#{target}.tmp", body)
        File.rename("#{target}.tmp", target)
      end

      # -- the held tree -----------------------------------------------------

      def listed(workdir)
        path = index_path(workdir)
        File.file?(path) ? RhyddiaithParser.manuscripts(read(path)) : []
      end

      # The manuscript's page labels from the select of a held page (the
      # first held, by file name), in upstream order; [] while none is held.
      def page_labels(workdir, id)
        first = held_pages(workdir, id).min
        first ? RhyddiaithParser.page(read(first)).page_list : []
      end

      def held_pages(workdir, id) = Dir.glob(File.join(ms_dir(workdir, id), PAGES_DIRNAME, "*.html"))

      def complete?(workdir, id, ledgered)
        settled = ->(key) { held?(workdir, key) || ledgered.include?(key) }
        labels = page_labels(workdir, id)
        File.file?(home_path(workdir, id)) && settled.call("tei:#{id}") && !labels.empty? &&
          labels.all? { |label| settled.call("page:#{id}:#{label}") }
      end

      def ledgered_ids(workdir)
        path = File.join(workdir, LEDGER_FILE)
        return Set.new unless File.file?(path)

        raw = JSON.parse(read(path))
        LEDGER_CLASSES.flat_map { |key| Array(raw[key]) }.to_set
      end

      def crawl_sha(workdir)
        files = Dir.glob(File.join(workdir, MSS_DIRNAME, "**", "*.html")).map do |path|
          path.delete_prefix(workdir)
        end.sort
        index = File.file?(index_path(workdir)) ? Digest::SHA256.file(index_path(workdir)).hexdigest : ""
        Digest::SHA256.hexdigest(JSON.generate([index, files, ledgered_ids(workdir).to_a.sort]))
      end

      def read(path) = SourceRead.utf8_file(path, label: SLUG)
      def index_path(workdir) = File.join(workdir, MAP_DIRNAME, INDEX_FILE)
      def ms_dir(workdir, id) = File.join(workdir, MSS_DIRNAME, id)
      def home_path(workdir, id) = File.join(ms_dir(workdir, id), HOME_FILE)
      def tei_path(workdir, id) = File.join(ms_dir(workdir, id), TEI_FILE)
      def page_path(workdir, id, label) = File.join(ms_dir(workdir, id), PAGES_DIRNAME, self.class.page_file(label))
    end
  end
end
