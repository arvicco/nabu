# frozen_string_literal: true

require "cgi"
require "digest"
require "fileutils"
require "json"
require "uri"

require_relative "../normalize"

module Nabu
  module Adapters
    # The shared base for a dictionary shelf read from ONE Wikisource scan
    # Index: the printed book transcribed page by page in the Page:
    # namespace (ProofreadPage), each page carrying its proofreading level.
    # A subclass declares only the facts that differ:
    #
    #   MANIFEST         the Nabu::SourceManifest
    #   API_URL          the wiki's api.php
    #   INDEX_TITLE      the Index page, namespace-prefixed ("Livre:…", "Index:…")
    #   BODY             the scan pages that carry the dictionary (a Range)
    #   STATE_FILE       the fetch pin file
    #   DICTIONARY_SLUG  the shelf slug (= manifest id)
    #   LANGUAGE         the stored language tag
    #   TITLE            the DictionaryDocument display title
    #
    # and the page reading: #split_page (a page's body → the continuation
    # fragment it opens with + its entry items) and #build_entry (one
    # item → a DictionaryEntry).
    #
    # == Fetch (two stages, api.php, paced at WikiFetch::DELAY)
    #
    # 1. generator=proofreadpagesinindex + prop=proofread|info: every page
    #    of the Index with its pageid, lastrevid and proofreading level —
    #    written to index.json (the census; continuation-merged).
    # 2. the BODY pages whose held envelope is missing or carries another
    #    revid, read by pageid in batches of WikiFetch::CONTENT_BATCH
    #    (prop=revisions, content|ids|timestamp) → pages/<n>.json
    #    {title, pageid, n, revid, timestamp, quality, wikitext}, the
    #    wikitext byte-verbatim. Pages of EVERY level are held: the
    #    proofreading floor is a parse-time rule, so moving it needs no
    #    refetch. Non-destructive: nothing is ever deleted. The pin is the
    #    sha256 of the body pages' pageid → revid map.
    #
    # == Grains
    #
    # The Index serves scan pages; the document is ONE BODY PAGE at or
    # above QUALITY_FLOOR (1, "not proofread" — the house rule for
    # Wikisource takes a page at any level that holds text) that starts at
    # least one entry. Skipped by rule and counted: pages outside BODY
    # (front matter, prefaces, colophon, errata — listed in index.json,
    # never read), body pages without text (level 0 — held, never parsed),
    # and admitted pages that start no entry (a prologue, a page wholly
    # continuing the entry before it, an empty page).
    #
    # == Text quality
    #
    # Every entry carries its page's level as "quality". An entry read
    # from a page below "proofread" (1 not proofread, 2 problematic) also
    # carries "text_nature" (TEXT_NATURES: not-proofread / problematic) —
    # the library's text-quality field, projected as an entry facet
    # (config/facet_map.yml) so the define card prints it. The text stays
    # as the page has it, reading errors and all: correction is an
    # enrichment, never a parse step.
    #
    # == Entries across a page break
    #
    # An entry open at the foot of page n continues in the fragment page
    # n+1 opens with. When n+1 is admitted the fragment is joined to the
    # entry and the entry carries the lower of the two levels (and that
    # level's text-quality mark); when n+1 is held but without text the
    # entry ends where page n ends and says so
    # ("continues_on_unread_page"). A fragment whose page n-1 is not
    # admitted has no head held and is dropped.
    class ProofreadIndexDictionary < Nabu::Adapter
      PAGES_DIRNAME = "pages"
      INDEX_FILE = "index.json"

      # const: ProofreadPage's own level scale (upstream spec)
      QUALITY_NAMES = { 0 => "without text", 1 => "not proofread", 2 => "problematic", 3 => "proofread",
                        4 => "validated" }.freeze
      QUALITY_FLOOR = 1
      # The lowest level whose text a person has proofread; an entry below
      # it is marked with its TEXT_NATURES label.
      PROOFREAD_LEVEL = 3
      TEXT_NATURES = { 1 => "not-proofread", 2 => "problematic" }.freeze

      PAGE_QUALITY = /<pagequality\s+level="(\d)"/
      NOINCLUDE = %r{<noinclude>.*?</noinclude>}m

      # One page read: the leading continuation fragment (raw wikitext or
      # nil) and the entry items (raw wikitext each).
      PageSplit = Data.define(:fragment, :items)

      class << self
        def manifest = self::MANIFEST

        # Entries, not passages — loaded through Store::DictionaryLoader.
        def content_kind = :dictionary

        def remote_probe_strategy = :http_zip

        def http_probe_targets
          [Nabu::Adapter::HttpProbeTarget.new(
            label: "api.php", zip_url: "#{self::API_URL}?action=query&meta=siteinfo&format=json",
            metadata_url: nil, state_subdir: ".", state_file: self::STATE_FILE
          )]
        end

        # Wikitext → plain text: links keep their label, templates render
        # innermost first (RENDER, else their last argument), bold/italic
        # quotes drop unless +keep_quotes+, entities decode, tags drop,
        # whitespace squishes.
        def clean(raw, keep_quotes: false)
          text = raw.gsub(%r{<ref[^>]*/>}m, "").gsub(%r{<ref[^>]*>.*?</ref>}m, "").gsub(/<!--.*?-->/m, "")
          text = text.gsub(/\[\[(?:[^\[\]|]*\|)?([^\[\]]*)\]\]/) { ::Regexp.last_match(1) }
          8.times do
            rendered = text.gsub(/\{\{([^{}]*)\}\}/) { render_template(::Regexp.last_match(1)) }
            break if rendered == text

            text = rendered
          end
          text = text.gsub(/'{2,}/, "") unless keep_quotes
          text = text.gsub("&nbsp;", " ").gsub("&shy;", "").gsub("&#32;", " ")
          CGI.unescapeHTML(text.gsub(%r{<br\s*/?>}i, " ").gsub(%r{</?[a-z][^>]*>}i, ""))
             .gsub(/[[:space:]]+/, " ").strip
        end

        def render_template(body)
          name, *args = body.split("|", -1)
          case name.to_s.strip.downcase
          when "=" then "="
          when "tiret" then args.first(2).join
          when "tiret2", "anchor", "outdent/s", "outdent/e", "nop", "rule", "nr", "rh", "séparateur" then ""
          when "outdent", "c", "centré" then args.join("|")
          else args.last.to_s
          end
        end
      end

      def initialize(delay: Nabu::WikiFetch::DELAY, http: Nabu::ZipFetch.default_http)
        super()
        @delay = delay
        @http = http
        @requests = 0
      end

      # -- fetch -------------------------------------------------------------

      # +force+ is part of the fetch interface; nothing here ever deletes.
      def fetch(workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
        listing = index_listing
        write_json!(File.join(workdir, INDEX_FILE), "index" => self.class::INDEX_TITLE, "pages" => listing)
        body = listing.select { |row| self.class::BODY.cover?(row["n"]) }
        stale = body.reject { |row| held_revid(workdir, row["n"]) == row["revid"] }
        progress&.call("#{self.class::INDEX_TITLE}: #{listing.size} page(s), #{body.size} in the body, " \
                       "#{stale.size} to read\n")
        by_id = body.to_h { |row| [row["pageid"], row] }
        stale.each_slice(Nabu::WikiFetch::CONTENT_BATCH) do |batch|
          revisions(batch.map { |row| row["pageid"] }).each do |page|
            row = by_id[page.fetch("pageid")] or next
            revision = page.dig("revisions", 0) or next

            write_envelope!(workdir, row, revision)
          end
        end
        pins = body.filter_map { |row| (revid = held_revid(workdir, row["n"])) && [row["pageid"].to_s, revid] }
        sha = Digest::SHA256.hexdigest(JSON.generate(pins.sort.to_h))
        write_json!(File.join(workdir, self.class::STATE_FILE),
                    "last_modified" => nil, "sha256" => sha, "url" => self.class::API_URL)
        Nabu::FetchReport.new(sha: sha, fetched_at: Time.now,
                              notes: "pages: #{pins.size} of #{body.size} body pages held, revid-pinned")
      end

      # -- discover ----------------------------------------------------------

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        held_pages(workdir).each do |page|
          next unless page_verdict(workdir, page) == :admitted

          yield Nabu::DocumentRef.new(source_id: manifest.id, id: "#{self.class::DICTIONARY_SLUG}:p#{page}",
                                      path: File.expand_path(envelope_path(workdir, page)),
                                      metadata: { "dictionary" => self.class::DICTIONARY_SLUG })
        end
      end

      def discovery_skips(workdir)
        counts = Hash.new(0)
        held_pages(workdir).each do |page|
          verdict = page_verdict(workdir, page)
          counts[verdict] += 1 unless verdict == :admitted
        end
        outside = index_rows(workdir).count { |row| !self.class::BODY.cover?(row["n"]) }
        notes = []
        if outside.positive?
          notes << "#{outside} page(s) outside the dictionary body (scan pages #{self.class::BODY}) — " \
                   "front or back matter, not entries; never read"
        end
        QUALITY_NAMES.each do |level, name|
          count = counts[level]
          notes << "#{count} body page(s) #{name} (level #{level}) — no text to read" if count.positive?
        end
        notes << "#{counts[:no_entry]} page(s) start no entry" if counts[:no_entry].positive?
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: outside + counts.values.sum, notes: notes)
      end

      # -- parse -------------------------------------------------------------

      def parse(document_ref)
        workdir = File.dirname(document_ref.path, 2)
        page = page_number(document_ref.path)
        document = Nabu::DictionaryDocument.new(slug: self.class::DICTIONARY_SLUG, language: self.class::LANGUAGE,
                                                title: self.class::TITLE, canonical_path: document_ref.path)
        entries_on(workdir, page).each { |entry| document << entry }
        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "#{manifest.id}: #{document_ref.id}: #{e.message}"
      end

      private

      # The entries that START on page +n+, the last one joined to the
      # next page's fragment when that page is admitted.
      def entries_on(workdir, page)
        envelope = read_envelope(envelope_path(workdir, page))
        items = split(envelope).items
        tail = {}
        if items.any? && (following = held_envelope(workdir, page + 1))
          fragment = split(following).fragment
          if fragment && admitted_level?(level(following))
            items = items[0...-1] + ["#{items.last}\n#{fragment}"]
            tail = quality_marks([level(envelope), level(following)].min)
          elsif fragment
            tail = { "continues_on_unread_page" => page + 1 }
          end
        end
        context = { "page" => page, "printed_page" => printed_page(envelope["wikitext"]) }
                  .merge(quality_marks(level(envelope))).compact
        seen = Hash.new(0)
        items.each_with_index.filter_map do |item, index|
          annotations = index == items.size - 1 ? context.merge(tail) : context
          build_entry(item, page: page, annotations: annotations, seen: seen)
        end
      end

      # The level's name, and below PROOFREAD_LEVEL its text-quality mark.
      def quality_marks(level)
        marks = { "quality" => QUALITY_NAMES.fetch(level) }
        marks["text_nature"] = TEXT_NATURES.fetch(level) if level < PROOFREAD_LEVEL
        marks
      end

      def split(envelope)
        @splits ||= {}
        @splits[[envelope["pageid"], envelope["revid"]]] ||= split_page(page_body(envelope["wikitext"]))
      end

      def page_body(wikitext) = wikitext.gsub(NOINCLUDE, "").gsub("<nowiki/>", "")

      # The printed page number the running head carries, or nil.
      def printed_page(_wikitext) = nil

      def page_verdict(workdir, page)
        return :outside unless self.class::BODY.cover?(page)

        envelope = read_envelope(envelope_path(workdir, page))
        quality = level(envelope)
        return quality unless admitted_level?(quality)

        split(envelope).items.empty? ? :no_entry : :admitted
      end

      def admitted_level?(quality) = quality >= QUALITY_FLOOR

      # The revision's own level (its <pagequality> header), else the
      # listing's.
      def level(envelope)
        envelope["wikitext"].to_s[PAGE_QUALITY, 1]&.to_i || envelope.fetch("quality").to_i
      end

      def held_pages(workdir)
        Dir.glob(File.join(workdir, PAGES_DIRNAME, "*.json"))
           .map { |path| page_number(path) }
           .select { |page| self.class::BODY.cover?(page) }.sort
      end

      def page_number(path) = File.basename(path, ".json").to_i

      def envelope_path(workdir, page) = File.join(workdir, PAGES_DIRNAME, "#{page}.json")

      def held_envelope(workdir, page)
        path = envelope_path(workdir, page)
        File.file?(path) ? read_envelope(path) : nil
      end

      def held_revid(workdir, page) = held_envelope(workdir, page)&.fetch("revid", nil)

      def index_rows(workdir)
        path = File.join(workdir, INDEX_FILE)
        return [] unless File.file?(path)

        JSON.parse(SourceRead.utf8_file(path, label: self.class::DICTIONARY_SLUG)).fetch("pages")
      rescue JSON::ParserError => e
        raise ParseError, "#{path}: unreadable index listing: #{e.message}"
      end

      def read_envelope(path)
        @envelopes ||= {}
        @envelopes[path] ||= begin
          envelope = JSON.parse(SourceRead.utf8_file(path, label: self.class::DICTIONARY_SLUG))
          raise ParseError, "#{path}: page envelope has no wikitext" unless envelope["wikitext"].is_a?(String)

          envelope
        end
      rescue JSON::ParserError => e
        raise ParseError, "#{path}: unreadable page envelope: #{e.message}"
      end

      # -- fetch internals ---------------------------------------------------

      def index_listing
        rows = {}
        continue = {}
        loop do
          payload = get_json("action" => "query", "format" => "json", "formatversion" => "2",
                             "generator" => "proofreadpagesinindex", "gprppiititle" => self.class::INDEX_TITLE,
                             "prop" => "proofread|info", **continue)
          Array(payload.dig("query", "pages")).each do |page|
            number = page.fetch("title")[%r{/(\d+)\z}, 1] or next

            rows[number.to_i] = { "n" => number.to_i, "title" => page.fetch("title"), "pageid" => page.fetch("pageid"),
                                  "revid" => page["lastrevid"], "quality" => page.dig("proofread", "quality") }
          end
          continue = payload["continue"] or break
        end
        raise Nabu::FetchError, "#{self.class::INDEX_TITLE}: the index lists no pages" if rows.empty?

        rows.sort.map(&:last)
      end

      def revisions(pageids)
        pages = {}
        continue = {}
        loop do
          payload = get_json("action" => "query", "format" => "json", "formatversion" => "2",
                             "prop" => "revisions", "rvprop" => "content|ids|timestamp", "rvslots" => "main",
                             "pageids" => pageids.join("|"), **continue)
          Array(payload.dig("query", "pages")).each do |page|
            merged = (pages[page.fetch("pageid")] ||= page)
            merged["revisions"] ||= page["revisions"] if page["revisions"]
          end
          continue = payload["continue"] or break
        end
        pages.values
      end

      def write_envelope!(workdir, row, revision)
        write_json!(envelope_path(workdir, row["n"]),
                    "title" => row["title"], "pageid" => row["pageid"], "n" => row["n"],
                    "revid" => revision["revid"], "timestamp" => revision["timestamp"],
                    "quality" => row["quality"], "wikitext" => revision.dig("slots", "main", "content").to_s)
        @envelopes&.delete(envelope_path(workdir, row["n"]))
      end

      def write_json!(path, payload)
        FileUtils.mkdir_p(File.dirname(path))
        File.binwrite("#{path}.tmp", "#{JSON.pretty_generate(payload)}\n")
        File.rename("#{path}.tmp", path)
      end

      def get_json(params)
        sleep(@delay) if @delay.positive? && @requests.positive?
        @requests += 1
        url = "#{self.class::API_URL}?#{URI.encode_www_form(params)}"
        response, = Nabu::RedirectFollow.get(url, http: @http, error: Nabu::FetchError,
                                                  headers: { "User-Agent" => Nabu::WikiFetch::USER_AGENT })
        payload = JSON.parse(response.body.to_s)
        raise Nabu::FetchError, "api.php error: #{payload['error']}" if payload.key?("error")

        payload
      rescue JSON::ParserError => e
        raise Nabu::FetchError, "api.php returned unparseable JSON: #{e.message}"
      end
    end
  end
end
