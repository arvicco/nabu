# frozen_string_literal: true

require_relative "epidoc_inscription_parser"
require_relative "../timeline"

module Nabu
  module Adapters
    # The Epigraphic Corpus of Georgia header dialect of the
    # epidoc-inscription family (Ilia State University, Institute of
    # Linguistic Studies; epigraphy.iliauni.edu.ge). Its records follow the
    # EpiDoc/EAGLE templates in a bilingual way of their own: nearly every
    # header field is a pair of <seg xml:lang="ka"> / <seg xml:lang="en">
    # (the Georgian always present, the English often empty), and the
    # translation div holds one <p> per language, each <p> carrying its own
    # xml:lang.
    #
    # == Header → metadata
    #
    # - date: the origDate envelope (notBefore/notAfter or the -custom
    #   twins). An origDate with no attribute is read from its own label
    #   (ECG902 "1002"): a year, a year range ("1010-1033", "991-1048/49"
    #   → 1049), or Roman centuries ("XI", "X-XI", "IV-III BC"); the label
    #   rides raw and such a date is marked "basis" => "label". Any other
    #   label stays raw only.
    # - place: the findspot — provenance[@type="found"] placeName (the
    #   ancientFindspot), else the first untyped provenance placeName, else
    #   the origPlace — named by its Georgian seg ("ancient", the name
    #   every record carries; the English seg beside as "ancient_en"); the
    #   origPlace ("origin"), the observed modernSpot ("modern", its
    #   heritage-registry URL as "heritage_ref", verbatim — not a held
    #   gazetteer) and the msIdentifier collection ("collection").
    # - facets: genre = the msContents summary (Georgian seg as the value,
    #   the English one as "english"); material and object_type (the
    #   Georgian term, its EAGLE @ref raw); execution (rs type="execution");
    #   script = the inscribed script, from the edition's @ana ("mtavruli")
    #   or the handNote's rs type="script" (ასომთავრული · ნუსხური ·
    #   მხედრული) → Asomtavruli · Nuskhuri · Mkhedruli. The edited text
    #   itself is Mkhedruli transcription whatever the stone carries.
    # - editors (the Georgian names), title_en.
    #
    # == Language — upstream's tag, staged by the registry's bands
    #
    # The corpus tags every Georgian edition "ka" and every Armenian one
    # "hy", from the 5th century to the 18th. A record whose date envelope
    # closes within the registry's Old Georgian band (oge, [430, 1100])
    # reads oge; the Armenian likewise reads xcl (Classical Armenian, [405,
    # 1100]) or axm (Middle Armenian, [1100, 1700]) when the envelope lies
    # inside. Everything else keeps the modern code (kat, hye) — the later
    # Georgian then stages by date onto ka:mid like any dated document;
    # undated and straddling records stay bare. The upstream tag rides
    # "upstream_language" whenever the code was staged. Greek, Aramaic,
    # Hebrew and Latin keep their tags (grc, arc, heb, lat).
    #
    # Translations are modern prose: Georgian (kat) and English siblings,
    # never staged.
    class EcgEpidocParser < EpidocInscriptionParser
      # Upstream tag → [[code, not_before floor or nil, not_after ceiling]]
      # (the registry bands, class note), and the modern code otherwise.
      STAGED = {
        "ka" => [["oge", nil, 1100]],
        "hy" => [["xcl", nil, 1100], ["axm", 1100, 1700]]
      }.freeze
      MODERN = { "ka" => "kat", "hy" => "hye" }.freeze
      TRANSLATION_MAP = LANGUAGE_MAP.merge("ka" => "kat", "hy" => "hye").freeze

      SCRIPTS = {
        "mtavruli" => "Asomtavruli", "asomtavruli" => "Asomtavruli", "ასომთავრული" => "Asomtavruli",
        "mtavruli-nuskhuri" => "Nuskhuri", "nuskhuri" => "Nuskhuri", "ნუსხური" => "Nuskhuri",
        "mkhedruli" => "Mkhedruli", "მხედრული" => "Mkhedruli"
      }.freeze

      ROMAN = { "I" => 1, "V" => 5, "X" => 10, "L" => 50 }.freeze
      ROMAN_LABEL = /\A(?<from>[IVXL]+)(?:\s*[-–]\s*(?<to>[IVXL]+))?\s*(?<bc>BC|B\.C\.)?\z/
      YEAR_LABEL = %r{\A(?<from>\d{1,4})(?:\s*[-–]\s*(?<to>\d{1,4})(?:/(?<tail>\d{1,2}))?)?\z}

      def initialize(urn_prefix:)
        super
        @staged = {}
      end

      private

      def title_of(doc)
        georgian = presence(doc.at_xpath("//titleStmt/title[@lang='ka']")&.text)
        english = presence(doc.at_xpath("//titleStmt/title[@lang='en']")&.text)
        return english unless georgian
        return georgian unless english

        "#{georgian} (#{english})"
      end

      # The record's staged codes are fixed here, before the edition walk
      # reads a single line (the base calls this first).
      def document_language(doc, editions)
        @staged = staged_codes(record_date(doc))
        super
      end

      def normalize_language(tag)
        tag = tag.to_s.strip
        @staged.fetch(tag) { MODERN.fetch(tag) { super } }
      end

      def staged_codes(date)
        STAGED.to_h do |tag, bands|
          from = date["not_before"]
          to = date["not_after"]
          code = bands.find do |(_code, floor, ceiling)|
            to && to <= ceiling && (floor.nil? || (from && from >= floor))
          end&.first
          [tag, code || MODERN.fetch(tag)]
        end
      end

      def header_metadata(doc)
        result = {}
        facets = build_facets(doc)
        result["facets"] = facets unless facets.empty?
        date = record_date(doc)
        result["date"] = date unless date.empty?
        place = findspot(doc)
        result["place"] = place unless place.empty?
        upstream = upstream_language(doc)
        result["upstream_language"] = upstream if upstream
        editors = doc.xpath("//titleStmt/editor[@lang='ka']").filter_map { |node| presence(node.text) }
        result["editors"] = editors unless editors.empty?
        english = presence(doc.at_xpath("//titleStmt/title[@lang='en']")&.text)
        result["title_en"] = english if english
        idno = presence(doc.at_xpath("//publicationStmt/idno[@type='filename']")&.text)
        result["idno"] = idno if idno
        result
      end

      # The edition's upstream tag when the record staged it (class note).
      def upstream_language(doc)
        tag = doc.at_xpath("//body//div[@type='edition']")&.[]("lang").to_s.strip
        STAGED.key?(tag) ? tag : nil
      end

      # -- dates ---------------------------------------------------------------

      def record_date(doc)
        dates = doc.xpath("//origin/origDate").map { |node| date_of(node) }.reject(&:empty?)
        return {} if dates.empty?

        result = dates.first.dup
        befores = dates.filter_map { |date| date["not_before"] }
        afters = dates.filter_map { |date| date["not_after"] }
        result["not_before"] = befores.min unless befores.empty?
        result["not_after"] = afters.max unless afters.empty?
        result
      end

      def date_of(node)
        date = date_from(node)
        return date if date.key?("not_before") || date.key?("not_after")

        bounds = label_bounds(date["raw"].to_s)
        return date unless bounds

        date.merge("not_before" => bounds.first, "not_after" => bounds.last, "basis" => "label")
      end

      def label_bounds(label)
        if (match = label.match(YEAR_LABEL))
          from = match[:from].to_i
          to = match[:to] ? match[:to].to_i : from
          to = ((to / 100) * 100) + match[:tail].to_i if match[:tail]
          return from.positive? && to >= from ? [from, to] : nil
        end
        match = label.match(ROMAN_LABEL) or return nil
        centuries = [match[:from], match[:to] || match[:from]].map { |numeral| roman(numeral) }
        return nil if centuries.any?(&:nil?)

        centuries = centuries.map(&:-@) if match[:bc]
        bounds = centuries.flat_map { |index| Timeline.century_bounds(index) }
        bounds.minmax
      end

      def roman(numeral)
        values = numeral.chars.map { |char| ROMAN.fetch(char) }
        total = values.each_with_index.sum do |value, index|
          values[index + 1] && values[index + 1] > value ? -value : value
        end
        total.positive? && total <= 21 ? total : nil
      end

      # -- places --------------------------------------------------------------

      def findspot(doc)
        found = doc.at_xpath("//provenance[@type='found']/placeName") ||
                doc.at_xpath("//provenance[not(@type)]/placeName[not(@type)]")
        origin = doc.at_xpath("//origin/origPlace")
        modern = doc.at_xpath("//provenance/placeName[@type='modernSpot']")
        result = {}
        { "ancient" => georgian(found) || georgian(origin), "ancient_en" => english(found),
          "origin" => georgian(origin), "modern" => georgian(modern),
          "heritage_ref" => modern&.[]("ref"),
          "collection" => doc.at_xpath("//msIdentifier/collection")&.text }.each do |key, value|
          folded = presence(value)
          result[key] = folded if folded
        end
        result
      end

      # A bilingual field's Georgian seg (else the node's own text when it
      # carries no seg at all); its English seg.
      def georgian(node)
        return nil if node.nil?

        seg = node.at_xpath(".//seg[@lang='ka']")
        return seg.text if seg
        return nil unless node.xpath(".//seg").empty?

        node.text
      end

      def english(node) = node&.at_xpath(".//seg[@lang='en']")&.text

      # -- facets --------------------------------------------------------------

      def build_facets(doc)
        facets = {}
        genre = genre_facet(doc.at_xpath("//msContents/summary"))
        facets["genre"] = genre if genre
        { "material" => "material", "object_type" => "objectType" }.each do |key, element|
          nodes = doc.xpath("//physDesc//#{element}")
          node = nodes.find { |candidate| candidate["lang"] == "ka" } || nodes.first
          entry = facet(node)
          facets[key] = entry if entry
        end
        execution = facet(doc.at_xpath("//handDesc//rs[@type='execution']"))
        facets["execution"] = execution if execution
        script = script_facet(doc)
        facets["script"] = script if script
        facets
      end

      def genre_facet(summary)
        return nil if summary.nil?

        value = presence(georgian(summary))
        gloss = presence(english(summary))
        value ||= gloss
        return nil unless value

        entry = { "value" => value }
        entry["english"] = gloss if gloss && gloss != value
        entry
      end

      def script_facet(doc)
        raws = doc.xpath("//body//div[@type='edition']/@ana").map(&:value) +
               doc.xpath("//handDesc//rs[@type='script']").map(&:text)
        raws.each do |raw|
          key = presence(raw)&.downcase
          name = SCRIPTS[key]
          return { "value" => name, "raw" => key } if name
        end
        nil
      end

      # -- translations --------------------------------------------------------

      # One entry per non-empty <p> of the translation divs, its language
      # the paragraph's own xml:lang (class note); unstaged modern codes.
      def translation_pairs(doc, anchor_suffix:)
        pairs = {}
        doc.xpath("//body//div[@type='translation']/p").each do |paragraph|
          tag = paragraph.xpath("ancestor-or-self::*[@lang][1]").first&.[]("lang").to_s.strip
          language = TRANSLATION_MAP.fetch(tag, tag)
          next unless TRANSLATION_SUFFIXES.key?(language)

          text = presence(paragraph.text)
          next if text.nil?

          list = (pairs[language] ||= [])
          list << ["p#{list.size + 1}", text, list.empty? ? anchor_suffix : nil]
        end
        pairs
      end
    end
  end
end
