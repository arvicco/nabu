# frozen_string_literal: true

require "digest"
require "erb"
require "fileutils"
require "nokogiri"

require_relative "../redirect_follow"
require_relative "../fetch/zip_fetch"
require_relative "../version"
require_relative "source_read"
require_relative "middle_turkic_pages"

module Nabu
  module Adapters
    # The paced crawl of the Uppsala database of Middle Turkic
    # (https://middleturkic.lingfil.uu.se/), in the site's own reading
    # order:
    #
    # 1. the two set lists, /manuscripts/khwarezmian-turkic and
    #    /manuscripts/middle-karaim → lists/<set>.html; each row's
    #    data-href names a manuscript page;
    # 2. each manuscript page, /manuscripts/<set>/<shelfmark> →
    #    pages/<set>/<shelfmark>.html (the Description tab, and the book
    #    selector with each book's chapter count);
    # 3. each chapter's transcription fragment, the URL the site's own
    #    manuscripts.js builds: /mstranscript?msNav=<set name>&msName=
    #    <shelfmark>&msBook=<book>&msChapter=<n> (no msChapter for a book
    #    with no chapters) → transcripts/<set>/<shelfmark>/<bbb>.<ccc>.html
    #    (chapter 000 for an unchaptered book).
    #
    # == Politeness and resumption
    #
    # Serial, DELAY seconds before every request, the library's
    # User-Agent, transient failures retried. Lists and manuscript pages are
    # asked every sync. A fragment held and confirmed within REFRESH_DAYS is
    # not asked again, so an interrupted crawl resumes where it stopped and
    # a routine re-sync refreshes the edition a month at a time; an
    # unchanged answer only touches the file. A page's daily-changing
    # "Accessed <date>" citation line never counts as a change.
    #
    # == Never deletes
    #
    # A manuscript or chapter that leaves the site keeps its held files.
    # A crawl whose lists name no manuscript aborts (Error) before writing.
    class MiddleTurkicFetch
      class Error < Nabu::Error; end

      BASE = "https://middleturkic.lingfil.uu.se/"
      SETS = %w[khwarezmian-turkic middle-karaim].freeze
      LISTS_DIR = "lists"
      PAGES_DIR = "pages"
      TRANSCRIPTS_DIR = "transcripts"

      # const: crawl politeness pause (one request a second at the fastest), not a corpus claim
      DELAY = 1.0
      # const: transient-failure tries per request, not a corpus claim
      TRIES = 4
      # const: a held fragment younger than this is not asked again, not a corpus claim
      REFRESH_DAYS = 30

      USER_AGENT = "nabu/#{Nabu::VERSION} (+https://nabu.ac)".freeze
      ACCESSED = /Accessed\s+\d{1,2}\s+\w+\s+\d{4}\./

      Result = Data.define(:sha, :manuscripts, :fragments, :written, :unavailable, :failed)

      def self.list_url(set) = "#{BASE}manuscripts/#{set}"

      def self.page_url(set, shelfmark) = "#{BASE}manuscripts/#{set}/#{shelfmark}"

      def self.fragment_url(msnav, shelfmark, book, chapter)
        url = "#{BASE}mstranscript?msNav=#{ERB::Util.url_encode(msnav)}&msName=#{ERB::Util.url_encode(shelfmark)}" \
              "&msBook=#{book}"
        chapter.zero? ? url : "#{url}&msChapter=#{chapter}"
      end

      def self.fragment_path(dir, set, shelfmark, book, chapter)
        File.join(dir, TRANSCRIPTS_DIR, set, shelfmark, format("%<b>03d.%<c>03d.html", b: book.to_i, c: chapter))
      end

      def self.sync!(dir:, http: ZipFetch.default_http, delay: DELAY, progress: nil, now: Time.now)
        new(dir: dir, http: http, delay: delay, progress: progress, now: now).sync!
      end

      def initialize(dir:, http: ZipFetch.default_http, delay: DELAY, progress: nil, now: Time.now)
        @dir = dir
        @http = http
        @delay = delay
        @progress = progress
        @now = now
      end

      def sync!
        manuscripts = SETS.flat_map { |set| list(set) }
        raise Error, "the set lists name no manuscript" if manuscripts.empty?

        counts = { fragments: 0, written: 0, unavailable: 0 }
        failed = []
        manuscripts.each do |set, shelfmark|
          crawl_manuscript(set, shelfmark, counts, failed)
        rescue Error => e
          failed << shelfmark
          @progress&.call("#{shelfmark}: unreachable this sync (#{e.message})\n")
        end
        Result.new(sha: tree_sha, manuscripts: manuscripts.size, fragments: counts[:fragments],
                   written: counts[:written], unavailable: counts[:unavailable], failed: failed)
      end

      private

      # [[set, shelfmark], …] from one set list, in upstream's row order.
      def list(set)
        body = get(self.class.list_url(set))
        shelfmarks = Nokogiri::HTML(body, nil, "UTF-8").css("[data-href]").filter_map do |node|
          node["data-href"][%r{\A/manuscripts/#{Regexp.escape(set)}/([^/?#]+)\z}, 1]
        end.uniq
        rewritten?(File.join(@dir, LISTS_DIR, "#{set}.html"), body) unless shelfmarks.empty?
        shelfmarks.map { |shelfmark| [set, shelfmark] }
      end

      def crawl_manuscript(set, shelfmark, counts, failed)
        body = get(self.class.page_url(set, shelfmark))
        description = MiddleTurkicPages.description(body)
        raise Error, "#{shelfmark}: the page carries no transcription selector" if description.msnav.to_s.empty?

        rewritten?(File.join(@dir, PAGES_DIR, set, "#{shelfmark}.html"), body)
        description.books.each do |book, chapters|
          (chapters.zero? ? [0] : (1..chapters)).each do |chapter|
            fetch_fragment(set, shelfmark, description.msnav, book, chapter, counts)
          rescue Error => e
            failed << "#{shelfmark}/#{book}.#{chapter}"
            @progress&.call("#{shelfmark} #{book}.#{chapter}: unreachable this sync (#{e.message})\n")
          end
        end
      end

      def fetch_fragment(set, shelfmark, msnav, book, chapter, counts)
        path = self.class.fragment_path(@dir, set, shelfmark, book, chapter)
        return if fresh?(path)

        body = get(self.class.fragment_url(msnav, shelfmark, book, chapter))
        counts[:fragments] += 1
        counts[:unavailable] += 1 if MiddleTurkicPages.unavailable?(body)
        counts[:written] += 1 if rewritten?(path, body)
      end

      def fresh?(path) = File.file?(path) && (@now - File.mtime(path)) < REFRESH_DAYS * 86_400

      def get(url)
        sleep(@delay) if @delay.positive?
        @progress&.call("GET #{url}\n")
        response, = RedirectFollow.get(url, http: @http, error: Error, tries: TRIES,
                                            headers: { "User-Agent" => USER_AGENT })
        SourceRead.utf8(response.body.to_s, label: url)
      rescue Nabu::ParseError => e
        raise Error, e.message
      end

      # true when the file was (re)written; an unchanged answer (the
      # "Accessed <date>" line aside) only refreshes the file's mtime.
      def rewritten?(path, body)
        if File.file?(path)
          held = SourceRead.utf8_file(path, label: "held page")
          if held.gsub(ACCESSED, "") == body.gsub(ACCESSED, "")
            FileUtils.touch(path, mtime: @now)
            return false
          end
        end
        FileUtils.mkdir_p(File.dirname(path))
        File.binwrite("#{path}.part", body)
        File.rename("#{path}.part", path)
        FileUtils.touch(path, mtime: @now)
        true
      end

      # The tree's identity: sha256 over every held page and fragment
      # (relative path + body sha, the pages' "Accessed" line masked), in
      # path order.
      def tree_sha
        files = Dir.glob(File.join(@dir, "{#{LISTS_DIR},#{PAGES_DIR},#{TRANSCRIPTS_DIR}}", "**", "*.html"))
        rows = files.map do |path|
          body = SourceRead.utf8_file(path, label: "held page").gsub(ACCESSED, "")
          "#{path.delete_prefix("#{@dir}/")}\t#{Digest::SHA256.hexdigest(body)}"
        end
        Digest::SHA256.hexdigest(rows.sort.join("\n"))
      end
    end
  end
end
