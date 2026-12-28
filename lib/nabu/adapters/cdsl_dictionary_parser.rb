# frozen_string_literal: true

require_relative "cdsl_xml_parser"
require_relative "mw_sigla"

module Nabu
  module Adapters
    # The generic member of the cdsl-xml parser family: one Cologne CDSL
    # dictionary file other than MW (Edgerton's BHS dictionary, Böhtlingk–
    # Roth, Böhtlingk's shorter dictionary, Apte 1890, Grassmann …) →
    # Nabu::DictionaryEntry values in file order.
    #
    # These dictionaries ship H1 records only — one record IS one entry
    # (no MW-style lettered continuations; a stray H2–H4 or lettered
    # record still opens its own entry rather than vanishing). What one
    # record yields:
    #
    # - entry_id: the record's <L> (Cologne's stable id; fractions mark
    #   supplement inserts, e.g. AP90 "902.1").
    # - key_raw: key2 verbatim (SLP1 with accents, compound seams, BHS's
    #   homonym prefix "1 Darma"); key1 when key2 is empty.
    # - headword: IAST of key1 — the MW convention (Nabu::Slp1 at this
    #   boundary; no Devanāgarī is produced), folded by the generic §9
    #   fold so every Sanskrit shelf meets on one search form.
    # - body: the display render, <div> sense breaks as lines. Cologne's
    #   correction markup <chg><old/><new/></chg> renders the corrected
    #   <new> text only. Prose that is already IAST upstream (<is>, BHS's
    #   and Grassmann's untagged Sanskrit) passes through as printed.
    # - gloss: best-effort first sense — the body with the leading
    #   headword echo (<s>/<b>/<hom>), grammar labels (<lex>/<ab>) and a
    #   leading (…) or […] etymology skipped, up to the first citation or
    #   the next sense break, capped at GLOSS_CAP characters on a word
    #   boundary. nil is honest (pure cross-reference stubs).
    # - citations: one DictionaryCitation per <ls> (@n restored like MW),
    #   plus, by option, the BHS locus span and Grassmann's ṚV links (see
    #   below). Resolution is per dictionary through +citation_works+: a
    #   siglum mapped there whose numeric tail fills the work's template
    #   becomes a passage-grain row (document urn + dot citation), a
    #   mapped siglum with any other tail a document-grain row, anything
    #   else the honest-miss shape (label only).
    # - annotations: "page" (the scan page-column, <pc>) and, when the
    #   record carries one, "homonym" (<hom> in the key block).
    class CdslDictionaryParser < CdslXmlParser
      GLOSS_CAP = 240

      # Leading body children that are headword echo or grammar labels,
      # skipped before the first gloss word.
      GLOSS_LEAD_ELEMENTS = %w[s b hom lex ab key1 key2].freeze
      LEAD_PUNCTUATION = /\A[\s,.;:—–-]+/
      # A sense number, alone or in a chain, with the dash before it: "1〉",
      # "— a〉", "1〉c〉" — the dictionary's numbering, never gloss text.
      SENSE_NUMBERS = /\A[\s,.;:—–-]*(?:(?:\d+|[a-z])〉\s*)+/

      # Grassmann's ṚV links: "{164,7}" — hymn numbered CONSECUTIVELY
      # through the Saṃhitā, then the verse (gra-meta2.txt: "{nnn,n}
      # Identify RV links"); an occasional pāda letter rides after a dot
      # ("{850,4.d}").
      GRASSMANN_LINK = /\{(\d+),(\d+)(?:\.([a-e]))?\}/

      # Hymns per maṇḍala in Grassmann's consecutive count: the standard
      # count, except that maṇḍala 8 holds 92 — the eleven Vālakhilya hymns
      # (8.49–8.59) are numbered last, 1018–1028. Measured, not assumed:
      # over the first three links of every entry (20,065 links) the
      # headword stem occurs in the GRETIL verse this mapping names 89% of
      # the time against 62% for the plain standard count; past 8.48 it is
      # 89% against 2%, and on the Vālakhilya block 93%.
      # Apte 1890 marks its page breaks "(<ab n="Page 0041-a">pb</ab>)"
      # (2,927 times); rendered "[Page0041-a]", the marker the other
      # Cologne files print in their text.
      PAREN_PAGE_BREAK = %r{\(<ab n="(Page[^"]*)">pb</ab>\)}

      GRASSMANN_MANDALAS = [191, 43, 62, 58, 87, 75, 104, 92, 114, 191].freeze
      VALAKHILYA_FIRST = 1018

      # +citation_works+: siglum (as the dictionary prints it) →
      # MwSigla::Work (document urn + citation template).
      # +locus_spans+: BHS prints the locus after the siglum in a
      # <span class='ls'> sibling — joined onto the <ls> label.
      # +rv_links+: mint Grassmann's {hymn,verse} links as ṚV citations.
      # +glosses+: false for the Sanskrit–Sanskrit dictionaries (SKD, VCP),
      # whose opening clause is as often etymology, gender or a lexicon
      # quotation as a meaning — no gloss is guessed, the body carries all.
      # +italic_glosses+: the two Petersburg dictionaries (PWG, PW) print
      # every German meaning in italics, and a sense division of theirs
      # often holds only its number and grammar labels ("— 1〉 Adj. (f.
      # ā)", the sub-senses a〉 b〉 below it carrying the meanings): the
      # gloss is read from the first italic of the first segment that has
      # one (#italic_gloss).
      def initialize(language:, citation_works: {}, locus_spans: false, rv_links: false, glosses: true,
                     italic_glosses: false)
        super()
        @language = language
        @citation_works = citation_works
        @locus_spans = locus_spans
        @rv_links = rv_links
        @glosses = glosses
        @italic_glosses = italic_glosses
      end

      # Parse +lines+ (any Enumerable of record lines) → DictionaryEntry
      # values in file order.
      # A record whose whole body is a Cologne deletion (<chg type="del">,
      # nothing left once the superseded <old> is dropped — two in GRA)
      # is a withdrawn record and mints no entry.
      def entries(lines)
        lines.filter_map do |line|
          record = parse_record(line) or next
          next nil if record[:body] && render(record[:body]).empty?

          build_entry(record)
        end
      end

      # Grassmann's consecutive hymn number → [maṇḍala, hymn] (nil past
      # the last hymn).
      def self.grassmann_hymn(number)
        return [8, 49 + number - VALAKHILYA_FIRST] if number.between?(VALAKHILYA_FIRST, VALAKHILYA_FIRST + 10)

        remaining = number
        GRASSMANN_MANDALAS.each_with_index do |size, index|
          if remaining <= size
            hymn = index == 7 && remaining > 48 ? remaining + 11 : remaining
            return [index + 1, hymn]
          end
          remaining -= size
        end
        nil
      end

      private

      def parse_record(line)
        super(line.gsub(PAREN_PAGE_BREAK) { "[#{Regexp.last_match(1).delete(' ')}]" })
      end

      def build_entry(record)
        headword = Nabu::Normalize.nfc(Nabu::Slp1.to_iast(record[:key1]))
        body = record[:body]
        Nabu::DictionaryEntry.new(
          entry_id: record[:l], key_raw: record[:key2].empty? ? record[:key1] : record[:key2],
          language: @language, headword: headword,
          headword_folded: Nabu::Normalize.search_form(headword, language: @language),
          gloss: @glosses && body ? gloss(body) : nil,
          body: Nabu::Normalize.nfc(body ? render(body) : ""),
          citations: body ? citations(body) : [],
          annotations: annotations(record)
        )
      rescue Nabu::ValidationError, Nabu::Normalize::EncodingError => e
        raise Nabu::ParseError, "#{family}: record L=#{record[:l].inspect}: #{e.message}"
      end

      def annotations(record)
        out = {}
        out["page"] = record[:pc] unless record[:pc].empty?
        out["homonym"] = record[:hom] unless record[:hom].empty?
        out
      end

      # <chg> renders its corrected <new> text only; the superseded <old>
      # never reaches the display.
      #
      # A <div> is a sense break; unlike MW's empty <div/> breaks, PWG, PW
      # and Grassmann WRAP their divisions, so the content is walked after
      # the break.
      # A correction can sit INSIDE an <s> (PW 31, AP90 194, SKD 114, VCP
      # 88 times): its <new> is SLP1 like the rest and transcodes with it.
      # (MW's own <s> render reads direct text only and is left as it is.)
      def sanskrit(node)
        out = +""
        node.children.each do |child|
          if child.text?
            out << Nabu::Slp1.to_iast(child.text)
          elsif child.element? && child.name == "srs"
            out << "̂"
          elsif child.element? && child.name != "old"
            out << sanskrit(child)
          end
        end
        out.unicode_normalize(:nfc)
      end

      def walk_element(child, buffer)
        return if child.name == "old"
        return super unless child.name == "div"

        buffer << "\n"
        walk(child, buffer)
      end

      # -- gloss -----------------------------------------------------------------

      # A sense break ends the gloss once it holds words; text before the
      # first break that cleans to nothing (an etymology bracket alone)
      # is dropped and the next sense is read instead. Grassmann WRAPS his
      # senses in <div n="P|H|W"> (content inside, not an empty break):
      # the first such division is read the same way; his <div n="TS">
      # lists inflected forms with their occurrences, never a sense.
      def gloss(body)
        (@italic_glosses && italic_gloss(body)) || first_sense(body.children)
      end

      # The Petersburg rule (+italic_glosses+), for a body divided into
      # senses: the body's segments in order — the text before the first
      # division, then each division (its own divisions after it). The
      # first segment that opens on a meaning gives the gloss: an italic
      # standing before the segment's first citation and outside any
      # bracket (an etymology's "(+ nas Nase)" is no meaning, nor the
      # translation of a quotation after the citations), read from that
      # italic on; or, where the segment has none, its plain reading when
      # that is an equation with another word ("= bahu"). nil for an
      # undivided body, or when no segment opens on either (the plain
      # rule then reads the body).
      def italic_gloss(body)
        return nil unless body.element_children.any? { |child| child.name == "div" }

        sense_segments(body).each do |nodes|
          if (first = leading_italic(nodes))
            found = first_sense(nodes[first..]) and return found
          elsif (plain = first_sense(nodes))&.start_with?("=")
            return plain
          end
        end
        nil
      end

      # The index of the segment's first italic outside brackets and
      # before its first citation; nil when there is none.
      def leading_italic(nodes)
        depth = 0
        nodes.each_with_index do |node, index|
          return nil if node.element? && node.name == "ls"
          return index if node.element? && node.name == "i" && depth.zero?

          text = node.text
          depth = [depth + text.count("([") - text.count(")]"), 0].max
        end
        nil
      end

      def sense_segments(node)
        children = node.children.to_a
        divisions = children.select { |child| child.element? && child.name == "div" && child["n"] != "TS" }
        lead = children.take_while { |child| !(child.element? && child.name == "div") }
        [lead] + divisions.flat_map { |division| sense_segments(division) }
      end

      def first_sense(nodes)
        buffer = +""
        started = false
        nodes.each do |child|
          break if buffer.length > GLOSS_CAP * 4 # far past the cap: the rest cannot reach the gloss

          if child.element? && child.name == "ls"
            # A citation inside a still-open LEADING (…) etymology is part of
            # what the clean strips; any other ends the gloss.
            leading_group_open?(buffer) ? next : break
          end

          if child.element? && child.name == "div"
            break if clean_gloss(buffer)
            return first_sense(child.children) if child.children.any? && child["n"] != "TS"

            buffer = +""
            started = false
          elsif open_group?(buffer) || (started ||= !clean_gloss(buffer).nil?) ||
                !(lead_element?(child) || blank_or_punctuation?(child))
            child.text? ? buffer << child.text.gsub(/\s+/, " ") : walk_element(child, buffer)
          end
        end
        clean_gloss(buffer)
      end

      def leading_group_open?(buffer)
        buffer.match?(/\A[\s,.;:—–*√-]*[(\[]/) && open_group?(buffer)
      end

      # An open "(" / "[" group's inside is kept whole (an <ab> inside an
      # etymology is not a lead label).
      def open_group?(buffer)
        buffer.count("(") > buffer.count(")") || buffer.count("[") > buffer.count("]")
      end

      def lead_element?(child)
        return false unless child.element?
        return true if GLOSS_LEAD_ELEMENTS.include?(child.name)

        # <i><ab>a.</ab></i> — an italic grammar label (AP90).
        child.name == "i" && child.element_children.map(&:name) == ["ab"] &&
          child.text.strip == child.element_children.first.text.strip
      end

      def blank_or_punctuation?(child)
        child.text? && child.text.match?(/\A[\s,.;:—–*√-]*\z/)
      end

      def clean_gloss(text)
        return nil if text.nil?

        # Page markers out; a Grassmann sense ends at its first ṚV link,
        # and a sense number ("1〉", "— a〉", "1〉c〉") is not gloss text.
        flat = text.gsub(/\[Page[^\]]*\]/, " ").split(/\{\d+,/).first.to_s
                   .gsub(/\s+/, " ").strip.sub(SENSE_NUMBERS, "")
        flat = flat.sub(LEAD_PUNCTUATION, "").sub(/\A\(\d+\)\s*/, "")
        cleaned = strip_leading_bracket(strip_leading_parenthetical(flat)).sub(LEAD_PUNCTUATION, "")
        cleaned = drop_unclosed_tail(cleaned).sub(/[\s,;:.(\[]+\z/, "")
        cleaned = cap(cleaned)
        cleaned.empty? ? nil : Nabu::Normalize.nfc(cleaned)
      end

      # ONE leading "[…]" group — Apte's bracketed etymology.
      def strip_leading_bracket(text)
        return text unless text.start_with?("[")

        close = text.index("]")
        close ? text[(close + 1)..].sub(/\A[\s,.]+/, "") : text
      end

      # A gloss cut at its first citation can end inside an open "(…":
      # the unclosed group goes ("occasionally (as in Pali, see" →
      # "occasionally").
      def drop_unclosed_tail(text)
        text = text[0...text.rindex("(")] while text.count("(") > text.count(")") && text.rindex("(")
        text
      end

      def cap(text)
        return text if text.length <= GLOSS_CAP

        cut = text[0, GLOSS_CAP]
        "#{cut.sub(/\s+\S*\z/, '')} …"
      end

      # -- citations -------------------------------------------------------------

      def citations(body)
        rows = body.xpath(".//ls[not(ancestor::old)]").filter_map do |ls|
          label = ls_label(ls)
          citation_row(label, label) unless label.empty?
        end
        rows + (@rv_links ? rv_link_rows(body) : [])
      end

      # The @n restoration, minus any superseded <old> inside the <ls>
      # (PW: <ls><chg><old>PISHEL .</old><new>PISCHEL</new></chg></ls>).
      def restored_label(element)
        text = element.xpath(".//text()[not(ancestor::old)]").map(&:text).join
        [element["n"], text].compact.join(" ").gsub(/\s+/, " ").strip
      end

      def ls_label(element)
        label = restored_label(element)
        return label unless @locus_spans

        locus = locus_span(element.next_sibling)
        locus ? "#{label} #{locus}" : label
      end

      # BHS: <ls>Mv</ls> <span class='ls'>ii.80.8</span> — the span right
      # after the siglum (whitespace aside) is its locus.
      def locus_span(node)
        node = node.next_sibling if node&.text? && node.text.strip.empty?
        return nil unless node&.element? && node.name == "span" && node["class"] == "ls"

        node.text.gsub(/\s+/, " ").strip
      end

      def citation_row(raw, label)
        cts_work, citation = resolve(label)
        Nabu::DictionaryCitation.new(
          urn_raw: Nabu::Normalize.nfc(raw), cts_work: cts_work,
          citation: citation, label: Nabu::Normalize.nfc(label)
        )
      end

      # The siglum this dictionary maps (exactly: "ṚV. PRĀT. 4,7" is not
      # "ṚV."), then the numeric tail onto the work's template.
      def resolve(label)
        siglum, work = @citation_works.find { |key, _| label == key || label.match?(/\A#{Regexp.escape(key)} \d/) }
        return [nil, nil] if work.nil?

        [work.urn, work.format && numbered(label.delete_prefix(siglum), work.format)]
      end

      # "5,86,5" / "1. 191. 7." → the template, or nil (document grain)
      # when any part is not a plain number or the count is off.
      def numbered(tail, format)
        parts = tail.strip.delete_suffix(".").split(/[,.\s]+/).reject(&:empty?)
        return nil if parts.empty? || parts.any? { |part| !part.match?(/\A\d+\z/) }
        return nil unless parts.length == format.scan("%").length

        Kernel.format(format, *parts.map(&:to_i))
      end

      # Grassmann's {hymn,verse} links in the body text (never inside a
      # superseded <old>), minted onto the held ṚV at verse grain; the
      # print form rides as urn_raw.
      def rv_link_rows(body)
        work = MwSigla::WORKS.fetch("RV.")
        body.xpath(".//text()[not(ancestor::old)]").flat_map do |text|
          text.text.scan(GRASSMANN_LINK).filter_map do |hymn, verse, pada|
            mandala, sukta = self.class.grassmann_hymn(hymn.to_i)
            next nil if mandala.nil?

            raw = pada ? "{#{hymn},#{verse}.#{pada}}" : "{#{hymn},#{verse}}"
            Nabu::DictionaryCitation.new(
              urn_raw: raw, cts_work: work.urn,
              citation: Kernel.format(work.format, mandala, sukta, verse.to_i),
              label: "ṚV. #{mandala},#{sukta},#{verse}#{pada}"
            )
          end
        end
      end
    end
  end
end
