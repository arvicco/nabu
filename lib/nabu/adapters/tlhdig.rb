# frozen_string_literal: true

require "fileutils"

require_relative "aoxml_parser"

module Nabu
  module Adapters
    # TLHdig — Thesaurus Linguarum Hethaeorum digitalis (P31-1): the
    # Hittite corpus. Beta Version 0.4 as ONE frozen Zenodo deposit
    # (record 24373727, published 2026-11-19; TLHbasisONLINE25_1_ZENODO_
    # Beta_04.zip, 78,999,594 bytes, Zenodo md5 a31a1ac9808ac77432466a910
    # ed85969 verified byte-for-byte at the re-pin, sha256-pinned below).
    # Beta 0.3 (record 20328284, 74,449,198 bytes) is deprecated upstream:
    # 0.4 "contains only a few more texts" and corrects XML errors
    # systematically (record description). A thin composition of the
    # AoxmlParser family; the adapter owns identity (the CTH folder
    # layout), the fetch pin, and the quarantine-honesty stance.
    #
    # == Reconciliation (Beta 0.4, re-pin census 2026-12-12)
    #
    # The record says "24,318 individual XML files"; the corpus directory
    # holds 24,131 *.xml + 182 *.css + 4 *.odt + 1 *.ods = 24,318 (the
    # record counts every non-.DS_Store file but the one extensionless
    # AOxml), in 808 CTH folders. Of the 24,131 refs: 219 line-less stubs
    # skip by rule at parse, 32 quarantine (18 render every line empty,
    # 14 are not well-formed XML), 23,880 documents / 411,875 passages
    # load; the KUB 31.116 older twin is the one discovery skip by rule.
    # Beta 0.3 read 23,486 documents / 402,195 passages with 230
    # quarantined: the ~450 damaged files of 0.3 shrink to 251.
    #
    # == Identity: the folder layout IS the catalog
    #
    #   urn:nabu:tlhdig:<cth>:<project>:<manuscript>
    #   626 : hfr : kbo.52.195+   ← "CTH 626_XML_HFR/KBo 52.195+.xml"
    #
    # CTH numbers repeat across TWO sub-project folders (163 numbers in
    # Beta 0.3) and the same publication siglum recurs under different CTH
    # numbers (132 basenames — provenance-distinct filings, never
    # deduped), so all three segments carry identity. Beta 0.3's one
    # upstream twin — CTH 999_XML_TLH holding byte-identical KUB 46.39+.xml
    # in two project bins — was skipped by rule after the first
    # (path-sorted) copy; Beta 0.4 files the copies under CTH 999_XML_TLH
    # and CTH 999_XML_BESRIT, two identities. The rule stays: a
    # byte-identical urn twin is censused in discovery_skips, a
    # NON-identical collision is real damage and raises. CTH 670's "CTH 670-NNNN-NNNN"
    # range subfolders are pagination, not identity.
    #
    # == The silver stance (the lemma-tier verdict, censused)
    #
    # The mrp candidate analyses are upstream's own hypothesis layer
    # (annot editor="auto" in the headers; unresolved multi-candidate
    # words throughout). A disambiguated subset EXISTS — 72.6% of the
    # 757,728 analyzed words carry a digit selection or a single
    # candidate (measured over the whole Beta 0.3 corpus) — and only it
    # mints "lemma" keys; sources.yml registers lemma_tier: silver, so
    # every count renders LABELED, never as gold attestation (the
    # diorisis/goo300k discipline). All candidates ride annotations
    # verbatim either way.
    #
    # == Quarantine honesty (Beta reality)
    #
    # Beta 0.3: 224 files were not well-formed XML and 226 more carried no
    # transliteration lines (Beta 0.4: 14 not well-formed, 18 rendering
    # empty, 219 stubs; the deposit's own description: "XML errors and
    # inconsistencies" are work in progress). The malformed ones and
    # the line-bearing-but-empty ones quarantine as ParseError at sync,
    # loud and censused, never patched. The quarantine review 2026-11-13
    # read the reasons: 220 of the 226 are line-less STUBS (witness block
    # + a <gap> description of an untransliterated fragment, no line, no
    # word) — upstream's placeholder grain, skipped BY RULE at parse
    # (AoxmlParser#stub?), counted as skipped_by_rule, never silent.
    # Fixture exemplars pin both shapes.
    #
    # == fetch / license
    #
    # ZipFetch with a hard sha256 pin (the diorisis choreography:
    # prepare → verify pin → breaker → complete; the versioned DOI is
    # immutable, so a mismatch is corruption, never an update). The zip
    # carries a __MACOSX sibling next to the corpus directory — kept in
    # canonical (the artifact stays whole); discover simply never scans
    # it. License: the Zenodo record's license field is cc-by-4.0 →
    # attribution; the 0.4 record prescribes no citation, so the manifest
    # carries the 0.3 form with the 0.4 version, date and DOI. Registry
    # sync_policy manual.
    #
    # A re-pin renames the corpus directory (…_Beta_03 → …_Beta_04), so
    # every held path is doomed and the >20% withdrawal breaker trips by
    # construction: the re-pin sync runs with --force. The old tree goes
    # to the attic (ZipFetch), never deleted.
    class Tlhdig < Nabu::Adapter
      ZIP_URL = "https://zenodo.org/records/24373727/files/TLHbasisONLINE25_1_ZENODO_Beta_04.zip"

      # sha256 of the 78,999,594-byte zip, computed from the 2026-12-12
      # re-pin download whose md5 (a31a1ac9808ac77432466a910ed85969)
      # matched the Zenodo record's published checksum exactly.
      ZIP_SHA256 = "3ec8ca10fde9d73106310f346b1790bf11ce538bcf855721cd75fa92b2d0f798"

      # The corpus directory inside the zip (its __MACOSX sibling and
      # .DS_Store stragglers stay in canonical, unscanned).
      CORPUS_DIR_PATTERN = /\ATLHbasis/

      CTH_FOLDER = /\ACTH (?<cth>[^_]+)_XML_(?<project>.+)\z/

      URN_PREFIX = "urn:nabu:tlhdig:"

      MANIFEST = Nabu::SourceManifest.new(
        id: "tlhdig",
        name: "TLHdig — Thesaurus Linguarum Hethaeorum digitalis (Beta 0.4, Zenodo 24373727)",
        license: "CC BY 4.0 (Zenodo record 24373727 license field cc-by-4.0, as for every Beta version; " \
                 "cite: \"Thesaurus Linguarum Hethaeorum digitalis, hethiter.net/: " \
                 "TLHdig – Beta Version 0.4 (Zenodo, 2026-11-19, doi:10.5281/zenodo.24373727)\")",
        license_class: "attribution",
        upstream_url: "https://doi.org/10.5281/zenodo.24373727",
        parser_family: "aoxml"
      )

      def self.manifest
        MANIFEST
      end

      # HEAD the Zenodo artifact: reachability + Last-Modified drift
      # against the .zip-fetch.json pin. metadata_url nil — the Zenodo
      # API body carries volatile stats that would false-alarm a hash
      # comparison (the diorisis figshare lesson); the license field
      # re-reads at any real refetch.
      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "TLHdig-Beta04.zip", zip_url: ZIP_URL, metadata_url: nil,
          state_subdir: "", state_file: Nabu::ZipFetch::STATE_FILE
        )]
      end

      # +pin+ overrides the zip sha (tests; a deliberate owner re-pin drill).
      def initialize(pin: ZIP_SHA256)
        super()
        @pin = pin
      end

      # One DocumentRef per manuscript XML under the CTH folders, sorted
      # by urn. Identity is pure path derivation — no XML is read here
      # (23,937 files; header peeks would cost a full-corpus scan). A
      # pre-fetch workdir yields nothing.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        document_refs(workdir).each(&block)
      end

      # The discovery census (P11-7): the byte-identical twin skips by
      # rule (1 upstream — class note); a CTH folder that misses the
      # "CTH n_XML_project" pattern would be unrecognized (0 upstream).
      def discovery_skips(workdir)
        skipped = 0
        notes = []
        grouped_refs(workdir) do |kind, detail|
          case kind
          when :duplicate then skipped += 1
          when :unrecognized then notes << detail
          end
        end
        DiscoverySkips.new(skipped_by_rule: skipped, unrecognized: notes.size, notes: notes)
      end

      def parse(document_ref)
        AoxmlParser.new.parse(
          document_ref.path,
          urn: document_ref.id,
          cth: document_ref.metadata["cth"],
          project: document_ref.metadata["project"]
        )
      rescue Nabu::ValidationError => e
        raise ParseError, "#{document_ref.path}: #{e.message}"
      end

      # ZipFetch with the phases driven by hand so the sha pin is checked
      # BETWEEN download and any tree mutation (the diorisis/IE-CoR
      # choreography); a 304 replays the stored pin and touches nothing.
      def fetch(workdir, progress: nil, force: false)
        fetch = Nabu::ZipFetch.new(url: ZIP_URL, dir: workdir,
                                   attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress)
        begin
          fetch.prepare!
          verify_pin!(fetch)
          guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
          fetch.complete!
        ensure
          fetch.cleanup!
        end
        Nabu::FetchReport.new(sha: fetch.sha, fetched_at: Time.now, notes: fetch_notes(fetch))
      rescue ZipFetch::Error, Nabu::Shell::Error => e
        raise Nabu::FetchError, "tlhdig fetch failed into #{workdir}: #{e.message}"
      end

      private

      def verify_pin!(fetch)
        return if fetch.not_modified? || fetch.sha == @pin

        raise Nabu::FetchError,
              "tlhdig: downloaded artifact misses the sha256 pin (expected #{@pin}, " \
              "got #{fetch.sha}) — the Zenodo versioned deposit is immutable, so this is " \
              "corruption or tampering; verify #{ZIP_URL} against the record before re-pinning"
      end

      def fetch_notes(fetch)
        base = fetch.not_modified? ? "not modified (304)" : "Zenodo Beta 0.4 sha pin verified"
        [base, attic_notes(fetch.atticked)].compact.join("; ")
      end

      def document_refs(workdir)
        refs = []
        grouped_refs(workdir) do |kind, detail|
          refs << detail if kind == :ref
        end
        refs.sort_by(&:id)
      end

      # The one path walk both discover and the census share. Yields
      # [:ref, DocumentRef] for each canonical file, [:duplicate, path]
      # for a byte-identical urn twin (first path-sorted copy wins),
      # [:unrecognized, note] for a CTH folder outside the pattern —
      # and raises on a NON-identical urn collision (damage, class note).
      def grouped_refs(workdir, &block)
        root = corpus_root(workdir) or return
        seen = {}
        Dir.glob(File.join(root, "CTH *")).each do |folder|
          match = CTH_FOLDER.match(File.basename(folder))
          unless match
            yield :unrecognized, "#{File.basename(folder)}: not a 'CTH n_XML_project' folder"
            next
          end
          folder_refs(folder, match, seen, &block)
        end
      end

      def folder_refs(folder, match, seen)
        Dir.glob(File.join(folder, "**", "*.xml")).each do |xml_path|
          path = later_edit(xml_path)
          yield :duplicate, xml_path unless path == xml_path
          id = urn_for(match[:cth], match[:project], path)
          if (first = seen[id])
            require_identical_twin!(first, path, id)
            yield :duplicate, path
            next
          end
          seen[id] = path
          yield :ref, document_ref(id, path, match)
        end
      end

      # P118-R4 (the held-but-dark audit): Beta 0.3 ships ONE manuscript
      # twice (Beta 0.4 too, both files byte-identical to 0.3's) —
      # "KUB 31.116.xml" and an EXTENSIONLESS "KUB 31.116" whose AOxml
      # header adds the 2025-06-10 re-annotation (the only extensionless
      # AOxml in the deposit, 2026-10-11 census; the other extensionless
      # files are CSS/webarchive junk). The *.xml walk never
      # saw the later edit. Rule: an extensionless AOxml sibling whose
      # header's latest date is LATER wins; the older twin skips by rule
      # (censused with the duplicates). A tie keeps the .xml.
      def later_edit(xml_path)
        sibling = xml_path.delete_suffix(".xml")
        return xml_path unless File.file?(sibling) && aoxml?(sibling)

        latest_header_date(sibling) > latest_header_date(xml_path) ? sibling : xml_path
      end

      def aoxml?(path) = File.open(path, "rb") { |io| io.read(64).to_s }.lstrip.start_with?("<AOxml")

      HEADER_DATE = /\bdate="(\d{4}-\d\d-\d\d[^"]*)"/
      private_constant :HEADER_DATE

      # The fixed-size prefix can end inside a multibyte character (and the
      # BINARY read must be re-tagged before the scrub can fire): scrub the
      # severed tail — the probe reads only ASCII dates, never the text.
      def latest_header_date(path)
        header = File.open(path, "rb") { |io| io.read(8192).to_s }.force_encoding(Encoding::UTF_8).scrub("")
        header = header[%r{<AOHeader>.*?</AOHeader>}m] || ""
        header.scan(HEADER_DATE).flatten.max.to_s
      end

      def document_ref(id, path, match)
        Nabu::DocumentRef.new(
          source_id: manifest.id, id: id, path: File.expand_path(path),
          metadata: { "cth" => match[:cth], "project" => match[:project] }
        )
      end

      def urn_for(cth, project, path)
        manuscript = File.basename(path, ".xml").unicode_normalize(:nfc)
                         .downcase.gsub(/\s+/, ".")
        "#{URN_PREFIX}#{cth}:#{project.downcase}:#{manuscript}"
      end

      def require_identical_twin!(first, path, id)
        return if FileUtils.identical?(first, path)

        raise ParseError,
              "#{path}: urn collision with #{first} (#{id}) and the files differ — " \
              "upstream damage, not the censused byte-identical CTH 999 twin"
      end

      # The fixture dir carries CTH folders at its root; a real sync
      # unpacks the corpus directory beside __MACOSX, so the root is the
      # TLHbasis* entry that holds manuscripts. A re-pin renames that
      # directory (…_Beta_03 → …_Beta_04): ZipFetch atticks the old files
      # but leaves their empty folder skeleton behind, so an emptied
      # TLHbasis* directory is passed over (it sorts first and would
      # otherwise read as a corpus of nothing). Two directories that both
      # hold manuscripts are an ambiguous tree — raised, never guessed.
      # No CTH folders anywhere = pre-fetch.
      def corpus_root(workdir)
        return workdir unless Dir.glob(File.join(workdir, "CTH *")).empty?

        roots = Dir.children(workdir)
                   .sort
                   .grep(CORPUS_DIR_PATTERN)
                   .map { |name| File.join(workdir, name) }
                   .select { |path| File.directory?(path) && holds_manuscripts?(path) }
        if roots.size > 1
          raise ParseError, "#{workdir}: #{roots.map { |path| File.basename(path) }.join(', ')} " \
                            "all hold manuscripts — one corpus directory expected"
        end

        roots.first
      rescue Errno::ENOENT
        nil
      end

      def holds_manuscripts?(path)
        Dir.glob(File.join(path, "CTH *", "**", "*")).any? { |entry| File.file?(entry) }
      end
    end
  end
end
