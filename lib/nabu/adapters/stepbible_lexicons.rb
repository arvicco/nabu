# frozen_string_literal: true

require "uri"
require_relative "stepbible_lexicon_parser"
require_relative "stepbible_tahot"
require_relative "../fetch/file_fetch"

module Nabu
  module Adapters
    # STEPBible's brief lexicons of extended Strong numbers (Tyndale House
    # Cambridge / STEPBible.org, github.com/STEPBible/STEPBible-Data,
    # directory "Lexicons"): TBESH for Hebrew and Aramaic, TBESG for Greek —
    # the `define` surface for the ids the held TAHOT and TAGNT tokens
    # carry. content_kind :dictionary, parser family tbes-tsv.
    #
    # == THE JOIN CONTRACT
    #
    # Entry ids are the disambiguated Strong ids VERBATIM ("H0430G",
    # "G0026") — exactly a stepbible-tahot token's "strong" (its root tag)
    # and the dStrong in a stepbible-tagnt token's "strong" — so
    # urn:nabu:dict:tbesh:<strong> resolves a token directly, no
    # normalization.
    #
    # == The shelf grain
    #
    # ONE source, TWO dictionaries (the hebrew-lexicon precedent): "tbesh"
    # (hbo; Aramaic entries annotated arc) and "tbesg" (grc). TBESH's meaning
    # column (Online Bible's abridged BDB, permission-only per its own
    # header) is left out; TBESG's (Abbott-Smith, Middle Liddell for the
    # gaps) is the body. StepbibleLexiconParser has the row format.
    #
    # == Delivery grains (enumerated at fixture time, directory listing at
    # the commit)
    #
    # Lexicons/ serves TBESH (3,288,115 bytes) and TBESG (4,736,983) —
    # ACCEPTED — and TFLSJ in two files (the formatted full LSJ for the
    # Bible's Greek, 23.8 + 8.4 MB) — NOT taken: the full LSJ is already
    # held (lexica), so it would be a second copy of the same dictionary.
    # "Older Formats/" keeps an older TBESH — superseded. #fetch writes only
    # the two accepted files, each into its own directory; any other .txt
    # in the tree is counted unrecognized.
    #
    # == Reconciliation
    #
    # Upstream advertises no entry total. Expected first sync: 2
    # dictionaries, one entry per row that opens with an H/G number —
    # roughly 9,000-10,000 Hebrew and about 11,000-12,000 Greek (the files
    # run to H9049 and G21502). The dry parse settles both; record them here.
    #
    # == License
    #
    # CC BY 4.0 → "attribution": every file header ("Data created by
    # www.STEPBible.org based on work at Tyndale House Cambridge (CC BY
    # 4.0)") and the repo README. Credit Tyndale House and STEPBible.org
    # with a link to STEPBible.github.io/STEPBible-Data.
    #
    # == fetch
    #
    # Two FileFetches of the commit stepbible-tagnt and stepbible-tahot
    # pin, verified against upstream's git blob ids (StepbibleTahot.blob_id)
    # before either tree mutates.
    class StepbibleLexicons < Nabu::Adapter
      REPO_URL = "https://github.com/STEPBible/STEPBible-Data"
      COMMIT = StepbibleTahot::COMMIT
      UPSTREAM_DIR = "Lexicons"

      Part = Data.define(:dir, :slug, :language, :title, :filename, :blob) do
        def url
          path = [UPSTREAM_DIR, filename].map { |seg| URI.encode_www_form_component(seg).gsub("+", "%20") }
          "https://raw.githubusercontent.com/STEPBible/STEPBible-Data/#{COMMIT}/#{path.join('/')}"
        end
      end

      PARTS = [
        Part.new(dir: "TBESH", slug: "tbesh", language: "hbo",
                 title: "TBESH — Translators Brief lexicon of Extended Strongs for Hebrew (STEPBible)",
                 filename: "TBESH - Translators Brief lexicon of Extended Strongs for Hebrew - STEPBible.org CC BY.txt",
                 blob: "df4dabb25973ed2df6fbdae0345b8cb446711e2f"),
        Part.new(dir: "TBESG", slug: "tbesg", language: "grc",
                 title: "TBESG — Translators Brief lexicon of Extended Strongs for Greek (STEPBible)",
                 filename: "TBESG - Translators Brief lexicon of Extended Strongs for Greek - STEPBible.org CC BY.txt",
                 blob: "d61029c1f7aaaa629d272aa4bc2ba14678ede0de")
      ].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "stepbible-lexicons",
        name: "TBESH + TBESG — STEPBible brief lexicons of extended Strong numbers (Tyndale House)",
        license: "CC BY 4.0 (STEPBible-Data README + every file header; credit: Tyndale House Cambridge " \
                 "and STEPBible.org, data at STEPBible.github.io/STEPBible-Data)",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "tbes-tsv"
      )

      def self.manifest
        MANIFEST
      end

      # The routing declaration (architecture §11): entries, not passages.
      def self.content_kind = :dictionary

      # One HEAD per pinned raw URL (reachability; a commit-pinned body
      # never drifts — drift means the PIN changed locally), as the sibling
      # stepbible-tahot/-tagnt declare: the fetch is FileFetch, not git.
      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        PARTS.map do |part|
          Nabu::Adapter::HttpProbeTarget.new(
            label: part.filename, zip_url: part.url, metadata_url: nil,
            state_subdir: part.dir, state_file: Nabu::FileFetch::STATE_FILE
          )
        end
      end

      # +pins+ (filename => git blob id) exists for the WebMock'd fetch
      # tests — real syncs keep the frozen pins.
      def initialize(pins: PARTS.to_h { |p| [p.filename, p.blob] })
        super()
        @pins = pins
      end

      # One DocumentRef per lexicon file present, sorted by id.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        PARTS.filter_map do |part|
          path = Dir.glob(File.join(workdir, "**", part.filename)).reject { |p| p.include?(ATTIC_DIRNAME) }.first
          next unless path

          Nabu::DocumentRef.new(source_id: manifest.id, id: "#{part.slug}:#{part.dir}",
                                path: File.expand_path(path), metadata: { "dictionary" => part.slug })
        end.sort_by(&:id).each(&block)
      end

      def discovery_skips(workdir)
        names = PARTS.map(&:filename)
        stray = Dir.glob(File.join(workdir, "**", "*.txt")).reject do |path|
          names.include?(File.basename(path)) || path.include?(ATTIC_DIRNAME)
        end
        Nabu::Adapter::DiscoverySkips.new(
          skipped_by_rule: 0, unrecognized: stray.size,
          notes: stray.map { |path| "#{File.basename(path)}: unrecognized .txt in the lexicon tree" }
        )
      end

      def parse(document_ref)
        part = PARTS.find { |p| p.slug == document_ref.metadata.fetch("dictionary") }
        document = Nabu::DictionaryDocument.new(slug: part.slug, language: part.language, title: part.title,
                                                canonical_path: document_ref.path)
        StepbibleLexiconParser.new
                              .entries(document_ref.path, slug: part.slug, shelf_language: part.language)
                              .each { |entry| document << entry }
        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "stepbible-lexicons: #{document_ref.id}: #{e.message}"
      end

      # Both files prepare (download + pin check) before either is written.
      def fetch(workdir, progress: nil, force: false)
        fetches = PARTS.map do |part|
          FileFetch.new(url: part.url, dir: File.join(workdir, part.dir), filename: part.filename,
                        attic_dir: File.join(workdir, ATTIC_DIRNAME, part.dir), progress: progress)
        end
        fetches.each(&:prepare!)
        PARTS.zip(fetches).each { |part, fetch| verify_pin!(part, fetch) }
        guard_mass_deletion!(workdir, fetches.flat_map(&:doomed_paths), force: force)
        fetches.each(&:complete!)
        FetchReport.new(sha: COMMIT, fetched_at: Time.now, notes: attic_notes(fetches.flat_map(&:atticked)))
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "stepbible-lexicons fetch failed into #{workdir}: #{e.message}"
      end

      private

      def verify_pin!(part, fetch)
        return if fetch.not_modified?

        expected = @pins.fetch(part.filename)
        actual = StepbibleTahot.blob_id(fetch.body)
        return if actual == expected

        raise Nabu::FetchError,
              "stepbible-lexicons: #{part.filename} drifted — fetched blob #{actual} != pinned " \
              "#{expected} (commit #{COMMIT[0, 12]}); review upstream and re-pin"
      end
    end
  end
end
