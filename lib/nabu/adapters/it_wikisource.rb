# frozen_string_literal: true

require_relative "slavic_wikisource_html"

module Nabu
  module Adapters
    # it-wikisource — four Old Italian works on the Italian Wikisource,
    # keyed by hand: Boccaccio's Decameron (Massera's edition, Laterza
    # 1927, proofread twice against its scans), Marco Polo's Milione in
    # its Tuscan version, Petrarch's Canzoniere, and the poems of Giacomo
    # da Lentini, the first poet of the Sicilian school (the three last
    # keyed from an edition the wiki does not name, proofread once
    # without a scan).
    #
    # The Wikisource family base (SlavicWikisourceHtml) does the fetch —
    # the cone, batched revisions read to the end of the API's
    # continuation, one oldid-pinned action=parse rendering per admitted
    # page, all-or-nothing on canonical; this class is the census and the
    # per-work metadata.
    #
    # == The cone (census 2027-01-01, read first-hand on the API)
    #
    # The works' title prefixes (WORKS): Decameron 135 subpages,
    # Milione 209, Canzoniere (Rerum vulgarium fragmenta) 366, Poesie
    # (Giacomo da Lentini) 47, with the four roots = 761 pages. Expected
    # at the first sync: 744 ADMITTED (the Decameron's proem, 20 day
    # introductions and conclusions, 100 novelle and the author's
    # conclusion; the Milione's 209 chapters; Petrarch's 366 poems;
    # Lentini's 44 poems and 3 of doubtful attribution), 17 SKIPPED BY
    # RULE (the four roots' contents pages; the ten Decameron day pages,
    # each the day's title leaf and rubric list; Massera's note and his
    # two indexes of names). The reconciliation against the first sync's
    # counts is the main session's, at that sync.
    #
    # Left out (the row's selection, for a later census): the rest of the
    # wiki's 12th–15th-century categories (1,710 pages, mostly single
    # poems), the Tuscan lyric collections (Cavalcanti 75 pages, Dante's
    # Rime 119, Guittone 310, Angiolieri 130 — their editions interleave
    # the editors' essays and the correspondents' poems, a census of its
    # own), and the Friulian accounts of the hospital of Udine, 1363.
    #
    # == The rules (the family's, over these settings)
    #
    # excluded (EXCLUDED_TITLES: the roots' contents pages and the
    # Decameron's day pages) · apparatus (APPARATUS_SEGMENT: Massera's
    # Nota and the two indexes of names) · empty (a rendering with no
    # text). The edition rule never bites: every work is composed before
    # 1500 (PRE_MODERN_WORKS), and the one named edition is of 1927.
    #
    # == Language, dates, places, quality
    #
    # Language ita for every passage. Each work carries its composition
    # date (class composition, the basis in raw), all inside the Old
    # Italian band (960–1400), so the date-band rule stages the documents
    # on it:old; Lentini's Sicilian reaches us in the Tuscanized form of
    # the Tuscan copyists and is declared coarse on Italian. The
    # attributed place of composition rides "place" where the scholarship
    # names one. Each page's own proofreading level ({{Qualità|avz=…}}: 75%
    # proofread once, 100% proofread twice) rides "proofread".
    #
    # == License
    #
    # The texts are public domain (works of c. 1230–1374; the one named
    # edition of 1927, its editor dead in 1930). The transcription layer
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

      CONE = { categories: {}, prefixes: WORKS.map(&:root), titles: [] }.freeze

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

      # Massera's apparatus: the editor's note and the two indexes of names.
      APPARATUS_SEGMENT = /\A(?:Nota|Indice\ dei\ nomi\ di\ luoghi|Indice\ dei\ nomi\ di\ persona)\z/x

      # Every censused work was composed before 1500: held whatever its
      # edition (the family rule's pre-modern exception).
      PRE_MODERN_WORKS = WORKS.to_h { |work| [work.root, work.date.fetch("raw")] }.freeze

      EDITION_NUMERAL = /\A\[[IVXLC]+\]\z/
      QUALITY = /\{\{\s*Qualità\s*\|[^}]*?avz\s*=\s*(\d+%)/

      MANIFEST = Nabu::SourceManifest.new(
        id: "it-wikisource",
        name: "Italian Wikisource — four Old Italian works (Boccaccio's Decameron · Marco Polo's Milione · " \
              "Petrarch's Canzoniere · Giacomo da Lentini)",
        license: "Texts public domain (works of c. 1230–1374; the one named edition of 1927); the " \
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

      private

      # The family parse, with two repairs for this wiki's rendering: the
      # verse line numbers ({{R|5}} renders span.numeroriga inside the
      # line) are dropped, never glued to the verse; and a paragraph that
      # is only the edition's bracketed numeral ("[III]", Massera's novella
      # number) drops like the family's other bare numbering.
      def passages_for(envelope)
        @passages ||= {}
        @passages[envelope.fetch("pageid")] ||=
          parser.parse(without_line_numbers(envelope["html"].to_s))
                .reject { |passage| passage.text.match?(EDITION_NUMERAL) }
      end

      def without_line_numbers(html)
        return html unless html.include?("numeroriga")

        fragment = Nokogiri::HTML5.fragment(html)
        fragment.css("span.numeroriga").each(&:remove)
        fragment.to_html
      end

      def extra_metadata(envelope)
        title = envelope.fetch("title")
        work = work_for(title) or return {}

        {
          "work" => work.root, "work_title" => work.work_title, "author" => work.author, "date" => work.date,
          "place" => work.place, "genre" => work.genre, "facets" => { "genre" => { "value" => work.genre } },
          "edition" => work.base, "proofread" => envelope.fetch("wikitext")[QUALITY, 1],
          "attribution" => (title.include?("/Dubbie attribuzioni/") ? "doubtful (the wiki's own section)" : nil),
          "url" => "https://it.wikisource.org/wiki/#{title.tr(' ', '_')}"
        }.compact.transform_values { |value| value.is_a?(String) ? Nabu::Normalize.nfc(value) : value }
      end
    end
  end
end
