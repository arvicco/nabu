# frozen_string_literal: true

require "nokogiri"

require_relative "../normalize"

module Nabu
  module Adapters
    # The `rhyddiaith-html` family: the HTML pages of Welsh Prose 1300–1425
    # (Rhyddiaith Gymraeg 1300–1425, Cardiff University, 2013;
    # www.rhyddiaithganoloesol.caerdydd.ac.uk/en/). Read 2026-12-25.
    #
    #   manuscripts.php   the census: the manuscripts grouped under Daniel
    #                     Huws's date bands ("c.1275–c.1325 (saec. xiii/xiv)"),
    #                     one link ms-home.php?ms=<id> per manuscript
    #   ms-home.php       one manuscript: its title, "contains N words in M
    #                     pages", and its texts — start page:line, title and
    #                     the site's genre in grey ("(Religious)")
    #   tei-header.php    the manuscript's TEI header rendered: transcriber,
    #                     editor, encoder, the msIdentifier list (settlement,
    #                     repository, idno, alternative idno)
    #   ms-page.php       one manuscript page: <h2> the page label ("5r", "15"),
    #                     per column a div.col, per line a div.line whose id is
    #                     p<page>c<col>l<line> (c0 = a page in one column); a
    #                     <span class="text" data-text="<title>">*</span> marks
    #                     where a text begins; the page select lists every page
    #                     of the manuscript in order
    #
    # The transcription is diplomatic (the TEI header: the manuscript's
    # orthography, punctuation and word division kept; "|" separates what
    # the manuscript writes as one word, "·" joins what it writes as two;
    # "+" the editorial hyphen at a line's end). Lines are kept as written:
    # the text is the line's characters as the page shows them (rubrics,
    # expansions, additions and deletions, fillers "~", paragraph marks
    # "[", Latin words), whitespace collapsed, NFC — without the two "*"
    # markers the page draws: the text-start marker (its title rides the
    # line's text_starts) and the sic marker (its data-corr, the editors'
    # suggested reading when they give one, rides the line's sic).
    class RhyddiaithParser
      Manuscript = Data.define(:id, :label, :band)
      Text = Data.define(:title, :genre, :page, :line)
      Home = Data.define(:title, :words, :pages, :texts)
      Line = Data.define(:page, :column, :number, :text, :starts, :sic)
      Page = Data.define(:label, :lines, :note, :page_list)

      MS_LINK = /ms-home\.php\?ms=([^"&]+)/
      LINE_ID = /\Ap(.+)c(\d+)l(\d+)\z/
      BAND_YEARS = /c\.(\d{4})\D+c\.(\d{4})/
      BAND_YEAR = /\Ac\.(\d{4})\b/

      # The census index → [Manuscript] in upstream order, each with the
      # Huws band it sits under.
      def self.manuscripts(html)
        band = nil
        rows = []
        Nokogiri::HTML(html).css("#content table tr").each do |tr|
          cells = tr.css("td")
          if cells.size == 1 && cells.first["colspan"]
            band = squish(cells.first.text)
          elsif (link = tr.at_css("a[href*='ms-home.php']"))
            id = link["href"][MS_LINK, 1]
            rows << Manuscript.new(id: id, label: squish(link.text), band: band) if id
          end
        end
        rows.uniq(&:id)
      end

      # "c.1275–c.1325 (saec. xiii/xiv)" → [1275, 1325]; the one band
      # written as a single year, "c.1350 (saec. xivmed)", is Huws's
      # mid-century and reads as the quarter-centuries either side,
      # [1325, 1375] (declared: the other bands span fifty years); else nil.
      def self.band_years(band)
        if (match = band.to_s.match(BAND_YEARS))
          [Integer(match[1], 10), Integer(match[2], 10)]
        elsif (single = band.to_s.match(BAND_YEAR))
          year = Integer(single[1], 10)
          [year - 25, year + 25]
        end
      end

      # The ms-home page → Home.
      def self.home(html)
        doc = Nokogiri::HTML(html)
        title = squish(doc.at_css("#content h1")&.text)
        body = squish(doc.at_css("#content")&.text)
        counts = body.match(/contains ([\d,]+) words in ([\d,]+) pages/)
        texts = doc.css("#content table tr").filter_map do |tr|
          link = tr.at_css("a[href*='ms-page.php']")
          next unless link

          ref = squish(link.text).match(/\Ap\s*(\S+)\s*:\s*(\d+)\z/)
          cell = tr.css("td").last
          genre = cell.at_css("span.grey")&.text.to_s[/\((.*)\)/, 1]
          name = squish(cell.children.reject { |node| node.element? && node["class"] == "grey" }.map(&:text).join)
          Text.new(title: name, genre: genre && squish(genre), page: ref && ref[1],
                   line: ref && Integer(ref[2], 10))
        end
        Home.new(title: title.empty? ? nil : title,
                 words: counts && Integer(counts[1].delete(","), 10),
                 pages: counts && Integer(counts[2].delete(","), 10), texts: texts)
      end

      # The rendered TEI header → { transcribed_by, edited_by, encoded_by,
      # settlement, repository, idno, alt_idno } (what it states).
      def self.tei_header(html)
        doc = Nokogiri::HTML(html)
        out = {}
        doc.css("#content p").each do |para|
          text = squish(para.text)
          { "transcribed_by" => "Transcribed by", "edited_by" => "Edited by",
            "encoded_by" => "Encoded by" }.each do |key, lead|
            out[key] ||= squish(text.delete_prefix(lead)) if text.start_with?(lead)
          end
        end
        ids = doc.at_css("#content ul")&.css("li")&.map { |li| squish(li.text).sub(/\A:\s*/, "") } || []
        out.merge!(%w[settlement repository idno alt_idno].zip(ids).to_h.reject { |_, value| value.to_s.empty? })
        out
      end

      # Whether +html+ is a transcription page: the manuscript block with
      # its page label. A page may carry no line — a page the corpus does
      # not transcribe (a later hand, a blank) is a block with a pagenote
      # and empty columns, and is a page all the same.
      def self.reading_page?(html)
        html.include?('class="manuscript"') && html.match?(%r{<div class="manuscript">\s*<h2>[^<]+</h2>})
      end

      # The ms-page → Page (label, lines in column/line order, the
      # pagenote — "later" on an untranscribed later-hand page — and the
      # manuscript's page list from the select).
      def self.page(html)
        doc = Nokogiri::HTML(html)
        manuscript = doc.at_css("div.manuscript")
        label = squish(manuscript&.at_css("h2")&.text)
        lines = manuscript ? manuscript.css("div.line").filter_map { |div| line(div) } : []
        note = manuscript&.at_css("div.pagenote")&.[]("data-pagenote")
        page_list = doc.css("select#page option").map { |option| squish(option.text) }
        Page.new(label: label, lines: lines, note: note, page_list: page_list)
      end

      def self.line(div)
        match = div["id"].to_s.match(LINE_ID)
        return nil unless match

        starts = div.css("span.text").filter_map { |span| span["data-text"] && squish(span["data-text"]) }
        sic = div.css("span.sic").filter_map { |span| span["data-corr"].to_s.empty? ? nil : squish(span["data-corr"]) }
        copy = div.dup
        copy.css("span.text, span.sic").each(&:remove)
        text = Nabu::Normalize.nfc(squish(copy.text))
        Line.new(page: match[1], column: Integer(match[2], 10), number: Integer(match[3], 10),
                 text: text, starts: starts, sic: sic.map { |corr| Nabu::Normalize.nfc(corr) })
      end

      def self.squish(value) = value.to_s.gsub(/[[:space:]]+/, " ").strip
    end
  end
end
