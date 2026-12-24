# frozen_string_literal: true

require "csv"
require_relative "source_read"
require_relative "runosong_xml_parser"

module Nabu
  module Adapters
    # ERAB — Eesti regilaulude andmebaas, the database of Estonian
    # runosongs (regilaul) compiled at the Estonian Folklore Archives of the
    # Estonian Literary Museum since 2003 (the workgroup led by Janika Oras),
    # as the archive publishes it at github.com/rahvaluule/erab: "The
    # current version of the database uploaded in github at 14.11.2023
    # contains 108969 texts" (the README). The songs, other poetic texts
    # and context notes of the archive's collections, written down in the
    # 19th and 20th centuries across the Estonian parishes, Setomaa and the
    # settlements abroad.
    #
    # == Delivery grains
    #
    # - xml_koll/<collection>.xml — "poem texts and metadata in xml
    #   structures. The texts are written in the orthography as in original
    #   collections at the archives" (README): TAKEN, one document per
    #   <ITEM> (one archive text), read by the runosong family
    #   (RunosongXmlParser). The original orthography is the text.
    # - xml/<collection>.xml — the same items "normalized by orthography":
    #   READ as a layer. Each line's normalized form rides the passage's
    #   "normalized" annotation where the two renderings of an item have the
    #   same lines (the normalization sometimes writes out an abbreviated
    #   repeat — "etc bis" — so the line counts part; such an item keeps the
    #   original only, counted in the document's "normalized" flag); the
    #   normalized file's y attribute is the item's year (the original-
    #   orthography file carries none).
    # - csv/kihelkond.csv, csv/maakond.csv, csv/laul_koht.csv — READ: each
    #   song's parishes and counties; csv/yhtlustamine_zanr_liik.csv —
    #   READ: the archive's own table unifying old genre abbreviations
    #   ("andm rl" → andmed, regilaul).
    # - csv/laul_zanr.csv, zanr.csv, hierarhia*.csv, laul_hierarhia.csv,
    #   laul_koguja.csv, koguja.csv — not read: the genre, type and collector
    #   values they key already stand in each item's own META block
    #   (ZANR, TYP_YHT, LLIIK_YHT, COL).
    # - code/make_xml.py — the converter that wrote the XML from the
    #   database dump; not read.
    #
    # An item whose text holds no letter is skipped by rule (counted in
    # discovery_skips); none occurs in the fixture sample.
    #
    # == What one item yields
    #
    # urn:nabu:erab:<nro> (the archive id: collection prefix + numbers,
    # eksc02270001 = EKS c 227 (1); an irregular id keyed by document_key),
    # titled by the archive reference with
    # the unified song type ("EKS c 227 (1): Lauliku vaev"). One passage per
    # text line, in order: verse lines, headings (CPT, the manuscript's
    # song-group headings LRYHM), prose (L) and the in-text remarks (REF —
    # speaker labels, source remarks), each non-verse line's kind beside
    # it; a manuscript page marker (PAG) rides on the following lines as
    # "page"; the archivists' notes a line calls (*1) as "notes".
    #
    # == The axes
    #
    # - date: the normalized file's y year on the :structured lane (class-
    #   less: the recording); where y is "0" or empty, the TMP date line's
    #   years ("1872-1873"); TMP rides raw.
    # - place: LOC verbatim ("Maarja-Magdaleena khk., Saare v.") as "place";
    #   laul_koht's parishes and counties as "parishes" / "counties".
    # - language: et, or vro (→ et/vro by the registry codemap) when every
    #   parish or county the song is tied to lies in the South Estonian
    #   area — the Mulgi, Tartu and Võru dialect parishes and Setomaa
    #   (SOUTH_ESTONIAN below); a song tied to no place, or to northern and
    #   southern places at once, stays et.
    # - kind: the item's ZANR (empty = the database's default class,
    #   regilaul — the archive marks a genre only where the text is not a
    #   plain runosong), unified through the archive's own table, as
    #   "genre", folded by config/kind_map.yml; LLIIK_YHT (the song classes)
    #   as "song_class", TYP_YHT (the unified song type) as "song_type".
    # - people: COL as "collector", the singer's name and age line (NIMI,
    #   ELUL) as "singer" / "singer_note".
    #
    # == Licence
    #
    # None stated: the README, the repository (no LICENSE file, no licence
    # field) and the database's web page (folklore.ee/regilaul/andmebaas)
    # carry no terms. The texts are traditional songs written down in the
    # 19th–20th centuries, published openly by the holding archive itself;
    # held for private research and credited → research_private.
    #
    # == Reconciliation
    #
    # Upstream advertises 108,969 texts; the held tree (2026-12-24) reads
    # 108,966 taken (19 of them under an irregular id, NRO below) and 3
    # textless items skipped by rule — 0 unrecognized.
    class Erab < Nabu::Adapter
      REPO_URL = "https://github.com/rahvaluule/erab"
      URN_PREFIX = "urn:nabu:erab:"
      TAKEN_DIR = "xml_koll"
      NORMALIZED_DIR = "xml"
      CSV_DIR = "csv"
      # An item id: the collection prefix, then the number. Besides the plain
      # form, the files carry 19 ids of irregular form (read 2026-12-24):
      # joined items ("e0001422406-7", "era218100091-12"), a dot
      # ("era2166.00510027"), and a comma, space or "?" left inside the
      # number ("estk0803512, 4", "estk 803540005", "estk100355000?").
      NRO = /\A[A-Za-z]+[A-Za-z0-9 .,?-]*[A-Za-z0-9?]\z/
      KEY_JUNK = /[^A-Za-z0-9.-]+/
      DEFAULT_GENRE = "regilaul"
      UNKNOWN_PLACE = "-1"

      # The South Estonian dialect area by the archive's parish names
      # (et.wikipedia, Mulgi murre and Tartu murre; the Võru parishes are
      # Võrumaa's), and Setomaa, which the archive keys as a county.
      SOUTH_ESTONIAN = %w[
        Helme Karksi Halliste Tarvastu Paistu
        Sangaste Otepää Kambja Võnnu Rõngu Rannu Puhja Nõo Tartu-Maarja
        Hargla Kanepi Karula Põlva Rõuge Räpina Urvaste Vastseliina
        Võrumaa Setumaa
      ].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "erab",
        name: "ERAB — Eesti regilaulude andmebaas (the Estonian runosong database)",
        license: "unstated — the repository (no LICENSE file), its README and the database's web page " \
                 "(folklore.ee/regilaul/andmebaas) state no terms; traditional songs written down in the " \
                 "19th–20th centuries, published by the holding archive → local research ingest, credited",
        license_class: "research_private",
        upstream_url: REPO_URL,
        parser_family: "runosong-xml",
        credit: "Eesti regilaulude andmebaas, Eesti Kirjandusmuuseumi Eesti Rahvaluule Arhiiv " \
                "(the workgroup led by Janika Oras), github.com/rahvaluule/erab"
      )

      def self.manifest
        MANIFEST
      end

      # Whether +nro+ is an item id the adapter takes (NRO above).
      def self.taken_id?(nro) = NRO.match?(nro.to_s)

      # The document key under urn:nabu:erab: — the id itself, with every run
      # of characters other than letters, digits, "." and "-" turned to "_"
      # and a trailing one dropped ("estk0803512, 4" → estk0803512_4,
      # "estk100355000?" → estk100355000). No such key collides with a plain
      # id of the held tree.
      def self.document_key(nro) = nro.gsub(KEY_JUNK, "_").delete_suffix("_")

      def initialize
        super
        @items = {}
        @tables = {}
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        each_item(workdir) do |item, path|
          next unless self.class.taken_id?(item.nro) && textful?(item)

          yield Nabu::DocumentRef.new(source_id: manifest.id, id: "#{URN_PREFIX}#{self.class.document_key(item.nro)}",
                                      path: path,
                                      metadata: { "nro" => item.nro })
        end
      end

      def discovery_skips(workdir)
        skipped = 0
        unrecognized = 0
        notes = []
        each_item(workdir) do |item, path|
          if !self.class.taken_id?(item.nro)
            unrecognized += 1
            notes << "#{File.basename(path)} #{item.nro.inspect}: unrecognized item id"
          elsif !textful?(item)
            skipped += 1
            notes << "#{item.nro}: skipped by rule — no text"
          end
        end
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: skipped, unrecognized: unrecognized, notes: notes)
      end

      def parse(document_ref)
        nro = document_ref.metadata.fetch("nro")
        item = items(document_ref.path)[nro]
        raise ParseError, "#{document_ref.path}: no item #{nro}" if item.nil?

        root = File.dirname(document_ref.path, 2)
        normalized = items(normalized_path(document_ref.path))[nro]
        build_document(item, normalized, document_ref, tables(root))
      rescue ValidationError, Normalize::EncodingError => e
        raise ParseError, "#{document_ref.path}: #{document_ref.id}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force)
      end

      private

      def repo_url
        manifest.upstream_url
      end

      def each_item(workdir)
        Dir.glob(File.join(workdir, TAKEN_DIR, "*.xml")).each do |path|
          expanded = File.expand_path(path)
          items(expanded).each_value { |item| yield item, expanded }
        end
      end

      def normalized_path(path)
        File.join(File.dirname(path, 2), NORMALIZED_DIR, File.basename(path))
      end

      # nro → Item per file; the last two files read are kept (an item's
      # original and its normalized rendering; the largest file is 44 MB).
      def items(path)
        unless @items.key?(path)
          @items.shift while @items.size >= 2
          @items[path] = File.file?(path) ? read_items(path) : {}
        end
        @items.fetch(path)
      end

      def read_items(path)
        RunosongXmlParser.new.each_item(path, label: "erab").with_object({}) do |item, all|
          all[item.nro] ||= item
        end
      end

      def textful?(item)
        item.lines.any? { |line| line.text.match?(/\p{L}/) }
      end

      def build_document(item, normalized, document_ref, tables)
        places = places(item.nro, tables)
        language = language_for(places)
        layer = aligned?(item, normalized) ? normalized.lines : nil
        document = Nabu::Document.new(
          urn: document_ref.id, language: language, title: title(item),
          canonical_path: document_ref.path,
          metadata: metadata(item, normalized, places, tables).merge("normalized" => !layer.nil?)
        )
        item.lines.each_with_index do |line, index|
          document << Nabu::Passage.new(
            urn: "#{document_ref.id}:#{index + 1}", language: language,
            text: Normalize.nfc(line.text), sequence: index,
            annotations: annotations(line, layer && layer[index])
          )
        end
        document
      end

      def aligned?(item, normalized)
        return false if normalized.nil? || normalized.lines.size != item.lines.size

        normalized.lines.zip(item.lines).all? { |norm, orig| norm.kind == orig.kind }
      end

      def title(item)
        reference = item.meta["ID"] || item.nro
        type = item.meta["TYP_YHT"]
        type ? "#{reference}: #{type}" : reference
      end

      def annotations(line, normalized)
        norm = normalized && normalized.text != line.text ? Normalize.nfc(normalized.text) : nil
        {
          "kind" => (line.kind unless line.kind == "verse"),
          "page" => line.page,
          "notes" => (line.notes.map { |note| Normalize.nfc(note) } unless line.notes.empty?),
          "normalized" => norm
        }.compact
      end

      # vro when every place claim (one laul_koht row: a parish with its
      # county, or a county alone) names a South Estonian parish or county.
      def language_for(places)
        claims = places[:claims]
        return "et" if claims.empty?

        claims.all? { |claim| claim.any? { |name| SOUTH_ESTONIAN.include?(name) } } ? "vro" : "et"
      end

      # laul_koht rows → parish and county names; each row is one place
      # claim (its parish with the parish's county, or a county alone).
      def places(nro, tables)
        rows = tables[:links].fetch(nro, [])
        claims = rows.filter_map do |parish_id, county_id|
          parish = tables[:parishes][parish_id] unless parish_id.to_s.empty? || parish_id == UNKNOWN_PLACE
          county_key = parish ? parish[:county] : county_id
          county = tables[:counties][county_key] unless county_key.to_s.empty? || county_key == UNKNOWN_PLACE
          names = [parish&.dig(:name), county].compact
          names unless names.empty?
        end
        parishes = rows.filter_map { |parish_id, _| tables[:parishes][parish_id]&.dig(:name) }.uniq
        counties = claims.filter_map(&:last).uniq
        { claims: claims, parishes: parishes, counties: counties }
      end

      def metadata(item, normalized, places, tables)
        meta = item.meta
        {
          "reference" => meta["ID"],
          "place" => meta["LOC"],
          "parishes" => presence(places[:parishes]),
          "counties" => presence(places[:counties]),
          "collector" => meta["COL"],
          "singer" => meta["NIMI"],
          "singer_note" => meta["ELUL"],
          "date" => date(normalized, meta["TMP"]),
          "song_type" => meta["TYP_YHT"],
          "song_type_original" => meta["TYP"],
          "type_note" => meta["TYP_MRKS"],
          "song_class" => presence(meta["LLIIK_YHT"].to_s.split(" ; ").map(&:strip).reject(&:empty?)),
          "genre" => genres(meta["ZANR"], tables),
          "genre_raw" => meta["ZANR"],
          "notes" => presence(item.notes)
        }.compact.transform_values { |value| nfc_value(value) }
      end

      # The ZANR field: empty → the default class; a raw label the
      # archive's unification table knows → its zanr1..3; else the label's
      # "/"-separated parts verbatim.
      def genres(raw, tables)
        label = raw.to_s.strip
        return [DEFAULT_GENRE] if label.empty?

        tables[:unify][label] || label.split("/").map(&:strip).reject(&:empty?)
      end

      def date(normalized, tmp)
        year = normalized&.attributes&.fetch("y", nil).to_s
        if year.match?(/\A\d{4}\z/) && year.to_i.positive?
          value = Integer(year, 10)
          return { "not_before" => value, "not_after" => value, "raw" => tmp || year }
        end
        years = tmp.to_s.scan(/(?<!\d)1[5-9]\d\d(?!\d)/).map(&:to_i)
        return nil if years.empty?

        { "not_before" => years.min, "not_after" => years.max, "raw" => tmp }
      end

      def presence(list)
        list.empty? ? nil : list
      end

      def nfc_value(value)
        case value
        when String then Normalize.nfc(value)
        when Array then value.map { |entry| nfc_value(entry) }
        when Hash then value.transform_values { |entry| nfc_value(entry) }
        else value
        end
      end

      def tables(root)
        @tables[root] ||= {
          parishes: csv(root, "kihelkond.csv").to_h do |row|
            [row["kihelkond_id"], { name: row["nimi"].to_s.strip, county: row["maakond_id"] }]
          end,
          counties: csv(root, "maakond.csv").to_h { |row| [row["maakond_id"], row["nimi"].to_s.strip] },
          links: read_links(root),
          unify: read_unify(root)
        }
      end

      def csv(root, name)
        path = File.join(root, CSV_DIR, name)
        return [] unless File.file?(path)

        CSV.parse(SourceRead.utf8_file(path, label: "erab"), headers: true)
      rescue CSV::MalformedCSVError => e
        raise ParseError, "#{path}: #{e.message}"
      end

      def read_links(root)
        csv(root, "laul_koht.csv").each_with_object({}) do |row, links|
          (links[row["laul_id"]] ||= []) << [row["kihelkond_id"].to_s, row["maakond_id"].to_s]
        end
      end

      def read_unify(root)
        csv(root, "yhtlustamine_zanr_liik.csv").each_with_object({}) do |row, unify|
          genres = [row["zanr1"], row["zanr2"], row["zanr3"]].map(&:to_s).map(&:strip).reject(&:empty?)
          unify[row["zanr_vana"].to_s.strip] = genres unless genres.empty?
        end
      end
    end
  end
end
