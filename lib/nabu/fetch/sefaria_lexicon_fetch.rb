# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "tmpdir"

require_relative "file_fetch"
require_relative "../bson_reader"
require_relative "../redirect_follow"

module Nabu
  # The fetch behind the Sefaria lexicon shelves (Adapters::SefariaLexicon).
  # Sefaria serves its lexicons (BDB, Jastrow, Klein, Sefer HaShorashim …)
  # through its web API one entry per request, and in bulk ONLY inside its
  # public MongoDB dump — the Sefaria-Export bucket carries the texts, the
  # lexicon indexes' schemas, but no lexicon entries (books.json, read
  # 2026-12-13). The dump is one public object, refreshed daily:
  #
  #   https://storage.googleapis.com/sefaria-mongo-backup/dump_small.tar.gz
  #   (2,720,502,501 bytes, Last-Modified 2026-12-12; "dump_small" = the
  #   public dump without the history collection)
  #
  # Of its members two are read — ./dump/sefaria/lexicon_entry.bson (188 MB:
  # every entry of every lexicon, 130,495 documents on 2026-12-12) and
  # ./dump/sefaria/lexicon.bson (the lexicon records) — and of those only
  # the one lexicon's documents are kept, as verbatim BSON bytes, in the
  # shelf's canonical tree:
  #
  #   lexicon_entry.bson   this lexicon's entry documents, dump order
  #   lexicon.bson         this lexicon's own record (name, language,
  #                        attribution, version title)
  #   .sefaria-lexicon.json  the pin: Last-Modified, the content sha256,
  #                        the entry count
  #
  # Every other member of the dump (texts, links, sheets, users' public
  # data …) is a rejected grain: streamed past, never written.
  #
  # Mechanics: a conditional GET (If-Modified-Since from the pin, only
  # while the entries file is on disk) — a 304 touches nothing; a 200
  # streams the archive into a private temp dir (never the canonical
  # tree), `tar` extracts the two members, the filter writes the shelf's
  # two files beside them, and only a CHANGED content sha replaces the
  # live files — the daily re-cut of an unchanged lexicon re-pins
  # Last-Modified and leaves the tree byte-identical. The caller's +guard+
  # sees (previous entry count, new entry count) before the tree mutates
  # and may raise (the shrink breaker).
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

    # +sha+: the content pin (on a 304 the stored one); +entries+: the
    # kept entry count; +changed+: whether the live files were replaced.
    Result = Data.define(:sha, :entries, :not_modified, :changed)

    def self.sync!(lexicon:, dir:, url: DUMP_URL, http: FileFetch.default_http, progress: nil, guard: nil)
      new(lexicon: lexicon, dir: dir, url: url, http: http, progress: progress).sync!(guard: guard)
    end

    def initialize(lexicon:, dir:, url: DUMP_URL, http: FileFetch.default_http, progress: nil)
      @lexicon = lexicon
      @dir = dir
      @url = url
      @http = http
      @progress = progress
    end

    def sync!(guard: nil)
      Dir.mktmpdir("nabu-sefaria-dump") do |tmp|
        archive = File.join(tmp, ARCHIVE)
        response = download(archive)
        if response.status == 304
          return Result.new(sha: state["sha256"], entries: state["entries"], not_modified: true, changed: false)
        end

        staged = stage(archive, tmp)
        guard&.call(state["entries"].to_i, staged.fetch(:entries))
        changed = content_moved?(staged)
        install!(staged) if changed
        write_state!(response.headers["last-modified"], staged)
        Result.new(sha: staged.fetch(:sha), entries: staged.fetch(:entries), not_modified: false, changed: changed)
      end
    end

    private

    def download(archive)
      @progress&.call("Downloading #{@url} (the Sefaria public dump; only the #{@lexicon} entries are kept)…\n")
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

    # Extract the two members, filter them to this lexicon into tmp/out.
    def stage(archive, tmp)
      Nabu::Shell.run("tar", "-xzf", archive, "-C", tmp, *MEMBERS.values)
      out = File.join(tmp, "out")
      FileUtils.mkdir_p(out)
      entries = filter(File.join(tmp, MEMBERS.fetch(ENTRIES_FILE)), File.join(out, ENTRIES_FILE)) do |document|
        document["parent_lexicon"] == @lexicon
      end
      raise Error, "the dump carries no #{@lexicon.inspect} entries" if entries.zero?

      records = filter(File.join(tmp, MEMBERS.fetch(LEXICON_FILE)), File.join(out, LEXICON_FILE)) do |document|
        document["name"] == @lexicon
      end
      raise Error, "the dump carries no #{@lexicon.inspect} lexicon record" unless records == 1

      { dir: out, entries: entries, sha: content_sha(out) }
    rescue Nabu::Shell::Error => e
      raise Error, "cannot extract the lexicon members from #{@url}: #{e.message}"
    rescue BsonReader::MalformedError => e
      raise Error, "malformed BSON in the dump: #{e.message}"
    end

    def filter(source, destination)
      kept = 0
      File.open(source, "rb") do |input|
        File.open(destination, "wb") do |output|
          BsonReader.each_raw(input) do |raw|
            next unless yield(BsonReader.decode(raw))

            output << raw
            kept += 1
          end
        end
      end
      kept
    end

    def content_sha(dir)
      digest = Digest::SHA256.new
      [ENTRIES_FILE, LEXICON_FILE].each { |name| digest << Digest::SHA256.file(File.join(dir, name)).hexdigest }
      digest.hexdigest
    end

    # The live files are replaced only when the content moved.
    def content_moved?(staged)
      live = [ENTRIES_FILE, LEXICON_FILE].all? { |name| File.file?(File.join(@dir, name)) }
      !(live && state["sha256"] == staged.fetch(:sha))
    end

    def install!(staged)
      FileUtils.mkdir_p(@dir)
      [ENTRIES_FILE, LEXICON_FILE].each do |name|
        FileUtils.mv(File.join(staged.fetch(:dir), name), File.join(@dir, name), force: true)
      end
    end

    def state
      @state ||= begin
        path = File.join(@dir, STATE_FILE)
        File.file?(path) ? JSON.parse(File.read(path)) : {}
      rescue JSON::ParserError
        {}
      end
    end

    def write_state!(last_modified, staged)
      FileUtils.mkdir_p(@dir)
      record = { "last_modified" => last_modified, "sha256" => staged.fetch(:sha),
                 "entries" => staged.fetch(:entries), "lexicon" => @lexicon, "url" => @url }
      File.write(File.join(@dir, STATE_FILE), JSON.pretty_generate(record))
      @state = record
    end
  end
end
