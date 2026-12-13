# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "nokogiri"

require_relative "../fetch/zip_fetch"
require_relative "../fetch/wiki_fetch"
require_relative "../redirect_follow"
require_relative "../normalize"
require_relative "../paced_crawl"
require_relative "../zip_reader"
require_relative "source_read"

module Nabu
  module Adapters
    # bokselskap: Bokselskap (bokselskap.no) — the digital library of Det
    # norske språk- og litteraturselskap (NSL, the Norwegian Language and
    # Literature Society), run with the National Library of Norway: about
    # 480 free editions of Norwegian literature from the Middle Ages to the
    # 20th century. Magnus Lagabøte's town law (1276) and the medieval
    # ballads; Absalon Pederssøn Beyer's diary and the 16th-century
    # chronicles; Johan Nordahl Brun and Wessel; Wergeland, Welhaven,
    # Collett, Asbjørnsen and Moe; Bjørnson, Ibsen, Lie, Kielland, Garborg,
    # Skram; Aasen and Vinje in landsmål; Hamsun, Undset, Aukrust and the
    # 20th century — novels, plays, poems, letters, diaries, travel books,
    # folk tales and source texts. The editions come from several partners
    # (the catalogue's publisher field): bokselskap.no's own transcriptions
    # (proofread, no apparatus), NSL's and the National Library's critical
    # editions (introductions, commentary, variant apparatus), Henrik
    # Ibsens skrifter, Ludvig Holbergs skrifter, Bergen Public Library,
    # OsloMet and others. Every edition is encoded in TEI P5; the site
    # serves it as XHTML generated from that TEI.
    #
    # == License (the restricted research class)
    #
    # The site states no public licence (help pages, FAQ and edition pages
    # read 2026-12-10: none names terms of reuse). Use is granted on these
    # terms: the files in a private research library, the editions
    # credited beside every passage, nothing republished →
    # research_private (fixtures in local/ only, never a public surface).
    # bokselskap.no and NSL are credited on every serving surface
    # (MANIFEST credit); each edition's own publisher rides as metadata.
    #
    # == Upstream's delivery grains (census 2026-12-10)
    #
    # - the catalogue, /boker — one page listing every edition as an
    #   li.bok (484 editions) with the catalogue's own fields: author,
    #   title, "Utgitt <year>" (data-utg-ar, the work's publication or —
    #   for the medieval texts — composition year; 0 when unknown, 17
    #   editions), genre (data-sjanger, comma/semicolon lists), literary
    #   period (data-periode, a code into the page's own Periode filter),
    #   publisher (book_publisher), series (data-serie). Kept under
    #   catalog/ as the metadata census.
    # - the LETTER rows of the same page (li.bok.brev, 913): single letters
    #   inside letter editions (/boker/<edition>/brevN) — REJECTED as a
    #   grain: each row links into its edition, whose zip is the document
    #   (no letter edition was among the census samples). Counted off the
    #   catalogue.
    # - the download page, /hjelp_om/nedlastingsside — every edition in four
    #   formats: epub (484), mobi (488), pdf (484) and html (484 zips at
    #   tekster/html/<slug>.zip). The universe is the html list, in the
    #   page's order; kept under catalog/ verbatim.
    # - the HTML ZIP — TAKEN as the document: one XHTML file (the TEI's
    #   own XSLT rendering: div.part / div.chapter / div.uchapter
    #   divisions, div.para paragraphs, div.stanza > div.verseLine verse,
    #   div.sp speeches with span.speaker, div.stage directions,
    #   span.pageRef printed-page marks, the apparatus as sup-linked
    #   endnotes) plus the edition's illustrations (jpg/png members, never
    #   read). Stored verbatim as editions/<slug>.zip.
    # - the EPUB / MOBI / PDF twins — REJECTED: the same text repackaged
    #   for readers (the EPUB sampled is a Sigil/calibre re-cut, one file
    #   per chapter, p.para paragraphs instead of the division classes).
    #   Never fetched; a specimen on disk
    #   (editions/<slug>.epub|.mobi|.pdf) is skipped by rule.
    # - the online reader, /boker/<slug>/<section> — one page per chapter
    #   with site chrome — REJECTED (the zip carries the same text whole).
    #   A specimen on disk (editions/<name>.html) is skipped by rule.
    # - the OPDS catalogue (tekster/opds/root.xml) — a 2012 feed of 80 EPUB
    #   entries, stale; never read.
    #
    # == Reconciliation (census 2026-12-10)
    #
    # The download page lists 484 html zips; the catalogue lists 484
    # editions (+ 913 letter rows). 483 slugs agree exactly; the zip
    # "koren1810" is the catalogue's "koren1810hele" — matched by the
    # unique-prefix rule (.catalogue_entry_for). Expected after the full fetch:
    # held + ledgered = 484.
    #
    # == The fetch (the paced-crawl rail, architecture §19)
    #
    # Every sync re-reads the two census pages (paced like the crawl; a
    # download page listing no zip, or fewer than CENSUS_FLOOR of the held
    # page's, aborts before anything lands). EDITION_CRAWL is one paced GET
    # per zip in the download page's order, SLICE zips a sync (three
    # slices take the 484-zip cone), held = editions/<slug>.zip. robots.txt
    # (re-read 2026-12-10) disallows only /wp-admin/ and names no crawl
    # delay; the lane paces at DELAY = 5 s — at one request a second the
    # host stopped accepting connections after 47 zips (2026-12-10). Ledgered in .bokselskap-crawl.json and
    # never re-asked: 403/404 or a body that is not a zip ("denied"), a zip
    # with no HTML member ("no-html"), a timeout or 5xx after the retries
    # ("timeout-stuck" / "server-error"). A held zip is never re-fetched:
    # to take a revised edition, delete its zip.
    #
    # == Documents and passages
    #
    #   urn:nabu:bokselskap:<slug>                  e.g. …:arne
    #   urn:nabu:bokselskap:<slug>:<division>.<k>   e.g. …:arne:2.3
    #
    # <division> is the 1-based position of a top-level division of the
    # body (each div.part / div.chapter / div.uchapter, and each run of
    # loose blocks between them — a poem cycle's opening stanzas), counted
    # whether its text is kept or not, so a change to the editorial rule
    # never renumbers the text; <k> is the passage's ordinal inside it.
    # Passage = one leaf block: a paragraph (div.para and its kin), a verse
    # line (div.verseLine), a heading (h1–h6, div.head*), a stage
    # direction, a cast-list item, a list item, a table row (cells joined
    # " | "). In a speech (div.sp) every line or paragraph carries
    # "speaker" (span.speaker verbatim), and the loose stage direction
    # beside the speaker (span.stageSpeaker) is its own passage, type
    # stage. Text = the block's text with whitespace collapsed, otherwise
    # VERBATIM: the edition's spelling, the diplomatic transcription's own
    # marks (the "/" line ends, brackets, folio marks of the medieval
    # law), italic expansions joined into their words.
    #
    # Annotations: "division" (the division's heading), "page" (the
    # printed page the passage starts on, from span.pageRef — the critical
    # editions carry it), "speaker", "type" (head / verse / stage / cast /
    # item / row; plain paragraphs carry none).
    #
    # == Dropped layers (declared)
    #
    # - Book furniture: the download header (div.titleOfView — its
    #   edition statement rides as metadata), the title page
    #   (div.titlePageMain — title, author and date ride as metadata), the
    #   contents lists (ol.contents), the closing credit line and every
    #   classless top-level div (the endnotes).
    # - The apparatus: the sup-linked markers (k = commentary, v =
    #   variants, n = editor's notes) are deleted from the text, and their
    #   endnote targets are not read — the edition's editorial layer, not
    #   the work.
    # - The EDITORIAL DIVISIONS of a critical edition: in an edition whose
    #   text carries a commentary or variant apparatus (any sup link to a
    #   #to<x> target other than the editor's notes #ton), a top-level
    #   division with no such link is the editors' own matter —
    #   introductions, textual accounts, word explanations, bibliographies
    #   (Kransen 2020: the foreword, twelve essays, the work history and
    #   the textual account before the novel, the glossary and the
    #   bibliography after it). It mints nothing; its heading is listed in
    #   metadata "editorial_divisions". An edition WITHOUT that apparatus
    #   keeps every division (the rule cannot tell an unannotated
    #   introduction from the work, and does not guess).
    # - Illustrations: a block holding an image (the covers, the
    #   manuscript pages) with its caption; the zip's image members are
    #   counted ("images") and never read.
    # - Typography: italics, small caps, strike-through flatten to text.
    #
    # == Language (deliberately coarse)
    #
    # nor (codemap → no) on every edition. Nothing upstream names a
    # language form: the catalogue has no such field, the XHTML carries no
    # lang attribute, and the one EPUB twin read (Arne) says dc:language
    # "no". So no finer claim is made: the medieval texts dated before
    # 1525 (seven, the laws among them) stage onto no:old / no:mid by the
    # registry's bands; all later — the Danish written norm of the union centuries, riksmål and
    # bokmål, landsmål and nynorsk alike — stays on the bare macrolanguage
    # until the registry holds nodes for them (the posture names the
    # candidates). The exception: the catalogue also holds the Nidaros
    # liturgical books (Missale Nidrosiense 1519, Breviarium
    # Nidrosiense), Latin by their titles and text — those two editions
    # carry lat (LATIN_EDITIONS), and the per-source override puts them on
    # the Ecclesiastical register lat/ecc (no date-band stage: the
    # Missale's 1519 would otherwise read as lat:ren).
    #
    # == Mined axes
    #
    # - date — the catalogue's "Utgitt" year (the first publication; the
    #   composition year for the medieval texts) → a one-year envelope, no
    #   class; when the catalogue says 0, the title page's own docDate if it
    #   is a year. Undated otherwise (the ballad volumes).
    # - kind — the catalogue genre labels, normalized to the page's own
    #   filter labels, as the "genre" facet (config/kind_map.yml folds it).
    # - author, publisher, period (the page's filter label), series → raw
    #   and facets; the edition statement, ISBNs and source edition ride
    #   raw in "edition_statement".
    # - places — no catalogue field names a place: unplaced (declared).
    class Bokselskap < Nabu::Adapter
      SLUG = "bokselskap"
      BASE_URL = "https://www.bokselskap.no"
      CATALOGUE_URL = "#{BASE_URL}/boker".freeze
      DOWNLOADS_URL = "#{BASE_URL}/hjelp_om/nedlastingsside".freeze
      ZIP_URL = "#{BASE_URL}/wp-content/themes/bokselskap2/tekster/html/%s.zip".freeze
      EDITION_URL = "#{BASE_URL}/boker/%s".freeze
      URN_PREFIX = "urn:nabu:bokselskap:"
      LANGUAGE = "nor"
      # The two editions that are not Norwegian at all: the Nidaros liturgical
      # books, Missale Nidrosiense and Breviarium Nidrosiense (zips missale and
      # breviarium; catalogue pages /boker/missale and /boker/breviarium),
      # Latin by their titles and text. Their lect rides the per-source
      # lat → lat/ecc override (config/lect_overrides.yml).
      LATIN_EDITIONS = %w[missale breviarium].to_set.freeze

      CATALOG_DIRNAME = "catalog"
      CATALOGUE_FILE = "boker.html"
      DOWNLOADS_FILE = "nedlastingsside.html"
      EDITIONS_DIRNAME = "editions"
      LEDGER_FILE = ".bokselskap-crawl.json"

      # const: crawl politeness pause, not a corpus claim — robots.txt names
      # no crawl delay, but the first real fetch at one request a second was
      # cut off by the host after 47 zips (connections refused for minutes,
      # 2026-12-10): one request every five seconds.
      DELAY = 5.0
      # 200 zips a slice, about 20 minutes paced: the 484-zip census takes
      # three syncs, each resuming where the last stopped.
      SLICE = 200
      TIMEOUT_ATTEMPTS = 3
      TIMEOUT_BACKOFF = 5.0
      OUTAGE_RUN = 3
      STUCK = "timeout-stuck"
      SERVER_ERROR = "server-error"
      NO_HTML = "no-html"
      # A re-read download page listing fewer zips than this share of the
      # held page's is a broken page, never a catalogue that shrank.
      CENSUS_FLOOR = 0.9
      # The edition lane's declared schedule: a one-shot cone in three
      # slices; later syncs ask only for new zips. SUSPENDED: the first
      # real fetch (2026-12-10) took 47 zips, then the host refused every
      # IPv4 connection from the crawling address and still did a quarter
      # of an hour later — a block, respected as one. The 47 held zips
      # parse; the rest waits for a route the publisher chooses.
      EDITION_CRAWL = Nabu::PacedCrawl::Spec.new(
        name: "editions", ledger_file: LEDGER_FILE,
        classes: { denied: "denied", empty: NO_HTML, timeout: STUCK },
        subclasses: { timeout: [SERVER_ERROR] },
        delay: DELAY, slice: SLICE, timeout_attempts: TIMEOUT_ATTEMPTS, timeout_backoff: TIMEOUT_BACKOFF,
        outage_statuses: [:timeout], outage_run: OUTAGE_RUN,
        schedule: Nabu::PacedCrawl::Schedule.new(cadence: :per_phase, slices_per_phase: 3, stop_after_zero_slices: 1,
                                                 suspended: "the host blocked the crawling address after 47 archives")
      )
      LEDGER_CLASSES = EDITION_CRAWL.class_names.freeze
      DENIED_STATUSES = [403, 404, 410].freeze
      SERVER_ERRORS = (500..599).to_a.freeze
      TIMEOUT_PATTERN = /transport error for .*(timeout|timed out|execution expired)/i

      ZIP_LINK = %r{tekster/html/([A-Za-z0-9._-]+)\.zip\z}
      EDITION_LINK = %r{\Ahttps?://www\.bokselskap\.no/boker/([^/?#]+)/?\z}
      TWIN_FILE = /\.(?:epub|mobi|pdf)\z/i
      READER_FILE = /\.html?\z/i
      HTML_MEMBER = /\.x?html?\z/in
      IMAGE_MEMBER = /\.(?:jpe?g|png|gif|svg)\z/in
      ZIP_MAGIC = "PK\x03\x04".b

      CREDIT = "Bokselskap (bokselskap.no) — Det norske språk- og litteraturselskap and its partners " \
               "(#{BASE_URL})".freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Bokselskap — digital editions of Norwegian literature (Det norske språk- og litteraturselskap)",
        license: "Research use on granted terms (no public licence stated): the edition files in a private " \
                 "research library, the editions credited beside every passage, nothing republished. " \
                 "Credit bokselskap.no, Det norske språk- og litteraturselskap and each edition's publisher",
        license_class: "research_private",
        upstream_url: BASE_URL,
        parser_family: "bokselskap-xhtml",
        credit: CREDIT
      )

      # One catalogue row: the edition's slug and the catalogue's fields.
      Entry = Data.define(:slug, :title, :author, :year, :genres, :period, :publisher, :series)
      # One html zip on the download page.
      Download = Data.define(:slug, :author, :title)
      # The two census pages, parsed.
      Census = Data.define(:downloads, :entries, :letters, :twins)

      # Block elements: a block with no block child is a passage (leaf).
      BLOCKS = %w[div p blockquote ul ol li table tbody thead tfoot tr dl dt dd center pre
                  h1 h2 h3 h4 h5 h6].to_set.freeze
      HEADINGS = %w[h1 h2 h3 h4 h5 h6].to_set.freeze
      DIVISIONS = %w[part chapter uchapter].to_set.freeze
      FURNITURE = %w[titleOfView titlePageMain].to_set.freeze
      STAGE_CLASSES = %w[stage stageSp set].to_set.freeze
      APPARATUS_REF = /\A#to(?!n\d)[a-z]+\d+\z/

      def self.manifest = MANIFEST

      # The edition's language code by its zip slug (see LATIN_EDITIONS).
      def self.edition_language(slug) = LATIN_EDITIONS.include?(slug) ? "lat" : LANGUAGE

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "bokselskap download page", zip_url: DOWNLOADS_URL, metadata_url: nil,
          state_subdir: "", liveness_only: true
        )]
      end

      # -- the census pages (class methods: pure functions of the HTML) ------

      # The download page → [Download], the page's order, one per html zip.
      def self.downloads(html)
        Nokogiri::HTML(html).css("li").filter_map do |li|
          link = li.css("a[href]").find { |a| a["href"].match?(ZIP_LINK) } or next
          slug = link["href"][ZIP_LINK, 1]
          author = li.children.take_while { |node| node != link }.map(&:text).join
          author = author.sub(/:\s*\z/, "").gsub(/[[:space:]]+/, " ").strip
          Download.new(slug: slug, author: author.empty? ? nil : author,
                       title: link.text.gsub(/[[:space:]]+/, " ").strip)
        end.uniq(&:slug)
      end

      # The download page's other formats: {"epub" => n, "mobi" => n, "pdf" => n}.
      def self.twin_counts(html)
        Nokogiri::HTML(html).css("a[href]").each_with_object(Hash.new(0)) do |a, tally|
          format = a["href"][%r{tekster/(epub|mobi|pdf)/[^/]+\.\1\z}, 1]
          tally[format] += 1 if format
        end
      end

      # The catalogue → {slug => Entry} (editions) and the letter-row count.
      def self.catalogue(html)
        doc = Nokogiri::HTML(html)
        genres = genre_labels(doc)
        periods = option_labels(doc, "periode")
        entries = {}
        letters = 0
        doc.css("li.bok").each do |li|
          if li["class"].to_s.split.include?("brev")
            letters += 1
            next
          end
          link = li.at_css("a.bok_lenke") or next
          slug = link["href"].to_s[EDITION_LINK, 1] or next
          entries[slug] ||= catalogue_entry(item: li, slug: slug, genres: genres, periods: periods)
        end
        [entries, letters]
      end

      def self.catalogue_entry(item:, slug:, genres:, periods:)
        year = item["data-utg-ar"].to_s.strip
        Entry.new(
          slug: slug,
          title: clean(item.at_css(".book_title")&.text),
          author: clean(item["data-forfatter"]),
          year: year.match?(/\A\d{3,4}\z/) && year.to_i.positive? ? year.to_i : nil,
          genres: item["data-sjanger"].to_s.split(/[,;]/).filter_map { |g| genre_label(g, genres) }.uniq,
          period: periods[item["data-periode"].to_s.strip],
          publisher: clean(item.at_css(".book_publisher")&.text),
          series: clean(item["data-serie"])
        )
      end
      private_class_method :catalogue_entry

      # The Sjanger filter's labels keyed by every spelling the rows use:
      # the option value ("Dagbøker"), its data-sjanger ("salmer_sang") and
      # the label itself ("Dagbøker/memoarer"), all downcased.
      def self.genre_labels(doc)
        doc.css("select[name='sjanger'] option").each_with_object({}) do |option, map|
          label = clean(option.text) or next
          next if option["value"] == "0"

          [option["value"], option["data-sjanger"], label].compact.each { |key| map[key.strip.downcase] = label }
        end
      end

      def self.option_labels(doc, name)
        doc.css("select[name='#{name}'] option").each_with_object({}) do |option, map|
          map[option["value"].to_s.strip] = clean(option.text) unless option["value"] == "0"
        end
      end

      def self.genre_label(raw, labels)
        value = clean(raw) or return nil
        labels.fetch(value.downcase) { value.sub(/\A\p{Ll}/, &:upcase) }
      end

      def self.clean(value)
        text = value.to_s.gsub(/[[:space:]]+/, " ").strip
        text.empty? ? nil : Normalize.nfc(text)
      end

      # The catalogue row for a zip slug: the exact slug, else the ONE
      # catalogue slug that extends it (koren1810 → koren1810hele).
      def self.catalogue_entry_for(slug, entries)
        return entries[slug] if entries.key?(slug)

        candidates = entries.keys.select { |key| key.start_with?(slug) }
        candidates.size == 1 ? entries[candidates.first] : nil
      end

      def initialize(delay: DELAY, slice: SLICE, only: nil, http: Nabu::ZipFetch.default_http,
                     timeout_backoff: TIMEOUT_BACKOFF, sleeper: ->(seconds) { sleep(seconds) },
                     user_agent: Nabu::WikiFetch::USER_AGENT)
        super()
        @delay = delay
        @slice = slice
        @only = only&.map(&:to_s)
        @http = http
        @timeout_backoff = timeout_backoff
        @sleeper = sleeper
        @user_agent = user_agent
      end

      # -- fetch -------------------------------------------------------------

      # +force+ is part of the fetch interface; nothing here ever deletes.
      def fetch(workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
        FileUtils.mkdir_p(workdir)
        census_note = refresh_census!(workdir, progress)
        crawl = edition_crawl(workdir, progress: progress)
        report = crawl.slice!
        lines = report.lines
        lines.each { |line| progress&.call("#{line}\n") }
        abort_outage!(report) if report.outage_aborted?
        Nabu::FetchReport.new(sha: crawl_sha(workdir, crawl.ledger), fetched_at: Time.now,
                              notes: ([census_note] + lines).join("; "))
      end

      # The chain runner's seam (rake crawl:chain): the one paced lane.
      def paced_crawls(workdir, progress: nil)
        { EDITION_CRAWL.name => edition_crawl(workdir, progress: progress) }
      end

      # The crawl-list hook (PacedCrawl.seeds_census?): a crawl started on a
      # never-synced tree fetches the two census pages first (paced and
      # defended as #fetch does); a held census is left to the syncs. The
      # census note, or nil when it was held.
      def ensure_crawl_census!(workdir, progress: nil)
        return nil if census(workdir)

        FileUtils.mkdir_p(workdir)
        refresh_census!(workdir, progress)
      end

      # The edition lane over +workdir+: the held download page's zips in
      # order (narrowed by +only+), held = editions/<slug>.zip.
      def edition_crawl(workdir, progress: nil)
        Nabu::PacedCrawl::Engine.new(
          spec: EDITION_CRAWL.with(delay: @delay, slice: @slice, timeout_backoff: @timeout_backoff),
          dir: workdir, progress: progress, sleeper: @sleeper,
          universe: -> { universe(workdir) },
          held: ->(slug) { File.file?(zip_path(workdir, slug)) },
          fetch_one: ->(slug) { fetch_edition!(workdir, slug) }
        )
      end

      # The held census, read offline; nil when catalog/ lacks the download page.
      def census(workdir)
        downloads_path = catalog_path(workdir, DOWNLOADS_FILE)
        return nil unless File.file?(downloads_path)

        html = SourceRead.utf8_file(downloads_path, label: "#{SLUG} download page")
        catalogue_path = catalog_path(workdir, CATALOGUE_FILE)
        entries, letters = if File.file?(catalogue_path)
                             self.class.catalogue(SourceRead.utf8_file(catalogue_path, label: "#{SLUG} catalogue"))
                           else
                             [{}, 0]
                           end
        Census.new(downloads: self.class.downloads(html), entries: entries, letters: letters,
                   twins: self.class.twin_counts(html))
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
        zip = read_zip(document_ref.path)
        members = zip.entries.select { |entry| entry.name.match?(HTML_MEMBER) }.sort_by(&:name)
        raise ParseError, "#{document_ref.path}: the zip holds no HTML member" if members.empty?

        edition = Edition.new
        members.each do |member|
          html = SourceRead.utf8_member(zip, member, label: document_ref.path)
          edition.read!(html, member.name.b.dup.force_encoding(Encoding::UTF_8).scrub)
        end
        meta = document_metadata(document_ref.metadata, edition, zip)
        language = self.class.edition_language(document_ref.id.delete_prefix(URN_PREFIX))
        document = Nabu::Document.new(
          urn: document_ref.id, language: language, canonical_path: document_ref.path,
          title: meta.delete("display_title"), metadata: meta
        )
        edition.passages.each do |passage|
          document << Nabu::Passage.new(
            urn: "#{document_ref.id}:#{passage[:division]}.#{passage[:k]}", language: language,
            text: SourceRead.nfc(passage[:text], language: language, source: SLUG),
            sequence: document.size + 1, annotations: passage[:annotations]
          )
        end
        raise ParseError, "#{document_ref.path}: no passage carries text" if document.empty?

        document
      end

      # One edition's XHTML read into passages (the walk the class comment
      # describes). Each member file continues the division count.
      class Edition
        attr_reader :passages, :editorial, :illustrations, :xml_errors, :statement, :title_page

        def initialize
          @passages = []
          @editorial = []
          @illustrations = 0
          @xml_errors = 0
          @statement = nil
          @title_page = {}
          @apparatus = false
          @division = 0
          @k = 0
          @page = nil
        end

        # Does the edition's text carry a commentary/variant apparatus?
        def apparatus? = @apparatus

        def read!(html, name)
          doc = Nokogiri::XML(html)
          @xml_errors += doc.errors.size
          doc.remove_namespaces!
          body = doc.at_xpath("//body") or raise Nabu::ParseError, "#{name}: no <body>"
          apparatus = refs_apparatus?(body)
          @apparatus ||= apparatus
          loose = false
          body.element_children.each do |node|
            if furniture?(node)
              header!(node)
              next
            end
            next unless BLOCKS.include?(node.name.downcase)

            if DIVISIONS.include?(node["class"])
              loose = false
              division!(node, apparatus)
            else
              unless loose
                @division += 1
                @k = 0
                loose = true
              end
              walk(node, heading: nil)
            end
          end
        end

        private

        def refs_apparatus?(node)
          node.xpath(".//a[@href]").any? { |a| a["href"].match?(APPARATUS_REF) }
        end

        # Top-level book furniture: the header, the title page, and every
        # classless div (the endnotes, the closing credit).
        def furniture?(node)
          name = node.name.downcase
          return true if %w[hr br b script style].include?(name)
          return true if FURNITURE.include?(node["class"])

          name == "div" && node["class"].to_s.strip.empty?
        end

        def header!(node)
          case node["class"]
          when "titleOfView" then @statement ||= text_of(node)
          when "titlePageMain"
            { "author" => ".docAuthor", "title" => ".titlePartMain", "subtitle" => ".titlePartSub",
              "date" => ".docDate" }.each do |key, selector|
              value = node.at_css(selector)&.then { |el| text_of(el) }
              @title_page[key] ||= value if value && !value.empty?
            end
          end
        end

        def division!(node, apparatus)
          @division += 1
          @k = 0
          heading = heading_of(node)
          if apparatus && !refs_apparatus?(node)
            @editorial << (heading || "division #{@division}") if substantive?(node)
            return
          end

          walk(node, heading: heading)
        end

        # Text outside a contents list (a contents-only division is no
        # editorial matter, just the edition's table of contents).
        def substantive?(node)
          node.xpath(".//text()[not(ancestor::ol[@class='contents'])]").any? { |text| !text.text.strip.empty? }
        end

        def heading_of(node)
          head = node.at_xpath("./*[self::h1 or self::h2 or self::h3 or self::h4]") ||
                 node.at_xpath("./div[starts-with(@class, 'head')]")
          head && text_of(head).then { |text| text.empty? ? nil : text }
        end

        # Walk a block: a leaf mints one passage; a container mints its
        # loose inline runs (the speech's stage direction) and recurses.
        def walk(node, heading:, speaker: nil)
          return if skip_block?(node)

          if node["class"] == "sp"
            speaker = node.xpath("./span[@class='speaker']").map { |span| text_of(span) }.join(" ").strip
            speaker = nil if speaker.empty?
          end
          return leaf!(node, heading: heading, speaker: speaker) unless container?(node)

          run = []
          node.children.each do |child|
            if child.element? && BLOCKS.include?(child.name.downcase)
              inline_run!(run, heading: heading, speaker: speaker)
              run = []
              walk(child, heading: heading, speaker: speaker)
            else
              run << child
            end
          end
          inline_run!(run, heading: heading, speaker: speaker)
        end

        def skip_block?(node) = node.name.downcase == "ol" && node["class"] == "contents"

        # A verse line is always one passage: a long line the edition
        # breaks (text, <br/>, the indented rest in a nested div) stays whole.
        def container?(node)
          return false if node["class"] == "verseLine"

          node.element_children.any? { |child| BLOCKS.include?(child.name.downcase) }
        end

        # A leaf holding an image is an illustration with its caption.
        def leaf!(node, heading:, speaker:)
          if node.at_xpath(".//img")
            @illustrations += 1
            return
          end

          page = @page
          text, opening = node.name.downcase == "tr" ? row_text(node) : inline_text([node])
          emit!(text, page: opening || page, heading: heading, speaker: speaker, type: type_of(node))
        end

        def inline_run!(nodes, heading:, speaker:)
          return if nodes.empty?

          page = @page
          stage = nodes.any? { |n| n.element? && n["class"] == "stageSpeaker" }
          text, opening = inline_text(nodes)
          emit!(text, page: opening || page, heading: heading, speaker: speaker, type: stage ? "stage" : nil)
        end

        def emit!(text, page:, heading:, speaker:, type:)
          return if text.empty?

          @k += 1
          @passages << {
            division: @division, k: @k, text: text,
            annotations: { "division" => heading, "page" => page, "speaker" => speaker, "type" => type }.compact
          }
        end

        def type_of(node)
          name = node.name.downcase
          klass = node["class"].to_s
          return "head" if HEADINGS.include?(name) || klass.start_with?("head")
          return "verse" if klass == "verseLine"
          return "stage" if STAGE_CLASSES.include?(klass)
          return "cast" if klass == "castItem"
          return "item" if name == "li"

          "row" if name == "tr"
        end

        def row_text(node)
          cells = node.element_children.map { |cell| inline_text([cell]).first }.reject(&:empty?)
          [cells.join(" | "), nil]
        end

        # The text of inline +nodes+ → [text, page] where page is the
        # pageRef that opens the passage (before any text), if one does;
        # a pageRef further in moves the running page for what follows.
        def inline_text(nodes)
          buffer = +""
          opening = nil
          collect = lambda do |node|
            if node.text? || node.cdata?
              buffer << node.text
            elsif node.element?
              name = node.name.downcase
              klass = node["class"]
              if klass == "pageRef"
                page = node.text.gsub(/[\[\][:space:]]/, "")
                opening = page if buffer.strip.empty?
                @page = page unless page.empty?
              elsif name == "br"
                buffer << " "
              elsif !(%w[sup img script style].include?(name) || klass == "speaker")
                node.children.each { |child| collect.call(child) }
              end
            end
          end
          nodes.each { |node| collect.call(node) }
          [buffer.gsub(/[[:space:]]+/, " ").strip, opening && !opening.empty? ? opening : nil]
        end

        # A heading's or header's text, <br/> a space (the title page
        # breaks "bokselskap.no<br/>Oslo 2023").
        def text_of(node)
          node.xpath(".//text() | .//br").map { |n| n.text? ? n.text : " " }.join.gsub(/[[:space:]]+/, " ").strip
        end
      end

      private

      # -- census ------------------------------------------------------------

      # GET both census pages (paced), defend the download page, land both.
      def refresh_census!(workdir, progress)
        downloads_html = census_get!(DOWNLOADS_URL, progress, first: true)
        listed = self.class.downloads(downloads_html)
        raise FetchError, "#{SLUG}: the download page lists no html zip — a reshaped or maintenance page" if
          listed.empty?

        held = census(workdir)&.downloads&.size
        if held && listed.size < (held * CENSUS_FLOOR).floor
          raise FetchError, "#{SLUG}: the download page lists #{listed.size} html zips against #{held} held — " \
                            "a truncated page, nothing written"
        end
        catalogue_html = census_get!(CATALOGUE_URL, progress, first: false)
        entries, letters = self.class.catalogue(catalogue_html)
        raise FetchError, "#{SLUG}: the catalogue lists no edition — a reshaped or maintenance page" if entries.empty?

        write_atomic!(catalog_path(workdir, DOWNLOADS_FILE), downloads_html)
        write_atomic!(catalog_path(workdir, CATALOGUE_FILE), catalogue_html)
        twins = self.class.twin_counts(downloads_html)
        unmatched = listed.count { |d| self.class.catalogue_entry_for(d.slug, entries).nil? }
        "census #{listed.size} html zips (+ #{twins.sort.map { |f, n| "#{n} #{f}" }.join(', ')} twins, never " \
          "fetched); catalogue #{entries.size} editions + #{letters} letter rows (rejected grain); " \
          "#{unmatched} zip(s) without a catalogue row"
      end

      def census_get!(url, progress, first:)
        @sleeper.call(@delay) if !first && @delay.positive?
        progress&.call("#{SLUG} census: #{url}\n")
        response, = Nabu::RedirectFollow.get(url, http: @http, error: Nabu::FetchError,
                                                  headers: { "User-Agent" => @user_agent })
        response.body.to_s.dup.force_encoding(Encoding::UTF_8)
      end

      def universe(workdir)
        slugs = census(workdir)&.downloads&.map(&:slug) || []
        @only ? slugs & @only : slugs
      end

      # -- the crawl ---------------------------------------------------------

      def abort_outage!(report)
        ids = report.outage[:ids]
        raise FetchError, "#{SLUG} crawl aborted — upstream outage: #{ids.size} consecutive edition(s) failed " \
                          "(#{ids.join(', ')}); nothing ledgered for the run, the next sync resumes here"
      end

      # One GET → a PacedCrawl::Outcome: :ok (the zip held), :denied (a
      # refusal, or a body that is not a zip), :empty (a zip with no HTML
      # member), :timeout (transport timeout, or a 5xx — server-error).
      def fetch_edition!(workdir, slug)
        response, = Nabu::RedirectFollow.get(
          format(ZIP_URL, slug), http: @http, error: Nabu::FetchError,
                                 accept: [200, *DENIED_STATUSES, *SERVER_ERRORS],
                                 headers: { "User-Agent" => @user_agent }
        )
        return outcome(:denied, response) if DENIED_STATUSES.include?(response.status)
        return outcome(:timeout, response, ledger_class: SERVER_ERROR) if SERVER_ERRORS.include?(response.status)

        body = response.body.to_s.b
        verdict = zip_verdict(body)
        store!(zip_path(workdir, slug), body) if verdict == :ok
        outcome(verdict, response)
      rescue Nabu::FetchError => e
        raise unless e.message.match?(TIMEOUT_PATTERN)

        Nabu::PacedCrawl::Outcome.new(status: :timeout, evidence: { body_head: Nabu::PacedCrawl.body_head(e.message) })
      end

      def zip_verdict(body)
        return :denied unless body.start_with?(ZIP_MAGIC)

        Nabu::ZipReader.new(body).entries.any? { |entry| entry.name.match?(HTML_MEMBER) } ? :ok : :empty
      rescue Nabu::ZipReader::Error
        :denied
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

      def catalog_path(workdir, name) = File.join(workdir, CATALOG_DIRNAME, name)

      def zip_path(workdir, slug) = File.join(workdir, EDITIONS_DIRNAME, "#{slug}.zip")

      # The crawl identity: the held zips' bytes and the ledgered classes
      # (the census pages carry dates and counters — metadata, not text).
      def crawl_sha(workdir, ledger)
        zips = Dir.glob(File.join(workdir, EDITIONS_DIRNAME, "*.zip")).map do |path|
          [File.basename(path), Digest::SHA256.file(path).hexdigest]
        end
        classes = LEDGER_CLASSES.map { |key| ledger.fetch(key, []).sort }
        Digest::SHA256.hexdigest(JSON.generate([zips.sort, *classes]))
      end

      # -- discovery ---------------------------------------------------------

      def scan(workdir)
        refs = []
        skipped = []
        unrecognized = []
        held = census(workdir)
        Dir.glob(File.join(workdir, EDITIONS_DIRNAME, "*")).each do |path|
          next unless File.file?(path)

          name = File.basename(path)
          if name.end_with?(".zip")
            slug = name.delete_suffix(".zip")
            refs << Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{slug}", path: File.expand_path(path),
                                          metadata: ref_metadata(slug, held))
          elsif name.match?(TWIN_FILE)
            skipped << "#{EDITIONS_DIRNAME}/#{name}: an EPUB/MOBI/PDF twin of an html edition — rejected grain, " \
                       "skipped by rule"
          elsif name.match?(READER_FILE)
            skipped << "#{EDITIONS_DIRNAME}/#{name}: an online-reader page (one section with site chrome) — " \
                       "rejected grain, skipped by rule"
          elsif !name.start_with?(".")
            unrecognized << "#{EDITIONS_DIRNAME}/#{name}: not an edition zip"
          end
        end
        unrecognized << "#{CATALOG_DIRNAME}/#{DOWNLOADS_FILE} absent — the census was never fetched" if
          held.nil? && refs.any?
        { refs: refs, skipped: skipped, unrecognized: unrecognized + stray_files(workdir) }
      end

      # Files outside editions/ and the two census pages (dotfiles — the
      # ledger — the attic and a README excepted).
      def stray_files(workdir)
        census_pages = [CATALOGUE_FILE, DOWNLOADS_FILE].map { |name| catalog_path(workdir, name) }
        Dir.glob(File.join(workdir, "**", "*"))
           .select { |path| File.file?(path) }
           .reject { |path| path.include?("/#{ATTIC_DIRNAME}/") || File.basename(path).start_with?(".") }
           .reject { |path| path.start_with?(File.join(workdir, EDITIONS_DIRNAME, "")) }
           .reject { |path| census_pages.include?(path) || File.basename(path).casecmp?("readme.md") }
           .map { |path| "#{path.delete_prefix("#{workdir}/")}: non-corpus file" }
      end

      def ref_metadata(slug, held)
        download = held&.downloads&.find { |d| d.slug == slug }
        entry = held && self.class.catalogue_entry_for(slug, held.entries)
        {
          "slug" => slug, "catalogue_slug" => (entry.slug if entry && entry.slug != slug),
          "title" => entry&.title || download&.title, "author" => entry&.author || download&.author,
          "year" => entry&.year, "genres" => entry&.genres.then { |g| g.nil? || g.empty? ? nil : g },
          "period" => entry&.period, "publisher" => entry&.publisher, "series" => entry&.series,
          "catalogued" => !entry.nil?
        }.compact
      end

      # -- parse internals ---------------------------------------------------

      def read_zip(path)
        SourceRead.zip_file(path)
      rescue Nabu::ZipReader::Error, SystemCallError => e
        raise ParseError, "#{path}: unreadable edition zip: #{e.message}"
      end

      def document_metadata(ref_meta, edition, zip)
        slug = ref_meta.fetch("slug")
        title_page = edition.title_page
        title = ref_meta["title"] || title_page["title"] || slug
        author = ref_meta["author"] || title_page["author"]
        images = zip.entries.count { |entry| entry.name.match?(IMAGE_MEMBER) }
        {
          "slug" => slug, "catalogue_slug" => ref_meta["catalogue_slug"], "author" => author,
          "authors" => author&.split(/\s*,\s*/)&.reject(&:empty?),
          "date" => date_for(ref_meta["year"], title_page["date"]),
          "year" => ref_meta["year"], "title_page_date" => title_page["date"],
          "subtitle" => title_page["subtitle"], "genres" => ref_meta["genres"], "period" => ref_meta["period"],
          "publisher" => ref_meta["publisher"], "series" => ref_meta["series"],
          "edition_statement" => edition.statement&.then { |s| Normalize.nfc(s) },
          "apparatus" => edition.apparatus? || nil,
          "editorial_divisions" => edition.editorial.empty? ? nil : edition.editorial.map { |h| Normalize.nfc(h) },
          "illustrations" => edition.illustrations.zero? ? nil : edition.illustrations,
          "images" => images.zero? ? nil : images,
          "xml_errors" => edition.xml_errors.zero? ? nil : edition.xml_errors,
          "catalogued" => ref_meta["catalogued"],
          "source_url" => format(EDITION_URL, ref_meta["catalogue_slug"] || slug),
          "display_title" => Normalize.nfc(title),
          "facets" => facets(ref_meta, author)
        }.compact
      end

      # The catalogue year, else a year-shaped title-page date.
      def date_for(year, title_page_date)
        year ||= title_page_date.to_s[/\A(\d{4})\z/, 1]&.to_i
        return nil unless year

        { "not_before" => year, "not_after" => year, "raw" => year.to_s }
      end

      def facets(meta, author)
        facets = {}
        facets["genre"] = { "values" => meta["genres"] } if meta["genres"]
        authors = author&.split(/\s*,\s*/)&.reject(&:empty?)
        facets["author"] = { "values" => authors } if authors&.any?
        facets["publisher"] = { "value" => meta["publisher"] } if meta["publisher"]
        facets["period"] = { "value" => meta["period"] } if meta["period"]
        facets["series"] = { "value" => meta["series"] } if meta["series"]
        facets.empty? ? nil : facets
      end
    end
  end
end
