# frozen_string_literal: true

require "nokogiri"

require_relative "../betacode"
require_relative "../normalize"
require_relative "named_entities"

module Nabu
  module Adapters
    # The refwork-tei parser family: Perseus's TEI encyclopaedic
    # dictionaries — William Smith's Dictionary of Greek and Roman
    # Antiquities (1890), Dictionary of Greek and Roman Geography (1854)
    # and Dictionary of Greek and Roman Biography and Mythology (1848) in
    # PerseusDL/canonical-pdlrefwk. One article = one <div> marked
    # type="entry" (Antiquities, Geography) or subtype="entry"
    # (Biography), keyed by its xml:id and headed by its <head>.
    #
    # The files run to 23–35 MB: the whole file is read as a string
    # (entity resolution needs the text — NamedEntities: the Antiquities
    # and Geography use HTML/ISO entity names with no DOCTYPE, and the
    # Antiquities opens with a stray run of <!ENTITY> declarations no XML
    # parser accepts), then streamed with Nokogiri::XML::Reader and
    # DOM-parsed one article at a time — never a whole-file DOM.
    #
    # == Nested articles (+nested:+)
    #
    # An entry <div> can hold further entry <div>s. In the Biography the
    # inner ones are persons of the outer name (the outer article is the
    # family/homonym preface: "Antipater, the name of at least two
    # PHYSICIANS", then Antipater 1 and 2) — :split emits each as its own
    # entry and the outer body keeps only its own text. In the
    # Antiquities they are numbered senses ("ARENA … 1. Sand.") — :fold
    # keeps them in the outer article and emits no inner entry. Other
    # inner divisions (Geography's subentry places, the Biography's
    # work lists, the Antiquities' law sections) are never entries.
    #
    # == What one article yields (Nabu::DictionaryEntry)
    #
    # - entry_id: the xml:id ("aediles-cn", "antipater-bio-13a"),
    #   key_raw the same id.
    # - headword: the <head> text as printed ("AEDI´LES", "Anti'pater"),
    #   Greek decoded; headword_folded drops the print's stress marks
    #   (´ and ') before the fold, so "aediles"/"Antipater" find it.
    # - gloss: nil — an encyclopaedia article has no gloss line.
    # - body: the article as plain text, one line per paragraph, list
    #   item, verse line and table row; Greek marked xml:lang="greek" is
    #   betacode in the Antiquities and Geography and is decoded
    #   (Nabu::Betacode); the Biography's xml:lang="grc" is Unicode.
    # - crossrefs: one per <ref target> that names another article (the
    #   bracketed "[See ABIGEI]" pointers) — kind "see", resolved by id
    #   (target_id). The contributor refs (target="author.W.W") are not
    #   pointers.
    # - citations: none. Every <bibl n="Hdt. 8.33"> carries a Perseus
    #   print abbreviation, not a CTS urn, so — the lexicon-tei rule —
    #   it mints no row and reads in the body (declared coarse).
    # - annotations: authors (the byline contributor initials, "W.W",
    #   "L.S"), and in the Biography years — the article's
    #   <date when-custom> values that are plain signed years.
    class RefworkTeiParser
      ENTRY_MARK = "entry"
      STRESS_MARKS = "´'"
      LINE_ELEMENTS = %w[p item l row head].freeze
      READER_OPTIONS = Nokogiri::XML::ParseOptions.new.nowarning

      def initialize(language:, nested: :split)
        raise ArgumentError, "nested must be :split or :fold" unless %i[split fold].include?(nested)

        @language = language
        @nested = nested
      end

      def entries(path)
        raw, declared = NamedEntities.strip_declarations(SourceRead.utf8_file(path, label: "refwork-tei"))
        xml = NamedEntities.resolve(raw, declared: declared)
        collected = []
        skip = 0
        Nokogiri::XML::Reader(xml, path, nil, READER_OPTIONS).each do |node|
          next unless entry_node?(node)
          next skip -= 1 if skip.positive?

          elem = dom(node)
          inner = elem.xpath(".//div[@type='#{ENTRY_MARK}' or @subtype='#{ENTRY_MARK}']")
          if @nested == :fold
            skip = inner.size
          else
            inner.each(&:remove)
          end
          collected << build_entry(elem)
        end
        collected
      rescue Nokogiri::XML::SyntaxError => e
        raise Nabu::ParseError, "refwork-tei: malformed XML in #{path}: #{e.message}"
      end

      private

      def entry_node?(node)
        node.node_type == Nokogiri::XML::Reader::TYPE_ELEMENT && node.local_name == "div" &&
          (node.attribute("type") == ENTRY_MARK || node.attribute("subtype") == ENTRY_MARK)
      end

      def dom(node)
        doc = Nokogiri::XML(node.outer_xml)
        doc.remove_namespaces!
        doc.root
      end

      def build_entry(elem)
        id = elem["id"]
        raise Nabu::ParseError, "refwork-tei: entry div without xml:id" if id.nil? || id.strip.empty?

        head = elem.at_xpath("./head")
        headword = head ? linear(head) : id
        raise Nabu::ParseError, "refwork-tei: #{id}: empty <head>" if headword.empty?

        Nabu::DictionaryEntry.new(
          entry_id: id, key_raw: id, language: @language,
          headword: headword, headword_folded: fold(headword),
          body: linear(elem), crossrefs: crossrefs(elem), annotations: annotations(elem)
        )
      end

      def fold(headword)
        Nabu::Normalize.search_form(headword.delete(STRESS_MARKS), language: @language)
      end

      # -- text --------------------------------------------------------------------

      def linear(node)
        buffer = +""
        walk(node, buffer, greek: false)
        Nabu::Normalize.nfc(buffer.gsub(/[ \t]+/, " ").gsub(/ *\n */, "\n").gsub(/\n+/, "\n").strip)
      end

      def walk(node, buffer, greek:)
        node.children.each do |child|
          if child.text?
            text = child.text.gsub(/\s+/, " ")
            buffer << (greek ? Betacode.decode(text) : text)
          elsif child.element?
            buffer << "\n" if LINE_ELEMENTS.include?(child.name)
            buffer << " " if child.name == "cell"
            walk(child, buffer, greek: greek_scope(child, greek))
            buffer << "\n" if LINE_ELEMENTS.include?(child.name)
          end
        end
      end

      # Betacode is the "greek" language value; "grc" (the Biography) is
      # already Unicode; any other language attribute ends the scope.
      def greek_scope(child, greek)
        lang = child["lang"]
        return greek if lang.nil?

        lang == "greek"
      end

      # -- edges / annotations -------------------------------------------------------

      def crossrefs(elem)
        elem.xpath(".//ref[@target]").filter_map do |ref|
          target_id = ref["target"].strip
          next if target_id.empty? || target_id.start_with?("author.")

          label = linear(ref)
          label = target_id if label.empty?
          Nabu::DictionaryCrossref.new(kind: "see", label: label, target: label, target_id: target_id)
        end.uniq(&:target_id)
      end

      def annotations(elem)
        out = {}
        authors = elem.xpath(".//byline//ref[starts-with(@target, 'author.')]")
                      .map { |ref| ref["target"].delete_prefix("author.") }.uniq
        out["authors"] = authors unless authors.empty?
        years = elem.xpath(".//date[@when-custom]").map { |date| date["when-custom"].strip }
                                                   .grep(/\A-?\d+\z/).map { |year| Integer(year, 10) }.uniq
        out["years"] = years unless years.empty?
        out
      end
    end
  end
end
