# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "nokogiri"

require_relative "../fetch/zip_fetch"
require_relative "../redirect_follow"
require_relative "../normalize"
require_relative "../paced_crawl"
require_relative "source_read"
require_relative "openampd_iedc_references"

module Nabu
  module Adapters
    # OpenAMPD — the Open Archive of Middle Persian Documents (UC Berkeley,
    # Adam Benkato et al.): the Pahlavi documents of the 3rd–8th centuries —
    # the Berkeley and Berlin archives, the Tabarestān letters, P.55, the
    # Qal‘eh Iraj ostraca … — each in TEI with three line-aligned layers:
    # the transliteration, the transcription and a translation (German,
    # English or French, after the edition used). Parser family
    # openampd-tei.
    #
    # == Upstream (read 2026-12-21)
    #
    # https://mp.melc.berkeley.edu/exist/apps/OpenAMPD/ (TEI Publisher on
    # eXist). The landing page states "152 Documents"; the DTS API's
    # collection (api/dts/collections?id=documents) answers totalItems 152,
    # ten members a page (page=1…16, no next link — the page count is
    # ceil(totalItems / members on page 1)), each member naming its TEI at
    # api/dts/document?id=/db/apps/openampd-data/data/docs/<file>.xml
    # (application/xml, 7–13 KB). No bulk download and no repository.
    #
    # == Grains + reconciliation
    #
    # Delivery grains: the collection listing (a census, held under map/,
    # never a document), the document TEI (TAKEN: one document each), and
    # the per-passage DTS navigation (another serialization of the same
    # TEI — not taken). Document = one TEI (urn:nabu:openampd:<MP id>, the
    # file's OpenAMPD number); passage = one line of the transcription
    # (urn tail <page>.<line>), the transliteration's line and the
    # translation's line riding as layers; a document without a
    # transcription takes its transliteration's lines as text. The listing's
    # 152 members = upstream's own count; the crawl reconciles held +
    # ledgered against them (PacedCrawl's census triple). Reconciled at the
    # first sync (2026-12-21): 152 = 151 held + 1 ledgered empty
    # (MP0504, no <lb> at all); 151 held = 149 documents + 2 TEIs with no
    # text line, skipped by rule at discover and counted in
    # discovery_skips (MP0424: three layers of one empty <lb/>; MP3258:
    # "Weber did not prepare an edition of the text.", its layers
    # commented out).
    #
    # == Licence (read 2026-12-21)
    #
    # The site footer on every page, verbatim: "OpenAMPD © 2023–2024 CC
    # BY-NC-SA 4.0" (linking creativecommons.org/licenses/by-nc-sa/4.0/);
    # each TEI's publicationStmt: "This document is published and
    # distributed online by OpenAMPD at UC Berkeley." → class nc. robots.txt
    # answers 404 (no rules).
    #
    # == fetch: the paced-crawl rail (architecture §19)
    #
    # One sync walks the collection pages (16 GETs, DELAY apart; a listing
    # whose ids fall short of totalItems is refused as truncated), writes
    # map/collection.json, then runs the "documents" lane: one paced GET per
    # held-listing id not yet on disk, docs/<file>.xml. The whole cone
    # (152) fits one slice: 16 + 152 = 168 requests at 2 s ≈ 6 minutes.
    class Openampd < Nabu::Adapter
      SLUG = "openampd"
      BASE_URL = "https://mp.melc.berkeley.edu/exist/apps/OpenAMPD"
      COLLECTION_URL = "#{BASE_URL}/api/dts/collections?id=documents&page=%d".freeze
      DOCUMENT_URL = "#{BASE_URL}/api/dts/document?id=/db/apps/openampd-data/data/docs/%s.xml".freeze
      MAP_DIRNAME = "map"
      LISTING_FILE = "collection.json"
      DOCS_DIRNAME = "docs"
      LEDGER_FILE = ".openampd-crawl.json"
      URN_PREFIX = "urn:nabu:openampd:"
      LANGUAGE = "pal"
      TEI_NS = "http://www.tei-c.org/ns/1.0"
      XML_NS = "http://www.w3.org/XML/1998/namespace"
      # A member @id: "documents/MP0415_Berlin15.xml" → "MP0415_Berlin15".
      MEMBER_ID = %r{\Adocuments/([A-Za-z0-9_.-]+)\.xml\z}
      # const: crawl politeness pause, not a corpus claim.
      DELAY = 2.0
      # The whole cone (152 documents) in one slice.
      SLICE = 200
      TIMEOUT_ATTEMPTS = 3
      TIMEOUT_BACKOFF = 5.0
      OUTAGE_RUN = 3
      STUCK = "timeout-stuck"
      # A guard against a runaway listing walk (152 documents = 16 pages).
      MAX_PAGES = 100
      # The documents lane's declared schedule: one slice per phase takes
      # the whole cone; a chained run stops after three zero-yield slices.
      DOCUMENT_CRAWL = Nabu::PacedCrawl::Spec.new(
        name: "documents", ledger_file: LEDGER_FILE,
        classes: { denied: "denied", empty: "empty", timeout: STUCK },
        delay: DELAY, slice: SLICE, timeout_attempts: TIMEOUT_ATTEMPTS, timeout_backoff: TIMEOUT_BACKOFF,
        outage_statuses: [:timeout], outage_run: OUTAGE_RUN,
        schedule: Nabu::PacedCrawl::Schedule.new(cadence: :per_phase, slices_per_phase: 1, stop_after_zero_slices: 3)
      )
      LEDGER_CLASSES = DOCUMENT_CRAWL.class_names.freeze
      DENIED_STATUSES = [403, 404].freeze
      TIMEOUT_PATTERN = /transport error for .*(timeout|timed out|execution expired)/i
      # The year of a Julian date: "0699-08-05" → 699; "0000" is no date.
      JULIAN_YEAR = /\A(\d{4})/
      NO_SHELFMARK = "None known"
      STUB_NOTE = "an empty stub upstream, skipped by rule"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "OpenAMPD — Open Archive of Middle Persian Documents (UC Berkeley)",
        license: "CC BY-NC-SA 4.0 (class nc). Site footer, verbatim (mp.melc.berkeley.edu, read " \
                 "2026-12-21): \"OpenAMPD © 2023–2024 CC BY-NC-SA 4.0\"; each document's " \
                 "publicationStmt: \"This document is published and distributed online by OpenAMPD at " \
                 "UC Berkeley.\"",
        license_class: "nc",
        upstream_url: "#{BASE_URL}/",
        parser_family: "openampd-tei",
        credit: "OpenAMPD — Open Archive of Middle Persian Documents, UC Berkeley (Adam Benkato et al.); " \
                "each document names the edition it follows"
      )

      def self.manifest = MANIFEST

      # After each load, every edited document whose siglum names a record
      # of the held Invisible East catalogue (iedc) gains a reference edge
      # to it (OpenampdIedcReferences).
      def self.reference_edges? = true

      def self.reference_producer(catalog:, journal:)
        OpenampdIedcReferences.new(catalog: catalog, journal: journal)
      end

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "OpenAMPD collection", zip_url: format(COLLECTION_URL, 1), metadata_url: nil,
          state_subdir: "", liveness_only: true
        )]
      end

      def initialize(delay: DELAY, slice: SLICE, http: Nabu::ZipFetch.default_http,
                     timeout_backoff: TIMEOUT_BACKOFF, sleeper: ->(seconds) { sleep(seconds) })
        super()
        @delay = delay
        @slice = slice
        @timeout_backoff = timeout_backoff
        @http = http
        @sleeper = sleeper
        @listing_ids = {}
      end

      # -- fetch -------------------------------------------------------------

      # +force+ is part of the fetch interface; nothing here ever deletes.
      def fetch(workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
        FileUtils.mkdir_p(workdir)
        write_listing!(workdir, walk_collection!(progress))
        crawl = document_crawl(workdir, progress: progress)
        report = crawl.slice!
        lines = report.lines
        lines.each { |line| progress&.call("#{line}\n") }
        abort_outage!(report) if report.outage_aborted?
        Nabu::FetchReport.new(sha: crawl_sha(workdir, held_ids(workdir), crawl.ledger), fetched_at: Time.now,
                              notes: lines.join("; "))
      end

      # The chain runner's seam: the one paced lane.
      def paced_crawls(workdir, progress: nil)
        { DOCUMENT_CRAWL.name => document_crawl(workdir, progress: progress) }
      end

      # The crawl-list hook (PacedCrawl.seeds_census?): a crawl started on
      # a never-synced tree fetches the collection pages first; a held list is left to
      # the syncs. The list's note, or nil when it was held.
      def ensure_crawl_census!(workdir, progress: nil)
        return nil if File.file?(listing_path(workdir))

        FileUtils.mkdir_p(workdir)
        write_listing!(workdir, walk_collection!(progress))
        "listing: #{held_listing_ids(workdir).size} id(s)"
      end

      # The documents lane over +workdir+: the held listing's ids in listing
      # order, held = docs/<id>.xml, one paced GET per id.
      def document_crawl(workdir, progress: nil)
        Nabu::PacedCrawl::Engine.new(
          spec: DOCUMENT_CRAWL.with(delay: @delay, slice: @slice, timeout_backoff: @timeout_backoff),
          dir: workdir, progress: progress,
          universe: -> { held_listing_ids(workdir) },
          held: ->(id) { File.file?(document_path(workdir, id)) },
          fetch_one: ->(id) { fetch_document!(workdir, id) }
        )
      end

      # -- discover ----------------------------------------------------------

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        Dir.glob(File.join(workdir, DOCS_DIRNAME, "*.xml")).each do |path|
          next if text_less?(path)

          file = File.basename(path, ".xml")
          yield Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{file.split('_').first}",
                                      path: File.expand_path(path), metadata: { "file" => file })
        end
      end

      def discovery_skips(workdir)
        files = Dir.glob(File.join(workdir, "**", "*")).select { |path| File.file?(path) }
        strays = files.reject { |path| expected_file?(path) }.map { |path| path.delete_prefix("#{workdir}/") }.sort
        held = Dir.glob(File.join(workdir, DOCS_DIRNAME, "*.xml"))
        stubs = held.select { |path| text_less?(path) }.map { |path| path.delete_prefix("#{workdir}/") }.sort
        notes = stubs.map { |rel| "#{rel}: no text line in the transcription or the transliteration (#{STUB_NOTE})" }
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: stubs.size, unrecognized: strays.size,
                                          notes: notes + strays.map { |rel| "non-corpus file: #{rel}" })
      end

      # A held TEI whose transcription and transliteration hold no line of
      # text: upstream lists it, serves it with an empty <lb/> scaffold (or
      # its layers commented out), and there is nothing to parse. Malformed
      # XML is not a stub: parse quarantines it loudly.
      def text_less?(path)
        tei = Nokogiri::XML(SourceRead.utf8_file(path, label: "openampd")) { |config| config.strict.nonet }
        layer_lines(tei, "transcription").empty? && layer_lines(tei, "transliteration").empty?
      rescue Nokogiri::XML::SyntaxError
        false
      end

      # A held document, the listing, the attic, a dot-file or a README.
      def expected_file?(path)
        path.include?("/#{ATTIC_DIRNAME}/") || File.basename(path).start_with?(".") ||
          path.match?(%r{/#{DOCS_DIRNAME}/[^/]+\.xml\z}) ||
          path.match?(%r{/#{MAP_DIRNAME}/#{Regexp.escape(LISTING_FILE)}\z}) ||
          File.basename(path).casecmp("readme.md").zero?
      end

      # -- parse -------------------------------------------------------------

      def parse(document_ref)
        tei = Nokogiri::XML(SourceRead.utf8_file(document_ref.path, label: "openampd")) { |config| config.strict.nonet }
        lines = layer_lines(tei, "transcription")
        text_layer = "transcription"
        if lines.empty?
          lines = layer_lines(tei, "transliteration")
          text_layer = "transliteration"
        end
        raise Nabu::ParseError, "#{SLUG}: #{document_ref.id} carries no text line" if lines.empty?

        document = Nabu::Document.new(urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
                                      title: header(tei, "//t:titleStmt/t:title") || document_ref.id,
                                      metadata: metadata_for(tei, text_layer))
        add_passages(document, tei, lines, text_layer)
        document
      rescue Nokogiri::XML::SyntaxError => e
        raise Nabu::ParseError, "#{SLUG}: #{document_ref.path}: malformed XML — #{e.message}"
      end

      private

      # -- fetch internals ---------------------------------------------------

      # Every collection page, ten members each, until totalItems ids are in
      # hand; the page count is read off page 1.
      def walk_collection!(progress)
        first = collection_page!(1)
        total = Integer(first.fetch("totalItems"))
        per_page = Array(first["member"]).size
        raise FetchError, "#{SLUG} collection page 1 lists no member" if per_page.zero?

        pages = (total + per_page - 1) / per_page
        raise FetchError, "#{SLUG} collection claims #{pages} pages — refusing a runaway walk" if pages > MAX_PAGES

        progress&.call("OpenAMPD collection: #{total} documents over #{pages} page(s)…\n")
        members = Array(first["member"])
        (2..pages).each do |page|
          @sleeper.call(@delay)
          members.concat(Array(collection_page!(page)["member"]))
        end
        ids = member_ids(members)
        unless ids.size == total
          raise FetchError, "#{SLUG} collection is TRUNCATED: totalItems #{total} but #{ids.size} unique " \
                            "member id(s) over #{pages} page(s) — retry"
        end
        { "totalItems" => total, "ids" => ids }
      rescue KeyError, ArgumentError, TypeError => e
        raise FetchError, "#{SLUG} collection answered an unexpected shape: #{e.message}"
      end

      def collection_page!(page)
        response, = Nabu::RedirectFollow.get(format(COLLECTION_URL, page), http: @http, error: Nabu::FetchError,
                                                                           headers: request_headers)
        JSON.parse(response.body.to_s)
      rescue JSON::ParserError => e
        raise FetchError, "#{SLUG} collection page #{page} is not JSON: #{e.message}"
      end

      def member_ids(members)
        members.map do |member|
          member.fetch("@id")[MEMBER_ID, 1] or raise FetchError, "#{SLUG}: unexpected member id #{member['@id']}"
        end.uniq
      end

      def write_listing!(workdir, listing)
        target = listing_path(workdir)
        FileUtils.mkdir_p(File.dirname(target))
        File.write("#{target}.tmp", "#{JSON.pretty_generate(listing)}\n")
        File.rename("#{target}.tmp", target)
        @listing_ids.delete(workdir)
      end

      def listing_path(workdir) = File.join(workdir, MAP_DIRNAME, LISTING_FILE)

      def held_listing_ids(workdir)
        @listing_ids[workdir] ||= begin
          path = listing_path(workdir)
          File.file?(path) ? Array(JSON.parse(SourceRead.utf8_file(path, label: "openampd listing"))["ids"]) : []
        end
      end

      def abort_outage!(report)
        ids = report.outage[:ids]
        raise FetchError, "#{SLUG} crawl aborted — upstream outage: #{ids.size} consecutive document(s) " \
                          "failed (#{ids.join(', ')}); nothing ledgered for the run, the next sync resumes here"
      end

      # One GET → a PacedCrawl::Outcome: :ok (a TEI with lines, stored),
      # :denied (403/404, or a 200 that is no TEI), :empty (a TEI with no
      # line), :timeout (a transport timeout). Any other failure raises.
      def fetch_document!(workdir, id)
        response, = Nabu::RedirectFollow.get(format(DOCUMENT_URL, id), http: @http, error: Nabu::FetchError,
                                                                       accept: [200, *DENIED_STATUSES],
                                                                       headers: request_headers)
        return outcome(:denied, response) if DENIED_STATUSES.include?(response.status)

        body = response.body.to_s
        verdict = if body.include?("<TEI")
                    body.include?("<lb") ? :ok : :empty
                  else
                    :denied
                  end
        store!(document_path(workdir, id), body) if verdict == :ok
        outcome(verdict, response)
      rescue Nabu::FetchError => e
        raise unless e.message.match?(TIMEOUT_PATTERN)

        Nabu::PacedCrawl::Outcome.new(status: :timeout, evidence: { body_head: Nabu::PacedCrawl.body_head(e.message) })
      end

      def outcome(status, response)
        Nabu::PacedCrawl::Outcome.from_body(status, http_status: response.status, body: response.body)
      end

      def request_headers = { "User-Agent" => Nabu::WikiFetch::USER_AGENT }

      def store!(target, body)
        return if File.file?(target)

        FileUtils.mkdir_p(File.dirname(target))
        File.binwrite("#{target}.tmp", body)
        File.rename("#{target}.tmp", target)
      end

      def document_path(workdir, id) = File.join(workdir, DOCS_DIRNAME, "#{id}.xml")

      def held_ids(workdir)
        Dir.glob(File.join(workdir, DOCS_DIRNAME, "*.xml")).map { |path| File.basename(path, ".xml") }.sort
      end

      # The crawl identity: the listing bytes, the held documents, the
      # ledgered classes.
      def crawl_sha(workdir, held, ledger)
        listing = listing_path(workdir)
        census = File.file?(listing) ? Digest::SHA256.file(listing).hexdigest : ""
        classes = LEDGER_CLASSES.map { |key| ledger.fetch(key, []).sort }
        Digest::SHA256.hexdigest(JSON.generate([census, held, *classes]))
      end

      # -- parse internals ---------------------------------------------------

      def ns = { "t" => TEI_NS }

      def header(tei, xpath)
        value = tei.at_xpath(xpath, ns)&.text
        value && clean(value).then { |s| s.empty? ? nil : s }
      end

      def clean(text) = Nabu::Normalize.nfc(text.to_s.gsub(/\s+/, " ").strip)

      # One layer's lines: [[page, n, text], …] in document order. A page is
      # one <ab> of the layer's div (its id ends "-p<page>"); a line runs
      # from its <lb n> to the next.
      def layer_lines(tei, type)
        div = tei.at_xpath("//t:body/t:div[@type='#{type}']", ns) or return []
        div.xpath("t:ab", ns).each_with_index.flat_map do |ab, index|
          page = ab.attribute_with_ns("id", XML_NS)&.value.to_s[/-p(\w+)\z/, 1] || (index + 1).to_s
          ab_lines(ab).map { |n, text| [page, n, text] }
        end
      end

      def ab_lines(block)
        lines = []
        block.xpath(".//text() | .//t:lb", ns).each do |node|
          if node.element?
            lines << [node["n"].to_s.strip, +""]
          elsif lines.any? && !inside_note?(node, block)
            lines.last[1] << node.text
          end
        end
        lines.map { |n, text| [n, clean(text)] }.reject { |n, text| n.empty? || !text.match?(/\p{L}|\p{N}/) }
      end

      def inside_note?(node, block)
        node.ancestors.take_while { |ancestor| ancestor != block }.any? { |ancestor| ancestor.name == "note" }
      end

      def add_passages(document, tei, lines, text_layer)
        translit = text_layer == "transliteration" ? {} : keyed(layer_lines(tei, "transliteration"))
        translation_div = tei.at_xpath("//t:body/t:div[@type='translation']", ns)
        translation_lang = translation_div&.attribute_with_ns("lang", XML_NS)&.value
        translation = translation_by_first_line(layer_lines(tei, "translation"))
        seen = Hash.new(0)
        lines.each_with_index do |(page, n, text), sequence|
          base = "#{page}.#{n}"
          occurrence = (seen[base] += 1)
          tail = occurrence > 1 ? "#{base}##{occurrence}" : base
          rendering = translation[[page, n]]
          annotations = {
            "page" => page, "line" => n, "text_layer" => text_layer == "transcription" ? nil : text_layer,
            "transliteration" => translit[[page, n]],
            "translation" => rendering&.last,
            "translation_lines" => rendering && rendering.first != n ? rendering.first : nil,
            "translation_language" => rendering ? translation_lang : nil
          }.compact
          document << Nabu::Passage.new(urn: "#{document.urn}:#{tail}", language: LANGUAGE, text: text,
                                        sequence: sequence, annotations: annotations)
        end
      end

      def keyed(lines) = lines.to_h { |page, n, text| [[page, n], text] }

      # Translation lines keyed by the FIRST source line they render ("8-9"
      # → line 8), keeping the span label.
      def translation_by_first_line(lines)
        lines.to_h { |page, n, text| [[page, n.split("-").first], [n, text]] }
      end

      def metadata_for(tei, text_layer)
        doc_type = header(tei, "//t:keywords/t:term[@type='DocType']")
        shelfmark = header(tei, "//t:msIdentifier/t:idno[@type='shelfmark']")
        {
          "openampd_id" => header(tei, "//t:msIdentifier/t:idno[@type='OpenAMPD']"),
          "siglum" => header(tei, "//t:msIdentifier/t:idno[@type='siglum']"),
          "shelfmark" => shelfmark == NO_SHELFMARK ? nil : shelfmark,
          "institution" => header(tei, "//t:msIdentifier/t:institution"),
          "country" => header(tei, "//t:msIdentifier/t:country"),
          "material" => header(tei, "//t:supportDesc/@material"),
          "doc_type" => doc_type,
          "corpus" => header(tei, "//t:keywords/t:term[@type='corpus']"),
          "place" => header(tei, "//t:keywords/t:term[@type='location']"),
          "editors" => editors(tei),
          "date" => julian_date(tei),
          "date_pahlavi" => header(tei, "//t:creation/t:date[@calendar='#Pahlavi']"),
          "text_layer" => text_layer,
          "facets" => doc_type ? { "genre" => { "value" => doc_type } } : nil
        }.compact
      end

      # The persons whose resp is the edition followed.
      def editors(tei)
        names = tei.xpath("//t:titleStmt/t:respStmt[contains(t:resp, 'Edition')]/t:persName", ns).map do |n|
          clean(n.text)
        end
        names.empty? ? nil : names
      end

      # The Julian date the header converts the Pahlavi date into: the year
      # of its @when (a one-year envelope), the prose as raw; "Undated"
      # (@when-custom) or a zero year mints none.
      def julian_date(tei)
        node = tei.at_xpath("//t:creation/t:date[@calendar='#Julian']", ns) or return nil
        year = node["when"].to_s[JULIAN_YEAR, 1]&.to_i
        return nil if year.nil? || year.zero?

        { "not_before" => year, "not_after" => year, "raw" => clean(node.text) }
      end
    end
  end
end
