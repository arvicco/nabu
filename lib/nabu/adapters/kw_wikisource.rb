# frozen_string_literal: true

require_relative "slavic_wikisource_html"
require_relative "cornish_wikisource_parser"
require_relative "kw_wikisource_vocabularium_lane"

module Nabu
  module Adapters
    # kw-wikisource — the traditional Cornish texts on Multilingual
    # Wikisource (wikisource.org, Category:Kernewek): Old Cornish (the
    # Vocabularium Cornicum), Middle Cornish (the Ordinalia, Pascon agan
    # Arluth, the Charter Fragment, Beunans Meriasek, Tregear's Homilies,
    # the Creacon of the World) and Late Cornish (Lhuyd 1707, Bodinar
    # 1776, Pryce 1790). The library held no Cornish text before it.
    #
    # The wikisource-html family (SlavicWikisourceHtml) does the fetch —
    # the category walk, batched revisions, one oldid-pinned action=parse
    # rendering per admitted page, all-or-nothing on canonical — and the
    # discovery; this class is the census and the parse. The rendering is
    # needed because the Vocabularium's diplomatic text is a transclusion
    # of scan pages; the other pages are hand-keyed line by line.
    #
    # == The census (2026-12-23, read first-hand on the API)
    #
    # Category:Kernewek has 24 members: 22 in the main namespace, the
    # Kernewek main page (Wikisource:, ns 4) and the Vocabularium scan
    # Index (ns 106), neither walked. Of the 22:
    # ADMITTED (19 pages, 12 works — WORKS below, each with what the page
    # states of its edition): Origo Mundi, Passio Christi, Resurrexio
    # Domini (Norris's 1859 text, his footnotes inline), Pascon agan
    # Arluth, the Charter Fragment, the Beunans Meriasek excerpt (Stokes
    # 1872, ll. 3156–3228), the Homelyes XIII in Cornysche (Keith Syed's
    # file of Bice's 1969 edition, reissued 1994 — the 16th-century
    # manuscript text; a pre-modern text is acquired and credited, the
    # edition named in base_edition), the Creacon of the World in five
    # parts, the Vocabularium twice (the diplomatic transcription of the
    # manuscript and the Campanile-numbered word list), Lhuyd's Cornish
    # preface and John of Chyannor (1707), Bodinar's letter (1776) and the
    # two Pryce pieces (1790).
    # SKIPPED BY RULE (:excluded, EXCLUDED_TITLES with the reason): the
    # Creacon landing page (contents only), the Lord's Prayer in the
    # revived spelling and Jenner's 1904 dedication (Revived Cornish —
    # modern compositions, not texts of the period).
    # A main-namespace page in neither table is UNRECOGNIZED (loud): a new
    # upstream page waits for its census row.
    #
    # == Passages and references
    #
    # One passage per verse line, glossary entry, manuscript line or prose
    # paragraph (CornishWikisourceParser). Where the transcription prints
    # the edition's own numbering it rides the passage: "line" (Norris's
    # and Stokes's line numbers — every fifth printed, the rest counted),
    # "stanza" (Pascon), "entry" (Campanile's numbers), "folio"; the
    # composed "citation" uses the conventional sigla (OM 25, PC 3242, RD
    # 2646, PA 84.3, BM 3156, CW 2548, CF 5, VC 391, TH fo. 5a). Speakers,
    # sections, the editors' variant readings ("apparatus") and trailing
    # stage directions ride annotations; stage directions on their own
    # line are passages in their own language (Latin rubrics in the
    # Ordinalia and Meriasek, English in the Creacon). Pryce's English
    # translations ride as English passages after the Cornish.
    #
    # == License
    #
    # The texts are public domain (manuscripts of c. 1100–1611, prints of
    # 1707–1872). The transcription layer is the site's: "Text is
    # available under the Creative Commons Attribution-ShareAlike License;
    # additional terms may apply." (wikisource.org footer, verbatim, read
    # 2026-12-23) → attribution, credit the Wikisource contributors.
    class KwWikisource < SlavicWikisourceHtml
      API_URL = "https://wikisource.org/w/api.php"
      STATE_FILE = ".kw-wikisource-fetch.json"
      URN_PREFIX = "urn:nabu:kw-wikisource:"
      LANGUAGE = "cnx"
      CONE = { categories: { "Category:Kernewek" => 0 }, prefixes: [], titles: [] }.freeze

      Profile = CornishWikisourceParser::Profile

      # One censused page. +title+ the page title (the census key); +work+
      # the work key (the Creacon's five pages share one); +siglum+ the
      # conventional citation siglum; +lect+ the registry code of the text
      # lines; +stage+ the language of its stage directions; +date+ the
      # structured MetadataDates shape (class composition, the basis in
      # raw); +place+ the attributed place of composition (named, no
      # gazetteer ref); +base+ what the page states of its edition.
      Work = Data.define(:title, :work, :work_title, :siglum, :lect, :stage, :author, :date, :place, :genre,
                         :base, :profile, :note) do
        def initialize(title:, work:, work_title:, siglum:, lect:, author:, date:, place:, genre:, base:,
                       profile:, stage: "lat", note: nil)
          super
        end
      end

      def self.dated(first, last = first, raw:)
        { "not_before" => first, "not_after" => last, "class" => "composition", "raw" => raw }
      end

      ORDINALIA_DATE = dated(1375, 1425, raw: "the Ordinalia: composed in the late 14th century; the " \
                                              "manuscript (Oxford, Bodleian MS Bodley 791) c. 1400")
      ORDINALIA_PLACE = "Penryn (Glasney College), Cornwall — attributed"
      NORRIS = "Edwin Norris, The Ancient Cornish Drama (Oxford 1859) — his text, folio marks and " \
               "footnotes as transcribed on the page (the page states no edition; the line numbers, " \
               "notes and the 'B' copy readings are Norris's)"
      ORDINALIA_HEADINGS = /INCIPIT|ORDINALE|DOMINI|PASSIO|RESURREX|EXPLICIT/
      ORDINALIA_PROFILE = Profile.new(mode: :verse, headings: ORDINALIA_HEADINGS)
      CREACON = { work: "creacon-of-the-world", work_title: "The Creacon of the World (Gwreans an Bys)",
                  siglum: "CW", lect: "cnx", stage: "eng", author: "William Jordan (copyist, 1611)",
                  date: dated(1530, 1611, raw: "the colophon: 'wryten by William Jordan: the XIIth of " \
                                               "August 1611' (the copy, Bodleian MS Bodley 219); the " \
                                               "play itself is of the 16th century"),
                  place: "Cornwall", genre: "mystery play",
                  base: "unstated — the page carries Stokes's 1864 line numbers with Norris's (N) and " \
                        "other variant readings in braces and bracketed counter-numbers" }.freeze
      LATE_PRYCE = "William Pryce, Archaeologia Cornu-Britannica (Sherborne 1790) — the page's own " \
                   "statement"
      LHUYD = "Edward Lhuyd, Archaeologia Britannica (Oxford 1707) — the page's own statement"

      WORKS = [
        Work.new(title: "Origo Mundi", work: "ordinalia",
                 work_title: "Ordinale de Origine Mundi (the Ordinalia, play 1)",
                 siglum: "OM", lect: "cnx", author: "anonymous", date: ORDINALIA_DATE, place: ORDINALIA_PLACE,
                 genre: "mystery play", base: NORRIS, profile: ORDINALIA_PROFILE),
        Work.new(title: "Passio Christi", work: "ordinalia", work_title: "Passio Domini Nostri Jhesu Christi " \
                                                                         "(the Ordinalia, play 2)",
                 siglum: "PC", lect: "cnx", author: "anonymous", date: ORDINALIA_DATE, place: ORDINALIA_PLACE,
                 genre: "mystery play", base: NORRIS, profile: ORDINALIA_PROFILE),
        Work.new(title: "Resurrexio Domini", work: "ordinalia",
                 work_title: "Ordinale de Resurrexione Domini (the Ordinalia, play 3)",
                 siglum: "RD", lect: "cnx", author: "anonymous", date: ORDINALIA_DATE, place: ORDINALIA_PLACE,
                 genre: "mystery play", base: NORRIS, profile: ORDINALIA_PROFILE),
        Work.new(title: "Pascon Agan Arluth", work: "pascon-agan-arluth",
                 work_title: "Pascon agan Arluth (the Passion of our Lord)", siglum: "PA", lect: "cnx",
                 author: "anonymous",
                 date: dated(1375, 1450, raw: "the Passion poem: composed c. 1375–1450; the manuscript " \
                                              "London, BL MS Harley 1782, 15th century"),
                 place: "Cornwall", genre: "religious poem",
                 base: "unstated — the page carries the stanza numbering of the printed editions (259 stanzas)",
                 profile: Profile.new(mode: :stanza, stop: /\AScan settings:/)),
        Work.new(title: "Charter Fragment", work: "charter-fragment", work_title: "The Charter Fragment",
                 siglum: "CF", lect: "cnx", author: "anonymous",
                 date: dated(1375, 1425, raw: "c. 1400 — the hand on the back of BL Add. Charter 19491 " \
                                              "(a charter of 1340)"),
                 place: "Cornwall", genre: "verse fragment",
                 base: "unstated — the page numbers every fifth line in brackets",
                 profile: Profile.new(mode: :verse)),
        Work.new(title: "Beunans Meriasek (Whitley Stokes)", work: "beunans-meriasek",
                 work_title: "Beunans Meriasek (the Life of St Meriasek), ll. 3156–3228", siglum: "BM",
                 lect: "cnx", author: "anonymous; written by dominus Hadton (Radulphus Ton), 1504",
                 date: dated(1504, raw: "the manuscript's colophon: 1504 (Aberystwyth, NLW MS Peniarth 105B)"),
                 place: "Camborne, Cornwall — attributed", genre: "mystery play",
                 base: "Whitley Stokes, Beunans Meriasek. The Life of Saint Meriasek, Bishop and Confessor. " \
                       "A Cornish Drama (London: Trübner 1872) — the page's own title page; an excerpt",
                 profile: Profile.new(mode: :verse, start: /\AHic pompabit Rex Massen/)),
        Work.new(title: "Homelyes XIII in Cornysche", work: "tregear-homilies",
                 work_title: "Homelyes XIII in Cornysche (the Tregear Homilies)", siglum: "TH", lect: "cnx",
                 author: "John Tregear (tr.)",
                 date: dated(1555, 1560, raw: "John Tregear's translation of Bishop Bonner's Homelies " \
                                              "(1555); the manuscript London, BL Add. MS 46397"),
                 place: "Cornwall", genre: "homilies",
                 base: "Christopher Bice's edition (1969, reissued by Kernewek dre Lyther 1994) — Keith " \
                       "Syed's computer file, following Bice 'in every detail' (the page's own introduction)",
                 profile: Profile.new(mode: :prose, start: /\ACUM\s+TE\s+JHESUS/,
                                      headings: /\A[^a-z]*[[:upper:]]{3}[^a-z]*\z/)),
        Work.new(title: "Creacon of the World/1", **CREACON,
                 profile: Profile.new(mode: :verse, start: /\ATHE FATHER IN HEAVEN/)),
        Work.new(title: "Creacon of the World/2", **CREACON, profile: Profile.new(mode: :verse, start: /\S/)),
        Work.new(title: "Creacon of the World/3", **CREACON, profile: Profile.new(mode: :verse, start: /\S/)),
        Work.new(title: "Creacon of the World/4", **CREACON, profile: Profile.new(mode: :verse, start: /\S/)),
        Work.new(title: "Creacon of the World/5", **CREACON, profile: Profile.new(mode: :verse, start: /\S/)),
        Work.new(title: "Vocabularium Cornicum", work: "vocabularium-cornicum",
                 work_title: "Vocabularium Cornicum (the Old Cornish glossary) — the manuscript text",
                 siglum: "VC", lect: "oco", author: "anonymous",
                 date: dated(1100, 1200, raw: "the Old Cornish glossary in London, BL Cotton MS Vespasian " \
                                              "A.xiv, c. 1100 (the page's header: c. 1200)"),
                 place: "Cornwall", genre: "glossary",
                 base: "the scan Index:Vocabularium Cornicum.djvu (7 pages) — a diplomatic transcription, " \
                       "the manuscript's abbreviations kept",
                 profile: Profile.new(mode: :lines)),
        Work.new(title: "Vocabularium Cornicum (Campanile edition)", work: "vocabularium-cornicum",
                 work_title: "Vocabularium Cornicum — the word list in the order of the manuscript spellings",
                 siglum: "VC", lect: "oco", author: "anonymous",
                 date: dated(1100, 1200, raw: "the Old Cornish glossary in London, BL Cotton MS Vespasian " \
                                              "A.xiv, c. 1100"),
                 place: "Cornwall", genre: "glossary",
                 base: "Enrico Campanile's edition (the page: 'based on Campanile edition'), his entry numbers",
                 profile: Profile.new(mode: :entries, start: /\Aa:\s/)),
        Work.new(title: "Archaeologia Britannica", work: "lhuyd-cornish-preface",
                 work_title: "Lhuyd's Cornish preface to his Cornish grammar (Archaeologia Britannica)",
                 siglum: "AB", lect: "kw", author: "Edward Lhuyd",
                 date: dated(1707, raw: "printed in Archaeologia Britannica, Oxford 1707"),
                 place: "Oxford", genre: "preface", base: LHUYD,
                 profile: Profile.new(mode: :prose, start: /\ADHAN TIZ/, headings: /\A[^a-z]*[[:upper:]]{3}[^a-z]*\z/)),
        Work.new(title: "Dzhuan Tshei an Hor", work: "john-of-chyannor",
                 work_title: "Dzhûan Tshei an Hɐr (John of Chyannor)", siglum: "JCH", lect: "kw",
                 author: "anonymous (printed by Edward Lhuyd)",
                 date: dated(1660, 1707, raw: "the page: from Lhuyd's Archaeologia Britannica (1707), " \
                                              "material gathered in the 1660s"),
                 place: "St Levan, Cornwall — the tale's own setting", genre: "folktale", base: LHUYD,
                 profile: Profile.new(mode: :prose, start: /\ADzh/)),
        Work.new(title: "Lyther William Bodinar", work: "bodinar-letter",
                 work_title: "William Bodinar's letter (1776)", siglum: "WB", lect: "kw",
                 author: "William Bodinar of Mousehole",
                 date: dated(1776, raw: "the page's own date (Lyther William Bodinar (1776))"),
                 place: "Mousehole, Cornwall", genre: "letter",
                 base: "unstated", profile: Profile.new(mode: :prose, start: /\ABluth/)),
        Work.new(title: "Delkiow Sevi (A Cornish Song)", work: "delkiow-sevi",
                 work_title: "Delkiow Sevi (A Cornish Song)", siglum: "DS", lect: "kw", author: "anonymous",
                 date: dated(1698, 1790, raw: "the note: first heard sung at Carclew in 1698; printed by " \
                                              "Pryce 1790"),
                 place: "Carclew, Cornwall", genre: "song", base: LATE_PRYCE,
                 profile: Profile.new(mode: :lines, start: /\APelea/, translation_from: /\AWhither are you/,
                                      stop: /\A☞/)),
        Work.new(title: "Drake Proanter East, the Toby Trethell", work: "drake-certificate",
                 work_title: "Drake Proanter East, the Toby Trethell (a parson's certificate)", siglum: "DP",
                 lect: "kw", author: "Drake, parson of St Just",
                 date: dated(1660, 1709, raw: "had from Lhuyd (d. 1709) and Gwavas (Tonkin's note); printed " \
                                              "by Pryce 1790"),
                 place: "St Just, Cornwall", genre: "certificate", base: LATE_PRYCE,
                 profile: Profile.new(mode: :lines, start: /\ADrake Proanter/,
                                      translation_from: /\ADrake Parson of St\. Just/, stop: /\AThese I had from/))
      ].freeze

      WORK_BY_TITLE = WORKS.to_h { |work| [work.title, work] }.freeze

      EXCLUDED_TITLES = {
        "Creacon of the World" => "the landing page — the five parts' contents list, no text of its own",
        "Pader Agan Arloedh" => "the Lord's Prayer in a revived spelling — a modern composition",
        "Dhô'm Gwrêg Gernûak" => "Henry Jenner's dedication of 1904 — Revived Cornish, a modern composition"
      }.freeze

      RULE_NOTES = SlavicWikisourceHtml::RULE_NOTES.merge(
        excluded: "censused exclusion(s) — the Creacon landing page and two Revived-Cornish compositions"
      ).freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "kw-wikisource",
        name: "Multilingual Wikisource — the traditional Cornish texts (the Ordinalia, Pascon agan Arluth, " \
              "Beunans Meriasek, Tregear, the Creacon, the Vocabularium Cornicum, Late Cornish)",
        license: "Texts public domain (manuscripts of c. 1100–1611, prints of 1707–1872); the " \
                 "transcription layer: \"Text is available under the Creative Commons " \
                 "Attribution-ShareAlike License; additional terms may apply.\" (wikisource.org footer, " \
                 "verbatim, read 2026-12-23) → attribution, credit the Wikisource contributors",
        license_class: "attribution",
        upstream_url: "https://wikisource.org/wiki/Category:Kernewek",
        parser_family: "cornish-wikisource",
        credit: "Multilingual Wikisource (wikisource.org) contributors, CC BY-SA"
      )

      def self.manifest = MANIFEST

      # The Vocabularium word list read as a dictionary shelf: the declared
      # secondary dictionary lane (KwWikisourceVocabulariumLane's note).
      def self.dictionary_lane = KwWikisourceVocabulariumLane.new

      # The census gate: a censused exclusion skips by rule, a page in
      # neither table is unrecognized (never rendered, never admitted).
      def wikitext_class(title, wikitext)
        return :excluded if EXCLUDED_TITLES.key?(title)
        return :uncensused unless WORK_BY_TITLE.key?(title)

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

      def parse(document_ref)
        envelope = read_envelope(document_ref.path)
        klass = page_class(envelope)
        raise ParseError, "#{document_ref.id}: a #{klass} page reached parse (stale ref?)" unless klass == :text

        work = WORK_BY_TITLE.fetch(envelope.fetch("title"))
        document = Nabu::Document.new(
          urn: document_ref.id, language: work.lect, title: Nabu::Normalize.nfc(envelope.fetch("title")),
          canonical_path: document_ref.path, metadata: metadata_for(envelope, work)
        )
        passages_for(envelope).each_with_index do |line, index|
          document << Nabu::Passage.new(
            urn: "#{document_ref.id}:#{index + 1}", language: language_of(line, work), text: line.text,
            sequence: index + 1, annotations: annotations_for(line, work)
          )
        end
        document
      end

      # The page's rule class (the census gate first), or :text.
      def page_class(envelope)
        wikitext_class(envelope.fetch("title"), envelope.fetch("wikitext")) ||
          (passages_for(envelope).empty? ? :empty : :text)
      end

      # The composed reference: the siglum with the edition's own number.
      def self.citation(work, line)
        return "#{work.siglum} #{line.stanza}.#{line.line}" if line.stanza && line.line
        return "#{work.siglum} #{line.entry}" if line.entry
        return "#{work.siglum} #{line.line}" if line.line
        return "#{work.siglum} fo. #{line.folio}" if line.folio

        nil
      end

      private

      def passages_for(envelope)
        @passages ||= {}
        @passages[envelope.fetch("pageid")] ||= begin
          work = WORK_BY_TITLE.fetch(envelope.fetch("title"))
          parser.parse(envelope["html"].to_s, work.profile).lines
        end
      end

      def parser
        @parser ||= CornishWikisourceParser.new
      end

      def language_of(line, work)
        case line.kind
        when :stage then work.stage
        when :translation then "eng"
        else work.lect
        end
      end

      def annotations_for(line, work)
        {
          "citation" => self.class.citation(work, line),
          "line" => line.line&.to_s, "stanza" => line.stanza, "entry" => line.entry, "latin" => line.gloss,
          "folio" => line.folio, "speaker" => line.speaker && Nabu::Normalize.nfc(line.speaker),
          "section" => line.section && Nabu::Normalize.nfc(line.section),
          "stage" => line.stage, "apparatus" => line.apparatus && Nabu::Normalize.nfc(line.apparatus),
          "kind" => %i[verse prose].include?(line.kind) ? nil : line.kind.to_s
        }.compact
      end

      def metadata_for(envelope, work)
        {
          "work" => work.work, "work_title" => work.work_title, "siglum" => work.siglum,
          "author" => work.author, "date" => work.date, "place" => work.place, "genre" => work.genre,
          "facets" => { "genre" => { "value" => work.genre } }, "base_edition" => work.base, "note" => work.note,
          "cone" => Array(envelope["cone"]), "pageid" => envelope["pageid"], "revid" => envelope["revid"],
          "url" => "https://wikisource.org/wiki/#{envelope.fetch('title').tr(' ', '_')}"
        }.compact.transform_values { |value| value.is_a?(String) ? Nabu::Normalize.nfc(value) : value }
      end
    end
  end
end
