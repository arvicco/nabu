# frozen_string_literal: true

require_relative "gutenberg_dictionary_parser"

module Nabu
  module Adapters
    # The shared base for a dictionary shelf taken from ONE Project
    # Gutenberg ebook's HTML edition (clark-hall, mayhew-skeat,
    # luebben-walther). A subclass declares only the facts that differ:
    #
    #   MANIFEST         the Nabu::SourceManifest (upstream_url = mirror_url)
    #   EBOOK            the Gutenberg ebook number
    #   PARSER           its GutenbergDictionaryParser subclass
    #   DICTIONARY_SLUG  the shelf slug (= manifest id)
    #   LANGUAGE         the stored language tag
    #   TITLE            the DictionaryDocument display title
    #
    # == Fetch: the mirror, never www.gutenberg.org
    #
    # Gutenberg's robot policy (gutenberg.org/policy/robot_access.html,
    # read 2026-12-13): "The Project Gutenberg website is intended for
    # human users only"; automated access goes through the harvest
    # endpoints or a mirror. So the one file comes from the project's own
    # mirror, gutenberg.pglaf.org (listed in gutenberg.org/MIRRORS.ALL,
    # "San Diego, United States (Project Gutenberg)"), in the collection's
    # directory layout (ebook 31543 under 3/1/5/4/31543/, the HTML in
    # 31543-h/31543-h.htm). One GET per sync through Nabu::FileFetch
    # (conditional on Last-Modified, sha256 pin, attic + mass-deletion
    # guard). The edition's images are not fetched — no entry needs them.
    #
    # == Grains
    #
    # Each ebook directory serves the plain-text edition (<n>-0.txt), the
    # HTML edition (<n>-h/<n>-h.htm, its images beside it), zips of both,
    # and an old/ directory of superseded files. The HTML is the ACCEPTED
    # grain: it marks every headword (<b class="entry"> or the leading
    # bold), carries the transcribers' anchors and resolved cross-reference
    # links, and tells author's additions and transcriber's notes apart by
    # paragraph class — all of which the plain text flattens into ad-hoc
    # markers. The plain-text twin is REJECTED by rule: never fetched, and
    # skipped with its note if one is ever found in the tree.
    #
    # == Licence
    #
    # The works are public domain (each ebook's catalogue page, read
    # 2026-12-13: "Copyright Status: Public domain in the USA."). The
    # Gutenberg packaging is under the Project Gutenberg License, printed
    # in full at the end of the older editions (31543) and only referenced
    # by the START/END markers of the 2024 re-issues (10625, 61948); its
    # §1.C reads: "If an individual work
    # is unprotected by copyright law in the United States and you are
    # located in the United States, we do not claim a right to prevent you
    # from copying, distributing, performing, displaying or creating
    # derivative works based on the work as long as all references to
    # Project Gutenberg are removed." The parse keeps only the dictionary
    # region — the Gutenberg header, licence and footer are outside it —
    # so the stored text is the public-domain book: license_class open.
    class GutenbergDictionary < Nabu::Adapter
      MIRROR = "https://gutenberg.pglaf.org"

      class << self
        def manifest
          self::MANIFEST
        end

        # Entries, not passages — SyncRunner/Rebuild load through
        # Store::DictionaryLoader (architecture §11).
        def content_kind = :dictionary

        # The mirror path of an ebook's HTML edition: every digit but the
        # last is a directory level (31543 → 3/1/5/4/31543/), "0" for a
        # one-digit number.
        def mirror_url(ebook)
          digits = ebook.to_s.chars[0...-1]
          digits = ["0"] if digits.empty?
          "#{MIRROR}/#{digits.join('/')}/#{ebook}/#{ebook}-h/#{ebook}-h.htm"
        end

        def filename = "#{self::EBOOK}-h.htm"

        # The probe HEADs the mirror file itself: reachability +
        # Last-Modified drift vs the .file-fetch.json pin. No licence
        # endpoint — the licence is the book's own status, re-read at any
        # real refetch.
        def remote_probe_strategy = :http_zip

        def http_probe_targets
          [Nabu::Adapter::HttpProbeTarget.new(
            label: filename, zip_url: manifest.upstream_url, metadata_url: nil,
            state_subdir: "", state_file: Nabu::FileFetch::STATE_FILE
          )]
        end
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = File.join(workdir, self.class.filename)
        return unless File.file?(path)

        yield Nabu::DocumentRef.new(
          source_id: manifest.id,
          id: "#{self.class::DICTIONARY_SLUG}:#{self.class.filename}",
          path: File.expand_path(path),
          metadata: { "dictionary" => self.class::DICTIONARY_SLUG }
        )
      end

      # The plain-text twin, if present, is counted with its note.
      def discovery_skips(workdir)
        twin = "#{self.class::EBOOK}-0.txt"
        return Nabu::Adapter::DiscoverySkips.new unless File.file?(File.join(workdir, twin))

        Nabu::Adapter::DiscoverySkips.new(
          skipped_by_rule: 1,
          notes: ["#{twin}: skipped by rule — the plain-text twin of the HTML edition " \
                  "(loses the headword, link and note markup)"]
        )
      end

      def parse(document_ref)
        document = Nabu::DictionaryDocument.new(
          slug: self.class::DICTIONARY_SLUG, language: self.class::LANGUAGE,
          title: self.class::TITLE, canonical_path: document_ref.path
        )
        self.class::PARSER.new.entries(document_ref.path).each { |entry| document << entry }
        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "#{manifest.id}: #{document_ref.id}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        result = Nabu::FileFetch.sync!(
          url: manifest.upstream_url, dir: workdir, filename: self.class.filename,
          attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress,
          guard: ->(doomed) { guard_mass_deletion!(workdir, doomed, force: force) }
        )
        FetchReport.new(sha: result.sha, fetched_at: Time.now, notes: attic_notes(result.atticked))
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "#{manifest.id} fetch failed into #{workdir}: #{e.message}"
      end
    end
  end
end
