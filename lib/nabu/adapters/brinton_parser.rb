# frozen_string_literal: true

require "nokogiri"

require_relative "../normalize"

module Nabu
  module Adapters
    # The five texts of Daniel G. Brinton's Library of Aboriginal American
    # Literature in their Project Gutenberg HTML editions — the `brinton-html`
    # family. Each book prints the native text and Brinton's English
    # translation in its own layout; one reader per book takes the native text
    # and the English apart, unit by unit, keyed so that the two pair:
    #
    #   rig-veda        Rig Veda Americanus (1890), ebook 14993: per hymn an
    #                   <h2><a name="i-h"> head, the Nahuatl verses <ol
    #                   class="verses"><li>, the Nahuatl gloss after "i-g", the
    #                   English after "i-t" (div.eng). Keys: verse "3", gloss
    #                   "g3"; unit = hymn (i … xx).
    #   nahuatl-poetry  Ancient Nahuatl Poetry (1890), ebook 12219: one table of
    #                   rows, a song head row (<a name="I"> + <h3>), then one row
    #                   per stanza, Nahuatl blockquote left, English right.
    #                   Keys: the stanza number; unit = song (i … xxvii).
    #   annals          The Annals of the Cakchiquels (1885), ebook 20775: rows
    #                   of td.parallell (Cakchiquel) beside td.parallelr
    #                   (English), section heads as td.parheadl/parheadr. Keys:
    #                   the paragraph number; one unit. Parra's letters are
    #                   images: c.png the cuatrillo ꜭ, q.png the tresillo ꜫ,
    #                   dz.png the cuatrillo with comma ꜯ, tz.png ꜩ (read as
    #                   drawn, 2026-12-25).
    #   maya            The Maya Chronicles (1882), ebook 20205: anchors
    #                   "<chronicle>_maya_<n>" and "<chronicle>_english_<n>" on a
    #                   paragraph or a table row, continued by the unanchored
    #                   paragraphs or rows after it. Keys: n; unit = chronicle
    #                   (mani, tizimin, chumayel, itza, katuns, chicxulub).
    #   gueguence       The Güegüence (1883), ebook 40559: the text on the even
    #                   pages 6–72, the English on the odd page after each; a
    #                   speech is a p.center speaker then its paragraphs (text
    #                   side), a paragraph opening <i>Speaker.</i> (English).
    #                   Keys: "<even page>.<speech>"; stage directions
    #                   (blockquote) ride the next speech as "direction".
    #
    # Unnumbered segments take the last key with ".1", ".2" … Brinton's
    # paragraph numbers, page numbers, footnote anchors and "Notes" links are
    # apparatus, never text. Text is whitespace-collapsed and NFC.
    class BrintonParser
      Segment = Data.define(:key, :text, :annotations)
      Unit = Data.define(:id, :title, :title_en, :original, :english)

      LETTERS = { "c.png" => "ꜭ", "q.png" => "ꜫ", "dz.png" => "ꜯ", "tz.png" => "ꜩ" }.freeze
      APPARATUS = "span.pagenum, span.pagenuml, span.pagenumr, span.pagenum2, span.notes, a.fnanchor, " \
                  "div.sidenotel, div.sidenote"
      LEADING_NUMBER = /\A\s*(\d+)\s*\.\s*/
      READERS = { "rig-veda" => :rig_veda, "nahuatl-poetry" => :nahuatl_poetry, "annals" => :annals,
                  "maya" => :maya, "gueguence" => :gueguence }.freeze
      MAYA_UNITS = { "chronicle" => "chicxulub" }.freeze
      MAYA_ANCHOR = /\A(?<unit>[a-z]+)_(?<side>maya|english)_(?<n>\w+)\z/

      def units(book, html)
        reader = READERS.fetch(book) { raise ArgumentError, "brinton-html: no reader for #{book.inspect}" }
        units = send(reader, document(html))
        if units.empty?
          raise Nabu::ParseError, "brinton-html: #{book}: no text units found — the edition's layout changed"
        end

        units
      end

      # Running keys: a given number as is, an unnumbered segment after the
      # last one dotted, a repeat "#n".
      class Keys
        def initialize(start = "0")
          @last = start
          @tail = 0
          @seen = Hash.new(0)
        end

        def next(given)
          if given.nil? || given.empty?
            @tail += 1
            key = "#{@last}.#{@tail}"
          else
            @last = given
            @tail = 0
            key = given
          end
          count = (@seen[key] += 1)
          count > 1 ? "#{key}##{count}" : key
        end
      end

      private

      def document(html)
        doc = Nokogiri::HTML(html)
        doc.css("img.letter").each do |img|
          letter = LETTERS[File.basename(img["src"].to_s)]
          letter ? img.replace(Nokogiri::XML::Text.new(letter, doc)) : img.remove
        end
        # A page number leaves its anchor (the Güegüence pairs pages) and
        # drops its printed text.
        doc.css(APPARATUS).each do |node|
          marker = node.at_xpath(".//a[starts-with(@name, 'Page_')]")
          marker ? node.replace(doc.create_element("a", name: marker["name"])) : node.remove
        end
        doc
      end

      # -- Rig Veda Americanus ---------------------------------------------

      def rig_veda(doc)
        doc.xpath("//h2/a[substring(@name, string-length(@name) - 1) = '-h']").filter_map do |anchor|
          id = anchor["name"].delete_suffix("-h")
          verses = list_after(doc, "#{id}-h")
          next if verses.nil?

          gloss = list_after(doc, "#{id}-g") || []
          english = list_after(doc, "#{id}-t") || []
          original = numbered(verses, "") + numbered(gloss, "g", annotations: { "layer" => "gloss" })
          title_en = doc.xpath("//h2/a[@name='#{id}-t']/text()").last
          Unit.new(id: id, title: clean(anchor.text), title_en: title_en && clean(title_en.text),
                   original: original, english: numbered(english, ""))
        end
      end

      # The first ol.verses after the h2 holding <a name=…>, before the next h2.
      def list_after(doc, name)
        node = doc.at_xpath("//h2[a[@name='#{name}']]")&.next_element
        while node && node.name != "h2"
          list = node.name == "ol" ? node : node.at_css("ol.verses")
          return list.xpath("./li").to_a if list

          node = node.next_element
        end
        nil
      end

      def numbered(items, prefix, annotations: {})
        items.each_with_index.filter_map do |item, index|
          text = clean(item.text)
          text.empty? ? nil : Segment.new(key: "#{prefix}#{index + 1}", text: text, annotations: annotations)
        end
      end

      # -- Ancient Nahuatl Poetry ------------------------------------------

      def nahuatl_poetry(doc)
        table = doc.at_xpath("//a[@name='POEMS']/following::table[1]") or return []
        units = []
        table.xpath("./tbody/tr|./tr").each do |row|
          cells = row.xpath("./td")
          if (head = song_head(cells))
            units << head
          elsif units.any? && cells.size == 2 && cells.all? { |cell| cell.at_css("blockquote") }
            add_pair(units.last, cells.map { |cell| clean(cell.css("blockquote").map(&:text).join(" ")) })
          end
        end
        units.map { |unit| finish(unit) }
      end

      def song_head(cells)
        anchor = cells[0]&.at_xpath(".//a[@name]")
        return nil unless anchor && cells[0].at_css("h3")

        { id: anchor["name"].downcase, title: clean(cells[0].at_css("h3").text),
          title_en: cells[1] && clean(cells[1].text), keys: Keys.new, original: [], english: [] }
      end

      # One aligned pair: the key from the native side's number (the English
      # repeats it), the number stripped from both texts.
      def add_pair(unit, (native, english), annotations: {})
        number = native[LEADING_NUMBER, 1]
        key = unit[:keys].next(number)
        native = native.sub(LEADING_NUMBER, "") if number
        english = english.sub(LEADING_NUMBER, "") if english[LEADING_NUMBER, 1] == number && number
        unit[:original] << Segment.new(key: key, text: native, annotations: annotations) unless native.empty?
        unit[:english] << Segment.new(key: key, text: english, annotations: annotations) unless english.empty?
      end

      def finish(unit)
        Unit.new(id: unit[:id], title: unit[:title], title_en: unit[:title_en], original: unit[:original],
                 english: unit[:english])
      end

      # -- The Annals of the Cakchiquels -----------------------------------

      def annals(doc)
        unit = { id: "annals", title: "The Annals of the Cakchiquels", title_en: nil, keys: Keys.new,
                 original: [], english: [] }
        doc.css("td.parallell, td.parheadl").each do |left|
          right = left.next_element
          next unless right

          heading = left["class"] == "parheadl"
          add_pair(unit, [clean(left.text), clean(right.text)],
                   annotations: heading ? { "heading" => true } : {})
        end
        unit[:original].empty? ? [] : [finish(unit)]
      end

      # -- The Maya Chronicles ---------------------------------------------

      def maya(doc)
        found = {}
        doc.xpath("//a[@name]").each do |anchor|
          match = MAYA_ANCHOR.match(anchor["name"]) or next
          container = anchor.ancestors("p, tr").first or next
          unit = found[match[:unit]] ||= { title: chronicle_title(anchor), maya: [], english: [] }
          unit[match[:side].to_sym] << [match[:n], clean(span_text(container))]
        end
        found.map do |prefix, unit|
          Unit.new(id: MAYA_UNITS.fetch(prefix, prefix), title: unit[:title], title_en: nil,
                   original: maya_segments(unit[:maya]), english: maya_segments(unit[:english]))
        end
      end

      def maya_segments(pairs)
        pairs.filter_map do |n, text|
          text = text.sub(LEADING_NUMBER, "")
          text.empty? ? nil : Segment.new(key: n, text: text, annotations: {})
        end
      end

      def chronicle_title(anchor)
        clean(anchor.xpath("preceding::h2[1]").text)
      end

      # The anchored paragraph or row with the unanchored ones after it,
      # up to the next anchor, section head or rule.
      def span_text(container)
        parts = [container.text]
        node = container.next_element
        while node && continuation?(node, container.name)
          parts << node.text
          node = node.next_element
        end
        parts.join(" ")
      end

      def continuation?(node, kind)
        return false unless node.name == kind
        return false if node["class"] == "parthead"

        node.xpath(".//a[@name]").none? { |anchor| MAYA_ANCHOR.match?(anchor["name"]) }
      end

      # -- The Güegüence ---------------------------------------------------

      def gueguence(doc)
        pages = pages(doc)
        original = []
        english = []
        pages.keys.select(&:even?).sort.each do |page|
          speeches(pages[page], native: true).each_with_index do |(speaker, text, direction), index|
            original << speech(page, index, speaker, text, direction)
          end
          speeches(pages.fetch(page + 1, []), native: false).each_with_index do |(speaker, text, direction), index|
            english << speech(page, index, speaker, text, direction)
          end
        end
        return [] if original.empty?

        [Unit.new(id: "gueguence", title: "Baile del Güegüence ó Macho-Raton", title_en: "The Ballet of the Güegüence",
                  original: original, english: english)]
      end

      def speech(page, index, speaker, text, direction)
        Segment.new(key: "#{page}.#{index + 1}", text: text,
                    annotations: { "speaker" => speaker, "direction" => direction }.compact)
      end

      # Page number → the top-level elements on that page, from page 6 (the
      # text's first page) to the NOTES heading.
      def pages(doc)
        start = doc.at_xpath("//a[@name='Page_6']")&.ancestors("p")&.first or return {}
        pages = {}
        current = 6
        node = start.next_element
        while node
          break if node.name == "h2" && node.at_xpath(".//a[@name='NOTES']")

          marker = node.at_xpath(".//a[starts-with(@name, 'Page_')]")
          if marker
            current = Integer(marker["name"].delete_prefix("Page_"), 10, exception: false) || current
          else
            (pages[current] ||= []) << node
          end
          node = node.next_element
        end
        pages
      end

      # [speaker, text, direction] per speech on one page.
      def speeches(nodes, native:)
        found = []
        direction = nil
        nodes.each do |node|
          if node.name == "blockquote"
            direction = clean(node.text)
          elsif node.name == "p"
            direction = add_speech_part(found, node, direction, native: native)
          end
        end
        found
      end

      def add_speech_part(found, node, direction, native:)
        if native
          if node["class"] == "center" && node.at_css("i") && clean(node.text) == clean(node.at_css("i").text)
            found << [clean(node.text).delete_suffix("."), +"", direction]
            return nil
          end
          found.last[1] = clean("#{found.last[1]} #{node.text}") if found.any? && node["class"].nil?
        elsif node.children.find { |child| !(child.text? && child.text.strip.empty?) }&.name == "i"
          speaker = node.at_css("i")
          text = clean(node.text.delete_prefix(speaker.text).sub(/\A\s*/, ""))
          found << [clean(speaker.text).delete_suffix("."), text, direction]
          return nil
        end
        direction
      end

      def clean(text) = Nabu::Normalize.nfc(text.to_s.gsub(/[[:space:]]+/, " ").strip)
    end
  end
end
