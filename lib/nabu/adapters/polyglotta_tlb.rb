# frozen_string_literal: true

require "cgi"
require "digest"
require "fileutils"
require "json"

require_relative "polyglotta_fulltext_parser"
require_relative "../fetch/zip_fetch"
require_relative "../redirect_follow"
require_relative "../paced_crawl"
require_relative "source_read"

module Nabu
  module Adapters
    # The Thesaurus Literaturae Buddhicae (TLB) of the Bibliotheca
    # Polyglotta (University of Oslo, ed. Jens Braarvig): Buddhist texts
    # written in Indic languages and translated into Chinese and Tibetan
    # (and, for a few, Uyghur), shown sentence by sentence in their versions
    # — sūtras (the Prajñāpāramitā texts, the Ratnakūṭa, the Avataṃsaka …),
    # the Mūlasarvāstivāda Vinaya, the śāstras of Nāgārjuna, Asaṅga and
    # Vasubandhu, stotras, the Schøyen fragments — with Braarvig's critical
    # Tibetan editions of the Akṣayamatinirdeśa and the Mañjuśrīvikrīḍita.
    # Parser family polyglotta-fulltext-html.
    #
    # == Upstream (read 2026-12-25)
    #
    # https://polyglotta.uio.no/index.php?page=library&bid=2 lists the TLB's
    # texts: 96 distinct page=volume&vid=<n> links. Each text serves a
    # volume page (introduction, bibliography, contents tree), a sentence
    # view (page=record, ONE aligned sentence per request) and a full-text
    # view (page=fulltext&vid=<n>&view=fulltext) holding the whole text,
    # every version a column (PolyglottaFulltextParser). robots.txt answers
    # 404 (no rules); no crawl delay is stated, so 5 s.
    #
    # == Grains + reconciliation
    #
    # Taken: the full-text page, one per text (texts/<vid>.html), the
    # library page as the census (map/library.html). Not taken: the volume
    # page (editorial prose), the sentence view (the same records, one
    # request each). Document = one VERSION (a column) of a text:
    # urn:nabu:polyglotta-tlb:v<vid>-<lang><k>, <lang> the language's
    # three-letter code and <k> its order among the text's versions in that
    # language; passage = one sentence, urn tail the sentence number the
    # versions share, so the versions of a text are siblings that align by
    # suffix. Skipped by rule: the Grammar of Buddhist Chinese (vid 975, a
    # modern reference grammar — never fetched), and per text the columns
    # that are not an ancient version — modern renderings (English, French
    # …; kept only where a text has nothing else), modern reconstructions
    # ("San rec"), editorial comments ("Comments"), a language class with no
    # mapping, a column with no sentence. The census reconciles 96 listed =
    # 95 crawled + 1 rejected; the documents number the kept columns.
    #
    # Most of these texts are held in other editions (the Taishō in cbeta,
    # the Kangyur and Tengyur in derge-kangyur/derge-tengyur, Sanskrit in
    # gretil/dsbc): this source is another edition with a hand-made
    # sentence alignment and is kept. A Chinese version's Taishō number
    # rides as "taisho" (the label gives the number, not the volume).
    #
    # == Licence (read 2026-12-25)
    #
    # The TLB library page, verbatim: "The copyrights for all the texts in
    # the Bibliotheca Polyglotta belong to Jens Braarvig and the Norwegian
    # Institute of Philology. Any fair use of the texts is allowed under
    # general Open Access conditions." → attribution (the house class for an
    # open-access statement without a named licence).
    #
    # == Axes mined
    #
    # Language from the column's class (Sanskrit → san-Latn, Tibetan →
    # xct-Latn, both romanized; Chinese → lzh; Uighur → oui; Pali →
    # pli-Latn). Date: a version label's translation date ("(649CE)",
    # "(402-412CE)", "286 A.D.", "(8-9th century)") as class composition;
    # an edition's year ("Vaidya (1961)") is not a date of the text. The
    # title's prefix: an author ("Nāgārjuna: …") or a collection ("MSV" the
    # Mūlasarvāstivādavinaya, "PP" Prajñāpāramitā, "RK" Ratnakūṭa, "BA"
    # Buddhāvataṃsaka, "Schøyen Collection"). The label verbatim, the
    # version id (tvid), the site's language class, the Taishō number.
    #
    # == fetch: the paced-crawl rail (architecture §19)
    #
    # One sync GETs the library page into map/library.html, then runs the
    # "texts" lane over the census vids in page order, one paced GET each
    # (pages of 30 KB to 7 MB). 1 + 95 = 96 requests at 5 s, one slice.
    # A text whose page answers 5xx is ledgered server-error (a skip by
    # rule in discovery_skips, its status named) and asked again by the
    # next sync; see #fetch_text!.
    class PolyglottaTlb < Nabu::Adapter
      SLUG = "polyglotta-tlb"
      HOST = "https://polyglotta.uio.no/"
      LIBRARY_URL = "#{HOST}index.php?page=library&bid=2".freeze
      TEXT_URL = "#{HOST}index.php?page=fulltext&vid=%s&view=fulltext".freeze
      MAP_DIRNAME = "map"
      LIBRARY_FILE = "library.html"
      TEXTS_DIRNAME = "texts"
      LEDGER_FILE = ".polyglotta-tlb-crawl.json"
      URN_PREFIX = "urn:nabu:polyglotta-tlb:"
      LIBRARY_LINK = %r{<div class='bverknavn'><a href='/index\.php\?page=volume&amp;vid=(\d+)'>([^<]*)</a>}
      # Listed texts that are not texts: never fetched, counted from the census.
      REJECTED = { "975" => "a modern reference grammar (Particle / Connotations / Examples), not a text" }.freeze
      # The site's language classes → the house tag of an ancient version.
      LANGUAGES = {
        "Sanskrit" => "san-Latn", "Tibetan" => "xct-Latn", "Chinese" => "lzh", "Uighur" => "oui",
        "Pali" => "pli-Latn", "Pāli" => "pli-Latn"
      }.freeze
      # Modern renderings, left out unless a text has nothing else.
      MODERN = {
        "English" => "eng", "French" => "fra", "German" => "deu", "Norwegian" => "nor",
        "Russian" => "rus", "Italian" => "ita", "Spanish" => "spa", "Japanese" => "jpn"
      }.freeze
      RECONSTRUCTION = /\A\s*San\s+rec\b|reconstruct/i
      COMMENTS = /\A\s*Comments?\b/i
      # Title prefixes naming a collection, not an author.
      COLLECTIONS = {
        "MSV" => "Mūlasarvāstivādavinaya", "PP" => "Prajñāpāramitā", "RK" => "Ratnakūṭa",
        "BA" => "Buddhāvataṃsaka", "Schøyen Collection" => "Schøyen Collection"
      }.freeze
      TAISHO = /\bT\.\s?(\d+[A-Za-z]?)/
      DATE_RANGE_CE = /\((?:ca\.?\s*)?(\d{3,4})\s*-\s*(\d{3,4})\s*CE\)/
      DATE_CE = /\((?:ca\.?\s*)?(\d{3,4})\s*CE\)/
      DATE_AD = /\b(\d{3,4})\s*A\.D\./
      CENTURIES = /\b(\d{1,2})(?:st|nd|rd|th)?-(\d{1,2})(?:st|nd|rd|th) century\b/
      # const: crawl politeness pause, not a corpus claim (no delay stated).
      DELAY = 5.0
      # The whole cone (95 texts) in one slice.
      SLICE = 100
      TIMEOUT_ATTEMPTS = 3
      TIMEOUT_BACKOFF = 10.0
      OUTAGE_RUN = 3
      STUCK = "timeout-stuck"
      SERVER_ERROR = "server-error"
      # More texts than this answering a server error in one read: the site
      # (or the fetcher) is at fault, not the texts — the read stops.
      MAX_UNSERVED = 5
      TEXT_CRAWL = Nabu::PacedCrawl::Spec.new(
        name: "texts", ledger_file: LEDGER_FILE,
        classes: { denied: "denied", empty: "empty", timeout: STUCK },
        subclasses: { timeout: [SERVER_ERROR] },
        delay: DELAY, slice: SLICE, timeout_attempts: TIMEOUT_ATTEMPTS, timeout_backoff: TIMEOUT_BACKOFF,
        outage_statuses: [:timeout], outage_run: OUTAGE_RUN,
        schedule: Nabu::PacedCrawl::Schedule.new(cadence: :per_phase, slices_per_phase: 1, stop_after_zero_slices: 3)
      )
      LEDGER_CLASSES = TEXT_CRAWL.class_names.freeze
      DENIED_STATUSES = [403, 404].freeze
      SERVER_ERRORS = (500..599).to_a.freeze
      TIMEOUT_PATTERN = /transport error for .*(timeout|timed out|execution expired)/i
      TEXT_BLOCK = "BolkContainer"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Thesaurus Literaturae Buddhicae — Bibliotheca Polyglotta (University of Oslo)",
        license: "Open access with credit (class attribution). The TLB library page, verbatim " \
                 "(polyglotta.uio.no, read 2026-12-25): \"The copyrights for all the texts in the Bibliotheca " \
                 "Polyglotta belong to Jens Braarvig and the Norwegian Institute of Philology. Any fair use of " \
                 "the texts is allowed under general Open Access conditions.\"",
        license_class: "attribution",
        upstream_url: LIBRARY_URL,
        parser_family: "polyglotta-fulltext-html",
        credit: "Thesaurus Literaturae Buddhicae, Bibliotheca Polyglotta, University of Oslo — Jens Braarvig " \
                "and the Norwegian Institute of Philology; each version names the edition it follows"
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(label: "TLB library page", zip_url: LIBRARY_URL,
                                            metadata_url: nil, state_subdir: "", liveness_only: true)]
      end

      # The library page's texts in page order: [{vid:, title:}], each vid once.
      def self.library_census(html)
        html.to_s.dup.force_encoding(Encoding::UTF_8).scan(LIBRARY_LINK).uniq(&:first).map do |vid, title|
          { vid: vid, title: Nabu::Normalize.nfc(CGI.unescapeHTML(title).strip) }
        end
      end

      # The title's facets: "Nāgārjuna: Ratnāvalī" → author + work; "MSV
      # 1,11: Pāṇḍulohitakavastu" → collection + section + work.
      def self.title_facets(title)
        head, rest = title.to_s.split(/:\s*/, 2)
        return { "work" => title } if rest.nil? || rest.empty?

        key = COLLECTIONS.keys.find { |name| head == name || head.start_with?("#{name} ") }
        return { "author" => head, "work" => rest } unless key

        { "collection" => COLLECTIONS.fetch(key), "section" => head == key ? nil : head, "work" => rest }.compact
      end

      def initialize(delay: DELAY, slice: SLICE, http: Nabu::ZipFetch.default_http,
                     timeout_backoff: TIMEOUT_BACKOFF)
        super()
        @delay = delay
        @slice = slice
        @timeout_backoff = timeout_backoff
        @http = http
        @parsed = {}
        @unserved = Set.new
      end

      # -- fetch -------------------------------------------------------------

      # +force+ is part of the fetch interface; nothing here ever deletes.
      def fetch(workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
        FileUtils.mkdir_p(workdir)
        taken = write_library!(workdir).size
        progress&.call("TLB library: #{taken} text(s) to crawl, #{REJECTED.size} skipped by rule\n")
        crawl = text_crawl(workdir, progress: progress)
        @unserved = Set.new
        asked_again = crawl.release!(SERVER_ERROR) { true }
        progress&.call("texts: #{asked_again.size} text(s) that answered a server error asked again\n") unless
          asked_again.empty?
        report = crawl.slice!
        lines = report.lines
        lines.each { |line| progress&.call("#{line}\n") }
        abort_outage!(report) if report.outage_aborted?
        Nabu::FetchReport.new(sha: crawl_sha(workdir, crawl.ledger), fetched_at: Time.now, notes: lines.join("; "))
      end

      def paced_crawls(workdir, progress: nil)
        { TEXT_CRAWL.name => text_crawl(workdir, progress: progress) }
      end

      # The crawl-list hook (PacedCrawl.seeds_census?): a crawl started on a
      # never-synced tree fetches the library page first (one GET); a held
      # page is left to the syncs.
      def ensure_crawl_census!(workdir, progress: nil)
        return nil if File.file?(library_path(workdir))

        FileUtils.mkdir_p(workdir)
        note = "library: #{write_library!(workdir).size} text(s)"
        progress&.call("#{note}\n")
        note
      end

      # The texts lane: the census vids (minus the rejected) in page order.
      def text_crawl(workdir, progress: nil)
        Nabu::PacedCrawl::Engine.new(
          spec: TEXT_CRAWL.with(delay: @delay, slice: @slice, timeout_backoff: @timeout_backoff),
          dir: workdir, progress: progress,
          universe: -> { taken(workdir).map { |entry| entry[:vid] } },
          held: ->(vid) { File.file?(text_path(workdir, vid)) },
          fetch_one: ->(vid) { fetch_text!(workdir, vid, progress: progress) }
        )
      end

      # -- discover ----------------------------------------------------------

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        held_texts(workdir).each do |entry|
          path = text_path(workdir, entry[:vid])
          kept_versions(text(path)).each do |version, tail|
            yield Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}v#{entry[:vid]}-#{tail}",
                                        path: File.expand_path(path),
                                        metadata: { "vid" => entry[:vid], "column" => version.column,
                                                    "census_title" => entry[:title] })
          end
        end
      end

      def discovery_skips(workdir)
        held = census(workdir)
        rejected = held.select { |entry| REJECTED.key?(entry[:vid]) }
        notes = rejected.map { |entry| "v#{entry[:vid]}: #{entry[:title]} — #{REJECTED.fetch(entry[:vid])}" }
        held_texts(workdir).each do |entry|
          parsed = text(text_path(workdir, entry[:vid]))
          skipped = skipped_versions(parsed)
          notes.concat(skipped.map do |version, why|
            "v#{entry[:vid]} column #{version.column} (#{version.label}): #{why}"
          end)
          notes << "v#{entry[:vid]}: #{entry[:title]} — no ancient version" if kept_versions(parsed).empty?
        end
        notes.concat(unserved_notes(workdir, held))
        strays = stray_files(workdir, held)
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: notes.size, unrecognized: strays.size,
                                          notes: notes + strays.map { |rel| "non-corpus file: #{rel}" })
      end

      # -- parse -------------------------------------------------------------

      def parse(document_ref)
        meta = document_ref.metadata
        parsed = text(document_ref.path)
        version, = kept_versions(parsed).find { |candidate, _tail| candidate.column == meta.fetch("column") }
        raise Nabu::ParseError, "#{document_ref.path}: no version in column #{meta['column']}" unless version

        language = language_of(version)
        work_title = parsed.title || meta["census_title"]
        document = Nabu::Document.new(urn: document_ref.id, language: language,
                                      title: [work_title, version.label].compact.join(" — "),
                                      canonical_path: document_ref.path,
                                      metadata: document_metadata(version, work_title, meta))
        version.sentences.each_with_index do |sentence, sequence|
          annotations = { "cell" => sentence.cell, "notes" => sentence.notes.empty? ? nil : sentence.notes }.compact
          document << Nabu::Passage.new(urn: "#{document.urn}:#{sentence.number}", language: language,
                                        text: sentence.text, sequence: sequence, annotations: annotations)
        end
        document
      end

      private

      # A parsed full-text page, the last one memoized (a text's versions
      # are discovered and parsed one after another).
      def text(path)
        key = File.expand_path(path)
        return @parsed[key] if @parsed.key?(key)

        @parsed.clear
        @parsed[key] = PolyglottaFulltextParser.parse(SourceRead.utf8_file(path, label: SLUG))
      end

      # [[version, tail]] of the ancient versions in column order; a text
      # with no ancient version keeps its modern ones.
      def kept_versions(parsed)
        kept = parsed.versions.reject { |version| skip_reason(version, modern_allowed: false) }
        kept = parsed.versions.reject { |version| skip_reason(version, modern_allowed: true) } if kept.empty?
        counters = Hash.new(0)
        kept.map do |version|
          code = language_of(version).split("-").first
          [version, "#{code}#{counters[code] += 1}"]
        end
      end

      def skipped_versions(parsed)
        kept = kept_versions(parsed).map(&:first)
        parsed.versions.reject { |version| kept.include?(version) }.map do |version|
          [version, skip_reason(version, modern_allowed: false)]
        end
      end

      def skip_reason(version, modern_allowed:)
        label = version.label.to_s
        klass = version.language_class
        return "editorial comments" if label.match?(COMMENTS)
        return "a modern reconstruction" if label.match?(RECONSTRUCTION)
        return "no sentence" if version.sentences.empty?
        return modern_allowed ? nil : "a modern rendering (#{klass})" if MODERN.key?(klass)
        return "unmapped language class #{klass.inspect}" unless LANGUAGES.key?(klass)

        nil
      end

      def language_of(version)
        LANGUAGES[version.language_class] || MODERN.fetch(version.language_class)
      end

      def document_metadata(version, work_title, meta)
        facets = self.class.title_facets(work_title.to_s)
        {
          "vid" => meta.fetch("vid"), "column" => version.column, "label" => version.label,
          "version_id" => version.version_id, "language_class" => version.language_class,
          "taisho" => version.label.to_s[TAISHO, 1], "date" => label_date(version.label.to_s),
          "author" => facets["author"], "collection" => facets["collection"], "section" => facets["section"],
          "work" => facets["work"]
        }.compact
      end

      # A translation date the label states, as class composition.
      def label_date(label)
        if (m = label.match(DATE_RANGE_CE))
          date(m[1].to_i, m[2].to_i, m[0].delete_prefix("(").delete_suffix(")"))
        elsif (m = label.match(DATE_CE))
          date(m[1].to_i, m[1].to_i, m[0].delete_prefix("(").delete_suffix(")"))
        elsif (m = label.match(DATE_AD))
          date(m[1].to_i, m[1].to_i, m[0])
        elsif (m = label.match(CENTURIES))
          date(((m[1].to_i - 1) * 100) + 1, m[2].to_i * 100, m[0])
        end
      end

      def date(from, to, raw) = { "not_before" => from, "not_after" => to, "class" => "composition", "raw" => raw }

      def census(workdir)
        path = library_path(workdir)
        File.file?(path) ? self.class.library_census(SourceRead.binary_file(path, &:read)) : []
      end

      def taken(workdir) = census(workdir).reject { |entry| REJECTED.key?(entry[:vid]) }

      def held_texts(workdir) = taken(workdir).select { |entry| File.file?(text_path(workdir, entry[:vid])) }

      def stray_files(workdir, held_census)
        expected = held_census.to_set { |entry| "#{TEXTS_DIRNAME}/#{entry[:vid]}.html" }
        expected << "#{MAP_DIRNAME}/#{LIBRARY_FILE}"
        files = [TEXTS_DIRNAME, MAP_DIRNAME].flat_map { |dir| Dir.glob(File.join(workdir, dir, "**", "*")) }
                                            .select { |path| File.file?(path) }
        files.map { |path| path.delete_prefix("#{workdir}/") }
             .reject { |rel| expected.include?(rel) }
             .reject { |rel| rel.include?("/#{ATTIC_DIRNAME}/") || File.basename(rel).start_with?(".") }
             .sort
      end

      def write_library!(workdir)
        response, = Nabu::RedirectFollow.get(LIBRARY_URL, http: @http, error: Nabu::FetchError,
                                                          headers: request_headers)
        body = response.body.to_s.b
        entries = self.class.library_census(body).reject { |entry| REJECTED.key?(entry[:vid]) }
        raise FetchError, "#{SLUG}: the library page lists no text — upstream shape changed" if entries.empty?

        store!(library_path(workdir), body, replace: true)
        entries
      end

      def abort_outage!(report)
        ids = report.outage[:ids]
        raise FetchError, "#{SLUG} crawl aborted — upstream outage: #{ids.size} consecutive text(s) " \
                          "failed (#{ids.join(', ')}); nothing ledgered for the run, the next sync resumes here"
      end

      # One GET → an Outcome: :ok (a page with text blocks, stored), :denied
      # (403/404), :empty (a 200 without a text block), :timeout (a
      # transport timeout, or the server-error subclass for a 5xx). Any
      # other answer (a 429, a 3xx loop) raises and stops the read.
      #
      # A 5xx on one text is the site failing to build that one page (vid
      # 263, the Mahāvyutpatti, answered 500 with no body on 2026-12-25,
      # twice, minutes apart, after 22 texts had answered): retried like a
      # timeout, then
      # ledgered server-error — never held, released at the start of the
      # next sync so it is asked again. More than MAX_UNSERVED texts
      # answering 5xx in one read stop it; so do OUTAGE_RUN in a row (the
      # engine's outage breaker).
      def fetch_text!(workdir, vid, progress: nil)
        response, = Nabu::RedirectFollow.get(format(TEXT_URL, vid), http: @http, error: Nabu::FetchError,
                                                                    accept: [200, *DENIED_STATUSES, *SERVER_ERRORS],
                                                                    headers: request_headers)
        return outcome(:denied, response) if DENIED_STATUSES.include?(response.status)
        return server_error!(workdir, vid, response, progress) if SERVER_ERRORS.include?(response.status)

        body = response.body.to_s.b
        verdict = body.include?(TEXT_BLOCK) ? :ok : :empty
        store!(text_path(workdir, vid), body) if verdict == :ok
        outcome(verdict, response)
      rescue Nabu::FetchError => e
        raise unless e.message.match?(TIMEOUT_PATTERN)

        Nabu::PacedCrawl::Outcome.new(status: :timeout, evidence: { body_head: Nabu::PacedCrawl.body_head(e.message) })
      end

      def server_error!(workdir, vid, response, progress)
        @unserved << vid
        if @unserved.size > MAX_UNSERVED
          raise FetchError, "#{SLUG}: #{@unserved.size} texts answered a server error in this read " \
                            "(#{@unserved.to_a.join(', ')}) — the site or the fetcher is at fault; read stopped, " \
                            "the next sync resumes here"
        end
        progress&.call("texts: v#{vid} (#{title_of(workdir, vid)}) answered HTTP #{response.status}\n")
        outcome(:timeout, response, ledger_class: SERVER_ERROR)
      end

      # The texts ledgered server-error, one note each with the HTTP status
      # the last slice recorded (its refusal samples or its outage entry).
      def unserved_notes(workdir, held_census)
        engine = text_crawl(workdir)
        ids = engine.ledger.fetch(SERVER_ERROR, [])
        return [] if ids.empty?

        statuses = recorded_statuses(engine.last_slice)
        held_census.select { |entry| ids.include?(entry[:vid]) }.map do |entry|
          status = statuses[entry[:vid]] || "5xx"
          "v#{entry[:vid]}: #{entry[:title]} — not served upstream (HTTP #{status} at the last read); " \
            "asked again at the next sync"
        end
      end

      def recorded_statuses(last_slice)
        slice = last_slice || {}
        entries = Array(slice["samples"]) + [slice.dig("outage", "last")].compact
        entries.each_with_object({}) do |entry, statuses|
          statuses[entry["id"].to_s] = entry["http_status"] if entry.is_a?(Hash) && entry["http_status"]
        end
      end

      def title_of(workdir, vid) = census(workdir).find { |entry| entry[:vid] == vid }&.fetch(:title)

      def outcome(status, response, ledger_class: nil)
        Nabu::PacedCrawl::Outcome.from_body(status, http_status: response.status, body: response.body,
                                                    ledger_class: ledger_class)
      end

      def request_headers = { "User-Agent" => Nabu::WikiFetch::USER_AGENT }

      def store!(target, body, replace: false)
        return if !replace && File.file?(target)

        FileUtils.mkdir_p(File.dirname(target))
        File.binwrite("#{target}.tmp", body)
        File.rename("#{target}.tmp", target)
      end

      def library_path(workdir) = File.join(workdir, MAP_DIRNAME, LIBRARY_FILE)

      def text_path(workdir, vid) = File.join(workdir, TEXTS_DIRNAME, "#{vid}.html")

      def crawl_sha(workdir, ledger)
        listing = library_path(workdir)
        library_sha = File.file?(listing) ? Digest::SHA256.file(listing).hexdigest : ""
        held = Dir.glob(File.join(workdir, TEXTS_DIRNAME, "*.html")).map { |path| File.basename(path, ".html") }.sort
        classes = LEDGER_CLASSES.map { |key| ledger.fetch(key, []).sort }
        Digest::SHA256.hexdigest(JSON.generate([library_sha, held, *classes]))
      end
    end
  end
end
