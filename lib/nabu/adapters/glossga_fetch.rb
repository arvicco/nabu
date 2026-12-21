# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "time"

require_relative "../redirect_follow"
require_relative "../fetch/zip_fetch"
require_relative "../fetch/git_fetch"
require_relative "../version"
require_relative "source_read"

module Nabu
  module Adapters
    # The paged read of the Glossarium Græco-Arabicum's keyless JSON API
    # (glossga.bbaw.de/api, the BBAW TELOTA build). Three request shapes,
    # nothing else is ever asked:
    #
    #   1. /api/words?limit=500&page=N — every word record, the API's own
    #      maximum page (217 pages for the 108,459 records upstream reported
    #      on 2026-12-21); meta.total is upstream's advertised count;
    #   2. /api/sources?limit=500 — the 80 Greek works with their editions,
    #      Arabic witnesses and linked authors, one page;
    #   3. /api/authors?limit=500 — the 38 persons (25 Greek authors, 13
    #      Arabic translators) with lifespans, one page.
    #
    # The words are regrouped by their Greek work (records/<source id>.jsonl,
    # one record per line in id order; a record naming no work lands in
    # records/unsourced.jsonl), so a document is a stable grain: a page of
    # 500 shifts whenever upstream inserts a record, a work does not. The
    # sources and authors bodies are held verbatim as sources.json and
    # authors.json, the sidecars the parse reads.
    #
    # == Integrity
    #
    # Every body must carry the API's licence object naming CC BY 4.0, or
    # the read aborts before anything lands (a licence drift is never
    # ingested silently). Every words page must report the same meta.total
    # as the first; the distinct record ids gathered must number exactly
    # that total (a page boundary that moved mid-read would duplicate or
    # lose records). The sources and authors listings must fit one page.
    #
    # == Pace, resume, retention (the HfRowsFetch mold, mirrored, not extracted)
    #
    # One sequential request per +delay+ seconds (DELAY, 1 s: robots.txt
    # disallows nothing and names no delay); 429 and 5xx retry with doubling
    # back-off up to MAX_ATTEMPTS. Pages stage under .glossga-staging/ keyed
    # by the advertised total, so an interrupted read resumes at the page
    # grain while upstream's count is unchanged. Upstream states no revision,
    # so every sync reads every page (219 requests, about 6–10 minutes).
    # prepare! reads and regroups with the live tree untouched; the
    # caller's guard sees the doomed work files; complete! attics them
    # (GitFetch manifest shape), lands the tree and the state file.
    class GlossgaFetch
      class Error < Nabu::Error; end

      API = "https://glossga.bbaw.de/api"
      STATE_FILE = ".glossga-fetch.json"
      STAGING_DIR = ".glossga-staging"
      RECORDS_DIR = "records"
      UNSOURCED = "unsourced"
      SIDECARS = { "sources" => "sources.json", "authors" => "authors.json" }.freeze
      LICENSE_NAME = "CC BY 4.0"

      # const: the API's documented max_limit, not a corpus count
      PAGE_SIZE = 500
      # const: crawl politeness pause between requests, not a corpus claim
      DELAY = 1.0
      # const: retry ceiling, not a corpus claim
      MAX_ATTEMPTS = 5
      # const: back-off ceiling in seconds, not a corpus claim
      BACKOFF_CAP = 120
      # const: HTTP semantics, not a corpus claim
      RETRIABLE_STATUSES = [429, 500, 502, 503, 504].freeze
      # const: pagination guard (217 pages at the 2026-12-21 census), not a corpus claim
      MAX_PAGES = 1_000

      USER_AGENT = "nabu/#{Nabu::VERSION} (personal research corpus; " \
                   "+https://github.com/arvicco/nabu; contact: arvicco@nabu.ac)".freeze

      Result = Data.define(:sha, :advertised, :records, :documents, :unsourced, :requests, :atticked)

      def self.words_url(page, page_size: PAGE_SIZE) = "#{API}/words?limit=#{page_size}&page=#{page}"

      def self.listing_url(name) = "#{API}/#{name}?limit=#{PAGE_SIZE}"

      # The work-file a record belongs to (workdir-relative).
      def self.document_path(record)
        id = record.dig("source", "id")
        File.join(RECORDS_DIR, "#{id.nil? ? UNSOURCED : Integer(id)}.jsonl")
      end

      def self.sync!(dir:, attic_dir:, guard: nil, **)
        fetch = new(dir: dir, attic_dir: attic_dir, **)
        fetch.prepare!
        guard&.call(fetch.doomed_paths)
        fetch.complete!
        fetch.result
      end

      def initialize(dir:, attic_dir:, page_size: PAGE_SIZE, delay: DELAY, max_attempts: MAX_ATTEMPTS,
                     http: ZipFetch.default_http, progress: nil, sleeper: ->(seconds) { Kernel.sleep(seconds) })
        @dir = dir
        @attic_dir = attic_dir
        @page_size = page_size
        @delay = delay
        @max_attempts = max_attempts
        @http = http
        @progress = progress
        @sleeper = sleeper
        @requests = 0
        @doomed = []
        @atticked = []
      end

      def doomed_paths = @doomed.map { |rel| File.join(@dir, rel) }

      def result
        Result.new(sha: @sha, advertised: @advertised, records: @records, documents: @landed&.size,
                   unsourced: @unsourced, requests: @requests, atticked: @atticked)
      end

      # Phase 1 — every words page, the two listings, the regrouped staged
      # tree; the live tree untouched.
      def prepare!
        first = get_json(self.class.words_url(1, page_size: @page_size), what: "words page 1")
        @advertised = meta_count(first, "total", what: "words page 1")
        last_page = meta_count(first, "last_page", what: "words page 1")
        raise Error, "words: #{last_page} pages reported (over the #{MAX_PAGES} guard)" if last_page > MAX_PAGES

        reset_staging!
        stage!(page_file(1), first)
        (2..last_page).each { |page| read_page(page) }
        SIDECARS.each_key { |name| stage_listing!(name) }
        regroup!
        @doomed = live_documents - staged_documents
      end

      # Phase 2 — attic the vanished, land the tree and the state.
      def complete!
        attic_doomed!
        @doomed.each { |rel| FileUtils.rm_f(File.join(@dir, rel)) }
        land!
        @sha = aggregate_sha
        write_state!
        FileUtils.rm_rf(staging_root)
      end

      private

      def staging_root = File.join(@dir, STAGING_DIR)
      def pages_dir = File.join(staging_root, "pages")
      def tree_dir = File.join(staging_root, "tree")
      def page_file(page) = File.join(pages_dir, format("%05d.json", page))

      # Staged pages survive an interruption only while upstream's
      # advertised total is unchanged.
      # A file this fetch wrote earlier (staged page, state, attic manifest),
      # read back through the encoding belt.
      def held(path) = SourceRead.utf8_file(path, label: "glossga fetch")

      def reset_staging!
        marker = File.join(staging_root, "total")
        FileUtils.rm_rf(staging_root) unless File.file?(marker) && held(marker).strip == @advertised.to_s
        FileUtils.mkdir_p(pages_dir)
        File.write(marker, @advertised.to_s)
        FileUtils.rm_rf(tree_dir)
      end

      def read_page(page)
        return if File.file?(page_file(page))

        body = get_json(self.class.words_url(page, page_size: @page_size), what: "words page #{page}")
        total = meta_count(body, "total", what: "words page #{page}")
        unless total == @advertised
          FileUtils.rm_rf(staging_root)
          raise Error, "words page #{page} reports #{total} records, page 1 #{@advertised} — upstream moved " \
                       "mid-read; re-run to start clean"
        end
        stage!(page_file(page), body)
        @progress&.call("glossga: words page #{page}…\n") if (page % 20).zero?
      end

      def stage_listing!(name)
        body = get_json(self.class.listing_url(name), what: name)
        pages = meta_count(body, "last_page", what: name)
        raise Error, "#{name}: #{pages} pages at limit #{PAGE_SIZE} (one expected)" unless pages == 1

        stage!(File.join(staging_root, SIDECARS.fetch(name)), body)
      end

      def stage!(path, body)
        File.write("#{path}.tmp", JSON.generate(body))
        File.rename("#{path}.tmp", path)
      end

      # Every staged page's records, grouped by work, each file in id order.
      def regroup!
        groups = Hash.new { |hash, key| hash[key] = [] }
        Dir.glob(File.join(pages_dir, "*.json")).each do |page|
          JSON.parse(held(page)).fetch("data").each { |record| groups[self.class.document_path(record)] << record }
        end
        ids = groups.values.flatten.map { |record| record.fetch("id") }
        unless ids.uniq.size == @advertised && ids.size == @advertised
          FileUtils.rm_rf(staging_root)
          raise Error, "the pages hold #{ids.uniq.size} distinct of #{ids.size} records, upstream advertises " \
                       "#{@advertised} — a page boundary moved mid-read; re-run to start clean"
        end

        @records = ids.size
        @unsourced = groups.fetch(File.join(RECORDS_DIR, "#{UNSOURCED}.jsonl"), []).size
        groups.each do |rel, records|
          target = File.join(tree_dir, rel)
          FileUtils.mkdir_p(File.dirname(target))
          File.write(target, records.sort_by { |r| r.fetch("id") }.map { |r| "#{JSON.generate(r)}\n" }.join)
        end
      end

      def staged_documents
        Dir.glob("**/*.jsonl", base: tree_dir).sort
      end

      def live_documents
        return [] unless Dir.exist?(File.join(@dir, RECORDS_DIR))

        Dir.glob("#{RECORDS_DIR}/*.jsonl", base: @dir).sort
      end

      def land!
        @landed = staged_documents
        @landed.each do |rel|
          target = File.join(@dir, rel)
          FileUtils.mkdir_p(File.dirname(target))
          File.rename(File.join(tree_dir, rel), target)
        end
        SIDECARS.each_value { |file| File.rename(File.join(staging_root, file), File.join(@dir, file)) }
      end

      def aggregate_sha
        files = (@landed + SIDECARS.values).sort
        lines = files.map { |rel| "#{rel}\0#{Digest::SHA256.file(File.join(@dir, rel)).hexdigest}" }
        Digest::SHA256.hexdigest(lines.join("\n"))
      end

      def write_state!
        state = { "url" => "#{API}/words", "advertised" => @advertised, "records" => @records,
                  "unsourced" => @unsourced, "sha256" => @sha, "fetched_at" => Time.now.utc.iso8601,
                  "last_modified" => nil, "files" => @landed }
        File.write(File.join(@dir, STATE_FILE), JSON.pretty_generate(state))
      end

      def read_state
        path = File.join(@dir, STATE_FILE)
        File.file?(path) ? JSON.parse(held(path)) : {}
      rescue JSON::ParserError
        {}
      end

      def attic_doomed!
        @doomed.each do |rel|
          source = File.join(@dir, rel)
          destination = File.join(@attic_dir, rel)
          next unless File.file?(source)
          next if File.exist?(destination)

          FileUtils.mkdir_p(File.dirname(destination))
          FileUtils.cp(source, destination)
          @atticked << rel
        end
        record_attic_manifest! unless @atticked.empty?
      end

      def record_attic_manifest!
        path = File.join(@attic_dir, GitFetch::ATTIC_MANIFEST)
        manifest = File.exist?(path) ? JSON.parse(held(path)) : {}
        pin = read_state["sha256"] || "pre-glossga-read"
        @atticked.each { |rel| manifest[rel] ||= pin }
        FileUtils.mkdir_p(@attic_dir)
        File.write(path, JSON.pretty_generate(manifest))
      end

      # -- HTTP -----------------------------------------------------------------

      class RetriableFailure < StandardError; end
      class TransportFailure < StandardError; end
      private_constant :RetriableFailure, :TransportFailure

      # The parsed JSON body of +url+, its licence object checked.
      def get_json(url, what:)
        body = JSON.parse(get_with_retry(url))
        license = body.dig("meta", "license", "name")
        unless license == LICENSE_NAME
          raise Error, "#{what}: the API's licence object reads #{license.inspect}, not #{LICENSE_NAME.inspect} — " \
                       "licence drift, nothing landed"
        end
        body
      rescue JSON::ParserError => e
        raise Error, "#{what} is not JSON (#{e.message})"
      end

      def meta_count(body, key, what:)
        Integer(body.dig("meta", key))
      rescue TypeError, ArgumentError
        raise Error, "#{what}: meta.#{key} is not a count (#{body.dig('meta', key).inspect})"
      end

      def get_with_retry(url)
        attempt = 0
        begin
          attempt += 1
          pause
          response = begin
            RedirectFollow.get(url, http: @http, error: TransportFailure, headers: { "User-Agent" => USER_AGENT },
                                    accept: [200, *RETRIABLE_STATUSES]).first
          rescue TransportFailure => e
            raise RetriableFailure, e.message
          end
          raise RetriableFailure, "HTTP #{response.status} for #{url}" unless response.status == 200

          response.body.to_s.dup.force_encoding(Encoding::UTF_8)
        rescue RetriableFailure => e
          raise Error, "#{e.message} (after #{attempt} attempt(s))" if attempt >= @max_attempts

          @sleeper.call(backoff(attempt))
          retry
        end
      end

      def backoff(attempt) = [@delay.positive? ? @delay * (2**attempt) : 0, BACKOFF_CAP].min

      def pause
        @sleeper.call(@delay) if @delay.positive? && @requests.positive?
        @requests += 1
      end
    end
  end
end
