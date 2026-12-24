# frozen_string_literal: true

require_relative "bl_syriac_ms_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # The Digital Wright — Syriac Manuscripts in the British Library: A New
    # Digital Edition of Wright's Catalogue (Syriaca.org, bl.syriac.uk), as
    # TEI data in github.com/srophe/britishLibrary-data, `data/tei/`. One
    # catalogue record per manuscript after William Wright's Catalogue of
    # the Syriac Manuscripts in the British Museum Acquired since the Year
    # 1838 (London, 1870–72), with Wright's Syriac quotations re-keyed. It
    # replaces the two srophe repositories archived on 2026-07-16
    # (wright-catalogue, manuscripts). A thin composition of the
    # `srophe-msdesc` parser family (BlSyriacMsParser); the adapter owns
    # identity, the selection rule, the licence gate and the fetch.
    #
    # == Identity
    #
    # The filename IS the record number ("827.xml" = bl.syriac.uk/ms/827,
    # the TEI/@xml:id "manuscript_827"), so:
    #
    #   document urn  urn:nabu:bl-syriac-manuscripts:<n>
    #   passage urn   <document-urn>:<citation>   (…:1:p1addition2.quote)
    #
    # == Grains (upstream tree at commit 3097ba5d, 2026-07-27)
    #
    # The repository is a web application (eXist-db package: modules/,
    # resources/, templates/, controller.xql, build files) carrying its data
    # under data/tei/ — the only directory fetched (a sparse checkout).
    # data/tei/ holds 578 files:
    #
    #   577  manuscript records <n>.xml, each with the in-file grant
    #        <licence target="http://creativecommons.org/licenses/by/3.0/">
    #        → documents (upstream's advertised count: 577 records, the
    #        desk re-census of 2026-12-21)
    #     1  BL-data.xpr, the editors' oXygen project file → skipped by rule
    #
    # A TEI file without an msDesc (not a record) skips by rule; a record
    # under any OTHER licence (or none) is UNRECOGNIZED, loudly — a licence
    # drift upstream must never skip silently. 577 + 1 = 578.
    #
    # == Declared coarseness
    #
    # - Syriac-script quotations only (syc, and Garshuni as ara-Syrc). The
    #   Arabic-, Greek- and Armenian-script quotations the records carry
    #   are not taken; Turkish in Syriac script (tr-Syrc, tr-Syrn) is
    #   taken as ota-Syrc (Ottoman: Wright's holdings predate 1928); the
    #   other tags without a registry node skip by rule, named per
    #   document. One Turkish note (Add. 18,714, record 1115) is tagged
    #   tr-Syrc upstream but written in Arabic script, nested inside a
    #   Garshuni quotation: it rides that quotation's text (an upstream
    #   note).
    # - Wright's short Syriac glosses inside his English prose (<foreign>)
    #   are not quotations and are not taken.
    # - Only origDate dates the document; the dates inside hand
    #   descriptions and additions ride nowhere yet.
    # - The places the additions name in prose are not read; only
    #   origPlace places the record.
    #
    # == License
    #
    # The PER-DOCUMENT in-file grant governs: "Distributed under a Creative
    # Commons Attribution 3.0 Unported License" → class attribution. The
    # repository's LICENSE file (GPL-3.0) covers the application code.
    #
    # == fetch / sync policy
    #
    # One sparse GitFetch clone over data/tei. Upstream's last push was
    # 2026-07-27; edits arrive in batches → sync_policy manual, wired:
    # false until the first real sync.
    class BlSyriacManuscripts < Nabu::Adapter
      REPO_URL = "https://github.com/srophe/britishLibrary-data"
      SPARSE_PATHS = ["data/tei"].freeze
      DATA_DIR = File.join("data", "tei")

      URN_PREFIX = "urn:nabu:bl-syriac-manuscripts:"

      RECORD_FILE = /\A(\d+)\.xml\z/
      BY_TARGET = %r{creativecommons\.org/licenses/by/3\.0/?\z}
      TEI_ROOT = /<TEI[\s>]/
      MS_DESC = /<msDesc[\s>]/

      MANIFEST = Nabu::SourceManifest.new(
        id: "bl-syriac-manuscripts",
        name: "The Digital Wright — Syriac Manuscripts in the British Library (Syriaca.org)",
        license: "CC BY 3.0 — the per-document in-file grant governs (<licence " \
                 "target=\"http://creativecommons.org/licenses/by/3.0/\"> \"Distributed under a " \
                 "Creative Commons Attribution 3.0 Unported License\" on every record taken; the " \
                 "repository's GPL-3.0 covers its application code). Cite Syriac Manuscripts in the " \
                 "British Library: A New Digital Edition of Wright's Catalogue, ed. D. A. Michelson, " \
                 "W. L. Potter et al. (Syriaca.org, bl.syriac.uk), after W. Wright, Catalogue of the " \
                 "Syriac Manuscripts in the British Museum (London, 1870–72)",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "srophe-msdesc"
      )

      def self.manifest = MANIFEST

      # Parse is pure per ref (no shared state).
      def self.parallel_parse? = true

      # One DocumentRef per CC BY record, sorted by record number.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        scan(workdir).refs.each(&block)
      end

      def discovery_skips(workdir)
        scan(workdir).skips
      end

      def parse(document_ref)
        BlSyriacMsParser.new.parse(document_ref.path, urn: document_ref.id)
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force,
                   sparse: SPARSE_PATHS)
      end

      private

      # Seam for tests (the house local-git pattern).
      def repo_url = REPO_URL

      Scan = Data.define(:refs, :skips)
      private_constant :Scan

      # One pass over data/tei: cheap string peeks, no XML parsing.
      def scan(workdir)
        refs = []
        counts = Hash.new(0)
        unrecognized = []
        Dir.glob(File.join(workdir, DATA_DIR, "*")).select { |p| File.file?(p) }.each do |path|
          number = File.basename(path)[RECORD_FILE, 1]
          verdict = number ? classify(SourceRead.utf8_file(path, label: manifest.id)) : :not_a_record
          case verdict
          when :record then refs << ref_for(path, number)
          when :unrecognized
            unrecognized << "#{File.basename(path)}: in-file <licence> is not the CC BY 3.0 grant"
          else counts[verdict] += 1
          end
        end
        Scan.new(refs: refs.sort_by { |r| r.metadata["number"].to_i }, skips: skips(counts, unrecognized))
      end

      def skips(counts, unrecognized)
        notes = []
        if counts[:not_a_record].positive?
          notes << "#{counts[:not_a_record]} files in data/tei that are not manuscript records " \
                   "(the editors' oXygen project file)"
        end
        DiscoverySkips.new(skipped_by_rule: counts.values.sum, unrecognized: unrecognized.size,
                           notes: notes + unrecognized)
      end

      def classify(content)
        return :not_a_record unless content.match?(TEI_ROOT) && content.match?(MS_DESC)

        target = content[/<licence\s[^>]*target="([^"]+)"/, 1]
        target&.strip&.match?(BY_TARGET) ? :record : :unrecognized
      end

      def ref_for(path, number)
        Nabu::DocumentRef.new(
          source_id: manifest.id, id: "#{URN_PREFIX}#{number}", path: File.expand_path(path),
          metadata: { "number" => number }
        )
      end
    end
  end
end
