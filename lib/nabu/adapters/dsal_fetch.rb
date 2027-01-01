# frozen_string_literal: true

require "digest"
require "fileutils"

require_relative "../redirect_follow"
require_relative "../fetch/zip_fetch"
require_relative "../version"
require_relative "source_read"
require_relative "dsal_pages"

module Nabu
  module Adapters
    # The paced page crawl of one Digital Dictionaries of South Asia
    # dictionary (https://dsal.uchicago.edu/dictionaries/), print page by
    # print page: /cgi-bin/app/<dictionary>_query.py?page=<n> answers every
    # entry the print page carries, in print order (DsalPages). The page
    # query is the site's own "Previous Page · Page n · Next Page" browse,
    # linked from every search result ("(p. 392)"); it is the one complete
    # listing the site serves (no headword list, no data file; the search
    # form's begins/ends/contains matches need a non-empty query string).
    #
    # Pages 1 to +last_page+ (each dictionary's last page that carries
    # entries, found 2027-01-01) → pages/<nnnn>.html. After +last_page+ the
    # crawl reads on while pages still carry entries, and stops at the first
    # page that carries none — so an extended digital text is not cut off.
    #
    # == Politeness and resumption
    #
    # Serial, DELAY seconds before every request, the library's
    # User-Agent, transient failures retried. A held page is not asked
    # again (the dictionaries are finished prints; DSAL last changed their
    # data between 2021 and 2024), so an interrupted crawl resumes where it
    # stopped; `force` asks every page again and rewrites only what changed.
    # A page that fails is named and retried on the next sync.
    #
    # == Never deletes
    #
    # A held page stays held. A crawl whose first page carries no entry
    # aborts (Error) before writing anything: the site's page template has
    # changed, and nothing is to be learnt by walking on.
    class DsalFetch
      class Error < Nabu::Error; end

      BASE = "https://dsal.uchicago.edu/"
      PAGES_DIR = "pages"

      # const: crawl politeness pause (one request a second at the fastest), not a corpus claim
      DELAY = 1.0
      # const: transient-failure tries per request, not a corpus claim
      TRIES = 4

      USER_AGENT = "nabu/#{Nabu::VERSION} (+https://nabu.ac)".freeze

      Result = Data.define(:sha, :pages, :asked, :written, :empty, :failed)

      def self.page_url(dictionary, number) = "#{BASE}cgi-bin/app/#{dictionary}_query.py?page=#{number}"

      def self.page_path(dir, number) = File.join(dir, PAGES_DIR, format("%04d.html", number))

      def self.sync!(dir:, dictionary:, last_page:, http: ZipFetch.default_http, delay: DELAY, progress: nil,
                     force: false)
        new(dir: dir, dictionary: dictionary, last_page: last_page, http: http, delay: delay,
            progress: progress, force: force).sync!
      end

      def initialize(dir:, dictionary:, last_page:, http: ZipFetch.default_http, delay: DELAY, progress: nil,
                     force: false)
        @dir = dir
        @dictionary = dictionary
        @last_page = last_page
        @http = http
        @delay = delay
        @progress = progress
        @force = force
      end

      def sync!
        counts = { asked: 0, written: 0, empty: 0 }
        failed = []
        number = 1
        loop do
          page = page(number, counts)
          raise Error, "page 1 of #{@dictionary} carries no entry — the page template changed" if
            number == 1 && page&.empty?
          break if number >= @last_page && page&.empty?

          number += 1
        rescue Error => e
          raise if number == 1

          failed << number
          @progress&.call("#{@dictionary} page #{number}: unreachable this sync (#{e.message})\n")
          break if number >= @last_page

          number += 1
        end
        Result.new(sha: tree_sha, pages: held.size, asked: counts[:asked], written: counts[:written],
                   empty: counts[:empty], failed: failed)
      end

      private

      # The Page of +number+: held and not forced → read from the tree;
      # otherwise asked, written when it changed.
      def page(number, counts)
        path = self.class.page_path(@dir, number)
        body = if File.file?(path) && !@force
                 SourceRead.utf8_file(path, label: "held page")
               else
                 fetched = get(self.class.page_url(@dictionary, number))
                 counts[:asked] += 1
                 counts[:written] += 1 if rewritten?(path, fetched)
                 fetched
               end
        DsalPages.page(body, number: number).tap { |read| counts[:empty] += 1 if read.empty? }
      end

      def get(url)
        sleep(@delay) if @delay.positive?
        @progress&.call("GET #{url}\n")
        response, = RedirectFollow.get(url, http: @http, error: Error, tries: TRIES,
                                            headers: { "User-Agent" => USER_AGENT })
        SourceRead.utf8(response.body.to_s, label: url)
      rescue Nabu::ParseError => e
        raise Error, e.message
      end

      # true when the file was (re)written; an unchanged answer leaves it.
      def rewritten?(path, body)
        return false if File.file?(path) && SourceRead.utf8_file(path, label: "held page") == body

        FileUtils.mkdir_p(File.dirname(path))
        File.binwrite("#{path}.part", body)
        File.rename("#{path}.part", path)
        true
      end

      def held = Dir.glob(File.join(@dir, PAGES_DIR, "*.html"))

      # The tree's identity: sha256 over every held page (relative path +
      # body sha), in path order.
      def tree_sha
        rows = held.map do |path|
          "#{path.delete_prefix("#{@dir}/")}\t#{Digest::SHA256.file(path).hexdigest}"
        end
        Digest::SHA256.hexdigest(rows.sort.join("\n"))
      end
    end
  end
end
