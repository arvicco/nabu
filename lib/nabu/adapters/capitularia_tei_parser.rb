# frozen_string_literal: true

require "nokogiri"
require_relative "../normalize"
require_relative "../errors"

module Nabu
  module Adapters
    # The `capitularia-tei` parser family: the TEI of Capitularia, the
    # Cologne edition of the Frankish capitularies (cceh/capitularia). Three
    # file shapes, all TEI P5 in the TEI namespace:
    #
    # - the EDITION file (mss/bk-textzeuge.xml, "Boretius Krause
    #   Superstruktur"): the text of Boretius and Krause's MGH edition as one
    #   body of <milestone unit="capitulare" n="BK.<n>"/> markers, each
    #   followed by its <ab type="text|meta-text" xml:id="BK_TXT.<n>_<c>">
    #   chapters (plain text, no inner markup). Capitularies the project has
    #   commented out are XML comments and never read.
    # - a WITNESS file (mss/<siglum-id>.xml): a manuscript's description
    #   after Mordek (teiHeader msDesc, with origDate/origPlace in each
    #   head) and the project's transcription of the folios that carry
    #   capitularies: <cb n="<folio>"/> column breaks, milestones naming
    #   the capitulary, and one <ab> per chapter or rubric, xml:id
    #   "<file id>-<folio>-<n>", corresp "BK.<n>_<chapter>".
    # - a REGISTER file (capit/<period>/bk-nr-<nnn>.xml): the project's
    #   page on one capitulary — a German commentary, the names the editors
    #   gave it, and its dating by each authority (note type="date").
    #
    # The witness transcriptions are diplomatic. The reading text taken
    # here: an abbreviation's expansion (<choice> → <expan>; a bare <expan>
    # is the expanded letters, kept); additions kept and deletions dropped
    # (<subst>, <add>, <del>); the scribe's letters as written under <sic>;
    # editorial <note>s, <anchor>s, <metamark>s, <gap>s, <locus> and inner
    # span <milestone>s dropped; a line or column break is a space unless it
    # is marked break="no", where the word runs on.
    class CapitulariaTeiParser
      TEI_NS = "http://www.tei-c.org/ns/1.0"
      NS = { "t" => TEI_NS }.freeze

      # Elements whose content is never reading text.
      DROPPED = %w[note anchor metamark gap locus figure handShift milestone del].freeze
      BREAKS = %w[lb cb].freeze

      # One chapter or rubric of the edition or of a witness.
      Block = Data.define(:id, :type, :corresp, :capitulary, :folio, :text)
      # One capitulary of the edition: its BK id and its blocks.
      Capitulary = Data.define(:bk, :blocks)
      # A dating claim: signed years, nil when unstated.
      Dating = Data.define(:not_before, :not_after, :raw)

      def self.xml(content, path:)
        Nokogiri::XML(content) { |config| config.strict.nonet }
      rescue Nokogiri::XML::SyntaxError => e
        raise ParseError, "#{path}: #{e.message}"
      end

      # The edition's capitularies, in file order.
      def self.edition(doc)
        current = nil
        capitularies = []
        doc.xpath("//t:text/t:body/*", NS).each do |node|
          if node.name == "milestone" && node["unit"] == "capitulare"
            current = Capitulary.new(bk: node["n"].to_s.strip, blocks: [])
            capitularies << current
          elsif node.name == "ab" && current
            text = squeeze(node.text)
            next if text.empty?

            current.blocks << Block.new(id: xml_id(node), type: node["type"], corresp: node["corresp"],
                                        capitulary: current.bk, folio: nil, text: text)
          end
        end
        capitularies
      end

      # A witness's blocks, in file order, with the folio each one starts on
      # and the capitulary it belongs to.
      def self.witness_blocks(doc)
        folio = nil
        capitulary = nil
        blocks = []
        doc.xpath("//t:text/t:body//*[self::t:cb or self::t:ab or self::t:milestone[@unit='capitulare']]", NS)
           .each do |node|
          case node.name
          when "cb" then folio = node["n"]
          when "milestone" then capitulary = node["n"]
          when "ab"
            text = reading_text(node)
            next if text.empty?

            blocks << Block.new(id: xml_id(node),
                                type: node["type"], corresp: node["corresp"],
                                capitulary: corresp_capitulary(node["corresp"]) || capitulary, folio: folio, text: text)
          end
        end
        blocks
      end

      XML_NS = "http://www.w3.org/XML/1998/namespace"

      def self.xml_id(node) = node.attribute_with_ns("id", XML_NS)&.value

      # "BK.77_1" → "BK.77"; "Ansegis.1_inscriptio_c" → "Ansegis.1".
      def self.corresp_capitulary(corresp)
        first = corresp.to_s.split.first
        first&.match(/\A([A-Za-z]+\.[0-9A-Za-z]+)/)&.[](1)
      end

      # The reading text of one witness block (class comment).
      def self.reading_text(node)
        buffer = +""
        state = { join: false }
        walk(node, buffer, state)
        squeeze(buffer)
      end

      # Containers whose whitespace-only text is the file's indentation,
      # never a word space: "episcop<subst>\n <del>i</del>\n <add>orum</add>
      # \n</subst>" reads "episcoporum".
      LAYOUT_ONLY = %w[subst choice].freeze

      def self.walk(node, buffer, state)
        layout = LAYOUT_ONLY.include?(node.name)
        node.children.each do |child|
          next if layout && child.text? && child.text.strip.empty?

          if child.text?
            append(buffer, child.text, state)
          elsif child.element?
            element(child, buffer, state)
          end
        end
      end

      def self.element(child, buffer, state)
        name = child.name
        return if DROPPED.include?(name)
        return line_break(child, buffer, state) if BREAKS.include?(name)
        return append(buffer, " ", state) if name == "space"
        return walk(choice_reading(child), buffer, state) if name == "choice"

        walk(child, buffer, state)
      end

      def self.line_break(node, buffer, state)
        if node["break"].to_s.start_with?("no")
          buffer.rstrip!
          state[:join] = true
        else
          buffer << " "
        end
      end

      def self.append(buffer, text, state)
        if state[:join]
          text = text.lstrip
          return if text.empty?

          state[:join] = false
        end
        buffer << text
      end

      # The expansion of an abbreviation, a correction or regularization,
      # else the first reading.
      def self.choice_reading(choice)
        children = choice.element_children
        %w[expan corr reg].each do |name|
          found = children.find { |c| c.name == name }
          return found if found
        end
        children.first || choice
      end

      # The witness's shelfmark title and its description's fields.
      def self.witness_header(doc)
        ms = doc.at_xpath("//t:sourceDesc/t:msDesc", NS)
        ident = ms&.at_xpath("t:msIdentifier", NS)
        {
          "title" => squeeze(doc.at_xpath("//t:titleStmt/t:title[@type='main']", NS)&.text),
          "subtitle" => squeeze(doc.at_xpath("//t:titleStmt/t:title[@type='sub'][@xml:lang='eng']", NS)&.text),
          "settlement" => squeeze(ident&.at_xpath("t:settlement", NS)&.text),
          "repository" => squeeze(ident&.at_xpath("t:repository", NS)&.text),
          "idno" => squeeze(ident&.at_xpath("t:idno", NS)&.text),
          "siglum" => squeeze(ident&.at_xpath("t:altIdentifier[@type='siglum']/t:idno", NS)&.text),
          "heads" => ms ? ms.xpath(".//t:head", NS).to_a : []
        }
      end

      # The manuscript's copying date: the FIRST dated origDate of the first
      # head that carries one (Mordek's description states its own dating
      # first; later datings by other scholars ride the raw). A multi-part
      # manuscript (msPart heads) spans its parts' first datings.
      def self.witness_dating(heads)
        firsts = heads.filter_map { |head| head.xpath("t:origDate", NS).find { |d| bounds(d).any? } }
        return nil if firsts.empty?

        lows = firsts.filter_map { |d| bounds(d)[0] }
        highs = firsts.filter_map { |d| bounds(d)[1] }
        return nil if lows.empty? || highs.empty?

        raw = heads.flat_map { |head| head.xpath("t:origDate", NS).to_a }.map { |d| labelled(d) }.uniq.join("; ")
        Dating.new(not_before: lows.min, not_after: highs.max, raw: raw)
      end

      # The origin as the description states it: the first head's origPlace
      # texts, verbatim, joined; nil when none is given.
      def self.witness_place(heads)
        places = heads.flat_map { |head| head.xpath("t:origPlace", NS).to_a }.map { |p| squeeze(p.text) }
        places = places.reject(&:empty?).uniq
        places.empty? ? nil : places.join("; ")
      end

      # A register's dating: the envelope of every authority's date (the
      # earliest bound to the latest), each authority's label in the raw.
      def self.register_dating(doc)
        dates = doc.xpath("//t:note[@type='date']/t:date", NS).to_a
        lows = dates.filter_map { |d| bounds(d)[0] }
        highs = dates.filter_map { |d| bounds(d)[1] }
        return nil if lows.empty? || highs.empty?

        raw = dates.map { |d| d["resp"] ? "#{squeeze(d.text)} (#{d['resp']})" : squeeze(d.text) }.join("; ")
        Dating.new(not_before: lows.min, not_after: highs.max, raw: raw)
      end

      # The register's own heading: "BK Nr. 077: Capitulare Aquisgranense".
      def self.register_title(doc)
        head = doc.at_xpath("//t:text/t:body/t:div/t:head", NS)
        head ? squeeze(head.text) : nil
      end

      # [low, high] years of a date element: when for both, else
      # notBefore / notAfter (ISO "0813-09" → 813).
      def self.bounds(date)
        low = year(date["when"]) || year(date["notBefore"]) || year(date["from"])
        high = year(date["when"]) || year(date["notAfter"]) || year(date["to"])
        [low, high]
      end

      def self.year(value)
        match = value.to_s.strip.match(/\A(-?)(\d{3,4})(?:-|\z)/)
        return nil unless match

        number = Integer(match[2], 10)
        match[1] == "-" ? -number : number
      end

      def self.labelled(date)
        text = squeeze(date.text)
        date["resp"] ? "#{text} (#{date['resp']})" : text
      end

      def self.squeeze(text)
        return "" if text.nil?

        Normalize.nfc(text.gsub(/\s+/, " ").strip)
      end
    end
  end
end
