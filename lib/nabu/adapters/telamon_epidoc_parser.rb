# frozen_string_literal: true

require_relative "epidoc_inscription_parser"
require_relative "source_read"
require_relative "../pleiades"

module Nabu
  module Adapters
    # The Telamon header dialect of the epidoc-inscription family: the
    # ancient Greek inscriptions of Bulgaria as the Telamon project (Sofia
    # University) re-encoded them from Georgi Mihailov's Inscriptiones
    # Graecae in Bulgaria repertae (IGBulg). The edition walk is the
    # family's; what differs is a header written in parallel Bulgarian /
    # English <seg>s (the IOSPE shape with bg for ru), places resolved
    # through two authority lists beside the records, and translations
    # written as a bg/en <seg> pair inside one <p>.
    #
    # == Identity
    #
    # Record id = "igbulg-" + the IGBulg number, four digits (the file
    # name's volume prefix and its _new working suffix dropped:
    # III_1090_new.xml → igbulg-1090, III_1401bis_new.xml →
    # igbulg-1401bis) — the numbering runs on across the volumes, and the
    # project's site names the records IGBulg_<nnnn> the same way.
    #
    # == Header → metadata (censused over all 174 files, 2027-01-01)
    #
    # - title: the English <title> (every record has one; the first is
    #   Bulgarian).
    # - date: origin/origDate notBefore/notAfter, @when or atLeast/atMost
    #   (the family's reading) on 49 records; raw = the English <seg>
    #   ("175 - 180 AD"), cert/evidence as written. One more states its
    #   year only in that seg ("222 AD", no bounds): a plain CE year or
    #   span is read from it, marked "basis" => "prose" — 50 dated, every
    #   one between 99 and 400 CE. 122 records leave the template's origDate
    #   empty (one writes "unknown") — undated, said plainly (the editors'
    #   commentary prose is not read for dates).
    # - place: "ancient" = the origin place — the English name of its
    #   origloc.xml entry, else the record's own English origPlace seg
    #   (Philippopolis, Augusta Traiana …; 84 records leave the ref empty);
    #   "modern" = the English ancientFindspot placeName (the modern
    #   village or town: Plovdiv, Gostilica …), its findsp.xml id as
    #   "modern_ref"; the findsp.xml entry gives the GeoNames URL and the
    #   Pleiades id. The authority refs ride verbatim.
    # - facets: genre = the msContents summary's English seg (trailing
    #   full stop dropped), raw = its document-type.xml id; material and
    #   object_type = the English term, raw = the Bulgarian twin's
    #   vocabulary ref.
    # - "editors": the titleStmt editors' English names (the credit);
    #   "inventory": the museum and inventory number (English
    #   altIdentifier) when the record gives a real one.
    #
    # == Translations
    #
    # 61 records translate the text (61 into Bulgarian, 60 into English):
    # all but one write one <p> holding a bg and an en <seg>; III.1140 has
    # two translation divs each with its own xml:lang. Both shapes are read
    # — each seg (or the div's paragraph) to its own language. The records
    # whose translation div holds only the commented-out template mint
    # nothing.
    class TelamonEpidocParser < EpidocInscriptionParser
      AUTHORITY_DIR = File.join("..", "authority")

      # The modern translation languages Telamon serves (ISO 639-3 → urn
      # suffix): the family's list plus Bulgarian.
      SUFFIXES = TRANSLATION_SUFFIXES.merge("bul" => "bg").freeze

      # III_1090_new.xml → "1090"; III_1401bis_new.xml → "1401bis".
      FILE_NUMBER = /\A[IVX]+_(?<number>\d+)(?<suffix>[a-z]*)(?:_new|_test)?\.xml\z/

      # An origDate with no bounds whose English prose is a plain CE year or
      # span ("222 AD", "198 - 211 A.D.") — one record at the census.
      PROSE_YEARS = /\A(?<from>\d{1,4})(?:\s*-\s*(?<to>\d{1,4}))?\s*A\.?D\.?\z/

      def self.record_id(path)
        match = FILE_NUMBER.match(File.basename(path))
        return File.basename(path, ".xml").downcase if match.nil?

        "igbulg-#{match[:number].rjust(4, '0')}#{match[:suffix]}"
      end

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
        date = origin_date(doc.at_xpath("//origin/origDate"))
        result["date"] = date unless date.empty?
        place = place_of(doc)
        result["place"] = place unless place.empty?
        editors = doc.xpath("//titleStmt/editor/persName[@lang='en']").filter_map { |name| presence(name.text) }
        result["editors"] = editors unless editors.empty?
        inventory = inventory_of(doc)
        result["inventory"] = inventory if inventory
        result
      end

      def build_facets(doc)
        facets = {}
        summary = doc.at_xpath("//msContents/summary")
        genre = facet(nil, value: strip_stop(summary&.at_xpath("seg[@lang='en']")&.text),
                           raw: summary&.[]("corresp").to_s.split("#", 2)[1])
        facets["genre"] = genre if genre
        { "material" => "material", "object_type" => "objectType" }.each do |key, element|
          english = doc.at_xpath("//physDesc//#{element}[@lang='en']")
          native = doc.at_xpath("//physDesc//#{element}[@lang='bg']")
          entry = facet(nil, value: english&.text, raw: native&.[]("ref"))
          facets[key] = entry if entry
        end
        facets
      end

      def origin_date(node)
        return {} if node.nil?

        result = date_from(node).except("raw")
        raw = presence(node.at_xpath("seg[@lang='en']")&.text)
        result["raw"] = raw if raw
        return result if result.key?("not_before") || result.key?("not_after")

        years = PROSE_YEARS.match(raw.to_s)
        return result if years.nil?

        result.merge("not_before" => years[:from].to_i, "not_after" => (years[:to] || years[:from]).to_i,
                     "basis" => "prose")
      end

      # -- places --------------------------------------------------------------

      def place_of(doc)
        origin = doc.at_xpath("//origin/origPlace")
        ancient_ref = presence(origin&.[]("ref"))
        ancient_entry = @authority.fetch(:origin, {})[fragment(ancient_ref)] || {}
        ancient = ancient_entry[:name] || presence(origin&.at_xpath("seg[@lang='en']")&.text)
        found = doc.at_xpath("//provenance[@type='found']")
        modern = found&.at_xpath("seg[@lang='en']//placeName[@type='ancientFindspot']")
        referenced = found&.at_xpath(".//placeName[@type='ancientFindspot'][@ref]")
        modern_ref = presence(referenced&.[]("ref"))
        result = {}
        { "ancient" => ancient, "ancient_ref" => (ancient_entry.empty? ? nil : ancient_ref),
          "modern" => strip_stop(modern&.text), "modern_ref" => (fragment(modern_ref).empty? ? nil : modern_ref) }
          .each { |key, value| result[key] = value if value }
        gazetteer_ids(result, ancient_entry, modern_ref)
        result
      end

      def gazetteer_ids(result, ancient_entry, modern_ref)
        findspot = @authority.fetch(:findspot, {})[fragment(modern_ref)] || {}
        pleiades = Nabu::Pleiades.ref_id(ancient_entry[:pleiades]) || Nabu::Pleiades.ref_id(findspot[:pleiades])
        result["pleiades"] = pleiades if pleiades
        result["geonames"] = findspot[:geonames] if findspot[:geonames]
      end

      def inventory_of(doc)
        alt = doc.at_xpath("//msIdentifier/altIdentifier[@lang='en']")
        repository = presence(alt&.at_xpath("repository")&.text)
        number = presence(alt&.at_xpath("idno")&.text)
        number = nil if number&.match?(/\A[-—–]\z/)
        repository = nil if repository&.match?(/\A[-—–]\z/)
        return nil if repository.nil? && number.nil?

        { "repository" => repository, "number" => number }.compact
      end

      def fragment(ref) = ref.to_s.split("#", 2)[1].to_s.strip

      def strip_stop(text)
        value = presence(text)
        value&.delete_suffix(".")
      end

      # The two authority lists beside the record directory, read once per
      # directory: { origin: { id => {name:, pleiades:} }, findspot: { id =>
      # {name:, pleiades:, geonames:} } }. Absent lists → no ids (names
      # still ride).
      def authority_for(path)
        @authorities ||= {}
        dir = File.expand_path(AUTHORITY_DIR, File.dirname(path))
        @authorities[dir] ||= { origin: places(File.join(dir, "origloc.xml")),
                                findspot: places(File.join(dir, "findsp.xml")) }
      end

      def places(file)
        return {} unless File.file?(file)

        doc = Nokogiri::XML(SourceRead.utf8_file(file, label: "Telamon authority list"))
        doc.remove_namespaces!
        doc.xpath("//place[@id]").to_h do |place|
          [place["id"].strip, { name: presence(place.at_xpath("placeName[@lang='en']")&.text),
                                pleiades: presence(place.at_xpath("idno[@type='pleiades']")&.text),
                                geonames: presence(place.at_xpath("idno[@type='geonames']")&.text) }.compact]
        end
      end

      # -- translations --------------------------------------------------------

      # Every paragraph of every translation div: its seg children each to
      # their own language, else the whole paragraph to the div's language.
      def translation_pairs(doc, anchor_suffix:)
        pairs = {}
        doc.xpath("//body//div[@type='translation']/p").each do |paragraph|
          pieces = paragraph.xpath("seg[@lang]")
          pieces = [paragraph] if pieces.empty?
          pieces.each do |piece|
            language = normalize_language(piece.xpath("ancestor-or-self::*[@lang][1]").first&.[]("lang"))
            text = presence(piece.text)
            next if text.nil? || !SUFFIXES.key?(language)

            list = (pairs[language] ||= [])
            list << ["p#{list.size + 1}", text, list.empty? ? anchor_suffix : nil]
          end
        end
        pairs
      end

      def normalize_language(tag)
        tag.to_s.strip == "bg" ? "bul" : super
      end
    end
  end
end
