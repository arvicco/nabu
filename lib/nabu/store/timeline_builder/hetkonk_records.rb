# frozen_string_literal: true

require "cgi"

require_relative "../../normalize"

module Nabu
  module Store
    module TimelineBuilder
      # The Konkordanz der hethitischen Keilschrifttafeln read seam (Silvin
      # Košak, Hethitologie-Portal Mainz, hethiter.net/: hetkonk): the
      # catalogue of every Hittite tablet fragment as the hetkonk module
      # holds it — one query answer per CTH span under canonical/hetkonk/
      # (Adapters::Hetkonk#fetch) — read into one Record per fragment, and
      # the date band and findspot site the timeline's HetkonkDates lane
      # mints from it.
      #
      # == The answer (an HTML table, one <tr> per fragment)
      #
      # A lead fragment row (<td id='y1'>, upstream's "Tafel") carries the
      # inventory number, the publication (KBo 39.49), the CTH number
      # (530.123), the findspot cell ("Bk. A: gr. Gebäude, Raum 4" — the
      # excavation area in blue, then the find note) and the script date
      # ("jh."); each join member follows as its own row (<td id='x1'>, its
      # inventory in the second cell, "+Bo 4615" / "(+)Bo 8300") with its own
      # publication, findspot and script date. The answer closes with
      # upstream's own count, "(Oben 687 Tafeln, 792 Fragmente)": lead rows,
      # and lead + member rows — the fetch's completeness check. The count
      # is not an exact row count (2027-01-01: span I 2,116 / 2,929 rows
      # under "2114 Tafeln, 2926 Fragmente", span X 7,571 / 9,160 under
      # "7567 Tafeln, 9156 Fragmente"; span VIII exact), so the check allows
      # DRIFT either way and refuses anything shorter: an answer cut off in
      # transfer loses its closing count line or most of its rows.
      #
      # == The script date (upstream's Datierung field — a dating of the TABLET)
      #
      # The Konkordanz dates each fragment by its ductus: ah. (althethitisch,
      # Old Script), mh. (mittelhethitisch, Middle Script), jh.
      # (junghethitisch, New Script), sjh. (spätjunghethitisch, late New
      # Script), each possibly questioned ("mh.?", "ah.?/mh.?"). It gives no
      # absolute years, so the bands are the nabu-lects registry's
      # Hittitological grid (Luraghi and Inglese: Old ca. 1650–1500, Middle
      # ca. 1500–1350, New ca. 1350–1180 BCE). sjh. is a subclass of New
      # Script and takes the New band whole — the Konkordanz states no
      # narrower span, so none is guessed. A questioned class keeps its band;
      # the "?" rides date_raw. The Akkadian classes the form also offers
      # (aA, mA, mB, ass.-mit.) and "k.A." (keine Angabe) band nothing — a
      # script date is a claim about the copy, never the language stage of
      # the text, so no lect stage is derived from it.
      #
      # == The findspot (upstream's Fundort field)
      #
      # The excavation areas of the capital — Büyükkale (Bk., Bk. A …
      # Bk. N, Bkaya), the temples (T.I … T.XXX), Haus am Hang (HaH), the
      # upper and lower city — fold to the site upstream itself names
      # Ḫattuša; the Kuşaklı areas (A, C, Kuppe) to Kuşaklı; every other
      # site rides as the form spells it. "---" (findspot unknown) and "."
      # place nothing. The whole findspot cell rides date_raw verbatim.
      #
      # Placed with the corpus builders, not beside the adapter: its parse
      # and band rules shape document_axes rows only, so the builders digest
      # covers it (the itkc_catalog_records.rb precedent).
      module HetkonkRecords
        SLUG = "hetkonk"
        SPAN_NAME = "span-%02d.html"

        Record = Data.define(:inventory, :publication, :cth, :findspot, :script, :lead)
        Page = Data.define(:records, :tablets, :fragments)

        ROW = %r{<tr><td id='([xy])1'[^>]*>(.*?)</tr>}m
        CELL = %r{<td id='[xy][0-9r]?'[^>]*>(.*?)</td>}m
        COUNT = /\(Oben (\d+) Tafeln, (\d+) Fragmente\)/
        AREA = /\A([^:]*):/
        NO_VALUE = [".", "(publ.)", "(Foto)", ""].freeze
        # census: the capital's excavation areas as the query form's
        # findspot list names them (hetkonk_abfrageF.php, read 2027-01-01).
        HATTUSA_AREA = /\A(?:Bk\.|Bk\z|Bkaya|HaH|Oberstadt|T\.|Unterstadt|Ḫattuša|Büyükkale)/
        KUSAKLI_AREA = /\AKuşaklı\b/
        # census: every other findspot the query form's list names
        # (hetkonk_abfrageF.php, read 2027-01-01), matched as a prefix.
        SITES = ["Alaca", "Alalaḫ", "Alişar", "Amarna", "Assur", "Babylon", "Büklükale", "Çineköy",
                 "Çorum", "Dūr-Kurigalzu", "Emar", "Eskiyapar", "Hasancık", "İnandık", "Karabel",
                 "Karatepe", "Kargamis", "Kār-Tukulti-Ninurta", "Kayalıpınar", "Kültepe", "Kuşsaray",
                 "Maşat", "Ortaköy", "Oylum Höyük", "Oymaağaç", "Qadeš", "Qantir/Pi-Ramesse", "Qaṭna",
                 "Sivas", "Tall Huwera", "Tarsus", "Tell Afis", "Tell Kazel", "Terqa", "Tikunani",
                 "Ugarit", "Uşaklı/Kuşaklı", "Yalburt", "Yassıhüyük"].freeze
        HATTUSA = "Ḫattuša"
        # census: upstream's count line off by at most 0.06% of the rows
        # (span X, 4 of 7,571 leads), 2027-01-01; a truncation is far larger.
        DRIFT = 0.01
        KUSAKLI = "Kuşaklı"
        OLD = [-1650, -1500].freeze
        MIDDLE = [-1500, -1350].freeze
        NEW = [-1350, -1180].freeze
        # census: the Hittite script classes of the form's Datierung list
        # (hetkonk_abfrageF.php, read 2027-01-01), on the registry's grid.
        SCRIPT_BANDS = {
          "ah." => OLD, "ah.?" => OLD, "ah.?/mh.?" => [OLD.first, MIDDLE.last],
          "mh." => MIDDLE, "mh.?" => MIDDLE, "jh." => NEW, "sjh." => NEW
        }.freeze

        module_function

        # Every record of one held answer, in page order, with upstream's
        # own counts. Raises Nabu::ParseError on a page with no count line.
        def parse_page(html)
          counts = html.match(COUNT)
          raise Nabu::ParseError, "hetkonk: no '(Oben n Tafeln, m Fragmente)' count line" unless counts

          lead = nil
          records = html.scan(ROW).map do |kind, rest|
            cells = "<td id='#{kind}1'>#{rest}".scan(CELL).flatten.map { |cell| text(cell) }
            record = row_record(kind, cells, lead)
            lead = record if kind == "y"
            record
          end
          Page.new(records: records, tablets: Integer(counts[1]), fragments: Integer(counts[2]))
        end

        # The page's rows agree with its own count line within DRIFT.
        def complete?(page)
          near?(page.records.count { |record| record.lead.nil? }, page.tablets) &&
            near?(page.records.size, page.fragments)
        end

        def near?(rows, stated) = (rows - stated).abs <= stated * DRIFT

        def page_paths(dir)
          return [] unless File.directory?(dir)

          Dir.glob(File.join(dir, "span-*.html"))
        end

        # {key => Record} over every held page (spans in name order, rows in
        # page order): a fragment is keyed by its publication and by its
        # inventory number; the first record that carries a date or a
        # findspot holds the key. {} when the module tree is absent.
        def index(dir)
          page_paths(dir).sort.each_with_object({}) do |path, index|
            parse_page(File.read(path, encoding: "UTF-8").scrub).records.each do |record|
              [record.publication, record.inventory].compact.each do |name|
                key = key(name)
                held = index[key]
                index[key] = record if held.nil? || (!informative?(held) && informative?(record))
              end
            end
          end
        end

        # The join key both sides share: NFC, lower case, a join's trailing
        # "+" dropped, "/" as "_" (TLHdig's file names write DBH 43/2.26 as
        # DBH 43_2.26), whitespace runs as "." (the tlhdig urn's manuscript
        # segment: "KUB 25.23+" → "kub.25.23").
        def key(name)
          Nabu::Normalize.nfc(name).strip.downcase.delete_suffix("+").strip.tr("/", "_").gsub(/\s+/, ".")
        end

        def informative?(record) = !band(record).nil? || !site(record).nil?

        # [not_before, not_after] or nil.
        def band(record) = SCRIPT_BANDS[record.script]

        # The findspot site, or nil.
        def site(record)
          area = record.findspot[AREA, 1] || record.findspot
          area = area.delete_suffix("*").strip
          return HATTUSA if area.match?(HATTUSA_AREA)
          return KUSAKLI if area.match?(KUSAKLI_AREA)

          SITES.find { |name| area.start_with?(name) }
        end

        def row_record(kind, cells, lead)
          if kind == "y"
            Record.new(inventory: value(cells[0]), publication: value(cells[3]), cth: value(cells[4]),
                       findspot: cells[5].to_s, script: cells[6].to_s, lead: nil)
          else
            Record.new(inventory: value(cells[1].to_s.sub(/\A\(?\+\)?/, "")), publication: value(cells[3]),
                       cth: lead&.cth, findspot: cells[5].to_s, script: cells[6].to_s, lead: lead&.inventory)
          end
        end

        def value(cell)
          cell = cell.to_s.strip
          NO_VALUE.include?(cell) ? nil : cell
        end

        def text(cell)
          plain = CGI.unescapeHTML(cell.gsub(/<[^>]*>/, "")).gsub(/[[:space:]]+/, " ").strip
          Nabu::Normalize.nfc(plain)
        end
      end
    end
  end
end
