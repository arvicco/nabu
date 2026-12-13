# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "tmpdir"

require_relative "file_fetch"
require_relative "../bson_reader"
require_relative "../redirect_follow"

module Nabu
  # The fetch behind the sefaria-lexicons module (Adapters::SefariaLexicons):
  # ONE download of Sefaria's public MongoDB dump for every Sefaria lexicon
  # shelf. Sefaria serves its lexicons (BDB, Jastrow, Klein, Sefer
  # HaShorashim …) through its web API one entry per request, and in bulk
  # ONLY inside that dump — the Sefaria-Export bucket carries the texts and
  # the lexicon indexes' schemas, but no lexicon entries (books.json, read
  # 2026-12-13). The dump is one public object, refreshed daily:
  #
  #   https://storage.googleapis.com/sefaria-mongo-backup/dump_small.tar.gz
  #   (2,720,502,501 bytes, Last-Modified 2026-12-12; "dump_small" = the
  #   public dump without the history collection)
  #
  # Of its members two are kept, byte-verbatim, in the module's tree:
  #
  #   lexicon_entry.bson     ./dump/sefaria/lexicon_entry.bson — every
  #                          entry of every lexicon (196,698,901 bytes,
  #                          130,495 documents, eleven lexicons, 2026-12-12)
  #   lexicon.bson           ./dump/sefaria/lexicon.bson — the lexicon
  #                          records (name, language, attribution, version)
  #   .sefaria-lexicon.json  the pin: Last-Modified, the content sha256, the
  #                          entry count per lexicon
  #
  # Every other member of the dump (texts, links, sheets …) is a rejected
  # grain: streamed past, never written.
  #
  # Mechanics: a conditional GET (If-Modified-Since from the pin, only while
  # the entries file is on disk) — a 304 touches nothing; a 200 streams the
  # archive into a private temp dir (never the canonical tree), `tar`
  # extracts the two members, one pass reads every document (BSON checked,
  # entries counted per lexicon), and only a CHANGED content sha replaces
  # the live files — the daily re-cut of unchanged lexicons re-pins
  # Last-Modified and leaves the tree byte-identical. The caller's +guard+
  # sees ({ lexicon => held count }, { lexicon => fetched count }) before
  # the tree mutates and may raise (the shrink breaker).
  class SefariaLexiconFetch
    class Error < Nabu::Error; end

    DUMP_URL = "https://storage.googleapis.com/sefaria-mongo-backup/dump_small.tar.gz"
    STATE_FILE = ".sefaria-lexicon.json"
    ENTRIES_FILE = "lexicon_entry.bson"
    LEXICON_FILE = "lexicon.bson"
    ARCHIVE = "dump_small.tar.gz"
    MEMBERS = {
      ENTRIES_FILE => "./dump/sefaria/lexicon_entry.bson",
      LEXICON_FILE => "./dump/sefaria/lexicon.bson"
    }.freeze

    # +sha+: the content pin (on a 304 the stored one); +lexicons+: the
    # entry count per lexicon; +changed+: whether the live files moved.
    Result = Data.define(:sha, :lexicons, :not_modified, :changed)

    # The pin in +dir+ ({} when none).
    def self.state(dir)
      path = File.join(dir, STATE_FILE)
      File.file?(path) ? JSON.parse(File.read(path)) : {}
    rescue JSON::ParserError
      {}
    end

    def self.sync!(dir:, url: DUMP_URL, http: FileFetch.default_http, progress: nil, guard: nil)
      new(dir: dir, url: url, http: http, progress: progress).sync!(guard: guard)
    end

    def initialize(dir:, url: DUMP_URL, http: FileFetch.default_http, progress: nil)
      @dir = dir
      @url = url
      @http = http
      @progress = progress
    end

    def sync!(guard: nil)
      Dir.mktmpdir("nabu-sefaria-dump") do |tmp|
        archive = File.join(tmp, ARCHIVE)
        response = download(archive)
        held = state
        if response.status == 304
          return Result.new(sha: held["sha256"], lexicons: held["lexicons"] || {}, not_modified: true,
                            changed: false)
        end

        staged = stage(archive, tmp)
        guard&.call(held["lexicons"] || {}, staged.fetch(:lexicons))
        changed = content_moved?(staged)
        install!(staged) if changed
        write_state!(response.headers["last-modified"], staged)
        Result.new(sha: staged.fetch(:sha), lexicons: staged.fetch(:lexicons), not_modified: false,
                   changed: changed)
      end
    end

    private

    def state = self.class.state(@dir)

    def download(archive)
      @progress&.call("Downloading #{@url} (the Sefaria public dump; its two lexicon members are kept)…\n")
      response = nil
      File.open(archive, "wb") do |file|
        sink = lambda do
          file.truncate(0)
          file.rewind
          proc { |chunk, _received| file << chunk }
        end
        response, = RedirectFollow.get(@url, http: @http, error: Error, headers: conditional_headers,
                                             accept: [200, 304], stream: sink)
        file << response.body.to_s.b if response.status == 200 && !file.size.positive?
      end
      response
    end

    def conditional_headers
      last_modified = state["last_modified"]
      return {} unless last_modified && File.file?(File.join(@dir, ENTRIES_FILE))

      { "If-Modified-Since" => last_modified }
    end

    # Extract the two members and census them (every document decoded once).
    def stage(archive, tmp)
      Nabu::Shell.run("tar", "-xzf", archive, "-C", tmp, *MEMBERS.values)
      paths = MEMBERS.transform_values { |member| File.join(tmp, member) }
      lexicons = census(paths.fetch(ENTRIES_FILE)) { |document| document["parent_lexicon"].to_s }
      raise Error, "the dump's lexicon_entry collection is empty" if lexicons.empty?

      records = census(paths.fetch(LEXICON_FILE)) { |document| document["name"].to_s }
      raise Error, "the dump carries no lexicon records" if records.empty?

      { paths: paths, lexicons: lexicons.sort.to_h, sha: content_sha(paths) }
    rescue Nabu::Shell::Error => e
      raise Error, "cannot extract the lexicon members from #{@url}: #{e.message}"
    rescue BsonReader::MalformedError => e
      raise Error, "malformed BSON in the dump: #{e.message}"
    end

    def census(path)
      counts = Hash.new(0)
      File.open(path, "rb") { |io| BsonReader.each_document(io) { |document| counts[yield(document)] += 1 } }
      counts
    end

    def content_sha(paths)
      digest = Digest::SHA256.new
      [ENTRIES_FILE, LEXICON_FILE].each { |name| digest << Digest::SHA256.file(paths.fetch(name)).hexdigest }
      digest.hexdigest
    end

    # The live files are replaced only when the content moved.
    def content_moved?(staged)
      live = [ENTRIES_FILE, LEXICON_FILE].all? { |name| File.file?(File.join(@dir, name)) }
      !(live && state["sha256"] == staged.fetch(:sha))
    end

    def install!(staged)
      FileUtils.mkdir_p(@dir)
      staged.fetch(:paths).each { |name, path| FileUtils.mv(path, File.join(@dir, name), force: true) }
    end

    def write_state!(last_modified, staged)
      FileUtils.mkdir_p(@dir)
      record = { "last_modified" => last_modified, "sha256" => staged.fetch(:sha),
                 "entries" => staged.fetch(:lexicons).values.sum, "lexicons" => staged.fetch(:lexicons),
                 "url" => @url }
      File.write(File.join(@dir, STATE_FILE), "#{JSON.pretty_generate(record)}\n")
    end
  end
end
