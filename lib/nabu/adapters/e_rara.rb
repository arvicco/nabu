# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "nokogiri"

require_relative "../manual_drop"
require_relative "../redirect_follow"
require_relative "../fetch/zip_fetch"
require_relative "../fetch/wiki_fetch"
require_relative "../normalize"
require_relative "../paced_crawl"
require_relative "source_read"

module Nabu
  module Adapters
    # e-rara: the pre-1800 Latin and Greek prints of e-rara.ch, the
    # platform for digitized rare books from Swiss libraries (run by the
    # ETH Library Zurich on a Visual Library server) — the holdings of the
    # Universitätsbibliothek Basel, the Zentralbibliothek Zürich, the ETH
    # Library, the Bibliothèque de Genève, the university libraries of
    # Bern, Lausanne, Fribourg and Lucerne and the Stiftsbibliothek St.
    # Gallen: Basel and Zurich incunabula and Reformation-era printing,
    # academic disputations of the Swiss and German universities, the
    # learned Latin of the sixteenth to eighteenth centuries, Greek
    # editions of the classics and the Fathers.
    #
    # == The title list — a mailed delivery (the Manual Adapter pattern)
    #
    # e-rara delivered, by email on 2026-11-25, the list of its pre-1800
    # Latin/Greek titles: pre-latin-greek-1800.csv, semicolon-separated,
    # UTF-8 with a BOM, header "tcaption;type;otid;release.value;
    # idx.language;idx.date;parent.type;parent.caption;;", 29,444 rows
    # (29,441 distinct otids). The list is the crawl's census; it has no
    # URL, so it enters canonical through ManualDrop (docs/manual/
    # e-rara.md): dropped as incoming/e-rara/pre-latin-greek-1800.csv,
    # moved into canonical/e-rara/ with its .manual-fetch.json pin. Titles
    # carrying semicolons or quote runs break the CSV quoting in a few
    # rows (and three rows lose a field), so a row is read by its ANCHOR
    # — the first ";<type>;<digits>;" run, the type a lower-case token
    # and the digits the otid — and the fields after it are classified by
    # shape (the release value, the language codes, the year). A line
    # without the anchor is unrecognized, never guessed.
    #
    # == Upstream's delivery grains (enumerated 2026-11-28)
    #
    # By list type (the whole list read by the anchor rule, 2026-11-28 —
    # 29,444 rows, 29,444 distinct otids): book 21,861 · cartographic
    # 6,861 · multivolumework 645 · illustration_document 51 ·
    # notated_music 17 · fulltome 7 · journal 2. Per title the server
    # answers: the OAI-PMH record (metadataPrefix mods — the catalogue
    # record with the rights statement; mets — the same MODS plus the page
    # structure and per-page file groups), the per-title plain text
    # (download/fulltext/plain/<otid> — every text-bearing page's OCR
    # joined, pages separated by one blank line; 404 when the title has
    # no OCR), the per-page ALTO and plain text (one request per page),
    # page images and a PDF. Taken: the per-title plain text + the MODS
    # record — two requests per title, where the page-level routes cost
    # one request per page (the census measured a median of 72 and a mean
    # of 235 pages per book, ~5 million requests for the list).
    # - book (and the volumes of a multi-volume work) → THE DOCUMENT
    #   GRAIN, urn:nabu:e-rara:<otid>.
    # - multivolumework / journal → EXPANDED, never taken whole: a work's
    #   own plain text is its volumes' texts joined by a blank line
    #   (verified byte for byte on a two-volume work, 2026-11-28; 36 MB
    #   for one sampled four-volume work), and a multivolumework's volumes
    #   are NOT rows of the list (none of the sampled works' volumes is;
    #   a journal's parts are, as book rows). The works lane fetches the
    #   work's METS (works/<otid>.xml — no pages, ~15 KB), whose logical
    #   structMap points (mptr, in the work's own child divs) at the
    #   volume records; each volume joins the titles lane as its own
    #   title, in the work's place.
    # - fulltome / notated_music → taken like book when they serve text
    #   (the text route decides; a title without OCR ledgers "no-text").
    #   A fulltome is a volume whose work is also listed; it is one title,
    #   asked once.
    # - cartographic / illustration_document → REJECTED: single sheets
    #   (maps, views, plates) with no OCR route — all 15 sampled
    #   cartographic sheets answered 404 on the text route. Skipped by
    #   rule from the list, counted per type, never fetched.
    #
    # == The census (2026-11-28, seeded sample of the list, METS + text)
    #
    # 150 book rows sampled (Random seed 20261128): 125 (83.3 %) serve OCR
    # text, 25 answer 404 (no FULLTEXT file group in their METS). Text
    # titles: median 42 / mean 213 pages, median 1,381 bytes of text per
    # page; median 52 KB / mean 261 KB of text per title. Every sampled
    # cartographic (15) and illustration_document (5) row answered 404.
    # Rights as served per title (MODS accessCondition), all 196 sampled
    # rows: "PDM 1.0" (https://creativecommons.org/publicdomain/mark/1.0/)
    # 195, "CC BY-SA 4.0" 1 (a multi-volume Pliny, Geneva 1601) — so the
    # statement is read per title, never assumed. See docs/02-sources.md
    # for the whole-list estimate.
    #
    # == Passages — one per text-bearing page (declared)
    #
    # The plain text joins the pages that carry OCR, in page order, with
    # one blank line between them; a page without OCR contributes nothing
    # (checked page by page against the per-page route on three census
    # titles, 13/14/28 pages: the blank-line blocks equal the non-empty
    # pages one for one — 11/12/27 — and no page text carries a blank line
    # of its own; the per-title route keeps long s and dashes that the
    # per-page route folds to s and "-", so it is the richer reading).
    # So a passage is one such block — one PAGE THAT CARRIES TEXT, in page
    # order, cited by its ordinal among the text-bearing pages
    # (…:22529418:12), NOT by the printed or physical page number, which
    # the per-title text does not state (annotations text_page). Letterless
    # blocks (rules, ornaments read as punctuation) mint nothing and are
    # counted in metadata pages_letterless; ordinals count every block, so
    # a skipped one leaves an honest gap.
    #
    # The OCR is e-rara's own, UNCORRECTED (long s read as f, ligatures,
    # broken Greek): every document carries text_nature "machine-ocr" and
    # the ocr_note. Nothing is corrected (canonical means canonical).
    #
    # == The first slice (2026-11-28) — what the harvest actually costs
    #
    # 1,000 ids: 647 work records (634 held, 13 without volumes) and 353
    # Greek-bearing titles printed 1483–1561 (236 held, 117 without OCR
    # text) → 236 documents / 106,677 page passages, 408 MB on disk,
    # 35 minutes of fetching. The server answers a work record in about
    # 1.4 s and a title's text in several seconds, so the pace is set by
    # its latency, not by DELAY: about 3.4 s a title, which puts the rest
    # of the list (about 23,800 titles and volumes) near 22 hours of
    # fetching. These early Greek folios are also far heavier than the
    # census sample's mean (1.7 MB a title against 261 KB).
    # OCR quality on Greek type is uneven: of the 68,176 pages in
    # documents claimed grc, 32,040 are mostly Greek letters and 26,196
    # hold none (Latin pages of bilingual editions, or Greek type read as
    # Latin noise).
    #
    # == The second slice (2026-11-29) — ordinary titles
    #
    # 1,000 title ids, no work records left: 633 held, 367 without OCR
    # text → 869 documents / 273,826 page passages held in all, 919 MB
    # on disk. 45 minutes of fetching: about 2.7 s a title, 0.8 MB a held
    # title. On these figures the rest of the list is near 17 hours of
    # fetching and on the order of 12 GB.
    #
    # == Page language by script (declared)
    #
    # The document's language is the record's claim (see Axes). A PAGE
    # takes the language of its own letters only where that is honest:
    # when the record names BOTH grc and lat, a page of PAGE_MIN_LETTERS+
    # letters whose letters are GREEK_PAGE_SHARE+ Greek is grc, and one
    # whose letters are LATIN_PAGE_SHARE+ Latin is lat; a shorter page
    # (running heads, signatures, plate noise) or a mixed one (interlinear
    # polyglots, commentaries with Greek lemmata) keeps the document's
    # language. Neither label is given when another claimed language is
    # printed in the same script (deu or fra beside lat: Latin letters
    # cannot tell them apart). A record naming one language never
    # relabels: a
    # Greek-claimed page without a Greek letter is bad OCR, not Latin, and
    # is counted in the figure below. Greek type read as Latin letters on a
    # bilingual record reads lat by its letters — the figure cannot see it
    # either; only the Greek-only claims expose that noise. Metadata
    # page_languages tallies the labels on a bilingual record. The text is
    # normalized as its page's language. Measured on the held asset
    # (2026-11-29, 512 documents, 196,228 passages): 60,521 pages change
    # language — 55,726 grc → lat (the Latin pages of grc-first bilingual
    # records), 4,754 lat → grc (the Greek pages of lat-first ones), 41
    # heb → lat (the Latin pages of heb-first polyglots).
    #
    # == The OCR-quality figure (per document, declared)
    #
    # Over the lettered pages, against the scripts the record's languages
    # are printed in (LANGUAGE_SCRIPTS): ocr_claimed_scripts;
    # ocr_claimed_script_letter_share — the share of all letters in a
    # claimed script; ocr_claimed_script_page_share — the share of pages
    # whose letters are at least half in a claimed script;
    # ocr_pages_without_claimed_script — pages with no letter of any
    # claimed script. Shares are rounded to 4 places (the ottoman-ocr
    # ocr_latin_line_share shape). A document claiming no scripted
    # language carries none. Bad OCR is visible before reading: on the
    # held asset (2026-11-29, 512 documents) 6,854 pages in 52 documents
    # hold no letter of a claimed script — 6,629 of them in the 81
    # Greek-only claims, 225 in two grc+heb ones — and the ten worst
    # titles (figure 0: Greek type read as Latin letters throughout, the
    # 1531 Basel Aristotle's 1,191 pages among them) are all Greek-only
    # claims but one grc+heb. The bilingual claims
    # count Latin letters as claimed, so their noise stays hidden (above).
    #
    # == Axes (all from the record; the list is the fallback)
    #
    # Language: the record's language codes (MARC / ISO 639-2/B), the
    # first real one (mul/und/zxx skipped) as the claim, every code in
    # metadata; 639-2/B maps to 639-3 (LANGUAGE_MAP), MARC gre (legacy
    # Greek of every period) claims grc on these pre-1800 prints. Date:
    # the record's encoded dateIssued years (keyDate, or a start/end pair)
    # → the print-year envelope, class EDITION; the transcribed imprint
    # date is raw. Place: the imprint place as transcribed ("Basileae",
    # "Tiguri"), brackets stripped; s.l. names none; the marccountry code
    # rides as place_country. Kind: the record's genre labels (GND
    # content type, MARC genre terms) fold in config/kind_map.yml.
    # Rights: the record's accessCondition (text + URL) per title. Also
    # carried: names with their MARC relator roles and GND ids (author =
    # the aut / primary names), publisher, extent, statement of
    # responsibility, DOI permalink, VD16/VD17 numbers, holding library
    # and shelfmark, the host work and volume number of a volume.
    #
    # == License (the grant)
    #
    # e-rara granted, by email on 2026-11-25, an OAI-PMH harvest of these
    # titles for a personal, non-commercial research library at up to 10
    # requests per second, reduced on any trouble → research_private (held
    # locally, never redistributed). The crawl paces at 2 requests per
    # second. Every sampled title is itself marked Public Domain Mark 1.0
    # by e-rara; the per-title statement rides metadata rights.
    #
    # == The paced, resumable crawl (the paced-crawl rail, architecture §19)
    #
    # Two lanes under ONE budget of SLICE ids per sync, works first:
    # WORKS_CRAWL (one METS GET per multivolumework/journal, held =
    # works/<otid>.xml, ledger .e-rara-works.json) then TITLES_CRAWL (held
    # = records/<otid>.xml AND text/<otid>.txt, ledger .e-rara-crawl.json;
    # the text GET first — a 404 ledgers "no-text" without the record GET
    # — then the MODS GET; the record lands first, the text last). Ledgered
    # and never re-asked: no-text, letterless (a 200 text without a
    # letter), no-record (an OAI error answer), no-volumes (a work METS
    # naming none), denied (401/403/410), timeout-stuck. The CLEAN STOP
    # (reduce on trouble): a 429 or 503 ends the slice at once, the title
    # stays selectable. A 401/403 is a per-title denial only while the
    # site still answers its own Identify; when Identify is refused too
    # (a site-wide block, as seen 2026-11-25) the slice stops clean and
    # nothing is ledgered; the outage breaker drops a run of
    # OUTAGE_RUN timeouts unledgered. Request starts are spaced DELAY
    # apart across both lanes and both GETs of a title.
    #
    # Crawl order: the list's text-type rows, those whose languages name
    # Greek first, then by print year ascending, then otid — a work's
    # volumes in its place. A held work METS without volumes ledgers
    # "no-volumes".
    class ERara < Nabu::Adapter
      SLUG = "e-rara"
      LIST_NAME = "pre-latin-greek-1800.csv"
      LIST_HEADER = "tcaption;type;otid;release.value;idx.language;idx.date;parent.type;parent.caption"
      RECORDS_DIR = "records"
      TEXT_DIR = "text"
      WORKS_DIR = "works"
      LEDGER_FILE = ".e-rara-crawl.json"
      WORKS_LEDGER_FILE = ".e-rara-works.json"
      URN_PREFIX = "urn:nabu:e-rara:"

      OAI_URL = "https://www.e-rara.ch/oai"
      IDENTIFY_URL = "#{OAI_URL}?verb=Identify".freeze
      RECORD_URL = "#{OAI_URL}?verb=GetRecord&metadataPrefix=%s&identifier=oai:www.e-rara.ch:%s".freeze
      TEXT_URL = "https://www.e-rara.ch/download/fulltext/plain/%s"
      DOI_URL = "https://doi.org/%s"

      # const: the grant's ceiling is 10 requests/second; the crawl keeps
      # to 2 (request starts DELAY seconds apart). Never lower.
      DELAY = 0.5
      # census: 150 sampled books, 2026-11-28 — 83 % serve text, so a title
      # costs ~1.8 requests: ids per sync, ~1,830 requests ≈ 15 min of pace
      # plus transfer (~260 KB of text per book title) ≈ 20-25 min.
      SLICE = 1000
      # const: the rail's timeout policy (the mdz/korpus16 values)
      TIMEOUT_ATTEMPTS = 3
      TIMEOUT_BACKOFF = 5.0
      STUCK = "timeout-stuck"
      TIMEOUT_PATTERN = /transport error for .*(timeout|timed out|execution expired)/i
      # const: consecutive timeouts that mean the server is down, not the
      # titles (the outage breaker — the damos/niupepa value)
      OUTAGE_RUN = 3
      # const: HTTP semantics — the clean stop (reduce on trouble)
      HALT_STATUSES = [429, 503].freeze
      BLOCK_STATUSES = [401, 403].freeze
      # const: HTTP semantics — a per-title refusal, ledgered
      DENIED_STATUSES = [401, 403, 410].freeze
      NO_TEXT_STATUS = 404

      # The list types (see the header): taken, expanded, rejected.
      TEXT_TYPES = %w[book fulltome notated_music].freeze
      WORK_TYPES = %w[multivolumework journal].freeze
      REJECTED_TYPES = %w[cartographic illustration_document].freeze

      # The declared schedule (read by the phase slate): one cadence per
      # phase, three slices a phase. Basis: the rail's default cap, not a
      # measured or ratified cadence.
      SCHEDULE = Nabu::PacedCrawl::Schedule.new(cadence: :per_phase, slices_per_phase: 3, stop_after_zero_slices: 3)
      TITLES_CRAWL = Nabu::PacedCrawl::Spec.new(
        name: "titles", ledger_file: LEDGER_FILE,
        classes: { denied: "denied", empty: "no-text", timeout: STUCK },
        subclasses: { denied: ["no-record"], empty: ["letterless"] },
        delay: DELAY, slice: SLICE, timeout_attempts: TIMEOUT_ATTEMPTS, timeout_backoff: TIMEOUT_BACKOFF,
        schedule: SCHEDULE, outage_statuses: [:timeout], outage_run: OUTAGE_RUN
      )
      WORKS_CRAWL = Nabu::PacedCrawl::Spec.new(
        name: "works", ledger_file: WORKS_LEDGER_FILE,
        classes: { denied: "denied", empty: "no-volumes", timeout: STUCK },
        subclasses: { denied: ["no-record"] },
        delay: DELAY, slice: SLICE, timeout_attempts: TIMEOUT_ATTEMPTS, timeout_backoff: TIMEOUT_BACKOFF,
        schedule: SCHEDULE, outage_statuses: [:timeout], outage_run: OUTAGE_RUN
      )

      # ISO 639-2/B (MARC) → 639-3. Every other code the list carries (lat,
      # grc, heb, ita, eng, spa, arc …) is already the 639-3 tag. MARC gre
      # ("Greek, Modern") is the legacy all-periods code: on these pre-1800
      # prints it is the Greek of the classics and the Fathers → grc.
      LANGUAGE_MAP = {
        "ger" => "deu", "fre" => "fra", "dut" => "nld", "cze" => "ces", "gre" => "grc",
        "arm" => "hye", "per" => "fas", "rum" => "ron", "wel" => "cym", "ice" => "isl",
        "chi" => "zho", "geo" => "kat", "slo" => "slk", "alb" => "sqi", "baq" => "eus"
      }.freeze
      # Codes that claim no language (MARC "multiple", "undetermined",
      # "no linguistic content").
      NON_LANGUAGES = %w[mul und zxx].freeze
      UNDETERMINED = "und"
      GREEK = %w[grc gre].freeze

      # The page-script reading (see the header). const: measured on the
      # held asset 2026-11-29 (360 titles then held) — the 129,206 lettered
      # pages of the documents whose record names both grc and lat. Over
      # the pages of
      # 20+ letters the Greek share of the letters is bimodal: a Latin
      # mode at 0-5 % (92,687 pages), Latin pages quoting Greek in a trough
      # at 10-20 % (1,146 and 1,447 a 5 % bin), mixed pages (interlinear
      # polyglots, commentaries with Greek lemmata, facing columns) in a
      # hump at 20-50 % (peak 6,536 at 30-35 %), a trough at 50-65 %
      # (335-457 a bin), and the Greek mode at 70-90 % (Greek type
      # carries Latin-letter noise; peak 2,235 at 80-85 %) plus 695 at
      # 95-100 %. Pages under 40 letters (659, 0.5 %) are running heads,
      # signatures and plate noise in every sampled case: too short to call.
      PAGE_MIN_LETTERS = 40
      # const: the Greek-side trough (50-65 % Greek letters, see above)
      GREEK_PAGE_SHARE = 0.6
      # const: the Latin-side trough (Latin letters 80-90 %: 1,457 and
      # 1,142 a bin, against 6,576 at 65-70 % and 92,451 at 95-100 %)
      LATIN_PAGE_SHARE = 0.8
      # The record must name both for a page to take its own script's
      # language; one claimed language is never relabelled.
      PAGE_LANGUAGES = { "grc" => "Greek", "lat" => "Latin" }.freeze

      # The letters a page is measured in: LETTERS of each Unicode script
      # (a script's other signs — Greek tonos, Hebrew punctuation — never
      # count, so a share never exceeds 1).
      SCRIPTS = { "Latin" => /[\p{L}&&\p{Latin}]/, "Greek" => /[\p{L}&&\p{Greek}]/,
                  "Hebrew" => /[\p{L}&&\p{Hebrew}]/, "Syriac" => /[\p{L}&&\p{Syriac}]/,
                  "Arabic" => /[\p{L}&&\p{Arabic}]/ }.freeze
      # The script(s) each claimed language is printed in, for the OCR
      # figure. Every code the list carries is here except sla (Church
      # Slavonic: Cyrillic or Glagolitic) and sam (Samaritan) — those claim
      # no script, so a document claiming only them carries no figure.
      LANGUAGE_SCRIPTS = {
        "grc" => %w[Greek], "heb" => %w[Hebrew], "yid" => %w[Hebrew], "arc" => %w[Hebrew Syriac],
        "syr" => %w[Syriac], "ara" => %w[Arabic], "fas" => %w[Arabic],
        **%w[lat deu fra nld ita eng spa swe hun ces frm roh gmh dan].to_h { |code| [code, %w[Latin]] }
      }.freeze

      # One page's letters, counted whole and per script.
      PageScript = Data.define(:letters, :scripts) do
        def share(script) = letters.zero? ? 0.0 : scripts.fetch(script, 0).fdiv(letters)

        def in_scripts(names) = names.sum { |name| scripts.fetch(name, 0) }
      end

      # The record's own no-place statements: sine loco, the cataloguers'
      # "[Erscheinungsort nicht ermittelbar]" (place not determinable) and
      # "[Verschiedene Orte]" (a collection printed at several places).
      NO_PLACE = /\A(?:s\.\s*l\.?|sine loco|o\.\s*O\.?|\?|Erscheinungsort nicht ermittelbar|Verschiedene Orte)\z/i
      # const: a print year's sanity window (the list spans 1460-1800)
      PRINT_FLOOR = 1400
      PRINT_CEILING = 1900

      OCR_NOTE = "e-rara's uncorrected OCR (the per-title plain text): one passage per page that " \
                 "carries text, in page order, cited by its ordinal among the text-bearing pages — " \
                 "never the printed page number"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "e-rara — pre-1800 Latin and Greek prints from Swiss libraries, OCR full text (ETH Library Zurich)",
        license: "Harvest granted by e-rara (ETH Library Zurich) by email, 2026-11-25: an OAI-PMH harvest of " \
                 "the pre-1800 Latin/Greek titles for a personal, non-commercial research library, at up to " \
                 "10 requests per second, reduced on any trouble → local research ingest only, never " \
                 "redistributed. The titles themselves are marked Public Domain Mark 1.0 by e-rara " \
                 "(per-title MODS accessCondition, carried as metadata rights). Credit: e-rara.ch and the " \
                 "holding library named on each title; the text is e-rara's uncorrected OCR, not an edition",
        license_class: "research_private",
        upstream_url: "https://www.e-rara.ch/",
        parser_family: "e-rara-plain",
        credit: "e-rara.ch (ETH Library Zurich) and the holding Swiss libraries"
      )

      # One list row, read by its anchor (see the header).
      Row = Data.define(:otid, :type, :title, :languages, :year, :parent_type, :parent_title)

      # The list read whole: rows in file order, the unrecognized lines.
      List = Data.define(:rows, :unrecognized)

      ANCHOR = /;([a-z_]+);(\d+);/
      LANGUAGE_FIELD = /\A[a-z]{3}(?: [a-z]{3})*\z/
      YEAR_FIELD = /\A\d{3,4}\z/

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(label: "e-rara OAI-PMH Identify", zip_url: IDENTIFY_URL,
                                            metadata_url: nil, state_subdir: "", liveness_only: true)]
      end

      # The acquisition contract for the title list (the docs/manual
      # companion echoes it verbatim — the guard test pins it).
      def self.manual_acquisition
        @manual_acquisition ||= ManualDrop::Spec.new(
          slug: SLUG,
          upstream_url: MANIFEST.upstream_url,
          steps: [
            "Take the title list e-rara delivered by email on 2026-11-25 (#{LIST_NAME}, ~3.6 MB, " \
            "semicolon-separated, 29,444 rows) — a newer list comes the same way, on request to e-rara",
            "Do not open and re-save it in a spreadsheet program — the file's bytes are the census",
            "Drop it under its delivered name as listed below; the crawl then fetches each listed " \
            "title's record and text from e-rara.ch in paced slices"
          ],
          files: [
            ManualDrop::FileSpec.new(
              name: LIST_NAME,
              description: "e-rara's list of its pre-1800 Latin/Greek titles (tcaption;type;otid;… header)",
              required: true, sniff: ->(path) { list_complaint(path) }
            )
          ],
          refresh_hint: "A newer list (e-rara adds titles) is dropped under the same name — the held one is " \
                        "atticked; titles already held are never re-fetched."
        )
      end

      # incoming/<slug>/ sits beside canonical/ (ruling Dp-a).
      def self.drop_dir(workdir)
        File.expand_path(File.join("..", "..", "incoming", SLUG), workdir)
      end

      # The header line and at least one anchored row — a saved web page
      # or a re-saved spreadsheet with another separator is refused.
      def self.list_complaint(path)
        list = read_list(path)
        list.rows.empty? ? "no <title>;<type>;<otid>; rows — is this e-rara's title list?" : nil
      rescue Nabu::ParseError => e
        e.message
      end

      # The list at +path+ (see the header): UTF-8, the BOM and the header
      # line checked, every other line read by its anchor.
      def self.read_list(path)
        text = SourceRead.utf8_file(path, label: "e-rara title list").delete_prefix("﻿")
        header, *lines = text.split(/\r?\n/)
        unless header.to_s.start_with?(LIST_HEADER)
          raise Nabu::ParseError, "#{path}: not e-rara's title list (header #{header.to_s[0, 60].inspect})"
        end

        rows = []
        unrecognized = []
        lines.each do |line|
          next if line.strip.empty?

          row = parse_row(line)
          row ? rows << row : unrecognized << line
        end
        List.new(rows: rows, unrecognized: unrecognized)
      end

      def self.parse_row(line)
        match = ANCHOR.match(line) or return nil
        fields = match.post_match.split(";", -1)
        languages = fields.find { |field| field.match?(LANGUAGE_FIELD) }.to_s.split
        year = fields.find { |field| field.match?(YEAR_FIELD) }
        lead = fields.index { |field| field.match?(YEAR_FIELD) }
        rest = lead ? fields[(lead + 1)..] : []
        Row.new(otid: match[2], type: match[1], title: Normalize.nfc(match.pre_match.strip),
                languages: languages, year: year && Integer(year, 10),
                parent_type: rest.first.to_s.match?(/\A[a-z_]+\z/) ? rest.first : nil,
                parent_title: parent_title(rest))
      end

      def self.parent_title(rest)
        caption = rest.drop(1).join(";").sub(/;+\z/, "").strip
        caption.empty? ? nil : Normalize.nfc(caption)
      end
      private_class_method :parent_title

      # The language claim from a code list (see the header).
      def self.language_for(codes)
        code = Array(codes).map(&:to_s).find { |c| !c.empty? && !NON_LANGUAGES.include?(c) }
        return UNDETERMINED if code.nil?

        LANGUAGE_MAP.fetch(code, code)
      end

      # The crawl order over the list's text-type and work rows (see the
      # header), otids deduplicated.
      def self.crawl_rows(rows)
        candidates = rows.select { |row| TEXT_TYPES.include?(row.type) || WORK_TYPES.include?(row.type) }
        candidates.uniq(&:otid).sort_by do |row|
          [row.languages.intersect?(GREEK) ? 0 : 1, row.year || PRINT_CEILING, Integer(row.otid, 10)]
        end
      end

      # The volume otids work +otid+'s METS points at, in its order: the
      # mptr links in the child divs of the work's own logical div (a
      # volume's METS carries an mptr UP to its work on the root div —
      # never a volume).
      def self.volume_ids(mets_xml, otid)
        doc = Nokogiri::XML(mets_xml)
        doc.remove_namespaces!
        work = doc.at_xpath("//structMap[@TYPE='LOGICAL']//div[@ID='log#{otid}']") or return []
        work.xpath("./div/mptr").filter_map do |mptr|
          mptr["href"].to_s[/identifier=(?:oai:www\.e-rara\.ch:)?(\d+)/, 1]
        end.uniq - [otid]
      end

      # The text-bearing page blocks of a per-title text: [[ordinal, text]].
      def self.page_blocks(text)
        text.split("\n\n").each_with_index.map { |block, index| [index + 1, block.strip] }
      end

      def self.page_script(text)
        PageScript.new(letters: text.scan(/\p{L}/).size,
                       scripts: SCRIPTS.transform_values { |pattern| text.scan(pattern).size })
      end

      # A page's language (see the header): its own script's, when the
      # record names both Greek and Latin and the page has the letters and
      # the majority to call; else +fallback+, the document's.
      def self.page_language(page, languages:, fallback:)
        return fallback unless page_language_claims?(languages)
        return fallback if page.letters < PAGE_MIN_LETTERS

        PAGE_LANGUAGES.each do |code, script|
          next if script_shared?(code, script, languages)

          return code if page.share(script) >= (code == "grc" ? GREEK_PAGE_SHARE : LATIN_PAGE_SHARE)
        end
        fallback
      end

      # Whether another claimed language is printed in +script+ too (deu
      # beside lat): the letters then cannot name the page's language.
      def self.script_shared?(code, script, languages)
        languages.any? { |other| other != code && LANGUAGE_SCRIPTS.fetch(other, []).include?(script) }
      end
      private_class_method :script_shared?

      def self.page_language_claims?(languages) = PAGE_LANGUAGES.keys.all? { |code| languages.include?(code) }

      # The per-document OCR figure (see the header) over the lettered
      # pages' PageScripts; {} when no claimed language names a script.
      def self.ocr_figures(pages, languages:)
        scripts = languages.flat_map { |code| LANGUAGE_SCRIPTS.fetch(code, []) }.uniq
        return {} if scripts.empty? || pages.empty?

        claimed = pages.map { |page| page.in_scripts(scripts) }
        { "ocr_claimed_scripts" => scripts,
          "ocr_claimed_script_letter_share" => claimed.sum.fdiv(pages.sum(&:letters)).round(4),
          "ocr_claimed_script_page_share" =>
            pages.zip(claimed).count { |page, mine| mine * 2 >= page.letters }.fdiv(pages.size).round(4),
          "ocr_pages_without_claimed_script" => claimed.count(&:zero?) }
      end

      def initialize(delay: DELAY, slice: SLICE, http: Nabu::ZipFetch.default_http, timeout_backoff: TIMEOUT_BACKOFF)
        super()
        @delay = delay
        @slice = slice
        @http = http
        @timeout_backoff = timeout_backoff
        @last_request_at = nil
        @lists = {}
      end

      # -- fetch -------------------------------------------------------------

      # +force+ is part of the fetch interface; nothing here ever deletes.
      def fetch(workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
        FileUtils.mkdir_p(workdir)
        drop = Nabu::ManualDrop.sync!(
          spec: self.class.manual_acquisition, drop_dir: self.class.drop_dir(workdir),
          dir: workdir, attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress
        )
        @lists.delete(workdir)
        reports = crawl_slices!(workdir, progress)
        lines = reports.flat_map(&:lines)
        lines.each { |line| progress&.call("#{line}\n") }
        Nabu::FetchReport.new(sha: crawl_sha(workdir, drop.sha), fetched_at: Time.now, notes: lines.join("; "))
      end

      # The chain runner's seam (rake crawl:chain): works first, then titles.
      def paced_crawls(workdir, progress: nil)
        { WORKS_CRAWL.name => works_crawl(workdir, progress: progress),
          TITLES_CRAWL.name => titles_crawl(workdir, progress: progress) }
      end

      # The works lane over +workdir+: the list's multivolumework otids in
      # crawl order, held = works/<otid>.xml, one METS GET each.
      def works_crawl(workdir, progress: nil, slice: @slice)
        Nabu::PacedCrawl::Engine.new(
          spec: WORKS_CRAWL.with(delay: @delay, slice: slice, timeout_backoff: @timeout_backoff),
          dir: workdir, progress: progress,
          universe: -> { work_universe(workdir) },
          held: ->(otid) { File.file?(work_path(workdir, otid)) },
          fetch_one: ->(otid) { fetch_work!(workdir, otid) }
        )
      end

      # The titles lane over +workdir+: the text-type rows and the held
      # works' volumes in crawl order, held = record + text on disk.
      def titles_crawl(workdir, progress: nil, slice: @slice)
        Nabu::PacedCrawl::Engine.new(
          spec: TITLES_CRAWL.with(delay: @delay, slice: slice, timeout_backoff: @timeout_backoff),
          dir: workdir, progress: progress,
          universe: -> { title_universe(workdir) },
          held: ->(otid) { held?(workdir, otid) },
          fetch_one: ->(otid) { fetch_title!(workdir, otid) }
        )
      end

      # -- discover ----------------------------------------------------------

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        title_entries(workdir).each do |otid, work|
          next unless held?(workdir, otid)

          block.call(Nabu::DocumentRef.new(
                       source_id: SLUG, id: "#{URN_PREFIX}#{otid}", path: File.expand_path(text_path(workdir, otid)),
                       metadata: { "otid" => otid, "record" => File.expand_path(record_path(workdir, otid)),
                                   "work" => work }.compact
                     ))
        end
      end

      def discovery_skips(workdir)
        list = list(workdir)
        return DiscoverySkips.new if list.nil?

        notes = []
        rule = 0
        rows = list.rows.uniq(&:otid)
        duplicates = list.rows.size - rows.size
        if duplicates.positive?
          rule += duplicates
          notes << "#{duplicates} repeated list row(s) skipped by rule (one document per otid)"
        end
        rows.group_by(&:type).sort.each do |type, group|
          reason = if REJECTED_TYPES.include?(type) then "a single sheet without an OCR route"
                   elsif WORK_TYPES.include?(type) then "a work of volumes or parts — its volumes are the documents"
                   end
          next unless reason

          rule += group.size
          notes << "#{group.size} list row(s) of type #{type} skipped by rule (#{reason})"
        end
        rule += ledger_skips(workdir, notes)
        unknown = rows.reject { |row| known_type?(row.type) }
        notes.concat(unknown.map { |row| "#{row.otid}: unknown list type #{row.type.inspect} — review" })
        notes.concat(list.unrecognized.map { |line| "unrecognized list line: #{line[0, 80].inspect}" })
        strays = stray_texts(workdir)
        notes.concat(strays.map { |otid| "text/#{otid}.txt: held but in no list row or work — review" })
        DiscoverySkips.new(skipped_by_rule: rule, unrecognized: unknown.size + list.unrecognized.size + strays.size,
                           notes: notes)
      end

      # -- parse -------------------------------------------------------------

      def parse(document_ref)
        otid = document_ref.metadata.fetch("otid")
        mods = read_mods(document_ref.metadata.fetch("record"))
        row = list_row(File.dirname(document_ref.path, 2), otid)
        codes = mods_languages(mods)
        codes = row&.languages.to_a if codes.empty?
        language = self.class.language_for(codes)
        text = SourceRead.utf8_file(document_ref.path, label: "e-rara text")
        pages = self.class.page_blocks(text)
        lettered = pages.select { |_ordinal, block| block.match?(/\p{L}/) }
        raise Nabu::ParseError, "#{document_ref.path}: no page with letters" if lettered.empty?

        claims = codes.map { |code| self.class.language_for([code]) }.uniq - [UNDETERMINED]
        scripts = lettered.map { |_ordinal, block| self.class.page_script(block) }
        labels = scripts.map { |page| self.class.page_language(page, languages: claims, fallback: language) }
        metadata = metadata_for(mods, row, otid, document_ref.metadata["work"], codes,
                                pages.size - lettered.size, lettered.size)
        metadata.merge!(self.class.ocr_figures(scripts, languages: claims))
        metadata["page_languages"] = labels.tally.sort.to_h if self.class.page_language_claims?(claims)
        document = Nabu::Document.new(
          urn: document_ref.id, language: language, title: title_for(mods, row, otid),
          canonical_path: document_ref.path, metadata: metadata
        )
        append_pages(document, lettered.zip(labels))
        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "#{document_ref.path}: #{e.message}"
      end

      private

      # -- crawl internals ---------------------------------------------------

      # Works first, then titles, under ONE budget; a clean stop ends the
      # sync's crawl (the server's trouble is the server's, not a title's).
      def crawl_slices!(workdir, progress)
        budget = @slice
        reports = []
        [method(:works_crawl), method(:titles_crawl)].each do |lane|
          break if budget <= 0

          report = lane.call(workdir, progress: progress, slice: budget).slice!
          reports << report
          budget -= report.attempted
          break if report.halted?
        end
        reports
      end

      def work_universe(workdir)
        rows = list(workdir)&.rows || []
        self.class.crawl_rows(rows).select { |row| WORK_TYPES.include?(row.type) }.map(&:otid)
      end

      # The crawl order with each work expanded in place to the volumes its
      # held METS names (nothing before the METS is held).
      def title_universe(workdir) = title_entries(workdir).map(&:first)

      # [[otid, work otid or nil], …] in crawl order — a volume names the
      # work that expanded it (the first, when a fulltome is also listed).
      def title_entries(workdir)
        rows = list(workdir)&.rows || []
        entries = self.class.crawl_rows(rows).flat_map do |row|
          next [[row.otid, nil]] unless WORK_TYPES.include?(row.type)

          work_volumes(workdir, row.otid).map { |volume| [volume, row.otid] }
        end
        entries.uniq(&:first)
      end

      def work_volumes(workdir, otid)
        path = work_path(workdir, otid)
        return [] unless File.file?(path)

        self.class.volume_ids(SourceRead.utf8_file(path, label: "e-rara work METS"), otid)
      rescue Nabu::ParseError
        []
      end

      def held?(workdir, otid) = File.file?(record_path(workdir, otid)) && File.file?(text_path(workdir, otid))

      # One work METS GET → a PacedCrawl::Outcome.
      def fetch_work!(workdir, otid)
        response = get(format(RECORD_URL, "mets", otid))
        return halt(response) if HALT_STATUSES.include?(response.status)
        return blocked(response) if blocked?(response)
        return outcome(:denied, response) if DENIED_STATUSES.include?(response.status) || response.status != 200

        body = response.body.to_s
        return outcome(:denied, response, ledger_class: "no-record") if oai_error?(body)
        return outcome(:empty, response) if self.class.volume_ids(body, otid).empty?

        store!(work_path(workdir, otid), body)
        outcome(:ok, response)
      rescue Nabu::FetchError => e
        timeout(e)
      end

      # One title: the text GET (404 = no OCR), then the MODS GET; the
      # record lands first, the text last (held = both).
      def fetch_title!(workdir, otid)
        text = get(format(TEXT_URL, otid))
        return halt(text) if HALT_STATUSES.include?(text.status)
        return outcome(:empty, text) if text.status == NO_TEXT_STATUS
        return blocked(text) if blocked?(text)
        return outcome(:denied, text) unless text.status == 200

        body = text.body.to_s.b
        return outcome(:empty, text, ledger_class: "letterless") unless lettered?(body)

        record = get(format(RECORD_URL, "mods", otid))
        return halt(record) if HALT_STATUSES.include?(record.status)
        return blocked(record) if blocked?(record)
        return outcome(:denied, record) unless record.status == 200
        return outcome(:denied, record, ledger_class: "no-record") if oai_error?(record.body.to_s)

        store!(record_path(workdir, otid), record.body.to_s)
        store!(text_path(workdir, otid), body)
        outcome(:ok, text)
      rescue Nabu::FetchError => e
        timeout(e)
      end

      def lettered?(bytes)
        SourceRead.utf8(bytes, label: "e-rara text").match?(/\p{L}/)
      rescue Nabu::ParseError
        false
      end

      def oai_error?(body)
        doc = Nokogiri::XML(body)
        doc.remove_namespaces!
        !doc.at_xpath("/OAI-PMH/error").nil? || doc.at_xpath("/OAI-PMH/GetRecord").nil?
      end

      # A 401/403 on one title is a denial of that title ONLY while the
      # site still answers its own Identify; when Identify is refused too
      # the whole site is refusing this client (as on 2026-11-25), and the
      # slice stops clean with nothing ledgered — a block must never be
      # written down as thousands of per-title denials.
      def blocked?(response)
        return false unless BLOCK_STATUSES.include?(response.status)

        BLOCK_STATUSES.include?(get(IDENTIFY_URL).status)
      rescue Nabu::FetchError
        true
      end

      def blocked(response)
        Nabu::PacedCrawl::Outcome.halt(reason: "HTTP #{response.status} and Identify refused — the site is " \
                                               "refusing this client",
                                       evidence: { http_status: response.status })
      end

      def halt(response)
        Nabu::PacedCrawl::Outcome.halt(reason: "HTTP #{response.status} — reduce on trouble",
                                       evidence: { http_status: response.status,
                                                   retry_after: response.headers["retry-after"] }.compact)
      end

      def outcome(status, response, ledger_class: nil)
        Nabu::PacedCrawl::Outcome.from_body(status, http_status: response.status, body: response.body,
                                                    ledger_class: ledger_class)
      end

      def timeout(error)
        raise error unless error.message.match?(TIMEOUT_PATTERN)

        Nabu::PacedCrawl::Outcome.new(status: :timeout,
                                      evidence: { body_head: Nabu::PacedCrawl.body_head(error.message) })
      end

      def store!(target, body)
        FileUtils.mkdir_p(File.dirname(target))
        File.binwrite("#{target}.part", body)
        File.rename("#{target}.part", target)
      end

      # Request STARTS are spaced DELAY apart (latency counts toward the
      # pause): both lanes and both GETs of a title share one pace. Every
      # status is accepted here; the callers classify.
      def get(url)
        if @delay.positive? && @last_request_at
          pause = @delay - (Process.clock_gettime(Process::CLOCK_MONOTONIC) - @last_request_at)
          sleep(pause) if pause.positive?
        end
        @last_request_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        response, = Nabu::RedirectFollow.get(
          url, http: @http, error: Nabu::FetchError, accept: [200, NO_TEXT_STATUS, *HALT_STATUSES, *DENIED_STATUSES],
               headers: { "User-Agent" => Nabu::WikiFetch::USER_AGENT }
        )
        response
      end

      # The crawl identity: the list pin, the held titles and works, both
      # ledgers' classes (the last_slice block is derived, never identity).
      def crawl_sha(workdir, list_pin)
        held = Dir.glob(File.join(workdir, TEXT_DIR, "*.txt")).map { |path| File.basename(path, ".txt") }.sort
        works = Dir.glob(File.join(workdir, WORKS_DIR, "*.xml")).map { |path| File.basename(path, ".xml") }.sort
        ledgers = [LEDGER_FILE, WORKS_LEDGER_FILE].map { |name| read_json(File.join(workdir, name)).except(Nabu::PacedCrawl::LAST_SLICE) }
        Digest::SHA256.hexdigest(JSON.generate([list_pin, held, works, ledgers]))
      end

      def read_json(path)
        return {} unless File.file?(path)

        JSON.parse(SourceRead.utf8_file(path, label: "e-rara ledger"))
      rescue JSON::ParserError, Nabu::ParseError
        {}
      end

      # -- discovery internals -----------------------------------------------

      def list(workdir)
        return @lists[workdir] if @lists.key?(workdir)

        path = File.join(workdir, LIST_NAME)
        @lists[workdir] = File.file?(path) ? self.class.read_list(path) : nil
      end

      def list_row(workdir, otid)
        @rows ||= {}
        @rows[workdir] ||= (list(workdir)&.rows || []).each_with_object({}) { |row, out| out[row.otid] ||= row }
        @rows[workdir][otid]
      end

      def known_type?(type) = TEXT_TYPES.include?(type) || REJECTED_TYPES.include?(type) || WORK_TYPES.include?(type)

      # Every ledgered title and work, counted with its class.
      def ledger_skips(workdir, notes)
        { LEDGER_FILE => "title", WORKS_LEDGER_FILE => "work" }.sum do |file, what|
          ledger = read_json(File.join(workdir, file)).except(Nabu::PacedCrawl::LAST_SLICE)
          ledger.sort.sum do |klass, ids|
            count = Array(ids).size
            next 0 if count.zero?

            notes << "#{count} #{what}(s) ledgered #{klass} by the crawl (skipped by rule)"
            count
          end
        end
      end

      def stray_texts(workdir)
        known = title_universe(workdir).to_set
        held = Dir.glob(File.join(workdir, TEXT_DIR, "*.txt")).map { |path| File.basename(path, ".txt") }
        held.reject { |otid| known.include?(otid) }.sort
      end

      def record_path(workdir, otid) = File.join(workdir, RECORDS_DIR, "#{otid}.xml")

      def text_path(workdir, otid) = File.join(workdir, TEXT_DIR, "#{otid}.txt")

      def work_path(workdir, otid) = File.join(workdir, WORKS_DIR, "#{otid}.xml")

      # -- parse internals ---------------------------------------------------

      def read_mods(path)
        doc = Nokogiri::XML(SourceRead.utf8_file(path, label: "e-rara record"))
        doc.remove_namespaces!
        doc.at_xpath("/OAI-PMH/GetRecord/record/metadata/mods") or
          raise Nabu::ParseError, "#{path}: no MODS record in the OAI answer"
      end

      # One passage per lettered page block, cited by the block's ordinal,
      # in the page's own language (normalized as that language).
      def append_pages(document, labelled)
        labelled.each do |(ordinal, block), language|
          document << Nabu::Passage.new(
            urn: "#{document.urn}:#{ordinal}", language: language,
            text: SourceRead.nfc(block, language: language), sequence: document.size,
            annotations: { "text_page" => ordinal }
          )
        end
      end

      # The record's own title (with its part number/name); a volume's own
      # title ("1", "Tomus III.") is prefixed with its work's unless it
      # already names it.
      def title_for(mods, row, otid)
        info = mods.at_xpath("./titleInfo[not(@type)]")
        own = [info&.at_xpath("title")&.text, *info&.xpath("partNumber|partName")&.map(&:text)]
              .compact.map { |part| part.gsub(/\s+/, " ").strip }.reject(&:empty?).join(". ")
        work = host_title(mods)
        title = if work && !fold(own).include?(fold(work)) then [work, own].reject(&:empty?).join(" — ")
                elsif own.empty? then row&.title.to_s
                else own
                end
        Normalize.nfc(title.empty? ? otid : title)
      end

      def host_title(mods) = text_of(mods, "./relatedItem[@type='host']/titleInfo/title")

      def fold(text) = text.to_s.delete("[]").downcase

      # The nodes +xpath+ selects in the record itself, else in its host
      # relatedItem: a volume's record carries little of its own (title,
      # rights) — the work's names, imprint, language and description ride
      # the host.
      def own_or_host(mods, xpath)
        own = mods.xpath(xpath)
        host = mods.at_xpath("./relatedItem[@type='host']")
        own.empty? && host ? host.xpath(xpath) : own
      end

      def mods_languages(mods)
        own_or_host(mods, "./language/languageTerm[@type='code']").map { |term| term.text.strip }.reject(&:empty?).uniq
      end

      def metadata_for(mods, row, otid, work, codes, letterless, pages)
        meta = {
          "text_nature" => "machine-ocr", "ocr_note" => OCR_NOTE, "otid" => otid,
          "list_type" => row&.type, "pages_with_text" => pages, "pages_letterless" => letterless,
          "subtitle" => text_of(mods, "./titleInfo[not(@type)]/subTitle"),
          "statement_of_responsibility" => text_of(mods, "./note[@type='statement of responsibility']", host: true),
          "publisher" => text_of(mods, "./originInfo/publisher", host: true),
          "extent" => text_of(mods, "./physicalDescription/extent", host: true),
          "imprint_date" => text_of(mods, "./originInfo/dateIssued[not(@encoding)]", host: true),
          "host_title" => host_title(mods), "volume" => text_of(mods, "./part[@type='host']/detail/number"),
          "work_otid" => work, "subject_places" => texts_of(mods, "./subject/geographic")
        }
        unless codes.empty?
          meta["languages_marc"] = codes
          meta["languages"] = codes.map { |code| self.class.language_for([code]) }.uniq - [UNDETERMINED]
        end
        meta.merge!(people(mods), identifiers(mods), holding(mods), rights(mods))
        add_axes!(meta, mods, row)
        facets = facets_for(mods)
        meta["facets"] = facets unless facets.empty?
        meta.compact.reject { |_key, value| value.respond_to?(:empty?) && value.empty? }
      end

      def text_of(mods, xpath, host: false)
        node = host ? own_or_host(mods, xpath).first : mods.at_xpath(xpath)
        value = node&.text.to_s.gsub(/\s+/, " ").strip
        value.empty? ? nil : Normalize.nfc(value)
      end

      def texts_of(mods, xpath)
        own_or_host(mods, xpath).map { |n| Normalize.nfc(n.text.gsub(/\s+/, " ").strip) }.reject(&:empty?).uniq
      end

      # Names with their MARC relator roles and GND ids; author = the aut
      # (or, without any aut, the primary) names.
      def people(mods)
        names = own_or_host(mods, "./name").filter_map do |name|
          label = name.at_xpath("displayForm")&.text.to_s.strip
          label = name.xpath("namePart[not(@type)]").map(&:text).join(", ").strip if label.empty?
          next if label.empty?

          { "name" => Normalize.nfc(label), "dates" => name.at_xpath("namePart[@type='date']")&.text&.strip,
            "roles" => name.xpath("role/roleTerm[@type='code']").map { |term| term.text.strip }.uniq,
            "gnd" => name["valueURI"].to_s[%r{/gnd/([\dX-]+)\z}, 1],
            "primary" => name["usage"] == "primary" || nil }.compact
        end
        authors = names.select { |person| person["roles"].include?("aut") }
        authors = names.select { |person| person["primary"] } if authors.empty?
        out = { "names" => names }
        out["author"] = authors.map { |person| person["name"] }.uniq.join("; ") unless authors.empty?
        out
      end

      def identifiers(mods)
        dois = texts_of(mods, "./identifier[@type='doi']")
        refs = texts_of(mods, "./relatedItem[@type='isReferencedBy']/titleInfo/title")
        { "doi" => dois.first, "dois" => dois.size > 1 ? dois : nil,
          "permalink" => dois.first && format(DOI_URL, dois.first),
          "vd16" => refs.find { |ref| ref.start_with?("VD16") }, "vd17" => refs.find { |ref| ref.start_with?("VD17") },
          "vd18" => refs.find { |ref| ref.start_with?("VD18") },
          "record_id" => text_of(mods, "./recordInfo/recordIdentifier", host: true) }
      end

      # The first holding library (its display label) and every shelfmark.
      def holding(mods)
        library = own_or_host(mods, "./location/physicalLocation").first
        { "holding_library" => library && Normalize.nfc((library["displayLabel"] || library.text).strip),
          "shelfmarks" => texts_of(mods, "./location//shelfLocator") }
      end

      # The per-title rights statement (a volume's own, else its work's).
      def rights(mods)
        condition = own_or_host(mods, "./accessCondition").first
        return {} unless condition

        { "rights" => Normalize.nfc(condition.text.strip), "rights_url" => condition["href"] }
      end

      # The print-year envelope (class edition) and the imprint place.
      def add_axes!(meta, mods, row)
        years, raw = print_years(mods, meta["imprint_date"], row)
        unless years.empty?
          meta["date"] = { "not_before" => years.min, "not_after" => years.max, "raw" => raw,
                           "class" => "edition" }
        end
        place = own_or_host(mods, "./originInfo/place/placeTerm[@type='text']")
                .map { |term| term.text.delete("[]").strip }.find { |name| !name.empty? }
        meta["place"] = Normalize.nfc(place) if place && !place.match?(NO_PLACE)
        meta["place_country"] = text_of(mods, "./originInfo/place/placeTerm[@authority='marccountry']", host: true)
      end

      # [years, raw]: the encoded dateIssued years (keyDate or a start/end
      # pair); else the 4-digit years of the transcribed imprint date; else
      # the list's idx.date. Years outside the print window are dropped.
      def print_years(mods, imprint, row)
        encoded = own_or_host(mods, "./originInfo/dateIssued[@encoding='w3cdtf']").filter_map do |date|
          date.text[/\A(\d{4})/, 1]
        end
        years = print_window(encoded)
        years = print_window(imprint.to_s.scan(/(?<!\d)(\d{4})(?!\d)/).flatten) if years.empty?
        return [years, imprint || years.min.to_s] unless years.empty?
        return [[], nil] unless row&.year&.between?(PRINT_FLOOR, PRINT_CEILING)

        [[row.year], imprint || row.year.to_s]
      end

      def print_window(digits)
        digits.map { |year| Integer(year, 10) }.grep(PRINT_FLOOR..PRINT_CEILING)
      end

      def facets_for(mods)
        facets = {}
        genres = texts_of(mods, "./genre")
        facets["genre"] = { "values" => genres } unless genres.empty?
        subjects = texts_of(mods, "./subject/topic")
        facets["subject"] = { "values" => subjects } unless subjects.empty?
        facets
      end
    end
  end
end
