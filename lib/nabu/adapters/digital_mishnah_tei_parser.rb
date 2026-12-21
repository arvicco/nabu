# frozen_string_literal: true

require "nokogiri"
require_relative "source_read"
require_relative "celtic_leiden"

module Nabu
  module Adapters
    # The Digital Mishnah witness-file family (the digital-mishnah source):
    # one TEI file per witness of the Mishnah — a manuscript, a Genizah
    # fragment, a printed edition, or the Mishnah text extracted from a
    # Talmud manuscript or print — transcribed by the Digital Mishnah
    # Project (github.com/umd-mith/mishnah-data, mishnah/<siglum>.xml).
    #
    # == The structure read
    #
    # The body nests div1 (order) > div2 (tractate) > div3 (chapter) > ab
    # (one mishnah), but the div ids are not trusted — the <ab>'s own
    # xml:id carries the whole reference, "<siglum>.<order>.<tractate>.
    # <chapter>.<mishnah>" in the project's reference numbering (ref.xml:
    # the six orders, 63 tractates). Measured quirks the reading absorbs:
    # - leading zeros ("S07326.3.01.12.01", Kaufmann) read as integers;
    # - a letter suffix ("S07406.3.5.1.1d": the second copy of a mishnah a
    #   Yerushalmi manuscript repeats at its halakhah) stays on the
    #   citation verbatim ("1.1d"), so the primary copy keeps "1.1";
    # - a zero ("S01520.1.4.7.00": the text before the manuscript's first
    #   numbered mishnah) is a citation like any other ("7.0");
    # - the siglum prefix is NOT checked against the file name (P000176194
    #   writes its ids as "P00005.…", P000333345 as "P0003333345.…");
    # - a file may hold several <text> elements (S07406: Berakhot and Sotah
    #   as two texts) — every <ab> under any text/body is read;
    # - abs commented out upstream are invisible (the Reader skips
    #   comments); an <ab> inside the teiHeader is not text.
    #
    # Streaming by contract (CLAUDE.md: no DOM over ~5 MB — Parma is 7 MB):
    # Nokogiri::XML::Reader walks the file once; the teiHeader and each <ab>
    # are lifted out whole (outer_xml) into a small namespace-free DOM.
    #
    # == The reading text (the house Leiden policy, CelticLeiden)
    #
    # - <choice> keeps one branch: corr > reg > lem > expan (the expanded
    #   abbreviation), CelticLeiden's order — with ONE divergence for this
    #   family: an orig/reg pair keeps the ORIG. The project uses the pair
    #   for the manuscript's pointed word beside its unpointed form
    #   (<orig>הַנִיתַּזִין</orig><reg>הניתזין</reg>: 1,518 of the 1,532
    #   pairs in the licensed files differ by the points alone, census
    #   2026-12-20), so the orig is the
    #   witness's own vocalized writing — the evidence a witness exists
    #   for — and the reg rides the "reg" annotation. The search form folds
    #   the points either way. A bare <abbr> outside a choice reads
    #   diplomatically WITH its <am> mark (Kaufmann leaves its abbreviations
    #   unexpanded — "אומ'" stays as written).
    # - <del> is kept in ⟦…⟧ (erased-but-legible is reading text); an empty
    #   <del/> (an overwritten stroke with no letters) contributes nothing;
    #   <add> reads through — so a scribal correction reads "⟦ן⟧ם".
    # - an <add> inside a word joins it: the newline-and-indent upstream's
    #   pretty-printer put around the element is dropped. place="implied"
    #   (a mater lectionis the pointing implies) and "overwritten" (a letter
    #   over an erased one) always sit in a word ("דבר\n<add>י</add>
    #   אליעזר" is דברי, "אד<del>ן</del>\n<add>ם</add>" is אד⟦ן⟧ם); any
    #   other add joins leftward when the text right after it continues
    #   without a space ("שא\n<add place="above">י</add>נו" is שאינו, while
    #   "בערב\n<add>כל אדם</add> ייטו" keeps its space).
    # - <surplus> in {…}; <supplied>/<unclear>/<damage> read through,
    #   counted as annotations.
    # - <gap>: damage or an unstated reason → "[…]" (CelticLeiden's marker);
    #   reason "talmud"/"Maimonides" is the transcriber OMITTING the Talmud
    #   or Maimonides' commentary between mishnayot, not a lacuna — no
    #   marker, an "omitted" annotation.
    # - <lb>, <pb>, <cb>, <milestone>, <space>, an EMPTY <pc> (the Vilna
    #   file's stops carry no character) and an empty <ref/> (the Vilna
    #   file's scripture-citation point, "שנאמר<ref/>ובשכבך") each count as
    #   a word break
    #   (<lb break="no"/> joins); <fw> (running heads, owners' marks) and
    #   <note> are not text (a note rides the "notes" annotation).
    # - <label> (the manuscript's own mishnah numeral) is text.
    # - <delSpan/> (a deletion running to an <anchor type="del"/>, the
    #   Tosefta witness's form of <del>) opens ⟦ and the next del anchor in
    #   the unit closes it — the anchor is found by position, not by the
    #   spanTo id, which upstream writes inconsistently ("#S00400.tt22065"
    #   pointing at "wit.tt22065"); a span with no legible letters inside
    #   contributes nothing, one left open at the unit's end closes there.
    #   addSpan/damageSpan stay silent markers (their text reads through).
    #   No Mishnah witness file carries a delSpan.
    # - word mode (words: true — the Tosefta witness, where every word is
    #   a <w>): a <w> is one word, the pretty-printer's newlines and indents
    #   inside it dropped ("בז⟦יו⟧ויות", never "בז⟦יו⟧ ויות"). Off for the
    #   Mishnah files, whose few <w> elements hold real spaces ("כל שעה").
    # - whitespace runs collapse; Hebrew (hbo) is NFC-exempt, stored
    #   byte-verbatim (Normalize::NFC_EXEMPT_LANGUAGES).
    #
    # Annotations per unit: "folio" (the pb/cb the mishnah starts on — its
    # @n, else the tail of its xml:id: Parma writes <pb xml:id="S00483.1v"/>),
    # "ms_numbering" (the manuscript's own MSMishnah milestones), "refs"
    # (scripture references the edition tags, verbatim CTS urns), "reg" (the
    # unpointed forms of the orig/reg pairs, in order), "notes",
    # "omitted", "gaps", "supplied_chars"/"unclear_chars".
    class DigitalMishnahTeiParser
      LANGUAGE = "hbo"

      # "<siglum>.<order>.<tractate>.<chapter>.<mishnah>[suffix]".
      AB_ID = /\A(?<siglum>.+?)\.(?<order>\d+)\.(?<tractate>\d+)\.(?<chapter>\d+)\.(?<mishnah>\d+)(?<suffix>[a-z]?)\z/

      # Gap reasons that mark an omission of OTHER text by the transcriber.
      OMISSION_REASONS = %w[talmud maimonides].freeze

      # <add> places that sit inside a word: a letter the pointing implies,
      # a letter written over an erased one ("overwritten", and upstream's
      # "overwrit"/"overwrite" spellings).
      IN_WORD_PLACE = /\A(?:implied|overwrit)/

      # Elements that carry no reading text at all.
      SILENT = %w[fw note anchor ptr damageSpan addSpan metamark listTranspose transpose].freeze
      # Elements that stand for a word break.
      BREAKS = %w[pb cb milestone space].freeze

      # One mishnah of one witness: its position in the reference
      # numbering, the citation "<chapter>.<mishnah>[suffix]", the reading
      # text and its annotations.
      Unit = Data.define(:order, :tractate, :citation, :text, :annotations)

      # A parsed witness file: the namespace-free teiHeader element, the
      # units in file order, and the body abs whose id is not a reference.
      Witness = Data.define(:header, :units, :unreferenced)

      # The reference an <ab> xml:id names, or nil: [order, tractate,
      # chapter, mishnah, suffix].
      def self.reference(id)
        match = AB_ID.match(id.to_s) or return nil

        [Integer(match[:order], 10), Integer(match[:tractate], 10), Integer(match[:chapter], 10),
         Integer(match[:mishnah], 10), match[:suffix]]
      end

      # A page/column label: @n, else the xml:id's last dot-field.
      def self.folio(number, id)
        label = number.to_s.strip
        label = id.to_s.split(".").last.to_s.strip if label.empty?
        label.empty? ? nil : label
      end

      # The teiHeader of +text+ (a whole witness file as a String) as a
      # namespace-free element, or nil — the discovery read: the header is
      # the leading few KB, so no Reader pass over the body is needed.
      def self.header_of(text)
        xml = text[%r{<teiHeader\b.*?</teiHeader>}m] or return nil

        doc = Nokogiri::XML(xml)
        doc.remove_namespaces!
        doc.root
      end

      # +words+: read each <w> as one word (class note, word mode).
      def initialize(words: false)
        @words = words
      end

      # Parse +path+ into a Witness.
      def parse(path)
        text = SourceRead.utf8_file(path, label: "digital-mishnah")
        @header = nil
        @units = []
        @unreferenced = []
        @folio = nil
        walk(Nokogiri::XML::Reader(text, path))
        raise Nabu::ParseError, "#{path}: no teiHeader" unless @header

        Witness.new(header: @header, units: @units, unreferenced: @unreferenced)
      rescue Nokogiri::XML::SyntaxError => e
        raise Nabu::ParseError, "digital-mishnah: malformed XML in #{path}: #{e.message}"
      end

      private

      def walk(reader)
        skip_below = nil
        body_depth = 0
        reader.each do |node|
          next if skip_below && node.depth > skip_below

          skip_below = nil
          case node.node_type
          when Nokogiri::XML::Reader::TYPE_ELEMENT
            case node.local_name
            when "teiHeader"
              @header ||= element(node)
              skip_below = node.depth
            when "body" then body_depth += 1 unless node.empty_element?
            when "pb", "cb"
              @folio = self.class.folio(node.attribute("n"), node.attribute("xml:id")) || @folio if body_depth.positive?
            when "ab"
              next unless body_depth.positive?

              unit(element(node))
              skip_below = node.depth
            end
          when Nokogiri::XML::Reader::TYPE_END_ELEMENT
            body_depth -= 1 if node.local_name == "body"
          end
        end
      end

      # One element's subtree as a small namespace-free DOM (outer_xml
      # redeclares the TEI default namespace).
      def element(node)
        doc = Nokogiri::XML(node.outer_xml)
        doc.remove_namespaces!
        doc.root
      end

      def unit(block)
        reference = self.class.reference(block["id"])
        return @unreferenced << block["id"].to_s if reference.nil?

        order, tractate, chapter, mishnah, suffix = reference
        start = @folio
        reading = Reading.new(words: @words)
        reading.read(block)
        reading.finish
        @folio = reading.folio || @folio
        annotations = reading.annotations
        annotations = { "folio" => start }.merge(annotations) if start
        @units << Unit.new(order: order, tractate: tractate, citation: "#{chapter}.#{mishnah}#{suffix}",
                           text: reading.text, annotations: annotations)
      end

      # The reading text of one <ab> (class note) and its annotations.
      class Reading
        attr_reader :folio

        def initialize(words: false)
          @words = words
          @deletion = nil
          @buffer = +""
          @gaps = []
          @omitted = []
          @notes = []
          @refs = []
          @regularized = []
          @numbering = []
          @supplied = 0
          @unclear = 0
          @join_next = false
          @folio = nil
        end

        def read(node)
          node.children.each { |child| visit(child) }
        end

        # Close a delSpan the unit left open (its anchor lies beyond it).
        def finish
          close_deletion if @deletion
        end

        def text
          SourceRead.nfc(@buffer.gsub(/[[:space:]]+/, " ").strip, language: LANGUAGE)
        end

        def annotations
          {
            "ms_numbering" => @numbering.empty? ? nil : @numbering,
            "refs" => @refs.empty? ? nil : @refs.uniq,
            "reg" => @regularized.empty? ? nil : @regularized,
            "notes" => @notes.empty? ? nil : @notes,
            "omitted" => @omitted.empty? ? nil : @omitted.uniq,
            "gaps" => @gaps.empty? ? nil : @gaps,
            "supplied_chars" => @supplied.positive? ? @supplied : nil,
            "unclear_chars" => @unclear.positive? ? @unclear : nil
          }.compact
        end

        private

        def visit(node)
          return append(node.text) if node.text?
          return unless node.element?

          name = node.name
          return note(node) if name == "note"
          return open_deletion if name == "delSpan"
          return close_deletion if name == "anchor" && node["type"] == "del" && @deletion
          return word(node) if name == "w" && @words
          return if SILENT.include?(name)
          return space_break(node) if BREAKS.include?(name)

          case name
          when "lb" then append(" ") unless node["break"] == "no"
          when "choice" then choice(node)
          when "gap" then gap(node)
          when "del" then wrapped(node, CelticLeiden::CANCELLATION_OPEN, CelticLeiden::CANCELLATION_CLOSE)
          when "surplus" then wrapped(node, CelticLeiden::SURPLUS_OPEN, CelticLeiden::SURPLUS_CLOSE)
          when "add" then add(node)
          when "pc" then node.text.strip.empty? ? append(" ") : read(node)
          when "ref" then ref(node)
          when "supplied" then counted(node, :@supplied)
          when "unclear" then counted(node, :@unclear)
          else read(node)
          end
        end

        def append(text)
          text = text.sub(/\A\n[[:space:]]*/, "") if @join_next
          @join_next = false
          @buffer << text
        end

        # A delSpan opens ⟦ (class note); a second one before the anchor
        # keeps the deletion open.
        def open_deletion
          return if @deletion

          append(CelticLeiden::CANCELLATION_OPEN)
          @deletion = @buffer.length
        end

        # Close the open deletion: ⟧, or drop the ⟦ when nothing legible
        # stands inside it.
        def close_deletion
          start = @deletion
          @deletion = nil
          if @buffer[start..].match?(/\A[[:space:]]*\z/)
            @buffer[start - CelticLeiden::CANCELLATION_OPEN.length, CelticLeiden::CANCELLATION_OPEN.length] = ""
          else
            append(CelticLeiden::CANCELLATION_CLOSE)
          end
        end

        # One <w>, one word: its inner whitespace dropped, a break after.
        def word(node)
          append(" ")
          start = @buffer.length
          read(node)
          if @deletion && @deletion > start
            before = @buffer[start...@deletion]
            @deletion -= before.length - before.gsub(/[[:space:]]+/, "").length
          end
          @buffer[start..] = @buffer[start..].gsub(/[[:space:]]+/, "")
          append(" ")
        end

        def space_break(node)
          @folio = DigitalMishnahTeiParser.folio(node["n"], node["id"]) || @folio if %w[pb cb].include?(node.name)
          @numbering << node["n"] if node.name == "milestone" && node["unit"] == "MSMishnah" && node["n"]
          append(" ")
        end

        def note(node)
          text = node.text.gsub(/[[:space:]]+/, " ").strip
          @notes << SourceRead.nfc(text, language: "und") unless text.empty?
        end

        # The kept branch (class note): orig over reg, else CelticLeiden's.
        def choice(node)
          orig = node.at_xpath("orig")
          reg = node.at_xpath("reg")
          if orig && reg && !node.at_xpath("corr")
            text = reg.text.gsub(/[[:space:]]+/, " ").strip
            @regularized << SourceRead.nfc(text, language: LANGUAGE) unless text.empty?
            return visit(orig)
          end

          branch = CelticLeiden.choice_branch(node)
          visit(branch) if branch
        end

        def gap(node)
          reason = node["reason"].to_s
          if OMISSION_REASONS.include?(reason.downcase)
            @omitted << reason
            append(" ")
          else
            @gaps << CelticLeiden.gap_annotation(node)
            append(CelticLeiden::GAP_MARKER)
          end
        end

        def wrapped(node, open, close)
          return if node.text.strip.empty?

          append(open)
          read(node)
          append(close)
        end

        # An insertion INSIDE a word joins it (class note): an implied or
        # overwriting letter always does, on both sides; any other <add>
        # does on its left when the text right after it continues the word
        # (no space) — the pretty-printer's newline-and-indent is dropped.
        def add(node)
          in_word = IN_WORD_PLACE.match?(node["place"].to_s)
          following = node.next_sibling
          glued = following&.text? && following.text.match?(/\A\S/)
          @buffer.sub!(/\n[[:space:]]*\z/, "") if in_word || glued
          read(node)
          @join_next = true if in_word
        end

        def ref(node)
          target = node["target"].to_s.strip
          @refs << target unless target.empty?
          node.text.strip.empty? ? append(" ") : read(node)
        end

        def counted(node, variable)
          before = @buffer.length
          read(node)
          added = @buffer[before..].to_s.gsub(/[[:space:]]/, "").grapheme_clusters.size
          instance_variable_set(variable, instance_variable_get(variable) + added)
        end
      end
    end
  end
end
