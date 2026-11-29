# frozen_string_literal: true

require_relative "epidoc_inscription_parser"
require_relative "../pleiades"

module Nabu
  module Adapters
    # The U.S. Epigraphy Project header dialect of the epidoc-inscription
    # family (Brown University Library; github.com/Brown-University-
    # Library/usep-data): Greek, Latin and other ancient inscriptions held
    # in collections in the United States, one record per object, ids
    # spelled from the holding collection (NY.NY.MMA.G.74.51.2314 — state,
    # city, institution, language letter, accession number).
    #
    # == Identity
    #
    # The FILE name is the id (urn:nabu:usep:<basename, downcased>): the
    # in-file idno differs on 213 of 2,432 transcribed records by
    # characters a urn cannot carry cleanly ("CA.Berk.UC.HMA.G.8/4213-mdn",
    # "Auct.NY.NY.priv.L.#02.12.1"); the file name is upstream's own
    # url-safe spelling of the same id (the site serves it).
    #
    # == Editions
    #
    # The reading text is every edition div that is not a transliteration
    # layer (@subtype transliteration_ltn / _grk, ltn_ / grk_transliteration
    # — 79 divs). A record whose ONLY editions are transliterations (the
    # Cypriot-syllabary records: a Latin-letter syllabic transliteration
    # beside a Greek-alphabet transcription) reads those. Several ingested
    # editions are segmented by @subtype (obverse/reverse, face, shield…).
    #
    # == Language
    #
    # Document language = msContents/textLang/@mainLang (lat 1,479 · grc
    # 776 · und 71 · grc-Cprt 43 · ett 29 · phn 28 · arc 4 · lat-Grek 1 ·
    # hbo 1 documents at the census pin), a
    # malformed tag (the one "Egyp" — a script code in the language slot)
    # shed to the edition scope, else "und". Lines inherit edition-scope
    # xml:lang as the family does (USEP's own "grk"/"ltn"/"cyp" spellings
    # on four editions are not language tags and are shed).
    #
    # == Header → metadata
    #
    # - date: history/origin/date (USEP writes <date>, not <origDate>):
    #   notBefore/notAfter signed years, raw prose, cert, evidence; the
    #   encoding form's 1..2 placeholder bounds on an "unknown" date drop
    #   (37 records — #undated_placeholder).
    # - place: origin/placeName — the name ("ancient"), a Pleiades URL in
    #   @ref → "pleiades" (bare digits) + "ref"; USEP's own region taxonomy
    #   token ("europe.italy.rome", 1,605 records) rides "usep_region"
    #   verbatim. An "unknown"/"xx" origin names no place.
    # - facets: genre = msItem/@class taxonomy tokens ("funerary.epitaph",
    #   "dedicatory", "label"…, joined "; "), object_type = objectDesc/@ana,
    #   material = supportDesc/@ana, execution = handNote/@ana — all USEP's
    #   own controlled vocabulary (include_taxonomies.xml), "#" shed.
    # - concordances: altIdentifier[@type="TM_number"] digits → tm (1,062
    #   records; "Unknown TM"/"no TM" placeholders mint nothing).
    # - "authenticity" = summary/rs ("modern", "modern-text": 77 records
    #   upstream marks as modern objects or modern texts on ancient ones).
    # - "description" = msItem/p (the cataloguer's one-line gloss).
    #
    # == Licence
    #
    # The records carry no licence statement except 11 Columbia
    # University records ("This work is licensed under the Creative Commons
    # Attribution 3.0 Unported, License") — those take license_override
    # "attribution"; the rest fall under the project site's CC BY-NC-SA
    # 4.0 (the source class).
    class UsepEpidocParser < EpidocInscriptionParser
      TRANSLITERATION_SUBTYPE = /transliteration/
      ATTRIBUTION_LICENSE = %r{creativecommons\.org/licenses/by/3\.0}
      NO_PLACE = /\A(?:unknown|unclear|uncertain|xx)\b/i

      # USEP's own edition-tag spellings that are not ISO 639 language tags
      # (measured: 4 editions) — shed, never guessed into a language.
      NOT_LANGUAGE_TAGS = %w[grk ltn cyp].freeze

      def license_override(doc)
        statement = doc.xpath("//publicationStmt/availability").text
        ATTRIBUTION_LICENSE.match?(statement) ? "attribution" : nil
      end

      private

      def normalize_language(tag)
        NOT_LANGUAGE_TAGS.include?(tag.to_s.strip) ? nil : super
      end

      # The four transcribed records whose edition is the cataloguer's
      # sentence, not text (measured at the census pin).
      PLACEHOLDERS = ["No text", "No text.", "Transcription goes here"].freeze
      private_constant :PLACEHOLDERS

      def placeholder_phrases = PLACEHOLDERS

      def edition_divs(doc)
        all = doc.xpath("//body//div[@type='edition']").to_a
        primary = all.reject { |div| TRANSLITERATION_SUBTYPE.match?(div["subtype"].to_s) }
        segmented(primary.empty? ? all : primary)
      end

      def document_language(doc, editions)
        normalize_language(doc.at_xpath("//msContents/textLang/@mainLang")&.value) || super
      end

      # USEP's translation divs carry no xml:lang (2,361 of 2,376); the
      # project publishes its translations in English — the 11 tagged ones
      # say "en" — so an untagged div is English. A tagged div keeps its tag.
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
        date = undated_placeholder(date_from(doc.at_xpath("//history/origin/date")))
        result["date"] = date unless date.empty?
        place = origin_place(doc)
        result["place"] = place unless place.empty?
        tm = doc.xpath("//altIdentifier[@type='TM_number']/idno")
                .map { |idno| idno.text.strip.delete_prefix("TM") }
                .find { |value| value.match?(/\A\d+\z/) }
        if tm
          result["tm"] = tm
          result["related"] = ["tm:#{tm}"]
        end
        { "authenticity" => doc.at_xpath("//history/summary/rs")&.text,
          "description" => doc.at_xpath("//msContents/msItem/p")&.text }.each do |key, value|
          folded = presence(value)
          result[key] = folded if folded
        end
        result
      end

      # The encoding form's placeholder bounds: a date whose own text says
      # "unknown" while its attributes read 1..2 (35 records) or 1..1 (2)
      # is undated — the bounds drop, the raw text stays. An "unknown" with a
      # real editor's envelope (-500..500) keeps it.
      PLACEHOLDER_BOUNDS = [[1, 2], [1, 1]].freeze
      private_constant :PLACEHOLDER_BOUNDS

      def undated_placeholder(date)
        bounds = [date["not_before"], date["not_after"]]
        return date unless date["raw"].to_s.match?(/unknown/i) && PLACEHOLDER_BOUNDS.include?(bounds)

        date.except("not_before", "not_after")
      end

      TAXONOMY_FACETS = {
        "genre" => ["//msContents/msItem", "class"], "object_type" => ["//objectDesc", "ana"],
        "material" => ["//supportDesc", "ana"], "execution" => ["//handDesc/handNote", "ana"]
      }.freeze
      private_constant :TAXONOMY_FACETS

      def build_facets(doc)
        TAXONOMY_FACETS.each_with_object({}) do |(facet, (xpath, attribute)), facets|
          raw = doc.at_xpath(xpath)&.[](attribute).to_s.strip
          tokens = raw.split.map { |token| token.delete_prefix("#") }.reject(&:empty?)
          next if tokens.empty?

          facets[facet] = { "value" => tokens.join("; "), "raw" => raw }
        end
      end

      def origin_place(doc)
        node = doc.at_xpath("//history/origin/placeName") or return {}
        result = {}
        name = presence(node.text)
        result["ancient"] = name if name && !NO_PLACE.match?(name)
        node["ref"].to_s.split.each do |token|
          if (id = Nabu::Pleiades.ref_id(token)) && token.include?("pleiades")
            result["pleiades"] ||= id
            result["ref"] = [result["ref"], token].compact.join(" ")
          elsif !NO_PLACE.match?(token)
            result["usep_region"] ||= token
          end
        end
        result
      end
    end
  end
end
