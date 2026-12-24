# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "time"
require "uri"

require_relative "../redirect_follow"
require_relative "zip_fetch"
require_relative "git_fetch"
require_relative "../version"

module Nabu
  # Paged harvest of the ALIM archive (Archivio della Latinità Italiana del
  # Medioevo) through its public Solr select endpoint — the only machine
  # route the archive serves (the digital library's own pages are an
  # Angular app over the same endpoint). One JSON file per record:
  #
  #   records/<grain>/<sf_unique_id>.json   the Solr document, the
  #                                         requested fields verbatim
  #
  # Each GRAIN is one filtered query with its own field list (a Grain):
  # the literary works keep their per-work HTML rendering; the charters
  # keep their plain text, because every charter's Solr document also
  # stores the HTML of its WHOLE edition volume (~0.4 MB, the same bytes
  # on every charter of the volume) — never requested.
  #
  # == The walk
  #
  #   1. per grain, a rows=0 count (numFound);
  #   2. pages of +rows+ records, sorted by sf_unique_id (a stable total
  #      order, so start/rows paging cannot skip or repeat), +delay+
  #      seconds between requests. Every page must carry exactly the rows
  #      the count promises and the same numFound; a short page or a moved
  #      total is an Error (the archive changed mid-walk: re-run).
  #
  # == Retention (the KorpFetch mold)
  #
  # Pages stage under .alim-staging/ (the live tree untouched); the
  # caller's guard sees the records upstream stopped serving; doomed files
  # are preserved under the attic with a GitFetch-format manifest; the
  # ledger (.alim-fetch.json) records the counts, the pin and every file's
  # sha. The pin is an aggregate sha256 over the landed (relpath, sha) set.
  class AlimFetch
    class Error < Nabu::Error; end

    SELECT_URL = "https://solr.alim.unisi.it/solr/alim/select"
    LEDGER_FILE = ".alim-fetch.json"
    RECORDS_DIR = "records"
    STAGING_DIR = ".alim-staging"
    SORT = "sf_unique_id asc"
    # const: crawl politeness pause between requests, not a corpus claim
    DELAY = 3.0

    USER_AGENT = "nabu/#{Nabu::VERSION} (personal research corpus; " \
                 "+https://github.com/arvicco/nabu; contact: arvicco@nabu.ac)".freeze

    # One filtered query: +name+ the records/ subdirectory, +filter+ the
    # Solr fq, +fields+ the fl list, +rows+ the page size.
    Grain = Data.define(:name, :filter, :fields, :rows)

    Result = Data.define(:sha, :counts, :records, :atticked)

    def self.sync!(dir:, attic_dir:, grains:, guard: nil, **)
      fetch = new(dir: dir, attic_dir: attic_dir, grains: grains, **)
      fetch.prepare!
      guard&.call(fetch.doomed_paths)
      fetch.complete!
      Result.new(sha: fetch.sha, counts: fetch.counts, records: fetch.records, atticked: fetch.atticked)
    end

    def initialize(dir:, attic_dir:, grains:, http: ZipFetch.default_http, delay: DELAY, progress: nil,
                   sleeper: ->(seconds) { Kernel.sleep(seconds) })
      @dir = dir
      @attic_dir = attic_dir
      @grains = grains
      @http = http
      @delay = delay
      @progress = progress
      @sleeper = sleeper
      @requests = 0
      @counts = {}
      @atticked = []
    end

    attr_reader :sha, :counts, :atticked

    def records = @staged_relpaths.size

    # Phase 1 — count, page every grain into the staging dir, pin, doomed.
    def prepare!
      FileUtils.rm_rf(staging_root)
      begin
        @grains.each { |grain| harvest!(grain) }
      rescue Error
        FileUtils.rm_rf(staging_root)
        raise
      end
      @staged_relpaths = relpaths(staging_root)
      @sha = aggregate_sha
      @doomed_relpaths = relpaths(records_root) - @staged_relpaths
    end

    def doomed_paths = @doomed_relpaths.map { |rel| File.join(records_root, rel) }

    # Phase 2 — attic the doomed, swap the staged tree in, write the ledger.
    def complete!
      attic_doomed!
      FileUtils.rm_rf(records_root)
      FileUtils.mkdir_p(staging_root)
      FileUtils.mv(staging_root, records_root)
      write_ledger!
    end

    private

    def records_root = File.join(@dir, RECORDS_DIR)
    def staging_root = File.join(@dir, STAGING_DIR)

    def relpaths(root)
      return [] unless Dir.exist?(root)

      Dir.glob("*/*.json", base: root).sort
    end

    # -- the walk ------------------------------------------------------------

    def harvest!(grain)
      total = select(grain, start: 0, rows: 0).dig("response", "numFound")
      raise Error, "#{grain.name}: the count answered no numFound" unless total.is_a?(Integer)

      @counts[grain.name] = total
      start = 0
      while start < total
        began = Time.now
        body = select(grain, start: start, rows: grain.rows)
        docs = page_docs(grain, body, start, total)
        docs.each { |doc| land(grain, doc) }
        start += docs.size
        @progress&.call("alim #{grain.name} #{start}/#{total} records, #{(Time.now - began).round(1)} s\n")
      end
    end

    def page_docs(grain, body, start, total)
      found = body.dig("response", "numFound")
      docs = body.dig("response", "docs")
      raise Error, "#{grain.name}: page at #{start} carried no docs array" unless docs.is_a?(Array)
      raise Error, "#{grain.name}: numFound moved #{total} → #{found} mid-walk (re-run)" unless found == total

      expected = [grain.rows, total - start].min
      if docs.size != expected
        raise Error,
              "#{grain.name}: page at #{start} returned #{docs.size} of #{expected} records"
      end

      docs
    end

    def land(grain, doc)
      id = doc["sf_unique_id"].to_s
      raise Error, "#{grain.name}: a record without sf_unique_id" unless id.match?(/\A[\w.-]+\z/)

      path = File.join(staging_root, grain.name, "#{id}.json")
      raise Error, "#{grain.name}: #{id} served twice" if File.exist?(path)

      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, "#{JSON.pretty_generate(doc)}\n")
    end

    def select(grain, start:, rows:)
      @sleeper.call(@delay) if @requests.positive? && @delay.positive?
      @requests += 1
      params = [["q", "*:*"], ["fq", grain.filter], ["sort", SORT], ["start", start.to_s], ["rows", rows.to_s],
                ["wt", "json"], ["fl", grain.fields.join(",")]]
      url = "#{SELECT_URL}?#{URI.encode_www_form(params)}"
      response, = RedirectFollow.get(url, http: @http, error: Error, headers: { "User-Agent" => USER_AGENT })
      JSON.parse(response.body.to_s)
    rescue JSON::ParserError => e
      raise Error, "#{grain.name}: malformed JSON at start=#{start}: #{e.message}"
    end

    # -- landing ---------------------------------------------------------------

    def aggregate_sha
      lines = @staged_relpaths.map do |rel|
        "#{rel}\0#{Digest::SHA256.file(File.join(staging_root, rel)).hexdigest}"
      end
      Digest::SHA256.hexdigest(lines.join("\n"))
    end

    def attic_doomed!
      @doomed_relpaths.each do |rel|
        source = File.join(records_root, rel)
        destination = File.join(@attic_dir, RECORDS_DIR, rel)
        next if !File.file?(source) || File.exist?(destination)

        FileUtils.mkdir_p(File.dirname(destination))
        FileUtils.cp(source, destination)
        @atticked << File.join(RECORDS_DIR, rel)
      end
      record_manifest! unless @atticked.empty?
    end

    def record_manifest!
      path = File.join(@attic_dir, GitFetch::ATTIC_MANIFEST)
      manifest = File.exist?(path) ? JSON.parse(File.read(path)) : {}
      @atticked.each { |rel| manifest[rel] ||= @sha }
      File.write(path, JSON.pretty_generate(manifest))
    end

    def write_ledger!
      files = relpaths(records_root).to_h do |rel|
        [File.join(RECORDS_DIR, rel), Digest::SHA256.file(File.join(records_root, rel)).hexdigest]
      end
      ledger = { "harvest" => { "select_url" => SELECT_URL, "fetched_at" => Time.now.utc.iso8601,
                                "pin" => @sha, "counts" => @counts, "requests" => @requests },
                 "files" => files }
      File.write(File.join(@dir, LEDGER_FILE), JSON.pretty_generate(ledger))
    end
  end
end
