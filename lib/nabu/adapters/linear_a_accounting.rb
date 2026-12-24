# frozen_string_literal: true

require "csv"
require "digest"

module Nabu
  module Adapters
    # An accounting edition of the Linear A administrative documents
    # (Gabriele Goi, version 0.3, Zenodo record 25114361, published
    # 2026-12-12): one record per administrative document of Linear A — the
    # published scholars' statements about it, paraphrased with author and
    # page; the tablet typologies of Montecchi 2010, Schoep 2002 (second-hand,
    # via Younger) and Hogan 2025 side by side; an arithmetic check of every
    # stated KU-RO/PO-TO-KU-RO total under four sets of fraction values,
    # with the agreement with Gurdzhi 2026; the broken words; and a one-line
    # accounting summary in English. "Version 0.3 is a preview" (the record).
    # The edition "adds no interpretation of its own beyond the arithmetic.
    # It does not translate Minoan words" (README) — and neither does this
    # adapter: every value is carried as the edition states it.
    #
    # == Why a source of its own, not a layer on sigla
    #
    # The library's Linear A text is the sigla source (SigLA, 787 documents,
    # one per inscribed face or object). The edition keys its records by
    # lineara.xyz document ids (HT94, faces HT94a;HT94b; GORILA siglum "HT 94").
    # Joined by face or document siglum: 716 of the 787 held SigLA documents
    # have a record (91%), but only 585 of the edition's 1,418 records find a
    # held document (41%) — the other 833 describe documents SigLA does not
    # carry (758 of them Haghia Triada nodules and roundels, 889 HT W*
    # records in all). A layer on sigla would drop three records in five, so
    # the edition is held whole as its own source; the GORILA siglum and the
    # face ids ride every record as metadata, the key a link to the held
    # sigla documents takes.
    #
    # == Upstream / grains (the zip, whole-file census 2026-12-24)
    #
    # The record serves README.md and linear-a-accounting-edition-v0.3.zip
    # (445,382 bytes; one top folder). Inside:
    #
    #   data/documents.csv  1,418 rows — ACCEPTED, one DOCUMENT each
    #                       (urn:nabu:linear-a-accounting:<doc_id>): passage
    #                       ":summary" is the accounting paraphrase; every
    #                       other column rides the metadata under its header.
    #   data/claims.csv     958 rows — the document's further PASSAGES, one
    #                       per claim (":claim-<n>", file order within the
    #                       document): the English paraphrase as the text;
    #                       author, short_ref, pages, via, topic, the Italian
    #                       working paraphrase, first_hand, our_point and
    #                       origin as annotations, with the full reference and
    #                       DOI from data/sources.csv (32 rows) by short_ref.
    #   data/totals.csv     61 rows — metadata "totals" of its document, every
    #                       column verbatim (stated total, sums, differences
    #                       and status under the four fraction systems, damage
    #                       flags, the agreement with Gurdzhi 2026).
    #   data/fragments.csv  3,824 rows — metadata "words": face, position,
    #                       transliteration (Younger's reading as encoded in
    #                       lineara.xyz), token type, is_fragment.
    #   data/mentions.csv   340 rows — metadata "mentions" (uncurated, with
    #                       pages and themes; not claims, as upstream says);
    #                       321 land, the 19 on 17 out-of-scope documents
    #                       with no record are skipped by rule (noted).
    #   data/contested.csv  8 rows — metadata "contested" of each document a
    #                       row names (the competing readings, verbatim).
    #   SKIPPED BY RULE (counted in #discovery_skips):
    #   data/claims_out_of_scope.csv — claims on documents outside the
    #                       edition's administrative scope or missing from
    #                       lineara.xyz: no record to carry them.
    #   data/sigla_cc-by-nc-sa/ — SigLA-derived, CC BY-NC-SA 4.0: under
    #                       another licence, and its readings are the held
    #                       sigla source's own.
    #   data/edition.json, data/records.md — the same data, nested and as
    #                       prose (upstream: "the same data").
    #   inputs/, scripts/ — the working files and the build scripts.
    #
    # Reconciliation: 1,418 documents = upstream's "1,418 documents"; 958
    # claim passages = its "958 paraphrased claims".
    #
    # == Axes
    #
    # Language eng: the text is the edition's English (the Linear A words in
    # it are its transliterations, untranslated). The records are a 2026
    # edition's: the ceramic phase ("context": LMIB 1,227 · MMII 26 …) and
    # the site and findspot date and place the TABLET described, so they ride
    # as metadata verbatim and are deliberately not projected onto the
    # record's date or place (the tablets' own dates and sites ride the held
    # sigla documents). Kind: the whole source is scholarly/commentary
    # (config/kind_map.yml source_kind). Support (Tablet, Nodule, Roundel …)
    # rides as "support".
    #
    # == License
    #
    # The record's licence field cc-by-4.0; README: "Licence: CC BY 4.0 for
    # our tables, counts and paraphrases, except the folder
    # sigla_cc-by-nc-sa/" (not taken) → attribution.
    class LinearAAccounting < Nabu::Adapter
      RECORD = "25114361"
      RECORD_URL = "https://zenodo.org/records/#{RECORD}".freeze
      ZIP_NAME = "linear-a-accounting-edition-v0.3.zip"
      URL = "https://zenodo.org/api/records/#{RECORD}/files/#{ZIP_NAME}/content".freeze
      SHA256 = "4621a87160df4681cdb2a6356329386057661dfb499ee4c0e9e393733a360507" # md5 7d7d149e… (the record's)
      URN_PREFIX = "urn:nabu:linear-a-accounting:"
      LANGUAGE = "eng"
      DOCUMENTS = "data/documents.csv"
      PARAPHRASE = "accounting_paraphrase_en"
      SKIPPED_PATHS = {
        "data/claims_out_of_scope.csv" => "claims on documents outside the edition's scope — no record to carry them",
        "data/sigla_cc-by-nc-sa" => "SigLA-derived, CC BY-NC-SA 4.0 — another licence; the readings are sigla's own",
        "data/edition.json" => "the same data nested (upstream)",
        "data/records.md" => "the same data as readable records (upstream)",
        "inputs" => "the edition's working files",
        "scripts" => "the build scripts"
      }.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "linear-a-accounting",
        name: "An accounting edition of the Linear A administrative documents (Goi, v0.3)",
        license: "CC BY 4.0 — the Zenodo record's licence field \"cc-by-4.0\"; README: \"Licence: CC BY 4.0 for " \
                 "our tables, counts and paraphrases, except the folder sigla_cc-by-nc-sa/\" (not taken)",
        license_class: "attribution",
        upstream_url: RECORD_URL,
        parser_family: "linear-a-accounting-csv",
        credit: "Gabriele Goi, An accounting edition of the Linear A administrative documents (version 0.3), " \
                "Zenodo, doi:10.5281/zenodo.25114361; each claim credits its author and page"
      )

      def self.manifest = MANIFEST

      def self.materialized_paths = [Nabu::ZipFetch::STATE_FILE]

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: ZIP_NAME, zip_url: URL, metadata_url: nil,
          state_subdir: "", state_file: Nabu::ZipFetch::STATE_FILE
        )]
      end

      def self.urn_for(doc_id) = "#{URN_PREFIX}#{doc_id}"

      # +sha256+ exists for the WebMock'd fetch tests; real syncs keep the pin.
      def initialize(sha256: SHA256)
        super()
        @sha256 = sha256
        @tables = {}
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = File.join(workdir, DOCUMENTS)
        return unless File.file?(path)

        table(path).each do |row|
          yield Nabu::DocumentRef.new(source_id: MANIFEST.id, id: self.class.urn_for(row.fetch("doc_id")),
                                      path: File.expand_path(path), metadata: { "doc_id" => row.fetch("doc_id") })
        end
      end

      def discovery_skips(workdir)
        present = SKIPPED_PATHS.select { |rel, _| File.exist?(File.join(workdir, rel)) }
        notes = present.map do |rel, why|
          out_of_scope = rel.end_with?("out_of_scope.csv") ? " (#{table(File.join(workdir, rel)).size} claims)" : ""
          "#{rel}#{out_of_scope}: #{why} — skipped by rule"
        end
        notes << orphan_mentions_note(workdir)
        DiscoverySkips.new(skipped_by_rule: present.size, unrecognized: 0, notes: notes.compact)
      end

      def parse(document_ref)
        data = File.dirname(document_ref.path)
        doc_id = document_ref.metadata.fetch("doc_id")
        row = table(document_ref.path).find { |candidate| candidate["doc_id"] == doc_id } or
          raise ParseError, "#{document_ref.path}: no document #{doc_id}"
        document = Nabu::Document.new(urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
                                      title: "#{row['gorila_siglum'] || doc_id} — accounting record",
                                      metadata: metadata(data, row, doc_id))
        document << passage("#{document_ref.id}:summary", 0, row.fetch(PARAPHRASE), "field" => PARAPHRASE)
        claims(data, doc_id).each_with_index do |claim, index|
          document << passage("#{document_ref.id}:claim-#{index + 1}", index + 1, claim.fetch("paraphrase_en"),
                              claim_annotations(data, claim))
        end
        document
      rescue CSV::MalformedCSVError, KeyError => e
        raise ParseError, "#{document_ref.path}: #{document_ref.id}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        zip = Nabu::ZipFetch.new(url: URL, dir: workdir, attic_dir: File.join(workdir, ATTIC_DIRNAME),
                                 progress: progress)
        begin
          zip.prepare!
          verify_pin!(zip)
          guard_mass_deletion!(workdir, zip.doomed_paths, force: force) unless zip.not_modified?
          zip.complete!
        ensure
          zip.cleanup!
        end
        @tables = {}
        Nabu::FetchReport.new(sha: zip.sha, fetched_at: Time.now,
                              notes: ["#{ZIP_NAME} (record #{RECORD})", attic_notes(zip.atticked)].compact.join("; "))
      rescue Nabu::ZipFetch::Error, Nabu::Shell::Error => e
        raise Nabu::FetchError, "linear-a-accounting fetch failed into #{workdir}: #{e.message}"
      end

      private

      def verify_pin!(zip)
        return if zip.not_modified? || zip.sha == @sha256

        raise Nabu::FetchError, "linear-a-accounting: #{ZIP_NAME} misses its sha256 pin — fetched #{zip.sha}, " \
                                "pinned #{@sha256}; review the record and re-pin"
      end

      # Mentions of documents the edition keeps no record for (its
      # out-of-scope objects: 19 rows on 17 documents in v0.3).
      def orphan_mentions_note(workdir)
        documents = File.join(workdir, DOCUMENTS)
        mentions = File.join(workdir, "data", "mentions.csv")
        return nil unless File.file?(documents) && File.file?(mentions)

        held = table(documents).to_set { |row| row["doc_id"] }
        orphans = table(mentions).reject { |row| held.include?(row["doc_id"]) }
        return nil if orphans.empty?

        "data/mentions.csv: #{orphans.size} mentions of #{orphans.map { |row| row['doc_id'] }.uniq.size} " \
          "documents without a record (out of scope) — skipped by rule"
      end

      def table(path)
        @tables[path] ||= CSV.parse(SourceRead.utf8_file(path, label: manifest.id), headers: true).map do |row|
          row.to_h.transform_values { |value| clean(value) }
        end
      end

      def rows_for(data, name, doc_id)
        path = File.join(data, name)
        return [] unless File.file?(path)

        table(path).select { |row| row["doc_id"] == doc_id }.map { |row| row.except("doc_id").compact }
      end

      def claims(data, doc_id) = rows_for(data, "claims.csv", doc_id)

      def claim_annotations(data, claim)
        reference = sources(data)[claim["short_ref"]] || {}
        claim.except("paraphrase_en")
             .merge("full_ref" => reference["full_ref"], "doi_or_url" => reference["doi_or_url"]).compact
      end

      def sources(data)
        path = File.join(data, "sources.csv")
        return {} unless File.file?(path)

        table(path).to_h { |row| [row["short_ref"], row] }
      end

      def contested(data, doc_id)
        path = File.join(data, "contested.csv")
        return [] unless File.file?(path)

        table(path).select { |row| row["documents"].to_s.split(/;\s*/).include?(doc_id) }.map(&:compact)
      end

      def metadata(data, row, doc_id)
        row.except(PARAPHRASE).merge(
          "record_url" => RECORD_URL,
          "totals" => presence(rows_for(data, "totals.csv", doc_id)),
          "words" => presence(rows_for(data, "fragments.csv", doc_id)),
          "mentions" => presence(rows_for(data, "mentions.csv", doc_id)),
          "contested" => presence(contested(data, doc_id))
        ).compact
      end

      def passage(urn, sequence, text, annotations)
        Nabu::Passage.new(urn: urn, language: LANGUAGE, text: Normalize.nfc(text), sequence: sequence,
                          annotations: annotations)
      end

      def presence(list) = list.empty? ? nil : list

      def clean(value)
        text = value&.strip
        text.nil? || text.empty? ? nil : Normalize.nfc(text)
      end
    end
  end
end
