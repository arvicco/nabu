# frozen_string_literal: true

require "json"
require_relative "source_read"
require_relative "../normalize"

module Nabu
  module Adapters
    # The getbible-json family: one getBible whole-translation file
    # (https://api.getbible.net/v2/<abbreviation>.json) — a distribution
    # envelope (translation, lang, distribution_license, distribution_about,
    # distribution_versification …) around books[] → chapters[] → verses[]
    # {chapter, verse, name, text}.
    #
    # The translation file is the fetch unit; the BOOK is the document; the
    # VERSE is the passage. getBible's per-book (/v2/<abbr>/<nr>.json) and
    # per-chapter (/v2/<abbr>/<nr>/<chapter>.json) endpoints are the same
    # text without the distribution fields: any such file in the workdir is
    # counted skipped by rule, never parsed.
    #
    # Identity: document urn <URN_PREFIX><OSIS id downcased>, keyed by
    # getBible's stable book number `nr` through BOOKS (a number outside the
    # table is never minted — discovery_skips censuses it unrecognized);
    # passages <doc-urn>:<chapter>.<verse>. Titles are the file's own book
    # names, verbatim. Text: whitespace collapsed, NFC; nothing else touched.
    #
    # A member declares FILENAME, URN_PREFIX, LANGUAGE and MANIFEST and its
    # own #metadata_for(data, document_ref) (the rendering, script and date
    # claims are the member's); fetch is Nabu::FileFetch (conditional GET,
    # sha pin, attic + mass-deletion guard), the probe HEADs the same URL.
    class GetbibleJson < Nabu::Adapter
      # getBible book number → OSIS book id. getBible numbers the
      # deuterocanon from 67 up; 40–66 are the NT.
      BOOKS = {
        1 => "Gen", 2 => "Exod", 3 => "Lev", 4 => "Num", 5 => "Deut", 6 => "Josh", 7 => "Judg",
        8 => "Ruth", 9 => "1Sam", 10 => "2Sam", 11 => "1Kgs", 12 => "2Kgs", 13 => "1Chr", 14 => "2Chr",
        15 => "Ezra", 16 => "Neh", 17 => "Esth", 18 => "Job", 19 => "Ps", 20 => "Prov", 21 => "Eccl",
        22 => "Song", 23 => "Isa", 24 => "Jer", 25 => "Lam", 26 => "Ezek", 27 => "Dan", 28 => "Hos",
        29 => "Joel", 30 => "Amos", 31 => "Obad", 32 => "Jonah", 33 => "Mic", 34 => "Nah", 35 => "Hab",
        36 => "Zeph", 37 => "Hag", 38 => "Zech", 39 => "Mal",
        40 => "Matt", 41 => "Mark", 42 => "Luke", 43 => "John", 44 => "Acts", 45 => "Rom", 46 => "1Cor",
        47 => "2Cor", 48 => "Gal", 49 => "Eph", 50 => "Phil", 51 => "Col", 52 => "1Thess",
        53 => "2Thess", 54 => "1Tim", 55 => "2Tim", 56 => "Titus", 57 => "Phlm", 58 => "Heb",
        59 => "Jas", 60 => "1Pet", 61 => "2Pet", 62 => "1John", 63 => "2John", 64 => "3John",
        65 => "Jude", 66 => "Rev",
        67 => "1Esd", 69 => "Tob", 70 => "Jdt", 73 => "Wis", 74 => "Sir", 75 => "Bar", 79 => "PrMan",
        80 => "1Macc", 81 => "2Macc", 84 => "EpJer"
      }.freeze
      NT = (40..66)

      def self.manifest = self::MANIFEST

      # The probe HEADs the translation file: reachability + Last-Modified
      # drift vs the .file-fetch.json pin. The license rides inside the
      # file, re-read at every real fetch.
      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: self::FILENAME, zip_url: manifest.upstream_url, metadata_url: nil,
          state_subdir: "", state_file: Nabu::FileFetch::STATE_FILE
        )]
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = translation_path(workdir)
        return unless path

        translation(path).fetch("books").each do |book|
          code = BOOKS[book["nr"]] or next
          yield Nabu::DocumentRef.new(
            source_id: manifest.id, id: "#{self.class::URN_PREFIX}#{code.downcase}", path: File.expand_path(path),
            metadata: { "book" => code, "book_nr" => book["nr"], "title" => book["name"],
                        "language" => self.class::LANGUAGE }
          )
        end
      end

      def discovery_skips(workdir)
        grains = Dir.glob(File.join(workdir, "**", "*.json")).reject { |p| File.basename(p) == self.class::FILENAME }
        path = translation_path(workdir)
        unknown = path ? translation(path).fetch("books").reject { |book| BOOKS.key?(book["nr"]) } : []
        Nabu::Adapter::DiscoverySkips.new(
          skipped_by_rule: grains.size,
          unrecognized: unknown.size,
          notes: unknown.map { |book| "getBible book nr #{book['nr']} (#{book['name']}) has no OSIS code" }
        )
      end

      def parse(document_ref)
        data = translation(document_ref.path)
        nr = document_ref.metadata.fetch("book_nr")
        book = data.fetch("books").find { |entry| entry["nr"] == nr } or
          raise Nabu::ParseError, "#{document_ref.path}: book nr #{nr} not found"

        language = self.class::LANGUAGE
        document = Nabu::Document.new(urn: document_ref.id, language: language, canonical_path: document_ref.path,
                                      title: Normalize.nfc(book["name"]), metadata: metadata_for(data, document_ref))
        book.fetch("chapters").each do |chapter|
          chapter.fetch("verses").each do |verse|
            document << Nabu::Passage.new(urn: "#{document_ref.id}:#{chapter.fetch('chapter')}.#{verse.fetch('verse')}",
                                          language: language, text: Normalize.nfc(verse.fetch("text").split.join(" ")),
                                          sequence: document.size + 1)
          end
        end
        raise Nabu::ParseError, "#{document_ref.id}: no verses" if document.empty?

        document
      rescue Nabu::ValidationError, KeyError => e
        raise Nabu::ParseError, "#{document_ref.path}: #{document_ref.id}: #{e.message}"
      end

      # Download the one translation file via FileFetch (conditional GET,
      # sha pin, attic + guard contract). No network in tests: WebMock.
      def fetch(workdir, progress: nil, force: false)
        result = Nabu::FileFetch.sync!(
          url: manifest.upstream_url, dir: workdir, filename: self.class::FILENAME,
          attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress,
          guard: ->(doomed) { guard_mass_deletion!(workdir, doomed, force: force) }
        )
        FetchReport.new(sha: result.sha, fetched_at: Time.now, notes: attic_notes(result.atticked))
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "#{manifest.id} fetch failed into #{workdir}: #{e.message}"
      end

      private

      def translation_path(workdir)
        Dir.glob(File.join(workdir, "**", self.class::FILENAME)).min
      end

      # The parsed file, held once per instance (every book parses from one
      # file; re-reading it per book would cost a full JSON parse each).
      # Keyed by path + mtime + size so a re-fetch is never served stale.
      def translation(path)
        stat = File.stat(path)
        key = [File.expand_path(path), stat.mtime, stat.size]
        return @translation if @translation_key == key

        @translation_key = key
        @translation = JSON.parse(SourceRead.utf8_file(path, label: manifest.id))
      rescue JSON::ParserError => e
        @translation_key = nil
        raise Nabu::ParseError, "#{path}: malformed getBible JSON: #{e.message}"
      end

      def testament(document_ref) = NT.cover?(document_ref.metadata.fetch("book_nr")) ? "nt" : "ot"

      # The edition year a translation title states ("1757 Church Slavonic
      # Elizabeth Bible", "Cherokee New Testament (1860) …") — nil when none.
      def title_year(title) = title.to_s[/\b1[5-9]\d\d\b/]&.to_i
    end
  end
end
