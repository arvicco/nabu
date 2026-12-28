# frozen_string_literal: true

require_relative "indexed_wikisource"

module Nabu
  module Adapters
    # ca-wikisource — the medieval works on the Catalan Wikisource
    # (Viquitexts), keyed by hand from 19th- and early-20th-century
    # editions that print the medieval spelling, and one 16th-century
    # manuscript: the chronicles of Desclot, Muntaner and Pere el
    # Cerimoniós, Ramon Llull (the Gentil, the Primera e segona intenció,
    # the Mil proverbis, the Llibre de les bèsties), Ausiàs March (the 1884
    # Barcelona edition and the Escorial manuscript L.III.26), Bernat
    # Metge (Lo somni, Valter e Griselda) and Tirant lo Blanch, volume I.
    #
    # The scan-indexed wikisource family (IndexedWikisource) does the
    # fetch — the cone, batched revisions, the Index evidence, one
    # oldid-pinned action=parse rendering per admitted page, the
    # ProofreadPage level histogram, all-or-nothing on canonical; this
    # class is the census and the per-work metadata.
    #
    # == The cone (census 2026-12-27, read first-hand on the API)
    #
    # The selection rule: the medieval works whose transcription follows
    # an edition printing the medieval text in its own spelling, with most
    # of its scan pages proofread. Twelve works on nine scan Indexes
    # (WORKS). Most chapter pages transclude their scan pages through the
    # {{Pàgina}} template rather than a <pages index> tag, so the Index's
    # embeddedin list misses them (Desclot: 2 of 172 pages): the cone is
    # the works' title PREFIXES, with the Indexes' embeddedin lists beside
    # them. Census per Index (Pàgina pages proofread / in the scan, as the
    # scout read them): Muntaner 551/590, Desclot 374/390, Pere III
    # 318/339, Llull's Obres 380/522, the Bèsties 100 validated, March
    # 1884 258/291, the Escorial manuscript 455/467, Lo somni 270
    # validated, Tirant I 393/401.
    #
    # Left out (the row's selection): the Llibre dels feits (most scan
    # pages not created), the Homilies d'Organyà (likewise), the
    # Disputació de l'Ase (not the medieval text), the Llibre d'Amic e
    # Amat (modern spelling), Tirant volumes II–IV (little proofread).
    #
    # == The rules
    #
    # excluded (EXCLUDED_TITLES, each with its reason): the editions'
    # title pages, contents, editors' prefaces and introductions ·
    # apparatus (APPARATUS_SEGMENT: tables, indexes, glossaries, the
    # rubric list, the edition notes) · uncensused (a page under a work's
    # prefix whose root is not in WORKS — never admitted, counted loudly) ·
    # unscanned (a page that transcludes none of its work's scan — a
    # navigation or disambiguation page, not the edition's text). Then
    # the family rules (edition_taint over the scan names' years: all
    # 1844–1905, never tainted).
    #
    # == Language, dates, places
    #
    # Language cat for every passage. Each work carries its composition
    # date (class composition, the basis in raw) — all inside the Old
    # Catalan band (1080–1500), so the date-band rule stages the
    # documents on ca:old. The Escorial copy (1546–1547) is dated by its
    # poems' composition, the copy's year in raw. The attributed place of
    # composition rides "place" where the scholarship names one.
    #
    # == License
    #
    # The texts are public domain (works of 1274–1490; editions of
    # 1844–1905; a manuscript of 1546–1547). The transcription layer is
    # the site's: "Text disponible sota la Llicència de Creative Commons
    # Reconeixement/Compartir-Igual; es poden aplicar termes addicionals."
    # (ca.wikisource.org footer, verbatim, read 2026-12-27; rightsinfo:
    # "Creative Commons Attribution-Share Alike 4.0") → attribution,
    # credit the Wikisource contributors.
    class CaWikisource < IndexedWikisource
      API_URL = "https://ca.wikisource.org/w/api.php"
      STATE_FILE = ".ca-wikisource-fetch.json"
      URN_PREFIX = "urn:nabu:ca-wikisource:"
      INDEX_NS = "Llibre"
      PAGE_NS = 102
      LANGUAGE = "cat"
      # The wiki answered 429 to short bursts (the 2026-12 scout): a slower
      # pace than the house wiki delay.
      DELAY = 3.0
      # const: the first read's requests, about — the census of 2026-12-27:
      # one rendering per admitted page (814) beside the cone's listings,
      # the batched revisions and the nine Indexes' evidence
      FETCH_REQUESTS = 985

      # The whole read as this adapter declares it — what the run register
      # prices a fetching sync from (`nabu runs start sync ca-wikisource`).
      def self.fetch_declaration = { requests: FETCH_REQUESTS, delay: DELAY }

      # The scan-page mark (a control character no text carries) and the
      # length past which a passage is cut at its scan pages (#passages_for).
      PAGE_MARK = "\u0003"
      # const: passage-length judgment — the March poems and Muntaner's
      # paragraphs stay whole under it, the one-paragraph chapters do not
      LONG_PASSAGE = 3_000

      # One censused work. +root+ the root page title (the census key: every
      # page under it is this work); +scan+ the scan Index file name its
      # pages transclude; +prefix+ the title prefix walked (nil = the root
      # alone); +date+ the structured MetadataDates shape (class
      # composition, the basis in raw); +place+ the attributed place of
      # composition (named, no gazetteer ref); +genre+ the census's own
      # label (folded in config/kind_map.yml); +base+ the edition.
      Work = Data.define(:root, :scan, :prefix, :work_title, :author, :date, :place, :genre, :base)

      def self.dated(first, last, raw:)
        { "not_before" => first, "not_after" => last, "class" => "composition", "raw" => raw }
      end

      MUNTANER_SCAN = "Chronik des edlen en Ramon Muntaner (1844).djvu"
      DESCLOT_SCAN = "Crónica del Rey en Pere e dels seus antecessors passats (1885).djvu"
      PERE_SCAN = "Crónica del rey d'Arago en Pere IV (1885).djvu"
      LLULL_SCAN = "Obres de Ramón Llull (1886).djvu"
      BESTIES_SCAN = "Llibre de les besties (1905).djvu"
      MARCH_SCAN = "Obras de Ausias March (1884).djvu"
      ESCORIAL_SCAN = "Les obres del valeros y extrenu caualler uigil y elegantissim poeta Ausiàs March " \
                      "(1546-1547).djvu"
      METGE_SCAN = "Lo sompni (1891).djvu"
      TIRANT_SCAN = "Tirant lo Blanch I (1873-1905).djvu"

      PERE = "Crónica del rey d'Arago en Pere IV lo Ceremoniós, ó del Punyalet"
      MARCH = "Obras del poeta valenciá Ausias March"
      ESCORIAL = "Les obres del valeros y extrenu caualler uigil y elegantissim poeta Ausiàs March"
      LLULL_BASE = "Obres de Ramon Llull, ed. Jeroni Rosselló, Palma 1886 (scan #{LLULL_SCAN})".freeze
      MARCH_DATE = dated(1425, 1459, raw: "Ausiàs March's poems: from the 1420s to his death in 1459")

      WORKS = [
        Work.new(root: "Chronik des edlen en Ramon Muntaner", scan: MUNTANER_SCAN,
                 prefix: "Chronik des edlen en Ramon Muntaner", work_title: "Crònica (Ramon Muntaner)",
                 author: "Ramon Muntaner",
                 date: dated(1325, 1328, raw: "begun 15 May 1325 by the author's own statement (ch. 1), " \
                                              "finished c. 1328"),
                 place: "Xirivella (horta de València) — the author's own statement", genre: "chronicle",
                 base: "Karl Lanz (ed.), Chronik des edlen En Ramon Muntaner, Stuttgart 1844 " \
                       "(scan #{MUNTANER_SCAN})"),
        Work.new(root: "Crònica de Bernat Desclot", scan: DESCLOT_SCAN, prefix: "Crònica de Bernat Desclot",
                 work_title: "Llibre del rei En Pere (Bernat Desclot)", author: "Bernat Desclot",
                 date: dated(1283, 1288, raw: "written in the 1280s, its narrative ending with the death " \
                                              "of Peter the Great in 1285"),
                 place: nil, genre: "chronicle",
                 base: "Crónica del rey en Pere e dels seus antecessors passats, Barcelona 1885 " \
                       "(scan #{DESCLOT_SCAN})"),
        Work.new(root: PERE, scan: PERE_SCAN, prefix: PERE,
                 work_title: "Crònica de Pere el Cerimoniós", author: "Pere el Cerimoniós (Peter IV of Aragon)",
                 date: dated(1349, 1386, raw: "drafted in stages from c. 1349, last revised in the 1380s " \
                                              "(the king died in 1387)"),
                 place: nil, genre: "chronicle",
                 base: "Crónica del rey d'Aragó en Pere IV lo Ceremoniós, ó del Punyalet, ed. Josep Coroleu, " \
                       "1885 (scan #{PERE_SCAN})"),
        Work.new(root: "Libre del gentil e los tres savis", scan: LLULL_SCAN,
                 prefix: "Libre del gentil e los tres savis", work_title: "Libre del gentil e los tres savis",
                 author: "Ramon Llull", date: dated(1274, 1276, raw: "c. 1274–1276"),
                 place: "Mallorca — attributed", genre: "religious dialogue", base: LLULL_BASE),
        Work.new(root: "Libre de la primera e segona intencio", scan: LLULL_SCAN,
                 prefix: "Libre de la primera e segona intencio", work_title: "Libre de intenció",
                 author: "Ramon Llull", date: dated(1282, 1287, raw: "c. 1283–1287"),
                 place: nil, genre: "treatise", base: LLULL_BASE),
        Work.new(root: "Libre de mil proverbis", scan: LLULL_SCAN, prefix: "Libre de mil proverbis",
                 work_title: "Libre de mil proverbis", author: "Ramon Llull",
                 date: dated(1302, 1302, raw: "1302"), place: "Mallorca — attributed", genre: "proverbs",
                 base: LLULL_BASE),
        Work.new(root: "Llibre de les besties (1905)", scan: BESTIES_SCAN, prefix: "Llibre de les besties (1905)",
                 work_title: "Llibre de les bèsties (Fèlix, book VII)", author: "Ramon Llull",
                 date: dated(1288, 1289, raw: "the Llibre de meravelles (Fèlix), of which it is book VII: " \
                                              "1288–1289"),
                 place: "Paris — attributed", genre: "fable",
                 base: "Llibre de les besties, Barcelona 1905 (scan #{BESTIES_SCAN})"),
        Work.new(root: MARCH, scan: MARCH_SCAN, prefix: MARCH, work_title: "Poems (Ausiàs March)",
                 author: "Ausiàs March", date: MARCH_DATE, place: "Valencia (the kingdom) — attributed",
                 genre: "lyric poetry",
                 base: "Obras del poeta valenciá Ausias March, ed. Francesch Fayos y Antony, Barcelona: Joan " \
                       "Roca y Bros, 1884 — after the editions of 1539, 1545, 1555 and 1560 (scan #{MARCH_SCAN})"),
        Work.new(root: ESCORIAL, scan: ESCORIAL_SCAN, prefix: nil, work_title: "Poems (Ausiàs March)",
                 author: "Ausiàs March",
                 date: MARCH_DATE.merge("raw" => "#{MARCH_DATE['raw']}; this copy made 1546–1547"),
                 place: "Valencia (the kingdom) — attributed", genre: "lyric poetry",
                 base: "manuscript, Real Biblioteca del Monasterio de El Escorial, L.III.26, copied 1546–1547 " \
                       "— transcribed from its scans (scan #{ESCORIAL_SCAN})"),
        Work.new(root: "Lo sompni", scan: METGE_SCAN, prefix: "Lo sompni", work_title: "Lo somni",
                 author: "Bernat Metge", date: dated(1399, 1399, raw: "1399"),
                 place: "Barcelona — attributed", genre: "dialogue",
                 base: "Lo sompni, 1891 (scan #{METGE_SCAN})"),
        Work.new(root: "Historia de Valter e de la pacient Griselda", scan: METGE_SCAN, prefix: nil,
                 work_title: "Història de Valter e de la pacient Griselda", author: "Bernat Metge",
                 date: dated(1388, 1388, raw: "1388 — Metge's Catalan version of Petrarch's Latin " \
                                              "Griselda"),
                 place: "Barcelona — attributed", genre: "novella",
                 base: "Lo sompni, 1891 (scan #{METGE_SCAN})"),
        Work.new(root: "Tirant lo Blanch (1905)", scan: TIRANT_SCAN, prefix: "Tirant lo Blanch (1905)/1",
                 work_title: "Tirant lo Blanch, volume I", author: "Joanot Martorell (and Martí Joan de Galba)",
                 date: dated(1460, 1490, raw: "written c. 1460–1464 (Martorell died in 1465), finished " \
                                              "by another hand and printed at Valencia in 1490"),
                 place: "Valencia — attributed", genre: "chivalric romance",
                 base: "the 1490 Valencia text reprinted at Barcelona, 1873–1905, volume I " \
                       "(scan #{TIRANT_SCAN})")
      ].freeze

      WORK_BY_ROOT = WORKS.to_h { |work| [work.root, work] }.freeze

      CONE = {
        categories: {}, prefixes: WORKS.filter_map(&:prefix).uniq,
        titles: WORKS.reject(&:prefix).map(&:root), indexes: WORKS.map(&:scan).uniq
      }.freeze

      EXCLUDED_TITLES = {
        "Chronik des edlen en Ramon Muntaner" => "the 1844 edition's title pages and contents",
        "Chronik des edlen en Ramon Muntaner/Vorrede" => "Karl Lanz's German preface (1844)",
        "Crònica de Bernat Desclot" => "the 1885 edition's title page and table of chapters",
        "Crònica de Bernat Desclot/Los cronistas catalans" => "the 1885 edition's preface",
        PERE => "the 1885 print's title pages and contents",
        "#{PERE}/Prólech" => "the editor's prologue to the 1885 print",
        "Obras de Ramón Lull" => "the 1886 volume's front matter and table",
        "Libre del gentil e los tres savis" => "the work's landing page — its contents, no text of its own",
        "Libre de la primera e segona intencio" => "the work's landing page — its contents",
        "Libre de mil proverbis" => "the work's landing page — its contents",
        "Llibre de les besties (1905)" => "the 1905 edition's title pages and introduction",
        MARCH => "the 1884 edition's title pages and contents",
        "#{MARCH}/Dedicatòria" => "the editor's dedication (1884)",
        "#{MARCH}/Pròleg" => "the editor's prologue (1884)",
        "Lo sompni" => "the work's landing page — its contents",
        "Tirant lo Blanch (1905)/1" => "volume I's landing page — its contents",
        "Tirant lo Blanch (1873-1905)" => "the reprint's title page and list of volumes"
      }.freeze

      # Editorial apparatus by title segment: tables, indexes, glossaries,
      # the rubric list, the edition note; the March 1884 section heads
      # (Cants d'amor …) are one-line contents pages.
      APPARATUS_SEGMENT = /\A(?:Taula|Index|Glosari|Rúbriques|Edició|Portada|Pòrtic|Cants\ d'amor|Cants\ de\ mort|
                             Cants\ morals|Cant\ espiritual)\z/x

      RULE_NOTES = IndexedWikisource::RULE_NOTES.merge(
        excluded: "censused exclusion(s) — the editions' title pages, contents and editors' prefaces " \
                  "(EXCLUDED_TITLES, each with its reason)",
        apparatus: "editorial apparatus page(s) (tables, indexes, glossaries, the rubric list, the edition " \
                   "note, the March section heads)",
        unscanned: "page(s) under a work's prefix transcluding none of its scan — navigation, not the text"
      ).freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "ca-wikisource",
        name: "Catalan Wikisource — the medieval works (Desclot · Muntaner · Pere el Cerimoniós · Llull · " \
              "Ausiàs March · Metge · Tirant lo Blanch)",
        license: "Texts public domain (works of 1274–1490; editions of 1844–1905; a manuscript of " \
                 "1546–1547); the transcription layer: \"Text disponible sota la Llicència de Creative " \
                 "Commons Reconeixement/Compartir-Igual; es poden aplicar termes addicionals.\" " \
                 "(ca.wikisource.org footer, verbatim, read 2026-12-27; rightsinfo: Creative Commons " \
                 "Attribution-Share Alike 4.0) → attribution, credit the Wikisource contributors",
        license_class: "attribution",
        upstream_url: "https://ca.wikisource.org/",
        parser_family: "wikisource-html",
        credit: "Catalan Wikisource (ca.wikisource.org) contributors, CC BY-SA 4.0"
      )

      def self.manifest = MANIFEST

      def initialize(delay: DELAY, http: Nabu::ZipFetch.default_http)
        super
      end

      # The censused work a page title belongs to (by its root), or nil.
      def work_for(title) = WORK_BY_ROOT[title] || WORK_BY_ROOT[title.split("/").first]

      # The census gate first: a censused exclusion, a page outside the
      # census, a page that transcludes none of its work's scan; then the
      # family rules.
      def wikitext_class(title, wikitext)
        return :excluded if EXCLUDED_TITLES.key?(title)

        work = work_for(title) or return :uncensused
        return :unscanned unless wikitext.tr("_", " ").include?(work.scan.delete_suffix(".djvu"))

        super
      end

      def discovery_skips(workdir)
        classes = Hash.new(0)
        unknown = []
        envelope_paths(workdir).each do |path|
          envelope = read_envelope(path)
          klass = page_class(envelope)
          next if klass == :text

          klass == :uncensused ? unknown << envelope.fetch("title") : classes[klass] += 1
        end
        Nabu::Adapter::DiscoverySkips.new(
          skipped_by_rule: classes.values.sum, unrecognized: unknown.size,
          notes: RULE_NOTES.filter_map { |klass, note| "#{classes[klass]} #{note}" if classes[klass].positive? } +
                 unknown.map { |title| "uncensused page: #{title}" }
        )
      end

      private

      # The family parse, with one repair: several transcriptions (Llull,
      # Pere's chronicle) key a whole chapter as ONE paragraph across many
      # scan pages (12,000–16,000 characters). The rendering marks every
      # scan page with span.pagenum; a passage longer than LONG_PASSAGE is
      # cut at those marks (one passage per scan page), shorter ones keep
      # their paragraph whole. The mark never reaches a passage.
      def passages_for(envelope)
        @passages ||= {}
        @passages[envelope.fetch("pageid")] ||= split_long(parser.parse(mark_pages(envelope["html"].to_s)))
      end

      def mark_pages(html)
        return html unless html.include?("pagenum")

        fragment = Nokogiri::HTML5.fragment(html)
        fragment.css("span.pagenum").each { |span| span.add_next_sibling(Nokogiri::XML::Text.new(PAGE_MARK, fragment.document)) }
        fragment.to_html
      end

      def split_long(passages)
        passages.flat_map do |passage|
          pieces = passage.text.size > LONG_PASSAGE ? passage.text.split(PAGE_MARK) : [passage.text]
          pieces.filter_map do |piece|
            text = piece.delete(PAGE_MARK).split("\n").map(&:strip).reject(&:empty?).join("\n")
            passage.with(text: text) unless text.match?(/\A[[:punct:][:space:]\d]*\z/)
          end
        end
      end

      def extra_metadata(envelope)
        title = envelope.fetch("title")
        work = work_for(title)
        {
          "work" => work.root, "work_title" => work.work_title, "author" => work.author, "date" => work.date,
          "place" => work.place, "genre" => work.genre, "facets" => { "genre" => { "value" => work.genre } },
          "edition" => work.base, "url" => "https://ca.wikisource.org/wiki/#{title.tr(' ', '_')}"
        }.compact.transform_values { |value| value.is_a?(String) ? Nabu::Normalize.nfc(value) : value }
      end
    end
  end
end
