# frozen_string_literal: true

require "nokogiri"

require_relative "../manual_drop"
require_relative "../normalize"
require_relative "../zip_reader"
require_relative "bokselskap_files"
require_relative "bokselskap_tei_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # bokselskap: Bokselskap (bokselskap.no) — the digital library of Det
    # norske språk- og litteraturselskap (NSL, the Norwegian Language and
    # Literature Society), run with the National Library of Norway: about
    # 480 free editions of Norwegian literature from the Middle Ages to the
    # 20th century. Absalon Pederssøn Beyer's diary and the 16th-century
    # chronicles; the medieval ballads; Johan Nordahl Brun and Wessel;
    # Wergeland, Welhaven, Collett, Asbjørnsen and Moe; Bjørnson, Ibsen,
    # Lie, Kielland, Garborg, Skram; Aasen and Vinje in landsmål; Hamsun,
    # Undset, Aukrust, Grieg and the 20th century — novels, plays, poems,
    # letters, diaries, travel books, folk tales and source texts. The
    # editions come from several partners (the catalogue's publisher
    # field): bokselskap.no's own transcriptions (proofread, no apparatus),
    # NSL's and the National Library's critical editions (introductions,
    # commentary, variant apparatus), Henrik Ibsens skrifter, Ludvig
    # Holbergs skrifter, Bergen Public Library, OsloMet and others. Every
    # edition is encoded in TEI P5 — the files the site's pages are made
    # from.
    #
    # == License (the restricted research class)
    #
    # The site states no public licence. Use is granted on these terms:
    # the files in a private research library, the editions credited beside
    # every passage, nothing republished → research_private (fixtures in
    # local/ only, never a public surface). The publisher's XML files are
    # given for that use by email, 2026-12-15 (MANIFEST). bokselskap.no and
    # NSL are credited on every serving surface (MANIFEST credit); each
    # edition's own publisher rides as metadata.
    #
    # == Acquisition (ManualDrop — docs/manual/bokselskap.md)
    #
    # The publisher's own archives of TEI files ARE the canonical asset:
    # `nabu sync bokselskap` takes them from incoming/bokselskap/ (ARCHIVE,
    # the first of 2026-12-15, required; SECOND_ARCHIVE, the editions it
    # lacked, sent 2026-12-22, optional — it drops beside the held first),
    # validates each (zip magic + at least one member the file table
    # names), moves it into canonical/bokselskap/ with its sha stamped in
    # `.manual-fetch.json`, and every parse reads the zips in place
    # (Nabu::ZipReader — nothing extracted). Nothing is fetched from the
    # site: the earlier page crawl (one html zip per edition) stopped after
    # 47 editions when the host blocked the crawling address, and is
    # retired. Two held pages under catalog/ (the catalogue /boker and the
    # download page, taken 2026-12-10) stay the metadata census; the 47
    # page zips under editions/ stay as held.
    #
    # == Grains of the archive (census of the archive as received, 457 files)
    #
    # - 457 TEI P5 files, flat, no directories: 440 with no namespace, six
    #   in the TEI namespace, all UTF-8, all well-formed; the stems name
    #   partner, author and work (BS_ bokselskap.no 258, NSL_ 84, NBkilder_
    #   43, BOB_ Bergen Public Library 20, HIS_ Ibsen 16, OM_ 13, NB_ 10,
    #   HIOA_ 10, LHS_ Holberg 3). Two names end ".xml.xml"
    #   (BOB_Grieg_Skibet_tekst, BS_Wergeland_Skabelsen_tekst) and two hold a
    #   space ("BS_Kjaer SmaaEpistler_tekst.xml", "BS_Ring_Peik_ tekst.xml")
    #   — taken as named.
    # - The file table (config/bokselskap_files.yml, BokselskapFiles) links
    #   453 files to 448 of the site's edition slugs — TAKEN, one document
    #   per slug: urn:nabu:bokselskap:<slug>. An edition in volumes is
    #   several files read in name order (Bjørnson's Danish correspondence,
    #   three files; Kielland's letters, four).
    # - 4 files the table names no edition of its own — SKIPPED by rule:
    #   the editors' commentary volume to Fasting's poems, and three earlier
    #   transcriptions the newer edition of the same work supersedes
    #   (Garborg's Bondestudentar, Wessel's Kierlighed uden Strømper,
    #   Tullin's poems).
    # - The second archive (2026-12-22): 11 TEI files, flat, no namespace
    #   but Obstfelder's, UTF-8, well-formed (NB_ 2, NBkilder_ 3, NBlatin_ 2,
    #   BS_ 2, NSL_ 1, MUM_ 1 — the Munch Museum's Obstfelder edition), each an
    #   edition of its own the first lacked — TAKEN like the first's.
    # - An edition a later archive carries again: read from the later
    #   archive, the earlier delivery's files SKIPPED by rule (none so far).
    # - A member the table does not name (a later archive's new file) is
    #   UNRECOGNIZED, counted loudly — the table grows with the census,
    #   never by a guess.
    # - The held page zips (editions/<slug>.zip, the crawl's 47): an edition
    #   the archive carries is read from the archive, its page zip SKIPPED by
    #   rule (superseded); an edition the archive lacks (luftskipdagbok —
    #   Amundsen's airship diary of 1926) is still read from its page zip
    #   (the PAGE ROUTE, the XHTML walk of #Edition). The EPUB/MOBI/PDF
    #   twins and online-reader pages on disk are skipped by rule as before.
    #
    # == Reconciliation (both archives against the held census)
    #
    # The download page and the catalogue list 484 editions (+ 913 letter
    # rows inside letter editions, a rejected grain). The first archive
    # (2026-12-15) carries 448 of them (457 files = 453 edition files + 4
    # skipped); one more, luftskipdagbok, is held from the pages: 449
    # documents. The second archive (2026-12-22) carries 11 more (11
    # files, 11 editions, nothing skipped or superseded): the medieval laws
    # (bylov, hirdskraa, kirkeliglovgivning), the Nidaros liturgical books
    # (missale, breviarium), the fifth ballad volume (riddarballadar2),
    # Collett's letters 1864–68, Ibsen's To dikt, Anna Munch's Kvinder and
    # Skyggernes dal, Obstfelder's manuscript poems: 460 documents. Not
    # held (24): three titles the publisher may not send (by email,
    # 2026-12-22) — Skåden's Skuovvadeddjiid gonagas, Turi's Muitalus
    # sámiid birra and 30ballader — and the 21 titles of the National
    # Library's thematic series (NB tema: the archive catalogues and music
    # bibliographies of the Fagressurser shelf and the like), left out of
    # both archives on purpose.
    #
    # == Documents and passages
    #
    #   urn:nabu:bokselskap:<slug>                  e.g. …:arne
    #   urn:nabu:bokselskap:<slug>:<division>.<k>   e.g. …:arne:2.3
    #
    # The document URN is the site's slug, the same one the page route
    # minted: the 46 editions first held from pages keep their document
    # URNs. Passages follow BokselskapTeiParser's class note: <division> is
    # the 1-based top-level division of the edition's text (front, body,
    # back; each file continuing), <k> the passage's ordinal inside it —
    # the page route's scheme, so a passage keeps its URN wherever the
    # publisher's TEI and the site's older XHTML agree in structure (the
    # newer TEI adds or regroups divisions in some editions; there the
    # passage URNs move, and the load journals the change).
    #
    # == Mined axes
    #
    # - date — for a letter edition (catalogue genre Brev, or the text's
    #   own type letter/letters): the span of the letters' typed dateline
    #   dates, class "composition" (the letters' own dates of writing);
    #   else the catalogue's "Utgitt" year (the first publication; the
    #   composition year for the medieval texts), no class; else the title
    #   page's own year(s) when it prints the work's date; else the year(s)
    #   of the printed edition the text follows (sourceDesc/bibl/date),
    #   class "edition". Every reading rides raw.
    # - kind — the catalogue genre labels as the "genre" facet
    #   (config/kind_map.yml folds it); the text's own @type rides raw as
    #   "tei_text_type".
    # - author, publisher, period (the catalogue filter label), series →
    #   raw and facets; the edition statement and the source edition
    #   followed ride raw.
    # - places — no catalogue or header field names one: unplaced.
    #
    # == Language (deliberately coarse)
    #
    # nor (codemap → no) on every edition. The TEI files carry no language
    # form either: four headers have a langUsage, and they name the modern
    # editors' language (norsk bokmål) beside the source's — never the
    # written norm of the text — so no finer edition claim is made (the
    # registry's nb, nb:dano and nn wait for a reviewed per-edition table).
    # Where a division's xml:lang names another language the passages take
    # it (BokselskapTeiParser::LANGUAGES: the Sámi tales of Qvigstad's
    # Lappiske eventyr og sagn → sme, Dardel's French journal → fr, the
    # English poem of Obstfelder's manuscript → en). The Nidaros liturgical
    # books (LATIN_EDITIONS, held since the second archive) carry lat — by
    # rule, their text being the Latin of the 1519 prints; the per-source
    # override puts them on lat/ecc — and their editors' English preface
    # and introduction (div xml:lang eng) carry en. Magnus Lagabøte's laws
    # carry nor like every edition, and the edition's own date (1275–77)
    # stages them by the registry's date band to no:old (Old Norwegian,
    # [1050, 1350]) — deliberately coarse: the text element's xml:lang
    # "non" is not read, so the editors' modern-Norwegian matter inside the
    # law parts (the church law's introduction and bibliography, which no
    # division type marks out) and the Latin Compositio texts of the church
    # law (untagged) ride the same code.
    #
    # == The page route (#Edition, the held page zips the archive lacks)
    #
    # The site's html zip is one XHTML file generated from the TEI
    # (div.part / div.chapter / div.uchapter divisions, div.para
    # paragraphs, div.stanza > div.verseLine verse, div.sp speeches with
    # span.speaker, div.stage directions, span.pageRef page marks, the
    # apparatus as sup-linked endnotes) plus its illustrations. The walk
    # mints the same passages by the same numbering: book furniture (the
    # download header, the title page, contents lists, the closing credit,
    # every classless top-level div — the endnotes) and the apparatus
    # markers are dropped; in an edition whose text carries a commentary or
    # variant apparatus (a sup link to a #to<x> target other than the
    # editor's notes #ton) a top-level division with no such link is the
    # editors' matter, listed in "editorial_divisions"; typography
    # flattens; the text is otherwise verbatim.
    class Bokselskap < Nabu::Adapter
      SLUG = "bokselskap"
      BASE_URL = "https://www.bokselskap.no"
      EDITION_URL = "#{BASE_URL}/boker/%s".freeze
      URN_PREFIX = "urn:nabu:bokselskap:"
      LANGUAGE = "nor"
      # The two editions that are not Norwegian at all: the Nidaros liturgical
      # books, Missale Nidrosiense and Breviarium Nidrosiense (slugs missale
      # and breviarium), Latin by their titles and text: the National
      # Library's corpus of Norwegian Medieval Latin texts, held since the
      # 2026-12-22 archive. Their lect rides the per-source lat → lat/ecc
      # override (config/lect_overrides.yml).
      LATIN_EDITIONS = %w[missale breviarium].to_set.freeze

      # The publisher's archive, dropped under a neutral name (the file as
      # sent, renamed — docs/manual/bokselskap.md).
      ARCHIVE = "bokselskap-xml.zip"
      # The publisher's second archive (2026-12-22, editions the first
      # lacked), dropped beside the first under its own name.
      SECOND_ARCHIVE = "bokselskap-xml-2.zip"
      # Every archive, in delivery order: a later archive's edition
      # supersedes the same edition in an earlier one.
      ARCHIVES = [ARCHIVE, SECOND_ARCHIVE].freeze
      CATALOG_DIRNAME = "catalog"
      CATALOGUE_FILE = "boker.html"
      DOWNLOADS_FILE = "nedlastingsside.html"
      EDITIONS_DIRNAME = "editions"
      ARCHIVE_ROUTE = "publisher-xml"
      PAGE_ROUTE = "page"
      # The genre label of a letter edition (the composition-date rule).
      LETTER_GENRE = "Brev"
      LETTER_TEXT_TYPES = %w[letter letters].freeze

      ZIP_LINK = %r{tekster/html/([A-Za-z0-9._-]+)\.zip\z}
      EDITION_LINK = %r{\Ahttps?://www\.bokselskap\.no/boker/([^/?#]+)/?\z}
      TWIN_FILE = /\.(?:epub|mobi|pdf)\z/i
      READER_FILE = /\.html?\z/i
      HTML_MEMBER = /\.x?html?\z/in
      IMAGE_MEMBER = /\.(?:jpe?g|png|gif|svg)\z/in
      XML_MEMBER = /\.xml\z/i
      JUNK_MEMBER = %r{\A__MACOSX/|(?:\A|/)\.DS_Store\z}

      CREDIT = "Bokselskap (bokselskap.no) — Det norske språk- og litteraturselskap and its partners " \
               "(#{BASE_URL})".freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Bokselskap — digital editions of Norwegian literature (Det norske språk- og litteraturselskap)",
        license: "Research use on granted terms (no public licence stated): the edition files in a private " \
                 "research library, the editions credited beside every passage, nothing republished; the " \
                 "publisher's XML files given for that use by email, 2026-12-15. " \
                 "Credit bokselskap.no, Det norske språk- og litteraturselskap and each edition's publisher",
        license_class: "research_private",
        upstream_url: BASE_URL,
        parser_family: "bokselskap-tei",
        credit: CREDIT
      )

      # One catalogue row: the edition's slug and the catalogue's fields.
      Entry = Data.define(:slug, :title, :author, :year, :genres, :period, :publisher, :series)
      # One html zip on the download page.
      Download = Data.define(:slug, :author, :title)
      # The two held census pages, parsed.
      Census = Data.define(:downloads, :entries, :letters, :twins)

      # Block elements of the page route: a block with no block child is a passage (leaf).
      BLOCKS = %w[div p blockquote ul ol li table tbody thead tfoot tr dl dt dd center pre
                  h1 h2 h3 h4 h5 h6].to_set.freeze
      HEADINGS = %w[h1 h2 h3 h4 h5 h6].to_set.freeze
      DIVISIONS = %w[part chapter uchapter].to_set.freeze
      FURNITURE = %w[titleOfView titlePageMain].to_set.freeze
      STAGE_CLASSES = %w[stage stageSp set].to_set.freeze
      APPARATUS_REF = /\A#to(?!n\d)[a-z]+\d+\z/

      T = BokselskapTeiParser

      def self.manifest = MANIFEST

      # The edition's language code by its slug (see LATIN_EDITIONS).
      def self.edition_language(slug) = LATIN_EDITIONS.include?(slug) ? "lat" : LANGUAGE

      # A ManualDrop source has no unattended upstream: the health probe
      # sends nothing to the publisher's site (which blocked this machine
      # once) — the corpus-oudfries stance.
      def self.upstream_repo_urls = []

      def self.drop_dir(workdir)
        File.expand_path(File.join("..", "..", "incoming", SLUG), workdir)
      end

      def self.manual_acquisition
        @manual_acquisition ||= ManualDrop::Spec.new(
          slug: SLUG,
          upstream_url: "the publisher's own archive of the editions' TEI files (bokselskap.no, Det norske " \
                        "språk- og litteraturselskap), given by email for private research use — the site " \
                        "itself (#{BASE_URL}) serves no XML",
          steps: [
            "Take the archive of TEI files the publisher sent (one zip, the files flat inside: " \
            "BS_Bjornson_Arne_tekst.xml …)",
            "Copy it, unopened, under the name #{ARCHIVE}",
            "Copy the second archive (2026-12-22, the editions the first lacked), unopened, " \
            "under the name #{SECOND_ARCHIVE}"
          ],
          files: [
            ManualDrop::FileSpec.new(
              name: ARCHIVE,
              description: "the publisher's archive of TEI files (<partner>_<author>_<work>….xml)",
              required: true, sniff: ->(path) { zip_complaint(path) }
            ),
            ManualDrop::FileSpec.new(
              name: SECOND_ARCHIVE,
              description: "the publisher's second archive of TEI files, beside the first",
              required: false, sniff: ->(path) { zip_complaint(path) }
            )
          ],
          refresh_hint: "A fuller archive drops the same way (new files join config/bokselskap_files.yml); " \
                        "the sha pin makes an identical re-drop a no-op."
        )
      end

      def self.zip_complaint(path)
        reader = SourceRead.zip_file(path)
        table = BokselskapFiles.table
        return nil if reader.entries.any? { |entry| table.slug_for(member_name(entry)) }

        "no member the file table (config/bokselskap_files.yml) names"
      rescue Nabu::ZipReader::Error => e
        "not a readable zip (#{e.message})"
      end

      def self.member_name(entry) = entry.name.b.dup.force_encoding(Encoding::UTF_8).scrub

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

      def initialize(files: BokselskapFiles.table)
        super()
        @files = files
      end

      # -- fetch -------------------------------------------------------------

      # +force+ is part of the fetch interface; nothing here ever deletes.
      def fetch(workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
        result = Nabu::ManualDrop.sync!(
          spec: self.class.manual_acquisition, drop_dir: self.class.drop_dir(workdir),
          dir: workdir, attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress
        )
        FetchReport.new(sha: result.sha, fetched_at: Time.now,
                        notes: result.not_modified ? "already up to date (held manual ingest)" : nil)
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
        if document_ref.metadata["route"] == ARCHIVE_ROUTE
          parse_archive(document_ref)
        else
          parse_page(document_ref)
        end
      end

      # The page route: one edition's XHTML read into passages (the walk the class comment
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

      def catalog_path(workdir, name) = File.join(workdir, CATALOG_DIRNAME, name)

      # -- discovery ---------------------------------------------------------

      # The archives' editions (one ref per slug, its files in name order),
      # then the held page zips no archive carries; every other file is
      # skipped by rule or unrecognized.
      def scan(workdir)
        refs = []
        skipped = []
        unrecognized = []
        held = census(workdir)
        covered = scan_archives(workdir, held, refs, skipped, unrecognized)
        scan_pages(workdir, held, covered, refs, skipped, unrecognized)
        unrecognized << "#{CATALOG_DIRNAME}/#{DOWNLOADS_FILE} absent — the census is not held" if
          held.nil? && refs.any?
        { refs: refs, skipped: skipped, unrecognized: unrecognized + stray_files(workdir) }
      end

      # Every held archive's members → refs, in delivery order; the slugs
      # they carry. An edition a later archive carries again is read from
      # the later one, the earlier delivery's files skipped by rule.
      def scan_archives(workdir, held, refs, skipped, unrecognized)
        carried = {}
        ARCHIVES.each do |name|
          archive = File.join(workdir, name)
          next unless File.file?(archive)

          archive_slugs(archive, name, skipped, unrecognized).each do |slug, members|
            if (earlier = carried.delete(slug))
              earlier_name = File.basename(earlier.first)
              earlier.last.each do |member|
                skipped << "#{earlier_name}: #{member}: an earlier delivery of #{slug}, superseded by #{name} " \
                           "— skipped by rule"
              end
            end
            carried[slug] = [archive, members]
          end
        end
        carried.each do |slug, (archive, members)|
          refs << Nabu::DocumentRef.new(
            source_id: SLUG, id: "#{URN_PREFIX}#{slug}", path: File.expand_path(archive),
            metadata: ref_metadata(slug, held).merge("route" => ARCHIVE_ROUTE, "files" => members)
          )
        end
        carried.keys.to_set
      end

      # One archive's members → [[slug, members in name order]], ordered by
      # each edition's first member.
      def archive_slugs(archive, name, skipped, unrecognized)
        by_slug = Hash.new { |hash, slug| hash[slug] = [] }
        reader_for(archive).entries.each do |entry|
          member = self.class.member_name(entry)
          next if member.end_with?("/")

          if member.match?(JUNK_MEMBER)
            skipped << "#{name}: #{member}: macOS archive furniture — skipped by rule"
          elsif (slug = @files.slug_for(member))
            by_slug[slug] << member
          elsif (why = @files.skip_reason(member))
            skipped << "#{name}: #{member}: #{why} — skipped by rule"
          else
            unrecognized << "#{name}: #{member}: a member config/bokselskap_files.yml does not name"
          end
        end
        by_slug.map { |slug, members| [slug, members.sort] }.sort_by { |_, members| members.first }
      end

      def scan_pages(workdir, held, covered, refs, skipped, unrecognized)
        Dir.glob(File.join(workdir, EDITIONS_DIRNAME, "*")).each do |path|
          next unless File.file?(path)

          name = File.basename(path)
          slug = name.delete_suffix(".zip")
          if name.end_with?(".zip") && covered.include?(slug)
            skipped << "#{EDITIONS_DIRNAME}/#{name}: a page zip the publisher's archive supersedes " \
                       "(read from the archive) — skipped by rule"
          elsif name.end_with?(".zip")
            refs << Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{slug}", path: File.expand_path(path),
                                          metadata: ref_metadata(slug, held).merge("route" => PAGE_ROUTE))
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
      end

      # Files outside the archives, editions/ and the two census pages
      # (dotfiles — the drop stamp, the retired crawl's ledger — the attic
      # and a README excepted).
      def stray_files(workdir)
        known = [CATALOGUE_FILE, DOWNLOADS_FILE].map { |name| catalog_path(workdir, name) } +
                ARCHIVES.map { |name| File.join(workdir, name) }
        Dir.glob(File.join(workdir, "**", "*"))
           .select { |path| File.file?(path) }
           .reject { |path| path.include?("/#{ATTIC_DIRNAME}/") || File.basename(path).start_with?(".") }
           .reject { |path| path.start_with?(File.join(workdir, EDITIONS_DIRNAME, "")) }
           .reject { |path| known.include?(path) || File.basename(path).casecmp?("readme.md") }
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

      # -- the archive route ---------------------------------------------------

      def reader_for(archive)
        @readers ||= {}
        @readers[archive] ||= SourceRead.zip_file(archive)
      rescue Nabu::ZipReader::Error, SystemCallError => e
        raise ParseError, "#{archive}: unreadable archive: #{e.message}"
      end

      def parse_archive(ref)
        zip = reader_for(ref.path)
        edition = T::Edition.new
        dateline_years = []
        ref.metadata.fetch("files").each do |member|
          entry = zip.entries.find { |e| self.class.member_name(e) == member } or
            raise ParseError, "#{ref.id}: #{member} vanished from #{File.basename(ref.path)} between discover and parse"
          doc = T.load(SourceRead.utf8_member(zip, entry, label: ref.path), label: member)
          edition.read!(doc)
          dateline_years.concat(T.dateline_years(doc))
        end
        slug = ref.metadata.fetch("slug")
        language = self.class.edition_language(slug)
        meta = archive_metadata(ref.metadata, edition, dateline_years)
        document = Nabu::Document.new(urn: ref.id, language: language, canonical_path: ref.path,
                                      title: meta.delete("display_title"), metadata: meta)
        edition.passages.each do |passage|
          code = passage[:language] || language
          document << Nabu::Passage.new(
            urn: "#{ref.id}:#{passage[:division]}.#{passage[:k]}", language: code,
            text: SourceRead.nfc(passage[:text], language: code, source: SLUG),
            sequence: document.size + 1, annotations: passage[:annotations]
          )
        end
        raise ParseError, "#{ref.id}: no passage carries text" if document.empty?

        document
      end

      def archive_metadata(ref_meta, edition, dateline_years)
        slug = ref_meta.fetch("slug")
        header = edition.headers.first || {}
        title = ref_meta["title"] || header["title"] || slug
        author = ref_meta["author"] || header["author"]
        source = %w[source_author source_title source_editor source_place source_publisher source_date]
                 .filter_map { |key| header[key] }
        {
          "slug" => slug, "catalogue_slug" => ref_meta["catalogue_slug"], "route" => ARCHIVE_ROUTE,
          "files" => ref_meta["files"], "author" => author,
          "authors" => author&.split(/\s*,\s*/)&.reject(&:empty?),
          "date" => archive_date(ref_meta, header, dateline_years),
          "year" => ref_meta["year"], "title_page_date" => header["date"], "subtitle" => header["subtitle"],
          "genres" => ref_meta["genres"], "period" => ref_meta["period"], "publisher" => ref_meta["publisher"],
          "series" => ref_meta["series"], "tei_text_type" => header["text_type"],
          "edition_statement" => header["statement"],
          "source_edition" => source.empty? ? nil : source.join(", "),
          "source_edition_note" => header["source_note"],
          "apparatus" => edition.apparatus? || nil,
          "editorial_divisions" => edition.editorial.empty? ? nil : edition.editorial,
          "illustrations" => edition.illustrations.zero? ? nil : edition.illustrations,
          "catalogued" => ref_meta["catalogued"],
          "source_url" => format(EDITION_URL, ref_meta["catalogue_slug"] || slug),
          "display_title" => Normalize.nfc(title),
          "facets" => facets(ref_meta, author)
        }.compact
      end

      # The class note's ladder: a letter edition's dateline span
      # (composition), the catalogue year, the title page's year(s), the
      # source edition's year(s) (edition).
      def archive_date(ref_meta, header, dateline_years)
        if letter_edition?(ref_meta, header) && !dateline_years.empty?
          span = dateline_years.minmax
          return { "not_before" => span[0], "not_after" => span[1], "class" => "composition",
                   "raw" => "#{dateline_years.size} dated letter(s), #{span.uniq.join('–')}" }
        end
        year = ref_meta["year"]
        return { "not_before" => year, "not_after" => year, "raw" => year.to_s } if year

        page_years = leading_years(header["date"])
        unless page_years.empty?
          return { "not_before" => page_years.min, "not_after" => page_years.max, "raw" => header["date"] }
        end

        source_years = years_in(header["source_date"])
        return nil if source_years.empty?

        { "not_before" => source_years.min, "not_after" => source_years.max, "class" => "edition",
          "raw" => header["source_date"] }
      end

      def letter_edition?(ref_meta, header)
        Array(ref_meta["genres"]).include?(LETTER_GENRE) || LETTER_TEXT_TYPES.include?(header["text_type"])
      end

      # The title page prints the work's date when its docDate OPENS with a
      # year ("1859", "1841–44", "[1880]", "1877/1913"); a docDate that is
      # the digital edition's imprint ("bokselskap.no Oslo 2019") opens
      # with a name and is no work date.
      def leading_years(date)
        lead = date.to_s[%r{\A[\s\[(]*\d{4}[\d\s/–\-\])]*}]
        years_in(lead)
      end

      # Four-digit years in +text+, a "YYYY–YY" / "YYYY/YY" second year
      # expanded in the first's century.
      def years_in(text)
        text.to_s.scan(%r{(?<!\d)(\d{4})(?:\s*[/–-]\s*(\d{2,4}))?(?!\d)}).flat_map do |first, second|
          years = [first.to_i]
          if second
            later = second.size == 2 ? (first.to_i / 100 * 100) + second.to_i : second.to_i
            years << later if later > first.to_i && later - first.to_i < 100
          end
          years
        end
      end

      # -- the page route ------------------------------------------------------

      def parse_page(ref)
        zip = read_zip(ref.path)
        members = zip.entries.select { |entry| entry.name.match?(HTML_MEMBER) }.sort_by(&:name)
        raise ParseError, "#{ref.path}: the zip holds no HTML member" if members.empty?

        edition = Edition.new
        members.each do |member|
          html = SourceRead.utf8_member(zip, member, label: ref.path)
          edition.read!(html, member.name.b.dup.force_encoding(Encoding::UTF_8).scrub)
        end
        meta = page_metadata(ref.metadata, edition, zip)
        language = self.class.edition_language(ref.id.delete_prefix(URN_PREFIX))
        document = Nabu::Document.new(
          urn: ref.id, language: language, canonical_path: ref.path,
          title: meta.delete("display_title"), metadata: meta
        )
        edition.passages.each do |passage|
          document << Nabu::Passage.new(
            urn: "#{ref.id}:#{passage[:division]}.#{passage[:k]}", language: language,
            text: SourceRead.nfc(passage[:text], language: language, source: SLUG),
            sequence: document.size + 1, annotations: passage[:annotations]
          )
        end
        raise ParseError, "#{ref.path}: no passage carries text" if document.empty?

        document
      end

      def read_zip(path)
        SourceRead.zip_file(path)
      rescue Nabu::ZipReader::Error, SystemCallError => e
        raise ParseError, "#{path}: unreadable edition zip: #{e.message}"
      end

      def page_metadata(ref_meta, edition, zip)
        slug = ref_meta.fetch("slug")
        title_page = edition.title_page
        title = ref_meta["title"] || title_page["title"] || slug
        author = ref_meta["author"] || title_page["author"]
        images = zip.entries.count { |entry| entry.name.match?(IMAGE_MEMBER) }
        {
          "slug" => slug, "catalogue_slug" => ref_meta["catalogue_slug"], "route" => PAGE_ROUTE,
          "author" => author, "authors" => author&.split(/\s*,\s*/)&.reject(&:empty?),
          "date" => page_date(ref_meta["year"], title_page["date"]),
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
      def page_date(year, title_page_date)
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
