# frozen_string_literal: true

require_relative "../fetch/zip_fetch"
require_relative "safran_dictionary_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # The shared base for Igor Mendel Itkin's digital editions deposited on
    # Zenodo for the Safran library (Levy's dictionaries, Krauss's loanword
    # dictionary): one zip per release, its dictionaries as safran-json
    # files (SafranDictionaryParser), one shelf per file. A subclass
    # declares only what differs:
    #
    #   MANIFEST    - the Nabu::SourceManifest
    #   RECORD_URL  - the Zenodo record page of the pinned version
    #   ZIP_URL     - the record's one file
    #   ZIP_SHA256  - its sha256 as downloaded (the pin)
    #   SHELVES     - { shelf slug => { file:, language:, title:, options: } }
    #   SKIPPED     - [[glob, why]] — every other grain the zip serves,
    #                 counted in discovery_skips with its note
    #
    # == Fetch
    #
    # ZipFetch of the one file (the zip's single top directory strips onto
    # the workdir), the sha256 checked BETWEEN download and any tree
    # mutation (the haga-jinmei choreography). Zenodo versions are
    # immutable: a pin miss is corruption or a new version — a re-pin.
    class ItkinDeposit < Nabu::Adapter
      class << self
        def manifest = self::MANIFEST

        # Entries, not passages (architecture §11).
        def content_kind = :dictionary

        def remote_probe_strategy = :http_zip

        def http_probe_targets
          [Nabu::Adapter::HttpProbeTarget.new(label: "zenodo #{self::RECORD_URL.split('/').last}",
                                              zip_url: self::ZIP_URL, metadata_url: nil, state_subdir: "")]
        end
      end

      def initialize(pin: self.class::ZIP_SHA256)
        super()
        @pin = pin
      end

      def discover(workdir)
        return enum_for(:discover, workdir) unless block_given?

        self.class::SHELVES.each do |slug, shelf|
          path = File.join(workdir, shelf.fetch(:file))
          next unless File.file?(path)

          yield Nabu::DocumentRef.new(source_id: manifest.id, id: "#{slug}:#{shelf.fetch(:file)}",
                                      path: File.expand_path(path), metadata: { "dictionary" => slug })
        end
      end

      # Every file of the deposit that no shelf takes, per grain; a file no
      # grain names is unrecognized.
      def discovery_skips(workdir)
        taken = self.class::SHELVES.values.map { |shelf| shelf.fetch(:file) }
        files = deposit_files(workdir) - taken
        notes = []
        skipped = 0
        self.class::SKIPPED.each do |glob, why|
          hits = files.select { |rel| File.fnmatch?(glob, rel, File::FNM_PATHNAME | File::FNM_DOTMATCH) }
          next if hits.empty?

          files -= hits
          skipped += hits.size
          notes << "#{hits.size} file(s) #{glob} — #{why} (skipped by rule)"
        end
        notes << "unrecognized: #{files.join(', ')}" unless files.empty?
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: skipped, unrecognized: files.size, notes: notes)
      end

      def parse(document_ref)
        slug = document_ref.metadata.fetch("dictionary")
        shelf = self.class::SHELVES.fetch(slug)
        document = Nabu::DictionaryDocument.new(slug: slug, language: shelf.fetch(:language),
                                                title: shelf.fetch(:title), canonical_path: document_ref.path)
        parser = SafranDictionaryParser.new(language: shelf.fetch(:language), label: "#{manifest.id}: #{slug}",
                                            **shelf.fetch(:options, {}))
        parser.entries(SourceRead.utf8_file(document_ref.path, label: manifest.id)).each { |entry| document << entry }
        raise Nabu::ParseError, "#{manifest.id}: #{document_ref.path}: no entries" if document.empty?

        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "#{manifest.id}: #{document_ref.id}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        zip = Nabu::ZipFetch.new(url: self.class::ZIP_URL, dir: workdir,
                                 attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress)
        begin
          zip.prepare!
          verify_pin!(zip)
          guard_mass_deletion!(workdir, zip.doomed_paths, force: force)
          zip.complete!
        ensure
          zip.cleanup!
        end
        Nabu::FetchReport.new(sha: zip.sha, fetched_at: Time.now,
                              notes: [zip.not_modified? ? "not modified (304)" : "zenodo sha256 pin verified",
                                      attic_notes(zip.atticked)].compact.join("; "))
      rescue Nabu::ZipFetch::Error, Nabu::Shell::Error => e
        raise Nabu::FetchError, "#{manifest.id} fetch failed into #{workdir}: #{e.message}"
      end

      private

      # The deposit's files relative to the workdir — the fetch's state
      # file and the attic are ours, not upstream's.
      def deposit_files(workdir)
        Dir.glob("**/*", File::FNM_DOTMATCH, base: workdir)
           .select { |rel| File.file?(File.join(workdir, rel)) }
           .reject { |rel| rel == Nabu::ZipFetch::STATE_FILE || rel.start_with?("#{ATTIC_DIRNAME}/") }
           .map { |rel| rel.unicode_normalize(:nfc) }.sort
      end

      def verify_pin!(zip)
        return if zip.not_modified? || zip.sha == @pin

        raise Nabu::FetchError,
              "#{manifest.id}: downloaded artifact misses the sha256 pin (expected #{@pin}, got #{zip.sha}) — " \
              "Zenodo files are immutable, so this is corruption or a new version; read " \
              "#{self.class::RECORD_URL} and re-pin ZIP_SHA256"
      end
    end
  end
end
