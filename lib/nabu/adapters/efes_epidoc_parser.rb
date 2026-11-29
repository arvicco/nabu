# frozen_string_literal: true

require_relative "epidoc_inscription_parser"
require_relative "../pleiades"

module Nabu
  module Adapters
    # The EFES / InsLib header dialect of the epidoc-inscription family:
    # the two King's College London regional corpora published through
    # EFES — Inscriptions of Roman Cyrenaica (IRCyr2020) and Inscriptions
    # of Roman Tripolitania (IRT2021). Both descend from the same 2009
    # InsLib templates (Reynolds/Roueché/Bodard), so one header reader
    # serves both; only the urn prefix differs.
    #
    # == Header → metadata (censused over both corpora, 2026-11-29)
    #
    # - date: every origin/origDate (IRCyr 2,360 records, 16 with two or
    #   three) → the ENVELOPE (earliest notBefore, latest notAfter; a single
    #   @when, or EFES's atLeast/atMost, bound both ways); raw/cert/
    #   evidence/precision from the first.
    # - place: the findspot — provenance[@type="found"]'s placeName
    #   [@type="ancientFindspot"] (every record; name + its Society for
    #   Libyan Studies gazetteer URL as "ancient_ref") and the first
    #   monuList placeName ("monument"); profileDesc keywords give the
    #   modern findspot (+ its GeoNames URL as "geonames" — the MetadataDates
    #   ref lift), the ancientRegion ("region") and modernCountry
    #   ("country"). The 151 IRT ostraka merged from papyri.info also carry
    #   keyword ref[@type="pleiades"|"geonames"] targets → "pleiades" (bare
    #   digits) / "geonames". The SLS gazetteer is not a held gazetteer:
    #   its URLs ride verbatim and mint no namespace.
    # - facets: genre = the title's rs[@type="textType"] terms joined
    #   "; " (funerary, ephebic, dedication, christian…; IRCyr's one
    #   "textype" misspelling read too); material, object_type (EAGLE @ref
    #   as raw on IRT's newer records) and execution (rs[@type=
    #   "execution"], @key as raw).
    # - concordances: idno TM / EDH / hgv / ddb-hybrid / ircyr2012, plus
    #   the bibliography's own ptr-cited ids — EDH (edh/inschrift/HD…
    #   links), EDCS, PHI, TM. Edge targets: tm:, phi:, hgv:, and the
    #   catalog urns urn:nabu:edh:hd<6 digits> / urn:nabu:edcs:<digits>
    #   (provenance-distinct witnesses, never deduped).
    #
    # == Licence statements
    #
    # The record's own <availability> governs when present (CC BY 2.0 UK
    # on 2,111 IRCyr / 1,467 IRT records; CC BY 4.0 on IRT's 151 papyri.
    # info ostraka). An EMPTY availability (249 IRCyr records) carries no
    # statement of its own, so the publication's site licence governs —
    # CC BY-NC-SA 4.0 (the ircyr2020.inslib.kcl.ac.uk footer, read
    # 2026-11-29) → license_override "nc".
    class EfesEpidocParser < EpidocInscriptionParser
      CONCORDANCE_IDNOS = {
        "TM" => ["tm", ->(id) { "tm:#{id}" }],
        "EDH" => ["edh", ->(id) { "urn:nabu:edh:hd#{id}" }],
        "hgv" => ["hgv", ->(id) { "hgv:#{id}" }],
        "ddb-hybrid" => ["ddb_hybrid", nil],
        "ircyr2012" => ["ircyr2012", nil]
      }.freeze

      # bibliography ptr targets (case-folded) → [metadata key, edge builder].
      BIBLIOGRAPHY_IDS = {
        "edh" => ["edh", ->(id) { "urn:nabu:edh:hd#{id}" }],
        "edcs" => ["edcs", ->(id) { "urn:nabu:edcs:#{id}" }],
        "phi" => ["phi", ->(id) { "phi:#{id}" }],
        "tm" => ["tm", ->(id) { "tm:#{id}" }]
      }.freeze

      NC_LICENSE = "nc"

      def license_override(doc)
        statement = doc.at_xpath("//publicationStmt/availability")
        presence(statement&.text) ? nil : NC_LICENSE
      end

      private

      def header_metadata(doc)
        result = {}
        facets = build_facets(doc)
        result["facets"] = facets unless facets.empty?
        date = envelope(doc.xpath("//origin/origDate"))
        result["date"] = date unless date.empty?
        place = findspot(doc)
        result["place"] = place unless place.empty?
        concordances(doc, result)
        result
      end

      def build_facets(doc)
        facets = {}
        types = doc.xpath("//titleStmt/title//rs[@type='textType' or @type='textype']")
                   .filter_map { |rs| presence(rs.text) }.uniq
        facets["genre"] = { "value" => types.join("; ") } unless types.empty?
        { "material" => "//physDesc//material", "object_type" => "//physDesc//objectType" }.each do |key, xpath|
          entry = facet(doc.at_xpath(xpath))
          facets[key] = entry if entry
        end
        execution = doc.at_xpath("//layoutDesc//rs[@type='execution']")
        entry = facet(execution, raw: execution&.[]("key"))
        facets["execution"] = entry if entry
        facets
      end

      # The envelope over every origDate (class note).
      def envelope(nodes)
        dates = nodes.map { |node| date_from(node) }.reject(&:empty?)
        return {} if dates.empty?

        result = dates.first.dup
        befores = dates.filter_map { |date| date["not_before"] }
        afters = dates.filter_map { |date| date["not_after"] }
        result["not_before"] = befores.min unless befores.empty?
        result["not_after"] = afters.max unless afters.empty?
        result
      end

      def findspot(doc)
        found = doc.xpath("//provenance[@type='found']")
        ancient = found.xpath(".//placeName[@type='ancientFindspot']").first
        monument = found.xpath(".//placeName[@type='monuList']").first
        modern = doc.at_xpath("//keywords//placeName[@type='modernFindspot']")
        result = {}
        { "ancient" => ancient&.text, "monument" => monument&.text, "modern" => modern&.text,
          "region" => doc.at_xpath("//keywords//geogName[@type='ancientRegion']")&.text,
          "country" => doc.at_xpath("//keywords//geogName[@type='modernCountry']")&.text,
          "ancient_ref" => ancient&.[]("ref"), "modern_ref" => modern&.[]("ref") }.each do |key, value|
          folded = presence(value)
          result[key] = folded if folded
        end
        keyword_refs(doc, result)
        result
      end

      # The papyri.info-merged records' keyword ref targets, and the modern
      # findspot's GeoNames URL — the gazetteer ids MetadataDates lifts.
      def keyword_refs(doc, result)
        pleiades = doc.at_xpath("//keywords//ref[@type='pleiades']")&.[]("target")
        id = Nabu::Pleiades.ref_id(pleiades)
        result["pleiades"] = id if id
        geonames = doc.at_xpath("//keywords//ref[@type='geonames']")&.[]("target") || result["modern_ref"]
        result["geonames"] = geonames if geonames&.include?("geonames.org")
      end

      def concordances(doc, result)
        related = []
        CONCORDANCE_IDNOS.each do |type, (key, target)|
          value = presence(doc.at_xpath("//publicationStmt/idno[@type='#{type}']")&.text)
          next if value.nil?

          value = value.delete_prefix("HD") if type == "EDH" # the bibliography's bare-digit spelling
          result[key] = value
          related << target.call(value) if target
        end
        bibliography_ids(doc).each do |key, ids|
          builder = BIBLIOGRAPHY_IDS.fetch(key).last
          known = Array(result[key])
          ids.each { |id| related << builder.call(id) }
          result[key] = (known + ids).uniq.then { |all| all.size == 1 ? all.first : all }
        end
        result["related"] = related.uniq unless related.empty?
      end

      # { "edh" => ["059004"], "edcs" => [...], … } from bibl[ptr] citations:
      # the cited range's digits (the EDH HD prefix stripped).
      def bibliography_ids(doc)
        ids = Hash.new { |hash, key| hash[key] = [] }
        doc.xpath("//div[@type='bibliography']//bibl[ptr]").each do |bibl|
          key = BIBLIOGRAPHY_IDS.key?(target = bibl.at_xpath("ptr")["target"].to_s.downcase) ? target : nil
          next if key.nil?

          raw = bibl.at_xpath("citedRange")&.text.to_s.strip.delete_prefix("HD")
          ids[BIBLIOGRAPHY_IDS.fetch(key).first] << raw if raw.match?(/\A\d+\z/)
        end
        ids.transform_values(&:uniq)
      end
    end
  end
end
