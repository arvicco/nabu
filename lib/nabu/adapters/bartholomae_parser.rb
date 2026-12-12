# frozen_string_literal: true

require "json"
require "nokogiri"

require_relative "../normalize"

module Nabu
  module Adapters
    # The aiw-json parser family: the Corpus Avesticum Berolinense's edition
    # of Bartholomae's Altiranisches Wörterbuch, served as ONE HTML page
    # whose <script id="aiw-data" type="application/json"> holds the whole
    # dictionary as a JSON array, one object per article. The page is
    # ~20 MB, but the data is one compact JSON array — it is sliced out of
    # the page by its script tag (string offsets, never an HTML DOM of the
    # page) and parsed once; each article's small HTML fragments are
    # flattened one at a time.
    #
    # == What one article yields (Nabu::DictionaryEntry)
    #
    # - entry_id: "<column>-<position>" — the second and third numbers of
    #   CAB's article id ("•1237-293-2=74": running number 1237, column 293,
    #   second article there). Column and position are the print's own
    #   coordinates, so an article inserted elsewhere renumbers nothing; the
    #   running number would. Unique over all 7,959 articles (census
    #   2026-12-13).
    # - key_raw: CAB's article id verbatim (its letter prefixes are CAB's
    #   editorial flags).
    # - language: peo when the article's language tag (`li`, Bartholomae's
    #   sigla: j Young Avestan, g Gathic, p Old Persian, combined as jg,
    #   jp …) names Old Persian only; ave otherwise — the Avestan articles,
    #   the mixed ones (Bartholomae files them under the Avestan form) and
    #   the handful with an empty or odd tag.
    # - headword: the edition's headword, NFC, with its footnote marks
    #   (^1^, ^+2^, ^xx2^ …) dropped; every other mark stays as printed
    #   (the emendation ⁺, the homograph ¹ ², the edition's ^n^ / ^¦^
    #   notations).
    # - headword_folded: the lookup key — the headword with the edition's
    #   marks removed (footnotes, ⁺ ˣ * ° ˘ ? ¦, homograph digits, the
    #   carets of ^n^-style notations) and the stem-final hyphen dropped
    #   (the house stem convention: ahura- is looked up as ahura), then
    #   Normalize.search_form in the entry language.
    # - gloss: Bartholomae's German meaning, its enclosing quotation marks
    #   trimmed; nil when the article states none (1,070 articles).
    # - body: the article flattened — headword line (lemma, grammar,
    #   meaning), the attestation paragraph, the sub-paragraphs and the
    #   notes, each on its own line; CAB's passage links ride bracketed as
    #   "[CAB Y16.5]" beside Bartholomae's own references, the print's page
    #   breaks as "[p. 294]"; then the citation line "AirWb. 293–294", the
    #   CAB glossary spellings, and — when CAB gives one — the English gloss
    #   on its own labelled line ("English (CAB draft translation): …"),
    #   never merged into the German.
    # - annotations: aiw_language (the `li` tag verbatim), aiw_pages (CAB's
    #   page field verbatim — the print's column numbers), citation, pos,
    #   cab_glossary, and the English layer as gloss_en with gloss_en_status
    #   ("draft") and gloss_en_source ("CAB-editorial") verbatim.
    # - citations: none. The references are to Geldner's numbering (Yt. 14.
    #   1) and CAB's stanza ids, neither of which is a urn:cts work the
    #   catalog resolves; both stay in the body text.
    class BartholomaeParser
      DATA_TAG = '<script id="aiw-data" type="application/json">'

      # CAB's article id: flags, running number, column, position, scan page.
      ARTICLE_ID = /\A[^•]*•(\d+)-(\d+)-(\d+)=(\d+)\z/

      # A footnote mark inside a headword: digits with the edition's + and
      # x flags (^1^, ^2+^, ^+1^, ^xx2^).
      FOOTNOTE = /\^[x+]*\d+[x+]*\^/

      # Marks that are the edition's apparatus, not letters of the word.
      KEY_MARKS = "¦⁺ˣ*°˘?+¹²³⁴⁵⁶⁷⁸⁹⁰"

      SUPERSCRIPT_DIGITS = "⁰¹²³⁴⁵⁶⁷⁸⁹"

      def initialize(avestan: "ave", old_persian: "peo")
        @avestan = avestan
        @old_persian = old_persian
      end

      # The article objects of a page's aiw-data script, in page order.
      def records(html, label:)
        start = html.index(DATA_TAG) or raise Nabu::ParseError, "#{label}: no aiw-data script in the page"
        start += DATA_TAG.length
        stop = html.index("</script>", start) or raise Nabu::ParseError, "#{label}: the aiw-data script is unclosed"
        data = JSON.parse(html[start...stop])
        raise Nabu::ParseError, "#{label}: aiw-data is not a JSON array" unless data.is_a?(Array)

        data
      rescue JSON::ParserError => e
        raise Nabu::ParseError, "#{label}: aiw-data is not valid JSON: #{e.message}"
      end

      def entries(html, label:)
        records(html, label: label).map { |record| entry(record, label: label) }
      end

      def entry(record, label:)
        id = record["id"].to_s
        match = ARTICLE_ID.match(id) or raise Nabu::ParseError, "#{label}: unrecognized article id #{id.inspect}"
        language = language_for(record["li"])
        headword = Normalize.nfc(record["headword"].to_s.gsub(FOOTNOTE, "").strip)
        Nabu::DictionaryEntry.new(
          entry_id: "#{match[2]}-#{match[3]}", key_raw: id, language: language,
          headword: headword, headword_folded: folded_key(headword, language),
          gloss: gloss(record["meaning"]), body: body(record),
          annotations: annotations(record)
        )
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "#{label}: article #{id.inspect}: #{e.message}"
      end

      # peo for an Old-Persian-only tag; ave for everything else.
      def language_for(tag)
        sigla = tag.to_s.scan(/[jgp]/).uniq
        sigla == ["p"] ? @old_persian : @avestan
      end

      def folded_key(headword, language)
        key = headword.gsub(FOOTNOTE, "").gsub(/\^([^\^]*)\^/, '\1').delete(KEY_MARKS)
        key = key.squeeze(" ").strip.sub(/-\z/, "")
        folded = Normalize.search_form(key, language: language)
        folded.strip.empty? ? Normalize.search_form(headword, language: language) : folded
      end

      private

      def gloss(meaning)
        text = Normalize.nfc(meaning.to_s.strip)
        text = text.delete_prefix("‘").delete_suffix("’").strip
        text.empty? ? nil : text
      end

      def body(record)
        head = [record["lemmaHtml"], record["posHtml"], record["meaningHtml"]].map { |html| flat(html) }
        lines = [head.reject(&:empty?).join(" ")]
        lines << flat(record["unspecHtml"])
        Array(record["parasHtml"]).each { |html| lines << flat(html) }
        Array(record["notesHtml"]).each { |html| lines << flat(html) }
        lines << "AirWb. #{pages(record)}"
        glossary = Array(record["cabGlossary"])
        lines << "CAB glossary: #{glossary.join(', ')}" unless glossary.empty?
        english = record["translation"].to_s.strip
        lines << "English (CAB #{record['translationStatus'] || 'draft'} translation): #{english}" unless english.empty?
        Normalize.nfc(lines.reject(&:empty?).join("\n"))
      end

      def annotations(record)
        notes = { "aiw_pages" => record["pages"].to_s, "citation" => "AirWb. #{pages(record)}" }
        notes["aiw_language"] = record["li"] unless record["li"].to_s.empty?
        pos = Normalize.nfc(record["pos"].to_s.strip)
        notes["pos"] = pos unless pos.empty?
        glossary = Array(record["cabGlossary"]).map { |form| Normalize.nfc(form) }
        notes["cab_glossary"] = glossary unless glossary.empty?
        english = record["translation"].to_s.strip
        unless english.empty?
          notes["gloss_en"] = Normalize.nfc(english)
          notes["gloss_en_status"] = record["translationStatus"].to_s
          notes["gloss_en_source"] = record["translationSource"].to_s
        end
        notes
      end

      # "293-294" → "293–294" (the citation's range dash).
      def pages(record) = record["pages"].to_s.tr("-", "–")

      # One HTML fragment as one line of text: CAB passage links bracketed,
      # page breaks bracketed, digit superscripts as superscript digits.
      def flat(html)
        return "" if html.to_s.strip.empty?

        fragment = Nokogiri::HTML::DocumentFragment.parse(html)
        fragment.css("span.cab-correspond").each do |span|
          replace_with_text(span, " [CAB #{span.css('a').map { |a| a.text.strip }.join(' ')}] ")
        end
        fragment.css("span.pagebreak").each { |span| replace_with_text(span, " [#{span.text.strip}] ") }
        fragment.css("sup").each do |sup|
          text = sup.text
          replace_with_text(sup, text.match?(/\A\d+\z/) ? text.tr("0-9", SUPERSCRIPT_DIGITS) : text)
        end
        fragment.text.gsub(/\s+/, " ").strip
      end

      def replace_with_text(node, text)
        node.replace(Nokogiri::XML::Text.new(text, node.document))
      end
    end
  end
end
