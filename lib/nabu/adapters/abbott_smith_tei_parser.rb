# frozen_string_literal: true

require "nokogiri"

require_relative "../normalize"

module Nabu
  module Adapters
    # The crosswire-tei dictionary parser: CrossWire's TEI-with-OSIS
    # dialect (namespace http://www.crosswire.org/2013/TEIOSIS/namespace),
    # as the Abbott-Smith edition uses it. A sibling of the lexicon-tei
    # family, not a member: Perseus P4 <entryFree> with betacode @key and
    # CTS <bibl> urns versus P5 <entry n="headword|Strong's"> with Unicode
    # Greek and OSIS <ref osisRef="Book.C.V"> references — no shared
    # element is read the same way. Streams with Nokogiri::XML::Reader
    # and DOM-parses one <entry> at a time (the file is 5.7 MB; the
    # largest entry, εἰς, is a few KB).
    #
    # == Scope
    #
    # Only the <entry> elements of <text>/<body> are entries. The 257
    # <entry> rows of <back> (Appendix A, "the irregular verbs of the
    # Greek New Testament": a lemma and its principal parts, no @n, no
    # sense) are a separate grain — skipped by rule and counted in
    # #appendix_entries, never silently dropped. The four <superEntry>
    # groups (γαμίζω/γαμίσκω, πρότερος/πρῶτος …) yield their inner
    # entries; the group's own shared <form> line is not carried
    # (declared coarse: two groups print one).
    #
    # == What one entry yields (Nabu::DictionaryEntry)
    #
    # - entry_id: @n with "|" read as ":" ("ἀγάπη|G26" → "ἀγάπη:G26"),
    #   key_raw: @n verbatim.
    # - headword: the first @n segment — the lemma as the edition keys it
    #   (the printed <orth> can be a list: "Α, α, ἄλφα" under α|G1).
    # - gloss: the first <gloss> of the first <sense> (fallback: the first
    #   <gloss> anywhere — some short entries gloss inside <form>).
    # - body: the entry as plain text, each <sense> on its own line
    #   prefixed with its @n label, the <re> synonym note on its own line;
    #   the occurrence-count note is metadata, not body.
    # - citations: one per <ref osisRef>. The 27 New Testament books
    #   resolve onto the held SBL Greek New Testament (document urn
    #   urn:nabu:sblgnt:<book>, citation "C.V" — SBLGNT's own file stems
    #   are the OSIS book ids); a range cites its first verse. Septuagint,
    #   Apocrypha and later-version references mint display-only rows
    #   (cts_work nil): the library holds no Septuagint text to land on.
    # - crossrefs: one per <ref> without @osisRef (the Greek word pointers)
    #   — "related" inside the <re> synonym note, "etym" inside a
    #   derivation segment, "see" elsewhere.
    # - annotations: strongs (every G-number of @n), nt_occurrences (the
    #   occurrencesNT note), lxx_equivalents (each Hebrew/Aramaic
    #   <foreign> of the entry with its H-number when the edition gives a
    #   well-formed one — words verbatim, the hbo/arc NFC exemption),
    #   marks (the book's marginal signs at the head of the article,
    #   preface p. xv: "*" not in the LXX → not_in_lxx, "**" only in the
    #   Apocrypha or the later Greek versions → not_in_lxx_canon, a
    #   leading "†" not in classical writers → not_classical) and
    #   nt_complete (a closing "†": every NT occurrence is cited).
    class AbbottSmithTeiParser
      NT_BOOKS = %w[
        Matt Mark Luke John Acts Rom 1Cor 2Cor Gal Eph Phil Col 1Thess 2Thess
        1Tim 2Tim Titus Phlm Heb Jas 1Pet 2Pet 1John 2John 3John Jude Rev
      ].freeze
      OSIS_REF = /\A(?:[A-Za-z]+:)?(?<book>[1-4]?[A-Za-z]+)\.(?<chapter>\d+)(?:\.(?<verse>\d+))?(?:-.*)?\z/
      HEBREW_STRONG = /\AH\d+[a-z]?\z/
      LXX_LANGS = %w[heb arc].freeze
      MARKS = { "**" => "not_in_lxx_canon", "*" => "not_in_lxx", "†" => "not_classical" }.freeze

      # Appendix A rows skipped by the last #entries call.
      attr_reader :appendix_entries

      def initialize
        @appendix_entries = 0
      end

      # Parse +path+ and return its DictionaryEntry values in file order.
      def entries(path)
        @appendix_entries = 0
        collected = []
        in_body = false
        SourceRead.binary_file(path) do |io|
          Nokogiri::XML::Reader(io, path).each do |node|
            in_body = body_state(node, in_body)
            next unless node.node_type == Nokogiri::XML::Reader::TYPE_ELEMENT && node.local_name == "entry"

            if in_body
              collected << build_entry(entry_element(node))
            else
              @appendix_entries += 1
            end
          end
        end
        collected
      rescue Nokogiri::XML::SyntaxError => e
        raise Nabu::ParseError, "crosswire-tei: malformed XML in #{path}: #{e.message}"
      end

      private

      def body_state(node, in_body)
        return in_body unless node.local_name == "body"
        return true if node.node_type == Nokogiri::XML::Reader::TYPE_ELEMENT && !node.empty_element?
        return false if node.node_type == Nokogiri::XML::Reader::TYPE_END_ELEMENT

        in_body
      end

      def entry_element(node)
        doc = Nokogiri::XML(node.outer_xml)
        doc.remove_namespaces!
        doc.root
      end

      def build_entry(elem)
        key = elem["n"]
        raise Nabu::ParseError, "crosswire-tei: body <entry> without @n" if key.nil? || key.strip.empty?

        parts = key.split("|")
        headword = Nabu::Normalize.nfc(parts.first.strip)
        Nabu::DictionaryEntry.new(
          entry_id: Nabu::Normalize.nfc(key.tr("|", ":")), key_raw: Nabu::Normalize.nfc(key), language: "grc",
          headword: headword,
          headword_folded: Nabu::Normalize.search_form(headword.delete("-"), language: "grc"),
          gloss: gloss(elem), body: body(elem),
          citations: citations(elem), crossrefs: crossrefs(elem),
          annotations: annotations(elem, parts.drop(1))
        )
      end

      def gloss(elem)
        node = elem.at_xpath("./sense//gloss") || elem.at_xpath(".//gloss")
        text = node && collapse(node.text)
        text.nil? || text.empty? ? nil : Nabu::Normalize.nfc(text)
      end

      # -- body ------------------------------------------------------------------

      def body(elem)
        buffer = +""
        walk(elem, buffer)
        Nabu::Normalize.nfc(buffer.gsub(/[ \t]+/, " ").gsub(/ *\n */, "\n").gsub(/\n+/, "\n").strip)
      end

      def walk(node, buffer)
        node.children.each do |child|
          if child.text?
            buffer << child.text.gsub(/\s+/, " ")
          elsif child.element?
            next if child.name == "note" && child["type"] == "occurrencesNT"

            buffer << break_for(child)
            walk(child, buffer)
          end
        end
      end

      def break_for(child)
        case child.name
        when "sense" then child["n"] ? "\n#{child['n']} " : "\n"
        when "re" then "\n"
        else ""
        end
      end

      # -- citations / crossrefs ---------------------------------------------------

      def citations(elem)
        elem.xpath(".//ref[@osisRef]").filter_map do |ref|
          raw = ref["osisRef"].strip
          next if raw.empty?

          label = collapse(ref.text)
          cts_work, citation = resolve_osis(raw)
          Nabu::DictionaryCitation.new(urn_raw: raw, cts_work: cts_work, citation: citation,
                                       label: Nabu::Normalize.nfc(label.empty? ? raw : label))
        end
      end

      def resolve_osis(raw)
        match = raw.match(OSIS_REF)
        return [nil, nil] unless match && NT_BOOKS.include?(match[:book]) && !raw.start_with?("LXX:")

        citation = match[:verse] ? "#{match[:chapter]}.#{match[:verse]}" : match[:chapter]
        ["urn:nabu:sblgnt:#{match[:book].downcase}", citation]
      end

      def crossrefs(elem)
        elem.xpath(".//ref[not(@osisRef)]").filter_map do |ref|
          target = Nabu::Normalize.nfc(collapse(ref.text))
          next if target.empty?

          folded = Nabu::Normalize.search_form(target.delete("-"), language: "grc")
          Nabu::DictionaryCrossref.new(kind: crossref_kind(ref), label: target, target: target,
                                       target_folded: folded.strip.empty? ? nil : folded)
        end.uniq(&:target)
      end

      def crossref_kind(ref)
        return "related" if ref.ancestors("re").any?
        return "etym" if ref.ancestors("seg").any? { |seg| seg["type"] == "derivation" }

        "see"
      end

      # -- annotations -------------------------------------------------------------

      def annotations(elem, key_tail)
        out = {}
        strongs = key_tail.map(&:strip).grep(/\AG\d+[a-z]?\z/)
        out["strongs"] = strongs unless strongs.empty?
        count = elem.at_xpath("./note[@type='occurrencesNT']")&.text.to_s.strip
        out["nt_occurrences"] = Integer(count, 10) if count.match?(/\A\d+\z/)
        lxx = lxx_equivalents(elem)
        out["lxx_equivalents"] = lxx unless lxx.empty?
        marks = leading_marks(elem)
        out["marks"] = marks unless marks.empty?
        out["nt_complete"] = true if nt_complete?(elem)
        out
      end

      def lxx_equivalents(elem)
        elem.xpath(".//foreign").filter_map do |foreign|
          lang = foreign["lang"]
          next unless LXX_LANGS.include?(lang)

          word = foreign.text.strip
          next if word.empty?

          row = { "lang" => lang, "word" => word }
          row["strongs"] = foreign["n"] if foreign["n"].to_s.match?(HEBREW_STRONG)
          row
        end.uniq
      end

      # The signs printed before the headword: the text of <form> ahead of
      # its first element (or the whole form when it starts with text).
      def leading_marks(elem)
        form = elem.at_xpath("./form")
        return [] unless form

        lead = form.children.take_while(&:text?).map(&:text).join.strip
        marks = []
        if lead.start_with?("**") then marks << MARKS["**"]
        elsif lead.start_with?("*") then marks << MARKS["*"]
        end
        marks << MARKS["†"] if lead.delete("*").start_with?("†")
        marks
      end

      # The article's close: its last top-level <form>/<sense> (the <re>
      # synonym note follows the article proper). Census 2026-12-13: 5,174
      # of 5,896 — 2,013 of the 2,071 hapaxes, 306 of the 635 words
      # occurring more than 20 times.
      def nt_complete?(elem)
        last = elem.xpath("./form | ./sense").last
        !last.nil? && last.text.strip.end_with?("†")
      end

      def collapse(text)
        text.gsub(/\s+/, " ").strip
      end
    end
  end
end
