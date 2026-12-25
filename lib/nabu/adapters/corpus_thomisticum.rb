# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"

require_relative "corpus_thomisticum_parser"
require_relative "../fetch/zip_fetch"
require_relative "../redirect_follow"
require_relative "../paced_crawl"
require_relative "source_read"

module Nabu
  module Adapters
    # Corpus Thomisticum — the complete works of Thomas Aquinas (1225–1274)
    # in Enrique Alarcón's edition (University of Navarra, Fundación Tomás de
    # Aquino, from 2000): Roberto Busa's machine-readable texts after the
    # Leonine edition where it exists and the Parma edition elsewhere,
    # revised, with the works the site lists as probably authentic,
    # doubtful and falsely ascribed, and the continuations other hands
    # wrote to his unfinished works. Parser family corpus-thomisticum-html.
    #
    # == Upstream (read 2026-12-25)
    #
    # https://www.corpusthomisticum.org/iopera.html is the census: 682
    # links, 665 distinct targets in the works table — 658 pages of the
    # site and 7 outside links (six archive.org scans of Leonine volumes,
    # one WorldCat record). Of the 658: 624 text pages, 31 editor's notes
    # ("Nota editoris"), 2 Flash outlines (flash/), 1 question index (the
    # Lectura Romana's). Ten pages are listed twice. robots.txt answers 404
    # (no rules); no crawl delay is stated, so the house 3 s.
    #
    # == Grains + reconciliation
    #
    # Taken: the text page (map/iopera.html holds the index; pages/<stem>
    # .html the pages). Document = a work as the page header names it
    # (the second DIV.uno line, with the author line): the listed pages,
    # in index order, that share author and title — except the three
    # works the site pages by part, which are one document per part:
    # Summa theologiae by pars (sth1 … sth4, sth0 the prologue), Scriptum
    # super Sententiis by book (snp0 the general prologue … snp4), Summa
    # contra Gentiles by book (scg1 … scg4). Urn = urn:nabu:
    # corpus-thomisticum:<key>, key the part key for those three, else
    # the stem of the work's first page (cpy011 = the Physics
    # commentary). Skipped by rule: the editor's notes, outside links,
    # Flash outlines and question index (counted from the held index),
    # and the TWINS — works already held as the same work in a comparable
    # keyed edition, each named with the held urn. The census reconciles
    # 624 taken + 41 rejected = 665 distinct links; the documents number
    # what the page headers group (about 250, set at the first parse).
    #
    # == Licence (read 2026-12-25)
    #
    # Index footer, verbatim: "© 2019 Fundación Tomás de Aquino / Iura
    # omnia asservantur"; each text page: "© <year> Fundación Tomás de
    # Aquino quoad hanc editionem / Iura omnia asservantur"; the English
    # introduction: "© 2013 Fundación Tomás de Aquino All rights
    # reserved". All rights reserved, no licence → research_private (the
    # texts are thirteenth-century; the edition is the Foundation's).
    #
    # == Axes mined
    #
    # author (Thomas Aquinas for "Sancti Thomae de Aquino", else the page's
    # genitive verbatim), authenticity (the index's classes, the page's
    # own verdict line kept as authenticity_note), genre (the index group:
    # "Opuscula philosophica", "Commentaria biblica", "Preces"; for the
    # opera maiora the work) → kind through config/kind_map.yml, the
    # edition statement, the index section. Date: the site gives no
    # chronology, so works the site gives to Thomas (authentic, probable,
    # dubious, under his name) carry his lifetime, 1225–1274, class
    # composition, raw "author 1225–1274" (the attributed-era class);
    # other hands and false ascriptions carry none. Language lat; the two
    # Italian poems among the falsely ascribed (xtv, xpc) it.
    #
    # == fetch: the paced-crawl rail (architecture §19)
    #
    # One sync GETs the index into map/iopera.html, then runs the "pages"
    # lane over the taken stems in index order, one paced GET each, held =
    # pages/<stem>.html. 1 + 624 = 625 requests, DELAY apart, in two slices.
    class CorpusThomisticum < Nabu::Adapter
      SLUG = "corpus-thomisticum"
      HOST = CorpusThomisticumIndex::HOST
      INDEX_URL = "#{HOST}iopera.html".freeze
      PAGE_URL = "#{HOST}%s.html".freeze
      MAP_DIRNAME = "map"
      INDEX_FILE = "iopera.html"
      PAGES_DIRNAME = "pages"
      LEDGER_FILE = ".corpus-thomisticum-crawl.json"
      URN_PREFIX = "urn:nabu:corpus-thomisticum:"
      LANGUAGE = "lat"
      # The two vernacular poems among the falsely ascribed Carmina (read
      # 2026-12-25: xtv "Tanto ha virtù", its companion xpc "Poscia che
      # tutte"); the pages mark themselves LANG="LA" like every page.
      LANGUAGE_BY_STEM = { "xtv" => "it", "xpc" => "it" }.freeze
      THOMAS_HEADER = "Sancti Thomae de Aquino"
      THOMAS = "Thomas Aquinas"
      THOMAS_DATE = { "not_before" => 1225, "not_after" => 1274, "class" => "composition",
                      "raw" => "author 1225–1274" }.freeze
      DATED_AUTHENTICITY = %w[authentic probable dubious].freeze
      # The works the site pages by part: one document per pars or book,
      # keyed by the stem's first four characters.
      SPLIT = /\A(?:sth|snp|scg)\d/
      # Works held already, in a comparable keyed edition (the overlap
      # census of 2026-12-25 against every held Latin title by Thomas):
      # ALIM keys the Sentences books 2 and 3 complete (Edizioni Studio
      # Domenicano 2000, whose Latin is the Parma text this site also
      # follows). Partial holdings are not twins: the e-rara incunabula
      # of the Summa (uncorrected machine reading of 1485 prints) and the
      # sentences of the Index Thomisticus Treebank.
      TWINS = {
        "snp2" => "urn:nabu:alim:437", # Scriptum super Sententiis, liber 2
        "snp3" => "urn:nabu:alim:438"  # Scriptum super Sententiis, liber 3
      }.freeze
      # const: crawl politeness pause, not a corpus claim (no crawl delay
      # is stated; robots.txt answers 404).
      DELAY = 3.0
      # 624 pages in two slices of about 16 minutes each.
      SLICE = 320
      TIMEOUT_ATTEMPTS = 3
      TIMEOUT_BACKOFF = 10.0
      OUTAGE_RUN = 3
      STUCK = "timeout-stuck"
      PAGE_CRAWL = Nabu::PacedCrawl::Spec.new(
        name: "pages", ledger_file: LEDGER_FILE,
        classes: { denied: "denied", empty: "empty", timeout: STUCK },
        delay: DELAY, slice: SLICE, timeout_attempts: TIMEOUT_ATTEMPTS, timeout_backoff: TIMEOUT_BACKOFF,
        outage_statuses: [:timeout], outage_run: OUTAGE_RUN,
        schedule: Nabu::PacedCrawl::Schedule.new(cadence: :per_phase, slices_per_phase: 2, stop_after_zero_slices: 3)
      )
      LEDGER_CLASSES = PAGE_CRAWL.class_names.freeze
      DENIED_STATUSES = [403, 404].freeze
      TIMEOUT_PATTERN = /transport error for .*(timeout|timed out|execution expired)/i
      # const: how much of a page holds its header (the title block ends
      # within the first 3 KB on every page read), not a corpus claim.
      HEADER_BYTES = 8192
      NUMBERED_PARAGRAPH = /<P TITLE="[^"]*"><A NAME="\d+">/i

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Corpus Thomisticum — the complete works of Thomas Aquinas (Enrique Alarcón's edition)",
        license: "All rights reserved (class research_private). Index footer, verbatim (corpusthomisticum.org, " \
                 "read 2026-12-25): \"© 2019 Fundación Tomás de Aquino Iura omnia asservantur\"; each text " \
                 "page: \"© Fundación Tomás de Aquino quoad hanc editionem Iura omnia asservantur\". Held for " \
                 "private research",
        license_class: "research_private",
        upstream_url: INDEX_URL,
        parser_family: "corpus-thomisticum-html",
        credit: "Corpus Thomisticum (corpusthomisticum.org), ed. Enrique Alarcón, University of Navarra — " \
                "Fundación Tomás de Aquino; texts after Roberto Busa SJ"
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(label: "Corpus Thomisticum works index", zip_url: INDEX_URL,
                                            metadata_url: nil, state_subdir: "", liveness_only: true)]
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
        census = write_index!(workdir)
        progress&.call("Corpus Thomisticum index: #{census.taken.size} text page(s), " \
                       "#{census.rejected.size} link(s) skipped by rule\n")
        crawl = page_crawl(workdir, progress: progress)
        report = crawl.slice!
        lines = report.lines
        lines.each { |line| progress&.call("#{line}\n") }
        abort_outage!(report) if report.outage_aborted?
        Nabu::FetchReport.new(sha: crawl_sha(workdir, crawl.ledger), fetched_at: Time.now, notes: lines.join("; "))
      end

      def paced_crawls(workdir, progress: nil)
        { PAGE_CRAWL.name => page_crawl(workdir, progress: progress) }
      end

      # The crawl-list hook (PacedCrawl.seeds_census?): a crawl started on
      # a never-synced tree fetches the works index first (one GET, written
      # where #fetch writes it, defended as #fetch defends it); a held
      # index is left to the syncs.
      def ensure_crawl_census!(workdir, progress: nil)
        return nil if File.file?(index_path(workdir))

        FileUtils.mkdir_p(workdir)
        note = "index: #{write_index!(workdir).taken.size} text page(s)"
        progress&.call("#{note}\n")
        note
      end

      # The pages lane: the held index's taken stems in index order.
      def page_crawl(workdir, progress: nil)
        Nabu::PacedCrawl::Engine.new(
          spec: PAGE_CRAWL.with(delay: @delay, slice: @slice, timeout_backoff: @timeout_backoff),
          dir: workdir, progress: progress,
          universe: -> { census(workdir)&.taken&.map(&:stem) || [] },
          held: ->(stem) { File.file?(page_path(workdir, stem)) },
          fetch_one: ->(stem) { fetch_page!(workdir, stem) }
        )
      end

      # -- discover ----------------------------------------------------------

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        works(workdir).each do |work|
          next if TWINS.key?(work[:key])

          yield Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{work[:key]}",
                                      path: File.expand_path(page_path(workdir, work[:stems].first)),
                                      metadata: ref_metadata(work))
        end
      end

      def discovery_skips(workdir)
        held_census = census(workdir)
        rejected = held_census ? held_census.rejected : []
        twins = works(workdir).select { |work| TWINS.key?(work[:key]) }
        notes = rejected.map { |entry| "#{entry.grain}: #{entry.stem || entry.href} (#{entry.label})" } +
                twins.map { |work| "#{work[:key]}: twin of the held #{TWINS[work[:key]]}" }
        strays = stray_files(workdir, held_census)
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: rejected.size + twins.size, unrecognized: strays.size,
                                          notes: notes + strays.map { |rel| "non-corpus file: #{rel}" })
      end

      # -- parse -------------------------------------------------------------

      def parse(document_ref)
        meta = document_ref.metadata
        stems = meta.fetch("pages")
        dir = File.dirname(document_ref.path)
        parser = CorpusThomisticumPageParser.new
        pages = stems.map { |stem| [stem, parser.document(page_bytes(File.join(dir, "#{stem}.html")))] }
        header = parser.header(pages.first.last)
        language = LANGUAGE_BY_STEM.fetch(stems.first, LANGUAGE)
        document = Nabu::Document.new(urn: document_ref.id, language: language,
                                      title: title(header, meta), canonical_path: document_ref.path,
                                      metadata: document_metadata(header, meta))
        add_passages(document, pages, parser, language)
        raise Nabu::ParseError, "#{document_ref.path}: no numbered paragraph" if document.passages.empty?

        document
      end

      private

      # A held page's raw bytes (all, or the first +limit+): the site's pages
      # are ISO-8859-1 or UTF-8, decoded by the parser's total latin1 read,
      # so no byte can raise.
      def page_bytes(path, limit: nil)
        SourceRead.binary_file(path) { |io| io.read(limit) }.to_s
      end

      def census(workdir)
        path = index_path(workdir)
        File.file?(path) ? CorpusThomisticumIndex.parse(page_bytes(path)) : nil
      end

      # The held text pages grouped into works, in index order: the pages
      # sharing the header's author and title (and the part key for the
      # split works) — wherever they sit, so a continuation by another
      # hand listed inside a work does not cut it in two. The header sits
      # in a page's first few kilobytes.
      def works(workdir)
        held_census = census(workdir)
        return [] unless held_census

        parser = CorpusThomisticumPageParser.new
        held = held_census.taken.select { |entry| File.file?(page_path(workdir, entry.stem)) }
        held.each_with_object([]) do |entry, works|
          header = parser.header(parser.document(page_bytes(page_path(workdir, entry.stem), limit: HEADER_BYTES)))
          split = entry.stem[SPLIT]
          signature = [header.author, header.work, split]
          if (open = works.find { |work| work[:signature] == signature })
            open[:stems] << entry.stem
          else
            works << { key: split || entry.stem, signature: signature, stems: [entry.stem], entry: entry }
          end
        end
      end

      def ref_metadata(work)
        entry = work[:entry]
        { "pages" => work[:stems], "authenticity" => entry.authenticity, "genre" => entry.group,
          "part" => entry.part, "index_section" => entry.section, "split" => work[:signature].last && true }.compact
      end

      def title(header, meta)
        return header.work unless meta["split"]

        "#{header.work} — #{meta['part'] || header.part}"
      end

      def document_metadata(header, meta)
        thomas = header.author == THOMAS_HEADER
        dated = thomas && DATED_AUTHENTICITY.include?(meta["authenticity"])
        {
          "author" => thomas ? THOMAS : header.author,
          "author_header" => header.author,
          "authenticity" => meta["authenticity"],
          "authenticity_note" => header.verdict,
          "genre" => meta["genre"],
          "index_section" => meta["index_section"],
          "edition" => header.edition,
          "pages" => meta["pages"],
          "date" => dated ? THOMAS_DATE.dup : nil
        }.compact
      end

      def add_passages(document, pages, parser, language)
        seen = Hash.new(0)
        sequence = 0
        pages.each do |stem, doc|
          parser.paragraphs(doc).each do |para|
            slug = CorpusThomisticumPageParser.citation_slug(para.citation)
            slug = para.number.to_s if slug.empty?
            tail = (seen[slug] += 1) > 1 ? "#{slug}##{para.number}" : slug
            document << Nabu::Passage.new(urn: "#{document.urn}:#{tail}", language: language,
                                          text: para.text, sequence: sequence,
                                          annotations: { "ref" => para.citation, "paragraph" => para.number,
                                                         "page" => stem })
            sequence += 1
          end
        end
      end

      def stray_files(workdir, held_census)
        expected = (held_census&.taken || []).to_set { |entry| "#{PAGES_DIRNAME}/#{entry.stem}.html" }
        files = [PAGES_DIRNAME, MAP_DIRNAME].flat_map { |dir| Dir.glob(File.join(workdir, dir, "**", "*")) }
                                            .select { |path| File.file?(path) }
        files.map { |path| path.delete_prefix("#{workdir}/") }
             .reject { |rel| expected.include?(rel) || rel == "#{MAP_DIRNAME}/#{INDEX_FILE}" }
             .reject { |rel| rel.include?("/#{ATTIC_DIRNAME}/") || File.basename(rel).start_with?(".") }
             .sort
      end

      def write_index!(workdir)
        response, = Nabu::RedirectFollow.get(INDEX_URL, http: @http, error: Nabu::FetchError,
                                                        headers: request_headers)
        body = response.body.to_s.b
        census = CorpusThomisticumIndex.parse(body)
        raise FetchError, "#{SLUG}: the index lists no text page — upstream shape changed" if census.taken.empty?

        store!(index_path(workdir), body, replace: true)
        census
      end

      def abort_outage!(report)
        ids = report.outage[:ids]
        raise FetchError, "#{SLUG} crawl aborted — upstream outage: #{ids.size} consecutive page(s) " \
                          "failed (#{ids.join(', ')}); nothing ledgered for the run, the next sync resumes here"
      end

      # One GET → an Outcome: :ok (a page with a numbered paragraph,
      # stored), :denied (403/404, or a 200 without one), :timeout.
      def fetch_page!(workdir, stem)
        response, = Nabu::RedirectFollow.get(format(PAGE_URL, stem), http: @http, error: Nabu::FetchError,
                                                                     accept: [200, *DENIED_STATUSES],
                                                                     headers: request_headers)
        return outcome(:denied, response) if DENIED_STATUSES.include?(response.status)

        body = response.body.to_s.b
        verdict = body.match?(NUMBERED_PARAGRAPH) ? :ok : :denied
        store!(page_path(workdir, stem), body) if verdict == :ok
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

      def index_path(workdir) = File.join(workdir, MAP_DIRNAME, INDEX_FILE)

      def page_path(workdir, stem) = File.join(workdir, PAGES_DIRNAME, "#{stem}.html")

      def crawl_sha(workdir, ledger)
        listing = index_path(workdir)
        index_sha = File.file?(listing) ? Digest::SHA256.file(listing).hexdigest : ""
        held = Dir.glob(File.join(workdir, PAGES_DIRNAME, "*.html")).map { |path| File.basename(path, ".html") }.sort
        classes = LEDGER_CLASSES.map { |key| ledger.fetch(key, []).sort }
        Digest::SHA256.hexdigest(JSON.generate([index_sha, held, *classes]))
      end
    end
  end
end
