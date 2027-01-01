# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "uri"

require_relative "ko_wikisource_mk_parser"
require_relative "ko_wikisource_mk_markup"
require_relative "ko_wikisource_mk_works"
require_relative "ko_wikisource_mk_pages_tag"
require_relative "source_read"
require_relative "../fetch/wiki_fetch"
require_relative "../fetch/zip_fetch"
require_relative "../redirect_follow"
require_relative "../normalize"

module Nabu
  module Adapters
    # The Middle Korean vernacular shelf (the korean axis's vernacular leg):
    # the hangul prints of the fifteenth century, and one seventeenth-
    # century recut, as Korean Wikisource keys them. The hosted texts are
    # public domain ({{PD-old-100}} / {{PD-old}} on the pages); the wiki's
    # transcription layer is CC BY-SA 4.0 → license_class attribution,
    # credit the Wikisource contributors.
    #
    # == Scoping: a curated census, not a category crawl
    #
    # ko.wikisource hangs no usable category over these works; the census
    # (KoWikisourceMkWorks — what is taken, skipped by rule and left out,
    # with each work's date and its handbook) names the work pages. Two
    # kinds of page hold the text: a WORK PAGE keyed in full (the Yongbi
    # ŏch'ŏn'ga, the Sŏkpo sangjŏl vols. 20–21, the Kugŭppang ŏnhae), or a
    # work page whose <pages index=… from=… to=…/> tags transclude the
    # keyed SCAN PAGES (페이지:, ProofreadPage) of a facsimile (the Sŏkpo
    # sangjŏl vol. 23, the Wŏrin sŏkpo vol. 25, the Hunmin chŏngŭm ŏnhae,
    # the Naehun). The 1632 Tusi ŏnhae is read by its 24 volume Indexes
    # directly (its work pages are one per poem; the Index is the volume).
    #
    # == The grain
    #
    # Document = one work page, or one Tusi volume
    # (urn:nabu:ko-wikisource-mk:<slug>). Passages, per the work's grain:
    #   cantos      the Yongbi ŏch'ŏn'ga (KoWikisourceMkParser): per canto
    #               the hanmun ruby verse (<doc>:<n>:hanmun, lzh, reading
    #               gloss as annotation) then the Middle Korean verse
    #               (<doc>:<n>, okm; the modern rendering rides "modern",
    #               never passage text)
    #   lines       one keyed line of the work page (<doc>:<n>, the n-th
    #               text line; the keyed lines run about a page side each
    #               and can end mid-word, as upstream breaks them)
    #   paragraphs  one blank-line paragraph (a prescription with its
    #               rendering; a chapter heading is its own)
    #   pages       one scan page (<doc>:<page>, "page" and "scan" ride);
    #               a leaf the scans lack, keyed on the work page itself,
    #               is <doc>:k<n> in page order
    # Each unit splits into the print's layers (KoWikisourceMkMarkup): the
    # vernacular main text (<doc>:<unit>, the work's language), the
    # Chinese original where the print gives it (<doc>:<unit>:hanmun, lzh)
    # and the interlinear commentary (<doc>:<unit>:note, the work's
    # language) — the commentary never mixes into the main text. A unit
    # with no text in any layer mints nothing.
    #
    # == Language and dates
    #
    # The Middle Korean works are okm with their composition dates (class
    # composition), so the registry's date band stages them okm:lmk
    # (1392–1599). The 1632 Tusi ŏnhae is "ko" dated 1632 from its Index's
    # year field: the date band stages it ko:emod (Early Modern Korean,
    # 1600–1893). A hanja's small-type reading (法{{*|법〮}}) leaves the
    # passage text, so the hanja read bare and a reader finds 法華經; the
    # text as keyed, readings in (法법〮), rides "reading" (the source's
    # declared searchable layer). Kugyŏl endings in the Chinese original
    # stay; readings the keyers typed without the template stay as keyed.
    #
    # == NFC facts (binding; verified empirically, survey P47-s4 + the
    #    2026-08-18 and 2026-12-28 fixture checks)
    #
    # - Hangul NFC is SAFE for Middle Korean: NO addition to
    #   Normalize::NFC_EXEMPT_LANGUAGES.
    # - Archaic conjoining jamo (ㆍ U+119E arae-a, ㅸ, the U+A960/U+D7B0
    #   extension blocks) survive NFC byte-identical; 방점 tone marks
    #   U+302E/302F ride verbatim.
    # - Modern-L+V+archaic-T sequences PARTIALLY compose under NFC
    #   (U+1100 U+1161 U+11F0 → U+AC00 U+11F0) — canonically equivalent
    #   and lossless, but codepoints can change at this boundary.
    # - NEVER NFKC: it folds compatibility jamo (U+31xx) into conjoining
    #   jamo — destructive.
    # - Compatibility-jamo input (ㆍ typed as U+318D) is NOT NFC-equal to
    #   conjoining U+119E. Boundary decision: store what upstream has,
    #   verbatim + NFC — no folding, no repair.
    #
    # == Fetch
    #
    # api.php, sequential, WikiFetch's pause between requests: one batched
    # revisions GET for the work pages; the Tusi Indexes' scan pages listed
    # (list=allpages, the Page namespace, the Indexes' common prefix); the
    # scan pages the tags name and the listing found, 50 titles a request.
    # Envelopes (pages/<slug>.json: the work page's title/pageid/ns/revid/
    # timestamp/wikitext verbatim, and "transcluded" — each scan page the
    # same way — and "absent", the scan pages named but never created) are
    # written tmp+rename. A curated census only ever adds or replaces —
    # nothing is upstream-doomed, so the mass-deletion breaker is passed an
    # honest empty set. The pin is the sha256 of every revid read.
    class KoWikisourceMk < Nabu::Adapter
      LANGUAGE = "okm"
      HANMUN_LANGUAGE = "lzh"

      API_URL = "https://ko.wikisource.org/w/api.php"
      STATE_FILE = ".ko-wikisource-fetch.json"
      PAGES_DIRNAME = "pages"
      Works = KoWikisourceMkWorks
      PagesTag = KoWikisourceMkPagesTag

      # The read as the adapter declares it — what the run register prices
      # a fetching sync from (`nabu runs price sync ko-wikisource-mk`).
      def self.fetch_declaration = { requests: Works::FETCH_REQUESTS, delay: Nabu::WikiFetch::DELAY }

      # One reading unit of a document: its id in the urn, its rendered text
      # (layer marks in), the annotations it carries.
      Unit = Data.define(:id, :text, :annotations)

      # Keys that say where a unit stands (every layer's passage carries
      # them); the rest ("sic", "editorial") ride the passage they concern.
      PLACE_KEYS = %w[line page scan keyed_on_work_page].freeze

      # const: api.php's anonymous cap of titles per revisions-content request
      CONTENT_BATCH = 50
      # const: api.php's anonymous cap of a list request
      LIST_LIMIT = 500

      MANIFEST = Nabu::SourceManifest.new(
        id: "ko-wikisource-mk",
        name: "Middle Korean hangul prints — Korean Wikisource",
        license: "texts PD ({{PD-old-100}} / {{PD-old}} on the pages); transcription layer " \
                 "Creative Commons Attribution-Share Alike 4.0 (api.php rightsinfo " \
                 "verbatim, verified 2026-08-18) — attribution, credit the contributors",
        license_class: "attribution",
        upstream_url: "https://ko.wikisource.org/wiki/용비어천가",
        parser_family: "ko-wikisource",
        credit: "Korean Wikisource (ko.wikisource.org) contributors — transcriptions of the " \
                "Yongbi ŏch'ŏn'ga, Sŏkpo sangjŏl, Wŏrin sŏkpo, Hunmin chŏngŭm ŏnhae, Naehun, " \
                "Kugŭppang ŏnhae and Tusi ŏnhae, CC BY-SA 4.0"
      )

      def self.manifest
        MANIFEST
      end

      # P11-2: no git repo — the probe HEADs api.php (reachability; drift
      # honestly reads unknown against the revid-pinned state file).
      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "api.php", zip_url: "#{API_URL}?action=query&meta=siteinfo&format=json",
          metadata_url: nil, state_subdir: ".", state_file: STATE_FILE
        )]
      end

      # +http+ exists for construction-time injection symmetry; tests stub
      # HTTP with WebMock (no network in tests, ever). +delay+ is the pause
      # between requests.
      def initialize(http: Nabu::ZipFetch.default_http, delay: Nabu::WikiFetch::DELAY)
        super()
        @http = http
        @delay = delay
        @requests = 0
      end

      def fetch(workdir, progress: nil, force: false)
        work_pages = fetch_work_pages
        named = Works::WORKS.select { |work| work.grain == :pages }
                            .to_h { |work| [work.slug, scan_titles(work_pages.fetch(work.title))] }
        listed = list_tusi_pages
        scans = fetch_revisions((named.values.flatten + listed.values.flatten).uniq)
        guard_mass_deletion!(workdir, [], force: force) # curated census: nothing is ever doomed
        revids = write_all!(workdir, work_pages, named, listed, scans)
        sha = Digest::SHA256.hexdigest(JSON.generate(revids.sort.to_h))
        write_state!(workdir, sha)
        progress&.call("Fetched #{work_pages.size} work page(s) and #{scans.size} scan page(s) " \
                       "from ko.wikisource in #{@requests} request(s)\n")
        Nabu::FetchReport.new(sha: sha, fetched_at: Time.now,
                              notes: "#{work_pages.size} work pages, #{scans.size} scan pages, " \
                                     "#{@requests} requests, revid-pinned")
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        envelope_paths(workdir).each do |slug, path|
          next if scans_only?(path)

          yield Nabu::DocumentRef.new(
            source_id: MANIFEST.id, id: "urn:nabu:#{MANIFEST.id}:#{slug}",
            path: File.expand_path(path), metadata: { "work" => slug }
          )
        end
      end

      # pages/*.json is the corpus; state file and attics are mechanics;
      # anything else non-dot is a stray — loud. Skipped by rule: a Tusi
      # volume with no keyed scan page (the whole document), and within the
      # envelopes each scan page without text (quality 0) or never created.
      def discovery_skips(workdir)
        strays = stray_files(workdir)
        rules = rule_skips(workdir)
        Nabu::Adapter::DiscoverySkips.new(
          skipped_by_rule: rules.size, unrecognized: strays.size,
          notes: rules + strays.map { |path| "non-corpus file: #{path}" }
        )
      end

      def parse(document_ref)
        envelope = read_envelope(document_ref.path)
        slug = document_ref.metadata&.fetch("work", nil) || File.basename(document_ref.path, ".json")
        work = Works::BY_SLUG[slug] or raise Nabu::ParseError, "#{document_ref.path}: no census row for #{slug}"
        return parse_cantos(document_ref, envelope) if work.grain == :cantos

        document = new_document(document_ref, work)
        units = units_for(work, envelope)
        layers = markup.layers(units.map(&:text), layout: work.layout)
        units.zip(layers).flat_map { |unit, layer| unit_passages(document_ref, work, unit, layer) }
                         .each_with_index { |passage, sequence| document << passage.call(sequence) }
        raise Nabu::ParseError, "#{document_ref.path}: no text in any unit" if document.none?

        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "#{document_ref.path}: #{e.message}"
      end

      private

      def parser
        @parser ||= KoWikisourceMkParser.new
      end

      def markup
        @markup ||= KoWikisourceMkMarkup.new
      end

      # -- fetch -----------------------------------------------------------------

      # The work pages, one batched request (title → page hash).
      def fetch_work_pages
        titles = Works::WORKS.map(&:title)
        pages = query_pages(titles)
        missing = titles - pages.keys
        raise Nabu::FetchError, "ko.wikisource is missing curated page(s): #{missing.join(', ')}" unless missing.empty?

        pages
      end

      # The scan pages a work page's <pages> tags name, in tag order.
      def scan_titles(page)
        PagesTag.scan(wikitext_of(page)).flat_map(&:titles).uniq
      end

      # The Tusi Indexes' scan pages that exist upstream, slug → titles.
      def list_tusi_pages
        titles = []
        continue = {}
        loop do
          payload = get_json({ "action" => "query", "format" => "json", "list" => "allpages",
                               "apnamespace" => Works::PAGE_NS.to_s, "apprefix" => Works::TUSI_PREFIX,
                               "aplimit" => LIST_LIMIT.to_s }.merge(continue))
          titles.concat((payload.dig("query", "allpages") || []).map { |row| row["title"] })
          continue = payload["continue"] or break
        end
        Works::TUSI.to_h do |work|
          index = work.title.delete_prefix("색인:")
          [work.slug, titles.select { |t| t.start_with?("#{Works::PAGE_PREFIX}#{index}/") }
                            .sort_by { |t| t[%r{/(\d+)\z}, 1].to_i }]
        end
      end

      # Revisions of +titles+, 50 a request: title → page hash (a title
      # upstream never created comes back "missing" and stays out).
      def fetch_revisions(titles)
        titles.each_slice(CONTENT_BATCH).with_object({}) do |batch, out|
          query_pages(batch).each { |title, page| out[title] = page unless page.key?("missing") }
        end
      end

      # One batch, read to the end of the API's continuation (a batch past
      # the result-size cap answers in parts; Nabu::WikiFetch.continued_query).
      def query_pages(titles)
        payload = Nabu::WikiFetch.continued_query("action" => "query", "format" => "json", "prop" => "revisions",
                                                  "rvprop" => "content|ids|timestamp", "rvslots" => "main",
                                                  "titles" => titles.join("|")) { |params| get_json(params) }
        pages = (payload.dig("query", "pages") || {}).values.to_h { |page| [page["title"], page] }
        (payload.dig("query", "normalized") || []).each do |row|
          pages[row["from"]] = pages[row["to"]] if pages.key?(row["to"])
        end
        pages
      end

      def write_all!(workdir, work_pages, named, listed, scans)
        revids = {}
        Works::WORKS.each do |work|
          envelope = page_envelope(work_pages.fetch(work.title))
          if work.grain == :pages
            titles = named.fetch(work.slug)
            envelope["transcluded"] = titles.filter_map { |t| scans[t] && page_envelope(scans[t]) }
            envelope["absent"] = titles.reject { |t| scans.key?(t) }
          end
          revids[work.slug] = envelope_revids(envelope)
          write_envelope!(workdir, work.slug, envelope)
        end
        Works::TUSI.each do |work|
          envelope = { "title" => work.title, "wikitext" => "",
                       "transcluded" => listed.fetch(work.slug).filter_map { |t| scans[t] && page_envelope(scans[t]) },
                       "absent" => [] }
          revids[work.slug] = envelope_revids(envelope)
          write_envelope!(workdir, work.slug, envelope)
        end
        revids
      end

      def page_envelope(page)
        revision = page.dig("revisions", 0) or
          raise Nabu::FetchError, "ko.wikisource returned no revision for #{page['title']}"
        { "title" => page.fetch("title"), "pageid" => page["pageid"], "ns" => page["ns"] || 0,
          "revid" => revision["revid"], "timestamp" => revision["timestamp"],
          "wikitext" => revision.dig("slots", "main", "*").to_s }
      end

      def envelope_revids(envelope)
        [envelope["revid"], *Array(envelope["transcluded"]).map { |page| page["revid"] }]
      end

      def wikitext_of(page) = page.dig("revisions", 0, "slots", "main", "*").to_s

      def write_envelope!(workdir, slug, envelope)
        dir = File.join(workdir, PAGES_DIRNAME)
        FileUtils.mkdir_p(dir)
        target = File.join(dir, "#{slug}.json")
        File.binwrite("#{target}.tmp", "#{JSON.pretty_generate(envelope)}\n")
        File.rename("#{target}.tmp", target)
      end

      def write_state!(workdir, sha)
        FileUtils.mkdir_p(workdir)
        state = { "last_modified" => nil, "sha256" => sha, "url" => API_URL }
        File.write(File.join(workdir, STATE_FILE), JSON.pretty_generate(state))
      end

      def get_json(params)
        sleep(@delay) if @requests.positive? && @delay.positive?
        @requests += 1
        url = "#{API_URL}?#{URI.encode_www_form(params)}"
        response, = Nabu::RedirectFollow.get(url, http: @http, error: Nabu::FetchError,
                                                  headers: { "User-Agent" => Nabu::WikiFetch::USER_AGENT })
        payload = JSON.parse(response.body.to_s)
        raise Nabu::FetchError, "api.php error for #{API_URL}: #{payload['error']}" if payload.key?("error")

        payload
      rescue JSON::ParserError => e
        raise Nabu::FetchError, "api.php returned unparseable JSON for #{API_URL}: #{e.message}"
      end

      # -- discovery mechanics -----------------------------------------------------

      def envelope_paths(workdir)
        Dir.glob(File.join(workdir, PAGES_DIRNAME, "*.json")).map { |path| [File.basename(path, ".json"), path] }
      end

      # A Tusi volume whose Index has no keyed scan page (scans only).
      def scans_only?(path)
        return false unless File.basename(path).start_with?("tusi-")

        envelope = read_envelope(path)
        envelope["wikitext"].strip.empty? && Array(envelope["transcluded"]).empty?
      end

      def rule_skips(workdir)
        envelope_paths(workdir).flat_map do |slug, path|
          next ["scans only, no keyed page: #{slug}"] if scans_only?(path)

          envelope = read_envelope(path)
          blank = Array(envelope["transcluded"]).select { |page| PagesTag.blank?(page["wikitext"]) }
          blank.map { |page| "scan page without text (quality 0): #{page['title']}" } +
            Array(envelope["absent"]).map { |title| "scan page never created upstream: #{title}" }
        end
      end

      def stray_files(workdir)
        Dir.glob(File.join(workdir, "**", "*"))
           .select { |path| File.file?(path) }
           .reject { |path| path.include?("/#{ATTIC_DIRNAME}/") }
           .reject { |path| File.basename(path).start_with?(".") }
           .grep_v(%r{/#{PAGES_DIRNAME}/[^/]+\.json\z})
           .reject { |path| File.basename(path).downcase == "readme.md" }
           .map { |path| path.delete_prefix("#{workdir}/") }
           .sort
      end

      # -- parse: units ----------------------------------------------------------

      def read_envelope(path)
        envelope = JSON.parse(SourceRead.utf8_file(path, label: "ko-wikisource-mk envelope"))
        raise Nabu::ParseError, "#{path}: page envelope has no wikitext" unless envelope["wikitext"].is_a?(String)

        envelope
      rescue JSON::ParserError, Errno::ENOENT => e
        raise Nabu::ParseError, "#{path}: unreadable page envelope: #{e.message}"
      end

      # The page's text before its licence section.
      def body_of(wikitext) = wikitext.split(/^==\s*(?:저작권|라이선스)\s*==/).first.to_s

      def units_for(work, envelope)
        case work.grain
        when :lines then line_units(envelope)
        when :paragraphs then paragraph_units(envelope)
        when :pages then page_units(envelope)
        when :index then index_units(envelope)
        end
      end

      # The keyed lines of the page (rendered whole: a template may run on
      # across a line end).
      def line_units(envelope)
        rendered = markup.render(body_of(envelope["wikitext"]))
        visible(rendered.text.split("\n")).each_with_index.map do |text, i|
          Unit.new(id: (i + 1).to_s, text: text, annotations: { "line" => i + 1 })
        end
      end

      # A chapter heading stands apart from the paragraph under it; each
      # paragraph is rendered on its own (its "sic" forms ride it).
      def paragraph_units(envelope)
        body = body_of(envelope["wikitext"]).gsub(/^(=+[^=\n].*?=+)[ \t]*$/) { "\n#{Regexp.last_match(1)}\n" }
        paragraphs = body.split(/\n[ \t]*\n/).map { |raw| markup.render(raw) }
        paragraphs.reject { |rendered| blank?(rendered.text) }.each_with_index.map do |rendered, i|
          unit_for((i + 1).to_s, [rendered], {})
        end
      end

      def visible(texts) = texts.reject { |text| blank?(text) }

      def blank?(text) = text.delete(KoWikisourceMkMarkup::MARKS).strip.empty?

      # The work page in order: each <pages> tag's scan pages (a page named
      # twice — two sections of one leaf — is one unit), and the keyed
      # stretches between tags (a leaf the scans lack, keyed from another
      # copy on the work page itself).
      def page_units(envelope)
        scans = Array(envelope["transcluded"]).to_h { |page| [page["title"], page] }
        parts = {}
        keyed = 0
        PagesTag.split(body_of(envelope["wikitext"])).each do |piece|
          if piece.is_a?(PagesTag)
            piece.slices(scans).each { |title, text| add_scan_part(parts, title, text) }
          else
            rendered = keyed_render(piece) or next
            keyed += 1
            parts["k#{keyed}"] = { annotations: { "keyed_on_work_page" => true }, rendered: [rendered] }
          end
        end
        parts.map { |id, part| unit_for(id, part[:rendered], part[:annotations]) }
      end

      def index_units(envelope)
        parts = {}
        Array(envelope["transcluded"]).each do |page|
          add_scan_part(parts, page["title"], PagesTag.content(page["wikitext"]))
        end
        parts.map { |id, part| unit_for(id, part[:rendered], part[:annotations]) }
      end

      def add_scan_part(parts, title, text)
        number = title[%r{/(\d+)\z}, 1] or return
        rendered = markup.render(text)
        if parts.key?(number)
          parts[number][:rendered] << rendered
        else
          scan = title.delete_prefix(Works::PAGE_PREFIX).sub(%r{/\d+\z}, "")
          parts[number] = { annotations: { "page" => number.to_i, "scan" => scan }, rendered: [rendered] }
        end
      end

      # Work-page text between tags: the wiki's own headings and header go;
      # what is left, if anything, is keyed text.
      def keyed_render(piece)
        stripped = piece.gsub(/\{\{(?:판본 )?머리말.*?^\}\}/m, "").gsub(/^=+[^=\n].*?=+[ \t]*$/, "")
        rendered = markup.render(stripped)
        blank?(rendered.text) ? nil : rendered
      end

      def unit_for(id, rendered, annotations)
        notes = annotations.dup
        sic = rendered.flat_map(&:sic)
        editorial = rendered.flat_map(&:editorial)
        notes["sic"] = sic.join("\n") if sic.any?
        notes["editorial"] = editorial.join("\n") if editorial.any?
        Unit.new(id: id, text: rendered.map(&:text).join("\n"), annotations: notes)
      end

      # -- parse: passages -------------------------------------------------------

      def new_document(document_ref, work)
        metadata = { "date" => work.date, "witness" => work.witness }.compact
        Nabu::Document.new(
          urn: document_ref.id, language: work.language, canonical_path: document_ref.path,
          title: Nabu::Normalize.nfc(document_title(work)), metadata: metadata
        )
      end

      # The work page's title with its volume (석보상절 권20); a Tusi
      # volume by its number.
      def document_title(work)
        return "두시언해 중간본 권#{work.slug[/\d+\z/].to_i}" if work.grain == :index

        work.title.tr("/", " ")
      end

      # The unit's non-empty layers in page order — the Chinese original,
      # the vernacular main text, the commentary — as passage builders
      # awaiting their sequence. The keyer's "sic" forms and the editors'
      # notes ride the main text (else the unit's first layer).
      def unit_passages(document_ref, work, unit, layer)
        base = "#{document_ref.id}:#{unit.id}"
        layers = [[:hanmun, "#{base}:hanmun", HANMUN_LANGUAGE],
                  [:main, base, work.language],
                  [:note, "#{base}:note", work.language]].reject { |name, _, _| layer.public_send(name).empty? }
        host = layers.find { |_, urn, _| urn == base } || layers.first
        place = unit.annotations.slice(*PLACE_KEYS)
        layers.map do |name, urn, language|
          text = layer.public_send(name)
          annotations = urn == host&.at(1) ? unit.annotations.dup : place.dup
          # The text as keyed, each hanja with its reading (法법〮) — the
          # passage text carries the hanja bare so a reader finds 法華經.
          annotations["reading"] = layer.keyed[name] unless layer.keyed[name] == text
          annotations = nfc_values(annotations)
          lambda do |sequence|
            Nabu::Passage.new(urn: urn, language: language, text: Nabu::Normalize.nfc(text),
                              sequence: sequence, annotations: annotations)
          end
        end
      end

      def nfc_values(annotations)
        annotations.transform_values { |value| value.is_a?(String) ? Nabu::Normalize.nfc(value) : value }
      end

      # -- parse: the Yongbi ŏch'ŏn'ga --------------------------------------------

      def parse_cantos(document_ref, envelope)
        work = parser.parse(envelope.fetch("wikitext"))
        raise Nabu::ParseError, "#{document_ref.path}: no cantos parsed" if work.cantos.empty?

        build_canto_document(document_ref, envelope, work)
      end

      def build_canto_document(document_ref, envelope, work)
        document = Nabu::Document.new(
          urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
          title: Nabu::Normalize.nfc(work.title || envelope.fetch("title")),
          metadata: { "date" => date_envelope(work) }.compact
        )
        sequence = 0
        work.cantos.each do |canto|
          # Page order: the hanmun ruby verse, then the Middle Korean verse
          # (the modern rendering riding it as annotation).
          if canto.hanmun_lines.any?
            document << hanmun_passage(document_ref, canto, sequence)
            sequence += 1
          end
          document << mk_passage(document_ref, canto, sequence)
          sequence += 1
        end
        document
      end

      # The MetadataDates :structured shape: 머리말 연도 as a one-year
      # envelope. A work without the machine date claims nothing.
      def date_envelope(work)
        return nil if work.year.nil?

        { "not_before" => work.year, "not_after" => work.year, "raw" => work.year.to_s }
      end

      def hanmun_passage(document_ref, canto, sequence)
        readings = canto.hanmun_lines.map(&:reading)
        annotations = { "canto" => canto.number }
        annotations["reading"] = Nabu::Normalize.nfc(readings.join("\n")) if readings.all?
        Nabu::Passage.new(
          urn: "#{document_ref.id}:#{canto.number}:hanmun", language: HANMUN_LANGUAGE,
          text: Nabu::Normalize.nfc(canto.hanmun_lines.map(&:text).join("\n")),
          sequence: sequence, annotations: annotations
        )
      end

      def mk_passage(document_ref, canto, sequence)
        annotations = { "canto" => canto.number }
        annotations["modern"] = Nabu::Normalize.nfc(canto.modern_lines.join("\n")) if canto.modern_lines.any?
        Nabu::Passage.new(
          urn: "#{document_ref.id}:#{canto.number}", language: LANGUAGE,
          text: Nabu::Normalize.nfc(canto.mk_lines.join("\n")),
          sequence: sequence, annotations: annotations
        )
      end
    end
  end
end
