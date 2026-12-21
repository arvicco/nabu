# frozen_string_literal: true

require "nokogiri"

require_relative "betamasaheft_authority"
require_relative "betamasaheft_tei_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # Parser for one Beta maṣāḥǝft manuscript record — the
    # `betamasaheft-ms-tei` family. A record is a CATALOGUE DESCRIPTION
    # (TEI msDesc): shelf mark and repository, the contents (msItem, each
    # pointing at its work by a BM work id, "LIT3309Qerellos#Dialogue"),
    # the physical description, the hands, the additiones, and the history
    # (origDate, origPlace, provenance). Some records quote the manuscript
    # in Gǝʿǝz or Amharic — an item's incipit/explicit, a colophon, the
    # text of an addition — and some carry a transcription
    # (`<div type="edition">` in the body). Those quotations are the
    # passages; the description is the document's metadata; a record
    # quoting nothing is a catalogue-only document (`text_layer: none`,
    # the hmml-reading-room precedent).
    #
    # == Passages and their citations (document order)
    #
    #   <item>.incipit / <item>.explicit   an msItem's incipit/explicit
    #                                      (<item> = the msItem's xml:id,
    #                                      "ms_i2.1")
    #   <colophon xml:id> | <item>.colophon
    #   <addition item xml:id>             ("a1", "e3") — the item's <q>
    #                                      quotations joined; an addition
    #                                      described only in English yields
    #                                      nothing
    #   ed.<citation>                      the edition div's units, by the
    #                                      betamasaheft-tei citation scheme
    #                                      (BetamasaheftTeiParser#edition_units)
    #
    # Residual duplicates disambiguate positionally (":b2"). A unit is
    # emitted only when its text carries Ethiopic script — the Gǝʿǝz
    # shelf's rule. Text is the element flattened with <note>, <locus>,
    # <bibl>/<listBibl> and <label> dropped (apparatus and folio
    # pointers), <lb>/<pb>/<cb>/<gap>/<milestone> leaving one space,
    # everything else verbatim — including the English the cataloguer
    # wrote beside a quotation ("… አሜን፡ “End of the month of Ḫǝdar …”"),
    # flagged `mixed_script` (Latin letters present), never cut.
    #
    # == Language
    #
    # The unit's xml:lang (an addition: its first <q>'s), else the msItem's
    # textLang (@mainLang, @xml:lang), else gez. gez → gez, am/amh → amh,
    # Tigrinya ti → tir, Tigre tig → tig, and the stray tags read from the
    # records (the stray "Gez" and "get" → gez; ar → ara, grc, he → heb for
    # Arabic, Greek and Hebrew written in Ethiopic script); a record's
    # annotation languages (en, de, fr, it, la, und) mislabelling
    # Ethiopic-script text fall back to gez (the works parser's stance —
    # only Ethiopic-script units exist to be labelled). Any other tag
    # ("cop" on a text that is not Coptic, "sv" …) is not read as a
    # language claim: the unit skips by rule, named in metadata
    # skipped_units.
    #
    # == Dates (origDate, typed, with its certainty)
    #
    # Every msDesc origDate (msParts included) with a year: @when gives
    # both bounds, @notBefore/@from the lower, @notAfter/@to the upper;
    # the document's date is the envelope (lowest lower .. highest upper).
    # Years are ISO 8601 (astronomical: -0300 is 301 BCE → the house's
    # signed historical year, no year 0); a year outside -3000..2100 or a
    # month-day without a year bounds nothing. The raw names each origDate
    # verbatim with its @evidence and @cert; evidence and certainty also
    # ride the date hash. An origDate with prose only stays raw.
    #
    # == Places (origPlace through the authority records)
    #
    # The first origPlace whose ref (on origPlace or its placeName) the
    # Places/Institutions records resolve is THE place: its name, its own
    # coordinates when the record has them, and the BM id; every origPlace
    # rides orig_places. A Wikidata ref (wd:Q…) mints wikidata:Q… for the
    # house ref reader. The repository is where the manuscript IS, never
    # an origin: it rides metadata (name, settlement) and the facet only.
    class BetamasaheftMsParser
      DROPPED = %w[note locus bibl listBibl label].freeze
      SEPARATORS = %w[lb pb cb gap milestone].freeze
      ETHIOPIC = /\p{Ethiopic}/
      LATIN = /[A-Za-z]/

      # Tigrinya is tagged with its 639-1 spelling `ti`; the registry's code
      # is `tir` (codemap ti → tir). Tigre has no 639-1 code: `tig` as is.
      #
      # The stray tags, each read from its records in the held clone
      # (2026-12-21) — taken only where the tag names the text's language:
      LANGUAGES = {
        "gez" => "gez", "am" => "amh", "amh" => "amh", "ti" => "tir", "tir" => "tir", "tig" => "tig",
        # capitalized once (EMIP00031): a Gǝʿǝz incipit of the Miracles of Mary.
        "Gez" => "gez",
        # a slip for gez (BMLacq810, four explicits of Gǝʿǝz prayers); the ISO
        # code get (a language of New Guinea) cannot be meant.
        "get" => "gez",
        # Arabic written in Ethiopic script (BAVet29 psalter headings, BAVet65
        # creeds, "ኢላህ እልሐቅ"), or Arabic script beside it (DSEthiop4,
        # IHA0398, BAVet13): the text is Arabic; ar → ara by the codemap.
        "ar" => "ara",
        # Greek in Ethiopic script (SinaiEt001: the Paschal troparion
        # "Christos anesti ek nekron") and in Greek script beside Gǝʿǝz
        # (BAVet118, a charm with a Greek rubric).
        "grc" => "grc",
        # Psalm 1 in Hebrew transliterated into Ethiopic script, headed by
        # the pointed Hebrew word (BLadd19342); he → heb by the codemap.
        "he" => "heb"
        # Left skipped: "cop" (BNFabb95, a text that is not Coptic — an
        # unidentified language in Ethiopic script) and "sv" (UppQ1524o, a
        # Swedish sentence quoting one Ethiopic word).
      }.freeze
      # Languages a record uses for its own description: an Ethiopic-script
      # unit carrying one is mislabelled, and is read as the default gez.
      DESCRIPTION_LANGUAGES = %w[en de fr it la und].freeze
      DEFAULT_LANGUAGE = "gez"

      # The project's period keywords (Aksumite … modern): eras, not genres.
      PERIOD_KEYS = %w[PreAks Aks Paks1 Paks2 ZaMa Gon MoPe].freeze

      # A repository named only by the placeholder upstream writes for an
      # unknown holder (the RIE inscriptions) names nothing.
      UNKNOWN = /\Aunknown\z/i

      PLAUSIBLE_YEARS = (-3000..2100)
      ISO_YEAR = /\A(-?)(\d{1,4})(?:-\d{2}(?:-\d{2})?)?\z/

      def initialize(authority:)
        @authority = authority
      end

      def parse(path, urn:)
        doc = read_xml(path)
        desc = doc.at_xpath("//sourceDesc/msDesc") or
          raise ParseError, "#{path}: no <msDesc> — not a manuscript record"

        skipped = []
        units = description_units(desc, skipped) + edition_units(doc, skipped)
        build(doc, desc, units, skipped, urn: urn, path: path)
      rescue ValidationError => e
        raise ParseError, "#{path}: #{e.message}"
      end

      private

      Unit = Data.define(:citation, :language, :text, :annotations)
      private_constant :Unit

      def read_xml(path)
        doc = Nokogiri::XML(SourceRead.utf8_file(path, label: "betamasaheft-manuscripts"), &:strict)
        doc.remove_namespaces!
        doc
      rescue Nokogiri::XML::SyntaxError => e
        raise ParseError, "#{path}: malformed XML: #{e.message}"
      end

      # -- passages from the description --------------------------------------

      def description_units(desc, skipped)
        nodes = desc.xpath(".//incipit | .//explicit | .//colophon | .//additions//item")
        nodes.filter_map do |node|
          next if node.name != "item" && node.ancestors("additions").any?

          node.name == "item" ? addition_unit(node, skipped) : item_unit(node, skipped)
        end
      end

      def item_unit(node, skipped)
        item = node.ancestors("msItem").first
        item_id = item && presence(item["id"])
        citation = if node.name == "colophon" && presence(node["id"])
                     node["id"]
                   else
                     "#{item_id || 'msContents'}.#{node.name}"
                   end
        text = flatten(node)
        return nil unless text.match?(ETHIOPIC)

        code = presence(node["lang"]) || item_language(item)
        unit(citation, code, text, skipped, kind: node.name, item: item_id, locus: locus(node) || locus(item),
                                            **work_of(item))
      end

      def addition_unit(item, skipped)
        quotes = item.xpath(".//q[not(ancestor::q)]").select { |q| q.ancestors("item").first == item }
        return nil if quotes.empty?

        text = quotes.map { |q| flatten(q) }.reject(&:empty?).join(" ")
        return nil unless text.match?(ETHIOPIC)

        citation = presence(item["id"]) || "addition"
        code = presence(quotes.first["lang"]) || presence(item["lang"])
        type = item.at_xpath("./desc[@type]")&.[]("type")
        unit(citation, code, text, skipped, kind: "addition", addition_type: type, locus: locus(item))
      end

      def unit(citation, code, text, skipped, **annotations)
        language = language_for(code)
        if language.nil?
          skipped << { "unit" => citation, "language" => code, "reason" => "no lect node for the language" }
          return nil
        end
        annotations[:mixed_script] = true if text.match?(LATIN)
        Unit.new(citation: citation, language: language, text: text,
                 annotations: annotations.compact.transform_keys(&:to_s))
      end

      def language_for(code)
        return DEFAULT_LANGUAGE if code.nil? || DESCRIPTION_LANGUAGES.include?(code)

        LANGUAGES[code]
      end

      def item_language(item)
        lang = item&.at_xpath("./textLang")
        lang && (presence(lang["mainLang"]) || presence(lang["lang"]))
      end

      # The work an msItem points at: "LIT3309Qerellos#Dialogue" → work
      # LIT3309Qerellos, part Dialogue.
      def work_of(item)
        ref = item&.at_xpath("./title[@ref]")&.[]("ref")
        return {} unless ref

        work, part = ref.split("#", 2)
        { work: presence(work), work_part: presence(part) }
      end

      def locus(node)
        loc = node&.at_xpath("./locus") or return nil
        span = [loc["from"], loc["to"]].compact.map(&:strip).reject(&:empty?)
        value = span.empty? ? loc["target"].to_s.delete("#").strip : span.join("–")
        presence(value)
      end

      # -- passages from the transcription -------------------------------------

      def edition_units(doc, skipped)
        editions = doc.xpath("//text//div[@type='edition']")
        reader = BetamasaheftTeiParser.new
        editions.each_with_index.flat_map do |edition, index|
          prefix = index.zero? ? "ed" : "ed#{index + 1}"
          code = presence(edition["lang"])
          reader.edition_units(edition).filter_map do |citation, text, annotations|
            unit("#{prefix}.#{citation}", code, text, skipped, kind: "edition", **annotations.transform_keys(&:to_sym))
          end
        end
      end

      def flatten(node)
        Normalize.nfc(flat_text(node).gsub(/[[:space:]]+/, " ").strip)
      end

      def flat_text(node)
        node.children.each_with_object(+"") do |child, buffer|
          if child.text? || child.cdata?
            buffer << child.text
          elsif child.element? && !DROPPED.include?(child.name)
            buffer << " " if SEPARATORS.include?(child.name)
            buffer << flat_text(child)
          end
        end
      end

      # -- the document -----------------------------------------------------------

      def build(doc, desc, units, skipped, urn:, path:)
        units = disambiguate(units)
        language = units.first&.language || document_language(desc)
        document = Document.new(urn: urn, language: language, title: title(doc, desc),
                                canonical_path: path,
                                metadata: metadata(doc, desc, skipped, units.empty?))
        units.each_with_index do |u, sequence|
          document << Passage.new(urn: "#{urn}:#{u.citation}", language: u.language, text: u.text,
                                  annotations: u.annotations, sequence: sequence)
        end
        document
      end

      def disambiguate(units)
        seen = Hash.new(0)
        units.map do |u|
          seen[u.citation] += 1
          seen[u.citation] == 1 ? u : u.with(citation: "#{u.citation}:b#{seen[u.citation]}")
        end
      end

      def document_language(desc)
        codes = desc.xpath(".//msItem/textLang").filter_map { |l| presence(l["mainLang"]) || presence(l["lang"]) }
        codes.filter_map { |c| LANGUAGES[c] }.first || DEFAULT_LANGUAGE
      end

      def title(doc, desc)
        main = doc.at_xpath("//titleStmt/title")
        label = shelfmark(desc) || doc.root["id"]
        name = main && presence(clean(main.text))
        name && name != label ? "#{name} (#{label})" : name || label
      end

      def shelfmark(desc)
        idno = desc.at_xpath("./msIdentifier/idno")
        idno && presence(clean(idno.text))
      end

      def metadata(doc, desc, skipped, catalogue_only)
        items = contents(desc)
        works = items.filter_map { |i| i["work"] }.uniq
        keywords = doc.xpath("//profileDesc/textClass//term[@key]").map { |t| t["key"] }.uniq
        repository = repository(desc)
        {
          "bm_id" => doc.root["id"], "shelfmark" => shelfmark(desc),
          "alt_identifiers" => desc.xpath("./msIdentifier/altIdentifier/idno").filter_map do |i|
            presence(clean(i.text))
          end,
          "collection" => presence(clean(desc.at_xpath("./msIdentifier/collection")&.text.to_s)),
          "repository" => repository, "contents" => items, "works" => works,
          "related" => works.map { |w| "#{BetamasaheftWorks::URN_PREFIX}#{w}" },
          "date" => date(desc), "place" => place(desc), "orig_places" => orig_places(desc),
          "provenance" => presence(prose(desc.xpath(".//history/provenance"))),
          "form" => presence(desc.at_xpath(".//objectDesc")&.[]("form").to_s),
          "materials" => desc.xpath(".//supportDesc/support/material[@key]").map { |m| m["key"] }.uniq,
          "leaves" => presence(desc.at_xpath(".//extent/measure[@unit='leaf']")&.text.to_s.strip),
          "dimensions" => dimensions(desc), "layout" => layout(desc), "hands" => hands(desc),
          "scribes" => persons(desc, "scribe"), "owners" => persons(desc, "owner"),
          "keywords" => keywords, "periods" => keywords & PERIOD_KEYS,
          "editors" => doc.xpath("//titleStmt/editor[@key]").map { |e| e["key"] }.uniq,
          "licence_target" => doc.at_xpath("//availability/licence")&.[]("target"),
          "licence_statement" => presence(clean(doc.at_xpath("//availability/licence")&.text.to_s)),
          "skipped_units" => (skipped unless skipped.empty?),
          "text_layer" => ("none" if catalogue_only),
          "facets" => facets(desc, keywords - PERIOD_KEYS, repository)
        }.reject { |_, v| v.nil? || v == [] || v == {} }
      end

      def contents(desc)
        desc.xpath(".//msItem").filter_map do |item|
          work = work_of(item)
          title = item.at_xpath("./title")
          {
            "item" => presence(item["id"]), "work" => work[:work], "work_part" => work[:work_part],
            "title" => title && presence(clean(title.text)), "locus" => locus(item),
            "language" => item_language(item)
          }.compact.then { |h| h.size > 1 ? h : nil }
        end
      end

      def repository(desc)
        repo = desc.at_xpath("./msIdentifier/repository") or return nil
        id = presence(repo["ref"])
        record = @authority[id]
        settlement = record&.settlement
        own = presence(clean(repo.text))
        {
          "id" => id, "name" => record&.name || (own unless UNKNOWN.match?(own.to_s)),
          "settlement" => settlement && @authority.name(settlement), "settlement_ref" => settlement,
          "geo" => record&.geo
        }.compact.then { |h| h.empty? ? nil : h }
      end

      # -- dates -----------------------------------------------------------------

      def date(desc)
        dates = desc.xpath(".//origDate[not(ancestor::additions)]")
        return nil if dates.empty?

        lowers = []
        uppers = []
        raws = dates.filter_map do |node|
          lower = year(node["when"]) || year(node["notBefore"]) || year(node["from"])
          upper = year(node["when"]) || year(node["notAfter"]) || year(node["to"])
          lowers << lower if lower
          uppers << upper if upper
          raw_date(node)
        end
        return nil if raws.empty?

        {
          "not_before" => lowers.min, "not_after" => uppers.max, "raw" => raws.join("; "),
          "evidence" => joined(dates.filter_map { |d| presence(d["evidence"]) }),
          "certainty" => joined(dates.filter_map { |d| presence(d["cert"]) })
        }.compact
      end

      # ISO 8601 year → signed historical year (astronomical -0300 = 301 BCE).
      def year(value)
        match = ISO_YEAR.match(value.to_s.strip) or return nil
        astronomical = Integer(match[2], 10) * (match[1] == "-" ? -1 : 1)
        historical = astronomical <= 0 ? astronomical - 1 : astronomical
        PLAUSIBLE_YEARS.cover?(historical) ? historical : nil
      end

      def raw_date(node)
        attrs = %w[when notBefore notAfter from to evidence cert calendar].filter_map do |a|
          "#{a}=#{node[a]}" if presence(node[a].to_s.strip)
        end
        text = presence(clean(node.text))
        parts = [attrs.join(" "), text].compact.reject(&:empty?)
        parts.empty? ? nil : parts.join(" — ")
      end

      def joined(values)
        values.uniq.then { |v| v.empty? ? nil : v.join("; ") }
      end

      # -- places ----------------------------------------------------------------

      def orig_places(desc)
        desc.xpath(".//origPlace").filter_map do |node|
          ref = origin_ref(node)
          record = ref && @authority[ref]
          {
            "ref" => ref, "name" => record&.name, "native" => record&.native, "type" => record&.type,
            "text" => presence(prose([node])), "cert" => presence(node["cert"])
          }.compact.then { |h| h.empty? ? nil : h }
        end
      end

      def origin_ref(node)
        presence(node["ref"]) || presence(node.at_xpath(".//placeName[@ref]")&.[]("ref"))
      end

      def place(desc)
        desc.xpath(".//origPlace").each do |node|
          ref = origin_ref(node) or next
          return wikidata_place(node, ref) if ref.start_with?("wd:")

          record = @authority[ref] or next
          next if record.name.nil?

          return { "ancient" => record.name, "geo" => record.geo, "bm" => ref,
                   "geo_cert" => record.geo_cert }.compact
        end
        nil
      end

      # A Wikidata origin ref: the house ref reader's wikidata namespace;
      # the name is the origPlace's own text (no authority record holds it).
      def wikidata_place(node, ref)
        name = presence(clean(node.text)) or return nil

        { "ancient" => name, "ref" => "wikidata:#{ref.delete_prefix('wd:')}" }
      end

      # -- codicology --------------------------------------------------------------

      def dimensions(desc)
        dims = desc.at_xpath(".//extent/dimensions[@type='outer']") || desc.at_xpath(".//extent/dimensions")
        return nil unless dims

        unit = dims["unit"]
        out = %w[height width depth].to_h do |axis|
          node = dims.at_xpath("./#{axis}")
          unit ||= node&.[]("unit")
          [axis, node && presence(node.text.strip)]
        end.compact
        out.empty? ? nil : out.merge("unit" => unit).compact
      end

      def layout(desc)
        node = desc.at_xpath(".//layoutDesc/layout") or return nil
        { "columns" => presence(node["columns"].to_s), "written_lines" => presence(node["writtenLines"].to_s) }
          .compact.then { |h| h.empty? ? nil : h }
      end

      def hands(desc)
        desc.xpath(".//handDesc/handNote").filter_map do |hand|
          {
            "id" => presence(hand["id"]), "script" => presence(hand["script"].to_s),
            "scribes" => hand.xpath(".//persName[@role='scribe'][@ref]").map { |p| p["ref"] }.uniq
          }.reject { |_, v| v.nil? || v == [] }.then { |h| h.empty? ? nil : h }
        end
      end

      def persons(desc, role)
        desc.xpath(".//persName[@role='#{role}'][@ref]").map { |p| p["ref"] }.uniq
      end

      def facets(desc, genres, repository)
        form = presence(desc.at_xpath(".//objectDesc")&.[]("form").to_s)
        materials = desc.xpath(".//supportDesc/support/material[@key]").map { |m| m["key"] }.uniq
        {
          "genre" => (genres.empty? ? nil : { "values" => genres }),
          "object_type" => form && { "value" => form },
          "material" => (materials.empty? ? nil : { "values" => materials }),
          "repository" => repository&.dig("name")&.then { |n| { "value" => n } }
        }.compact
      end

      # The cataloguer's English prose (provenance, an origPlace's note):
      # upstream names persons and places by an EMPTY element carrying the
      # id (`brought to <placeName ref="INS0101MadhaneAlam"/>`), so an
      # empty element with a ref reads as the authority's name, else as
      # the bracketed id — never a silent hole ("brought to .").
      def prose(nodes)
        nodes.map { |n| clean(prose_text(n)) }.reject(&:empty?).join("\n")
      end

      def prose_text(node)
        node.children.each_with_object(+"") do |child, buffer|
          if child.text? || child.cdata?
            buffer << child.text
          elsif child.element? && !DROPPED.include?(child.name)
            buffer << (child.text.strip.empty? && child["ref"] ? named_ref(child["ref"]) : prose_text(child))
          end
        end
      end

      def named_ref(ref)
        @authority.name(ref) || "[#{ref}]"
      end

      def clean(text)
        Normalize.nfc(text.to_s.gsub(/[[:space:]]+/, " ").strip)
      end

      def presence(value)
        value if value && !value.empty?
      end
    end
  end
end
