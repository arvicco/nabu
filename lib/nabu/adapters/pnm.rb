# frozen_string_literal: true

require "digest"
require "erb"
require_relative "corph_sql_parser"
require_relative "../fetch/file_fetch"

module Nabu
  module Adapters
    # Persons and Names of the Middle Kingdom and early New Kingdom (PNM) —
    # Alexander Ilin-Tomich's prosopographic database (Johannes Gutenberg-
    # Universität Mainz; pnm.uni-mainz.de), version 6 of 2025-07-04 on
    # Zenodo (record 15806808, concept 10.5281/zenodo.1411391): the
    # Egyptian personal names, titles and persons attested in the written
    # sources of Mentuhotep II to Amenhotep III, every attestation tied to
    # the inscribed object it stands on.
    #
    # == The shape decision (the v6 dump's own tables, censused 2026-11-29)
    #
    #   inscriptions 18,680 — an inscription on a physical object (title =
    #     the object's collection designation, "Louvre C 58"), with its
    #     genre (text_content), script, dating and places
    #   attestations 60,488 — one person attested in one inscription: the
    #     string of titles and the name as written there, gender, role
    #   spellings_attestations_xref 56,477 → spellings 21,700 → personal_names
    #     7,933 (the hieroglyphic spelling in MdC, the name's lexicon entry:
    #     translation, Ranke number)
    #   titles_att 40,262 → titles 4,689 (each title of the string, with its
    #     translation and Ward/Fischer number)
    #   persons_attestations_xref 13,231 → persons 3,828 (dossiers of a person
    #     attested in more than one source)
    #   bonds 25,064 (kinship and dependency between attestations: ChildOf,
    #     SiblingOf, SpouseOf …)
    #   objects 21,971 · objects_inscriptions_xref 22,008 · inv_nos 17,910 ·
    #     collections 390 · places 367 · biblio_refs 60,827 · publications 5,403
    #   (supporting: thesauri 561, criteria 187, find_groups 699, workshops
    #   83, name_types 637, title_relations 4,231, persons_bonds 1,715, info
    #   11; the *_temp tables are the site's scratch tables)
    #
    # Taken as DOCUMENTS = INSCRIPTIONS, PASSAGES = ATTESTATIONS: the
    # attestation is the unit every other table hangs on, and as a passage
    # its text — the titles and the name as written ("ḫtmw-bjtj; jmj-rꜣ
    # ꜣḥwt dd-tw") — lands in the full-text index, with the hieroglyphic
    # spellings, the name and title records, the dossiers and the bonds as
    # annotations; the inscription carries the date and place axes. A names
    # dictionary or a person-index slice would each serve one table well
    # and leave the inscriptions, dates and places out; both remain
    # possible later lanes over the same pinned dump (the names lexicon,
    # the 3,828 dossiers — today they ride the passages' annotations).
    #
    # == Delivery grains (the Zenodo record's files)
    #
    #   * the Ver 6 MySQL dump (58,885,974 B) — TAKEN, the smallest file
    #     that carries the whole content
    #   * the Ver 6 Turtle export (281,526,156 B) — a re-expression of the
    #     same database through the R2RML mappings; rejected by rule
    #   * spellings.tar (180,230,144 B) — PNG renderings of the spellings
    #     drawn with JSesh (the MdC codes ride the dump); rejected by rule
    #   * the Ver 1–5 dumps — superseded releases; rejected by rule
    #   * pnm.owl / pnm.owl.ttl (the ontology), pnm.r2rml6.ttl (the
    #     mappings), Database structure.pdf — documentation; rejected by rule
    # Only the dump is fetched; a stray copy of any other grain in the
    # workdir is counted in discovery_skips by these rules.
    #
    # Inside the dump: 14 inscriptions attest no person (objects listed
    # for their royal names or find context) and mint no document —
    # skipped by rule; 10 attestations carry neither a title nor a name and
    # mint no passage (counted on the document). Reconciliation (whole-dump
    # dry parse 2026-11-29): 18,666 documents + 14 skipped = the dump's
    # 18,680 inscriptions; 60,478 passages + 10 textless = its 60,488
    # attestations. Upstream advertises version 6 as "249 persons" more than
    # version 5 and counts nothing else.
    #
    # == Dates — dynasty grain, deliberately
    #
    # Every inscription carries a dating label ("13th Dyn.", "Amenemhat
    # III nj-mꜣꜥt-rꜥ jmn-m-ḥꜣt", "SIP or early 18th Dyn.") and two sort
    # codes from PNM's own thesaurus: dynasty × 100 + reign ordinal (1206
    # = Amenemhat III; 800 = the First Intermediate Period). The codes are
    # ORDINAL, never years; the date envelope takes the start code's
    # dynasty and the end code's dynasty through DYNASTY_BANDS — the TLA
    # thesaurus bounds the held aed headers write (the same convention as
    # the 5th/6th Dynasty rows of config/period_bands.yml). Declared
    # coarse: a reign-dated inscription gets its dynasty's band, the label
    # rides verbatim as raw. "mixed" (one inscription) is upstream's
    # non-claim and mints no date.
    #
    # == Places
    #
    # The place claim is the object's provenance or installation place
    # (inst_prov_temp), else its production place (orig_prod_temp),
    # resolved through the places table to its WGS84 point, Trismegistos
    # geo id and Pleiades id; the owner's origin and the region ride as
    # metadata only.
    #
    # == License
    #
    # The Zenodo record: license cc-by-4.0. The site footer
    # (https://pnm.uni-mainz.de/info), verbatim: "Copyright 2024 Alexander
    # Ilin-Tomich. Content licensed under CC BY 4.0, except for logos." →
    # class attribution.
    class Pnm < Nabu::Adapter
      SLUG = "pnm"
      RECORD_URL = "https://zenodo.org/records/15806808"
      FILENAME = "Persons and Names of the Middle Kingdom Ver 6 2025-07-04.sql"
      DUMP_URL = "https://zenodo.org/api/records/15806808/files/#{ERB::Util.url_encode(FILENAME)}/content".freeze
      DUMP_SHA256 = "40570dca524b15ede7f39b2ea6b7b6fb303885554679fb337ce06a364d532e80"
      URN_PREFIX = "urn:nabu:pnm:"
      SITE = "https://pnm.uni-mainz.de"
      LANGUAGE = "egy"

      # PNM's record ids carry their table's id in the high bits (the
      # CREATE TABLE comments' "__table_id: N__"): public id = id − N·2²³,
      # the number the site and the RDF export use (inscription 2 = Louvre
      # C 58 = https://pnm.uni-mainz.de/inscription/2).
      ID_STRIDE = 1 << 23
      TABLE_IDS = { inscription: 4, attestation: 8, person: 27 }.freeze

      # The TLA thesaurus dynasty bounds (signed years, BCE negative), as
      # the held aed headers write them: "4. Dyn." -2655/-2521, "6. Dyn."
      # -2363/-2233, "Erste Zwischenzeit" -2186/-2027, "11. Dyn.
      # (Gesamtzeitraum)" -2135/-1993, "12. Dyn." -1992/-1794, "13. / 14.
      # Dynastie" -1793/-1650, "15. / 16. / 17. Dynastie" -1649/-1551,
      # "18. Dyn." -1550/-1293, "19. Dyn." -1292/-1187, "20. Dyn."
      # -1186/-1071, "21. Dyn." -1070/-946. Keyed by PNM's sort-code
      # dynasty (8 = PNM's First Intermediate Period code).
      DYNASTY_BANDS = {
        4 => [-2655, -2521], 6 => [-2363, -2233], 8 => [-2186, -2027],
        11 => [-2135, -1993], 12 => [-1992, -1794], 13 => [-1793, -1650], 14 => [-1793, -1650],
        15 => [-1649, -1551], 16 => [-1649, -1551], 17 => [-1649, -1551],
        18 => [-1550, -1293], 19 => [-1292, -1187], 20 => [-1186, -1071], 21 => [-1070, -946]
      }.freeze

      # Dating labels that are upstream's non-claims (no date minted).
      UNDATED_LABELS = %w[mixed Uncertain].freeze

      # The record's other files, recognized by name and skipped by rule.
      REJECTED_GRAINS = [
        [/\APersons and Names of the Middle Kingdom Ver \d+ [\d-]+\.ttl\z/,
         "the Turtle export — a re-expression of the dump through the R2RML mappings"],
        [/\Aspellings\.tar\z/, "PNG renderings of the spellings drawn with JSesh — the MdC codes ride the dump"],
        [/\APersons and Names of the Middle Kingdom Ver [1-5] [\d-]+\.sql\z/, "a superseded release of the dump"],
        [/\Apnm\.owl(\.ttl)?\z/, "the ontology — documentation"],
        [/\Apnm\.r2rml\d*\.ttl\z/, "the R2RML mappings — documentation"],
        [/\ADatabase structure\.pdf\z/, "the structure description — documentation"]
      ].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Persons and Names of the Middle Kingdom and early New Kingdom (PNM, version 6)",
        license: "CC BY 4.0. The Zenodo record (#{RECORD_URL}): license cc-by-4.0; the site footer " \
                 "(#{SITE}/info), verbatim: \"Copyright 2024 Alexander Ilin-Tomich. Content licensed " \
                 "under CC BY 4.0, except for logos.\"",
        license_class: "attribution",
        upstream_url: RECORD_URL,
        parser_family: "corph-sql",
        credit: "Alexander Ilin-Tomich, Persons and Names of the Middle Kingdom and early New Kingdom, " \
                "version 6 (2025-07-04), Johannes Gutenberg-Universität Mainz, doi:10.5281/zenodo.15806808"
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: FILENAME, zip_url: DUMP_URL, metadata_url: nil,
          state_subdir: "", state_file: Nabu::FileFetch::STATE_FILE
        )]
      end

      # The public number of an internal record id.
      def self.public_id(id, table)
        Integer(id) - (TABLE_IDS.fetch(table) * ID_STRIDE)
      end

      # +dump_sha256+ exists for the WebMock'd fetch tests — real syncs keep
      # the frozen pin.
      def initialize(dump_sha256: DUMP_SHA256)
        super()
        @dump_sha256 = dump_sha256
        @corpus = {}
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        dump = dump_path(workdir) or return
        corpus = corpus_for(dump)
        attested = corpus.inscriptions.each_value.select { |row| attested?(corpus, row) }
        numbers = attested.map { |row| self.class.public_id(row["inscriptions_id"], :inscription) }
        numbers.sort.each do |number|
          block.call(Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{number}",
                                           path: File.expand_path(dump), metadata: { "pnm_id" => number }))
        end
      end

      def discovery_skips(workdir)
        return DiscoverySkips.new unless File.directory?(workdir)

        notes = []
        unknown = []
        Dir.children(workdir).sort.each do |name|
          next if name == FILENAME || name.start_with?(".") || !File.file?(File.join(workdir, name))

          rule = REJECTED_GRAINS.find { |pattern, _| pattern.match?(name) }
          rule ? notes << "#{name}: #{rule[1]} — skipped by rule" : unknown << "#{name}: not a PNM grain — review"
        end
        if (dump = dump_path(workdir))
          corpus = corpus_for(dump)
          personless = corpus.inscriptions.each_value.reject { |row| attested?(corpus, row) }
          personless.each do |row|
            notes << "inscription #{self.class.public_id(row['inscriptions_id'], :inscription)} " \
                     "(#{row['title']}): attests no person — skipped by rule"
          end
        end
        DiscoverySkips.new(skipped_by_rule: notes.size, unrecognized: unknown.size, notes: notes + unknown)
      end

      def parse(document_ref)
        corpus = corpus_for(document_ref.path)
        number = Integer(document_ref.id.delete_prefix(URN_PREFIX), 10)
        row = corpus.inscriptions[number + (TABLE_IDS[:inscription] * ID_STRIDE)]
        raise ParseError, "#{document_ref.path}: no inscription row for #{document_ref.id}" unless row

        build_document(corpus, row, document_ref)
      rescue ArgumentError, Nabu::ValidationError => e
        raise ParseError, "#{document_ref.path}: #{document_ref.id}: #{e.message}"
      end

      # FileFetch phases run separately so the sha pin verifies BEFORE the
      # tree mutates (the baxter-sagart choreography).
      def fetch(workdir, progress: nil, force: false)
        fetch = FileFetch.new(url: DUMP_URL, dir: workdir, filename: FILENAME,
                              attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress)
        fetch.prepare!
        verify_pin!(fetch)
        guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
        fetch.complete!
        FetchReport.new(sha: fetch.sha, fetched_at: Time.now, notes: attic_notes(fetch.atticked))
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "pnm fetch failed into #{workdir}: #{e.message}"
      end

      private

      Corpus = Data.define(:inscriptions, :attestations, :spellings_by_att, :spellings, :names,
                           :titles_by_att, :titles, :persons_by_att, :persons, :bonds_by_att,
                           :att_inscription, :objects_by_ins, :objects, :inv_by_object, :collections,
                           :biblio_by_ins, :publications, :places)
      private_constant :Corpus

      # An inscription mints a document only when one of its attestations
      # carries text (a title or a name).
      def attested?(corpus, row)
        corpus.attestations.fetch(row["inscriptions_id"], []).any? { |att| !passage_text(att).empty? }
      end

      def dump_path(workdir)
        path = File.join(workdir, FILENAME)
        File.file?(path) ? path : nil
      end

      def corpus_for(path)
        @corpus[path] ||= load_corpus(path)
      end

      # One streaming pass per table (CorphSqlParser), memoized per dump.
      def load_corpus(path)
        sql = CorphSqlParser.new(path)
        attestations = grouped(sql, "attestations", "inscriptions_id")
        Corpus.new(
          inscriptions: keyed(sql, "inscriptions", "inscriptions_id"),
          attestations: attestations,
          spellings_by_att: grouped(sql, "spellings_attestations_xref", "attestations_id"),
          spellings: keyed(sql, "spellings", "spellings_id"),
          names: keyed(sql, "personal_names", "personal_names_id"),
          titles_by_att: grouped(sql, "titles_att", "attestations_id"),
          titles: keyed(sql, "titles", "titles_id"),
          persons_by_att: grouped(sql, "persons_attestations_xref", "attestations_id"),
          persons: keyed(sql, "persons", "persons_id"),
          bonds_by_att: grouped(sql, "bonds", "subject_id"),
          att_inscription: attestations.each_with_object({}) do |(ins, rows), map|
            rows.each { |att| map[att["attestations_id"]] = ins }
          end,
          objects_by_ins: grouped(sql, "objects_inscriptions_xref", "inscriptions_id"),
          objects: keyed(sql, "objects", "objects_id"),
          inv_by_object: grouped(sql, "inv_nos", "objects_id"),
          collections: keyed(sql, "collections", "collections_id"),
          biblio_by_ins: grouped(sql, "biblio_refs", "object_id"),
          publications: keyed(sql, "publications", "publications_id"),
          places: keyed(sql, "places", "place_name")
        )
      end

      def keyed(sql, table, key)
        sql.each_row(table).to_h { |row| [row.fetch(key), row] }
      end

      def grouped(sql, table, key)
        sql.each_row(table).with_object({}) { |row, map| (map[row.fetch(key)] ||= []) << row }
      end

      # -- the document --------------------------------------------------------

      def build_document(corpus, row, document_ref)
        attestations = corpus.attestations.fetch(row["inscriptions_id"], []).sort_by { |att| att["attestations_id"] }
        texted = attestations.filter_map do |att|
          text = passage_text(att)
          [att, text] unless text.empty?
        end
        metadata = document_metadata(corpus, row, document_ref, attestations.size - texted.size)
        document = Nabu::Document.new(urn: document_ref.id, language: LANGUAGE, title: nfc(row["title"]),
                                      canonical_path: document_ref.path, metadata: metadata)
        texted.each_with_index do |(att, text), sequence|
          document << passage(corpus, att, document_ref.id, text, sequence)
        end
        document
      end

      def document_metadata(corpus, row, document_ref, textless)
        number = document_ref.metadata.fetch("pnm_id")
        metadata = {
          "pnm_id" => number, "url" => "#{SITE}/inscription/#{number}",
          "text_content" => nfc(row["text_content"]), "script" => nfc(row["script"]),
          "dating" => nfc(row["dating"]), "dating_note" => nfc(row["dating_note"]),
          "date" => date_claim(row),
          "origin" => nfc(row["origin"]), "origin_note" => nfc(row["origin_note"]),
          "provenance" => nfc(row["inst_prov_temp"]), "production_place" => nfc(row["orig_prod_temp"]),
          "region" => nfc(row["region_temp"]), "place" => place_claim(corpus, row),
          "objects" => objects(corpus, row), "bibliography" => bibliography(corpus, row),
          "tm_text" => row["tmtexts_id"] && "https://www.trismegistos.org/text/#{row['tmtexts_id']}",
          "tla" => row["tla"], "note" => nfc(row["note"]),
          "attestations_without_text" => textless.positive? ? textless : nil,
          "facets" => facets(row)
        }
        metadata.reject { |_, value| value.nil? || value == [] || value == {} }
      end

      # [not_before, not_after] from the sort codes' dynasties (class note).
      def date_claim(row)
        label = nfc(row["dating"])
        return nil if label.nil? || UNDATED_LABELS.include?(label)

        start = dynasty_band(row["dating_sort_start"])
        stop = dynasty_band(row["dating_sort_end"])
        return nil unless start && stop

        { "not_before" => start.first, "not_after" => stop.last, "raw" => label }
      end

      def dynasty_band(code)
        code.is_a?(Integer) ? DYNASTY_BANDS[code / 100] : nil
      end

      # The lect facet: the AES period vocabulary, minted only when both
      # sort codes fall in one period (a straddle stays bare egy).
      def facets(row)
        start = row["dating_sort_start"]
        stop = row["dating_sort_end"]
        return nil unless start.is_a?(Integer) && stop.is_a?(Integer) && !UNDATED_LABELS.include?(row["dating"])

        period = if stop < 900 then "ok-fip"
                 elsif start >= 1100 && stop < 1800 then "mk-sip"
                 elsif start >= 1800 then "nk"
                 end
        period && { "period" => { "value" => period, "raw" => nfc(row["dating"]) } }
      end

      def place_claim(corpus, row)
        name = nfc(row["inst_prov_temp"]) || nfc(row["orig_prod_temp"])
        return nil unless name

        place = corpus.places[name] || {}
        lat = place["wgs84_latitude"]
        lon = place["wgs84_longitude"]
        {
          "ancient" => name,
          "pleiades" => place["pleiades_id"]&.to_s,
          "ref" => place["tm_geoid"] && "https://www.trismegistos.org/place/#{place['tm_geoid']}",
          "geo" => lat && lon ? "#{lat}, #{lon}" : nil
        }.compact
      end

      def objects(corpus, row)
        corpus.objects_by_ins.fetch(row["inscriptions_id"], []).filter_map do |link|
          object = corpus.objects[link["objects_id"]] or next
          {
            "title" => nfc(object["title"]), "type" => nfc(object["object_type"]),
            "subtype" => nfc(object["object_subtype"]), "material" => nfc(object["material"]),
            "dimensions_mm" => dimensions(object), "provenance" => nfc(object["provenance"]),
            "inventory" => inventory(corpus, object)
          }.reject { |_, value| value.nil? || value == [] || value == {} }
        end
      end

      # Upstream writes 0 for an unmeasured dimension — no value, never 0 mm.
      def dimensions(object)
        measures = %w[height width length thickness].to_h { |key| [key, object[key]] }
        measures.select { |_, value| value.is_a?(Integer) && value.positive? }
      end

      def inventory(corpus, object)
        corpus.inv_by_object.fetch(object["objects_id"], []).map do |inv|
          collection = corpus.collections[inv["collections_id"]]
          [collection && nfc(collection["title"]), nfc(inv["inv_no"])].compact.join(" ")
        end
      end

      def bibliography(corpus, row)
        corpus.biblio_by_ins.fetch(row["inscriptions_id"], []).sort_by { |ref| ref["order_value"].to_i }.map do |ref|
          source = corpus.publications[ref["source_id"]]
          cited = [source && nfc(source["author_year"]), nfc(ref["source_title"]), nfc(ref["source_url"])].compact.first
          entry = [cited, nfc(ref["pages"])].compact.join(", ")
          kind = nfc(ref["reference_type"])
          kind ? "#{entry} (#{kind})" : entry
        end.reject(&:empty?)
      end

      # -- the passage ---------------------------------------------------------

      # The titles then the name, as the inscription writes them.
      def passage_text(att)
        [att["title_string"], att["personal_name"]].filter_map { |part| nfc(part) }.join(" ")
      end

      def passage(corpus, att, doc_urn, text, sequence)
        number = self.class.public_id(att["attestations_id"], :attestation)
        annotations = {
          "pnm_attestation" => number, "gender" => att["gender"], "role" => nfc(att["status"]),
          "titles" => titles(corpus, att), "name" => nfc(att["personal_name"]),
          "names" => names(corpus, att), "epithet" => nfc(att["epithet"]),
          "location" => nfc(att["location"]), "representation" => nfc(att["representation"]),
          "note" => nfc(att["note"]), "persons" => persons(corpus, att), "bonds" => bonds(corpus, att)
        }.reject { |_, value| value.nil? || value == [] }
        Nabu::Passage.new(urn: "#{doc_urn}:#{number}", language: LANGUAGE, text: text,
                          annotations: annotations, sequence: sequence)
      end

      def titles(corpus, att)
        links = corpus.titles_by_att.fetch(att["attestations_id"], []).sort_by { |link| link["sequence_number"].to_i }
        links.filter_map do |link|
          title = corpus.titles[link["titles_id"]] or next
          { "title" => nfc(title["title"]), "translation" => nfc(title["translation_en"]),
            "ward_fischer" => nfc(title["ward_fischer"]), "spelling" => nfc(link["spelling"]) }.compact
        end
      end

      # Each spelling the attestation is written with: the MdC code (a
      # "generic" placeholder — a name known only in transliteration — is
      # no spelling) and the name's lexicon entry.
      def names(corpus, att)
        corpus.spellings_by_att.fetch(att["attestations_id"], []).filter_map do |link|
          spelling = corpus.spellings[link["spellings_id"]] or next
          name = corpus.names[spelling["personal_names_id"]]
          mdc = spelling["spelling"] == "generic" ? nil : nfc(spelling["spelling"])
          { "name" => name && nfc(name["personal_name"]), "translation" => name && nfc(name["translation_en"]),
            "ranke" => name && nfc(name["ranke"]), "spelling_mdc" => mdc,
            "classifier" => nfc(link["classifier"]) }.compact
        end
      end

      def persons(corpus, att)
        corpus.persons_by_att.fetch(att["attestations_id"], []).filter_map do |link|
          person = corpus.persons[link["persons_id"]] or next
          number = self.class.public_id(person["persons_id"], :person)
          { "person" => number, "url" => "#{SITE}/person/#{number}", "dossier" => nfc(person["title"]),
            "status" => link["status"], "reasoning" => nfc(link["reasoning"]) }.compact
        end
      end

      # Bonds from this attestation to another, the other side as its urn.
      def bonds(corpus, att)
        corpus.bonds_by_att.fetch(att["attestations_id"], []).filter_map do |bond|
          inscription = corpus.att_inscription[bond["object_id"]] or next
          other = "#{URN_PREFIX}#{self.class.public_id(inscription, :inscription)}:" \
                  "#{self.class.public_id(bond['object_id'], :attestation)}"
          { "relation" => bond["predicate"], "wording" => nfc(bond["wording"]), "of" => other }.compact
        end
      end

      def nfc(value)
        return nil if value.nil?

        text = Normalize.nfc(value.to_s).strip
        text.empty? ? nil : text
      end

      def verify_pin!(fetch)
        return if fetch.sha == @dump_sha256

        raise Nabu::FetchError,
              "pnm: #{FILENAME} drifted — fetched sha256 #{fetch.sha} != pinned #{@dump_sha256}; " \
              "review the Zenodo record and re-pin (owner decision)"
      end
    end
  end
end
