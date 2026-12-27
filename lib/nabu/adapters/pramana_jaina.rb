# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"

require_relative "pramana_page_parser"
require_relative "../fetch/wiki_fetch"
require_relative "../fetch/zip_fetch"
require_relative "../redirect_follow"
require_relative "../paced_crawl"
require_relative "source_read"

module Nabu
  module Adapters
    # The Śvetāmbara Jain canon from Pramāṇa (indike.org/pramana; a library
    # of Indian primary sources): the mūla text of the Āgamas and of the
    # canonical Paiṇṇayas as Muni Dīparatnasāgara keyed them (his
    # Āgamasuttāṇi, 2012 and after, distributed by the Jain eLibrary), in
    # IAST, shown on Pramāṇa by his and the Jain eLibrary's permission.
    # Parser family pramana-md.
    #
    # == Upstream (read 2026-12-27)
    #
    # Every page answers as Markdown with ?format=md. The canon is two
    # sections: in.jaina.sveta (the Aṅgas, Upāṅgas, Chedasūtras,
    # Mūlasūtras, Cūlikāsūtras; "504 works, 47 readable") and
    # in.jaina.painna (the Paiṇṇayas, "114 works, 19 readable"). A section
    # page lists its works ("## Main works", "## Contents") and its
    # sub-sections ("N works, M readable"). A work page gives Language,
    # Date, Author, Extent, Text and Source, its Contents (chapters, "N
    # parts"), and its text as passages ("### [label](url)", each with
    # machine or published English translations in "> " quotes). A page
    # shows a prefix of its text only ("_First K of N passages_", about
    # 5,000 words with the translations, at most 200 passages); the rest is
    # read through the Contents: the work's own chapters, or the range
    # nodes the site mints for a long flat run ("1–100 — 100 passages",
    # path segment "1-100"), or single passages. A range path the site
    # serves for any span ("…kalpasutra.1.38-110" answers passages 38–110),
    # so a page cut short is continued from the passage after its last.
    # robots.txt: "Allow: /" for every agent, the API paths
    # (/pramana/api/…) disallowed — never asked here; no crawl delay.
    #
    # == Grains + reconciliation
    #
    # Taken: the work (document = work, urn:nabu:pramana-jaina:<path after
    # in.jaina.>; passage = one passage of the site, …:<its path below the
    # work>). Every page read for a work (the work page, its chapters,
    # ranges) is a held page under pages/; the section pages are the census.
    # Rejected, never fetched: recensions (path "*…"), commentaries ("!…")
    # and translations ("~…") — the same text again, or another's; a held
    # specimen under rejected/ is skipped by rule. Works listed but not
    # taken, each counted: the thirteen held from their own sources
    # (HELD_ELSEWHERE), the works the site marks "partly digitised" (scans
    # read by OCR from archive.org, another edition and licence), and any
    # work whose page does not carry the permission line (GRANT_MARK). The
    # Digambara section (in.jaina.diga) is outside the permission: its one
    # complete work, the Kasāyapāhuḍa, is an OCR reading of Hiralal Jain's
    # bilingual 1955 book (front matter, Hindi and all) under CC BY-NC 4.0.
    #
    # Census 2026-12-27 (the wider sample's read of every section and
    # work page): the sections count 66 readable works (47 + 19); their
    # lists name 63 — 38 taken, 13 held elsewhere, 11 partly digitised, and
    # Haribhadra's Sanskrit Lalitavistara (filed with the Āvassaya, from
    # another source: no permission line, skipped by rule); the residue is
    # 2 more partly digitised entries under "Versions" and "Collections",
    # which the census does not walk, and 1 the counts carry and no list
    # shows. The full read reconciles the 38 works' passages against each
    # work page's own Extent (every fixture work matches it exactly).
    #
    # == Licence (read 2026-12-27)
    #
    # Each work page, verbatim: "Shown with the permission of Muni
    # Dīparatnasāgara and the Jain eLibrary (granted 2026-10-18), text
    # unaltered;…" (the page view cuts the line there). The Jain eLibrary's
    # terms: free for personal, educational and research use, not for
    # commercial use → research_private (held for private research, never
    # published or exported). Not Pramāṇa's CC BY release.
    #
    # == fetch: the paced-crawl rail (architecture §19)
    #
    # One lane, "pages", whose list grows as pages land: the two section
    # pages, the sub-section pages they name, every listed work not held
    # elsewhere, and for every held page cut short the pages that continue
    # it (PacedCrawl rescans the list at each slice). One paced GET per
    # page, DELAY apart.
    class PramanaJaina < Nabu::Adapter
      SLUG = "pramana-jaina"
      BASE_URL = PramanaPageParser::BASE
      PAGE_URL = "#{BASE_URL}%s?format=md".freeze
      PAGES_DIRNAME = "pages"
      REJECTED_DIRNAME = "rejected"
      LEDGER_FILE = ".pramana-jaina-crawl.json"
      URN_PREFIX = "urn:nabu:pramana-jaina:"
      PATH_PREFIX = "in.jaina."
      # The two section pages the census starts from.
      SEED_CENSUS = %w[in.jaina.sveta in.jaina.painna].freeze
      # const: the sections inside the permission (the Digambara section is not)
      CENSUS_SCOPE = %w[in.jaina.sveta in.jaina.painna].freeze
      # The line every work page shown by the permission carries.
      GRANT_MARK = "Shown with the permission of Muni Dīparatnasāgara and the Jain eLibrary"
      PAGE_ID = /\A[a-z0-9][a-z0-9.-]*\z/
      # const: the open upper bound of a continuation range — the site
      # serves "<run>.<n>-99999" as the rest of the run (read 2026-12-27);
      # past a run's end it answers a page with no passages
      OPEN_END = 99_999
      SUBSECTION = /\A(?:.*; )?([\d,]+) works?, ([\d,]+) readable\z/
      NOT_TAKEN_MARKS = {
        "not yet digitised" => /(?:\A|; )catalogued, text not yet digitised\z/,
        "lost" => /(?:\A|; )lost\z/,
        "partly digitised" => /(?:\A|; )partly digitised\z/
      }.freeze
      # const: works the library holds from their own sources (2026-12-27):
      # never fetched, counted as skipped by rule
      HELD_ELSEWHERE = {
        "in.jaina.sveta.anga.1" => "prakrit-texts (Agam_01 Āyāra, Dīparatnasāgara's file)",
        "in.jaina.sveta.anga.2" => "prakrit-texts (Agam_02 Sūyagaḍa, Dīparatnasāgara's file)",
        "in.jaina.sveta.anga.3" => "prakrit-texts (Agam_03 Ṭhāṇa, Dīparatnasāgara's file)",
        "in.jaina.sveta.anga.6" => "prakrit-texts (Agam_06 Nāyādhammakahāo, Dīparatnasāgara's file)",
        "in.jaina.sveta.cheda.2" => "prakrit-texts (Agam_35 Bṛhatkappa, Dīparatnasāgara's file)",
        "in.jaina.sveta.cheda.4" => "prakrit-texts (Agam_34 Nisīha, Dīparatnasāgara's file)",
        "in.jaina.sveta.mula.1" => "prakrit-texts (Agam_42 Dasaveyāliya, Dīparatnasāgara's file)",
        "in.jaina.sveta.mula.2" => "prakrit-texts (Agam_43 Uttarajjhayaṇa, Dīparatnasāgara's file)",
        "in.jaina.sveta.mula.4" => "prakrit-texts (Agam_41 Piṇḍanijjutti, Dīparatnasāgara's file)",
        "in.jaina.sveta.cullika.1" => "prakrit-texts (Agam_44 Nandī, Dīparatnasāgara's file)",
        "in.jaina.sveta.cullika.2" => "prakrit-texts (Agam_45 Aṇuogaddārāiṃ, Dīparatnasāgara's file)",
        "in.jaina.painna.isibhasiyaim" => "gretil-legacy (isibhasu.htm, Schubring's edition)",
        "in.jaina.painna.joisakarandaga" => "prakrit-texts (Pālitta/joika-iso.xml, the same PDTP file)"
      }.freeze
      # The page's language label → the library's code (IAST: Latn).
      LANGUAGES = { "Ardhamāgadhī Prakrit" => "pka-Latn", "Māhārāṣṭrī Prakrit" => "pmh-Latn" }.freeze
      # const: three works the site labels Sanskrit whose text, read
      # 2026-12-27, is the Ardhamāgadhī mūla (the label follows a
      # commentary's catalogue record, not the text shown)
      LANGUAGE_READ = {
        "in.jaina.sveta.upanga.2" => "pka-Latn", # Rāyapaseṇaijja: "teṇaṃ kāleṇaṃ teṇaṃ samaeṇaṃ āmalakappā…"
        "in.jaina.sveta.upanga.3" => "pka-Latn", # Jīvājīvābhigama: "se kiṃ taṃ jīvājīvābhigame?…"
        "in.jaina.sveta.cheda.1" => "pka-Latn"   # Āyāradasāo: "iha khalu therehiṃ bhagavaṃtehiṃ…"
      }.freeze
      # The canon's divisions by the section the work sits in (the kind
      # axis folds these: config/kind_map.yml).
      CATEGORIES = {
        "in.jaina.sveta.anga" => "Aṅga", "in.jaina.sveta.upanga" => "Upāṅga",
        "in.jaina.sveta.cheda" => "Chedasūtra", "in.jaina.sveta.mula" => "Mūlasūtra",
        "in.jaina.sveta.cullika" => "Cūlikāsūtra", "in.jaina.painna" => "Paiṇṇaya"
      }.freeze
      REJECTED_GRAINS = {
        "*" => "a recension page — the same text as the work, by edition",
        "!" => "a commentary page — another work on this one",
        "~" => "a translation page — the text in another language"
      }.freeze
      # const: crawl politeness pause, not a corpus claim — robots.txt
      # states no delay; three seconds, the pace the fixtures were read at
      DELAY = 3.0
      # Requests per sync: about 25 minutes at DELAY and the answer time.
      SLICE = 400
      TIMEOUT_BACKOFF = 30.0
      OUTAGE_RUN = 3
      DENIED_STATUSES = [403, 404, 410].freeze
      RATE_LIMITED = 429
      PAGE_CRAWL = Nabu::PacedCrawl::Spec.new(
        name: "pages", ledger_file: LEDGER_FILE,
        classes: { denied: "denied", timeout: "timeout-stuck" },
        delay: DELAY, slice: SLICE, timeout_backoff: TIMEOUT_BACKOFF,
        outage_statuses: [:timeout], outage_run: OUTAGE_RUN,
        schedule: Nabu::PacedCrawl::Schedule.new(cadence: :per_phase, slices_per_phase: 6, stop_after_zero_slices: 3)
      )
      LEDGER_CLASSES = PAGE_CRAWL.class_names.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Pramāṇa — the Śvetāmbara Jain canon (Dīparatnasāgara's text)",
        license: "Research use by permission (class research_private). Each work page, verbatim (indike.org/pramana, " \
                 "read 2026-12-27): \"Shown with the permission of Muni Dīparatnasāgara and the Jain eLibrary " \
                 "(granted 2026-10-18), text unaltered\"; the Jain eLibrary's terms: free for personal, educational " \
                 "and research use, not for commercial use. Held for private research",
        license_class: "research_private",
        upstream_url: "#{BASE_URL}in.jaina.sveta",
        parser_family: "pramana-md",
        credit: "Muni Dīparatnasāgara, Āgamasuttāṇi (the Jain eLibrary's Āgama files, 2012 and after), shown on " \
                "Pramāṇa, a library of Indian primary sources (indike.org/pramana)"
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        url = format(PAGE_URL, SEED_CENSUS[0])
        [Nabu::Adapter::HttpProbeTarget.new(label: "Pramāṇa Śvetāmbara canon", zip_url: url,
                                            metadata_url: nil, state_subdir: "", liveness_only: true)]
      end

      # A listing line's verdict: :subsection, :work, or the mark that keeps
      # it out ("not yet digitised", "lost", "partly digitised").
      def self.listing_kind(listing)
        return :subsection if listing.description.match?(SUBSECTION)

        NOT_TAKEN_MARKS.find { |_, mark| listing.description.match?(mark) }&.first || :work
      end

      # What a page cut short (or showing no text of its own) needs read
      # next to complete it, in reading order: the child holding its last
      # shown passage, continued, then every later child. A run of
      # passages is continued as ONE range of passage numbers
      # ("<run>.<n>-<m>", the site's own range grammar), so a page reads as
      # far as the site's cut allows; chapters are read page by page — a
      # range over chapters is served too, but drops passages (read
      # 2026-12-27: in.jaina.sveta.anga.9.3.2-10 shows the heading of
      # Adhyayana 2–10 without its passage 3.2.13).
      def self.continuations(page)
        return [] unless page.truncated? || page.textless?

        kids = page.children
        last = page.passages.last&.path
        return compress(kids, own: page.path) if last.nil?

        run = parent(last)
        number = tail_number(last)
        # The cut fell in the page's own run of passages (a chapter that
        # lists none of them, or a range of them — whose list stops at 400
        # entries): the rest of that run, as one range.
        own = range_bounds(page.path)
        if number && (run == page.path || (own && run == parent(page.path)))
          high = own && run == parent(page.path) ? own[1] : OPEN_END
          return number < high ? ["#{run}.#{number + 1}-#{high}"] : []
        end

        index = kids.index { |kid| kid.path == last || last.start_with?("#{kid.path}.") }
        return compress(kids, own: page.path) if index.nil?

        rest = compress(kids.drop(index + 1), own: page.path)
        held = kids[index]
        return rest if held.path == last

        # A chapter cut inside: the rest of its passages when the cut
        # passage sits directly in it (none when the page showed as many as
        # the chapter's "N parts"), else the chapter page read again (its
        # own list says what follows the cut).
        return [held.path] + rest unless number && run == held.path
        return rest if held.count && page.passages.count { |passage| parent(passage.path) == run } >= held.count

        ["#{run}.#{number + 1}-#{OPEN_END}"] + rest
      end

      # Runs of same-kind children under one parent whose path tails are
      # numbers (or ranges) become one range each; a range that would ask
      # +own+ (the page itself) again asks its first child alone and the
      # rest as a range.
      def self.compress(kids, own:)
        kids.slice_when { |a, b| !mergeable?(a, b) }.flat_map do |run|
          next [run.first.path] if run.size == 1

          range = "#{parent(run.first.path)}.#{bounds_of(run.first)[0]}-#{bounds_of(run.last)[1]}"
          range == own ? [run.first.path, *compress(run.drop(1), own: own)] : [range]
        end
      end

      def self.mergeable?(left, right)
        %i[passage range].include?(left.kind) && left.kind == right.kind &&
          parent(left.path) == parent(right.path) && bounds_of(left) && bounds_of(right) &&
          bounds_of(left)[1] < bounds_of(right)[0]
      end

      def self.bounds_of(kid)
        return range_bounds(kid.path) if kid.kind == :range

        number = tail_number(kid.path)
        number && [number, number]
      end

      def self.parent(path) = path.sub(/\.[^.]+\z/, "")
      def self.tail_number(path) = path[/\.(\d+)\z/, 1]&.then { |digits| Integer(digits, 10) }

      def self.range_bounds(path)
        match = path.match(/\.(\d+)-(\d+)\z/) or return nil
        [Integer(match[1], 10), Integer(match[2], 10)]
      end

      def self.granted?(page) = page.field("Source").to_s.include?(GRANT_MARK)

      # "100 BCE – 466 CE", "550–625 CE", "450 CE" → signed years (no year
      # 0: a bound the site prints as 0 is 1 CE below, 1 BCE above).
      def self.date(field)
        match = field.to_s.match(/\A(\d+)(?: (BCE|CE))?(?:\s*–\s*(\d+) (BCE|CE))?\z/) or return nil
        low_era = match[2] || match[4]
        low = signed(Integer(match[1], 10), low_era, lower: true)
        high = match[3] ? signed(Integer(match[3], 10), match[4], lower: false) : low
        { "not_before" => low, "not_after" => high, "class" => "composition", "raw" => field }
      end

      # The headings over a passage: a page prints only the levels that
      # change (a sub-chapter's page opens with its own heading alone), so
      # the new headings replace the innermost levels of the current ones,
      # the passage's path depth saying how many levels there are.
      def self.section_after(current, headings, depth:)
        return current if headings.empty?

        keep = [depth - headings.size, 0].max
        Array(current).first(keep) + headings
      end

      def self.signed(year, era, lower:)
        return (lower ? 1 : -1) if year.zero?

        era == "BCE" ? -year : year
      end

      def initialize(delay: DELAY, slice: SLICE, http: Nabu::ZipFetch.default_http,
                     timeout_backoff: TIMEOUT_BACKOFF, sleeper: ->(seconds) { sleep(seconds) })
        super()
        @delay = delay
        @slice = slice
        @timeout_backoff = timeout_backoff
        @http = http
        @sleeper = sleeper
        @parser = PramanaPageParser.new
      end

      # -- fetch -------------------------------------------------------------

      # +force+ is part of the fetch interface; nothing here ever deletes,
      # so it only says so in the notes.
      def fetch(workdir, progress: nil, force: false)
        FileUtils.mkdir_p(workdir)
        census_note = ensure_crawl_census!(workdir, progress: progress)
        crawl = page_crawl(workdir, progress: progress)
        report = crawl.slice!
        notes = [census_note, *report.lines].compact
        notes += ["force: nothing to re-fetch (held pages are never deleted)"] if force
        report.lines.each { |line| progress&.call("#{line}\n") }
        abort_outage!(report) if report.outage_aborted?
        Nabu::FetchReport.new(sha: crawl_sha(workdir, crawl.ledger), fetched_at: Time.now, notes: notes.join("; "))
      end

      def paced_crawls(workdir, progress: nil)
        { PAGE_CRAWL.name => page_crawl(workdir, progress: progress) }
      end

      # The crawl-list hook (PacedCrawl.seeds_census?): a crawl started on a
      # never-synced tree fetches the census first — the section pages, the
      # sub-sections they name and every listed work's own page (about 50
      # GETs, paced) — so the list it then walks is every page the works
      # need. A tree holding the two section pages is left to the crawl.
      def ensure_crawl_census!(workdir, progress: nil)
        return nil if SEED_CENSUS.all? { |id| File.file?(page_path(workdir, id)) }

        fetched = 0
        asked = Set.new
        loop do
          found = census(workdir)
          id = found.index.find { |candidate| !asked.include?(candidate) && !File.file?(page_path(workdir, candidate)) }
          break unless id

          @sleeper.call(@delay) unless asked.empty?
          asked << id
          outcome = fetch_page!(workdir, id)
          fetched += 1 if outcome.ok?
          next if outcome.ok? || found.works.any? { |work| work[:path] == id } # a work page: the crawl asks it again

          raise FetchError, "#{SLUG}: the section page #{id} was not served (#{outcome.reason || outcome.status})"
        end
        @sleeper.call(@delay) # the crawl's first request keeps the pace too
        note = "census: #{fetched} section and work page(s) fetched"
        progress&.call("#{note}\n")
        note
      end

      # The one lane: the census and every page a taken work needs, in
      # reading order, held = pages/<id>.md.
      def page_crawl(workdir, progress: nil)
        Nabu::PacedCrawl::Engine.new(
          spec: PAGE_CRAWL.with(delay: @delay, slice: @slice, timeout_backoff: @timeout_backoff),
          dir: workdir, progress: progress,
          universe: -> { census(workdir).ids },
          held: ->(id) { File.file?(page_path(workdir, id)) },
          fetch_one: ->(id) { fetch_page!(workdir, id) }
        )
      end

      # -- the census --------------------------------------------------------

      # +ids+: every page the crawl needs, in reading order; +index+: the
      # census pages among them (sections and the listed works' own pages).
      Census = Data.define(:ids, :index, :works, :listed) do
        def taken = works.select { |work| work[:status] == :taken }
      end

      # The walk over the held pages: every page id the crawl needs (in
      # reading order), each listed work with its verdict, and the listed
      # readable works counted by what keeps them out.
      def census(workdir)
        walk = { ids: [], index: [], seen: Set.new, works: [], listed: Hash.new(0), work_seen: Set.new }
        SEED_CENSUS.each { |id| walk_section(workdir, id, walk) }
        Census.new(ids: walk[:ids], index: walk[:index], works: walk[:works], listed: walk[:listed])
      end

      # Every page a work's text is read from, in reading order (held or
      # not): the work page, then the continuations of each held page.
      def work_pages(workdir, root)
        walk = { ids: [], seen: Set.new }
        walk_node(workdir, root, walk)
        walk[:ids]
      end

      # -- discover ----------------------------------------------------------

      # A taken work whose every needed page is held — or ledgered as not
      # served (the parse names the gap).
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        ledgered = ledgered_ids(workdir)
        census(workdir).taken.each do |work|
          pages = work_pages(workdir, work[:path])
          next unless pages.all? { |id| File.file?(page_path(workdir, id)) || ledgered.include?(id) }

          yield work_ref(workdir, work[:path])
        end
      end

      # THE WIDER SAMPLE's hook (PacedCrawl::Sample): the works the fresh
      # pages belong to, complete or not — a work is discovered only when
      # every page it needs is held, so a sample's pages are parsed here.
      def sample_refs(workdir, fresh)
        fresh = fresh.to_set { |path| File.expand_path(path) }
        census(workdir).taken.filter_map do |work|
          pages = work_pages(workdir, work[:path]).map { |id| File.expand_path(page_path(workdir, id)) }
          work_ref(workdir, work[:path]) if pages.any? { |path| fresh.include?(path) }
        end
      end

      def discovery_skips(workdir)
        found = census(workdir)
        kept_out = found.works.select { |work| %i[held_elsewhere outside].include?(work[:status]) }
        notes = kept_out.map { |work| "#{work[:path]}: #{work[:why]}" }
        partly = found.listed.fetch("partly digitised", 0)
        notes << "listed works partly digitised (OCR scans, another edition and licence): #{partly}" if partly.positive?
        rejected = Dir.glob(File.join(workdir, REJECTED_DIRNAME, "*.md")).map do |path|
          name = File.basename(path, ".md")
          grain = REJECTED_GRAINS.find { |mark, _| name.include?(mark) }
          "rejected grain: #{REJECTED_DIRNAME}/#{File.basename(path)} — #{grain ? grain[1] : 'not a page of the text'}"
        end
        strays = stray_files(workdir)
        Nabu::Adapter::DiscoverySkips.new(
          skipped_by_rule: kept_out.size + partly + rejected.size,
          unrecognized: strays.size, notes: notes + rejected + strays.map { |rel| "non-corpus file: #{rel}" }
        )
      end

      # -- parse -------------------------------------------------------------

      def parse(document_ref)
        workdir = File.dirname(document_ref.path, 2)
        root = document_ref.metadata["pramana_path"] || File.basename(document_ref.path, ".md")
        work = read_page(workdir, root) or raise ParseError, "#{document_ref.id}: the work page is not held"
        language = language_for(work)
        document = Nabu::Document.new(urn: document_ref.id, language: language, title: title_of(work),
                                      canonical_path: document_ref.path, metadata: work_metadata(workdir, work))
        add_passages(document, workdir, root, language)
        document
      end

      private

      def walk_section(workdir, id, walk)
        return unless walk[:seen].add?(id)

        walk[:ids] << id
        walk[:index] << id
        page = read_page(workdir, id) or return
        page.listings.each do |listing|
          next unless ["Main works", "Contents"].include?(listing.section)

          visit_listing(workdir, listing, walk)
        end
      end

      def visit_listing(workdir, listing, walk)
        kind = self.class.listing_kind(listing)
        if kind == :subsection
          readable = Integer(listing.description[SUBSECTION, 2].delete(","), 10)
          in_scope = CENSUS_SCOPE.any? { |scope| listing.path.start_with?(scope) }
          walk_section(workdir, listing.path, walk) if readable.positive? && in_scope
        elsif walk[:work_seen].add?(listing.path)
          visit_work(workdir, listing, kind, walk)
        end
      end

      def visit_work(workdir, listing, kind, walk)
        return walk[:listed][kind] += 1 unless kind == :work
        return held_elsewhere(listing.path, walk) if HELD_ELSEWHERE.key?(listing.path)

        before = walk[:ids].size
        walk[:index] << listing.path
        page = walk_node(workdir, listing.path, walk, root: true)
        status, why = verdict(page)
        walk[:works] << { path: listing.path, status: status, why: why, pages: walk[:ids].size - before }
      end

      def verdict(page)
        return [:unread, "listed, its page not yet read"] if page.nil?
        return [:taken, nil] if self.class.granted?(page)

        [:outside, "its page carries no permission line (#{page.field('Source').to_s[0, 60]})"]
      end

      def held_elsewhere(path, walk)
        walk[:works] << { path: path, status: :held_elsewhere,
                          why: "held from its own source: #{HELD_ELSEWHERE[path]}" }
      end

      # Adds +id+ and, when held, the pages that continue it; returns the
      # held page (nil when not held). A work page outside the permission
      # is not followed.
      def walk_node(workdir, id, walk, root: false)
        return nil unless walk[:seen].add?(id)

        walk[:ids] << id
        page = read_page(workdir, id) or return nil
        return page if root && !self.class.granted?(page)

        self.class.continuations(page).each { |next_id| walk_node(workdir, next_id, walk) }
        page
      end

      def read_page(workdir, id)
        path = page_path(workdir, id)
        return nil unless File.file?(path)

        @pages ||= {}
        stamp = [path, File.mtime(path), File.size(path)]
        cached = @pages[path]
        return cached[1] if cached && cached[0] == stamp

        page = @parser.parse(SourceRead.utf8_file(path, label: SLUG), expected_path: id)
        @pages[path] = [stamp, page]
        page
      end

      def ledgered_ids(workdir)
        path = File.join(workdir, LEDGER_FILE)
        return Set.new unless File.file?(path)

        ledger = JSON.parse(SourceRead.utf8_file(path, label: "#{SLUG} ledger"))
        Set.new(LEDGER_CLASSES.flat_map { |klass| Array(ledger[klass]) })
      end

      def urn_for(path) = "#{URN_PREFIX}#{path.delete_prefix(PATH_PREFIX)}"

      def work_ref(workdir, root)
        Nabu::DocumentRef.new(source_id: SLUG, id: urn_for(root), path: File.expand_path(page_path(workdir, root)),
                              metadata: { "pramana_path" => root })
      end

      def language_for(page)
        return LANGUAGE_READ[page.path] if LANGUAGE_READ.key?(page.path)

        label = page.field("Language").to_s
        LANGUAGES.fetch(label) { raise ParseError, "#{page.path}: no language code for the label #{label.inspect}" }
      end

      # The IAST title the heading carries in brackets, else the heading.
      def title_of(page)
        heading = page.title.to_s
        heading[/\(([^()]+)\)\z/, 1] || heading
      end

      def work_metadata(workdir, page)
        {
          "pramana_path" => page.path, "heading" => page.title, "names" => page.prose[0],
          "description" => page.prose[1], "language_label" => page.field("Language"),
          "date" => self.class.date(page.field("Date")), "author" => authors(page.field("Author")),
          "extent" => page.field("Extent"), "passages_expected" => expected_passages(page),
          "text_status" => page.field("Text"), "source" => page.field("Source"),
          "category" => CATEGORIES.find { |prefix, _| page.path.start_with?("#{prefix}.") }&.last,
          "gaps" => gaps(workdir, page.path)
        }.compact.reject { |_, value| value.respond_to?(:empty?) && value.empty? }
      end

      # The work page's own count ("383 passages, 18,161 words"): what a
      # complete read yields, passage for passage (every fixture work does).
      def expected_passages(page)
        digits = page.field("Extent").to_s[/\A([\d,]+) passages?/, 1]
        digits && Integer(digits.delete(","), 10)
      end

      def gaps(workdir, root)
        work_pages(workdir, root).reject { |id| File.file?(page_path(workdir, id)) }
      end

      def authors(field)
        return nil if field.nil?

        names = field.scan(/\[([^\]]+)\]\(/).flatten
        names.empty? ? field.split(/,\s*/) : names
      end

      def add_passages(document, workdir, root, language)
        seen = Set.new
        section = nil
        sequence = 0
        work_pages(workdir, root).each do |id|
          page = read_page(workdir, id) or next
          page.passages.each do |passage|
            next unless seen.add?(passage.path)

            tail = passage.path.delete_prefix("#{root}.")
            section = self.class.section_after(section, passage.headings, depth: tail.count("."))
            next if passage.lines.empty?

            sequence += 1
            annotations = { "label" => passage.label, "section" => section }.compact
            document << Nabu::Passage.new(urn: "#{document.urn}:#{tail}", language: language,
                                          text: Nabu::Normalize.nfc(passage.lines.join("\n")), sequence: sequence,
                                          annotations: annotations)
          end
        end
      end

      def stray_files(workdir)
        [PAGES_DIRNAME, REJECTED_DIRNAME].flat_map { |dir| Dir.glob(File.join(workdir, dir, "**", "*")) }
                                         .select { |path| File.file?(path) }
                                         .reject { |path| expected_file?(path) }
                                         .map { |path| path.delete_prefix("#{workdir}/") }.sort
      end

      def expected_file?(path)
        return true if path.include?("/#{ATTIC_DIRNAME}/") || File.basename(path).start_with?(".")
        return true if path.include?("/#{REJECTED_DIRNAME}/") && path.end_with?(".md")

        path.include?("/#{PAGES_DIRNAME}/") && File.basename(path, ".md").match?(PAGE_ID) && path.end_with?(".md")
      end

      def abort_outage!(report)
        ids = report.outage[:ids]
        raise FetchError, "#{SLUG} crawl aborted — upstream outage: #{ids.size} consecutive page(s) " \
                          "failed (#{ids.join(', ')}); nothing ledgered for the run, the next sync resumes here"
      end

      # One GET → an Outcome: :ok (the page asked for, stored), :denied
      # (403/404/410, or a 200 that is not that page), :timeout, or a halt
      # on 429.
      def fetch_page!(workdir, id)
        raise ArgumentError, "#{SLUG}: not a page id: #{id.inspect}" unless id.match?(PAGE_ID)

        response, = Nabu::RedirectFollow.get(format(PAGE_URL, id), http: @http, error: Nabu::FetchError,
                                                                   accept: [200, *DENIED_STATUSES, RATE_LIMITED],
                                                                   headers: request_headers)
        return rate_limited(response) if response.status == RATE_LIMITED
        return outcome(:denied, response) if DENIED_STATUSES.include?(response.status)

        body = SourceRead.utf8(response.body.to_s, label: "#{SLUG} #{id}")
        return outcome(:denied, response) unless body.lines.first.to_s[PramanaPageParser::HEAD, 1] == id

        store!(page_path(workdir, id), body)
        outcome(:ok, response)
      rescue Nabu::ParseError
        outcome(:denied, response) # not UTF-8: not the page asked for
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

      def store!(target, body)
        return if File.file?(target)

        FileUtils.mkdir_p(File.dirname(target))
        File.binwrite("#{target}.tmp", body)
        File.rename("#{target}.tmp", target)
      end

      def page_path(workdir, id) = File.join(workdir, PAGES_DIRNAME, "#{id}.md")

      def crawl_sha(workdir, ledger)
        held = Dir.glob(File.join(workdir, PAGES_DIRNAME, "*.md")).map { |path| File.basename(path, ".md") }.sort
        classes = LEDGER_CLASSES.map { |key| ledger.fetch(key, []).sort }
        Digest::SHA256.hexdigest(JSON.generate([held, *classes]))
      end
    end
  end
end
