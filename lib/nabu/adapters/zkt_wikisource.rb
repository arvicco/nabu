# frozen_string_literal: true

require_relative "slavic_wikisource_html"
require_relative "khitan_wikisource_parser"

module Nabu
  module Adapters
    # zkt-wikisource — the Khitan small-script inscriptions on Multilingual
    # Wikisource (wikisource.org, Category:Khitan small script): four Liao
    # epitaphs, the Kaesŏng mirror, two ink inscriptions in the White
    # Pagoda at Hohhot and the bilingual Langjun stele of 1134. The library
    # held no Khitan text before it.
    #
    # The wikisource-html family (SlavicWikisourceHtml) does the fetch —
    # the category walk, batched revisions, all-or-nothing on canonical —
    # and the discovery; this class is the census and the parse. The pages
    # are hand-keyed in wikitext ({{KhitanSmall}} per column, nothing
    # transcluded), so the family's rendering stage is skipped and the
    # parse reads the wikitext (KhitanWikisourceParser).
    #
    # == The census (2026-12-26, read first-hand on the API)
    #
    # Category:Khitan small script has 8 members, all in the main
    # namespace, all ADMITTED (WORKS below, each with what the page states
    # of its date, place and transcription base). Category:Khitan large
    # script, Jurchen and Tangut have no members. No rejected grain exists
    # inside the cone; a main-namespace page in no census row is
    # UNRECOGNIZED (loud) and waits for its row.
    #
    # == Passages
    #
    # One passage per inscribed column (language zkt), in the page's order;
    # the column number rides annotation "column" where the page names it,
    # the cover or heading label rides "label". The Chinese lines (the
    # Langjun stele's Chinese text, the Dilie cover title in seal script)
    # are passages in lzh. Lost glyphs (□) and damaged ones (⊠) are kept
    # as the keyer marked them. The script is not deciphered: the text is
    # the glyph sequence, no reading.
    #
    # == License
    #
    # The inscriptions are of 1091–1173 and public domain. The
    # transcription layer is the site's: "Text is available under the
    # Creative Commons Attribution-ShareAlike License; additional terms may
    # apply." (wikisource.org footer, verbatim) → attribution, credit the
    # Wikisource contributors.
    class ZktWikisource < SlavicWikisourceHtml
      API_URL = "https://wikisource.org/w/api.php"
      STATE_FILE = ".zkt-wikisource-fetch.json"
      URN_PREFIX = "urn:nabu:zkt-wikisource:"
      LANGUAGE = "zkt"
      CONE = { categories: { "Category:Khitan small script" => 0 }, prefixes: [], titles: [] }.freeze

      # One censused page: +date+ the structured MetadataDates shape (class
      # composition, the basis in raw); +place+ the place the page names
      # (findspot or holding museum, said which); +base+ what the page
      # states of its transcription.
      Work = Data.define(:title, :work_title, :author, :date, :place, :genre, :base)

      def self.dated(first, last = first, raw:)
        { "not_before" => first, "not_after" => last, "class" => "composition", "raw" => raw }
      end

      UNSTATED = "unstated — the page names no edition"

      WORKS = [
        Work.new(title: "Epitaph for Xiao Hudujin", work_title: "Epitaph for Xiao Hudujin (蕭胡睹堇, 1041–1091)",
                 author: "Yelü Si Jianu (耶律司家奴)",
                 date: dated(1091, raw: "the page: engraved in the 7th year of the Da'an era (1091)"),
                 place: "Khitan Museum, Lindong, Bairin Left Banner, Inner Mongolia — where the slab is held",
                 genre: "epitaph", base: "Wú Yīngzhé 2011 (the page: 'Transcription based on Wú Yīngzhé 2011')"),
        Work.new(title: "Epitaph for Yelü Dilie", work_title: "Epitaph for Yelü Dilie (耶律迪烈, 1026–1092)",
                 author: "Yelü Gu (耶律固)",
                 date: dated(1092, raw: "the page: engraved in the 8th year of the Da'an era (1092)"),
                 place: "Liao and Jin City Wall Museum, Beijing — where the stones are held",
                 genre: "epitaph",
                 base: "Daniel Kane, The Kitan Language and Script (Leiden 2009), pp. 191–211, with some " \
                       "corrections from the inscription (the page's own statement)"),
        Work.new(title: "Epitaph for Empress Xuanyi", work_title: "Epitaph (哀冊) for Empress Xuanyi of Liao (1026–1092)",
                 author: "Yelü Gu (耶律固)",
                 date: dated(1101, raw: "the page: engraved in the 1st year of the Qiantong era (1101)"),
                 place: "Liaoning Provincial Museum, Shenyang — where the stones are held",
                 genre: "epitaph",
                 base: "Daniel Kane, The Kitan Language and Script (Leiden 2009), pp. 214–223, corrected " \
                       "against the rubbing, glyph forms partly normalized (the page's own statement)"),
        Work.new(title: "Epitaph for Grand Preceptor Shilu", work_title: "Epitaph for Grand Preceptor Shilu (室魯太師)",
                 author: "anonymous",
                 date: dated(1100, raw: "the page: dated the 6th year of the Shouchang era (1100)"),
                 place: "Jarud Banner, Inner Mongolia — the tomb it was unearthed from in 2000",
                 genre: "epitaph", base: UNSTATED),
        Work.new(title: "Kaesong mirror inscription", work_title: "The Kaesŏng mirror inscription",
                 author: "anonymous",
                 date: dated(916, 1125, raw: "the page: a Liao dynasty (916–1125) bronze mirror, undated"),
                 place: "Kaesŏng (North Korea) — where the mirror was found",
                 genre: "mirror inscription", base: UNSTATED),
        Work.new(title: "Khitan inscription A on the White Pagoda at Hohhot",
                 work_title: "Khitan ink inscription A in the White Pagoda (萬部華嚴經塔), Hohhot",
                 author: "anonymous",
                 date: dated(1115, 1234, raw: "the page: a Jin dynasty inscription, undated"),
                 place: "the White Pagoda (萬部華嚴經塔), Hohhot, Inner Mongolia — written on its inner wall",
                 genre: "wall inscription", base: UNSTATED),
        Work.new(title: "Khitan inscription B on the White Pagoda at Hohhot",
                 work_title: "Khitan ink inscription B in the White Pagoda (萬部華嚴經塔), Hohhot",
                 author: "anonymous",
                 date: dated(1173, raw: "the page: dated the 23rd day of the 6th month of the 13th year of " \
                                        "the Dading era (1173) at the start of the first column"),
                 place: "the White Pagoda (萬部華嚴經塔), Hohhot, Inner Mongolia — written on its inner wall",
                 genre: "wall inscription", base: UNSTATED),
        Work.new(title: "大金皇弟都統經略郎君行記",
                 work_title: "大金皇弟都統經略郎君行記 (the Langjun inscription), Khitan with its Chinese text",
                 author: "anonymous (the Chinese text names 黃應期 and 王圭 as the party's officials)",
                 date: dated(1134, raw: "the Chinese text: 天會十二年歲次甲寅仲冬十有四日 (1134)"),
                 place: "the Qianling Mausoleum (唐乾陵), Shaanxi — the stele the inscription is cut on, " \
                        "named by its Chinese text",
                 genre: "stele record", base: UNSTATED)
      ].freeze

      WORK_BY_TITLE = WORKS.to_h { |work| [work.title, work] }.freeze

      RULE_NOTES = SlavicWikisourceHtml::RULE_NOTES.merge(
        excluded: "censused exclusion(s)"
      ).freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "zkt-wikisource",
        name: "Multilingual Wikisource — the Khitan small-script inscriptions (four Liao epitaphs, the " \
              "Kaesŏng mirror, the White Pagoda inscriptions, the Langjun stele)",
        license: "Inscriptions public domain (1091–1173); the transcription layer: \"Text is available " \
                 "under the Creative Commons Attribution-ShareAlike License; additional terms may apply.\" " \
                 "(wikisource.org footer, verbatim, read 2026-12-26) → attribution, credit the Wikisource " \
                 "contributors",
        license_class: "attribution",
        upstream_url: "https://wikisource.org/wiki/Category:Khitan_small_script",
        parser_family: "khitan-wikisource",
        credit: "Multilingual Wikisource (wikisource.org) contributors, CC BY-SA"
      )

      def self.manifest = MANIFEST

      # The census gate: a page in no census row is unrecognized.
      def wikitext_class(title, wikitext)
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
          urn: document_ref.id, language: LANGUAGE, title: Nabu::Normalize.nfc(envelope.fetch("title")),
          canonical_path: document_ref.path, metadata: metadata_for(envelope, work)
        )
        passages_for(envelope).each_with_index do |line, index|
          document << Nabu::Passage.new(
            urn: "#{document_ref.id}:#{index + 1}", language: line.language, text: line.text,
            sequence: index + 1, annotations: { "column" => line.column, "label" => line.label }.compact
          )
        end
        document
      end

      def page_class(envelope)
        wikitext_class(envelope.fetch("title"), envelope.fetch("wikitext")) ||
          (passages_for(envelope).empty? ? :empty : :text)
      end

      private

      # The pages are wikitext-only (nothing transcluded): no rendering.
      def render!(_workdir, _envelopes, _pins, _progress) = nil

      def passages_for(envelope)
        @passages ||= {}
        @passages[envelope.fetch("pageid")] ||= parser.parse(envelope.fetch("wikitext"))
      end

      def parser
        @parser ||= KhitanWikisourceParser.new
      end

      def metadata_for(envelope, work)
        {
          "work_title" => work.work_title, "author" => work.author, "date" => work.date, "place" => work.place,
          "genre" => work.genre, "facets" => { "genre" => { "value" => work.genre } },
          "base_edition" => work.base, "notes" => notes_field(envelope.fetch("wikitext")),
          "script" => "Kits", "cone" => Array(envelope["cone"]), "pageid" => envelope["pageid"],
          "revid" => envelope["revid"],
          "url" => "https://wikisource.org/wiki/#{envelope.fetch('title').tr(' ', '_')}"
        }.compact.transform_values { |value| value.is_a?(String) ? Nabu::Normalize.nfc(value) : value }
      end

      # The header's notes, display-reduced (the page's own description of
      # the object, its date and its transcription).
      def notes_field(wikitext)
        value = header_field(wikitext, "notes")
        value = display_text(value) if value
        value.nil? || value.empty? ? nil : value
      end
    end
  end
end
