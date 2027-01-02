# frozen_string_literal: true

require "cgi"

require_relative "../normalize"

module Nabu
  module Adapters
    # Parser family dipnorv-html: the pages of the Dokumentasjonsprosjektet's
    # Diplomatarium Norvegicum database (dokpro.uio.no, University of Oslo).
    # Two page kinds, both read off the raw HTML (the pages nest <p> inside
    # table cells unclosed, so a DOM reading would re-nest them):
    #
    # * a volume listing (diplom_soek.cgi?BIND=<n>, the quick list) — "Det er
    #   funnet N brev." and one row per letter: volume, number, date, place
    #   and the letter link (diplom_vise_tekst.cgi?b=<id>);
    # * a letter page (diplom_vise_tekst.cgi?b=<id>) — one table whose first
    #   row opens with the printed volume and page ("b.3 s.509") and carries
    #   the labelled fields Sammendrag (the editors' regest), Kilde (the
    #   witness and its custody), Nummer, Dato, Sted and Brevtekst (the
    #   letter's text as printed); every further row opens with the next
    #   printed page ("b.3 s.510") and continues the text. Tillegg (the
    #   dorse notes and seal description) and the editors' footnotes follow
    #   the text in the last row. A page for an id with no letter is the bare
    #   page head and nothing else (451 bytes, HTTP 200).
    #
    # Line breaks are the printed edition's (its line-end hyphens included):
    # the text keeps them, the search form joins them (the adapter's
    # ::search_source). Editorial marks in the text — [ ] supplied letters,
    # <i> for expansions and rubrics — are kept as text; the footnote
    # reference digits the page links to its footnotes are dropped from the
    # text (the footnotes ride apart).
    module DiplomatariumNorvegicumParser
      Listing = Data.define(:volume, :count, :rows)
      ListingRow = Data.define(:id, :volume, :number, :date, :place)
      Page = Data.define(:page, :lines)
      Letter = Data.define(:volume, :page, :number, :date, :place, :regest, :source_note, :addendum,
                           :footnotes, :pages)

      COUNT = /Det er funnet (\d+) brev/
      # A list row: volume, number, (a spacer), date, place, then the link.
      LISTING_ROW = %r{<tr\ valign="top"><td>(\d+)</td><td>(.*?)</td><td>.*?</td><td>(.*?)</td><td>(.*?)</td>
                       \s*<td>.*?diplom_vise_tekst\.cgi\?b=(\d+)&}mix
      TEXT_LABEL = "<b>Brevtekst (fra den trykte utgaven):</b>"
      # A table row's opening page cell ("b.3&nbsp;s.509" / "b.3 s.510").
      ROW_HEAD = %r{<tr\ valign="top"><td><font\ size="-1">b\.\s*(\d+)(?:&nbsp;|\s)+s\.\s*(\d+)</font>
                    (?:&nbsp;)?</td><td>}ix
      MARK = "\u0001"
      MARKED = /\u0001(\d+):(\d+)\u0001/
      FOOTNOTE_MARK = %r{<a name="fmark[^"]*"></a>\s*<a href="#fnote[^"]*"><sup><b>\d+</b></sup></a>}mi
      FOOTNOTE = %r{<a\ name="fnote[^"]*"><sup><b>(\d+)</b></sup>(.*?)</a>
                    \s*<a\ href="\#fmark[^"]*"><sup>tilbake</sup></a>}mix
      ADDENDUM = "<p><b>Tillegg:</b>"
      FOOTNOTES_START = /<p><a name="fnote/i

      # census: 60 pages, 2027-01-01, sampled letters of all 23 volumes —
      # function words that mark each language family the edition prints:
      # each list holds only words frequent in its language and rare as a
      # word in the others' (no "ok", "i", "in", "ad", "den", "mit", "vor",
      # "wy" — the Norse, Latin, Low German and High German spellings share
      # them).
      LANGUAGE_MARKERS = {
        "lat" => %w[et quod nos est cum per sunt presentes presencium presentium salutem anno domini nostri
                    vel ac pro dei eius ipsius predicti dicti dictus uniuersis vniuersis universis omnibus
                    episcopus ecclesie quam sub hoc quibus nobis datum],
        "gml" => %w[vnde unde dat hebben hebbe van vnser desse dessen myt scholen sint heren ghegeuen
                    vorscreuen vorbenomeden des deme],
        "gmh" => %w[wir vnns vns unns vnd und euch ewer gnaden zu zuuor von welchen haben sollen nicht],
        "nordic" => %w[oc och at medh mæd með som sem thet þat thæt þæt þetta thetta firir fore vm um ollum allum
                       ollom allom monnum mannom monnom mannum bref breff brefue sendir sender sændir kunnikt
                       kunnigt war vaar hafuer hafwer epter eptir æpter effter ther þer ieg jeg iak jak wij vii
                       thenne tesse thesse oss os theim þeim them thøm hans hennar huilket hwilket og jag mig
                       thed eder jder ether etther tha],
        "en" => %w[and that shall haue have which this with]
      }.transform_values(&:to_set).freeze
      # const: the fewest marker words a text must carry before a family is
      # claimed for it; below it the letter stays undetermined (und).
      LANGUAGE_FLOOR = 3

      # const: the year window a date line's numbers are read in — the
      # edition's letters run 991–1590, with a few later copies and
      # transumpts to 1727 (census of the 19,113 listing dates,
      # 2027-01-01); day numbers (1–31) and regnal years fall outside it.
      YEARS = (900..1750)
      # "[14. h.å.?]", "[Slutten av 15. h.å.]": a century named in words
      # (the later volumes' "hundreåret"), read as the whole century.
      CENTURY = /(\d{2})\.?\s*h\.\s*å/
      # "13[64-80]", "14[40-50]": two years sharing their first digits.
      SHARED_RANGE = /(?<!\d)(\d{2})\[(\d{2})\s*-\s*(\d{2})\??\]/
      # "148..", "153*", "142*.": a year known to its decade.
      DECADE = /(?<!\d)(\d{3})(?:\*|\.\.)/
      # "(15)49": the century digits the editors supplied in parentheses.
      SUPPLIED_CENTURY = /\((\d{2})\)(\d{2})(?!\d)/
      # Place lines that name no place ("uden Sted.", "[uten sted]").
      NO_PLACE = /\A\[?\s*u[dt]en\s+sted\.?\s*\]?\.?\z/i

      module_function

      # A date line → [not_before, not_after] years, or nil when it names
      # no year. Editorial brackets and query marks around digits are the
      # editors' supplied or uncertain figures and are read as figures
      # ("[14]94" → 1494, "150[2?]" → 1502); every year the line names
      # widens the envelope ("mell. Aug. 1310 og Aug. 1311" → 1310–1311,
      # "11 Marts 1486 [1491?]" → 1486–1491); "før"/"efter" keep the one
      # year they name.
      def year_envelope(line)
        years = []
        text = line.to_s.gsub(SUPPLIED_CENTURY) { "#{Regexp.last_match(1)}#{Regexp.last_match(2)}" }
        text = text.gsub(SHARED_RANGE) do
          prefix = Regexp.last_match(1)
          years.push("#{prefix}#{Regexp.last_match(2)}".to_i, "#{prefix}#{Regexp.last_match(3)}".to_i)
          " "
        end
        text = text.gsub(CENTURY) do
          century = Regexp.last_match(1).to_i
          years.push(((century - 1) * 100) + 1, century * 100)
          " "
        end
        text = text.delete("[]?").gsub(DECADE) do
          decade = Regexp.last_match(1).to_i * 10
          years.push(decade, decade + 9)
          " "
        end
        text.scan(/(?<!\d)(\d{3,4})(?!\d)/).each { |(digits)| years << digits.to_i if YEARS.cover?(digits.to_i) }
        years.empty? ? nil : years.minmax
      end

      # A place line → [place, inferred?]: the trailing full stop off, a
      # place the editors bracketed (supplied, not in the letter) unwrapped
      # and flagged; nil for an empty line or one that names no place.
      def place(line)
        text = line.to_s.strip
        return nil if text.empty? || text.match?(NO_PLACE)

        inferred = text.start_with?("[") && text.match?(/\]\.?\z/)
        text = text.delete_prefix("[").sub(/\]\.?\z/, "") if inferred
        text = text.sub(/\.\z/, "").strip
        text.empty? ? nil : [text, inferred]
      end

      # The letter text's language family by its function words:
      # "lat", "gml" (Middle Low German), "gmh" (Early New High German, the
      # German chancery letters), "en", "nordic" (the Old Norwegian, Middle
      # Norwegian, Danish and Swedish letters — not told apart here), or
      # "und" when no family reaches LANGUAGE_FLOOR. Ties go to the family
      # listed first.
      def language_family(text)
        words = text.downcase.scan(/[[:alpha:]]+/)
        scores = LANGUAGE_MARKERS.transform_values { |markers| words.count { |word| markers.include?(word) } }
        family, score = scores.max_by { |_family, count| count }
        score >= LANGUAGE_FLOOR ? family : "und"
      end

      # Whether a body is a letter page (the letter-text label present).
      def letter?(html) = html.include?(TEXT_LABEL)

      # A volume listing: its count line and its letter rows, in list order.
      def listing(html)
        count = html[COUNT, 1]&.to_i
        rows = html.scan(LISTING_ROW).map do |volume, number, date, place, id|
          ListingRow.new(id: id, volume: volume.to_i, number: clean(number), date: clean(date), place: clean(place))
        end
        volume = rows.first&.volume
        Listing.new(volume: volume, count: count, rows: rows)
      end

      # A letter page → Letter, or nil when the page carries no letter. The
      # table is read as one stream: each row's page cell becomes a page
      # mark, so a field or the text may run across printed pages (the
      # head of XVI 185 starts on an empty page 197, the number and date of
      # XXIII 499 stand on the page after its regest).
      def letter(html)
        return nil unless letter?(html)

        table = html[%r{<table cellpadding=0>(.*)</table>}mi, 1] or return nil
        stream = table.gsub(ROW_HEAD) { "#{MARK}#{Regexp.last_match(1)}:#{Regexp.last_match(2)}#{MARK}" }
        head, text = stream.split(TEXT_LABEL, 2)
        marks = head.scan(MARKED).map { |volume, page| [volume.to_i, page.to_i] }
        raise ArgumentError, "no printed page before the letter text" if marks.empty?

        head = head.gsub(MARKED, " ")
        text, addendum, footnotes = split_tail(text.to_s)
        Letter.new(volume: marks.first[0], page: marks.first[1], number: field(head, "Nummer", "<p>"),
                   date: field(head, "Dato", "<b>Sted:</b>"), place: field(head, "Sted", "<p>", last: true),
                   regest: field(head, "Sammendrag", "</p>"), source_note: field(head, "Kilde", "<p><b>Nummer:"),
                   addendum: addendum, footnotes: footnotes, pages: pages(text, marks.last[1]))
      end

      # The text stream cut at its page marks → Pages (empty ones dropped).
      def pages(text, first_page)
        parts = text.split(MARKED)
        pages = [Page.new(page: first_page, lines: lines(parts.shift.to_s))]
        parts.each_slice(3) { |_volume, page, cell| pages << Page.new(page: page.to_i, lines: lines(cell.to_s)) }
        pages.reject { |page| page.lines.empty? }
      end

      # The text with the addendum and the footnotes cut off its end.
      def split_tail(text)
        footnotes = text.scan(FOOTNOTE).map { |number, note| { "n" => number.to_i, "text" => clean(note) } }
        cut = [text.index(ADDENDUM), text.index(FOOTNOTES_START)].compact.min
        return [text, nil, footnotes] unless cut

        rest = text[cut..]
        addendum = (clean(rest.split(FOOTNOTES_START, 2).first.delete_prefix(ADDENDUM)) if rest.start_with?(ADDENDUM))
        [text[0...cut], addendum.to_s.empty? ? nil : addendum, footnotes]
      end

      # A labelled field of the head: the text after "<b>Label:</b>" up to
      # +stop+ (the first, or with +last+ the one before the letter text).
      def field(head, label, stop, last: false)
        start = head.index("<b>#{label}:</b>") or return nil
        rest = head[(start + label.length + 8)..]
        stop_at = last ? rest.length : rest.index(stop)
        value = clean(rest[0...stop_at].to_s.sub(FOOTNOTE_MARK, ""))
        value.empty? ? nil : value
      end

      def lines(cell)
        cell.gsub(FOOTNOTE_MARK, "").split(%r{<br\s*/?>}i).map { |line| clean(line) }.reject(&:empty?)
      end

      # Markup off, entities decoded, whitespace runs one space, NFC.
      def clean(fragment)
        text = fragment.to_s.gsub(/<[^>]*>/, "").gsub(/&nbsp;/i, " ")
        Nabu::Normalize.nfc(CGI.unescapeHTML(text).gsub(/[[:space:]]+/, " ").strip)
      end
    end
  end
end
