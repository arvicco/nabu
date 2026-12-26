# frozen_string_literal: true

require "date"
require "digest"
require "fileutils"
require "json"
require "tmpdir"

require_relative "../fetch/zip_fetch"
require_relative "../fetch/wiki_fetch"
require_relative "../redirect_follow"
require_relative "../normalize"
require_relative "../shell"
require_relative "ntvmr_tei_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # The shared machinery of the sources cut from the IGNTP / ITSEE deposits
    # in the University of Birmingham's eData repository: each source takes a
    # fixed list of DOI'd records (Deposit), each either one zip of TEI
    # transcriptions or a list of single TEI files, every byte sha256-pinned.
    # The transcriptions are one encoding (the IGNTP XML guidelines, the
    # ntvmr-tei parser family); a subclass names its deposits, how a file
    # name becomes a document (or a skip), and the document's title, language
    # and metadata.
    #
    # == Fetch
    #
    # A deposit whose state file carries its pin and whose members are all
    # present is reused with no request. Otherwise ONE GET per zip (or per
    # file), the sha256 pin checked before anything is written; a zip's
    # transcription members (member_glob under zip_top) are unpacked into
    # the deposit's directory — never a .git/, .DS_Store or __MACOSX/. A
    # held file whose bytes differ goes to the attic before it is replaced;
    # nothing is ever deleted.
    class IgntpDeposits < Nabu::Adapter
      # One record's grain. A zip deposit names zip_url/zip_sha256/zip_top/
      # member_glob/member_count (the member count the record holds) and the
      # directory its members go to (dir); a files deposit names files —
      # [{url:, sha256:, path:}], path relative to the workdir.
      Deposit = Data.define(:id, :record, :doi, :dir, :zip_url, :zip_sha256, :zip_top, :member_glob, :member_count,
                            :files, :state_file) do
        def initialize(id:, record:, doi:, dir: nil, zip_url: nil, zip_sha256: nil, zip_top: nil, member_glob: nil,
                       member_count: nil, files: [], state_file: nil)
          super
        end

        def zip? = !zip_url.nil?

        # The pin a state file records: the zip's sha256, or one digest over
        # the files' pins.
        def pin = zip? ? zip_sha256 : Digest::SHA256.hexdigest(files.map { |file| file.fetch(:sha256) }.join("\n"))
      end

      # The book stems of the ntvmr-tei parser (sblgnt's urn stems) → the
      # book's English name, for titles.
      BOOK_NAMES = {
        "matt" => "Matthew", "mark" => "Mark", "luke" => "Luke", "john" => "John", "acts" => "Acts",
        "rom" => "Romans", "1cor" => "1 Corinthians", "2cor" => "2 Corinthians", "gal" => "Galatians",
        "eph" => "Ephesians", "phil" => "Philippians", "col" => "Colossians", "1thess" => "1 Thessalonians",
        "2thess" => "2 Thessalonians", "1tim" => "1 Timothy", "2tim" => "2 Timothy", "titus" => "Titus",
        "phlm" => "Philemon", "heb" => "Hebrews", "jas" => "James", "1pet" => "1 Peter", "2pet" => "2 Peter",
        "1john" => "1 John", "2john" => "2 John", "3john" => "3 John", "jude" => "Jude", "rev" => "Revelation"
      }.freeze
      BOOK_STEMS = NtvmrTeiParser::BOOKS.to_h { |number, (_, stem, _)| [number, stem] }.freeze
      NONCOMMERCIAL_CLASS = "nc"
      FIXTURE_FILES = %w[README.md manifest.yml].freeze

      def self.remote_probe_strategy = :http_zip

      # Liveness on each deposit's zip (or first file): the deposits are
      # fixed, the pins are the identity.
      def self.http_probe_targets
        self::DEPOSITS.map do |deposit|
          url = deposit.zip? ? deposit.zip_url : deposit.files.first.fetch(:url)
          Nabu::Adapter::HttpProbeTarget.new(label: "#{deposit.id}: #{File.basename(url)}", zip_url: url,
                                             metadata_url: nil, state_subdir: "", liveness_only: true)
        end
      end

      # A siglum's urn slug: downcased, whitespace removed.
      def self.siglum_slug(token) = token.downcase.gsub(/[[:space:]]+/, "")

      # +deposits+ overrides the declared list (tests: fixture zips and pins).
      def initialize(http: Nabu::ZipFetch.default_http, deposits: self.class::DEPOSITS, clock: -> { Time.now })
        super()
        @http = http
        @deposits = deposits
        @clock = clock
      end

      # -- fetch -------------------------------------------------------------

      def fetch(workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
        notes = @deposits.map do |deposit|
          next "#{deposit.id}: held deposit reused (pin #{deposit.pin[0, 12]})" if held?(workdir, deposit)

          fetch_deposit(workdir, deposit, progress)
        end
        Nabu::FetchReport.new(sha: Digest::SHA256.hexdigest(@deposits.map(&:pin).join("\n")), fetched_at: @clock.call,
                              notes: notes.join("; "))
      rescue Nabu::Shell::Error => e
        raise Nabu::FetchError, "#{slug}: unzip failed: #{e.message}"
      end

      # -- discover ----------------------------------------------------------

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        scan(workdir).fetch(:refs).each(&block)
      end

      def discovery_skips(workdir)
        result = scan(workdir)
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: result.fetch(:skipped).size,
                                          unrecognized: result.fetch(:unrecognized).size,
                                          notes: result.fetch(:skipped) + result.fetch(:unrecognized))
      end

      private

      def slug = self.class::SLUG

      # -- fetch internals ---------------------------------------------------

      def fetch_deposit(workdir, deposit, progress)
        if deposit.zip?
          progress&.call("#{slug}: GET #{deposit.zip_url}\n")
          body = download(deposit.zip_url, deposit.zip_sha256, deposit)
          installed = Dir.mktmpdir("#{slug}-") do |stage|
            install!(workdir, unpack!(body, stage, deposit).map { |member| [member, deposit.dir] })
          end
          write_state!(workdir, deposit, bytes: body.bytesize)
          note = "#{deposit.id}: zip sha256 pin verified; #{deposit.member_count} transcriptions unpacked into " \
                 "#{deposit.dir}/ (.git/, .DS_Store and __MACOSX/ not unpacked)"
        else
          installed = fetch_files(workdir, deposit, progress)
          write_state!(workdir, deposit, bytes: nil)
          note = "#{deposit.id}: #{deposit.files.size} files, each sha256 pin verified"
        end
        [note, attic_notes(installed)].compact.join(", ")
      end

      def fetch_files(workdir, deposit, progress)
        bodies = deposit.files.map do |file|
          progress&.call("#{slug}: GET #{file.fetch(:url)}\n")
          [file, download(file.fetch(:url), file.fetch(:sha256), deposit)]
        end
        Dir.mktmpdir("#{slug}-") do |stage|
          staged = bodies.map do |file, body|
            path = File.join(stage, File.basename(file.fetch(:path)))
            File.binwrite(path, body)
            [path, File.dirname(file.fetch(:path))]
          end
          install!(workdir, staged)
        end
      end

      def held?(workdir, deposit)
        state = read_state(workdir, deposit)
        return false unless state && state["sha256"] == deposit.pin

        if deposit.zip?
          Dir.glob(File.join(workdir, deposit.dir, deposit.member_glob)).size == deposit.member_count
        else
          deposit.files.all? { |file| File.file?(File.join(workdir, file.fetch(:path))) }
        end
      end

      def download(url, pin, deposit)
        response, = Nabu::RedirectFollow.get(url, http: @http, error: Nabu::FetchError,
                                                  headers: { "User-Agent" => Nabu::WikiFetch::USER_AGENT })
        body = response.body.to_s.b
        sha = Digest::SHA256.hexdigest(body)
        return body if sha == pin

        raise Nabu::FetchError, "#{slug}: #{File.basename(url)} misses the sha256 pin (expected #{pin}, got " \
                                "#{sha}, #{body.bytesize} B) — the record is a fixed deposit; read " \
                                "#{deposit.record} before re-pinning it"
      end

      # The zip's transcription members, unpacked under +stage+ → their
      # paths. The member count is the deposit's own.
      def unpack!(body, stage, deposit)
        zip = File.join(stage, "deposit.zip")
        File.binwrite(zip, body)
        pattern = [deposit.zip_top, deposit.member_glob].compact.join("/")
        Nabu::Shell.run("unzip", "-q", "-o", zip, pattern, "-x", "__MACOSX/*", "-d", stage)
        members = Dir.glob(File.join(*[stage, deposit.zip_top, deposit.member_glob].compact))
        return members if members.size == deposit.member_count

        raise Nabu::FetchError, "#{slug}: #{deposit.id}'s zip holds #{members.size} #{deposit.member_glob} " \
                                "member(s), the deposit #{deposit.member_count} — nothing installed"
      end

      # Copies each [staged file, target dir] into the workdir (tmp+rename);
      # a held file with other bytes goes to the attic first. Returns the
      # atticked relative paths.
      def install!(workdir, staged)
        staged.sort.filter_map do |member, dir|
          target = File.join(workdir, dir, File.basename(member))
          bytes = SourceRead.binary_file(member, &:read)
          next if File.file?(target) && SourceRead.binary_file(target, &:read) == bytes

          atticked = attic!(workdir, target) if File.file?(target)
          write_atomic!(target, bytes)
          atticked
        end
      end

      def attic!(workdir, target)
        rel = target.delete_prefix("#{workdir}/")
        copy = File.join(workdir, ATTIC_DIRNAME, rel)
        return rel if File.file?(copy) # first copy wins

        write_atomic!(copy, SourceRead.binary_file(target, &:read))
        rel
      end

      def attic_notes(atticked)
        return nil if atticked.empty?

        "atticked #{atticked.size} superseded file(s): #{atticked.first(5).join(', ')}"
      end

      def state_path(workdir, deposit)
        File.join(workdir, deposit.state_file || ".#{slug}-fetch-#{deposit.id}.json")
      end

      def write_state!(workdir, deposit, bytes:)
        state = { "record" => deposit.record, "doi" => deposit.doi, "sha256" => deposit.pin,
                  "url" => deposit.zip_url, "bytes" => bytes, "members" => deposit.member_count,
                  "files" => deposit.zip? ? nil : deposit.files.map { |file| file.fetch(:path) },
                  "fetched_on" => @clock.call.utc.to_date.iso8601 }.compact
        write_atomic!(state_path(workdir, deposit), "#{JSON.pretty_generate(state)}\n")
      end

      def read_state(workdir, deposit)
        path = state_path(workdir, deposit)
        File.file?(path) ? JSON.parse(SourceRead.utf8_file(path, label: "#{slug} state")) : nil
      rescue JSON::ParserError
        nil
      end

      def write_atomic!(target, body)
        FileUtils.mkdir_p(File.dirname(target))
        File.binwrite("#{target}.tmp", body)
        File.rename("#{target}.tmp", target)
      end

      # -- discovery internals -----------------------------------------------

      # Every file under the workdir (dotfiles, the attic and the fixture
      # tree's README/manifest excepted) goes to the subclass's #classify,
      # which answers [:ref, refs] / [:skip, note] / [:unknown, note].
      def scan(workdir)
        result = { refs: [], skipped: [], unrecognized: [] }
        Dir.glob(File.join(workdir, "**", "*")).each do |path|
          next unless File.file?(path)

          rel = path.delete_prefix("#{workdir}/")
          next if rel.split("/").any? { |part| part.start_with?(".") } || FIXTURE_FILES.include?(rel)

          kind, value = classify(rel, File.expand_path(path))
          case kind
          when :ref then result[:refs].concat(Array(value))
          when :skip then result[:skipped] << value
          else result[:unrecognized] << value
          end
        end
        result
      end

      # -- parse internals ---------------------------------------------------

      def read(path, label)
        SourceRead.utf8_file(path, label: label)
      rescue Errno::ENOENT => e
        raise ParseError, "#{path}: unreadable transcription: #{e.message}"
      end

      # The parsed transcription, optionally restricted to one book (a whole
      # manuscript's file cut into one document per book).
      def transcription(document_ref, label)
        result = NtvmrTeiParser.parse(read(document_ref.path, label), label: document_ref.path)
        book = document_ref.metadata["only_book"]
        return result unless book

        verses = result.verses.select { |verse| verse.key && BOOK_STEMS[verse.key.first] == book }
        result.with(verses: verses)
      end

      # The document from the parser's verses; a document with none is an
      # upstream answer the source cannot use.
      def build(document_ref, result, language:, title:, metadata:, license_override:)
        document = Nabu::Document.new(urn: document_ref.id, language: language, canonical_path: document_ref.path,
                                      title: Normalize.nfc(title), metadata: metadata,
                                      license_override: license_override)
        result.verses.each do |verse|
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{verse.urn_tail}", language: language,
                                        text: verse.text, sequence: document.size + 1,
                                        annotations: verse.annotations)
        end
        raise ParseError, "#{document_ref.path}: the transcription carries no lettered verse" if document.empty?

        document
      end

      def admit_license!(document_ref, header)
        return if header.license_statement

        raise ParseError, "#{document_ref.path}: no licence statement in the TEI header — not admitted"
      end

      def holding(header) = [header.settlement, header.repository, header.idno].compact.join(", ")

      # The counts every witness document carries.
      def verse_counts(result)
        verses = result.verses.select { |verse| verse.key&.size == 3 && !verse.annotations["occurrence"] }
        { "verses" => verses.size,
          "occurrences" => count_or_nil(result.verses.count { |verse| verse.annotations["occurrence"] }),
          "verses_letterless" => count_or_nil(result.letterless) }
      end

      def header_metadata(header)
        { "country" => header.country, "settlement" => header.settlement, "repository" => header.repository,
          "idno" => header.idno, "fragments" => header.fragments.empty? ? nil : header.fragments,
          "hands" => header.hands.empty? ? nil : header.hands,
          "credits" => header.credits.empty? ? nil : header.credits, "edition" => header.edition,
          "copyright" => header.copyright, "license_statement" => header.license_statement }
      end

      def count_or_nil(count) = count.zero? ? nil : count
    end
  end
end
