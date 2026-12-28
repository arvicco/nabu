# frozen_string_literal: true

require_relative "epidoc_inscription_parser"
require_relative "source_read"
require_relative "../pleiades"
require_relative "../timeline"

module Nabu
  module Adapters
    # The IOSPE header dialect of the epidoc-inscription family: Ancient
    # Inscriptions of the Northern Black Sea, third edition (King's
    # College London with the Institute for the History of Material
    # Culture, St Petersburg). The edition walk and the translation lane
    # are the family's; what differs is a header written in parallel
    # Russian / English (and, for the Berezan graffiti, Ukrainian) <seg>s
    # and places resolved through two authority lists beside the records.
    #
    # == Header → metadata (censused over all 1,605 records, 2026-12-28)
    #
    # - title: the English <title> (every record carries one; the first
    #   title is Russian).
    # - date: every origin/origDate (the record's own and each msPart's)
    #   → the ENVELOPE (earliest notBefore, latest notAfter); raw = the
    #   English <seg>, evidence/precision/cert as written. 546 records
    #   (535 of the Berezan graffiti) carry notBefore="0001"
    #   notAfter="0001" — the template's placeholder, contradicted by the
    #   editor's own prose ("IV century B.C.E."): those bounds are DROPPED
    #   and the English prose is read instead (ProseDate — centuries,
    #   halves, quarters, year spans, "ca.", "no later than"), marked
    #   "basis" => "prose" (457 records). Period names ("Archaic",
    #   "Classical period") and "uncertain date" mint no bounds: the raw
    #   rides alone. Dated in all: 1,508 of 1,605.
    # - place: "ancient" = the origPlace's English seg (else the seg
    #   beside an empty origPlace — the Berezan shape), its authority id
    #   → the Pleiades id of alists/origPlace.xml; "modern" = the English
    #   ancientFindspot placeName, its findspot.xml entry → the GeoNames
    #   URL (and the Pleiades id when the origin place carries none). The
    #   authority refs ride verbatim ("ancient_ref"/"modern_ref"). Berezan
    #   (origPlace p066, findspot "berezan") has no authority entry
    #   upstream, and some entries carry an empty Pleiades idno: Pleiades
    #   lands on 886 records, GeoNames on 951, a named place on 1,604.
    # - facets: genre = every msContents summary's English seg (trailing
    #   full stop dropped; several msParts joined "; "), raw = its
    #   document-search.xml ref; material and object_type = the English
    #   term with the Russian twin's vocabulary ref as raw; execution =
    #   the rs[@type="execution"] vocabulary id.
    # - "editors": the titleStmt editors' English names (the credit).
    # - concordance ids ride as written (no held target): PE, IM2015,
    #   AYV2012-number, AI2015.
    #
    # == Translations
    #
    # English, Russian and Ukrainian (-en/-ru/-uk siblings, the family's
    # lane). IOSPE nests a translation's paragraphs in textpart divs when
    # the edition has textparts (30 records), so paragraphs are read at
    # any depth below the translation div; a div whose only prose sits in
    # a <note> (6) mints nothing.
    class IospeEpidocParser < EpidocInscriptionParser
      AUTHORITY_DIR = File.join("..", "alists")
      PLACEHOLDER_YEAR = "0001"

      IDNO_KEYS = { "PE" => "pe", "IM2015" => "im2015", "AYV2012-number" => "ayv2012", "AI2015" => "ai2015",
                    "AI2016" => "ai2016" }.freeze

      def parse(path, urn:)
        @authority = authority_for(path)
        super
      end

      private

      def title_of(doc)
        presence(doc.at_xpath("//titleStmt/title[@lang='en']")&.text) || super
      end

      def header_metadata(doc)
        result = {}
        facets = build_facets(doc)
        result["facets"] = facets unless facets.empty?
        date = envelope(doc.xpath("//origin/origDate"))
        result["date"] = date unless date.empty?
        place = place_of(doc)
        result["place"] = place unless place.empty?
        editors = doc.xpath("//titleStmt/editor/persName[@lang='en']").filter_map do |name|
          presence(name.xpath(".//text()").map(&:text).join(" "))
        end.uniq
        result["editors"] = editors unless editors.empty?
        IDNO_KEYS.each do |type, key|
          value = presence(doc.at_xpath("//publicationStmt/idno[@type='#{type}']")&.text)
          result[key] = value if value
        end
        result
      end

      # -- facets --------------------------------------------------------------

      def build_facets(doc)
        facets = {}
        genre = genre_facet(doc)
        facets["genre"] = genre if genre
        { "material" => "material", "object_type" => "objectType" }.each do |key, name|
          english = doc.at_xpath("//physDesc//#{name}[@lang='en']")
          vocabulary = doc.xpath("//physDesc//#{name}[@ref]").map { |node| node["ref"] }
                                                             .find { |ref| ref.include?(".xml#") }
          entry = facet(english, value: english && strip_stop(english.text), raw: vocabulary)
          facets[key] = entry if entry
        end
        execution = doc.at_xpath("//rs[@type='execution'][@ref]")&.[]("ref").to_s.split("#").last
        facets["execution"] = { "value" => execution } if presence(execution)
        facets
      end

      def genre_facet(doc)
        summaries = doc.xpath("//msContents/summary")
        values = summaries.filter_map { |summary| strip_stop(summary.at_xpath("seg[@lang='en']")&.text) }.uniq
        return nil if values.empty?

        entry = { "value" => values.join("; ") }
        refs = summaries.filter_map { |summary| summary["corresp"] }.grep(/document-search\.xml#doc\d/).uniq
        entry["raw"] = refs.join(" ") unless refs.empty?
        entry
      end

      def strip_stop(text)
        presence(text)&.sub(/\s*\.\z/, "")&.then { |value| value.empty? ? nil : value }
      end

      # -- dates ---------------------------------------------------------------

      # The envelope over every origDate (class note); a placeholder pair
      # gives way to the English prose.
      def envelope(nodes)
        dates = nodes.map { |node| iospe_date(node) }.reject(&:empty?)
        return {} if dates.empty?

        result = dates.first.dup
        befores = dates.filter_map { |date| date["not_before"] }
        afters = dates.filter_map { |date| date["not_after"] }
        result.delete("not_before")
        result.delete("not_after")
        result["not_before"] = befores.min unless befores.empty?
        result["not_after"] = afters.max unless afters.empty?
        result["basis"] = "prose" if dates.any? { |date| date["basis"] == "prose" }
        result
      end

      def iospe_date(node)
        english = presence(node.at_xpath("seg[@lang='en']")&.text)
        placeholder = node["notBefore"] == PLACEHOLDER_YEAR && node["notAfter"] == PLACEHOLDER_YEAR
        result = placeholder ? {} : date_from(node).except("raw")
        raw = english || presence(node.at_xpath("seg")&.text)
        result["raw"] = raw if raw
        return result unless placeholder

        result["evidence"] = presence(node["evidence"]) if presence(node["evidence"])
        bounds = ProseDate.read(english.to_s)
        return result if bounds.nil?

        result.merge("not_before" => bounds[0], "not_after" => bounds[1], "basis" => "prose").compact
      end

      # -- places --------------------------------------------------------------

      def place_of(doc)
        origin = doc.at_xpath("//origin/origPlace")
        ancient = origin && (presence(origin.at_xpath("seg[@lang='en']")&.text) ||
                             presence(origin.at_xpath("following-sibling::seg[@lang='en'][1]")&.text))
        ancient_ref = presence(origin&.[]("ref"))
        found = doc.xpath("//provenance[@type='found']")
        modern = found.xpath("seg[@lang='en']//placeName[@type='ancientFindspot']").first
        modern_ref = presence(found.xpath(".//placeName[@type='ancientFindspot'][@ref]").first&.[]("ref"))
        result = {}
        { "ancient" => strip_stop(ancient), "ancient_ref" => ancient_ref,
          "modern" => strip_stop(modern&.text), "modern_ref" => modern_ref }.each do |key, value|
          result[key] = value if value
        end
        gazetteer_ids(result, ancient_ref, modern_ref)
        result
      end

      def gazetteer_ids(result, ancient_ref, modern_ref)
        origin = @authority.fetch(:orig_place, {})[fragment(ancient_ref)] || {}
        findspot = @authority.fetch(:findspot, {})[fragment(modern_ref)] || {}
        pleiades = Nabu::Pleiades.ref_id(origin[:pleiades]) || Nabu::Pleiades.ref_id(findspot[:pleiades])
        result["pleiades"] = pleiades if pleiades
        result["geonames"] = findspot[:geonames] if findspot[:geonames]
      end

      def fragment(ref) = ref.to_s.split("#", 2).last.to_s.strip

      # The two authority lists beside the record directory, read once per
      # directory: { orig_place: { id => {pleiades:} }, findspot: { id =>
      # {pleiades:, geonames:} } }. Absent lists → no ids (names still ride).
      def authority_for(path)
        @authorities ||= {}
        dir = File.expand_path(AUTHORITY_DIR, File.dirname(path))
        @authorities[dir] ||= {
          orig_place: places(File.join(dir, "origPlace.xml")),
          findspot: places(File.join(dir, "findspot.xml"))
        }
      end

      def places(file)
        return {} unless File.file?(file)

        doc = Nokogiri::XML(SourceRead.utf8_file(file, label: "IOSPE authority list"))
        doc.remove_namespaces!
        doc.xpath("//place[@id]").to_h do |place|
          [place["id"].strip, { pleiades: presence(place.at_xpath("idno[@type='pleiades']")&.text),
                                geonames: presence(place.at_xpath("idno[@type='geonames']")&.text) }.compact]
        end
      end

      # -- translations --------------------------------------------------------

      def translation_divs(doc)
        doc.xpath("//body//div[@type='translation'][.//p]").filter_map do |div|
          language = normalize_language(div.xpath("ancestor-or-self::*[@lang][1]").first&.[]("lang"))
          [language, div] if TRANSLATION_SUFFIXES.key?(language)
        end
      end

      def translation_pairs(doc, anchor_suffix:)
        pairs = {}
        translation_divs(doc).each do |language, div|
          div.xpath(".//p[not(ancestor::note)]").each do |paragraph|
            text = presence(paragraph.text)
            next if text.nil?

            list = (pairs[language] ||= [])
            list << ["p#{list.size + 1}", text, list.empty? ? anchor_suffix : nil]
          end
        end
        pairs
      end

      # The English date prose of the placeholder records → [not_before,
      # not_after] signed years, or nil. Deliberately coarse: "early"/"late"
      # keep the whole century; halves and quarters narrow it.
      module ProseDate
        ROMAN = { "I" => 1, "V" => 5, "X" => 10 }.freeze
        ORDINALS = { "1st" => 1, "2nd" => 2, "3rd" => 3, "4th" => 4 }.freeze
        ERA_BCE = /\bB\.?\s?C\.?\s?E?\b|\bBCE\b/i
        ERA_CE = /\bC\.?\s?E\.?\b|\bCE\b/
        CENTURY_SIDE = /(?:(?<ord>1st|2nd|3rd|4th)\s+(?<part>half|quarter)\s+(?:of\s+)?)?(?:early\s+|late\s+)?
                        \b(?<roman>[IVX]+)(?:th)?\b(?:\s*\(\?\))?/x

        module_function

        def read(text)
          prose = text.gsub(/\s+/, " ").strip
          return nil unless prose.match?(ERA_BCE) || prose.match?(ERA_CE)

          bce = prose.match?(ERA_BCE)
          sign = bce ? -1 : 1
          bounds = prose.match?(/centur|cent\b/i) ? centuries(prose, bce) : years(prose, sign)
          return nil if bounds.nil?

          lo, hi = bounds
          if prose.match?(/\A(?:no later than|not later than)\b/i)
            [nil, hi]
          elsif prose.match?(/\A(?:not|non) before\b/i)
            [lo, nil]
          else
            [lo, hi]
          end
        end

        def centuries(prose, bce)
          sides = prose.scan(/#{CENTURY_SIDE.source}/x).map { |ord, part, roman| [ord, part, roman] }
          sides = sides.select { |(_, _, roman)| roman.match?(/\A[IVX]+\z/) }
          return nil if sides.empty? || sides.size > 2

          spans = sides.map { |ord, part, roman| century_span(ord, part, roman_value(roman), bce) }
          return nil if spans.any?(&:nil?)

          [spans.map(&:first).min, spans.map(&:last).max]
        end

        def century_span(ord, part, number, bce)
          return nil if number.nil? || number.zero? || number > 21

          lo, hi = Nabu::Timeline.century_bounds(bce ? -number : number)
          return [lo, hi] if part.nil?

          pieces = part == "half" ? 2 : 4
          index = ORDINALS.fetch(ord)
          return nil if index > pieces

          width = 100 / pieces
          start = lo + ((index - 1) * width)
          [start, start + width - 1]
        end

        def roman_value(roman)
          values = roman.chars.map { |char| ROMAN.fetch(char) }
          values.each_with_index.sum { |value, i| values[i + 1] && values[i + 1] > value ? -value : value }
        end

        def years(prose, sign)
          numbers = prose.scan(/\b\d{2,4}\b/).map(&:to_i)
          return nil if numbers.empty? || numbers.size > 2

          signed = numbers.map { |year| sign * year }
          signed.minmax
        end
      end
      private_constant :ProseDate
    end
  end
end
