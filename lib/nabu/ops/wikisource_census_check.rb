# frozen_string_literal: true

require "json"

module Nabu
  module Ops
    # The held Wikisource sources against their own census, read-only
    # (`rake census:wikisource`). The family's batched revisions reads once
    # ignored the API's continuation: a batch whose content passed the
    # API's result-size cap came back with its later pages revision-less,
    # and those pages were skipped without a word. This check says, per
    # source, whether any page can be missing.
    #
    # Where the source keeps its census in canonical/ it is compared entry
    # by entry with the page files on disk:
    #   cone.json    (the indexed readers) — every censused pageid has
    #                pages/<pageid>.json;
    #   index.json   (the proofread dictionaries) — every listed page
    #                number has pages/<n>.json;
    #   members.json (the Newar reader) — every ns-0 member has
    #                poems/<pageid>.json, every Index member
    #                indexes/<pageid>.json.
    # Where it keeps none, the held pages bound the risk: a page drops
    # only from a batch whose earlier pages already filled the cap less
    # one page's room (API_RESULT_CAP − MAX_PAGE_BYTES). If no run of
    # BATCH consecutive held pages (by title and by page id, the two
    # orders the readers batch in) reaches SAFE_BATCH_BYTES of wikitext,
    # no batch can have been cut, and the source is :bounded; otherwise
    # it is :at_risk and wants a census read.
    class WikisourceCensusCheck
      # const: MediaWiki's $wgAPIMaxResultSize default (8 MiB), the cap
      # Wikimedia's wikis run with
      API_RESULT_CAP = 8 * 1024 * 1024
      # const: Wikimedia's $wgMaxArticleSize (2 MiB), the largest page
      MAX_PAGE_BYTES = 2 * 1024 * 1024
      SAFE_BATCH_BYTES = API_RESULT_CAP - MAX_PAGE_BYTES
      # const: titles per revisions-content request (the API's anonymous cap)
      BATCH = 50

      # One source's answer. +verdict+: :whole (census matched), :short
      # (census entries without a page — +missing+ names them), :bounded,
      # :at_risk, :not_held.
      Row = Data.define(:slug, :verdict, :held, :census, :census_count, :missing, :largest_batch_bytes)

      # +bodies+: slug → the scan-page Range a proofread dictionary reads
      # (its adapter's BODY); index.json entries outside it are never
      # fetched, by rule.
      def initialize(canonical_dir:, slugs:, bodies: {})
        @canonical_dir = canonical_dir
        @slugs = slugs
        @bodies = bodies
      end

      def rows = @slugs.map { |slug| row(slug) }

      private

      def row(slug)
        dir = File.join(@canonical_dir, slug)
        envelopes = envelope_paths(dir)
        return Row.new(slug, :not_held, 0, nil, 0, [], 0) if envelopes.empty?

        census = census_for(dir, @bodies[slug])
        return census_row(slug, envelopes.size, census) if census

        pages = envelopes.map { |path| JSON.parse(File.read(path)) }.grep(Hash)
        largest = largest_batch(pages.select { |page| page.key?("wikitext") })
        Row.new(slug, largest < SAFE_BATCH_BYTES ? :bounded : :at_risk, envelopes.size, nil, 0, [], largest)
      end

      def envelope_paths(dir)
        Dir.glob(File.join(dir, "**", "*.json")).reject do |path|
          path.include?("/.attic/") || %w[cone.json index.json members.json].include?(File.basename(path)) ||
            File.basename(path).start_with?(".")
        end
      end

      # [file name, { expected relative path → title }] or nil.
      def census_for(dir, body)
        if File.file?(cone = File.join(dir, "cone.json"))
          pages = JSON.parse(File.read(cone)).fetch("pages", {})
          ["cone.json", pages.to_h { |pageid, title| ["pages/#{pageid}.json", title] }]
        elsif File.file?(index = File.join(dir, "index.json"))
          pages = JSON.parse(File.read(index)).fetch("pages", [])
          pages = pages.select { |page| body.cover?(page.fetch("n")) } if body
          ["index.json", pages.to_h { |page| ["pages/#{page.fetch('n')}.json", page.fetch("title")] }]
        elsif File.file?(members = File.join(dir, "members.json"))
          ["members.json", member_census(JSON.parse(File.read(members)).fetch("members", []))]
        end
      end

      def member_census(members)
        members.each_with_object({}) do |member, census|
          folder = { 0 => "poems", 106 => "indexes" }[member["ns"]] or next
          census["#{folder}/#{member.fetch('pageid')}.json"] = member.fetch("title")
        end
      end

      def census_row(slug, held, (name, census))
        dir = File.join(@canonical_dir, slug)
        missing = census.reject { |rel, _| File.file?(File.join(dir, rel)) }.values.sort
        Row.new(slug, missing.empty? ? :whole : :short, held, name, census.size, missing, 0)
      end

      # The most wikitext any BATCH consecutive held pages carry, in title
      # order and in page-id order.
      def largest_batch(envelopes)
        sizes = lambda do |sorted|
          bytes = sorted.map { |envelope| envelope["wikitext"].to_s.bytesize }
          bytes.each_cons([BATCH, bytes.size].min).map(&:sum).max.to_i
        end
        [sizes.call(envelopes.sort_by { |envelope| envelope["title"].to_s }),
         sizes.call(envelopes.sort_by { |envelope| envelope["pageid"].to_i })].max
      end
    end
  end
end
