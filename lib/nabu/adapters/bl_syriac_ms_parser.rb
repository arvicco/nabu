# frozen_string_literal: true

require "nokogiri"

require_relative "source_read"

module Nabu
  module Adapters
    # Parser for one record of The Digital Wright (Syriac Manuscripts in the
    # British Library, srophe/britishLibrary-data) — the `srophe-msdesc`
    # family. A record is a CATALOGUE DESCRIPTION (TEI msDesc, one per
    # manuscript, split into msPart elements when the volume binds several
    # once-separate manuscripts) after William Wright's Catalogue of the
    # Syriac Manuscripts in the British Museum (1870–72), re-keyed with
    # Wright's Syriac quotations: the rubrics and final rubrics of each
    # item, incipits, explicits, colophons, and the scribes' and owners'
    # notes quoted in the additions. Those quotations are the passages; the
    # description is the document's metadata; a record quoting nothing is
    # a catalogue-only document (`text_layer: none`, the hmml-reading-room
    # precedent).
    #
    # == Passages and their citations (document order)
    #
    # Every rubric, finalRubric, incipit, explicit, colophon and quote in
    # the msDesc that is not nested inside another of them, and whose text
    # carries Syriac script, is one passage, cited by the nearest enclosing
    # element that carries an xml:id — the msItem ("p1a1"), the additions
    # item ("p1addition2"), the handNote, or the msPart — and its kind:
    #
    #   p1a1.rubric · p1a1.final-rubric · p2a2.incipit · p1addition2.quote
    #
    # Residual duplicates disambiguate positionally (":b2"). Text is the
    # element flattened with <note>, <locus>, <bibl>/<listBibl>, <label>
    # and <ptr> dropped (apparatus and folio pointers), everything else
    # verbatim — the cataloguer's "(sic)" inside a quotation included;
    # Latin letters in a unit flag it `mixed_script`. The short Syriac
    # glosses Wright writes inside his English prose (<foreign>) are not
    # quotations and are not taken.
    #
    # == Language and script
    #
    # The unit's xml:lang, else its part's textLang/@mainLang, else syr.
    # Upstream's tags carry the script as a subtag (its own langUsage):
    # syr (Syriac), syr-Syre (Estrangela), syr-Syrj (West Syriac, Serto),
    # syr-Syrn (East Syriac), syr-x-syrm (Melkite Syriac), syr-Arab — all
    # syr → syc (Classical Syriac; the codemap's own syr → syc row), the
    # script riding the passage annotation `script`. Arabic in Syriac
    # script (Garshuni: ar, ar-Syrc, ar-Syrn on a Syriac-script unit) →
    # ara-Syrc, the hmml-reading-room tag; Turkish in Syriac script
    # (tr-Syrc, tr-Syrn on a Syriac-script unit) → ota-Syrc, Ottoman
    # Turkish in Syriac script (Wright's holdings all predate 1928; the
    # source override puts it on ota~syrc). The description languages (en,
    # la, fr, de, it, und, mul) on Syriac-script text mislabel it and read
    # as syc — unless the unit's Latin letters match or outnumber its
    # Syriac ones (an English rendering quoting a Syriac word: the
    # cataloguer's prose, not taken). Any other tag on Syriac-script text —
    # Greek, Armenian, Christian Palestinian Aramaic — has no registry node
    # to stand on: the unit skips by rule, named in metadata skipped_units.
    #
    # The hands' scripts (handNote/@script, the same tags) ride metadata
    # hands and scripts, and the script facet by name.
    #
    # == Dates (origDate, typed)
    #
    # Every origDate under history/origin (msParts included): a Gregorian
    # @when gives both bounds, @notBefore/@from the lower, @notAfter/@to the
    # upper (ISO years, "0700" → 700). Upstream gives the colophon's own era
    # beside the Gregorian date ("AG 1568" with "AD 1257"); an origin whose
    # only typed date is in the Seleucid era (calendar Seleucid,
    # @when-custom) converts it — AG N runs from October of AD N−312 to
    # September of AD N−311, so the envelope is N−312..N−311 — and one
    # whose only typed date is a Hijri year converts it the same way (AH N
    # begins in AD 622.54 + (N−1)·0.970224; the envelope is the two
    # Gregorian years it touches). The document's date is the envelope over
    # every origin (lowest lower .. highest upper); the raw names every
    # origDate verbatim with its calendar. The dates Wright gives inside
    # hand descriptions and additions ride nowhere yet.
    #
    # == Places (origPlace)
    #
    # The first origPlace is THE place: its text, and its Syriaca.org place
    # URI verbatim as the ref (the house ref reader mints syriaca:<n>);
    # every origPlace rides orig_places. Places named in the prose of the
    # additions (the convent a colophon names) are not origin claims and
    # are not read. The repository (the British Library, London) is where
    # the manuscript IS: it rides metadata and the repository facet only.
    #
    # == Contents and works
    #
    # Each msItem rides metadata contents (id, title, the Syriaca.org work
    # URI of its title, its authors' Syriaca.org person URIs, locus); the
    # distinct work and person URIs ride works and authors — the keys of
    # the held syriaca authority module.
    class BlSyriacMsParser
      CANDIDATES = %w[rubric finalRubric incipit explicit colophon quote].freeze
      KINDS = { "finalRubric" => "final-rubric" }.freeze
      ANCHORS = %w[msItem item handNote decoNote msPart].freeze
      DROPPED = %w[note locus bibl listBibl label ptr].freeze
      SYRIAC = /\p{Syriac}/
      LATIN = /[A-Za-z]/

      # The script subtags upstream's langUsage declares, by name.
      SCRIPTS = {
        "Syre" => "estrangela", "Syrj" => "serto", "Syrn" => "east-syriac",
        "x-syrm" => "melkite", "Syrc" => "syriac", "Arab" => "arabic"
      }.freeze
      # The hands' script tags, named for the script facet.
      HAND_SCRIPTS = {
        "syr" => "Syriac", "syr-Syre" => "Estrangela", "syr-Syrj" => "Serto (West Syriac)",
        "syr-Syrn" => "East Syriac", "syr-x-syrm" => "Melkite Syriac"
      }.freeze
      GARSHUNI_BASES = %w[ar].freeze
      DESCRIPTION_LANGUAGES = %w[en la fr de it und mul].freeze
      DEFAULT_TAG = "syr"
      SYRIAC_CODE = "syc"
      GARSHUNI_CODE = "ara-Syrc"
      # Turkish in Syriac script: every text Wright catalogued (1870–72)
      # predates the 1928 alphabet law, so it is Ottoman Turkish.
      TURKISH_GARSHUNI_BASES = %w[tr].freeze
      TURKISH_GARSHUNI_CODE = "ota-Syrc"

      PLAUSIBLE_YEARS = (1..2100)
      ISO_YEAR = /\A(\d{1,4})(?:-\d{2}(?:-\d{2})?)?\z/
      TITLE_NOTE_MAX = 120
      NO_SUMMARY = /\AThis manuscript record does not have a summary/

      def parse(path, urn:)
        doc = read_xml(path)
        desc = doc.at_xpath("//sourceDesc/msDesc") or
          raise ParseError, "#{path}: no <msDesc> — not a manuscript record"

        skipped = []
        units = disambiguate(units(desc, skipped))
        build(doc, desc, units, skipped, urn: urn, path: path)
      rescue ValidationError => e
        raise ParseError, "#{path}: #{e.message}"
      end

      private

      Unit = Data.define(:citation, :language, :text, :annotations)
      private_constant :Unit

      def read_xml(path)
        doc = Nokogiri::XML(SourceRead.utf8_file(path, label: "bl-syriac-manuscripts"), &:strict)
        doc.remove_namespaces!
        doc
      rescue Nokogiri::XML::SyntaxError => e
        raise ParseError, "#{path}: malformed XML: #{e.message}"
      end

      # -- passages ------------------------------------------------------------------

      def units(desc, skipped)
        xpath = CANDIDATES.map { |name| ".//#{name}" }.join(" | ")
        desc.xpath(xpath).filter_map do |node|
          next if node.ancestors.any? { |a| CANDIDATES.include?(a.name) }

          text = flatten(node)
          next unless text.match?(SYRIAC)

          unit(node, text, skipped)
        end
      end

      def unit(node, text, skipped)
        anchor = node.ancestors.find { |a| ANCHORS.include?(a.name) && presence(a["id"]) }
        kind = KINDS.fetch(node.name, node.name)
        citation = "#{anchor ? anchor['id'] : 'msDesc'}.#{kind}"
        tag = presence(node["lang"]) || part_language(node) || DEFAULT_TAG
        return nil if description_prose?(tag, text)

        language = language_for(tag)
        if language.nil?
          skipped << { "unit" => citation, "language" => tag, "reason" => "no lect node for the language" }
          return nil
        end
        Unit.new(citation: citation, language: language, text: text,
                 annotations: annotations(node, anchor, kind, tag, text))
      end

      def annotations(node, anchor, kind, tag, text)
        item = node.ancestors("msItem").first
        addition = anchor if anchor&.name == "item"
        {
          "kind" => kind, "item" => item && presence(item["id"]),
          "addition" => addition && presence(addition["id"]),
          "part" => presence(node.ancestors("msPart").first&.[]("id").to_s),
          "locus" => locus(node) || locus(addition) || locus(item),
          "work" => item && work_ref(item),
          "lang_tag" => (tag unless tag == DEFAULT_TAG),
          "script" => script_of(tag),
          "mixed_script" => (true if text.match?(LATIN))
        }.compact
      end

      # The part's (or the whole record's) textLang: the msContents nearest
      # the unit — its own msPart's, else the msDesc's.
      def part_language(node)
        scope = node.ancestors("msPart").first || node.ancestors("msDesc").first
        lang = scope&.at_xpath("./msContents/textLang")
        lang && presence(lang["mainLang"])
      end

      def language_for(tag)
        base, script = tag.split("-", 2)
        return SYRIAC_CODE if base == "syr"
        return GARSHUNI_CODE if GARSHUNI_BASES.include?(base) && (script.nil? || script.start_with?("Syr"))
        return TURKISH_GARSHUNI_CODE if TURKISH_GARSHUNI_BASES.include?(base) && script&.start_with?("Syr")
        return SYRIAC_CODE if DESCRIPTION_LANGUAGES.include?(base) && script.nil?

        nil
      end

      # A unit tagged in a description language whose Syriac letters do not
      # outnumber its Latin ones is the cataloguer's prose quoting a Syriac
      # word (an English translation in a <quote>), not a Syriac quotation.
      def description_prose?(tag, text)
        return false unless DESCRIPTION_LANGUAGES.include?(tag.split("-", 2).first)

        text.scan(SYRIAC).size <= text.scan(LATIN).size
      end

      def script_of(tag)
        _base, script = tag.split("-", 2)
        script && SCRIPTS[script]
      end

      def work_ref(item)
        ref = item.at_xpath("./title[@ref]")&.[]("ref")
        ref && presence(ref.strip)
      end

      def locus(node)
        loc = node&.at_xpath("./locus") or return nil
        span = [loc["from"], loc["to"]].compact.map(&:strip).reject(&:empty?).uniq
        presence(span.join("–"))
      end

      def flatten(node)
        clean(flat_text(node))
      end

      def flat_text(node)
        node.children.each_with_object(+"") do |child, buffer|
          if child.text? || child.cdata?
            buffer << child.text
          elsif child.element? && !DROPPED.include?(child.name)
            buffer << flat_text(child)
          end
        end
      end

      def disambiguate(units)
        seen = Hash.new(0)
        units.map do |u|
          seen[u.citation] += 1
          seen[u.citation] == 1 ? u : u.with(citation: "#{u.citation}:b#{seen[u.citation]}")
        end
      end

      # -- the document ---------------------------------------------------------------

      def build(doc, desc, units, skipped, urn:, path:)
        language = units.first&.language || SYRIAC_CODE
        document = Document.new(urn: urn, language: language, title: title(doc, desc),
                                canonical_path: path,
                                metadata: metadata(doc, desc, skipped, units.empty?))
        units.each_with_index do |u, sequence|
          document << Passage.new(urn: "#{urn}:#{u.citation}", language: u.language, text: u.text,
                                  annotations: u.annotations, sequence: sequence)
        end
        document
      end

      def title(doc, desc)
        shelf = presence(clean(doc.at_xpath("//titleStmt/title")&.text.to_s)) || shelfmark(desc) || doc.root["id"]
        note = contents_note(desc)
        return shelf unless note

        note = "#{note[0, TITLE_NOTE_MAX].rstrip}…" if note.length > TITLE_NOTE_MAX
        "#{shelf} — #{note}"
      end

      # The record's contents note; a composite record carries upstream's
      # placeholder at the top ("This manuscript record does not have a
      # summary list of contents …") and the real notes on its parts.
      def contents_note(desc)
        notes = desc.xpath("./head/note[@type='contents-note'] | ./msPart/head/note[@type='contents-note']")
        presence(notes.map { |n| clean(n.text) }.reject { |t| t.empty? || t.match?(NO_SUMMARY) }.join("; "))
      end

      def shelfmark(desc)
        node = desc.at_xpath("./msIdentifier/altIdentifier/idno[@type='BL-Shelfmark-display']") ||
               desc.at_xpath("./msIdentifier/altIdentifier/idno[@type='BL-Shelfmark']")
        node && presence(clean(node.text))
      end

      def metadata(doc, desc, skipped, catalogue_only)
        items = contents(desc)
        genres = genres(doc)
        hands = hands(desc)
        repository = repository(desc)
        {
          "uri" => presence(clean(desc.at_xpath("./msIdentifier/idno[@type='URI']")&.text.to_s)),
          "shelfmark" => shelfmark(desc),
          "bl_shelfmark" => idno(desc, "BL-Shelfmark-simplified"),
          "wright_entry" => wright_entry(desc),
          "contents_note" => contents_note(desc),
          "repository" => repository, "contents" => items,
          "works" => items.filter_map { |i| i["work"] }.uniq,
          "authors" => items.flat_map { |i| i["authors"] || [] }.uniq,
          "parts" => parts(desc),
          "date" => date(desc), "place" => place(desc), "orig_places" => orig_places(desc),
          "form" => forms(desc).first, "materials" => materials(desc),
          "leaves" => leaves(desc), "hands" => hands, "scripts" => hand_scripts(hands),
          "genres" => genres,
          "licence_target" => doc.at_xpath("//availability/licence")&.[]("target"),
          "licence_statement" => presence(clean(doc.at_xpath("//availability/licence")&.text.to_s)),
          "skipped_units" => (skipped unless skipped.empty?),
          "text_layer" => ("none" if catalogue_only),
          "facets" => facets(desc, genres, hands, repository)
        }.reject { |_, v| v.nil? || v == [] || v == {} }
      end

      def idno(scope, type)
        node = scope.at_xpath("./msIdentifier/altIdentifier/idno[@type='#{type}']")
        node && presence(clean(node.text))
      end

      # Wright's entry number (roman and arabic), with the volume and page
      # of the catalogue the record (or the msPart: a composite volume's
      # parts are separate Wright entries) cites.
      def wright_entry(scope)
        bibl = scope.at_xpath("./additional/listBibl/bibl[citedRange]")
        {
          "roman" => idno(scope, "Wright-BL-Roman"), "number" => idno(scope, "Wright-BL-Arabic"),
          "volume" => presence(bibl&.at_xpath("./citedRange[@unit='vol']")&.text.to_s.strip),
          "page" => presence(bibl&.at_xpath("./citedRange[@unit='p']")&.text.to_s.strip)
        }.compact.then { |h| h.empty? ? nil : h }
      end

      def repository(desc)
        id = desc.at_xpath("./msIdentifier") or return nil
        {
          "name" => presence(clean(id.at_xpath("./repository")&.text.to_s)),
          "settlement" => presence(clean(id.at_xpath("./settlement")&.text.to_s)),
          "country" => presence(clean(id.at_xpath("./country")&.text.to_s)),
          "collection" => presence(clean(id.at_xpath("./collection")&.text.to_s))
        }.compact.then { |h| h.empty? ? nil : h }
      end

      def contents(desc)
        desc.xpath(".//msItem").filter_map do |item|
          title = item.at_xpath("./title")
          {
            "item" => presence(item["id"]), "title" => title && presence(clean(title.text)),
            "work" => work_ref(item),
            "authors" => item.xpath("./author[@ref]").map do |a|
              { "ref" => a["ref"].strip, "name" => presence(clean(a.text)) }.compact
            end,
            "locus" => locus(item), "defective" => (true if item["defective"] == "true")
          }.reject { |_, v| v.nil? || v == [] }.then { |h| h.size > 1 ? h : nil }
        end
      end

      def parts(desc)
        desc.xpath("./msPart").map do |part|
          note = part.at_xpath("./head/note[@type='contents-note']")
          {
            "id" => presence(part["id"].to_s), "n" => presence(part["n"].to_s),
            "uri" => presence(clean(part.at_xpath("./msIdentifier/idno[@type='URI']")&.text.to_s)),
            "wright_entry" => wright_entry(part),
            "contents_note" => note && presence(clean(note.text)),
            "date" => date_of(part.xpath("./history/origin")),
            "place" => presence(clean(part.at_xpath("./history/origin/origPlace")&.text.to_s)),
            "scripts" => part.xpath(".//handDesc/handNote[@script]").map { |h| h["script"] }.uniq
          }.reject { |_, v| v.nil? || v == [] }
        end
      end

      # -- dates -----------------------------------------------------------------------

      def date(desc)
        date_of(desc.xpath(".//history/origin"))
      end

      def date_of(origins)
        lowers = []
        uppers = []
        raws = []
        calendars = []
        origins.each do |origin|
          dates = origin.xpath("./origDate")
          bounds = dates.map { |node| gregorian(node) }.compact
          bounds = dates.filter_map { |node| converted(node) } if bounds.empty?
          bounds.each do |lower, upper|
            lowers << lower if lower
            uppers << upper if upper
          end
          dates.each do |node|
            raw = raw_date(node)
            raws << raw if raw
            calendars << node["calendar"] if presence(node["calendar"].to_s)
          end
        end
        return nil if raws.empty?

        {
          "not_before" => lowers.min, "not_after" => uppers.max, "raw" => raws.join("; "),
          "calendars" => calendars.uniq.join("; ")
        }.compact
      end

      def gregorian(node)
        return nil unless node["calendar"].nil? || node["calendar"] == "Gregorian"

        lower = year(node["when"]) || year(node["notBefore"]) || year(node["from"])
        upper = year(node["when"]) || year(node["notAfter"]) || year(node["to"])
        lower || upper ? [lower, upper] : nil
      end

      # An era year with no Gregorian date beside it (class note).
      def converted(node)
        value = node["when-custom"].to_s.strip
        return nil unless value.match?(/\A\d{1,4}\z/)

        n = Integer(value, 10)
        case node["datingMethod"] || node["calendar"]
        when "Seleucid" then [n - 312, n - 311]
        when /\AHijri/ then hijri(n)
        end
      end

      def hijri(year)
        start = 622.54 + ((year - 1) * 0.970224)
        [start.floor, (start + 0.970224).floor]
      end

      def year(value)
        match = ISO_YEAR.match(value.to_s.strip) or return nil
        y = Integer(match[1], 10)
        PLAUSIBLE_YEARS.cover?(y) ? y : nil
      end

      def raw_date(node)
        attrs = %w[calendar when when-custom notBefore notAfter from to].filter_map do |a|
          "#{a}=#{node[a]}" if presence(node[a].to_s.strip)
        end
        text = presence(clean(node.text))
        parts = [attrs.join(" "), text].compact.reject(&:empty?)
        parts.empty? ? nil : parts.join(" — ")
      end

      # -- places ----------------------------------------------------------------------

      def place(desc)
        node = desc.xpath(".//history/origin/origPlace").find { |n| presence(clean(n.text)) } or return nil

        { "ancient" => clean(node.text), "ref" => presence(node["ref"].to_s.strip) }.compact
      end

      def orig_places(desc)
        desc.xpath(".//history/origin/origPlace").filter_map do |node|
          { "text" => presence(clean(node.text)), "ref" => presence(node["ref"].to_s.strip),
            "part" => presence(node.ancestors("msPart").first&.[]("id").to_s) }
            .compact.then { |h| h.empty? ? nil : h }
        end
      end

      # -- codicology and classification -------------------------------------------------

      def forms(desc)
        desc.xpath(".//objectDesc[@form]").map { |o| o["form"] }.uniq
      end

      def materials(desc)
        desc.xpath(".//supportDesc[@material]").map { |s| s["material"] }.uniq
      end

      def leaves(desc)
        desc.xpath(".//extent/measure[@unit='leaf'][@quantity]").map { |m| m["quantity"] }
                                                                .then { |q| q.empty? ? nil : q.join("; ") }
      end

      def hands(desc)
        desc.xpath(".//handDesc/handNote").filter_map do |hand|
          {
            "id" => presence(hand["id"].to_s), "scope" => presence(hand["scope"].to_s),
            "script" => presence(hand["script"].to_s)
          }.compact.then { |h| h.empty? ? nil : h }
        end
      end

      # The scripts of the main hands (scope major or sole), by name; a
      # non-Syriac hand script rides as its tag.
      def hand_scripts(hands)
        main = hands.select { |h| %w[major sole].include?(h["scope"]) }
        main = hands if main.empty?
        main.filter_map { |h| h["script"] }.uniq.map { |tag| HAND_SCRIPTS.fetch(tag, tag) }
      end

      # The record's Wright-taxonomy keywords, as the taxonomy's own labels
      # (the classDecl the record carries); the #PartN refs that pair a
      # keyword with its msPart are not classes.
      def genres(doc)
        labels = doc.xpath("//classDecl/taxonomy//category[@id]").to_h do |c|
          [c["id"], clean(c.at_xpath("./catDesc")&.text.to_s)]
        end
        doc.xpath("//profileDesc/textClass/keywords//ref[@target]").filter_map do |ref|
          presence(labels[ref["target"].delete_prefix("#")].to_s)
        end.uniq
      end

      def facets(desc, genres, hands, repository)
        materials = materials(desc)
        form = forms(desc).first
        scripts = hand_scripts(hands)
        {
          "genre" => (genres.empty? ? nil : { "values" => genres }),
          "script" => (scripts.empty? ? nil : { "values" => scripts }),
          "object_type" => form && { "value" => form },
          "material" => (materials.empty? ? nil : { "values" => materials }),
          "repository" => repository&.dig("name")&.then { |n| { "value" => n } }
        }.compact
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
