# frozen_string_literal: true

require "cgi"
require "digest"
require "fileutils"
require "json"

require_relative "celt_tei_parser"
require_relative "../fetch/zip_fetch"
require_relative "../redirect_follow"
require_relative "../paced_crawl"
require_relative "source_read"

module Nabu
  module Adapters
    # CELT — the Corpus of Electronic Texts (University College Cork): the
    # texts composed before 1700 — Old, Middle and Early Modern Irish
    # sagas, annals, law, genealogy, verse, medicine and grammar; the
    # Hiberno-Latin saints' lives, hymns, letters and annals; English
    # writing on Ireland to the late seventeenth century; and the few
    # Anglo-Norman, Catalan, Occitan, Spanish and Italian texts — each
    # keyed by hand from a printed edition and proofed twice. Parser family
    # celt-tei (TEI P4).
    #
    # == Upstream (read 2026-12-25)
    #
    # https://celt.ucc.ie/publishd.html lists every published text in one
    # page, under section headings, one table row per text: its size, an
    # HTML rendering, the XML master (texts/<id>.xml or texts/xml/<id>.xml,
    # links still written as www.ucc.ie/celt/…, which answers 301 to
    # celt.ucc.ie) and a link to the newer research.ucc.ie viewer. 1,303
    # distinct ids in 1,309 rows (four ids listed twice, under two
    # headings); 1,302 rows link an XML file (four of them to the wrong
    # file — see .xml_url), four link a .txt that answers 404.
    # celt.ucc.ie/robots.txt answers 404 (no rules). The DTD the files name
    # (/dtds/tei/p4x/teicelt.dtd) answers 403 and is not needed (the
    # parser's entity table).
    #
    # == Grains + scope (the census rule, .scope)
    #
    # Taken: the XML master of each text (document = text,
    # urn:nabu:celt:<id>). The list page is the census (held under map/,
    # never a document). Not fetched: the HTML renderings (published/<id>/,
    # a frameset over pages generated from the same XML), the research.ucc.ie
    # viewer, the SGML masters of the FAQ (no longer linked).
    #
    # The scope is the texts composed before 1700, read off the list by
    # rule; every left-out id counted under its reason:
    #   translation   — T ids: CELT's English translations, each a separate
    #                   file beside its original (T301043 for G301043)
    #   german        — D ids: German translations from Irish, and German
    #                   letters of 1780–1830
    #   modern-translation — listed only under a "translation … from Irish"
    #                   heading (French and Modern Irish versions of Irish
    #                   texts: F202002, F207005, F301044, I3000012)
    #   later         — composed 1700 or later: a year-coded id
    #                   (E580000-001 = 1580) at or past 1700, or a heading
    #                   whose period opens at or after the 18th century
    #   no-xml        — no XML master linked (six pre-1700 texts are HTML
    #                   only: G402361, G402362, G402561, L400003, L600001,
    #                   L300002-001)
    # Reconciliation (the list of 2026-12-25): 1,303 = 505 in scope + 176
    # translation + 22 german + 4 modern-translation + 590 later + 6
    # no-xml. The front page's "1,354" counts more than the list does; the
    # difference is not served as files. The Irish texts are not
    # year-coded, so a held text whose header dates its composition to
    # 1700 or later is skipped at discovery ("composed-after-1700").
    #
    # The first full read (2026-12-25), against the 505: 493 fetched at
    # the linked url; 12 answered 404 there. Eleven of those (E560001-001,
    # E570001-001, E590002, E610002, E610003, E650002-001, E670001-001,
    # -002, -003, E690001-001, I100081) are served under texts/xml/ though
    # the list links texts/ — #fetch_text! asks the sibling directory, and
    # SIBLING_DIR_RELEASE hands the twelve back once; I100078 is served in
    # neither directory (HTML only) and stays ledgered denied. Held 504.
    # Eight held texts are skipped composed-after-1700 (G300014 18th–19th
    # c., G301038 1715, G303025 1765, G307004 1899, G307006 1890, G308100
    # late 18th c., G402579 1814, G405991 1728). 496 documents; 491 parse,
    # five stop (the parser's class note: &yogh; G600005, &etilde; G301900,
    # &iacugr; G600024 and L201080, and O100079A served cut short at 86,016
    # bytes, mid-paragraph). 491 + 5 + 8 + 1 = 505.
    #
    # == Licence (read 2026-12-25)
    #
    # The FAQ on copyright, verbatim: "All the texts can be searched, read on screen,
    # downloaded for later use, or printed out for *private* use, teaching,
    # and research. ... please do not download our texts and make them
    # available on your server." The FAQ on publishing: "Our texts may not be used for
    # commercial gain unless you get in touch with us and receive express
    # written permission to do so." Each header: "Available with prior
    # consent of the CELT programme for purposes of academic research and
    # teaching only." (some add the print edition's copyright holder; the
    # statements ride each document's metadata as "availability") →
    # research_private: held for private research, nothing redistributed.
    #
    # == fetch: the paced-crawl rail (architecture §19)
    #
    # One sync GETs the list into map/publishd.html, then runs the "texts"
    # lane: one paced GET per in-scope text not yet held, texts/<id>.xml,
    # byte for byte. 1 + 505 = 506 requests, DELAY apart: about 42 minutes
    # and about 63 MB, one slice.
    class Celt < Nabu::Adapter
      SLUG = "celt"
      BASE_URL = "https://celt.ucc.ie"
      LIST_URL = "#{BASE_URL}/publishd.html".freeze
      MAP_DIRNAME = "map"
      LIST_FILE = "publishd.html"
      TEXTS_DIRNAME = "texts"
      HTML_DIRNAME = "published"
      LEDGER_FILE = ".celt-crawl.json"
      URN_PREFIX = "urn:nabu:celt:"
      # The registry's Old/Middle French seam (nabu-lects fro [842, 1330],
      # frm [1330, 1600]).
      MIDDLE_FRENCH_FROM = 1330
      # const: crawl politeness pause, not a corpus claim.
      DELAY = 5.0
      # The whole cone (505) in one slice.
      SLICE = 600
      TIMEOUT_ATTEMPTS = 3
      TIMEOUT_BACKOFF = 10.0
      OUTAGE_RUN = 3
      STUCK = "timeout-stuck"
      TEXT_CRAWL = Nabu::PacedCrawl::Spec.new(
        name: "texts", ledger_file: LEDGER_FILE,
        classes: { denied: "denied", empty: "empty", timeout: STUCK },
        delay: DELAY, slice: SLICE, timeout_attempts: TIMEOUT_ATTEMPTS, timeout_backoff: TIMEOUT_BACKOFF,
        outage_statuses: [:timeout], outage_run: OUTAGE_RUN,
        schedule: Nabu::PacedCrawl::Schedule.new(cadence: :per_phase, slices_per_phase: 1, stop_after_zero_slices: 3)
      )
      LEDGER_CLASSES = TEXT_CRAWL.class_names.freeze
      # The first read (2026-12-25) ledgered 12 texts denied: the list links
      # them under texts/ and texts/ answers 404, while 11 are served under
      # texts/xml/ (.fetch_text! now asks the sibling directory). This hands
      # the twelve back once; I100078, served in neither, is ledgered again.
      SIBLING_DIR_RELEASE = Nabu::PacedCrawl::Release.new(
        name: "texts-xml-sibling-2026-12", ledger_class: "denied", select: ->(_id) { true },
        note: "re-asking %<count>d text(s) ledgered denied before the texts/xml/ sibling was asked"
      )
      DENIED_STATUSES = [403, 404, 410].freeze
      TIMEOUT_PATTERN = /transport error for .*(timeout|timed out|execution expired)/i
      # const: the scope's period line, the row's ruling ("composed before 1700").
      CUTOFF = 1700
      HEADER_PEEK = 262_144

      Listing = Data.define(:id, :url, :heading)

      HEADING = %r{<font size="4">(.*?)</font>}m
      ROW = %r{<tr>(.*?)</tr>}m
      XML_LINK = %r{href="([^"]*/texts/[^"]*\.xml)"}
      HTML_LINK = %r{href="[^"]*published/([A-Za-z0-9_-]+)/}
      # CELT numbers its English texts, and every text with a part suffix,
      # by year: E580000-001 is 1580, E610001 1610, F250001-001 1250.
      YEAR_CODED = /\A(?:E(\d{3})\d{3}|[A-Z](\d{3})\d{3}-\d+\z)/
      IRISH_TRANSLATION = %r{translation.*from (?:Old/Middle )?Irish}i
      HEADING_CENTURY = /(\d{1,2})(?:st|nd|rd|th)\b/

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "CELT — Corpus of Electronic Texts (University College Cork), the texts composed before 1700",
        license: "Held for private research (class research_private). CELT FAQ (celt.ucc.ie/faq.html, read " \
                 "2026-12-25), verbatim: \"All the texts can be searched, read on screen, downloaded for " \
                 "later use, or printed out for *private* use, teaching, and research. If you use our texts " \
                 "in your research, please credit us in your published results ... please do not download " \
                 "our texts and make them available on your server.\" and \"Our texts may not be used for " \
                 "commercial gain unless you get in touch with us and receive express written permission to " \
                 "do so.\" Each text's header: \"Available with prior consent of the CELT programme for " \
                 "purposes of academic research and teaching only.\" (the per-text statements ride each " \
                 "document's metadata as availability)",
        license_class: "research_private",
        upstream_url: LIST_URL,
        parser_family: "celt-tei",
        credit: "CELT: Corpus of Electronic Texts, University College Cork (celt.ucc.ie), and the editors " \
                "of the print editions named in each text"
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(label: "CELT list of published texts", zip_url: LIST_URL,
                                            metadata_url: nil, state_subdir: "", liveness_only: true)]
      end

      # -- the census ----------------------------------------------------------

      # The list page's rows in page order: one Listing per row naming an id
      # (its XML url, or nil), under the section heading above it (a
      # <font size="4"> title, standing alone or in a table row of its own).
      def self.listings(html)
        tokens = html.to_enum(:scan, Regexp.union(HEADING, ROW)).map { Regexp.last_match }
        heading = nil
        tokens.each_with_object([]) do |match, out|
          row = match[0]
          if (title = row[HEADING, 1]) # a heading, alone or in a row of its own
            heading = CGI.unescapeHTML(title.gsub(/<[^>]*>/, "")).gsub(/[[:space:]]+/, " ").strip
            next
          end
          href = row[XML_LINK, 1]
          id = row[HTML_LINK, 1] || href&.then { |link| File.basename(link, ".xml") }
          out << Listing.new(id: id, url: href && xml_url(href, id), heading: heading) if id
        end
      end

      # The row's XML url. The list links a few rows to the wrong file (the
      # 2026-12-25 list: G100004P → G100004.xml, G100044 → G100043.xml,
      # G201021 → G201020.xml, E600000 → "texts/E600000/.xml"); each text's
      # own master sits beside the linked one under its own id (all four
      # answered 200 on 2026-12-25), so the url names the row's id.
      def self.xml_url(href, id)
        absolute(href.sub(%r{(/texts/(?:xml/)?)[^"]*\z}) { "#{Regexp.last_match(1)}#{id}.xml" })
      end
      private_class_method :xml_url

      def self.absolute(href)
        href = href.sub(%r{\Ahttps?://(?:www\.)?ucc\.ie/celt/}, "#{BASE_URL}/")
        href.start_with?("http") ? href.sub(/\Ahttp:/, "https:") : "#{BASE_URL}/#{href.delete_prefix('/')}"
      end
      private_class_method :absolute

      # id => :in, or the reason it is left out (class note), over every
      # distinct id of +listings+, in first-listing order.
      def self.scope(listings)
        listings.group_by(&:id).transform_values { |rows| verdict(rows.first.id, rows) }
      end

      def self.verdict(id, rows)
        return "translation" if id.start_with?("T")
        return "german" if id.start_with?("D")
        return "modern-translation" if rows.all? { |row| row.heading.to_s.match?(IRISH_TRANSLATION) }
        return "later" if later?(id, rows)
        return "no-xml" if rows.none?(&:url)

        :in
      end
      private_class_method :verdict

      def self.later?(id, rows)
        coded = id.match(YEAR_CODED)
        return 1000 + Integer(coded[1] || coded[2], 10) >= CUTOFF if coded

        rows.all? do |row|
          century = row.heading.to_s[HEADING_CENTURY, 1]
          century && (Integer(century, 10) - 1) * 100 >= CUTOFF
        end
      end
      private_class_method :later?

      # The in-scope ids in list order, each with its XML url.
      def self.census(html)
        verdicts = scope(listings(html))
        listings(html).select { |row| verdicts[row.id] == :in && row.url }.uniq(&:id)
      end

      # -- dates and languages (shared by discover and parse) -------------------

      # The creation statement's composition envelope: the stated
      # <dateRange>s (min from … max to; a range with no from/to by the
      # years its own text names, "<dateRange>1501–1600</dateRange>"), else
      # the <date>s, else the years the statement's prose names (decades
      # "1840s" and centuries "12th century" widen). nil when nothing is
      # stated.
      def self.envelope(creation)
        return nil unless creation

        ranges = Array(creation["ranges"]).filter_map do |range|
          from = year(range["from"])
          next years(range["text"]).minmax.compact.then { |pair| pair.empty? ? nil : pair } unless from

          [from, year(range["to"]) || from]
        end
        bounds = ranges.flatten
        bounds = Array(creation["dates"]).flat_map { |date| years(date) } if bounds.empty?
        bounds = years(creation["text"].to_s) if bounds.empty?
        bounds.empty? ? nil : bounds.minmax
      end

      def self.year(value)
        value.to_s.strip.match?(/\A-?\d{1,4}\z/) ? Integer(value.to_s.strip, 10) : nil
      end
      private_class_method :year

      def self.years(text)
        out = []
        text = text.to_s
        text.scan(/\b(\d{1,2})(?:st|nd|rd|th)[ -]+cent/i) do |(c)|
          out.push(((Integer(c, 10) - 1) * 100) + 1, Integer(c, 10) * 100)
        end
        text.scan(/\b(\d{3,4})s\b/) { |(d)| out.push(Integer(d, 10), Integer(d, 10) + 9) }
        text.scan(/(?<![\d.-])(\d{3,4})(?!\d)(?!s\b)/) { |(y)| out << Integer(y, 10) }
        out
      end
      private_class_method :years

      IRISH_STAGES = [["Early Modern", "ghc"], ["Classical Modern", "ghc"], ["Classical", "ghc"],
                      ["Old", "sga"], ["Middle", "mga"], ["Modern", "ga"]].freeze
      IRISH_STAGE_LABEL = /\b(?:#{IRISH_STAGES.map { |label, _| Regexp.escape(label) }.join('|')})\b/i
      private_constant :IRISH_STAGES, :IRISH_STAGE_LABEL

      # The Irish anchor a text's Irish is written in: the one stage the
      # header's langUsage line for "ga" names ("The text is in Middle
      # Irish."); several named or none → the stage whose registry band
      # holds the envelope's midpoint (sga to 900, mga to 1200, ghc to
      # 1700); no date either → the first stage named, else bare ga.
      # The header's spelling varies: "early Modern Irish", and "(Early)
      # Modern Irish" — the editors' hedge on Early Modern, never the
      # Modern Irish of after 1700.
      def self.irish_code(lang_usage, envelope)
        line = Array(lang_usage).find { |row| row["id"] == "ga" }&.fetch("text", nil).to_s
        line = line.gsub(/\(early\)\s+modern/i, "Early Modern")
        named = line.scan(IRISH_STAGE_LABEL).map do |label|
          IRISH_STAGES.find { |prefix, _| prefix.casecmp?(label) }.last
        end.uniq
        return named.first if named.size == 1
        return band_stage(envelope) if envelope

        named.first || "ga"
      end

      def self.band_stage(envelope)
        mid = (envelope.first + envelope.last) / 2.0
        if mid < 900 then "sga"
        elsif mid < 1200 then "mga"
        elsif mid < 1700 then "ghc"
        else "ga"
        end
      end
      private_class_method :band_stage

      # CELT's language id (langUsage / @lang) → the library's code for
      # this text: Irish by stage; English before 1500 Middle English;
      # French as Anglo-Norman when the header says so, else by period;
      # Occitan and Spanish by period; the rest as written.
      def self.language_code(lang, lang_usage:, envelope:)
        from = envelope&.first
        line = Array(lang_usage).find { |row| row["id"] == lang }&.fetch("text", nil).to_s
        case lang
        when "ga" then irish_code(lang_usage, envelope)
        when "la" then "la"
        when "en" then from && from < 1500 ? "enm" : "en"
        when "fr" then french_code(line, from)
        when "oc", "pro" then from && from < 1500 ? "pro" : "oc"
        when "es" then from && from < 1500 ? "osp" : "es"
        when "gr" then "grc"
        when /\A[a-z]{2,3}\z/ then lang
        end
      end

      def self.french_code(line, from)
        return "xno" if line.match?(/Anglo-Norman|Norman-French/i)
        return "fr" unless from

        if from < MIDDLE_FRENCH_FROM then "fro"
        elsif from < 1600 then "frm"
        else "fr"
        end
      end
      private_class_method :french_code

      def initialize(delay: DELAY, slice: SLICE, http: Nabu::ZipFetch.default_http,
                     timeout_backoff: TIMEOUT_BACKOFF)
        super()
        @delay = delay
        @slice = slice
        @timeout_backoff = timeout_backoff
        @http = http
      end

      # -- fetch -------------------------------------------------------------

      # +force+ is part of the fetch interface; nothing here ever deletes.
      def fetch(workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
        FileUtils.mkdir_p(workdir)
        census = write_list!(workdir)
        progress&.call("CELT list: #{census.size} text(s) composed before #{CUTOFF} with an XML master\n")
        crawl = text_crawl(workdir, progress: progress)
        report = crawl.slice!
        lines = report.lines
        lines.each { |line| progress&.call("#{line}\n") }
        abort_outage!(report) if report.outage_aborted?
        Nabu::FetchReport.new(sha: crawl_sha(workdir, crawl.ledger), fetched_at: Time.now,
                              notes: lines.join("; "))
      end

      def paced_crawls(workdir, progress: nil)
        { TEXT_CRAWL.name => text_crawl(workdir, progress: progress) }
      end

      # The crawl-list hook (PacedCrawl.seeds_census?): a crawl started on a
      # never-synced tree fetches the list first (one GET, defended as
      # #fetch defends it); a held list is left to the syncs.
      def ensure_crawl_census!(workdir, progress: nil)
        return nil if File.file?(list_path(workdir))

        FileUtils.mkdir_p(workdir)
        note = "list: #{write_list!(workdir).size} text(s) in scope"
        progress&.call("#{note}\n")
        note
      end

      # The texts lane: the held list's in-scope ids in list order, held =
      # texts/<id>.xml, one paced GET per id. Its one-time release runs with
      # the lane's next slice (+releases+ is the lane's own; the shared
      # engine conformance builds the lane without it).
      def text_crawl(workdir, progress: nil, releases: [SIBLING_DIR_RELEASE])
        Nabu::PacedCrawl::Engine.new(
          spec: TEXT_CRAWL.with(delay: @delay, slice: @slice, timeout_backoff: @timeout_backoff),
          dir: workdir, progress: progress,
          universe: -> { held_census(workdir).map(&:id) },
          held: ->(id) { File.file?(text_path(workdir, id)) },
          fetch_one: ->(id) { fetch_text!(workdir, id) },
          releases: releases
        )
      end

      # -- discover ----------------------------------------------------------

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        verdicts = held_scope(workdir)
        held_texts(workdir).each do |path|
          id = File.basename(path, ".xml")
          next unless verdict_for(verdicts, id, path) == :in

          yield Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{id}", path: File.expand_path(path),
                                      metadata: {})
        end
      end

      # Held texts left out by the scope rule (counted per reason), the HTML
      # renderings (a grain not taken), and strays.
      def discovery_skips(workdir)
        verdicts = held_scope(workdir)
        reasons = held_texts(workdir).filter_map do |path|
          verdict = verdict_for(verdicts, File.basename(path, ".xml"), path)
          verdict == :in ? nil : "#{File.basename(path)}: #{verdict}"
        end
        html = Dir.glob(File.join(workdir, HTML_DIRNAME, "**", "*")).select { |path| File.file?(path) }
        rule_notes = reasons + html.map { |path| "#{path.delete_prefix("#{workdir}/")}: html rendering (not taken)" }
        strays = stray_files(workdir)
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: rule_notes.size, unrecognized: strays.size,
                                          notes: rule_notes.sort + strays.map { |rel| "non-corpus file: #{rel}" })
      end

      # -- parse -------------------------------------------------------------

      def parse(document_ref)
        path = document_ref.path
        prepared = CeltTeiParser.prepare(read_bytes(path), path: path)
        result = CeltTeiParser.new.read(prepared, path: path)
        header = result.header
        envelope = self.class.envelope(header["creation"])
        id = File.basename(path, ".xml")
        language = document_language(result, header, envelope, id)
        build(result, urn: document_ref.id, path: path, language: language, envelope: envelope, id: id)
      end

      private

      def build(result, urn:, path:, language:, envelope:, id:)
        header = result.header
        document = Nabu::Document.new(urn: urn, language: language, title: header["title"] || id,
                                      canonical_path: path, metadata: metadata(header, envelope, id))
        result.units.each_with_index do |unit, sequence|
          code = passage_language(unit.annotations["lang"], header, envelope, language)
          document << Nabu::Passage.new(urn: "#{urn}:#{unit.citation}", language: code,
                                        text: Normalize.nfc(unit.text), annotations: unit.annotations,
                                        sequence: sequence)
        end
        raise ParseError, "#{path}: no text in <text><body>" if document.empty?

        document
      rescue ValidationError => e
        raise ParseError, "#{path}: #{e.message}"
      end

      # A passage's own @lang through the same map — except English inside
      # a text in another language: that is the editor's (a supplied title,
      # a subtitle), modern English, never dated by the text it sits in.
      def passage_language(lang, header, envelope, language)
        return language unless lang
        return "en" if lang == "en" && !%w[en enm].include?(language)

        self.class.language_code(lang, lang_usage: header["lang_usage"], envelope: envelope) || language
      end

      # The language carrying the most text; a body with no @lang falls back
      # to the id's letter (G Irish, L Latin, E English …).
      def document_language(result, header, envelope, id)
        weights = Hash.new(0)
        result.units.each { |unit| weights[unit.annotations["lang"]] += unit.text.length if unit.annotations["lang"] }
        lang = weights.max_by { |_, weight| weight }&.first || letter_lang(id)
        self.class.language_code(lang, lang_usage: header["lang_usage"], envelope: envelope) ||
          raise(ParseError, "#{id}: no language code for #{lang.inspect}")
      end

      LETTERS = { "G" => "ga", "L" => "la", "E" => "en", "F" => "fr", "C" => "ca", "O" => "oc", "S" => "es",
                  "I" => "it" }.freeze
      private_constant :LETTERS

      def letter_lang(id) = LETTERS.fetch(id[0].to_s, "ga")

      def metadata(header, envelope, id)
        creation = header["creation"] || {}
        {
          "celt_id" => header["celt_id"] || id,
          "title_original" => header["title_original"],
          "author" => header["authors"]&.join("; "),
          "authors" => header["authors"],
          "editors" => header["editors"],
          "availability" => header["availability"],
          "words" => header["words"]&.then { |words| words.match?(/\A\d+\z/) ? Integer(words, 10) : nil },
          "manuscripts" => header["manuscripts"],
          "source_edition" => header["source_edition"],
          "keywords" => header["keywords"],
          "lang_usage" => header["lang_usage"],
          "creation" => creation["text"],
          "translation_file" => header["sampling"].to_s[/separate file,? (T\d+[A-Z]?(?:-\d+)?)/, 1],
          "date" => envelope && { "not_before" => envelope.first, "not_after" => envelope.last,
                                  "class" => "composition", "raw" => creation["text"] }.compact
        }.reject { |_, value| value.nil? || value == [] }
      end

      # -- scope on disk -----------------------------------------------------------

      def held_scope(workdir)
        path = list_path(workdir)
        return nil unless File.file?(path)

        self.class.scope(self.class.listings(list_html(path)))
      end

      # Memoized per list file state: the lane asks for each id's url.
      def held_census(workdir)
        path = list_path(workdir)
        return [] unless File.file?(path)

        stamp = [path, File.mtime(path), File.size(path)]
        @held_census = [stamp, self.class.census(list_html(path))] unless @held_census&.first == stamp
        @held_census.last
      end

      # The held id's verdict: the list's, else the id rule alone (an id the
      # held list no longer names), then the header's date for texts the id
      # does not date.
      def verdict_for(verdicts, id, path)
        verdict = verdicts&.fetch(id, nil) || self.class.scope([Listing.new(id: id, url: path, heading: nil)])[id]
        return verdict unless verdict == :in

        envelope = header_envelope(path)
        envelope && envelope.first >= CUTOFF ? "composed-after-#{CUTOFF}" : :in
      end

      # The creation dates from the file's header alone (the first
      # HEADER_PEEK bytes), without the full parse.
      def header_envelope(path)
        head = SourceRead.binary_file(path) { |io| io.read(HEADER_PEEK) }.to_s
        head = head[0, (head.index("</teiHeader>") || head.size) + 12]
        creation = head.b.force_encoding(Encoding::ISO_8859_1).encode(Encoding::UTF_8)[%r{<creation>.*?</creation>}m]
        return nil unless creation

        self.class.envelope(
          "ranges" => creation.scan(%r{<dateRange\b([^>]*?)(?:/>|>(.*?)</dateRange>)}m).map do |attrs, text|
            { "from" => attrs[/\bfrom\s*=\s*"([^"]*)"/, 1], "to" => attrs[/\bto\s*=\s*"([^"]*)"/, 1],
              "text" => text.to_s.gsub(/<[^>]*>/, " ") }
          end,
          "dates" => creation.scan(%r{<date\b([^>]*)>(.*?)</date>}m).map do |attrs, text|
            attrs[/\bvalue\s*=\s*"([^"]*)"/, 1] || text
          end,
          "text" => creation.gsub(/<[^>]*>/, " ")
        )
      end

      def held_texts(workdir) = Dir.glob(File.join(workdir, TEXTS_DIRNAME, "*.xml"))

      def stray_files(workdir)
        files = [TEXTS_DIRNAME, MAP_DIRNAME].flat_map { |dir| Dir.glob(File.join(workdir, dir, "**", "*")) }
                                            .select { |path| File.file?(path) }
        files.reject { |path| expected_file?(path) }.map { |path| path.delete_prefix("#{workdir}/") }.sort
      end

      def expected_file?(path)
        path.include?("/#{ATTIC_DIRNAME}/") || File.basename(path).start_with?(".") ||
          path.match?(%r{/#{TEXTS_DIRNAME}/[A-Za-z0-9_-]+\.xml\z}) ||
          path.end_with?("/#{MAP_DIRNAME}/#{LIST_FILE}")
      end

      def read_bytes(path) = SourceRead.binary_file(path, &:read).to_s

      # The list page as served (UTF-8); a Latin-1 copy is read as Latin-1.
      def list_html(path)
        bytes = read_bytes(path)
        SourceRead.utf8(bytes, label: "#{SLUG} list")
      rescue Nabu::ParseError
        bytes.b.force_encoding(Encoding::ISO_8859_1).encode(Encoding::UTF_8)
      end

      # -- the requests ----------------------------------------------------------------

      def write_list!(workdir)
        response, = Nabu::RedirectFollow.get(LIST_URL, http: @http, error: Nabu::FetchError, headers: request_headers)
        body = response.body.to_s
        census = self.class.census(body)
        if census.empty?
          raise FetchError,
                "#{SLUG}: the list of published texts names no XML text — upstream shape changed"
        end

        store!(list_path(workdir), body, replace: true)
        census
      end

      def abort_outage!(report)
        ids = report.outage[:ids]
        raise FetchError, "#{SLUG} crawl aborted — upstream outage: #{ids.size} consecutive text(s) " \
                          "failed (#{ids.join(', ')}); nothing ledgered for the run, the next sync resumes here"
      end

      # One GET → an Outcome: :ok (a TEI file, stored byte for byte), :empty
      # (a 200 that is no TEI file), :denied (403/404/410), :timeout. A 404
      # at the listed url asks the sibling directory once, a pause later:
      # the list links some masters under texts/ that are served under
      # texts/xml/ (E560001-001 and ten more on 2026-12-25).
      def fetch_text!(workdir, id)
        url = held_census(workdir).find { |row| row.id == id }&.url
        raise FetchError, "#{SLUG}: #{id} is not in the held list" unless url

        response = get_text(url)
        if response.status == 404
          sleep(@delay) if @delay.positive?
          response = get_text(sibling_url(url))
        end
        return outcome(:denied, response) if DENIED_STATUSES.include?(response.status)

        body = response.body.to_s
        verdict = body.include?("<TEI.2") || body.include?("<TEI ") ? :ok : :empty
        store!(text_path(workdir, id), body) if verdict == :ok
        outcome(verdict, response)
      rescue Nabu::FetchError => e
        raise unless e.message.match?(TIMEOUT_PATTERN)

        Nabu::PacedCrawl::Outcome.new(status: :timeout, evidence: { body_head: Nabu::PacedCrawl.body_head(e.message) })
      end

      def get_text(url)
        Nabu::RedirectFollow.get(url, http: @http, error: Nabu::FetchError,
                                      accept: [200, *DENIED_STATUSES], headers: request_headers).first
      end

      def sibling_url(url)
        url.include?("/texts/xml/") ? url.sub("/texts/xml/", "/texts/") : url.sub("/texts/", "/texts/xml/")
      end

      def outcome(status, response)
        Nabu::PacedCrawl::Outcome.from_body(status, http_status: response.status, body: response.body)
      end

      def request_headers = { "User-Agent" => Nabu::WikiFetch::USER_AGENT }

      def store!(target, body, replace: false)
        return if !replace && File.file?(target)

        FileUtils.mkdir_p(File.dirname(target))
        File.binwrite("#{target}.tmp", body)
        File.rename("#{target}.tmp", target)
      end

      def list_path(workdir) = File.join(workdir, MAP_DIRNAME, LIST_FILE)

      def text_path(workdir, id) = File.join(workdir, TEXTS_DIRNAME, "#{id}.xml")

      def crawl_sha(workdir, ledger)
        listing = list_path(workdir)
        census = File.file?(listing) ? Digest::SHA256.file(listing).hexdigest : ""
        held = held_texts(workdir).map { |path| File.basename(path, ".xml") }.sort
        classes = LEDGER_CLASSES.map { |key| ledger.fetch(key, []).sort }
        Digest::SHA256.hexdigest(JSON.generate([census, held, *classes]))
      end
    end
  end
end
