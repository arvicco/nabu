# frozen_string_literal: true

require "json"
require_relative "source_read"
require_relative "runosong_xml_parser"

module Nabu
  module Adapters
    # SKVR — Suomen Kansan Vanhat Runot, "the Old Poems of the Finnish
    # People": the Finnish Literature Society's (SKS) critical edition of the
    # Finnic oral poetry recorded 1564–1939 (34 printed volumes, 1908–1948,
    # and a supplement volume, 1997), in the XML the Society publishes at
    # github.com/sks190/SKVR — "It contains 89 247 texts recorded in
    # 1564–1939" (the README). Karelian, Livvi, Ingrian, Votic and Finnish
    # runosongs, charms, laments, wedding and children's songs: the
    # material Lönnrot shaped into the Kalevala.
    #
    # == Delivery grains (the repository root)
    #
    # - sup_skvr_<volume>.xml (35 files, skvr9A markup) — TAKEN: one
    #   document per <ITEM> (one recorded text), the runosong family
    #   (RunosongXmlParser) reading it.
    # - skvr_<volume>.xml (35 files, the skvr7.dtd markup) — REJECTED by
    #   rule: the same items in an older rendering of the same volume (the
    #   item ids and lines agree one to one; the 9A files additionally mark
    #   the printed line numbers <VNSUP> and link each note call to its
    #   note). Counted per file in discovery_skips.
    # - places.csv (place key → area letter, county, parish) and
    #   collectors.csv (collector key → name) — READ: joined onto each
    #   item's p and k attributes.
    # - viitteet_180221.txt (type → poem links; "*" marks a minor or only
    #   potential link) and themetree.json (the type index as a tree) —
    #   READ: each poem's song types and their top-level classes.
    # - tyyppiluettelo.xml / .txt / _uusiversio_*.xml (the original type
    #   list, whose volume references "are not updated" — README),
    #   hakemistoviitteet.csv (empty), skvr7.dtd — not read.
    #
    # A record with no text (the edition's cross-reference entries, e.g.
    # II 339 "Luojan virsiin yhtynyt", whose <TEXT/> is empty and y="9999")
    # is skipped by rule, counted in discovery_skips.
    #
    # == What one item yields
    #
    # urn:nabu:skvr:<nro without its "skvr" prefix> (skvr01100030 →
    # urn:nabu:skvr:01100030 — volume, part, number, sub-number as the
    # edition numbers them), titled "SKVR <volume> <number>" with the first
    # printed heading (<CPT>) when the edition gives one. One passage per
    # text line in order (<doc-urn>:<n>, from 1): verse lines, headings,
    # the prose between lines and the editors' bracketed remarks, each
    # line's kind beside the verse ("caption", "prose", "editorial"); the
    # printed line number (every fifth line) rides as "line", the editors'
    # notes the line calls as "notes" — the call marker itself (#1) leaves
    # the line, its † stays.
    #
    # == The axes
    #
    # - date: the item's y attribute — the year of recording — as the
    #   :structured envelope (class-less: the recording, not the poem's
    #   composition, which oral tradition leaves undated); TMP, the edition's
    #   own date line, rides raw. y="9999" is the edition's "no year".
    # - place: LOC (the village or locality the edition prints) as "place";
    #   the place key's parish, county and area letter from places.csv as
    #   "parish", "county", "area".
    # - language: by the place key (LANGUAGE_BY_AREA / _BY_PARISH below) —
    #   the edition records the singer's place, not a language. Viena,
    #   Tver and the Novgorod area → krl; Aunus → olo, its Ludian parishes →
    #   lud and its Karelian-proper parishes → krl; the Orthodox parishes of
    #   Ladoga Karelia → krl (Salmi → olo), its Lutheran parishes fi; the
    #   Veps areas → vep; Ingria (s, t, u) → urj-fin, DECLARED coarse: its
    #   parishes held Izhorians, Votes and Lutheran Finns side by side and
    #   the edition marks none per song; everything else → fi (the Finnish
    #   provinces, the Forest Finns, Ruija and Länsi-Pohja — Kven and
    #   Meänkieli speech left on fi, declared). A place key the table lacks
    #   falls back on the volume's area (I Viena krl, II Aunus olo,
    #   III Ingria urj-fin, the rest fi).
    # - kind: the type index — each linked type's top class in
    #   themetree.json ("1. Kertovat runot", "6. Loitsut" …) as "genre",
    #   folded by config/kind_map.yml; the type ids as "types", their names
    #   as "song_types" (the variants of one song line up on them), the
    #   minor links as "minor_types".
    # - collector: COL verbatim and the collectors.csv name; INF (the
    #   singer, the circumstances) as "informant".
    #
    # == Licence
    #
    # The README, verbatim: "The SKVR data is free to use, provided that the
    # Finnish Literature Society SKS is mentioned as the original author.
    # Formally, the poems are distributed under the Creative Commons
    # Attribution 4.0 International license" → attribution. It also notes
    # that members of the Karelian, Ludic, Ingrian and Votic communities
    # "may view some uses of their traditions as inappropriate".
    #
    # == Reconciliation
    #
    # Upstream advertises 89,247 texts. The fixture trim carries 8 items in
    # four volumes (7 parsed, 1 textless skipped) and one rejected-grain
    # file; the whole-tree count is reconciled at the first real sync.
    class Skvr < Nabu::Adapter
      REPO_URL = "https://github.com/sks190/SKVR"
      URN_PREFIX = "urn:nabu:skvr:"
      TAKEN = "sup_skvr_*.xml"
      REJECTED = "skvr_*.xml"
      NRO = /\Askvr(\d+)\z/
      NO_YEAR = "9999"

      # The places.csv area letters (README "place … attribute list").
      LANGUAGE_BY_AREA = {
        "p" => "krl", # Viena (White Karelia)
        "q" => "olo", # Aunus (Olonets) — parish overrides below
        "r" => "krl", # Tver and the Novgorod area (Tver Karelian)
        "v" => "vep", # the Veps areas
        "s" => "urj-fin", "t" => "urj-fin", "u" => "urj-fin" # Ingria, declared coarse
      }.freeze
      DEFAULT_LANGUAGE = "fi"

      # Parish overrides inside the mixed areas (q Aunus, i Ladoga
      # Karelia). Ludian: the three dialect groups' parishes (the north-
      # western Onega shore, the Shuya river and Petrozavodsk, Kujärv);
      # Karelian proper: the western and northern Olonets parishes; Ladoga
      # Karelia's Orthodox parishes Karelian (Salmi Livvi), its Lutheran
      # parishes Finnish (the area default for i).
      LANGUAGE_BY_PARISH = {
        "Kontupohja" => "lud", "Suoju" => "lud", "Jalguba" => "lud", "Mäntyselkä" => "lud",
        "Petroskoi" => "lud", "Derevjannaja" => "lud", "Kuujärvi" => "lud",
        "Repola" => "krl", "Porajärvi" => "krl", "Rukajärvi" => "krl", "Paatene" => "krl",
        "Kiimaisjärvi" => "krl", "Suma" => "krl",
        "Suojärvi" => "krl", "Suistamo" => "krl", "Impilahti" => "krl", "Korpiselkä" => "krl",
        "Salmi" => "olo"
      }.freeze

      LANGUAGE_BY_VOLUME = { "I" => "krl", "II" => "olo", "III" => "urj-fin" }.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "skvr",
        name: "SKVR — Suomen Kansan Vanhat Runot (the Old Poems of the Finnish People)",
        license: "CC BY 4.0 — the README: \"The SKVR data is free to use, provided that the Finnish " \
                 "Literature Society SKS is mentioned as the original author. Formally, the poems are " \
                 "distributed under the Creative Commons Attribution 4.0 International license\"",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "runosong-xml",
        credit: "Suomen Kansan Vanhat Runot, Suomalaisen Kirjallisuuden Seura (SKS), github.com/sks190/SKVR"
      )

      def self.manifest
        MANIFEST
      end

      def initialize
        super
        @items = {}
        @tables = {}
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        each_item(workdir) do |item, path|
          next unless NRO.match?(item.nro) && textful?(item)

          yield Nabu::DocumentRef.new(source_id: manifest.id, id: urn(item), path: path,
                                      metadata: { "nro" => item.nro })
        end
      end

      def discovery_skips(workdir)
        skipped = 0
        unrecognized = 0
        notes = []
        rejected_files(workdir).each do |path|
          skipped += 1
          notes << "#{File.basename(path)}: skipped by rule — the skvr7 rendering of the volume " \
                   "its sup_skvr_ file carries"
        end
        each_item(workdir) do |item, path|
          if !NRO.match?(item.nro)
            unrecognized += 1
            notes << "#{File.basename(path)} #{item.nro.inspect}: unrecognized item id"
          elsif !textful?(item)
            skipped += 1
            notes << "#{item.nro}: skipped by rule — no text (a cross-reference entry)"
          end
        end
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: skipped, unrecognized: unrecognized, notes: notes)
      end

      def parse(document_ref)
        item = items(document_ref.path)[document_ref.metadata.fetch("nro")]
        raise ParseError, "#{document_ref.path}: no item #{document_ref.metadata['nro']}" if item.nil?

        build_document(item, document_ref, tables(File.dirname(document_ref.path)))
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

      def taken_files(workdir)
        Dir.glob(File.join(workdir, TAKEN))
      end

      def rejected_files(workdir)
        Dir.glob(File.join(workdir, REJECTED))
      end

      def each_item(workdir)
        taken_files(workdir).each do |path|
          expanded = File.expand_path(path)
          items(expanded).each_value { |item| yield item, expanded }
        end
      end

      # nro → Item for one volume file, the last file read kept (parse runs
      # ref by ref in file order; one volume is ~3 MB).
      def items(path)
        @items = { path => read_items(path) } unless @items.key?(path)
        @items.fetch(path)
      end

      def read_items(path)
        RunosongXmlParser.new.each_item(path, label: "skvr").with_object({}) do |item, all|
          all[item.nro] ||= item
        end
      end

      def textful?(item)
        item.lines.any? { |line| line.text.match?(/\p{L}/) }
      end

      def urn(item)
        "#{URN_PREFIX}#{NRO.match(item.nro)[1]}"
      end

      def build_document(item, document_ref, tables)
        place = tables[:places][item.attributes["p"]]
        language = language_for(item, place)
        document = Nabu::Document.new(
          urn: document_ref.id, language: language, title: title(item),
          canonical_path: document_ref.path, metadata: metadata(item, place, tables)
        )
        item.lines.each_with_index do |line, index|
          document << Nabu::Passage.new(
            urn: "#{document_ref.id}:#{index + 1}", language: language,
            text: Normalize.nfc(line.text), sequence: index, annotations: annotations(line)
          )
        end
        document
      end

      def title(item)
        caption = item.lines.find { |line| line.kind == "caption" }&.text
        base = "SKVR #{item.meta['OSA']} #{trim(item.meta['ID'])}".squeeze(" ").strip
        caption ? "#{base}: #{trim(caption)}" : base
      end

      def annotations(line)
        {
          "kind" => (line.kind unless line.kind == "verse"),
          "line" => line.number,
          "notes" => (line.notes.map { |note| Normalize.nfc(note) } unless line.notes.empty?)
        }.compact
      end

      def language_for(item, place)
        return volume_language(item) if place.nil?

        LANGUAGE_BY_PARISH[place[:parish]] || LANGUAGE_BY_AREA[place[:area]] || DEFAULT_LANGUAGE
      end

      def volume_language(item)
        volume = item.meta["OSA"].to_s[/\A[IVX]+/]
        LANGUAGE_BY_VOLUME.fetch(volume, DEFAULT_LANGUAGE)
      end

      def metadata(item, place, tables)
        types = tables[:types].fetch(item.nro, [])
        major = types.reject { |link| link[:minor] }.map { |link| link[:type] }
        minor = types.select { |link| link[:minor] }.map { |link| link[:type] }
        all = (major + minor).uniq
        {
          "volume" => item.meta["OSA"],
          "number" => trim(item.meta["ID"]),
          "signum" => trim(item.meta["SGN"]),
          "place" => trim(item.meta["LOC"]),
          "parish" => place&.dig(:parish),
          "county" => place&.dig(:county),
          "area" => place&.dig(:area),
          "collector" => trim(item.meta["COL"]),
          "collector_name" => tables[:collectors][item.attributes["k"]],
          "informant" => item.meta["INF"],
          "date" => date(item),
          "types" => presence(all),
          "minor_types" => presence(minor),
          "song_types" => presence(all.filter_map { |id| tables[:tree][id]&.dig(:label) }.uniq),
          "genre" => presence(all.filter_map { |id| tables[:tree][id]&.dig(:top) }.uniq),
          "notes" => presence(item.notes)
        }.compact.transform_values { |value| nfc_value(value) }
      end

      def date(item)
        year = item.attributes["y"].to_s
        return nil unless year.match?(/\A\d{4}\z/) && year != NO_YEAR

        value = Integer(year, 10)
        { "not_before" => value, "not_after" => value, "raw" => trim(item.meta["TMP"]) || year }
      end

      def presence(list)
        list.empty? ? nil : list
      end

      # The edition's fields end in ". " ("1. ", "Myrskylä. "); the trailing
      # full stop is print furniture, an abbreviation's stop ("Salminen,
      # V.") stays.
      def trim(value)
        return nil if value.nil?

        text = value.strip
        text = text.delete_suffix(".") unless text.match?(/(?:\A|[\s,])\p{Lu}\.\z/)
        text.empty? ? nil : text
      end

      def nfc_value(value)
        case value
        when String then Normalize.nfc(value)
        when Array then value.map { |entry| nfc_value(entry) }
        when Hash then value.transform_values { |entry| nfc_value(entry) }
        else value
        end
      end

      # The repository-root tables, read once per tree.
      def tables(root)
        @tables[root] ||= {
          places: read_places(root), collectors: read_collectors(root),
          types: read_links(root), tree: read_tree(root)
        }
      end

      def tsv(path)
        return [] unless File.file?(path)

        SourceRead.utf8_file(path, label: "skvr").each_line.drop(1).filter_map do |line|
          fields = line.chomp.delete_suffix("\r").split("\t", -1)
          fields unless fields.first.to_s.empty?
        end
      end

      def read_places(root)
        tsv(File.join(root, "places.csv")).to_h do |id, area, county, parish|
          [id, { area: area.to_s.strip, county: county.to_s.strip, parish: parish.to_s.strip }]
        end
      end

      def read_collectors(root)
        tsv(File.join(root, "collectors.csv")).to_h { |id, name| [id, name.to_s.strip] }
      end

      # viitteet: type id, volume, number, poem id, "*" for a minor link —
      # no header line.
      def read_links(root)
        path = Dir.glob(File.join(root, "viitteet_*.txt")).max
        return {} if path.nil?

        links = Hash.new { |hash, key| hash[key] = [] }
        SourceRead.utf8_file(path, label: "skvr").each_line do |line|
          type, _volume, _number, poem, mark = line.chomp.delete_suffix("\r").split("\t", -1)
          next if type.to_s.empty? || poem.to_s.empty?

          links[poem] << { type: type, minor: mark.to_s.strip == "*" }
        end
        links.default_proc = nil
        links
      end

      # type id → its label and its top-level class label.
      def read_tree(root)
        path = File.join(root, "themetree.json")
        return {} unless File.file?(path)

        JSON.parse(SourceRead.utf8_file(path, label: "skvr")).each_with_object({}) do |top, tree|
          walk(top, top["label"], tree)
        end
      rescue JSON::ParserError => e
        raise ParseError, "#{path}: #{e.message}"
      end

      def walk(node, top, tree)
        tree[node["id"]] = { label: node["label"].to_s.strip, top: top.to_s.strip }
        Array(node["branch"]).each { |child| walk(child, top, tree) }
      end
    end
  end
end
