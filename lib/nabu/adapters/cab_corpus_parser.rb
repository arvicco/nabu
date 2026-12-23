# frozen_string_literal: true

require "nokogiri"

module Nabu
  module Adapters
    # Parser family cab-tei: the Corpus Avesticum Berolinense's Linguistic
    # Corpus, one TEI file (get_corpus_xml.xql). Pure: XML string in, book
    # groups of block records out; the adapter (Nabu::Adapters::CabCorpus)
    # mints documents and passages from them.
    #
    # == Shape (read 2026-12-21)
    #
    # <TEI> holds a teiHeader and ten <text> elements: six named
    # (Nērangetsān, Herbedestan, HN, VaethaNask, Aog, FO) and four bare —
    # the long liturgy (Yasna, Visperad, Videvdad, Vištāsp Yašt in their
    # ceremonial arrangement), the Yašts / Niyāyišns / Gāhs / Āfrīnagāns,
    # one div "Blocks" of 993 typed liturgical formulae, and the Paragnā.
    # Every text is a flat run of stanza <div>s (no nesting), each holding
    # <ab> blocks — 17,177 in all, the file's own count. A div's xml:id is
    # CAB's stanza number ("Y28.3", "YtMihr2.1", "N1.1"); its @corresp names
    # the Geldner stanza ("#GY28.1", "#GV1.1", "#GYt10.1"; sometimes several,
    # sometimes CAB's own other numberings "#CVrS1.1", "#HomastP2.0") and
    # @sameAs the stanzas it repeats. An <ab> carries @xml:lang where it is
    # not Avestan (pal on 1,109 blocks, paz on 4), a
    # @type on formula blocks, @xml:id on most (1,206 lack one: the
    # Hērbedestān and Frahang ī Ōīm blocks; 494 ids recur — repeated
    # formula inserts). Inline: <hi rend="sup">+</hi> (CAB's conjecture
    # mark, kept as text), <note anchored="true"> (the reciting priest —
    # "zōt", "rāspīg" — lifted into the speaker annotation), <lb>/<br>,
    # <l>, <w>, <foreign>, <quote>, <span>.
    #
    # == Book grouping
    #
    # A book is the alphabetic head of a stanza id ("Y", "VS", "YtMihr",
    # "CiBu_Pazand"); a div whose id is "UNLABELED" (50 Pahlavi glosses in
    # the Frahang ī Ōīm and the Hērbedestān) stays in the book running
    # before it. Books never straddle two <text> elements (censused).
    class CabCorpusParser
      XML_NS = "http://www.w3.org/XML/1998/namespace"
      UNLABELED = "UNLABELED"
      BOOK_HEAD = /\A[A-Za-z_]+/
      # One Geldner reference inside @corresp: "#GY28.1" → ["Y", "28.1"].
      GELDNER = /\A#?G([A-Z][A-Za-z]*?)(\d+(?:\.\d+)*)\z/
      # Upstream's block language codes → library codes. Pazand (Middle
      # Persian in Avestan letters; 4 blocks) keeps upstream's paz: ISO's
      # paz is another language (Pankararú), so the collection's override
      # in config/lect_overrides.yml reads it as the registry's pal/pazand.
      # "pes" marks only inline <foreign> words, never a block, but maps to
      # fas should one appear.
      LANGUAGES = { "av" => "ave", "pal" => "pal", "paz" => "paz", "pes" => "fas" }.freeze
      DEFAULT_LANGUAGE = "ave"
      SKIP_TEXT = %w[note].freeze
      BREAKS = %w[lb br].freeze

      # One <ab>: its stanza, its own attributes, its text and the speaker
      # notes lifted out of it.
      Block = Data.define(:stanza, :id, :language, :upstream_language, :type, :n, :corresp, :quote,
                          :text, :speakers, :geldner, :stanza_corresp, :same_as)
      # One book: its key (the stanza-id head), the <text> it sits in
      # (xml:id, or nil for the four bare texts) and its blocks in file order.
      Book = Data.define(:key, :text_id, :blocks)

      def books(xml, label:)
        doc = Nokogiri::XML(xml) { |config| config.strict.nonet }
        texts = doc.root&.xpath("./text") || []
        raise Nabu::ParseError, "#{label}: no <text> elements" if texts.empty?

        texts.flat_map { |text| text_books(text) }
      rescue Nokogiri::XML::SyntaxError => e
        raise Nabu::ParseError, "#{label}: malformed XML — #{e.message}"
      end

      # Every <ab> in the file, empty ones included — the reconciliation
      # figure against upstream's 17,177.
      def block_count(xml)
        Nokogiri::XML(xml).xpath("//ab").size
      end

      private

      def text_books(text)
        text_id = text.attribute_with_ns("id", XML_NS)&.value
        order = []
        groups = Hash.new { |hash, key| order << key and hash[key] = [] }
        current = nil
        text.xpath("./div").each do |div|
          stanza = attr_id(div)
          current = book_key(stanza, current, text_id)
          groups[current].concat(div_blocks(div, stanza))
        end
        order.map { |key| Book.new(key: key, text_id: text_id, blocks: groups[key].freeze) }
      end

      def book_key(stanza, current, text_id)
        return current || text_id || UNLABELED if stanza.nil? || stanza == UNLABELED

        stanza[BOOK_HEAD] || current || text_id
      end

      def div_blocks(div, stanza)
        corresp = div["corresp"]
        geldner = geldner_refs(corresp)
        same_as = div["sameAs"]
        div.xpath("./ab").map do |ab|
          upstream = ab.attribute_with_ns("lang", XML_NS)&.value
          speakers = ab.xpath(".//note").map { |note| squeeze(note.text) }.reject(&:empty?)
          Block.new(
            stanza: stanza, id: attr_id(ab), language: LANGUAGES.fetch(upstream, DEFAULT_LANGUAGE),
            upstream_language: upstream, type: ab["type"], n: ab["n"], corresp: ab["corresp"],
            quote: ab["quote"], text: squeeze(block_text(ab)), speakers: speakers,
            geldner: geldner, stanza_corresp: corresp, same_as: same_as
          )
        end
      end

      # "#GY28.1 #GY28.2", "#GNy1.1 = NyXwarInd0.1", "#HomastP2.1, #GY24.1"
      # → the Geldner citations as "<book> <numbers>", in order, unique.
      def geldner_refs(corresp)
        return [] if corresp.nil?

        corresp.split(/[\s,=]+/).filter_map do |token|
          match = GELDNER.match(token) or next
          "#{match[1]} #{match[2]}"
        end.uniq
      end

      # Text nodes as written; <note> (the speaker) and line breaks become a
      # space; <l> verse lines keep a space either side; phrase elements
      # (<hi>, <w>, <foreign>, <quote>, <span>) join their neighbours as
      # written — the conjecture mark "+" sits against its word.
      def block_text(node)
        node.children.map do |child|
          next child.text if child.text?
          next "" unless child.element?
          next " " if SKIP_TEXT.include?(child.name) || BREAKS.include?(child.name)

          child.name == "l" ? " #{block_text(child)} " : block_text(child)
        end.join
      end

      def squeeze(text)
        Nabu::Normalize.nfc(text.to_s.gsub(/\s+/, " ").strip)
      end

      def attr_id(node) = node.attribute_with_ns("id", XML_NS)&.value
    end
  end
end
