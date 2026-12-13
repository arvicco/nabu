# frozen_string_literal: true

require "nokogiri"
require_relative "../normalize"

module Nabu
  module Adapters
    # The ducange-tei parser family: Du Cange's Glossarium mediae et
    # infimae latinitatis in the École nationale des chartes TEI (one file
    # per letter, plus the Glossaire français). Each <entry> is one
    # DictionaryEntry. Streamed with Nokogiri::XML::Reader over the open
    # file (the letter files run to 11.8 MB), one small DOM per article
    # (the largest, FEUDUM, is 243 KB).
    #
    # == What one entry yields
    #
    # - entry_id: the article's xml:id verbatim ("FEUDUM", "ABACUS1",
    #   "A_AIS") — unique across the 24 letter files (census 2026-12-13).
    # - key_raw: the lemma <orth type="lemma"> verbatim, whitespace
    #   collapsed ("2. ABSENTARE Aliquid", "ÆNEUM Frumentum"); the xml:id
    #   when the orth is empty (one article at census).
    # - headword: the orth with a leading homograph number ("2. ") dropped
    #   — upstream's capitals kept as printed; NFC.
    # - headword_folded: Normalize.search_form in the shelf language. For
    #   the Latin shelf the æ/œ ligatures are first spelled out ae/oe —
    #   the ASCII spelling upstream's own xml:ids use (ÆTAS → AETAS) and
    #   the library's other Latin lemmas carry (Lewis & Short, the
    #   treebanks), so `define aetas` meets Du Cange's ÆTAS. The French
    #   shelf keeps the plain house fold (the Littré precedent).
    # - body: one line per <dictScrap> (the article's paragraphs, sub-
    #   lemma paragraphs led by their small-caps <form>), document order;
    #   page/column breaks dropped, quotations in « », verse lines joined
    #   " / ", <add> additions in brackets.
    # - the supplements (the edition layers): every article and paragraph
    #   carries its layer in @rend — ducange (Du Cange 1678), benedictin
    #   and "benedictin glose" (the Benedictines of Saint-Maur, 1733–1736),
    #   carpentier (Carpentier's Supplementum, 1766), henschel (Henschel,
    #   1840–1850), favre (Favre's additions, 1883–1887). The article's
    #   own layer is annotation "layer"; the distinct OTHER layers found on
    #   its paragraphs and inline <add>/<note>/<corr> are "supplements".
    #   In the body a paragraph whose layer is not the shelf's base layer
    #   (ducange for the Latin, carpentier for the Glossaire français) is
    #   prefixed "[Carpentier] "; an <add> with a layer reads
    #   "[Henschel: …]".
    # - gloss: the first <gloss> of the first paragraph (Du Cange's quoted
    #   glossary definitions), else the first paragraph's text after the
    #   head, cut at its first sentence break; at most GLOSS_MAX
    #   characters; nil when nothing is left.
    # - crossrefs: one DictionaryCrossref (kind "see") per pointed entry of
    #   every <ref>:
    #     @target bare  — upstream entry/paragraph ids, space-separated;
    #                     a paragraph id ("FEUDUM-23") points into its
    #                     entry ("FEUDUM"), so the id-keyed pointer names
    #                     the entry. In the Glossaire français a bare
    #                     target is a Latin-glossarium id → to_dictionary
    #                     the Latin shelf.
    #     @target "#X"  — (Glossaire) an entry of the Glossaire itself.
    #     @cRef         — a headword, not an id (homograph families like
    #                     ABACUS1–3 share it): a fold-keyed pointer, Latin
    #                     fold, into the Latin shelf.
    #     no attribute  — (Glossaire, "Gl. <ref>A secretis</ref>") a
    #                     Latin headword or phrase as printed: fold-keyed
    #                     into the Latin shelf.
    #
    # Deliberately unmined (declared): citations mint no
    # DictionaryCitation (the house rows need a CTS urn; Du Cange cites
    # charters and chronicles by printed abbreviation) — they read
    # verbatim in the body. <oVar> spelling variants are not minted as
    # extra headwords (the entry model carries one); they read in the
    # body. The <pb>/<cb> page/column breaks of the Favre edition are
    # dropped.
    class DucangeTeiParser
      GLOSS_MAX = 100
      LAYERS = {
        "ducange" => "Du Cange", "benedictin" => "Benedictines", "benedictin glose" => "Benedictines",
        "carpentier" => "Carpentier", "henschel" => "Henschel", "favre" => "Favre"
      }.freeze
      LAYER_ELEMENTS = %w[dictScrap add note corr].freeze
      SILENT = %w[pb cb figure].freeze
      SCRAP_ID = /-\d+[a-z]?\z/
      HOMOGRAPH_PREFIX = /\A\d+\.\s*/
      # The vernacular-equivalent label a definition runs into ("…, Gall.
      # Majeur"): the sentence cut leaves it dangling at the gloss's end.
      SENTENCE_BREAK = /\.[[:space:]]|;[[:space:]]|[[:space:]]:[[:space:]]/
      LANGUAGE_TAG = /,?[[:space:]]*\b(?:Gall|Hisp|Ital|Germ|Angl|Gr)\z/
      LIGATURES = { "Æ" => "AE", "æ" => "ae", "Œ" => "OE", "œ" => "oe" }.freeze
      READER_OPTIONS = Nokogiri::XML::ParseOptions::DEFAULT_XML |
                       Nokogiri::XML::ParseOptions::NOWARNING | Nokogiri::XML::ParseOptions::NOERROR
      private_constant :GLOSS_MAX, :LAYER_ELEMENTS, :SILENT, :SCRAP_ID, :HOMOGRAPH_PREFIX,
                       :SENTENCE_BREAK, :LANGUAGE_TAG, :LIGATURES, :READER_OPTIONS

      LATIN = "lat"

      # +language+: the shelf language (lat / fro); +base_layer+: the layer
      # that needs no body label; +latin_dictionary+: the Latin shelf slug
      # cross-shelf pointers name (nil when this IS the Latin shelf).
      def initialize(language:, base_layer:, latin_dictionary: nil)
        @language = language
        @base_layer = base_layer
        @latin_dictionary = latin_dictionary
      end

      def entries(path)
        collected = []
        SourceRead.binary_file(path) do |io|
          Nokogiri::XML::Reader(io, path, "UTF-8", READER_OPTIONS).each do |node|
            next unless node.node_type == Nokogiri::XML::Reader::TYPE_ELEMENT && node.local_name == "entry"

            doc = Nokogiri::XML(node.outer_xml, &:strict)
            doc.remove_namespaces!
            collected << build(doc.root, path)
          end
        end
        collected
      rescue Nokogiri::XML::SyntaxError => e
        raise Nabu::ParseError, "ducange-tei: malformed XML in #{path}: #{e.message}"
      end

      private

      def build(elem, path)
        xml_id = elem["id"].to_s
        raise Nabu::ParseError, "ducange-tei: #{path}: entry without xml:id" if xml_id.strip.empty?

        orth = text(elem.at_xpath("form/orth[@type='lemma']"))
        key_raw = orth.empty? ? xml_id : orth
        headword = key_raw.sub(HOMOGRAPH_PREFIX, "")
        headword = key_raw if headword.empty?
        layer = elem["rend"].to_s
        Nabu::DictionaryEntry.new(
          entry_id: xml_id, key_raw: key_raw, language: @language, headword: headword,
          headword_folded: fold(headword, @language), gloss: gloss(elem),
          body: body(elem, layer), crossrefs: crossrefs(elem), annotations: annotations(elem, layer)
        )
      end

      def fold(word, language)
        word = word.gsub(/[ÆæŒœ]/, LIGATURES) if language == LATIN
        Nabu::Normalize.search_form(word, language: language)
      end

      def body(elem, layer)
        lines = elem.element_children.filter_map do |child|
          next if child.name == "form"

          line = squeeze(render(child))
          next if line.empty?

          label = paragraph_label(child, layer)
          label ? "[#{label}] #{line}" : line
        end
        lines.empty? ? text(elem) : lines.join("\n")
      end

      def paragraph_label(child, entry_layer)
        own = child["rend"].to_s
        effective = LAYERS.key?(own) ? own : entry_layer
        return nil if effective == @base_layer

        LAYERS[effective]
      end

      def render(node)
        out = +""
        previous = nil
        node.children.each do |child|
          if child.text?
            out << child.text
          elsif child.element?
            out << " / " if child.name == "l" && previous == "l"
            out << render_element(child)
            previous = child.name
          end
        end
        out
      end

      def render_element(child)
        case child.name
        when *SILENT then ""
        when "lb" then " "
        when "quote" then "«#{squeeze(render(child))}»"
        when "add" then add(child)
        when "cell" then " #{render(child)} |"
        else render(child)
        end
      end

      def add(child)
        inner = squeeze(render(child))
        label = LAYERS[child["rend"].to_s]
        label ? "[#{label}: #{inner}]" : "[#{inner}]"
      end

      def gloss(elem)
        first = elem.at_xpath("dictScrap[1]//gloss")
        candidate = first ? squeeze(render(first)) : lead_text(elem)
        shorten(candidate)
      end

      # The first paragraph after its bold head form, to the first break.
      def lead_text(elem)
        scrap = elem.at_xpath("dictScrap") or return ""
        copy = scrap.dup
        copy.xpath("form[@rend='b']").each(&:remove)
        lead = squeeze(render(copy)).sub(/\A[[:space:],.;:]+/, "").split(SENTENCE_BREAK).first
        lead.to_s.sub(LANGUAGE_TAG, "")
      end

      def shorten(value)
        value = value.to_s.sub(/[[:space:],.;:]+\z/, "").sub(/\A[[:space:]]+/, "")
        return nil if value.empty?
        return value if value.length <= GLOSS_MAX

        cut = value[0, GLOSS_MAX]
        cut = cut.sub(/\s+\S*\z/, "") if cut.include?(" ")
        "#{cut}…"
      end

      def crossrefs(elem)
        elem.xpath(".//ref").flat_map { |ref| pointers(ref) }
      end

      def pointers(ref)
        label = text(ref)
        target = ref["target"].to_s.strip
        return id_pointers(target, label) unless target.empty?

        key = ref["cRef"].to_s.strip
        key = label if key.empty?
        return [] if key.empty?

        folded = fold(key, LATIN)
        return [] if folded.strip.empty?

        shown = label.empty? ? key : label
        [Nabu::DictionaryCrossref.new(kind: "see", label: shown, target: shown, target_folded: folded,
                                      to_dictionary: @latin_dictionary)]
      end

      def id_pointers(target, label)
        pointed = target.split.filter_map do |token|
          next if token.start_with?("http")

          id = token.delete_prefix("#").sub(SCRAP_ID, "")
          [id, token.start_with?("#") ? nil : @latin_dictionary] unless id.empty?
        end
        pointed.uniq.map do |id, dictionary|
          shown = label.empty? ? id : label
          Nabu::DictionaryCrossref.new(kind: "see", label: shown, target: shown, target_id: id,
                                       to_dictionary: dictionary)
        end
      end

      def annotations(elem, layer)
        found = elem.xpath(LAYER_ELEMENTS.map { |name| ".//#{name}[@rend]" }.join(" | "))
                    .map { |node| node["rend"] }.select { |rend| LAYERS.key?(rend) }
        supplements = (found.uniq - [layer]).sort
        out = {}
        out["layer"] = layer unless layer.empty?
        out["supplements"] = supplements unless supplements.empty?
        out
      end

      def squeeze(value) = Nabu::Normalize.nfc(value.gsub(/\s+/, " ").strip)

      def text(node)
        return "" if node.nil?

        Nabu::Normalize.nfc(node.text.gsub(/\s+/, " ").strip)
      end
    end
  end
end
