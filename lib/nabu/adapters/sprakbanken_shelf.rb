# frozen_string_literal: true

require_relative "sparv_parser"

module Nabu
  module Adapters
    # Språkbanken Text's open download shelf (sprakbanken.se/nedladdningar):
    # one bzip2-compressed Korp XML file per corpus id, the URL each
    # corpus's metadata record (github.com/spraakbanken/metadata,
    # yaml/corpus/<id>.yaml) names under downloads. Mixed into the adapters
    # that read several of those files as one source (nysvenska, sdhk); the
    # including class defines PARTS (the corpus ids, fetch and discover
    # order) and SPARV_KEY (the <text> attribute a document mints from).
    #
    # Fetch: one FileFetch target per part, each in its own subdir (one
    # state file per dir — the ccmh/fornsvenska mold), two-phase so the
    # mass-deletion breaker sees the union before any tree mutation. The
    # .bz2 bytes ARE the canonical asset; parse decompresses through
    # Nabu::Shell (bzcat) and SAX-parses the stream. A part stored as plain
    # <part>.xml (the checked-in fixture trims) is read as is.
    module SprakbankenShelf
      BASE_URL = "https://sprakbanken.se/nedladdningar"

      def self.included(base)
        base.extend(ClassMethods)
      end

      # The http probe and the URL list, per part.
      module ClassMethods
        def remote_probe_strategy = :http_zip

        def part_url(part) = "#{SprakbankenShelf::BASE_URL}/#{part}.xml.bz2"

        def http_probe_targets
          self::PARTS.map do |part|
            Nabu::Adapter::HttpProbeTarget.new(
              label: part, zip_url: part_url(part), metadata_url: nil,
              state_subdir: part, state_file: Nabu::FileFetch::STATE_FILE
            )
          end
        end

        # The ren/rundata ASCII slugify (the fornsvenska idiom).
        def slug_for(title)
          ascii = title.unicode_normalize(:nfkd)
                       .encode(Encoding::US_ASCII, invalid: :replace, undef: :replace, replace: "")
          slug = ascii.downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-+|-+\z/, "")
          raise ParseError, "title #{title.inspect} slugifies to nothing" if slug.empty?

          slug
        end
      end

      # A Korp date bound — YYYYMMDD, a three-digit year's YYYMMDD (the
      # SDHK charters of the 9th century: "8320101") or a bare YYYY (the
      # 1734 law) — to its year; anything else is nil.
      COMPACT_YEAR = /\A(\d{3,4})(?:\d{4})?\z/

      def self.year(value)
        match = COMPACT_YEAR.match(value.to_s.strip)
        match && Integer(match[1], 10)
      end

      def fetch(workdir, progress: nil, force: false)
        fetches = part_fetches(workdir, progress)
        fetches.each_value(&:prepare!)
        guard_mass_deletion!(workdir, fetches.values.flat_map(&:doomed_paths), force: force)
        fetches.each_value(&:complete!)
        shelf_report(fetches)
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "#{manifest.id} fetch failed into #{workdir}: #{e.message}"
      end

      private

      # One part's parsed texts — single-slot memo: refs arrive grouped by
      # part in discover order, so the previous part's tree is freed as
      # the next one loads.
      def part_texts(path)
        return @part_texts if @part_texts_path == path

        @part_texts_path = path
        @part_texts = SparvParser.new(key: self.class::SPARV_KEY).parse(read_part(path))
      end

      def read_part(path)
        path.end_with?(".bz2") ? Nabu::Shell.run("bzcat", path) : SourceRead.utf8_file(path, label: "Språkbanken part")
      end

      def find_part(workdir, part)
        Dir.glob(File.join(workdir, "**", "#{part}.xml.bz2")).min ||
          Dir.glob(File.join(workdir, "**", "#{part}.xml")).min
      end

      def part_fetches(workdir, progress)
        self.class::PARTS.to_h do |part|
          [part, Nabu::FileFetch.new(
            url: self.class.part_url(part), dir: File.join(workdir, part), filename: "#{part}.xml.bz2",
            attic_dir: File.join(workdir, Nabu::Adapter::ATTIC_DIRNAME, part), progress: progress
          )]
        end
      end

      def shelf_report(fetches)
        shas = fetches.transform_values(&:sha)
        Nabu::FetchReport.new(
          sha: shas.values.last, fetched_at: Time.now,
          notes: attic_notes(fetches.values.flat_map(&:atticked)),
          repos: shas.transform_keys { |part| self.class.part_url(part) }
        )
      end
    end
  end
end
