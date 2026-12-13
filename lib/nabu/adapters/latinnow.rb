# frozen_string_literal: true

module Nabu
  module Adapters
    # The LatinNow adapter: the inscribed-objects database of the ERC
    # project LatinNow ("The Latinization of the North-Western Roman
    # Provinces", University of Nottingham, 2017–2023; Alex Mullen, Scott
    # Vanderbilt, Anna Willi, Pieter Houten, Simona Stoyanova), released as
    # tab-delimited table dumps on GitHub (LatinNow/LatinNowProjectData,
    # version 0.1). The documents are the inscriptions of Britain, the
    # Iberian peninsula, Gaul and the Germanies, one per inscribed object,
    # in the flattened Leiden text the release gives.
    #
    # THIS IS A THIRD-PARTY AGGREGATION. LatinNow gathered its texts from
    # other epigraphic databases (largely via EAGLE) and revised their
    # metadata: the Roman Inscriptions of Britain, Hispania Epigraphica
    # Online, PETRAE (Ausonius), Ubi Erat Lupa, IGEP (Inscripciones griegas
    # de España y Portugal), Oxford's Last Statues of Antiquity, Mullen and
    # Salomon's Etruscan and Gallo-Latin sets, Cotugno's non-Latin
    # inscriptions and the project's own. Each collection rides the
    # "collection" metadata field, and each is superseded here per
    # collection whenever a first-party route to it opens.
    #
    # == The release (census of the whole table, 2026-12-13)
    #
    # Upstream serves one database in several grains: the inscribed-object
    # table (latnow_inscrobj.txt, 129,502 rows — the count the readme
    # advertises, "a complete set of all 129,502 records"), the place
    # gazetteer (latnow_place.txt, 13,544 rows), the per-object identifier,
    # place, attribute and bibliography link tables, the original EAGLE
    # source rows (latnow_source, zipped — the pre-revision import, never
    # the document), the vocabulary tables, a MySQL DDL and a set of GIS
    # layers (geojson). The adapter takes the inscribed-object ROW as the
    # document, joins the place table (gazetteer refs) and the identifier
    # table (the cross-database ids) and reads nothing else. Accounting:
    #
    #   129,502 rows = 37,106 documents
    #     + 88,420 rows of collections held first-party: EDCS 67,053
    #       (edcs), EDH 20,940 (edh), RIG 427 (riig — every one of them
    #       carries its RIIG id)
    #     + 3,650 rows without a text (Hesperia's 1,835, IGEP 457, RIB 352,
    #       Zamora 309 and 697 others — the release carries no text for
    #       them)
    #     + 278 texts without a letter (234 are HEp's "?", text not given)
    #     + 48 HEp "GR" placeholders (Greek text not transcribed).
    #
    # The 37,106 by collection: HEpOnl 19,513, RIB (New) 15,361, PETRAE
    # 1,449, Lupa 528, Gallo-Latin 69, LatNow 57, Cotugno-Non-Latin 45,
    # Oxford Univ 39, Etruscan-Mullen & Salomon 26, IGEP 12, unlabelled 7.
    # Many of these stones are ALSO in the held edcs/edh under their own
    # editions (RIB rows carry EDCS ids on 15,101 rows): separate
    # databases, not deduplicated — the edcs doctrine; the ids ride the
    # "identifiers" metadata for the join.
    #
    # == Identity
    #
    # urn = urn:nabu:latinnow:<id_code> — the table's integer key verbatim.
    # A row whose id_code is not all digits is unrecognized (loud).
    #
    # == Text
    #
    # The "text" column, as the release gives it (canonical means
    # canonical): the collection's own flattened Leiden — "|" or "/" line
    # breaks, (expansions), [restorations], <corrections>, {superfluous}.
    # The one decoding: the export's two-character escape "\n" (IGEP, 51
    # in its 12 rows; one RIB row) becomes the line break it stands for — the
    # tab-delimited format cannot carry a raw one. Other backslashes are
    # the collections' own signs ("\|/" tally marks) and stay. One passage
    # per object.
    #
    # == Language (the record's own claim, LANGUAGE_CODES)
    #
    # The "language" column is a "|"-joined, alphabetized claim list. Each
    # label maps to a code ("?" stripped); the family label Celtic yields
    # to Celtiberian/Gaulish/British Celtic when one co-occurs. One code →
    # it. Several: Greek when Greek letters outnumber Latin ones in the
    # text, else Latin when claimed (a Latin text with a native name or
    # formula is the common case), else the one code left after Greek, else
    # the first in LANGUAGE_CODES order. No code (blank, "(unknown)",
    # "Palaeo-Hispanic") → und. The labels ride verbatim as "languages".
    # Measured over the 37,106: lat 36,292, grc 461, xib 137, xce 101,
    # xtg 63, ett 25, und 11, txr 7, xls 4, cel 4, cop 1.
    #
    # == Axes (the aggressive-mining law)
    #
    # dates — date_range_start/end (signed years; 0/0 is upstream's no
    #   date — there is no year 0) as the :structured "date" hash, with
    #   "cert" => "uncertain" when upstream's certainty is negative (6,457
    #   documents dated).
    # places — place_name as the place lane's name slot ("ancient", the
    #   edcs precedent; LatinNow's names are modern), the row's own WGS84
    #   point (37,098), and from the joined place row the Pleiades id (28,214) and
    #   the TM / GeoNames / Wikidata refs; "association" names the link
    #   kind (findspot, origin, …).
    # kind — text_type, "|"-split → the genre facet, folded in
    #   config/kind_map.yml.
    # facets — object_type, material, script, multilingualism ("|"-split),
    #   province, region. "(not assigned)" mints nothing.
    # Not read: the attribute link table (the same vocabularies the row
    # already flattens), bibliography, the date authority id, the
    # internal modified/status fields.
    #
    # == License
    #
    # readme.md, verbatim: "The data released in this repository is
    # licensed under the Creative Commons Attribute License (CC-BY-4.0)" →
    # attribution, credited to LatinNow and through it to the collections.
    #
    # == fetch
    #
    # A sparse GitFetch cone: the three tables read plus the readme — not
    # the 37 MB GIS layers or the 26 MB zipped EAGLE source table. The
    # objects table is 30 MB: discover streams it line by line recording
    # byte offsets, parse reads its one row back by offset; the place and
    # identifier tables are read once per adapter instance.
    class Latinnow < Nabu::Adapter
      REPO_URL = "https://github.com/LatinNow/LatinNowProjectData.git"
      TABLES = "LatinNowDB tables"
      OBJECTS_FILE = "#{TABLES}/latnow_inscrobj.txt".freeze
      PLACES_FILE = "#{TABLES}/latnow_place.txt".freeze
      IDENTIFIERS_FILE = "#{TABLES}/latnow_inscrobj_rel_identifier.txt".freeze
      SPARSE_PATHS = [OBJECTS_FILE, PLACES_FILE, IDENTIFIERS_FILE, "/readme.md"].freeze

      URN_PREFIX = "urn:nabu:latinnow:"
      ID = /\A\d+\z/

      # The columns read, by header name.
      COLUMNS = %w[id_code date_range_start date_range_start_cert date_range_end date_range_end_cert
                   geo_coordinates language material object_type place_name place_assoc_type_id place_id
                   province region text_type script multilingualism text text_source notes].freeze

      # The collections held first-party, skipped by rule (class note).
      HELD = { "EDCS" => "edcs", "EDH" => "edh", "RIG" => "riig" }.freeze
      GREEK_PLACEHOLDER = "GR"

      # Placeholder values that claim nothing.
      NOT_ASSIGNED = "(not assigned)"

      # The language labels (class note); order breaks the rare ties.
      LANGUAGE_CODES = {
        "Latin" => "lat", "Greek" => "grc", "Etruscan" => "ett", "Iberian" => "xib",
        "Celtiberian" => "xce", "Transalpine Gaulish" => "xtg", "British Celtic" => "cel-bry",
        "Lusitanian" => "xls", "Tartessian" => "txr", "Aquitanian" => "xaq", "Phoenician" => "phn",
        "Hebrew" => "hbo", "Palmyrene" => "arc", "Coptic" => "cop", "Old English" => "ang", "Celtic" => "cel"
      }.freeze
      CELTIC_LANGUAGES = %w[xce xtg cel-bry].freeze

      # latnow_identifier types (latnow_attribute type 5000) → metadata key.
      IDENTIFIER_TYPES = {
        "5000" => "latinnow", "5002" => "cil", "5003" => "edcs", "5004" => "edh", "5005" => "heponl",
        "5006" => "petrae", "5007" => "rib", "5008" => "tm", "5011" => "lupa", "5012" => "lsa",
        "5013" => "edr", "5015" => "riig", "5016" => "hesperia", "5017" => "igep", "5018" => "rig",
        "5019" => "ibc", "5020" => "cleo", "5021" => "igf", "5022" => "igf_mullen"
      }.freeze

      # The collection's own number titles the document: [identifier key, prefix].
      TITLE_IDS = {
        "RIB (New)" => %w[rib RIB], "HEpOnl" => %w[heponl HEpOnl], "PETRAE" => %w[petrae PETRAE],
        "Lupa" => %w[lupa Lupa], "IGEP" => ["igep", nil]
      }.freeze

      # latnow_place_assoc_type, verbatim (18 rows).
      PLACE_ASSOCIATIONS = {
        "0" => "unknown", "1" => "manual", "2" => "Country-Findspot", "3" => "Country-Modern",
        "4" => "Country-Origin", "5" => "Province-Findspot", "6" => "Province-Modern",
        "7" => "Province-Origin", "8" => "Place-Findspot", "9" => "Place-Modern", "10" => "Place Origin",
        "11" => "Region-Findspot", "12" => "Region-Modern", "13" => "Region-Origin",
        "14" => "Region-Research Area", "15" => "Civitas-Findspot", "16" => "Civitas-Origin",
        "17" => "Research Zone"
      }.freeze

      COORDINATES = /\A(-?\d+(?:\.\d+)?)\s+(-?\d+(?:\.\d+)?)\z/
      SIGNED_YEAR = /\A-?\d+\z/

      SKIP_NOTES = {
        "held:EDCS": ["EDCS row (held first-party as edcs)", "EDCS rows (held first-party as edcs)"],
        "held:EDH": ["EDH row (held first-party as edh)", "EDH rows (held first-party as edh)"],
        "held:RIG": ["RIG row (held first-party as riig)", "RIG rows (held first-party as riig)"],
        no_text: ["row without a text", "rows without a text"],
        no_letter: ["text without a letter (\"?\": text not given)", "texts without a letter (\"?\": text not given)"],
        placeholder: ["GR placeholder (Greek text not transcribed)", "GR placeholders (Greek text not transcribed)"]
      }.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "latinnow",
        name: "LatinNow — inscribed objects of the north-western Roman provinces (LatinNowProjectData)",
        license: "CC-BY-4.0 (readme.md: \"The data released in this repository is licensed under the " \
                 "Creative Commons Attribute License (CC-BY-4.0)\") — the LatinNow project (ERC, University " \
                 "of Nottingham; Alex Mullen, Scott Vanderbilt, Anna Willi, Pieter Houten, Simona " \
                 "Stoyanova); a third-party aggregation crediting its collections: RIB, Hispania " \
                 "Epigraphica Online, PETRAE, Ubi Erat Lupa, IGEP and the others named per document",
        license_class: "attribution",
        upstream_url: "https://github.com/LatinNow/LatinNowProjectData",
        parser_family: "latinnow-tsv"
      )

      def self.manifest = MANIFEST

      def self.upstream_repo_urls = [REPO_URL]

      # The document language from the record's claim list (class note).
      def self.language_for(labels, text)
        codes = labels.filter_map { |label| LANGUAGE_CODES[label] }.uniq
        codes.delete("cel") if codes.intersect?(CELTIC_LANGUAGES)
        return "und" if codes.empty?
        return codes.first if codes.size == 1

        greek = text.scan(/\p{Greek}/).size > text.scan(/\p{Latin}/).size
        return "grc" if greek && codes.include?("grc")
        return "lat" if codes.include?("lat")

        rest = codes - ["grc"]
        rest.size == 1 ? rest.first : LANGUAGE_CODES.values.find { |code| codes.include?(code) }
      end

      def initialize
        super
        @places = {}
        @identifiers = {}
      end

      def discover(workdir)
        return enum_for(:discover, workdir) unless block_given?

        walk(workdir) do |verdict, row, offset, length|
          next unless verdict == :document

          yield Nabu::DocumentRef.new(
            source_id: manifest.id, id: "#{URN_PREFIX}#{row.fetch('id_code')}",
            path: objects_path(workdir), metadata: { "offset" => offset, "length" => length }
          )
        end
      end

      def discovery_skips(workdir)
        counts = Hash.new(0)
        unrecognized = []
        walk(workdir) do |verdict, row, _offset, _length|
          case verdict
          when :document then next
          when :unrecognized then unrecognized << "#{row['id_code'].inspect}: not a digit id_code"
          else counts[verdict] += 1
          end
        end
        notes = SKIP_NOTES.filter_map do |verdict, (one, many)|
          count = counts[verdict]
          "#{count} #{count == 1 ? one : many}" if count.positive?
        end
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: counts.values.sum, unrecognized: unrecognized.size,
                                          notes: notes + unrecognized)
      end

      def parse(document_ref)
        path = document_ref.path
        header = read_header(path)
        line = SourceRead.binary_file(path) do |io|
          SourceRead.utf8_at(io, offset: document_ref.metadata.fetch("offset"),
                                 length: document_ref.metadata.fetch("length"), label: path)
        end
        row = split_row(line, header)
        urn = "#{URN_PREFIX}#{row['id_code']}"
        unless urn == document_ref.id
          raise ParseError, "#{path}: row at #{document_ref.metadata['offset']} is #{urn}, expected #{document_ref.id}"
        end

        build_document(row, document_ref, tables_dir: File.dirname(path))
      rescue ValidationError => e
        raise ParseError, "#{path}: #{document_ref.id}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: REPO_URL, workdir: workdir, progress: progress, force: force, sparse: SPARSE_PATHS)
      end

      private

      def objects_path(workdir) = File.expand_path(File.join(workdir, OBJECTS_FILE))

      # Every row with its verdict and byte location; the header line is
      # checked for the columns read.
      def walk(workdir)
        path = objects_path(workdir)
        return unless File.file?(path)

        header = nil
        offset = 0
        SourceRead.utf8_lines(path, label: "latinnow") do |line|
          length = line.bytesize
          if header.nil?
            header = parse_header(line, path)
          elsif !line.strip.empty?
            row = split_row(line, header)
            yield verdict(row), row, offset, length
          end
          offset += length
        end
      end

      def verdict(row)
        return :unrecognized unless ID.match?(row["id_code"].to_s)

        held = HELD[row["text_source"]]
        return :"held:#{row['text_source']}" if held

        text = row["text"].to_s.strip
        return :no_text if text.empty?
        return :no_letter unless text.match?(/\p{L}/)
        return :placeholder if text == GREEK_PLACEHOLDER

        :document
      end

      def read_header(path)
        SourceRead.utf8_lines(path, label: "latinnow") { |line| return parse_header(line, path) }
        raise ParseError, "#{path}: empty table"
      end

      def parse_header(line, path)
        names = line.delete_prefix("﻿").chomp.split("\t", -1)
        missing = COLUMNS - names
        raise ParseError, "#{path}: header missing columns #{missing.join(', ')}" unless missing.empty?

        names
      end

      def split_row(line, header)
        header.zip(line.chomp.split("\t", -1)).to_h
      end

      # -- document building ---------------------------------------------------

      def build_document(row, document_ref, tables_dir:)
        text = Normalize.nfc(row.fetch("text").strip.gsub("\\n", "\n"))
        labels = list(row["language"]).map { |label| label.delete_suffix("?") }.uniq
        language = self.class.language_for(labels, text)
        identifiers = identifiers_for(tables_dir, row.fetch("id_code"))
        document = Nabu::Document.new(
          urn: document_ref.id, language: language, title: title(row, identifiers),
          canonical_path: document_ref.path, metadata: metadata(row, identifiers, tables_dir)
        )
        document << Nabu::Passage.new(urn: "#{document_ref.id}:1", language: language, text: text, sequence: 0)
        document
      end

      def title(row, identifiers)
        key, prefix = TITLE_IDS[row["text_source"]]
        value = key && identifiers[key]&.first
        return "LatinNow #{row['id_code']}" unless value

        prefix ? "#{prefix} #{value}" : value
      end

      def metadata(row, identifiers, tables_dir)
        metadata = { "latinnow_id" => row.fetch("id_code") }
        { "collection" => "text_source", "notes" => "notes" }.each do |key, column|
          value = string(row[column])
          metadata[key] = Normalize.nfc(value) if value
        end
        languages = list(row["language"])
        metadata["languages"] = languages unless languages.empty?
        metadata["identifiers"] = identifiers unless identifiers.empty?
        date = date(row)
        metadata["date"] = date if date
        place = place(row, tables_dir)
        metadata["place"] = place if place
        facets = facets(row)
        metadata["facets"] = facets unless facets.empty?
        metadata
      end

      # Signed-year bounds; 0 is upstream's "no date" (class note).
      def date(row)
        not_before = year(row["date_range_start"])
        not_after = year(row["date_range_end"])
        return nil if not_before.nil? && not_after.nil?

        date = { "not_before" => not_before, "not_after" => not_after }.compact
        certainties = [row["date_range_start_cert"], row["date_range_end_cert"]]
        date["cert"] = "uncertain" if certainties.any? { |cert| cert.to_s.start_with?("-") }
        date
      end

      def year(value)
        text = string(value)
        return nil unless text&.match?(SIGNED_YEAR)

        year = Integer(text, 10)
        year.zero? ? nil : year
      end

      def place(row, tables_dir)
        place = {}
        name = string(row["place_name"])
        place["ancient"] = Normalize.nfc(name) if name
        gazetteer = places_for(tables_dir)[row["place_id"]]
        if gazetteer
          place["pleiades"] = gazetteer[:pleiades] if gazetteer[:pleiades]
          place["ref"] = gazetteer[:ref] if gazetteer[:ref]
        end
        geo = COORDINATES.match(row["geo_coordinates"].to_s.strip)
        place["geo"] = "#{geo[1]}, #{geo[2]}" if geo
        association = PLACE_ASSOCIATIONS[row["place_assoc_type_id"]]
        place["association"] = association if association && !place.empty?
        place.empty? ? nil : place
      end

      def facets(row)
        facets = {}
        { "genre" => "text_type", "object_type" => "object_type", "material" => "material",
          "script" => "script", "multilingualism" => "multilingualism" }.each do |facet, column|
          values = list(row[column]) - [NOT_ASSIGNED]
          facets[facet] = { "values" => values } unless values.empty?
        end
        %w[province region].each do |column|
          value = string(row[column])
          facets[column] = { "value" => Normalize.nfc(value) } if value
        end
        facets
      end

      def list(value)
        value.to_s.split("|").map(&:strip).reject(&:empty?).map { |item| Normalize.nfc(item) }.uniq
      end

      def string(value)
        text = value.to_s.strip
        text.empty? ? nil : text
      end

      # -- the joined tables ---------------------------------------------------

      # place_id → {pleiades:, ref:} from latnow_place (read once).
      def places_for(tables_dir)
        @places[tables_dir] ||= read_table(File.join(tables_dir, File.basename(PLACES_FILE))) do |row, places|
          pleiades = string(row["place_ref_pleiades"])
          refs = []
          tm = string(row["place_ref_tm"])
          refs << "tm:#{tm}" if tm&.match?(ID)
          string(row["place_ref_geonames"]).to_s.split("|").map(&:strip).grep(ID).each do |id|
            refs << "geonames:#{id}"
          end
          wikidata = string(row["place_ref_wikidata"])
          refs << "wikidata:#{wikidata}" if wikidata&.match?(/\AQ\d+\z/)
          places[row["id_code"]] = { pleiades: (pleiades if pleiades&.match?(ID)),
                                     ref: (refs.uniq.join(" ") unless refs.empty?) }
        end
      end

      # The identifiers of one object, {key => [values]} in table order.
      def identifiers_for(tables_dir, id)
        path = File.join(tables_dir, File.basename(IDENTIFIERS_FILE))
        index = @identifiers[tables_dir] ||= read_table(path) do |row, by_id|
          key = IDENTIFIER_TYPES[row["identifier_type_id"]]
          value = string(row["identifier_value"])
          next unless key && value

          ((by_id[row["inscrobj_id"]] ||= {})[key] ||= []) << value
        end
        index.fetch(id, {}).transform_values(&:uniq)
      end

      def read_table(path)
        table = {}
        return table unless File.file?(path)

        header = nil
        SourceRead.utf8_lines(path, label: "latinnow") do |line|
          next if line.strip.empty?

          if header
            yield header.zip(line.chomp.split("\t", -1)).to_h, table
          else
            header = line.delete_prefix("﻿").chomp.split("\t", -1)
          end
        end
        table
      end
    end
  end
end
