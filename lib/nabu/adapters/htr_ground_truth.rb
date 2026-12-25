# frozen_string_literal: true

require "digest"

require_relative "page_xml_parser"
require_relative "alto_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # The shared base of the hand-keyed manuscript-transcription sets the
    # HTR-United registry catalogues (the ground truth built to train
    # handwriting recognition): one thin subclass per set, each owning its
    # record facts, its fetch and its manuscript table; this base owns what
    # they share — the manuscript as the document, the written line as the
    # passage, both page formats (PAGE XML through PageXmlParser, ALTO v4
    # through AltoParser), the per-manuscript axes and the census rules.
    #
    # == Identity
    #
    # urn:nabu:<slug>:<manuscript key> — one document per manuscript (or
    # charter, where the set's unit is a charter). Its pages come in the
    # subclass's order; each page's lines are passages cited
    #   <page>.l<n>           ALTO: n = the line's ordinal among ALL the
    #                         page's TextLines (document order);
    #   <page>.r<r>.l<n>      PAGE: r and n 1-based in upstream's reading
    #                         order (the page-xml family);
    # <page> is the subclass's page label folded to [a-z0-9-] (Base.page_key).
    # An empty line mints nothing but keeps its number, so a citation never
    # shifts when a line is transcribed later. Every zone is kept — main
    # text, margins, running titles, folio numbers — with its layout class
    # riding "block_type" (SegmOnto MainZone, MarginTextZone … or the
    # Transkribus region type), so a reader can filter the main text.
    #
    # == Subclass contract
    #
    #   MANIFEST     the SourceManifest (its id is the slug)
    #   FORMAT       :alto or :page
    #   MANUSCRIPTS  [Manuscript …]
    #   #census(workdir) → Census: pages {key => [PageFile …] in order},
    #                by_rule [notes], strays [notes]
    #   #fetch
    # and may override #page_language (a per-page language upstream states),
    # #manuscripts(workdir) (a table read from the fetched tree instead of
    # the MANUSCRIPTS constant — a set of a thousand charters) and
    # #line_facts(manuscript, page, line) (a PAGE line's own language and
    # extra annotations, where upstream states them line by line).
    #
    # == Zenodo deposits: the transcriptions out of a zip, by Range
    #
    # A set deposited on Zenodo ships its pages inside one or more zips
    # whose bulk is the page images. #range_fetch! reads each zip the
    # Nabu::ZipRangeFetch way — its directory, then only the members the
    # spec's select keeps — so no image byte is ever requested; each zip
    # lands in its own subdirectory (or the workdir), its directory sha256
    # pinned when the subclass states it (a changed deposit is a loud
    # failure). Zenodo refuses a request with no agent name as "unusual
    # traffic", so every read carries the house agent string.
    class HtrGroundTruth < Nabu::Adapter
      # One zip of a deposit: its files-API URL, the workdir subdirectory
      # it lands in (nil = the workdir), the member filter (the path inside
      # the zip, the single top directory removed) and the pinned sha256
      # of its central directory (nil = unpinned); coalesce: read each run
      # of adjacent kept members with one Range request (ZipRangeFetch);
      # pace_seconds: the least time between two of its requests.
      ZipSpec = Data.define(:url, :subdir, :select, :directory_sha256, :coalesce, :pace_seconds) do
        def initialize(url:, select:, subdir: nil, directory_sha256: nil, coalesce: false, pace_seconds: 0)
          super
        end
      end

      # The connection for Zenodo's files API: ZipRangeFetch's timeouts and
      # certificate store, with the house agent string.
      # Seconds between two requests to Zenodo, which answers bursts from one
      # address as "unusual traffic" (403 with a challenge).
      ZENODO_PACE_SECONDS = 10

      def self.zenodo_http
        @zenodo_http ||= Faraday.new(
          ssl: { verify: true, cert_store: Nabu::ZipFetch.extra_cert_store },
          request: { open_timeout: Nabu::ZipRangeFetch::OPEN_TIMEOUT, read_timeout: Nabu::ZipRangeFetch::READ_TIMEOUT,
                     write_timeout: Nabu::ZipRangeFetch::READ_TIMEOUT },
          headers: { "User-Agent" => Nabu::WikiFetch::USER_AGENT }
        )
      end

      def initialize(range_fetch: ->(**kwargs) { Nabu::ZipRangeFetch.new(**kwargs) })
        super()
        @range_fetch = range_fetch
      end

      # key: the urn segment; shelfmark/repository/holding_place: the
      # present holding (metadata, never a place claim); orig_place: an
      # origin upstream or the holding catalogue states; title: the display
      # title; works: what the manuscript carries; date: {not_before,
      # not_after, raw} — the copying date; language: the lect code; extra:
      # any other set-specific facts (riding metadata verbatim).
      Manuscript = Data.define(:key, :shelfmark, :repository, :holding_place, :orig_place, :title, :works,
                               :date, :language, :extra) do
        def initialize(key:, shelfmark:, title:, date:, language:, repository: nil, holding_place: nil,
                       orig_place: nil, works: [], extra: {})
          super
        end
      end

      PageFile = Data.define(:label, :path)
      Census = Data.define(:pages, :by_rule, :strays)

      # A copying date as upstream or the catalogue words it, with its year bounds.
      def self.dated(not_before, not_after, raw)
        { "not_before" => not_before, "not_after" => not_after, "raw" => raw }.freeze
      end

      # A page label as a citation segment: lowercase, every run outside
      # [a-z0-9] one hyphen ("f.157r" → "f-157r", "btv1b84473026_f10" →
      # "btv1b84473026-f10").
      def self.page_key(label)
        label.downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-|-\z/, "")
      end

      # Natural order of page labels: digit runs compare as numbers.
      def self.natural_key(label)
        label.scan(/\d+|\D+/).map { |part| part.match?(/\A\d/) ? [0, part.to_i, part] : [1, 0, part] }
      end

      def self.urn_prefix = "urn:nabu:#{manifest.id}:"

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        pages = census(workdir).pages
        manuscripts(workdir).select { |m| pages[m.key]&.any? }.map do |manuscript|
          Nabu::DocumentRef.new(source_id: manifest.id, id: "#{self.class.urn_prefix}#{manuscript.key}",
                                path: File.expand_path(workdir), metadata: { "manuscript" => manuscript.key })
        end.sort_by(&:id).each(&block)
      end

      def discovery_skips(workdir)
        result = census(workdir)
        DiscoverySkips.new(skipped_by_rule: result.by_rule.size, unrecognized: result.strays.size,
                           notes: result.by_rule + result.strays)
      end

      def parse(document_ref)
        key = document_ref.metadata.fetch("manuscript")
        manuscript = manuscripts(document_ref.path).find { |m| m.key == key } or
          raise Nabu::ParseError, "#{document_ref.id}: no manuscript #{key.inspect} in the table"
        pages = census(document_ref.path).pages.fetch(key)
        document = Nabu::Document.new(urn: document_ref.id, language: manuscript.language,
                                      canonical_path: document_ref.path, title: manuscript.title,
                                      metadata: metadata_for(manuscript, pages))
        seen = {}
        pages.each { |page| append_page(document, manuscript, page, seen) }
        raise Nabu::ParseError, "#{document_ref.id}: no transcribed lines" if document.empty?

        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "#{document_ref.id}: #{e.message}"
      end

      # The per-page language: the manuscript's unless a subclass reads one
      # upstream states on the page.
      def page_language(manuscript, _page) = manuscript.language

      # The manuscript table: the subclass's constant unless it reads one
      # from the fetched tree.
      def manuscripts(_workdir) = self.class::MANUSCRIPTS

      # A PAGE line's own facts: [language or nil (the page's), extra
      # annotations]. None unless a subclass reads them upstream.
      def line_facts(_manuscript, _page, _line) = [nil, {}]

      # What the set's text is (riding metadata "transcription").
      def transcription = self.class::TRANSCRIPTION

      private

      # Every zip of +zips+ read by Range (class note): all directories and
      # members first, the mass-deletion breaker over everything the reads
      # would remove, then the writes. The fetch sha is the sha256 of the
      # directory shas in spec order.
      def range_fetch!(workdir, zips:, progress: nil, force: false)
        fetches = zips.map do |zip|
          dir = zip.subdir ? File.join(workdir, zip.subdir) : workdir
          fetch = @range_fetch.call(url: zip.url, dir: dir, attic_dir: File.join(dir, ATTIC_DIRNAME),
                                    select: zip.select, http: self.class.zenodo_http, progress: progress,
                                    coalesce: zip.coalesce, pace_seconds: zip.pace_seconds)
          fetch.prepare!
          verify_directory!(zip, fetch.result.sha)
          fetch
        end
        guard_mass_deletion!(workdir, fetches.reject(&:not_modified?).flat_map(&:doomed_paths), force: force)
        fetches.each(&:complete!)
        results = fetches.map(&:result)
        Nabu::FetchReport.new(
          sha: Digest::SHA256.hexdigest(results.map(&:sha).join("\n")), fetched_at: Time.now,
          notes: [range_note(results), attic_notes(results.flat_map(&:atticked))].compact.join("; ")
        )
      rescue Nabu::ZipRangeFetch::Error => e
        raise Nabu::FetchError, "#{manifest.id} fetch failed into #{workdir}: #{e.message}"
      end

      def verify_directory!(zip, sha)
        return if zip.directory_sha256.nil? || zip.directory_sha256 == sha

        raise Nabu::FetchError, "#{manifest.id}: #{zip.url}: the zip's directory sha256 is #{sha}, pinned " \
                                "#{zip.directory_sha256} — the deposit changed; re-read it before fetching"
      end

      def range_note(results)
        return "not modified (directory pins, every kept member on disk)" if results.all?(&:not_modified)

        "#{results.sum(&:kept)} members kept by Range, #{results.sum(&:skipped)} never read"
      end

      def census(workdir)
        @censuses ||= {}
        @censuses[File.expand_path(workdir)] ||= build_census(File.expand_path(workdir))
      end

      def build_census(_workdir)
        raise NotImplementedError, "#{self.class} must build its census"
      end

      def metadata_for(manuscript, pages)
        {
          "manuscript" => manuscript.key, "shelfmark" => manuscript.shelfmark,
          "repository" => manuscript.repository, "holding_place" => manuscript.holding_place,
          "orig_place" => manuscript.orig_place,
          "works" => manuscript.works.empty? ? nil : manuscript.works.join("; "),
          "date" => manuscript.date&.dup, "pages" => pages.size, "transcription" => transcription
        }.merge(manuscript.extra).merge(record_metadata).compact
      end

      # Record-level facts every document carries (DOI, record id …).
      def record_metadata = {}

      def append_page(document, manuscript, page, seen)
        key = self.class.page_key(page.label)
        if seen[key]
          raise Nabu::ParseError, "#{document.urn}: pages #{seen[key]} and #{page.label} fold to one citation #{key}"
        end

        seen[key] = page.label
        xml = SourceRead.utf8_file(page.path, label: manifest.id)
        case self.class::FORMAT
        when :alto then append_alto(document, manuscript, page, key, AltoParser.parse(xml, label: page.path))
        when :page then append_page_xml(document, manuscript, page, key,
                                        PageXmlParser.new.parse_xml(xml, label: page.path))
        end
      end

      def append_alto(document, manuscript, page, key, parsed)
        language = page_language(manuscript, parsed)
        parsed.lines.each do |line|
          next if line.text.strip.empty?

          append(document, "#{key}.l#{line.ordinal}", line.text, language,
                 "page" => page.label, "line_id" => line.id, "block_id" => line.block_id,
                 "block_type" => line.block_type, "line_type" => line.line_type)
        end
      end

      def append_page_xml(document, manuscript, page, key, parsed)
        language = page_language(manuscript, parsed)
        parsed.regions.each_with_index do |region, region_ordinal|
          region.lines.each_with_index do |line, line_ordinal|
            next if line.text.strip.empty?

            line_language, extra = line_facts(manuscript, page, line)
            append(document, "#{key}.r#{region_ordinal + 1}.l#{line_ordinal + 1}", line.text,
                   line_language || language,
                   { "page" => page.label, "line_id" => line.id, "block_id" => region.id,
                     "block_type" => region.type }.merge(extra))
          end
        end
      end

      # A line that folds to nothing in the search form (a lone abbreviation
      # mark, an interlinear ̾ keyed on its own line) keeps its raw text as
      # its search form: text_normalized is never empty (the hsms rule).
      def append(document, citation, text, language, annotations)
        nfc = Normalize.nfc(text)
        folded = Normalize.search_form(nfc, language: language)
        document << Nabu::Passage.new(urn: "#{document.urn}:#{citation}", language: language,
                                      text: nfc, sequence: document.size,
                                      text_normalized: folded.empty? ? nfc : nil,
                                      annotations: annotations.compact)
      end
    end
  end
end
