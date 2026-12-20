# frozen_string_literal: true

require "nokogiri"

module Nabu
  module Adapters
    # The "grammateus" parser family: the XML of the Online Critical
    # Pseudepigrapha (pseudepigrapha.org; its reader software is named
    # Grammateus), as its own DTD declares it (static/docs/grammateus.dtd):
    #
    #   book@filename @title @textStructure
    #     version@title @author @language @fragment          (1..n)
    #       divisions/division@label @delimiter               (the citation levels)
    #       manuscripts/ms@abbrev @language @show             (the witnesses)
    #         name, bibliography
    #       text/div@number (nested) / unit@id
    #         reading@option @mss                              (1..n per unit)
    #
    # A UNIT is one variation unit — a stretch of text (a phrase, often a
    # single word) where the witnesses are collated; each READING gives one
    # wording and names, in @mss, the witnesses that carry it (an empty
    # reading is an omission). Option "0" is the edition's base text — the
    # project's own reader shows it as "Base Text (Eclectic / Opt 0)". A REF
    # is the div path of a unit (chapter, verse): several units make one
    # verse, and the reader cites them by joining the div numbers with each
    # division's @delimiter (":" by default) — "1:2".
    #
    # A second, later dialect (the 2026 additions — Citharismus, Demetrius,
    # Justus …) writes <manuscript id name> for <ms>, @lang (an ISO code:
    # "lat", "grc", "eng") for @language, and option="base". Both dialects
    # parse to the same values; the parser keeps upstream's strings verbatim
    # (language names or codes as written, text unnormalized) and leaves
    # their interpretation to the adapter.
    #
    # Pure: XML string in, Book out. A root that is not <book> (the
    # project's TEI serializations) or malformed XML raises
    # Nabu::ParseError.
    class GrammateusParser
      Book = Data.define(:filename, :title, :text_structure, :versions)
      Division = Data.define(:label, :delimiter)
      Witness = Data.define(:abbrev, :name, :language, :show, :bibliography)
      Reading = Data.define(:option, :mss, :text, :linebreak, :indent)
      Unit = Data.define(:id, :path, :readings)

      Version = Data.define(:index, :title, :author, :language, :lang, :fragment, :divisions, :witnesses,
                            :units) do
        # The units grouped by ref (div path), in first-seen order.
        def refs = units.group_by(&:path)
      end

      # The reader's delimiter when a division declares none.
      DEFAULT_DELIMITER = ":"

      # The reader's ref for a unit outside any div.
      ROOT_REF = "1"

      def self.parse(xml, label:)
        doc = Nokogiri::XML(xml) { |config| config.strict.nonet }
        root = doc.root
        raise Nabu::ParseError, "#{label}: not a grammateus <book> (root <#{root&.name}>)" unless root&.name == "book"

        Book.new(filename: root["filename"].to_s.strip.delete_suffix(".xml"), title: root["title"].to_s.strip,
                 text_structure: blank(root["textStructure"]),
                 versions: root.xpath("version").each_with_index.map { |node, index| version(node, index) })
      rescue Nokogiri::XML::SyntaxError => e
        raise Nabu::ParseError, "#{label}: malformed XML (#{e.message})"
      end

      # The reader's citation of +path+ (class note).
      def self.ref_label(path, divisions)
        return ROOT_REF if path.empty?

        path.each_with_index.map do |number, level|
          last = level == path.size - 1
          last ? number : "#{number}#{divisions[level]&.delimiter || DEFAULT_DELIMITER}"
        end.join
      end

      def self.version(node, index)
        Version.new(index: index, title: node["title"].to_s.strip, author: blank(node["author"]),
                    language: blank(node["language"]), lang: blank(node["lang"]),
                    fragment: blank(node["fragment"]), divisions: divisions(node),
                    witnesses: node.xpath("manuscripts/ms | manuscripts/manuscript").map { |ms| witness(ms) },
                    units: node.xpath("text").flat_map { |text| units(text, []) })
      end

      # The units under +node+ in document order, each with its div path —
      # one walk down the tree (an ancestors-per-unit lookup is quadratic on
      # the 5,000-unit books).
      def self.units(node, path)
        node.element_children.flat_map do |child|
          case child.name
          when "div" then units(child, path + [child["number"].to_s.strip])
          when "unit" then [unit(child, path)]
          else units(child, path)
          end
        end
      end

      def self.divisions(node)
        node.xpath("divisions/division").map do |division|
          Division.new(label: blank(division["label"]) || blank(division["title"]),
                       delimiter: blank(division["delimiter"]))
        end
      end

      def self.witness(node)
        if node.name == "manuscript"
          return Witness.new(abbrev: node["id"].to_s.strip, name: blank(node["name"]), language: nil, show: true,
                             bibliography: nil)
        end

        Witness.new(abbrev: node["abbrev"].to_s.strip, name: squeeze(node.at_xpath("name")&.text),
                    language: blank(node["language"]), show: node["show"].to_s.strip != "no",
                    bibliography: squeeze(node.xpath("bibliography").map(&:text).join(" ")))
      end

      def self.unit(node, path)
        readings = node.element_children.select { |child| child.name == "reading" }.map do |reading|
          Reading.new(option: reading["option"].to_s.strip, mss: reading["mss"].to_s.split,
                      text: reading.text, linebreak: blank(reading["linebreak"]), indent: blank(reading["indent"]))
        end
        Unit.new(id: node["id"].to_s.strip, path: path, readings: readings)
      end

      def self.blank(value)
        value = value.to_s.strip
        value.empty? ? nil : value
      end

      def self.squeeze(text)
        text = text.to_s.gsub(/\s+/, " ").strip
        text.empty? ? nil : text
      end

      private_class_method :version, :divisions, :witness, :units, :unit, :blank, :squeeze
    end
  end
end
