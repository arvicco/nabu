# frozen_string_literal: true

require_relative "slavic_wikisource_html"

module Nabu
  module Adapters
    # it-wikisource — the Italian Wikisource's texts of the 12th–15th
    # centuries: the wiki's four century categories (Testi del XII, XIII,
    # XIV, XV secolo) walked, every work filed there taken, a collection's
    # pages followed from its contents page. Four works were censused by
    # hand first and keep their researched dates and places: Boccaccio's
    # Decameron (Massera's edition, Laterza 1927, proofread twice against
    # its scans), Marco Polo's Milione in its Tuscan version, Petrarch's
    # Canzoniere and the poems of Giacomo da Lentini.
    #
    # The Wikisource family base (SlavicWikisourceHtml) does the fetch —
    # the cone, batched revisions read to the end of the API's
    # continuation, one oldid-pinned action=parse rendering per admitted
    # page, all-or-nothing on canonical; this class is the census, the
    # contents-page walk and the per-work metadata.
    #
    # == The cone (census 2027-01-01, read first-hand on the API)
    #
    # The four categories hold 1,710 entries on 1,654 distinct main-
    # namespace pages (XII 14, XIII 843, XIV 566, XV 287; a page may sit
    # in two), every one a work's root: a single poem, letter or tract,
    # or the contents page of a collection. A root that links its own
    # subpages ({{Testo|/…}}, [[/…]], or a list of "<work>/<part>" links)
    # has each linked work's subpage tree walked (allpages apprefix) — 137
    # trees, 7,155 subpages, the four hand-censused works' 757 among them.
    # A subpage states no header of its own ({{IncludiIntestazione}}): it
    # is read under the header of the contents page that led to it.
    #
    # Expected at the first widened sync (the census run through these
    # rules, 2027-01-01): about 8,810 cone pages; about 7,100 ADMITTED —
    # by the century the date opens in, XII 11, XIII 3,038, XIV 2,710,
    # XV 1,277 (the four censused works' 744 among them), plus the
    # Fioretti's 61 chapters reached through a lower-case link; SKIPPED BY
    # RULE about 1,710: 941 translation (the modern versions of Saadi,
    # Poggio's Facezie, the Imitatio, Joinville, the Nibelungenlied,
    # Chaucer, Pontano, Poliziano and others), 334 apparatus, 252 held
    # (the Commedia in three editions), 164 contents, 14 excluded, 5 late,
    # 2 modernized. The reconciliation against the sync's own counts is
    # the main session's, at that sync.
    #
    # == The rules (the family's, then this wiki's)
    #
    # apparatus (APPARATUS_SEGMENT — the editors' prefaces, notes,
    # indexes, glossaries, manuscript studies, eulogies; and a subpage
    # whose own autore= names one of the modern editors in
    # EDITORIAL_AUTHORS or the edition's curatore) · excluded
    # (EXCLUDED_TITLES) · modernized (MODERNIZED_SEGMENT — a text in
    # modern spelling or a modern Italian version beside the old one) ·
    # held (HELD_ELSEWHERE — a work this library holds in a critical
    # edition from another source: Dante's Commedia in its three
    # editions here, held in UD_Italian-Old) · translation (the header
    # names a translator or a translation year, and the translation is
    # not itself before 1500 — a volgarizzamento of the 13th–15th
    # century is Old Italian text and is kept; a translator who is the
    # author is the author's own version) · late (the header dates the
    # text 1500 or later) · contents (a page that is a list of links to
    # other pages: three or more, or links and no text besides) · empty.
    # Passages under a "Commento" or "Note" heading inside a text page
    # (Barbi's commentary beside the Vita nuova's chapters) are left out.
    #
    # == Language, dates, quality
    #
    # Language ita, except where the header's "Lingua originale del
    # testo" names another language and no translator (LANGUAGE_BY_ORIGINAL:
    # Friulian fur — the 14th–15th-century accounts, letters and verse of
    # Cividale and Udine —, Old Lombard lmo — Bonvesin da la Riva —,
    # Old Genoese lij, Old Occitan pro). Dates (class composition; how the
    # date was read rides "date_basis"): the four censused works carry
    # their researched windows; every other page its header's "Anno di
    # pubblicazione" (a year, a range, or a century, banded to its hundred
    # years), or for a volgarizzamento the "Anno di traduzione"; a page
    # whose header states neither is dated by the century category it is
    # filed under. Each page's proofreading level ({{Qualità|avz=…}}: 25%
    # keyed, 50% formatted, 75% proofread once, 100% twice) rides
    # "proofread", and "scan" says whether its text is transcluded from the
    # wiki's scans (<pages index>) or keyed with no scan behind it.
    #
    # == License
    #
    # The texts are public domain (works of the 12th–15th centuries; the
    # editions the wiki keys them from are of 1806–1974, held whatever
    # their date by the family's pre-modern rule). The transcription layer
    # is the site's: rightsinfo "Creative Commons Attribution-Share Alike
    # 4.0" (it.wikisource.org api.php, read 2027-01-01) → attribution,
    # credit the Wikisource contributors.
    class ItWikisource < SlavicWikisourceHtml
      API_URL = "https://it.wikisource.org/w/api.php"
      STATE_FILE = ".it-wikisource-fetch.json"
      URN_PREFIX = "urn:nabu:it-wikisource:"
      LANGUAGE = "ita"

      # One censused work: +root+ the root page title (every page under it
      # is this work); +date+ the structured MetadataDates shape (class
      # composition, the basis in raw); +place+ the attributed place of
      # composition (named, no gazetteer ref); +genre+ the census's own
      # label; +base+ the edition as the wiki states it.
      Work = Data.define(:root, :work_title, :author, :date, :place, :genre, :base)

      def self.dated(first, last, raw:)
        { "not_before" => first, "not_after" => last, "class" => "composition", "raw" => raw }
      end

      UNSTATED = "edition not named on the wiki; keyed by hand and proofread once (no scan)"
      DECAMERON = "Decameron"
      MILIONE = "Milione"
      CANZONIERE = "Canzoniere (Rerum vulgarium fragmenta)"
      LENTINI = "Poesie (Giacomo da Lentini)"

      WORKS = [
        Work.new(root: DECAMERON, work_title: "Decameron", author: "Giovanni Boccaccio",
                 date: dated(1349, 1353, raw: "written after the plague of 1348, finished by 1353"),
                 place: "Florence — attributed", genre: "novella",
                 base: "Il Decameron, a cura di Aldo Francesco Massera, Bari: Laterza, 1927 (Scrittori " \
                       "d'Italia), two volumes — proofread twice against the scans (Boccaccio - Decameron " \
                       "I.djvu, II.djvu)"),
        Work.new(root: MILIONE, work_title: "Il Milione (the Tuscan version)", author: "Marco Polo",
                 date: dated(1298, 1320, raw: "dictated to Rustichello da Pisa in 1298; this Tuscan version " \
                                              "is of the early 14th century"),
                 place: "Genoa — the prison where the book was dictated, by its prologue", genre: "travel account",
                 base: UNSTATED),
        Work.new(root: CANZONIERE, work_title: "Canzoniere (Rerum vulgarium fragmenta)", author: "Francesco Petrarca",
                 date: dated(1336, 1374, raw: "gathered and revised from the 1330s to the poet's death in 1374 " \
                                              "(the autograph Vat. lat. 3195)"),
                 place: nil, genre: "lyric poetry", base: UNSTATED),
        Work.new(root: LENTINI, work_title: "Poesie (Giacomo da Lentini)", author: "Giacomo da Lentini",
                 date: dated(1230, 1250, raw: "the Notary of Frederick II's court, documented 1233–1240"),
                 place: "the court of Frederick II, Kingdom of Sicily — attributed", genre: "lyric poetry",
                 base: UNSTATED)
      ].freeze

      WORK_BY_ROOT = WORKS.to_h { |work| [work.root, work] }.freeze

      # The wiki's century categories (roman numeral → the century).
      CENTURIES = { "XII" => 12, "XIII" => 13, "XIV" => 14, "XV" => 15 }.freeze
      CATEGORY_PREFIX = "Categoria:Testi del "

      CONE = {
        categories: CENTURIES.keys.to_h { |roman| ["#{CATEGORY_PREFIX}#{roman} secolo", 0] },
        prefixes: WORKS.map(&:root), titles: []
      }.freeze

      DAYS = %w[prima seconda terza quarta quinta sesta settima ottava nona decima].freeze

      EXCLUDED_TITLES = {
        DECAMERON => "the work's root: the 1927 title page and the table of days and novelle",
        MILIONE => "the work's root: the table of chapters",
        CANZONIERE => "the work's root: the table of poems",
        LENTINI => "the work's root: the table of poems"
      }.merge(DAYS.to_h do |day|
        ["#{DECAMERON}/Giornata #{day}", "the day's title leaf and its list of rubrics (the rubrics " \
                                         "stand again at each novella)"]
      end).freeze

      # Massera's apparatus in the Decameron: the editor's note and the two
      # indexes of names (the four censused works' own rule — their
      # "Introduzione" pages are Boccaccio's day introductions).
      APPARATUS_SEGMENT = /\A(?:Nota|Indice\ dei\ nomi\ di\ luoghi|Indice\ dei\ nomi\ di\ persona)\z/x

      # The other editions' apparatus, by the subpage's own name (census
      # 2027-01-01 over the 7,155 subpages: every editorial name the
      # editions use; a roman-numbered chapter of an editor's introduction
      # — Barbi's "II - Manoscritti" — counts too). The author's own
      # proemio, prologo and dedica are text and stay.
      EDITION_APPARATUS_SEGMENT = /\A(?:[IVX]+\s*-\s*)?(?:
        Prefazione.* | Introduzione.* | Appendice.* | Avvertenz[ae].* | Avvertimento | Indice.* |
        Indicazioni\ delle\ fonti | Nota | Nota\ bibliografica | Note | Note\ .+ | Notizi[ae]\ .+ |
        Bibliografia | Cenni\ bibliografici | Glossario | Tavola.* | Illustrazioni\ .+ | Annotazioni.* |
        Varianti | Errata.* | Errori\ e\ correzioni | Elogio.* | Agli\ editori | Gli\ editori |
        Al\ lettore | Al\ discreto\ lettore | Al\ divoto\ lettore | Alli\ [Ll]ettori | Ai\ lettori |
        Lettera\ dedicatoria | Epigrafe\ dedicatoria | Inscrizione\ dedicatoria | Documenti\ diversi |
        Lezione\ preliminare | Spiegazione\ delle\ abbreviature.* | Memorie\ [Ss]toriche.* |
        Elenco\ delle\ più\ note\ edizioni.* | Intorno\ alla\ .+ | Criteri\ fondamentali | Manoscritti |
        Edizioni | Classificazione\ dei\ testi | Fondamenti\ e\ criteri.* | I\ manoscritti\ delle\ Rime |
        Le\ Rime\ originali\ ed\ apocrife | La\ genealogia\ dei\ manoscritti
      )\z/x

      # census: the modern editors who sign pages inside the editions (a
      # subpage's own autore=, 2027-01-01) — their pages are apparatus; the
      # medieval correspondents who sign poems in the same way stay text.
      EDITORIAL_AUTHORS = [
        "Agenore Gelli", "Atto Vannucci", "Bartolomeo Sorio", "Domenico Ciampoli", "Ercole Rivalta",
        "Francesco Zambrini", "Giovan Battista Corniani", "Giuseppe Gentili", "Luigi Gaiter",
        "Luigi Portirelli", "Pietro Bilancioni", "Pietro Massai", "Prospero Viani", "Silvestro Centofanti"
      ].freeze

      # A modern-spelling or modern-Italian version beside the old text.
      MODERNIZED_SEGMENT = /grafia\ moderna|\Aitaliano\ contemporaneo\z/x

      # Works held in a critical edition from another source (root → where).
      HELD_ELSEWHERE = {
        "Divina Commedia" => "ud (UD_Italian-Old: the whole Commedia in Petrocchi's text, from DanteSearch)",
        "Divina Commedia (Guerri)" => "ud (UD_Italian-Old: the whole Commedia in Petrocchi's text, from " \
                                      "DanteSearch)",
        "Commedia (Neumeister)" => "ud (UD_Italian-Old: the whole Commedia in Petrocchi's text, from DanteSearch)"
      }.freeze

      # The header's "Lingua originale del testo" when no translator is
      # named: the page's text IS in that language.
      LANGUAGE_BY_ORIGINAL = {
        "friulano" => "fur", "volgare lombardo" => "lmo", "genovese" => "lij", "provenzale" => "pro"
      }.freeze

      # Every censused work was composed before 1500: held whatever its
      # edition (the family rule's pre-modern exception).
      PRE_MODERN_WORKS = WORKS.to_h { |work| [work.root, work.date.fetch("raw")] }.freeze

      RULE_NOTES = SlavicWikisourceHtml::RULE_NOTES.merge(
        held: "page(s) of a work held in a critical edition by another source (HELD_ELSEWHERE)",
        late: "page(s) the header dates 1500 or later",
        contents: "contents page(s) — a list of links to the work's parts"
      ).freeze

      EDITION_NUMERAL = /\A\[[IVXLC]+\]\z/
      QUALITY = /\{\{\s*Qualità\s*\|[^}]*?avz\s*=\s*(\d+%)/
      HEADER = /\{\{\s*Intestazione\b/
      OWN_AUTHOR = /\{\{\s*IncludiIntestazione\b[^}]*?\|\s*autore\s*=\s*([^|}]*)/
      LINK = /\{\{\s*[Tt]esto\s*\|\s*([^|}]+)|^[ \t]*[*#:]+[^\n\[]*\[\[\s*([^\]|#]+)|\[\[\s*(\/[^\]|#]+)/
      COMMENTARY_HEADING = /\A(?:Commento|Note)\z/
      COMMENTARY_RENDERED = %r{>\s*(?:Commento|Note)\s*</h[2-4]>}
      # const: the wiki's maxlag courtesy (seconds of replica lag past which the API asks a client to wait)
      MAXLAG = "5"
      # const: retries and the base pause (seconds) when the API answers maxlag
      MAXLAG_RETRIES = 4
      MAXLAG_PAUSE = 5

      FIELD_AUTHOR = "Nome e cognome dell'autore"
      FIELD_TITLE = "Titolo"
      FIELD_YEAR = "Anno di pubblicazione"
      FIELD_ORIGINAL = "Lingua originale del testo"
      FIELD_TRANSLATOR = "Nome e cognome del traduttore"
      FIELD_TRANSLATION_YEAR = "Anno di traduzione"
      FIELD_EDITOR = "Nome e cognome del curatore"
      FIELD_TOPIC = "Argomento"

      # The pace (the house wiki delay) and the whole read's requests, about
      # — the census of 2027-01-01: the category and prefix listings (~150),
      # the batched revisions of the 1,654 roots and 7,155 subpages (~200),
      # and one rendering per admitted page (about 7,100).
      DELAY = Nabu::WikiFetch::DELAY
      # const: the widened read's requests, about (the census above)
      FETCH_REQUESTS = 7_450

      def self.fetch_declaration = { requests: FETCH_REQUESTS, delay: DELAY }

      MANIFEST = Nabu::SourceManifest.new(
        id: "it-wikisource",
        name: "Italian Wikisource — Italian texts of the 12th–15th centuries (Boccaccio · Dante · Petrarch · " \
              "the Duecento poets · the Friulian records)",
        license: "Texts public domain (works of the 12th–15th centuries; the editions keyed 1806–1974); the " \
                 "transcription layer: rightsinfo \"Creative Commons Attribution-Share Alike 4.0\" " \
                 "(it.wikisource.org api.php, read 2027-01-01) → attribution, credit the Wikisource contributors",
        license_class: "attribution",
        upstream_url: "https://it.wikisource.org/",
        parser_family: "wikisource-html",
        credit: "Italian Wikisource (it.wikisource.org) contributors, CC BY-SA 4.0"
      )

      def self.manifest = MANIFEST

      # The censused work a page title belongs to (by its root), or nil.
      def work_for(title) = WORK_BY_ROOT[title.split("/").first]

      # -- the rules ------------------------------------------------------------

      def wikitext_class(title, wikitext)
        base = super
        return base if base
        return :held if HELD_ELSEWHERE.key?(title.split("/").first)
        return :apparatus if edition_apparatus?(title) || editorial_page?(title, wikitext)
        return :translation if modern_translation?(title, wikitext)
        return :late if late?(title, wikitext)
        return :contents if contents_page?(title, wikitext)

        nil
      end

      # Composed before 1500 by the date the page is read under: a window
      # that OPENS before the line (a "XV secolo" page runs to 1500, the
      # century's last year) — held whatever its edition.
      def pre_modern?(title, wikitext)
        window = composition_window(title, wikitext)
        !window.nil? && window["not_before"] < PRE_MODERN_BEFORE
      end

      # The date the page is read under (class composition, the basis
      # in raw, how it was read in "basis"), or nil.
      def composition_window(title, wikitext)
        work = work_for(title)
        return work.date.merge("basis" => "census") if work

        header = governing_header(title, wikitext)
        stated = header && translated_window(header)
        stated ||= header && stated_window(header, FIELD_YEAR, basis: "header")
        stated || category_window(title)
      end

      # The discovery-time index of the workdir's envelopes (title → envelope):
      # a subpage's header is its contents page's.
      def discover(workdir, &)
        index!(workdir)
        super
      end

      def discovery_skips(workdir)
        index!(workdir)
        super
      end

      def parse(document_ref)
        index!(File.dirname(document_ref.path, 2))
        super
      end

      private

      # -- header reading -------------------------------------------------------

      def index!(workdir)
        @indexed ||= {}
        return if @indexed[workdir]

        register!(envelope_paths(workdir).map { |path| read_envelope(path) })
        @indexed[workdir] = true
      end

      def register!(envelopes)
        @by_title = envelopes.to_h { |envelope| [envelope.fetch("title"), envelope] }
      end

      # The page that carries the header a page is read under: itself when
      # it has an {{Intestazione}}, else the contents page that led to it,
      # else its root.
      def governing(title)
        envelope = @by_title&.[](title)
        return envelope if envelope&.fetch("wikitext")&.match?(HEADER)

        via = Array(envelope&.[]("cone")).find { |entry| entry.start_with?("contents:") }
        @by_title&.[](via ? via.delete_prefix("contents:") : title.split("/").first)
      end

      def governing_header(title, wikitext)
        return wikitext if wikitext.match?(HEADER)

        governing(title)&.fetch("wikitext")
      end

      def field(header, name)
        value = header_field(header, name)
        value = display_text(value) if value
        value.nil? || value.empty? ? nil : Nabu::Normalize.nfc(value)
      end

      # A "XIII secolo" / "1292-1294" / "1491/1507" / "XIV secolo/XV secolo"
      # statement → its window: years as stated, a century as its hundred.
      def window_of(raw)
        years = raw.scan(YEAR).flatten.map { |year| Integer(year, 10) }
        raw.scan(/\b([XVI]+)\s+secolo/).flatten.each do |roman|
          century = roman_value(roman) or next
          years.push(((century - 1) * 100) + 1, century * 100)
        end
        years.empty? ? nil : years.minmax
      end

      def roman_value(roman)
        values = { "I" => 1, "V" => 5, "X" => 10 }
        total = 0
        roman.chars.each_with_index do |char, index|
          value = values.fetch(char)
          following = values.fetch(roman[index + 1], 0)
          total += value < following ? -value : value
        end
        total.positive? ? total : nil
      end

      def stated_window(header, name, basis:)
        raw = field(header, name)
        span = raw && window_of(raw)
        return nil unless span

        first, last = span
        { "not_before" => first, "not_after" => last, "class" => "composition",
          "raw" => "#{name}: #{raw} (the wiki's header)", "basis" => basis }
      end

      # A volgarizzamento made before 1500 is dated by its translation.
      def translated_window(header)
        return nil unless translated?(header)

        window = stated_window(header, FIELD_TRANSLATION_YEAR, basis: "translation")
        window if window && window["not_before"] < PRE_MODERN_BEFORE
      end

      def category_window(title)
        cone = Array(governing(title)&.[]("cone"))
        centuries = cone.filter_map do |entry|
          entry[/\A#{Regexp.escape(CATEGORY_PREFIX)}([XVI]+) secolo\z/o, 1]
        end
        return nil if centuries.empty?

        numbers = centuries.map { |roman| CENTURIES.fetch(roman) }
        filed = centuries.map { |roman| "#{CATEGORY_PREFIX}#{roman} secolo" }.join(", ")
        { "not_before" => ((numbers.min - 1) * 100) + 1, "not_after" => numbers.max * 100,
          "class" => "composition", "raw" => "filed under #{filed} (no date in the header)",
          "basis" => "century category" }
      end

      def translated?(header)
        [FIELD_TRANSLATOR, FIELD_TRANSLATION_YEAR].any? { |name| field(header, name) }
      end

      # A translation the header names that is not itself before 1500 (and
      # not the author's own version).
      def modern_translation?(title, wikitext)
        header = governing_header(title, wikitext) or return false
        return false unless translated?(header)

        translator = field(header, FIELD_TRANSLATOR)
        return false if translator && translator == field(header, FIELD_AUTHOR)

        translated_window(header).nil?
      end

      def late?(title, wikitext)
        window = composition_window(title, wikitext)
        !window.nil? && window["not_before"] >= PRE_MODERN_BEFORE
      end

      def edition_apparatus?(title)
        return false if work_for(title)

        title.split("/").drop(1).any? { |segment| segment.match?(EDITION_APPARATUS_SEGMENT) }
      end

      # A page signed by one of the editions' modern editors (its own
      # autore=, or the edition's curatore).
      def editorial_page?(title, wikitext)
        signer = own_author(wikitext) or return false
        return true if EDITORIAL_AUTHORS.include?(signer)

        header = governing_header(title, wikitext)
        !header.nil? && signer == field(header, FIELD_EDITOR)
      end

      def own_author(wikitext)
        value = wikitext[OWN_AUTHOR, 1]&.strip
        value.nil? || value.empty? ? nil : Nabu::Normalize.nfc(value)
      end

      # The link targets a page lists ({{Testo|…}}, list-item links, [[/…]]).
      def content_links(title, wikitext)
        wikitext.scan(LINK).map { |captures| captures.compact.first.strip.tr("_", " ") }.map do |target|
          target = "#{title}#{target.delete_suffix('/')}" if target.start_with?("/")
          target.sub(/\A\p{Ll}/, &:upcase)
        end
      end

      # A list of links: three or more, or any with no text beside them.
      def contents_page?(title, wikitext)
        links = content_links(title, wikitext)
        return true if links.size >= 3
        return false if links.empty?

        residue = wikitext.gsub(/\{\{[^{}]*\}\}/, " ").gsub(/\[\[[^\]]*\]\]/, " ").gsub(/^=+.*=+$/, " ")
                          .gsub(/<[^>]+>/, " ")
        !residue.match?(/\p{L}{3}/) && !wikitext.match?(/<pages\b|<poem\b/i)
      end

      # -- fetch: the contents pages' subpage trees -----------------------------

      def follow_versions!(workdir, envelopes, pins, progress)
        super
        follow_contents!(workdir, envelopes, pins, progress)
        register!(envelopes.values)
      end

      # Every cone root that links subpages has each linked work's subpage
      # tree walked; the subpages enter with provenance "contents:<root>".
      def follow_contents!(workdir, envelopes, pins, progress)
        known = envelopes.values.to_h { |envelope| [envelope.fetch("title"), true] }
        vias = Hash.new { |hash, key| hash[key] = [] }
        envelopes.each_value do |envelope|
          title = envelope.fetch("title")
          next if title.include?("/")

          content_links(title, envelope.fetch("wikitext")).each do |target|
            root = target.split("/").first
            next unless target.include?("/") && !WORK_BY_ROOT.key?(root)

            vias[root] << title unless vias[root].include?(title)
          end
        end
        targets = {}
        vias.each do |root, linking|
          prefix_titles("#{root}/").each { |sub| targets[sub] ||= ["contents:#{linking.first}"] unless known[sub] }
        end
        return if targets.empty?

        progress&.call("Contents: #{vias.size} subpage tree(s), #{targets.size} page(s)\n")
        title_batches(targets.keys.sort).each do |batch|
          revisions_payload(batch).each do |page|
            revision = page.dig("revisions", 0) or next
            next if envelopes.key?(page.fetch("pageid"))

            envelope = build_envelope(page, revision, targets.fetch(page.fetch("title"), ["contents"]))
            pins[envelope.fetch("pageid")] = envelope.fetch("revid")
            envelopes[envelope.fetch("pageid")] = envelope
            write_envelope!(workdir, envelope)
          end
        end
      end

      # The family read with the wiki's maxlag courtesy: a lagged answer
      # waits and asks again.
      def get_json(params)
        attempts = 0
        begin
          super(params.merge("maxlag" => MAXLAG))
        rescue Nabu::FetchError => e
          attempts += 1
          raise unless e.message.include?("maxlag") && attempts < MAXLAG_RETRIES

          sleep(MAXLAG_PAUSE * attempts) if @delay.positive?
          retry
        end
      end

      # -- parse ------------------------------------------------------------------

      def language_for(envelope)
        header = governing_header(envelope.fetch("title"), envelope.fetch("wikitext"))
        return LANGUAGE unless header && field(header, FIELD_TRANSLATOR).nil?

        LANGUAGE_BY_ORIGINAL.fetch(field(header, FIELD_ORIGINAL).to_s.downcase, LANGUAGE)
      end

      # The family parse, with four repairs for this wiki's rendering: the
      # verse line numbers ({{R|5}} renders span.numeroriga inside the
      # line) are dropped, never glued to the verse; the proofreading
      # notice ({{Qualità}} renders table.quality-msg, "Questo testo è
      # completo.") is furniture; a paragraph that is only the edition's
      # bracketed numeral ("[III]", Massera's novella number) drops like
      # the family's other bare numbering; and an editor's commentary
      # under a "Commento"/"Note" heading is cut off.
      def passages_for(envelope)
        @passages ||= {}
        @passages[envelope.fetch("pageid")] ||=
          parser.parse(text_html(envelope["html"].to_s))
                .reject { |passage| passage.text.match?(EDITION_NUMERAL) }
      end

      def text_html(html)
        return html unless html.include?("numeroriga") || html.include?("quality-msg") ||
                           html.match?(COMMENTARY_RENDERED)

        fragment = Nokogiri::HTML5.fragment(html)
        fragment.css("span.numeroriga, .quality-msg").each(&:remove)
        fragment.css("h2, h3, h4").each do |heading|
          next unless heading.text.strip.match?(COMMENTARY_HEADING)

          node = heading.parent&.[]("class").to_s.include?("mw-heading") ? heading.parent : heading
          node.xpath("following-sibling::node()").each(&:remove)
          node.remove
        end
        fragment.to_html
      end

      def extra_metadata(envelope)
        title = envelope.fetch("title")
        work = work_for(title)
        metadata = work ? work_metadata(title, work) : header_metadata(title, envelope.fetch("wikitext"))
        metadata.merge(
          "proofread" => envelope.fetch("wikitext")[QUALITY, 1],
          "scan" => envelope.fetch("wikitext").match?(/<pages\b[^>]*index/i) ? "scan-backed" : "no scan",
          "url" => "https://it.wikisource.org/wiki/#{title.tr(' ', '_')}"
        ).compact.transform_values { |value| value.is_a?(String) ? Nabu::Normalize.nfc(value) : value }
      end

      def work_metadata(title, work)
        {
          "work" => work.root, "work_title" => work.work_title, "author" => work.author, "date" => work.date,
          "date_basis" => "census", "place" => work.place, "genre" => work.genre,
          "facets" => { "genre" => { "value" => work.genre } }, "edition" => work.base,
          "attribution" => (title.include?("/Dubbie attribuzioni/") ? "doubtful (the wiki's own section)" : nil)
        }
      end

      def header_metadata(title, wikitext)
        header = governing_header(title, wikitext).to_s
        window = composition_window(title, wikitext)
        genre = field(header, FIELD_TOPIC)&.downcase
        {
          "work" => governing(title)&.fetch("title") || title.split("/").first,
          "work_title" => field(header, FIELD_TITLE),
          "author" => own_author(wikitext) || name_text(header_field(header, FIELD_AUTHOR)),
          "date" => window&.except("basis"), "date_basis" => window&.fetch("basis"),
          "genre" => genre, "facets" => (genre ? { "genre" => { "value" => genre } } : nil),
          "edition" => edition_note(header),
          "translator" => (translated?(header) ? field(header, FIELD_TRANSLATOR) : nil)
        }
      end

      def edition_note(header)
        parts = []
        editor = field(header, FIELD_EDITOR)
        parts << "curatore: #{editor}" if editor
        scan = field(header, "URL della versione cartacea a fronte")
        parts << "scan: #{scan}" if scan
        parts.empty? ? "edition not named on the wiki" : parts.join(" · ")
      end
    end
  end
end
