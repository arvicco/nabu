# frozen_string_literal: true

require "nokogiri"

require_relative "../normalize"
require_relative "dge_citations"

module Nabu
  module Adapters
    # The DGE TEI parser: one xdge<N>.xml volume file of the Diccionario
    # Griego-Español (TEI P5, default namespace, <entry> children of
    # <body>, never nested). Streams with Nokogiri::XML::Reader (the
    # volume files run 10–17 MB — CLAUDE.md's no-DOM-over-5MB rule) and
    # DOM-parses one entry at a time.
    #
    # == What one entry yields (Nabu::DictionaryEntry)
    #
    # - entry_id: the entry's xml:id (unique over all eight volumes —
    #   64,373 ids, 64,373 entries); key_raw: the first
    #   <orth type="lemma"> verbatim, NFC ("1 ἄεδνος", "ἀαδεῖν·",
    #   "*ἀϜαλαλκάνα").
    # - headword: that orth less its leading homograph number and the
    #   raised dot that marks a lexicographers' gloss lemma; the asterisk
    #   of a form reconstructed from Linear B and the dagger of a corrupt
    #   gloss stay (they are the print's claims).
    # - headword_folded: the headword less every print sign (asterisk,
    #   dagger, editorial brackets [ ] ( ) < >, affix hyphens, spaces),
    #   through Normalize.search_form("grc") — the LSJ/Bailly fold, so
    #   one query reaches all three Greek shelves.
    # - gloss: the first <def> (DGE's Spanish translation equivalents
    #   are tagged); nil for cross-reference stubs, lexicographers'
    #   glosses (the Greek explanation is a <quote>) and Mycenaean stubs.
    # - body: the entry as printed, in document order, whitespace
    #   collapsed, each <sense> and the <etym> on a new line. Elements
    #   the encoders SUPPLIED (rend="add": the author or title the print
    #   elides after "cf.") are left out of the body — they never stood on
    #   the page — and used only to label citations.
    # - citations: one DictionaryCitation per <bibl> whose (author,
    #   title) pair DgeCitations maps to a TLG work, labelled with the
    #   full reference ("Arist. Metaph. 985b16"). Volume 8 elides the
    #   repeated author and title without supplying them (a <bibl> with
    #   only a <biblScope> after "cf."); such a bibl inherits the previous
    #   bibl's author and title within the entry. Unmapped bibls (the
    #   papyri, inscriptions, lexicographers, fragments, Patrologia
    #   references) mint no row; their text reads in the body.
    # - crossrefs: one per <xr>/<ref> naming a Greek headword (5,172 "v.",
    #   3,116 "cf."/"Cf.", …), kind from the label (XR_KINDS), target
    #   folded like a headword; a pointer into the entry's own senses
    #   ("II 5") mints none.
    # - annotations: "pos" — the entry's @ana word class verbatim (adj,
    #   subst, v, NP, adv, …), "entry_type" — the @type of the entries
    #   that are not ordinary articles (xref, gloss, dmic).
    class DgeTeiParser
      ENTRY = "entry"
      READER_OPTIONS = Nokogiri::XML::ParseOptions.new.nowarning

      # Normalized label (downcased, spaces dropped) => crossref kind;
      # anything else reads as "see".
      XR_KINDS = {
        "v." => "see", "v.tb." => "see", "v.s.u." => "see", "s.u." => "see", "v.s.uu." => "see",
        "cf." => "cf.", "cf.tb." => "cf.", "(cf." => "cf.", "cf.s.u." => "cf.",
        "q.u." => "q.v.", "q.u" => "q.v.", "(q.u.)" => "q.v."
      }.freeze

      HOMOGRAPH = /\A\d+\s+/
      GLOSS_DOT = /·\z/
      PRINT_SIGNS = /[*†\[\]()<>\-·\s]/
      BREAKS = %w[sense etym].freeze
      SPACED = %w[author title biblScope quote def usg gramGrp orth bibl num lbl ref note].freeze
      private_constant :HOMOGRAPH, :GLOSS_DOT, :PRINT_SIGNS, :BREAKS, :SPACED

      LANGUAGE = "grc"

      # Parse +path+ and return its DictionaryEntry values in file order.
      def entries(path)
        collected = []
        SourceRead.binary_file(path) do |io|
          Nokogiri::XML::Reader(io, path, nil, READER_OPTIONS).each do |node|
            next unless node.node_type == Nokogiri::XML::Reader::TYPE_ELEMENT && node.local_name == ENTRY

            collected << build(entry_dom(node))
          end
        end
        collected
      rescue Nokogiri::XML::SyntaxError => e
        raise Nabu::ParseError, "dge: malformed XML in #{path}: #{e.message}"
      end

      private

      def entry_dom(node)
        doc = Nokogiri::XML(node.outer_xml)
        doc.remove_namespaces!
        doc.root
      end

      def build(elem)
        id = elem["id"]
        raise Nabu::ParseError, "dge: entry without xml:id" if id.nil? || id.strip.empty?

        orth = elem.at_xpath("./form/orth[@type='lemma']") || elem.at_xpath(".//orth")
        raise Nabu::ParseError, "dge: #{id}: entry without a lemma orth" unless orth

        key = Nabu::Normalize.nfc(collapse(orth.text))
        headword = key.sub(HOMOGRAPH, "").sub(GLOSS_DOT, "")
        Nabu::DictionaryEntry.new(
          entry_id: Nabu::Normalize.nfc(id), key_raw: key, language: LANGUAGE,
          headword: headword, headword_folded: fold(headword, fallback: id),
          gloss: gloss(elem), body: body(elem, id),
          citations: citations(elem), crossrefs: crossrefs(elem),
          annotations: annotations(elem)
        )
      end

      def fold(text, fallback:)
        folded = Nabu::Normalize.search_form(text.gsub(PRINT_SIGNS, ""), language: LANGUAGE)
        return folded unless folded.empty?

        Nabu::Normalize.search_form(Nabu::Normalize.nfc(fallback).sub(/\d+\z/, ""), language: LANGUAGE)
      end

      def gloss(elem)
        node = elem.xpath(".//def[not(ancestor::etym)]").find { |d| !collapse(d.text).empty? }
        node && Nabu::Normalize.nfc(collapse(node.text))
      end

      def body(elem, id)
        buffer = +""
        walk(elem, buffer)
        text = buffer.gsub(/[ \t]+/, " ").gsub(/ *\n */, "\n").gsub(/\n+/, "\n").strip
        raise Nabu::ParseError, "dge: #{id}: empty entry" if text.empty?

        Nabu::Normalize.nfc(text)
      end

      def walk(node, buffer)
        node.children.each do |child|
          if child.text?
            buffer << child.text.gsub(/\s+/, " ")
          elsif child.element? && child["rend"] != "add"
            buffer << "\n" if BREAKS.include?(child.name)
            buffer << " " if SPACED.include?(child.name) && buffer.match?(/[^\s(\[]\z/)
            walk(child, buffer)
          end
        end
      end

      # -- citations --------------------------------------------------------------

      def citations(elem)
        previous = nil
        elem.xpath(".//bibl").filter_map do |bibl|
          next if bibl["type"] == "dmic"

          author = part(bibl, "author")
          title = part(bibl, "title")
          scope = part(bibl, "biblScope")
          if author.empty? && title.empty?
            next if previous.nil? || scope.empty?

            author, title = previous
          else
            previous = [author, title]
          end
          citation(author, title, scope)
        end
      end

      def citation(author, title, scope)
        cts_work, cite = DgeCitations.resolve(author: author, title: title, scope: scope)
        return nil if cts_work.nil?

        label = Nabu::Normalize.nfc([author, title, scope].reject(&:empty?).join(" "))
        Nabu::DictionaryCitation.new(urn_raw: label, cts_work: cts_work, citation: cite, label: label)
      end

      # The direct child's text, whitespace-collapsed ("" when absent);
      # superscripts flatten (985<hi rend="sup">b</hi>16 → "985b16").
      def part(bibl, name)
        node = bibl.at_xpath("./#{name}")
        node ? collapse(node.text) : ""
      end

      # -- crossrefs ----------------------------------------------------------------

      def crossrefs(elem)
        elem.xpath(".//xr").flat_map do |xr|
          lbl = collapse(xr.at_xpath("./lbl")&.text.to_s)
          kind = XR_KINDS.fetch(lbl.downcase.delete(" "), "see")
          xr.xpath("./ref").filter_map { |ref| crossref(ref, lbl, kind) }
        end
      end

      def crossref(ref, lbl, kind)
        target = Nabu::Normalize.nfc(collapse(ref.text))
        # A pointer into the entry's own senses ("II 5") names no headword.
        return nil unless target.match?(/\p{Greek}/)

        folded = Nabu::Normalize.search_form(target.sub(HOMOGRAPH, "").sub(/\d+\z/, "").gsub(PRINT_SIGNS, ""),
                                             language: LANGUAGE)
        Nabu::DictionaryCrossref.new(kind: kind, label: Nabu::Normalize.nfc([lbl, target].reject(&:empty?).join(" ")),
                                     target: target, target_folded: folded.strip.empty? ? nil : folded)
      end

      def annotations(elem)
        { "pos" => elem["ana"], "entry_type" => elem["type"] }.compact
      end

      def collapse(text)
        text.gsub(/\s+/, " ").strip
      end
    end
  end
end
