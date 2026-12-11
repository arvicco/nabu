# frozen_string_literal: true

require "nokogiri"

require_relative "../normalize"

module Nabu
  module Adapters
    # The belgu-html reading: one find page of the Belgü catalogue's
    # offline site (en/f/<find>/index.html) → the page's header fields,
    # its editions, its source records and its reader lines, edition by
    # edition. Pure: bytes in, values out; the adapter owns urns,
    # passages and metadata.
    #
    # == The page, as the site's build writes it (build/build.py)
    #
    #   header.rhead     h1 (the name; a span title "Name translated by
    #                    machine …" marks a machine English name), p.alts
    #                    (the other names, " · "-joined), dl.ids (dt/dd:
    #                    Region, Date, Place, Material, Held, Lines,
    #                    Status, Coord, Sources, Siglum, Register, Script,
    #                    Object, Country, and the Gorno-Altai / Uppsala /
    #                    British Library cross-reference links). A dd whose
    #                    value is machine English carries the original in
    #                    its span title ("<original> — Machine translation
    #                    from the Turkish · <date>"); the original is taken.
    #   section#text     ol.reader: li.ln-head (a face or section heading,
    #                    applies to the rows after it), li.ln (one aligned
    #                    row; id "l<n>", a.ln-no the line number shown,
    #                    data-rid the edition records of the row). Inside a
    #                    row, per edition (data-ed, page-local: b bitig.kz,
    #                    t1… the Turkic Academy catalogue, u1 Uppsala, v1
    #                    VATEC; data-sig the edition's siglum):
    #                      div.rx > p.rune      the runic line, Unicode Old
    #                                           Turkic (U+10C00 block)
    #                      div.rx > p.ap        the same signs "as printed"
    #                                           (CSS-drawn glyphs) — dropped
    #                      p.ln-tc              the transcription
    #                      p.tx                 translations — dropped
    #                    "fb" on an item only marks it as shown in place of
    #                    the default edition's missing line; it is the
    #                    edition's own text all the same.
    #                    details.edkey: one dt/dd per edition siglum — the
    #                    label and the full edition credit.
    #   section#sources  table.stab--src: one row per source record
    #                    (badge, item, record id, raw file, URL).
    #
    # == The runic line
    #
    # p.rune holds Unicode letters (bare, or one <b> per sign with a
    # per-sign class), span.sep word dividers (":"), and two kinds of
    # sign without a Unicode letter: i.gx (no glyph at all; its title
    # names the font key) and i.ph (drawn as printed; aria-label its
    # value). Both become ⬚ (U+2B1A, the house's placeholder for a sign
    # no character shows) and are listed in annotation "unencoded_signs".
    # Per-sign mapping confidence ("md" medium, "lo" low on a <b>) is
    # counted; a whole line on a low-confidence mapping (p.rune--dim) is
    # flagged. p.rune--legacy is the ◇ line: a sign in it has a disputed
    # value, so the site shows the stored font keys (span.lw, the bitig.kz
    # font's Latin key letters) in the original font, never a Unicode
    # mapping — no runic text exists for that line; the keys are kept
    # verbatim as "runic_legacy_keys" and the line's transcription is its
    # text.
    class BelguHtmlParser
      Field = Data.define(:label, :value, :href)
      Edition = Data.define(:sig, :label, :credit)
      SourceRecord = Data.define(:badge, :item, :record, :url)
      Line = Data.define(:row, :number, :ed, :sig, :section, :records, :runic, :transcription,
                         :legacy_keys, :unencoded, :signs_medium, :signs_low, :low_confidence)
      Page = Data.define(:name, :name_machine, :alt_names, :fields, :editions, :sources, :lines, :note)

      # The placeholder for a sign without a Unicode letter (config/editorial_marks.yml).
      UNENCODED = "⬚"
      MACHINE = / — Machine translation from the \S+ · \d{4}-\d{2}-\d{2}\z/
      # data-rid joins the row's record ids with spaces, and a VATEC id
      # itself holds one ("vatec:Irk Bitig:01:06(r):01") — split only where
      # a source prefix starts.
      RECORD_SPLIT = / (?=(?:bitig|turkicacademy|runiform|vatec):)/

      def page(html, label:)
        doc = Nokogiri::HTML(html)
        header = doc.at_css("header.rhead") or raise ParseError, "#{label}: no record header"
        heading = header.at_css("h1") or raise ParseError, "#{label}: no h1"
        Page.new(
          name: squash(heading.text), name_machine: heading.at_css("span[title*='by machine']") ? true : false,
          alt_names: squash(header.at_css("p.alts")&.text.to_s).split(" · ").map(&:strip).reject(&:empty?),
          fields: fields(header), editions: editions(doc), sources: source_records(doc),
          lines: lines(doc), note: squash(doc.at_css("section#text > p[class='muted']")&.text.to_s)
        )
      end

      private

      def fields(header)
        header.css("dl.ids > div").filter_map do |row|
          dt = row.at_css("dt") or next
          dd = row.at_css("dd")
          link = dd.at_css("a[href^='http']")
          Field.new(label: squash(dt.text), value: field_value(dd), href: link && link["href"])
        end
      end

      # The original when the shown value is machine English (its span
      # title "<original> — Machine translation from the Turkish · date").
      def field_value(cell)
        machine = cell.at_css("span[title]")
        title = machine && machine["title"]
        return squash(title.sub(MACHINE, "")) if title&.match?(MACHINE)

        squash(cell.text.delete("↗"))
      end

      def editions(doc)
        doc.css("details.edkey dl > div").filter_map do |row|
          dt = row.at_css("dt") or next
          sig = squash(dt.at_css("span.sig")&.text.to_s)
          next if sig.empty?

          Edition.new(sig: sig, label: squash(dt.text).delete_prefix(sig).strip,
                      credit: squash(row.at_css("dd")&.text.to_s))
        end
      end

      def source_records(doc)
        doc.css("section#sources table.stab--src tbody tr").filter_map do |tr|
          cells = tr.css("> td")
          next unless cells.size == 4

          badge = squash(cells[0].at_css(".badge")&.text.to_s)
          item = squash(cells[0].text).delete_prefix(badge).strip
          url = cells[3].at_css("a[href]")&.[]("href")
          SourceRecord.new(badge: badge, item: item, record: squash(cells[1].text), url: url)
        end
      end

      def lines(doc)
        section = nil
        out = []
        doc.css("section#text ol.reader > li").each do |li|
          classes = li["class"].to_s.split
          if classes.include?("ln-head")
            section = squash(li.text)
          elsif classes.include?("ln")
            out.concat(row_lines(li, section))
          end
        end
        out
      end

      def row_lines(item, section)
        row = Integer(item["id"].to_s[/\Al(\d+)\z/, 1] || raise(ParseError, "row id #{item['id'].inspect}"), 10)
        link = item.at_css("a.ln-no")
        number = link ? squash(link.children.select(&:text?).map(&:text).join) : ""
        records = item["data-rid"].to_s.split(RECORD_SPLIT).map(&:strip).reject(&:empty?)
        orig = item.at_css("div.ln-orig") or return []
        items = orig.element_children.select { |node| node["data-ed"] }
        items.map { |node| [node["data-ed"], node["data-sig"]] }.uniq.filter_map do |ed, sig|
          mine = items.select { |node| node["data-ed"] == ed }
          rune = mine.find { |node| node.name == "div" && classes(node).include?("rx") }
                     &.element_children&.find { |p| p.name == "p" && classes(p).include?("rune") }
          tc = mine.find { |node| node.name == "p" && classes(node).include?("ln-tc") }
          line(row: row, number: number, ed: ed, sig: sig, section: section, records: records, rune: rune,
               transcription: tc && transcription(tc))
        end
      end

      def line(rune:, transcription:, **row)
        legacy = rune && rune["class"].to_s.split.include?("rune--legacy")
        runic = rune && !legacy ? runic(rune) : nil
        runic = nil if runic && !runic.match?(/[\u{10C00}-\u{10C4F}#{UNENCODED}]/o)
        transcription = nil if transcription && transcription.empty?
        return nil if runic.nil? && transcription.nil?

        signs = rune && !legacy ? rune.css("b") : []
        Line.new(**row, runic: runic, transcription: transcription,
                        legacy_keys: legacy ? legacy_keys(rune) : nil,
                        unencoded: rune && !legacy ? unencoded(rune) : [],
                        signs_medium: signs.count { |b| b["class"].to_s.split.include?("md") },
                        signs_low: signs.count { |b| b["class"].to_s.split.include?("lo") },
                        low_confidence: rune ? rune["class"].to_s.split.include?("rune--dim") : false)
      end

      # The runic line's text: letters and dividers in document order;
      # an unencoded sign is the placeholder.
      def runic(node)
        squash(runic_text(node, +""))
      end

      def runic_text(node, text)
        node.children.each do |child|
          if child.text?
            text << child.text
          elsif child.element? && child.name == "i"
            text << UNENCODED if gx?(child)
          elsif child.element?
            runic_text(child, text)
          end
        end
        text
      end

      def gx?(node) = classes(node).intersect?(%w[gx ph])

      def classes(node) = node["class"].to_s.split

      def unencoded(node)
        node.css("i").select { |i| gx?(i) }.map do |i|
          i["aria-label"] || i["title"].to_s[/\A([^:]+:0x\h+)/, 1] || "unknown"
        end
      end

      # The ◇ line's stored font keys, word by word as the page lays them
      # out (reading order), joined by the divider.
      def legacy_keys(node)
        node.css("span.lw").map { |w| w.text.strip }.reject(&:empty?).join(" : ")
      end

      # The transcription without the footnote call numbers (a.fn —
      # the site's note links, never text); the renderer's no-break
      # spaces become plain spaces.
      def transcription(node)
        copy = node.dup
        copy.css("a.fn").each(&:remove)
        squash(copy.text)
      end

      def squash(text)
        Normalize.nfc(text.to_s.tr(" ", " ").gsub(/\s+/, " ").strip)
      end
    end
  end
end
