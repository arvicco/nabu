# frozen_string_literal: true

require_relative "slavic_wikisource_html"
require_relative "omoro_wikitext_parser"

module Nabu
  module Adapters
    # omoro-soshi — the Omoro Sōshi (おもろさうし), the royal anthology of
    # the Ryukyu Kingdom's sacred songs (omoro), all 22 books as keyed on
    # Multilingual Wikisource (wikisource.org/wiki/おもろさうし). The
    # library's first Ryukyuan text.
    #
    # The wikisource-html family (SlavicWikisourceHtml) does the fetch —
    # the prefix walk, batched revisions, all-or-nothing on canonical —
    # and the discovery; this class is the census and the parse. The pages
    # are hand-keyed wikitext (nothing transcluded), so the family's
    # rendering stage is skipped and the parse reads the wikitext
    # (OmoroWikitextParser).
    #
    # == The census (2026-12-26, read first-hand on the API)
    #
    # The prefix おもろさうし holds 23 main-namespace pages: the index page
    # (the contents list of the 22 books with their dates, and links to
    # the University of the Ryukyus scans of the Nakayoshi copy, 仲吉本)
    # and the 22 book pages 第一 … 第廿二. ADMITTED: the 22 book pages
    # (BOOKS). SKIPPED BY RULE: the index page (:excluded, a contents list
    # with no text of its own). A page under the prefix in neither table
    # is UNRECOGNIZED (loud).
    #
    # Reconciliation: the anthology's songs are numbered 1–1554; the pages
    # carry 1,553 numbered songs (number 818 is absent — book 13 runs from
    # 13-817 (73) to 13-819 (74)) plus one unnumbered song of book 17
    # headed 番外 ("outside the count"): 1,554 songs.
    #
    # == Passages
    #
    # One passage per song, its text the manuscript's kana spelling (the
    # second paragraph the page gives each song); the page's kanji-kana
    # reading of it (the first paragraph — an unattributed modern reading
    # aid) rides annotation "reading". Five songs carry one paragraph only
    # as keyed (12-700, 13-762, 13-766 — both layers run together on one
    # line —, 13-849, 13-927); that paragraph is the text and no reading
    # rides. Per song: "number" (1–1554), "book",
    # "in_book", "citation" (book-number, as the page writes it),
    # "melody" (the 節 heading), "section" (the occasion heading in force),
    # "gestures" (book 9's dance notation), "notes" (the dated notes of
    # when a song was given). Each book's title line is a passage of kind
    # "title", the manuscript's headings (occasions, sub-book titles,
    # tallies 点数) are passages of kind "heading", and book 22's closing
    # colophon of the 1710 recopying with its list of officials are
    # passages of kind "colophon" (language jpn: the court's written
    # Japanese).
    #
    # == License
    #
    # The text is public domain (compiled 1531–1623; the surviving copy of
    # 1710). The transcription layer is the site's: "Text is available
    # under the Creative Commons Attribution-ShareAlike License; additional
    # terms may apply." (wikisource.org footer, verbatim) → attribution,
    # credit the Wikisource contributors.
    class OmoroSoshi < SlavicWikisourceHtml
      API_URL = "https://wikisource.org/w/api.php"
      STATE_FILE = ".omoro-soshi-fetch.json"
      URN_PREFIX = "urn:nabu:omoro-soshi:"
      LANGUAGE = "ryu"
      INDEX_TITLE = "おもろさうし"
      CONE = { categories: {}, prefixes: [INDEX_TITLE], titles: [] }.freeze

      def self.dated(first, last = first, raw:)
        { "not_before" => first, "not_after" => last, "class" => "composition", "raw" => raw }
      end

      TENKEI = dated(1623, raw: "the index page: 天啓三年癸亥三月七日 (1623), the book's compilation")
      UNDATED = dated(1531, 1623, raw: "the index page names no date for this book; the anthology's " \
                                       "books were compiled 1531 (book 1), 1613 (book 2) and 1623")

      # The 22 books by page title → the book number and its compilation
      # date as the index page states it.
      BOOKS = {
        "第一" => [1, dated(1531, raw: "the index page: 嘉靖十年 (1531), the book's compilation")],
        "第二" => [2, dated(1613, raw: "the index page: 万暦四十一年五月廿八日 (1613), the book's compilation")],
        "第三" => [3, TENKEI], "第四" => [4, TENKEI], "第五" => [5, TENKEI], "第六" => [6, TENKEI],
        "第七" => [7, TENKEI], "第八" => [8, TENKEI], "第九" => [9, TENKEI], "第十" => [10, TENKEI],
        "第十一" => [11, TENKEI], "第十二" => [12, TENKEI], "第十三" => [13, TENKEI], "第十四" => [14, TENKEI],
        "第十五" => [15, TENKEI], "第十六" => [16, TENKEI], "第十七" => [17, UNDATED], "第十八" => [18, TENKEI],
        "第十九" => [19, TENKEI], "第二十" => [20, TENKEI], "第廿一" => [21, TENKEI], "第廿二" => [22, UNDATED]
      }.transform_keys { |book| "#{INDEX_TITLE}/#{book}" }.freeze

      EXCLUDED_TITLES = {
        INDEX_TITLE => "the index page — the 22 books' contents list and the scan links, no text of its own"
      }.freeze

      RULE_NOTES = SlavicWikisourceHtml::RULE_NOTES.merge(
        excluded: "censused exclusion(s) — the index page"
      ).freeze

      PLACE = "Shuri, the royal court of the Ryukyu Kingdom — the books' titles name 首里王府"
      BASE = "unstated — the page names no edition; the index links the Nakayoshi copy (仲吉本) scans " \
             "of the University of the Ryukyus library; the kanji-kana reading paragraphs are unattributed"

      MANIFEST = Nabu::SourceManifest.new(
        id: "omoro-soshi",
        name: "Multilingual Wikisource — おもろさうし (the Omoro Sōshi, the Ryukyu Kingdom's anthology of " \
              "sacred songs, all 22 books)",
        license: "Text public domain (compiled 1531–1623, the copy of 1710); the transcription layer: \"Text " \
                 "is available under the Creative Commons Attribution-ShareAlike License; additional terms " \
                 "may apply.\" (wikisource.org footer, verbatim, read 2026-12-26) → attribution, credit the " \
                 "Wikisource contributors",
        license_class: "attribution",
        upstream_url: "https://wikisource.org/wiki/%E3%81%8A%E3%82%82%E3%82%8D%E3%81%95%E3%81%86%E3%81%97",
        parser_family: "omoro-wikitext",
        credit: "Multilingual Wikisource (wikisource.org) contributors, CC BY-SA"
      )

      def self.manifest = MANIFEST

      # The census gate: the index skips by rule, a page in neither table
      # is unrecognized.
      def wikitext_class(title, wikitext)
        return :excluded if EXCLUDED_TITLES.key?(title)
        return :uncensused unless BOOKS.key?(title)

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

        book, date = BOOKS.fetch(envelope.fetch("title"))
        lines = passages_for(envelope)
        document = Nabu::Document.new(
          urn: document_ref.id, language: LANGUAGE, title: Nabu::Normalize.nfc(envelope.fetch("title")),
          canonical_path: document_ref.path, metadata: metadata_for(envelope, book, date, lines)
        )
        lines.each_with_index do |line, index|
          document << Nabu::Passage.new(
            urn: "#{document_ref.id}:#{index + 1}", language: line.kind == :colophon ? "jpn" : LANGUAGE,
            text: line.text, sequence: index + 1, annotations: annotations_for(line, book)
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
        @parser ||= OmoroWikitextParser.new
      end

      def annotations_for(line, book)
        return { "kind" => line.kind.to_s } unless line.kind == :song

        {
          "number" => line.number&.to_s, "book" => book.to_s, "in_book" => line.in_book&.to_s,
          "citation" => line.number ? "#{book}-#{line.number}" : "#{book}-番外",
          "reading" => line.reading, "melody" => line.melody, "section" => line.section,
          "gestures" => line.gestures.empty? ? nil : line.gestures.join(" / "),
          "notes" => line.notes.empty? ? nil : line.notes.join(" / ")
        }.compact
      end

      def metadata_for(envelope, book, date, lines)
        {
          "work" => "omoro-soshi", "work_title" => "おもろさうし (Omoro Sōshi)", "book" => book,
          "book_title" => lines.find { |line| line.kind == :title }&.text, "author" => "anonymous",
          "date" => date, "place" => PLACE, "genre" => "omoro",
          "facets" => { "genre" => { "value" => "omoro" } }, "base_edition" => BASE,
          "songs" => lines.count { |line| line.kind == :song },
          "cone" => Array(envelope["cone"]), "pageid" => envelope["pageid"], "revid" => envelope["revid"],
          "url" => "https://wikisource.org/wiki/#{envelope.fetch('title')}"
        }.compact.transform_values { |value| value.is_a?(String) ? Nabu::Normalize.nfc(value) : value }
      end
    end
  end
end
