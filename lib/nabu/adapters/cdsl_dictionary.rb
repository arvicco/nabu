# frozen_string_literal: true

require_relative "cdsl_dictionary_parser"
require_relative "mw_sigla"

module Nabu
  module Adapters
    # The shared base for a Cologne Digital Sanskrit Lexicon (CDSL)
    # dictionary beside Monier-Williams: one dictionary per source, each
    # fetched as its own per-dictionary XML zip from the CDSL 2020 download
    # directory and parsed by the generic CdslDictionaryParser. A subclass
    # declares only the facts that differ:
    #
    #   MANIFEST        - the Nabu::SourceManifest (upstream_url = the zip)
    #   CODE            - Cologne's dictionary code (bhs, pwg, pw, ap90, gra, skd, vcp):
    #                     names the zip (<code>xml.zip), its member
    #                     (xml/<code>.xml) and the plain fixture file
    #   DICTIONARY_SLUG - the shelf slug (= manifest id)
    #   TITLE           - the display title; it names the gloss language
    #                     (the meta-language) the way the shelf titles do
    #   PARSER_OPTIONS  - CdslDictionaryParser keywords beyond language
    #
    # == Fetch route (the mw precedent, re-checked 2026-12-12)
    #
    # Single-file HTTP via Nabu::FileFetch over the zip (conditional GET on
    # Last-Modified, sha256 pin, attic + mass-deletion guard). Upstream
    # re-cuts the zips in batches, not continuously: every zip read on
    # 2026-12-12 carried Last-Modified 2026-10-13 (MW's own pin is
    # 2026-07-05), so a sync is a 304 between re-cuts and a re-cut is a
    # visible, attic'd revision. The zip is the stable published product;
    # csl-orig's v02/<code>/<code>.txt is the raw edit file (a different,
    # pre-XML markup), so the zip is the route that needs no second
    # parser. The licence header travels inside the zip
    # (xml/<code>header.xml) and re-lands at every real refetch.
    #
    # == Delivery grains
    #
    # The zip holds xml/<code>.xml (TAKEN — the dictionary, one document),
    # xml/<code>.dtd, xml/<code>header.xml (the licence and bibliographic
    # header) and xml/<code>-meta2.txt (the coding manual) — the last
    # three are apparatus, never documents; a plain tree carrying them is
    # counted skipped-by-rule. Upstream also serves the scan PDFs, the
    # web-display zips (<code>web1.zip) and csl-orig's raw .txt — none is
    # fetched.
    class CdslDictionary < Nabu::Adapter
      LANGUAGE = "san"
      PARSER_OPTIONS = {}.freeze

      class << self
        def manifest
          self::MANIFEST
        end

        # Entries, not passages — SyncRunner/Rebuild load through
        # Store::DictionaryLoader (architecture §11).
        def content_kind = :dictionary

        # The probe HEADs the zip: reachability + Last-Modified drift vs the
        # .file-fetch.json pin. No licence endpoint — the grant is inside
        # the zip.
        def remote_probe_strategy = :http_zip

        def http_probe_targets
          [Nabu::Adapter::HttpProbeTarget.new(
            label: zip_filename, zip_url: manifest.upstream_url, metadata_url: nil,
            state_subdir: "", state_file: Nabu::FileFetch::STATE_FILE
          )]
        end

        def zip_filename = "#{self::CODE}xml.zip"
        def xml_filename = "#{self::CODE}.xml"
        def xml_member = "xml/#{xml_filename}"

        # The zip's apparatus members, as they sit in a plain tree.
        def rejected_files
          {
            "#{self::CODE}header.xml" => "the licence and bibliographic header (TEI), not dictionary content",
            "#{self::CODE}.dtd" => "the record DTD, not dictionary content",
            "#{self::CODE}-meta2.txt" => "the coding manual, not dictionary content"
          }
        end
      end

      # One DocumentRef under ONE stable id whatever the shape: a plain
      # <code>.xml (fixtures; hand-unzipped trees) wins over the zip (the
      # real post-fetch canonical), whose ref carries the member to stream.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        ref = plain_ref(workdir) || zip_ref(workdir)
        yield ref if ref
      end

      def discovery_skips(workdir)
        present = self.class.rejected_files.filter_map do |name, why|
          path = Dir.glob(File.join(workdir, "**", name)).min
          path && "#{name}: skipped by rule — #{why}"
        end
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: present.size, notes: present)
      end

      def parse(document_ref)
        document = Nabu::DictionaryDocument.new(
          slug: self.class::DICTIONARY_SLUG, language: self.class::LANGUAGE,
          title: self.class::TITLE, canonical_path: document_ref.path
        )
        parser.entries(record_lines(document_ref)).each { |entry| document << entry }
        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "#{manifest.id}: #{document_ref.id}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        result = Nabu::FileFetch.sync!(
          url: manifest.upstream_url, dir: workdir, filename: self.class.zip_filename,
          attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress,
          guard: ->(doomed) { guard_mass_deletion!(workdir, doomed, force: force) }
        )
        FetchReport.new(sha: result.sha, fetched_at: Time.now, notes: attic_notes(result.atticked))
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "#{manifest.id} fetch failed into #{workdir}: #{e.message}"
      end

      private

      def parser
        CdslDictionaryParser.new(language: self.class::LANGUAGE, **self.class::PARSER_OPTIONS)
      end

      def plain_ref(workdir)
        path = Dir.glob(File.join(workdir, "**", self.class.xml_filename)).min or return nil

        document_ref(path, member: nil)
      end

      def zip_ref(workdir)
        path = Dir.glob(File.join(workdir, "**", self.class.zip_filename)).min or return nil

        document_ref(path, member: self.class.xml_member)
      end

      def document_ref(path, member:)
        slug = self.class::DICTIONARY_SLUG
        metadata = { "dictionary" => slug }
        metadata["member"] = member if member
        Nabu::DocumentRef.new(
          source_id: manifest.id, id: "#{slug}:#{self.class.xml_filename}",
          path: File.expand_path(path), metadata: metadata
        )
      end

      # Straight off the plain file, or streamed out of the zip member
      # (unzip -p via Nabu::Shell — no gem, the house rule).
      def record_lines(document_ref)
        member = document_ref.metadata["member"]
        return SourceRead.utf8_lines(document_ref.path, label: manifest.id) if member.nil?

        Nabu::Shell.run("unzip", "-p", document_ref.path, member)
                   .force_encoding(Encoding::UTF_8).each_line
      rescue Nabu::Shell::Error => e
        raise Nabu::ParseError, "#{manifest.id}: cannot read #{member} from #{document_ref.path}: #{e.message}"
      end
    end
  end
end
