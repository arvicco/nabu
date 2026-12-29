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
require_relative "source_read"

module Nabu
  module Adapters
    # arak29-bible: the Classical Armenian Bible on the site of the Arak29
    # Charitable Foundation (arak29.org/bible/book/) — the whole Old and New
    # Testament with the deuterocanonical books, "Classical Armenian Bible
    # [1895 Constantinople]": the grabar text of the Constantinople print of
    # 1895, one HTML page per chapter, every word linked to its dictionary
    # form with a part-of-speech and morphology tag and an English gloss,
    # the King James text in a parallel column, and the print's own notes
    # (comparisons with the Hebrew, "Եբր. …"; variant readings, "Ոմանք. …",
    # some read) behind numbered markers.
    #
    # == License (admitted, credited)
    #
    # The site states no licence: every page's footer reads "Copyright (C)
    # 2023" (older pages "Copyright (C) 2008-2009"), and robots.txt
    # disallows only /wp-admin/. The text is the 1895 print of a
    # 5th-century translation — public domain; the footer is the
    # digitizer's claim over its transcription and analysis. Admitted with
    # credit to the foundation; class nc, the terms the foundation is
    # recorded as granting for non-commercial use of its digital editions of
    # Classical Armenian texts (the acknowledgment in the UD Classical
    # Armenian-CAVaL treebank's README). No bytes in the public repository:
    # the fixtures live under the gitignored local/fixtures/arak29-bible/.
    #
    # == Upstream's delivery grains (census 2026-12-11)
    #
    # - the book index, /bible/book/ — one page: per book a div.arm block
    #   (h4 "Ծննդոց / Genesis (Gen)" and the chapter links
    #   t<code>_<chapter>.htm, 1,335 distinct pages for 75 books; two books,
    #   3Kings and Neh, are listed a second time in a div.kjv block with the
    #   same links), then div.footnote with two note series per book. Stored
    #   verbatim as book/index.html; it is the census and the crawl order.
    # - the CHAPTER PAGE — TAKEN; the BOOK is the document. A table of rows,
    #   each an Armenian cell (td bgcolor #FFFFCC, #EEEEFF in the
    #   deuterocanonical books: "<b>1:1</b>" and the
    #   verse, every word an <a title="lemma: tag. Eng: gloss" wordid=…
    #   href=w<n>.htm>) beside a KJV cell (#DDFFDD). A split chapter has a
    #   page label with a suffix (Esther 13 and 13_1, Sirach 33 and 33_1 —
    #   the Greek order of the additions); its verses carry that label.
    # - the LINKED NOTE PAGE, tFootnotes_<code>.htm (75) — TAKEN as the
    #   source of the notes the chapter markers point to: entries "<a
    #   name=n><b>Gen:n</b> note", n the book-wide marker number.
    # - the variant-reading series, tFootnotes_<code>..htm (66, the
    #   protocanonical books) — REJECTED: its entries ("Ոմանք. …", some
    #   witnesses read) carry an ordinal only, no marker in any chapter page
    #   points to them, so no reading can be placed on a verse. Never
    #   fetched; a specimen on disk is skipped by rule.
    # - the one-note popup, fn_<code>_<n>.htm — REJECTED (the same note the
    #   note page carries); skipped by rule.
    # - the word page, w<n>.htm — REJECTED: a concordance of every
    #   occurrence of one word form (the page for "ի" is 31 MB); the
    #   analysis it indexes is already in each word's title. Skipped by rule.
    #
    # == Reconciliation (census 2026-12-11; re-reconciled 2026-12-13)
    #
    # The index lists 75 books — 39 Old Testament and 27 New Testament
    # books in div.arm blocks, the nine deuterocanonical books (Tob, Judith,
    # Wis, Sir, Bar, 1–3Mac, 1Esdras) in div.arm-blue blocks — with 1,335
    # distinct chapter pages (1,370 links; the 35 repeats are the div.kjv
    # blocks of 3Kings and Neh) and 75 linked note pages: a universe of
    # 1,410 pages. Esther is listed with nine pages (11, 12, 1, 2, 3, 13, 4,
    # 13_1, 14); Esther 5–10 are not served (tEsther_5.htm answers 404).
    #
    # The first crawl (finished 2026-12-12) read only div.arm/div.kjv, so
    # its census was 66 books, 1,190 chapter pages + 66 note pages = 1,256,
    # all held, none ledgered; the deuterocanon's 145 chapter pages and 9
    # note pages were never asked for. With div.arm-blue read, the held
    # tree parses to 66 books / 31,270 verses, 0 errored, and discover
    # counts the nine deuterocanonical books as skipped by rule ("awaiting
    # the crawl"). The next slice (2026-12-13) held the 9 note pages but
    # ledgered all 145 chapter pages "no-text": the page test then knew
    # only the yellow Armenian cell, and the deuterocanon prints it on
    # blue. YELLOW_CELL_RELEASE hands those 145 back once; one more slice
    # completes the census at 1,410 and the document count at upstream's
    # 75.
    #
    # The first load quarantined four books (Exodus, Psalms, Proverbs,
    # Song of Songs) on repeated verse labels — the repeat rule below
    # admits them: 39 repeats in the four books (Ex 39_1.34; Ps 9_1.1–18,
    # 113_1.1–8, 150_1.1–6; Prov 24_1.1–5; Song 8_1.1–6).
    #
    # == The fetch (the paced-crawl rail, architecture §19)
    #
    # Every sync re-reads the index (an index listing no chapter page, or
    # fewer than INDEX_FLOOR of the held index's, aborts before anything
    # lands), then PAGE_CRAWL takes one paced GET per page in the index's
    # order — each book's chapters, then its note page — SLICE pages a
    # sync, held = book/<page>. Paced at DELAY = 5 s (robots.txt names no
    # delay). Ledgered in .arak29-bible-crawl.json and never re-asked:
    # 403/404/410 ("denied"), a timeout after the retries
    # ("timeout-stuck"). A 5xx, or a 200 that is not the page asked for (a
    # maintenance page; "no-text" before), is the engine's unserved rule: asked once more, recorded with status
    # and date, asked again at the next sync (the old "server-error" class
    # hands its ids to that record). A held page is never re-fetched: to take a revised
    # page, delete it.
    #
    # == Documents and passages
    #
    #   urn:nabu:arak29-bible:<osis>             e.g. …:gen, …:1sam, …:john
    #   urn:nabu:arak29-bible:<osis>:<ch>.<v>    e.g. …:gen:1.1
    #   urn:nabu:arak29-bible:<osis>:<page>.<v>  e.g. …:esth:13_1.8
    #
    # Document = book, its id the OSIS book id downcased (the
    # elizabeth-bible / oshb shape), mapped from upstream's own code by
    # BOOKS (the Armenian Kingdoms numbering: 1Kings–4Kings are 1–2 Samuel
    # and 1–2 Kings). A book is minted once every page the index lists for
    # it is held or ledgered; refused pages are named in "missing_pages".
    # Passage = verse, in the index's page order, cited <chapter>.<verse>
    # — the house verse tail the alignment hub's cts-verse extractor reads.
    # A split chapter's continuation page cites under its own label (13_1)
    # so its verses never collide with the main page's (Esther 13:8 is on
    # both: the first is the edition's placement of 3:14, the KJV column
    # says so). Versification is the edition's: Greek psalm numbering with
    # the superscription as verse 1 (Ps 22:1 "Ի կատարած. Սաղմոս Դաւթի:"),
    # the Greek additions to Esther and Daniel inside their books.
    #
    # A verse label the book has already cited is a repeat, never a
    # quarantine: the Greek Psalms 9 and 113 (each two Hebrew psalms) and
    # Psalm 151 (printed as a second run of Ps 150) restart their numbering
    # at 1, as do the Greek additions closing Prov 24 and Song 8; Ex 39
    # prints the label 39:34 a second time where 39:37 stands (its KJV cell
    # says 39:37). The repeat cites under <chapter>_<k> — the split-page
    # shape, k the first suffix that is neither a page label of the book
    # nor already cited (Ps 9_1.1, Ex 39_1.34) — and keeps upstream's label
    # verbatim as "repeated_label"; its neighbours keep their own citations.
    #
    # Text = the Armenian cell's words and punctuation, whitespace
    # collapsed, otherwise VERBATIM — including the ASCII grave accents (`)
    # the site types where Armenian punctuation has the comma-like
    # բութ (Esther 13:1 "Արտաշէս`"; doubled in places, Gen 1:2
    # "անպատրաստ``,"), never mapped to U+055D. The note markers ([n])
    # leave the text and become annotations.
    #
    # Annotations:
    # - "tokens": one per linked word, in order — "form", "lemma", "morph"
    #   (the tag verbatim minus its final dot: noun.abl.sg, verb.aor.3per.sg,
    #   prop), "gloss" (the English after "Eng:"; proper names carry none),
    #   "lemma_id" (upstream's wordid — one per dictionary form), "form_id"
    #   (the w<n> page — one per word form). Plain-text runs are punctuation
    #   only and are not tokens.
    # - "notes": [{"n", "text"}] for each marker in the verse — the note
    #   page's entry n; a number the note page carries twice (the pages
    #   repeat some, e.g. Ps 9) or not at all keeps only "n".
    # - "kjv_verse": the KJV cell's own reference where it differs from the
    #   Armenian one (Ps 22:2 = KJV 22:1); "kjv_ref": the KJV cell's own
    #   crosswalk note ("[3:14]", "Chapter [23]") — the site's mapping onto
    #   the English versification.
    # - "page": the page label of a split chapter's continuation page.
    # - "repeated_label": upstream's verse label on a repeat (above).
    #
    # == Dropped layers (declared)
    #
    # - The KJV column's text (a different work, held elsewhere); only its
    #   references are mined, as above.
    # - The site chrome (menus, scripts, the header table "Գրք. Gen, Գլ. 1
    #   [(1895)]", the footer).
    #
    # == Mined axes
    #
    # - date — the edition year the index heading states ("[1895
    #   Constantinople]", each page "[(1895)]") → class edition, the year of
    #   the print the site transcribes (the elizabeth-bible precedent); the
    #   translation's own 5th-century date is the registry's xcl band, not
    #   an upstream claim.
    # - place — the heading's imprint place rides raw as pub_place
    #   (Constantinople); no text place.
    # - lect xcl on every passage; script Armn.
    # - kind scripture (kind_map source_kind).
    class Arak29Bible < Nabu::Adapter
      SLUG = "arak29-bible"
      BASE_URL = "https://arak29.org"
      INDEX_URL = "#{BASE_URL}/bible/book/".freeze
      PAGE_URL = "#{BASE_URL}/bible/book/%s".freeze
      URN_PREFIX = "urn:nabu:arak29-bible:"
      LANGUAGE = "xcl"

      BOOK_DIRNAME = "book"
      INDEX_FILE = "index.html"
      LEDGER_FILE = ".arak29-bible-crawl.json"

      # const: crawl politeness pause, not a corpus claim — robots.txt names
      # no delay; one request every five seconds.
      DELAY = 5.0
      # 360 pages a slice, half an hour paced: the 1,410-page census takes
      # four syncs, each resuming where the last stopped.
      SLICE = 360
      TIMEOUT_ATTEMPTS = 3
      TIMEOUT_BACKOFF = 5.0
      OUTAGE_RUN = 3
      NO_TEXT = "no-text"
      STUCK = "timeout-stuck"
      SERVER_ERROR = "server-error"
      # A re-read index listing fewer chapter pages than this share of the
      # held index's is a broken page, never a Bible that shrank.
      INDEX_FLOOR = 0.9
      PAGE_CRAWL = Nabu::PacedCrawl::Spec.new(
        name: "pages", ledger_file: LEDGER_FILE,
        classes: { denied: "denied", empty: NO_TEXT, timeout: STUCK },
        subclasses: { timeout: [SERVER_ERROR] }, unserved_from: [SERVER_ERROR],
        delay: DELAY, slice: SLICE, timeout_attempts: TIMEOUT_ATTEMPTS, timeout_backoff: TIMEOUT_BACKOFF,
        outage_statuses: [:timeout], outage_run: OUTAGE_RUN,
        schedule: Nabu::PacedCrawl::Schedule.new(cadence: :per_phase, slices_per_phase: 4, stop_after_zero_slices: 1)
      )
      LEDGER_CLASSES = PAGE_CRAWL.class_names.freeze
      DENIED_STATUSES = [403, 404, 410].freeze
      SERVER_ERRORS = (500..599).to_a.freeze

      CHAPTER_LINK = /\At([0-9A-Za-z]+)_(\d+(?:_\d+)*)\.htm\z/
      NOTES_LINK = /\AtFootnotes_([0-9A-Za-z]+)(\.?)\.htm\z/
      POPUP_FILE = /\Afn_[0-9A-Za-z]+_\d+\.htm\z/
      WORD_FILE = /\Aw\d+\.htm\z/
      VERSE_LABEL = /\A(\d+(?:_\d+)*):([0-9A-Za-z-]+)\z/
      MARKER = /\bfn_[0-9A-Za-z]+_(\d+)\.htm/
      TITLE = /\A(?<lemma>[^:]+?):\s+(?<morph>\S+?)\.?(?:\s+Eng:(?<gloss>.*))?\s*\z/m
      KJV_REF = /KJV\s+((?:Chapter\s+)?\[[^\]]*\])/
      HEADING = /\[(\d{4})\s+([^\]]+?)\s*\]/
      # The index's book blocks: div.arm (the Old and New Testament),
      # div.arm-blue (the nine deuterocanonical books), div.kjv (the second
      # listing of 3Kings and Neh, folded into the first).
      BOOK_BLOCKS = "div.arm, div.arm-blue, div.kjv"
      # The Armenian cell of a chapter page: yellow in the Old and New
      # Testament, blue in the nine deuterocanonical books (the index's
      # arm-blue blocks). A page-shape test on the yellow alone ledgered
      # all 145 deuterocanonical chapters as "no text".
      ARMENIAN_COLOURS = %w[#FFFFCC #EEEEFF].freeze
      ARMENIAN_CELLS = ARMENIAN_COLOURS.map { |colour| "//td[@bgcolor='#{colour}']" }.join(" | ").freeze

      # Upstream's book code → OSIS book id, in the index's order (OT,
      # deuterocanon, NT). The Kingdoms numbering of the Greek and Armenian
      # Bibles: 1Kings–4Kings = 1–2 Samuel, 1–2 Kings.
      BOOKS = {
        "Gen" => "Gen", "Ex" => "Exod", "Lev" => "Lev", "Num" => "Num", "Deut" => "Deut",
        "Josh" => "Josh", "Judg" => "Judg", "Ruth" => "Ruth", "1Kings" => "1Sam", "2Kings" => "2Sam",
        "3Kings" => "1Kgs", "4Kings" => "2Kgs", "1Chron" => "1Chr", "2Chron" => "2Chr", "Ezra" => "Ezra",
        "Neh" => "Neh", "Esther" => "Esth", "Job" => "Job", "Ps" => "Ps", "Prov" => "Prov",
        "Eccles" => "Eccl", "Song" => "Song", "Is" => "Isa", "Jer" => "Jer", "Lam" => "Lam",
        "Ezek" => "Ezek", "Dan" => "Dan", "Hos" => "Hos", "Joel" => "Joel", "Amos" => "Amos",
        "Obad" => "Obad", "Jon" => "Jonah", "Mic" => "Mic", "Nahum" => "Nah", "Hab" => "Hab",
        "Zeph" => "Zeph", "Hag" => "Hag", "Zech" => "Zech", "Mal" => "Mal",
        "Tob" => "Tob", "Judith" => "Jdt", "Wis" => "Wis", "Sir" => "Sir", "Bar" => "Bar",
        "1Mac" => "1Macc", "2Mac" => "2Macc", "3Mac" => "3Macc", "1Esdras" => "1Esd",
        "Mt" => "Matt", "Mk" => "Mark", "Lk" => "Luke", "Jn" => "John", "Acts" => "Acts", "Rom" => "Rom",
        "1Cor" => "1Cor", "2Cor" => "2Cor", "Gal" => "Gal", "Eph" => "Eph", "Phil" => "Phil",
        "Col" => "Col", "1Thess" => "1Thess", "2Thess" => "2Thess", "1Tim" => "1Tim", "2Tim" => "2Tim",
        "Tit" => "Titus", "Philem" => "Phlm", "Heb" => "Heb", "Jas" => "Jas", "1Pet" => "1Pet",
        "2Pet" => "2Pet", "1Jn" => "1John", "2Jn" => "2John", "3Jn" => "3John", "Jude" => "Jude",
        "Rev" => "Rev"
      }.freeze
      DEUTEROCANON = %w[Tob Judith Wis Sir Bar 1Mac 2Mac 3Mac 1Esdras].freeze
      # The one-time release (PacedCrawl::Release) of the pages the
      # yellow-cell page test ledgered: every "no-text" chapter page of a
      # deuterocanonical book — the chapter links of the held index's
      # div.arm-blue blocks, which the page id itself names (t<code>_<n>.htm,
      # <code> in DEUTEROCANON; 145 pages on the live index). Read off the
      # id, never the index, so a status read of the ledger can count it.
      # Run once under its marker: a page truly empty upstream is ledgered
      # again by the slice that re-asks it, and stays ledgered.
      YELLOW_CELL_RELEASE = Nabu::PacedCrawl::Release.new(
        name: "blue-cells-2026-12", ledger_class: NO_TEXT,
        select: ->(id) { DEUTEROCANON.include?(id.to_s.match(CHAPTER_LINK)&.[](1)) },
        note: "re-asking %<count>d pages ledgered no-text under the yellow-cell rule"
      )
      NEW_TESTAMENT = BOOKS.keys.drop_while { |code| code != "Mt" }.freeze

      CREDIT = "Arak29 Charitable Foundation (arak29.org) — Classical Armenian Bible [1895 Constantinople]"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Classical Armenian Bible (1895 Constantinople), lemmatized — Arak29 Charitable Foundation",
        license: "No public licence stated (every page's footer, verbatim: \"Copyright (C) 2023\"); the " \
                 "underlying text, the 1895 Constantinople print of the Classical Armenian Bible, is public " \
                 "domain. Admitted with credit to the Arak29 Charitable Foundation, for non-commercial use — " \
                 "the terms the foundation is recorded as granting for its digital editions of Classical " \
                 "Armenian texts (UD Classical Armenian-CAVaL README)",
        license_class: "nc",
        upstream_url: INDEX_URL,
        parser_family: "arak29-html",
        credit: CREDIT
      )

      # One book of the index: upstream's code, its titles and page labels.
      Book = Data.define(:code, :armenian_title, :english_title, :pages) do
        def page_files = pages.map { |label| "t#{code}_#{label}.htm" }
      end
      # The index, parsed: books in order, the linked note page per book
      # code, the variant-series files, the heading's year and place.
      Index = Data.define(:books, :notes, :variants, :heading, :year, :place) do
        # The crawl order: each book's chapter pages, then its note page.
        def universe
          books.flat_map { |book| book.page_files + [notes[book.code]].compact }
        end

        def chapter_count = books.sum { |book| book.pages.size }
      end
      # One verse row of a chapter page.
      Row = Data.define(:label, :text, :tokens, :markers, :kjv_label, :kjv_ref)

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "arak29 Bible index", zip_url: INDEX_URL, metadata_url: nil,
          state_subdir: "", liveness_only: true
        )]
      end

      def self.osis(code) = BOOKS[code]&.downcase

      # -- the page readers (class methods: pure functions of the HTML) -------

      # The book index → Index.
      def self.index(html)
        doc = Nokogiri::HTML(html)
        books = {}
        doc.css(BOOK_BLOCKS).each do |block|
          labels = block.css("a[href]").filter_map { |a| File.basename(a["href"].to_s).match(CHAPTER_LINK) }
          next if labels.empty?

          code = labels.first[1]
          book = books[code] ||= book_from(code, block.at_css("h4")&.text)
          labels.each { |m| book.pages << m[2] if m[1] == code && !book.pages.include?(m[2]) }
        end
        notes = {}
        variants = []
        doc.css("div.footnote a[href]").each do |a|
          name = File.basename(a["href"].to_s)
          match = name.match(NOTES_LINK) or next
          match[2].empty? ? notes[match[1]] ||= name : variants << name
        end
        heading = clean(doc.at_css("h1")&.text)
        year, place = heading.to_s.match(HEADING)&.captures
        Index.new(books: books.values.map { |b| b.with(pages: b.pages.dup.freeze) }, notes: notes,
                  variants: variants.uniq, heading: heading, year: year&.to_i, place: place)
      end

      def self.book_from(code, title)
        title = clean(title).to_s.sub(/\s*\(#{Regexp.escape(code)}\)\z/, "")
        armenian, english = title.split(" / ", 2)
        Book.new(code: code, armenian_title: armenian, english_title: english, pages: [])
      end
      private_class_method :book_from

      # A chapter page → [Row], in page order; [] when it holds no verse row.
      def self.rows(html)
        doc = Nokogiri::HTML(html)
        doc.xpath(ARMENIAN_CELLS).filter_map do |cell|
          label = clean(cell.at_xpath("./b")&.text) or next
          kjv = cell.next_element if cell.next_element&.[]("bgcolor") == "#DDFFDD"
          text, tokens, markers = read_cell(cell)
          kjv_label = clean(kjv&.at_xpath("./b")&.text)
          Row.new(label: label, text: text, tokens: tokens, markers: markers,
                  kjv_label: kjv_label == label ? nil : kjv_label,
                  kjv_ref: kjv && clean(kjv.text).to_s[KJV_REF, 1])
        end
      end

      # The verse cell's text (label and note markers out), its word tokens
      # and its marker numbers.
      def self.read_cell(cell)
        buffer = +""
        tokens = []
        markers = []
        cell.children.each do |node|
          case node.name
          when "b" then next
          when "sup"
            number = node.to_html[MARKER, 1]
            markers << number.to_i if number
          when "br" then buffer << " "
          when "a"
            next unless node["title"]

            buffer << node.text
            tokens << token(node)
          else buffer << node.text
          end
        end
        [buffer.gsub(/[[:space:]]+/, " ").strip, tokens, markers]
      end
      private_class_method :read_cell

      def self.token(node)
        { "form" => Normalize.nfc(node.text.strip) }.merge(analysis(node["title"]))
                                                    .merge("lemma_id" => node["wordid"].to_s[/\A\d+\z/],
                                                           "form_id" => node["href"].to_s[/\Aw(\d+)\.htm\z/, 1])
                                                    .compact
      end
      private_class_method :token

      # A word's title → {"lemma", "morph", "gloss"}; an unexpected shape
      # rides verbatim as "analysis".
      def self.analysis(title)
        match = title.to_s.match(TITLE)
        return { "analysis" => Normalize.nfc(title.to_s.strip) } unless match

        gloss = match[:gloss].to_s.strip
        { "lemma" => Normalize.nfc(match[:lemma].strip), "morph" => match[:morph],
          "gloss" => gloss.empty? ? nil : Normalize.nfc(gloss) }.compact
      end

      # A note page → {n => [texts]} (a number the page repeats keeps every
      # entry, so the resolver can tell it is ambiguous).
      def self.notes(html)
        body = Nokogiri::HTML(html).at_xpath("//body") or return {}
        entries = Hash.new { |hash, key| hash[key] = [] }
        current = nil
        buffer = +""
        flush = lambda do
          entries[current] << Normalize.nfc(buffer.gsub(/[[:space:]]+/, " ").strip) if current
          buffer = +""
        end
        body.children.each do |node|
          if node.name == "a" && node["name"].to_s.match?(/\A\d+\z/)
            flush.call
            current = node["name"].to_i
          elsif current.nil? || node.name == "b"
            next
          elsif node.name == "hr"
            break
          elsif node.name == "br"
            buffer << " "
          else
            buffer << node.text
          end
        end
        flush.call
        entries.default_proc = nil
        entries
      end

      # A marker's note: {"n", "text"} when the page carries entry n once.
      def self.resolve(number, notes)
        texts = notes.fetch(number, [])
        texts.size == 1 && !texts.first.empty? ? { "n" => number, "text" => texts.first } : { "n" => number }
      end

      def self.clean(value)
        text = value.to_s.gsub(/[[:space:]]+/, " ").strip
        text.empty? ? nil : Normalize.nfc(text)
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
        index_note = refresh_index!(workdir, progress)
        crawl = page_crawl(workdir, progress: progress)
        @sleeper.call(@delay) if @delay.positive?
        report = crawl.slice!
        lines = report.lines
        lines.each { |line| progress&.call("#{line}\n") }
        abort_outage!(report) if report.outage_aborted?
        Nabu::FetchReport.new(sha: crawl_sha(workdir, crawl.ledger), fetched_at: Time.now,
                              notes: ([index_note] + lines).join("; "))
      end

      # The chain runner's seam (rake crawl:chain): the one paced lane.
      def paced_crawls(workdir, progress: nil)
        { PAGE_CRAWL.name => page_crawl(workdir, progress: progress) }
      end

      # The crawl-list hook (PacedCrawl.seeds_census?): a crawl started on
      # a never-synced tree fetches the index first (one GET, defended as
      # #fetch defends it); a held index is left to the syncs. The index's
      # note, or nil when it was held.
      def ensure_crawl_census!(workdir, progress: nil)
        return nil if held_index(workdir)

        refresh_index!(workdir, progress)
      end

      # The page lane over +workdir+: the held index's pages in order
      # (narrowed by +only+), held = book/<page>. Its one-time release runs
      # with the lane's next slice, whichever path takes it (#fetch, or the
      # crawl runner through #paced_crawls); building the lane writes
      # nothing.
      def page_crawl(workdir, progress: nil)
        Nabu::PacedCrawl::Engine.new(
          spec: PAGE_CRAWL.with(delay: @delay, slice: @slice, timeout_backoff: @timeout_backoff),
          dir: workdir, progress: progress, sleeper: @sleeper, releases: [YELLOW_CELL_RELEASE],
          universe: -> { universe(workdir) },
          held: ->(name) { File.file?(page_path(workdir, name)) },
          fetch_one: ->(name) { fetch_page!(workdir, name) }
        )
      end

      # The held index, read offline; nil when it was never fetched.
      def held_index(workdir)
        path = page_path(workdir, INDEX_FILE)
        return nil unless File.file?(path)

        self.class.index(SourceRead.utf8_file(path, label: "#{SLUG} index"))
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
        meta = document_ref.metadata
        dir = File.dirname(document_ref.path)
        notes = read_notes(dir, meta["notes_page"])
        tally = { "markers" => 0, "resolved" => 0 }
        passages = []
        seen = Set.new
        labels = meta.fetch("pages")
        labels.each do |label|
          read_page!(passages, seen, urn: document_ref.id, page: label, labels: labels, notes: notes, tally: tally,
                                     path: File.join(dir, "t#{meta['book']}_#{label}.htm"))
        end
        raise ParseError, "#{document_ref.path}: no passage carries text" if passages.empty?

        metadata = document_metadata(meta).merge("notes" => tally["markers"].zero? ? nil : tally).compact
        document = Nabu::Document.new(urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
                                      title: meta["title"], metadata: metadata)
        passages.each { |passage| document << passage }
        document
      end

      private

      # One chapter page's verses onto +passages+; +seen+ guards the urns,
      # +labels+ are the book's page labels (a repeat's suffix avoids them).
      def read_page!(passages, seen, urn:, page:, labels:, path:, notes:, tally:)
        rows = self.class.rows(SourceRead.utf8_file(path, label: SLUG))
        raise ParseError, "#{path}: no verse rows — not a chapter page" if rows.empty?

        split = page.include?("_")
        rows.each do |row|
          chapter, verse = row.label.match(VERSE_LABEL)&.captures
          raise ParseError, "#{path}: unreadable verse label #{row.label.inspect}" unless verse

          chapter = page if split
          passage_urn = "#{urn}:#{chapter}.#{verse}"
          repeated = !seen.add?(passage_urn)
          passage_urn = repeat_urn(seen, urn: urn, chapter: chapter, verse: verse, labels: labels) if repeated
          next if row.text.empty?

          passages << passage(passage_urn, row, page: split ? page : nil, repeated: repeated, notes: notes,
                                                tally: tally, sequence: passages.size + 1)
        end
      end

      # A verse label the book already cited (a restarted sequence — the
      # Greek Psalm 9's second half, the Greek additions at Prov 24 and
      # Song 8 — or a label printed twice, Ex 39:34 for 39:37) cites under
      # <chapter>_<k>, the split-page shape: the first k that is neither a
      # page label of the book nor already cited.
      def repeat_urn(seen, urn:, chapter:, verse:, labels:)
        (1..).each do |k|
          label = "#{chapter}_#{k}"
          next if labels.include?(label)

          candidate = "#{urn}:#{label}.#{verse}"
          return candidate if seen.add?(candidate)
        end
      end

      def passage(urn, row, page:, repeated:, notes:, tally:, sequence:)
        resolved = row.markers.map { |number| self.class.resolve(number, notes) }
        tally["markers"] += resolved.size
        tally["resolved"] += resolved.count { |note| note.key?("text") }
        annotations = { "tokens" => row.tokens, "notes" => resolved.empty? ? nil : resolved,
                        "kjv_verse" => row.kjv_label, "kjv_ref" => row.kjv_ref, "page" => page,
                        "repeated_label" => (row.label if repeated) }.compact
        Nabu::Passage.new(urn: urn, language: LANGUAGE, sequence: sequence, annotations: annotations,
                          text: SourceRead.nfc(row.text, language: LANGUAGE, source: SLUG))
      end

      def read_notes(dir, name)
        return {} unless name

        path = File.join(dir, name)
        File.file?(path) ? self.class.notes(SourceRead.utf8_file(path, label: SLUG)) : {}
      end

      def document_metadata(meta)
        {
          "book" => meta["book"], "osis" => meta["osis"], "armenian_title" => meta["armenian_title"],
          "english_title" => meta["english_title"], "testament" => meta["testament"], "canon" => meta["canon"],
          "pages" => meta["pages"], "missing_pages" => meta["missing_pages"], "notes_page" => meta["notes_page"],
          "edition" => meta["edition"], "pub_place" => meta["place"], "date" => edition_date(meta),
          "script" => "Armn", "source_url" => format(PAGE_URL, "t#{meta['book']}_#{meta['pages'].first}.htm")
        }.compact
      end

      def edition_date(meta)
        year = meta["year"] or return nil

        { "not_before" => year, "not_after" => year, "class" => "edition",
          "raw" => "#{year} — the print the site transcribes (upstream heading \"#{meta['edition']}\"; " \
                   "each chapter page \"[(#{year})]\")" }
      end

      # -- the index ---------------------------------------------------------

      # GET the index, defend it, land it.
      def refresh_index!(workdir, progress)
        progress&.call("#{SLUG} index: #{INDEX_URL}\n")
        response, = Nabu::RedirectFollow.get(INDEX_URL, http: @http, error: Nabu::FetchError,
                                                        headers: { "User-Agent" => @user_agent })
        html = response.body.to_s.dup.force_encoding(Encoding::UTF_8)
        index = self.class.index(html)
        raise FetchError, "#{SLUG}: the index lists no chapter page — a reshaped or maintenance page" if
          index.chapter_count.zero?

        held = held_index(workdir)&.chapter_count
        if held && index.chapter_count < (held * INDEX_FLOOR).floor
          raise FetchError, "#{SLUG}: the index lists #{index.chapter_count} chapter pages against #{held} held " \
                            "— a truncated page, nothing written"
        end
        write_atomic!(page_path(workdir, INDEX_FILE), html)
        unknown = index.books.map(&:code).reject { |code| BOOKS.key?(code) }
        "index: #{index.books.size} books, #{index.chapter_count} chapter pages + #{index.notes.size} note pages " \
          "(+ #{index.variants.size} variant-series pages, never fetched)" \
          "#{"; unknown book codes #{unknown.join(', ')}" unless unknown.empty?}"
      end

      def universe(workdir)
        names = held_index(workdir)&.universe || []
        @only ? names & @only : names
      end

      # -- the crawl ---------------------------------------------------------

      def abort_outage!(report)
        ids = report.outage[:ids]
        raise FetchError, "#{SLUG} crawl aborted — upstream outage: #{ids.size} consecutive page(s) failed " \
                          "(#{ids.join(', ')}); nothing ledgered for the run, the next sync resumes here"
      end

      # One GET → a PacedCrawl::Outcome: :ok (the page held), :denied (a
      # refusal), :timeout (transport timeout), :unserved (a 5xx, or a 200
      # that is not the page asked for).
      def fetch_page!(workdir, name)
        response, = Nabu::RedirectFollow.get(
          format(PAGE_URL, name), http: @http, error: Nabu::FetchError,
                                  accept: [200, *DENIED_STATUSES, *SERVER_ERRORS],
                                  headers: { "User-Agent" => @user_agent }
        )
        return outcome(:denied, response) if DENIED_STATUSES.include?(response.status)
        return outcome(:unserved, response) if SERVER_ERRORS.include?(response.status)

        body = response.body.to_s.b
        # A 200 that is not the page asked for (a maintenance page) is no
        # verdict: the engine's unserved rule — after the yellow-cell
        # release the full read ledgered no page as without text.
        return outcome(:unserved, response) unless page_shaped?(name, body)

        write_atomic!(page_path(workdir, name), body) unless File.file?(page_path(workdir, name))
        outcome(:ok, response)
      rescue Nabu::FetchError => e
        Nabu::PacedCrawl.timeout_outcome(e)
      end

      # A chapter page carries the Armenian verse cells; a note page its
      # "Footnotes" header and numbered entries.
      def page_shaped?(name, body)
        if name.match?(NOTES_LINK)
          body.include?("Footnotes") && body.include?("<a name=")
        else
          ARMENIAN_COLOURS.any? { |colour| body.include?("bgcolor='#{colour}'") }
        end
      end

      def outcome(status, response, ledger_class: nil)
        Nabu::PacedCrawl::Outcome.from_body(status, http_status: response.status, body: response.body,
                                                    ledger_class: ledger_class)
      end

      def write_atomic!(target, body)
        FileUtils.mkdir_p(File.dirname(target))
        File.binwrite("#{target}.tmp", body)
        File.rename("#{target}.tmp", target)
      end

      def page_path(workdir, name) = File.join(workdir, BOOK_DIRNAME, name)

      # The crawl identity: the held pages' bytes and the ledgered classes
      # (the index is the census, not text).
      def crawl_sha(workdir, ledger)
        pages = Dir.glob(File.join(workdir, BOOK_DIRNAME, "*.htm")).map do |path|
          [File.basename(path), Digest::SHA256.file(path).hexdigest]
        end
        classes = LEDGER_CLASSES.map { |key| ledger.fetch(key, []).sort }
        Digest::SHA256.hexdigest(JSON.generate([pages.sort, *classes]))
      end

      # -- discovery ---------------------------------------------------------

      def scan(workdir)
        result = { refs: [], skipped: [], unrecognized: [] }
        index = held_index(workdir)
        paths = Dir.glob(File.join(workdir, BOOK_DIRNAME, "*")).select { |path| File.file?(path) }
        files = paths.map { |path| File.basename(path) }.reject { |name| name.start_with?(".") }.to_set
        unless index
          result[:unrecognized] << "#{BOOK_DIRNAME}/#{INDEX_FILE} absent — the index was never fetched" if
            files.any?
          return result
        end

        ledgered = ledgered(workdir)
        index.books.each { |book| book_ref(workdir, index, book, files, ledgered, result) }
        classify_files(index, files, result)
        result[:unrecognized].concat(stray_files(workdir))
        result
      end

      def book_ref(workdir, index, book, files, ledgered, result)
        osis = self.class.osis(book.code)
        unless osis
          result[:unrecognized] << "#{book.code}: a book code with no OSIS id — never minted"
          return
        end

        notes_page = index.notes[book.code]
        wanted = book.page_files + [notes_page].compact
        settled = wanted.count { |name| files.include?(name) || ledgered.include?(name) }
        if settled < wanted.size
          held = wanted.count { |name| files.include?(name) }
          result[:skipped] << "#{book.code}: awaiting the crawl — #{held} of #{wanted.size} pages held"
          return
        end

        pages = book.pages.select { |label| files.include?("t#{book.code}_#{label}.htm") }
        if pages.empty?
          result[:skipped] << "#{book.code}: no chapter page served (#{book.pages.size} refused) — nothing to mint"
          return
        end

        missing = wanted.reject { |name| files.include?(name) }
        result[:refs] << Nabu::DocumentRef.new(
          source_id: SLUG, id: "#{URN_PREFIX}#{osis}",
          path: File.expand_path(page_path(workdir, "t#{book.code}_#{pages.first}.htm")),
          metadata: {
            "book" => book.code, "osis" => osis, "pages" => pages,
            "title" => [book.armenian_title, book.english_title].compact.join(" / "),
            "armenian_title" => book.armenian_title, "english_title" => book.english_title,
            "testament" => self.class::NEW_TESTAMENT.include?(book.code) ? "nt" : "ot",
            "canon" => DEUTEROCANON.include?(book.code) ? "deuterocanonical" : nil,
            "notes_page" => (notes_page if files.include?(notes_page.to_s)),
            "missing_pages" => missing.empty? ? nil : missing,
            "edition" => index.heading, "year" => index.year, "place" => index.place
          }.compact
        )
      end

      # Every file in book/ the books did not claim: the rejected grains by
      # rule, anything else unrecognized.
      def classify_files(index, files, result)
        claimed = index.universe.to_set << INDEX_FILE
        files.sort.each do |name|
          next if claimed.include?(name)

          note = file_verdict(name)
          note ? result[:skipped] << "#{BOOK_DIRNAME}/#{name}: #{note}" : result[:unrecognized] << unclaimed(name)
        end
      end

      def file_verdict(name)
        if (match = name.match(NOTES_LINK)) && match[2] == "."
          "the unanchored variant-reading series — rejected grain, skipped by rule"
        elsif name.match?(POPUP_FILE)
          "a one-note popup (the note page carries it) — rejected grain, skipped by rule"
        elsif name.match?(WORD_FILE)
          "a word concordance page (the analysis rides each word) — rejected grain, skipped by rule"
        end
      end

      def unclaimed(name)
        if name.match?(CHAPTER_LINK) || name.match?(NOTES_LINK)
          "#{BOOK_DIRNAME}/#{name}: a chapter page the held index does not list"
        else
          "#{BOOK_DIRNAME}/#{name}: not a Bible page"
        end
      end

      # Files outside book/ (dotfiles — the ledger — the attic and a README
      # excepted).
      def stray_files(workdir)
        Dir.glob(File.join(workdir, "**", "*"))
           .select { |path| File.file?(path) }
           .reject { |path| path.include?("/#{ATTIC_DIRNAME}/") || File.basename(path).start_with?(".") }
           .reject { |path| path.start_with?(File.join(workdir, BOOK_DIRNAME, "")) }
           .reject { |path| File.basename(path).casecmp?("readme.md") }
           .map { |path| "#{path.delete_prefix("#{workdir}/")}: non-corpus file" }
      end

      # Every page id the crawl ledgered terminally.
      def ledgered(workdir)
        path = File.join(workdir, LEDGER_FILE)
        return Set.new unless File.file?(path)

        doc = JSON.parse(SourceRead.utf8_file(path, label: "#{SLUG} crawl ledger"))
        LEDGER_CLASSES.flat_map { |key| Array(doc[key]) }.to_set
      rescue JSON::ParserError
        Set.new
      end
    end
  end
end
