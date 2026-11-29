# frozen_string_literal: true

require_relative "epidoc_inscription_parser"
require_relative "../pleiades"

module Nabu
  module Adapters
    # The Ashmolean Latin Inscriptions (AshLI) header dialect of the
    # epidoc-inscription family: the Latin inscriptions of the Ashmolean
    # Museum, Oxford, edited by Alison E. Cooley (University of Warwick;
    # Zenodo 10.5281/zenodo.3634973).
    #
    # == Identity
    #
    # The FILE name is the id (urn:nabu:ashli:<basename, downcased>, e.g.
    # an_1960_1118): it matches each record's own idno[@type="URI"]
    # (latininscriptions.ashmus.ox.ac.uk/xml/AN_1960_1118.xml), while the
    # in-file idno[@type="filename"] spells the accession number
    # ("AN1960.1118.xml").
    #
    # == Language (a measured exception)
    #
    # Every edition div says xml:lang="Latn" (470 of 470) — a script code
    # in the language slot; the collection IS Latin inscriptions, so the
    # tag reads as lat (the only repair, keyed on this one measured value);
    # the two Greek textparts keep grc.
    #
    # == Header → metadata
    #
    # - date: origin/origDate, plain notBefore/notAfter (457 records) or
    #   the -custom ISO twins (8, "0114-01-01").
    # - place: origin/origPlace/placeName — the place of origin or
    #   manufacture ("ancient", its Pleiades URL as "ref" + bare
    #   "pleiades"); the provenance[@type="found"] placeName rides
    #   "findspot" (+ "findspot_pleiades") beside it — a samian cup made at
    #   La Graufesenque and found in London keeps both.
    # - facets: object_type / material (the EAGLE vocabulary URL as raw on
    #   every term), execution (rs[@type="execution"], @key raw). No genre
    #   field exists in the records — the kind posture says so.
    # - ids: idno TM (when filled) → tm edge, localID, the record URI,
    #   altIdentifier "AshLI <n>" → "ashli_number".
    class AshliEpidocParser < EpidocInscriptionParser
      LANGUAGE_REPAIRS = { "Latn" => "lat" }.freeze

      private

      def normalize_language(tag)
        LANGUAGE_REPAIRS.fetch(tag.to_s.strip) { super }
      end

      # AshLI's translation divs are English (462 tagged en; 6 untagged
      # beside no other language).
      def translation_divs(doc)
        doc.xpath("//body//div[@type='translation'][p]").filter_map do |div|
          language = div["lang"].to_s.strip.empty? ? "eng" : normalize_language(div["lang"])
          [language, div] if TRANSLATION_SUFFIXES.key?(language)
        end
      end

      def header_metadata(doc)
        result = {}
        facets = build_facets(doc)
        result["facets"] = facets unless facets.empty?
        date = date_from(doc.at_xpath("//origin/origDate"))
        result["date"] = date unless date.empty?
        place = places(doc)
        result["place"] = place unless place.empty?
        identifiers(doc, result)
        result
      end

      def build_facets(doc)
        facets = {}
        { "object_type" => "//physDesc//objectType", "material" => "//physDesc//material" }.each do |key, xpath|
          entry = facet(doc.at_xpath(xpath))
          facets[key] = entry if entry
        end
        execution = doc.at_xpath("//layoutDesc//rs[@type='execution']")
        entry = facet(execution, raw: execution&.[]("key"))
        facets["execution"] = entry if entry
        facets
      end

      def places(doc)
        result = {}
        origin = doc.at_xpath("//origin/origPlace/placeName")
        found = doc.at_xpath("//provenance[@type='found']//placeName")
        { "ancient" => origin, "findspot" => found }.each do |key, node|
          name = presence(node&.text)
          next if name.nil?

          result[key] = name
          ref = presence(node["ref"])
          id = Nabu::Pleiades.ref_id(ref)
          if key == "ancient"
            result["ref"] = ref if ref
            result["pleiades"] = id if id
          elsif id
            result["findspot_pleiades"] = id
          end
        end
        result
      end

      def identifiers(doc, result)
        { "tm" => "TM", "local_id" => "localID", "uri" => "URI" }.each do |key, type|
          value = presence(doc.at_xpath("//publicationStmt/idno[@type='#{type}']")&.text)
          result[key] = value if value
        end
        number = presence(doc.at_xpath("//msIdentifier/altIdentifier/idno")&.text)
        result["ashli_number"] = number if number
        result["related"] = ["tm:#{result['tm']}"] if result["tm"]&.match?(/\A\d+\z/)
      end
    end
  end
end
