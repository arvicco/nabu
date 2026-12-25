# frozen_string_literal: true

require "cgi"
require "digest"
require "fileutils"
require "json"

require_relative "../fetch/zip_fetch"
require_relative "../redirect_follow"
require_relative "../normalize"
require_relative "../paced_crawl"
require_relative "source_read"

module Nabu
  module Adapters
    # LANGAS — Lenguas generales de América del Sur (CNRS, from 2012): the
    # written record of the colonial "general languages" of South America —
    # Quechua, Guaraní and Tupi — from Domingo de Santo Tomás's Lexicon
    # (1560) to the proclamations of the wars of independence (1810–23).
    # Quechua: the Huarochirí manuscript (1608), the Third Council's
    # sermons (1585), Oré, Ávila, Avendaño, Espinosa Medrano, the
    # vocabularies of 1560, 1586 and González Holguín (1608), the Cotahuasi
    # letters; Guaraní: Ruiz de Montoya's Tesoro (1639) and the letters of
    # the mission towns' cabildos and caciques (1630–1813); Tupi: Thevet,
    # the Oxford manuscript (1591), Araújo's catechisms. Parser family
    # langas-json.
    #
    # == Upstream (read 2026-12-25)
    #
    # https://langas.cnrs.fr/ — an AngularJS front end over one PHP JSON
    # interface, script/langasAPI.php: ?corpus_count=1 (the corpora with
    # their record counts: guarani 81, quechua 31, tupi 6, aymara 0),
    # ?corpus=<id> (a corpus's record list), and per record
    # ?fiche_document=<id> (the catalogue record, 76 fields: titles, dates
    # of writing and issue, places, recipient, physical description,
    # transcribers), ?fiche_auteur=<id> (the author record: the principal
    # and other authors of the Amerindian and of the European version,
    # with century, office, religious status) and ?extraits=<id> (the
    # segments: text_paleo the paleographic transcription, text_translit
    # the normalised transliteration, text_transcri_ori the period
    # European-language version — "Versión original en español" — and
    # text_trad_mod the modern translation; any may be empty). Every
    # answer is prefixed by a PHP deprecation warning in HTML before the
    # JSON ({"data":[…]}), kept verbatim on disk. An unknown id answers
    # {"data":[]} with 200. robots.txt answers 404 (no rules); no terms of
    # use are stated.
    #
    # == Grains + reconciliation
    #
    # The corpus count and lists are the census (held under map/, never a
    # document). TAKEN: the record — its three answers held together under
    # docs/<id>/ (document.json, author.json, extracts.json); document =
    # record (urn:nabu:langas:<id>), passage = segment
    # (…:<id>:<numero_ordre>). Not taken: ?extrait=<segment id> (one
    # segment again, the same fields); script/search.php (a query
    # interface). The crawl reconciles held + ledgered against the
    # listings' 118 ids, and each listing against its count (a list
    # short of its count is refused as truncated). A record whose segments
    # carry text in neither the paleography nor the transliteration is
    # skipped by rule at discover and counted; a segment with neither
    # mints no passage (counted on the document).
    #
    # == Text and layers
    #
    # The passage text is the paleographic transcription (the documents'
    # own spelling); where a segment has none — the Huarochirí manuscript
    # and Oré are served only in the editors' normalised transliteration —
    # the transliteration is the text and the passage says so
    # (text_layer "transliteration"). Otherwise the transliteration rides
    # "transliteration", the period version "original_version" and the
    # modern translation "translation". Upstream's markup (<i>, <b>, <br />,
    # with closing tags served as "</i&gt>") and HTML entities leave the
    # text; C1 control characters (a Windows-1252 quote served as \u0092)
    # are decoded as Windows-1252 at this boundary.
    #
    # == Licence (read 2026-12-25)
    #
    # The site's sidebar on every page, verbatim: "Creative Commons
    # license" over the badge linking
    # https://creativecommons.org/licenses/by-nc-sa/2.0/fr/ → class nc;
    # the "Citar el corpus" page gives the citation per corpus.
    #
    # == fetch: the paced-crawl rail (architecture §19)
    #
    # One sync takes the census (1 + 4 GETs), then runs the "documents"
    # lane: per record not yet held, three GETs DELAY apart. 5 + 3 × 118 =
    # 359 requests at 2 s, about 12 minutes, one slice. The census is
    # strict (a list or count that is not JSON is a FetchError); a record's
    # answers are stored verbatim whatever they hold — only {"data":[]}
    # ledgers it empty — and whether a stored answer can be read is the
    # parser's question (repaired by the narrow rule below, or a
    # ParseError that quarantines that one document). A resumed sync asks
    # nothing of the records already held.
    class Langas < Nabu::Adapter
      SLUG = "langas"
      API_URL = "https://langas.cnrs.fr/script/langasAPI.php"
      COUNT_URL = "#{API_URL}?corpus_count=1".freeze
      CORPUS_URL = "#{API_URL}?corpus=%s".freeze
      RECORD_URLS = {
        "document.json" => "#{API_URL}?fiche_document=%s",
        "author.json" => "#{API_URL}?fiche_auteur=%s",
        "extracts.json" => "#{API_URL}?extraits=%s"
      }.freeze
      MAP_DIRNAME = "map"
      COUNT_FILE = "corpus-count.json"
      CORPUS_FILE = /\Acorpus-(\d+)\.json\z/
      DOCS_DIRNAME = "docs"
      HELD_FILE = "extracts.json"
      LEDGER_FILE = ".langas-crawl.json"
      URN_PREFIX = "urn:nabu:langas:"
      # The corpora's languages: Classical Quechua (the colonial written
      # language, ISO qwc), Guaraní (the macrolanguage anchor; its dated
      # colonial documents stage onto gn:old by date), Tupi (the Tupinambá
      # anchor — ISO retired tpw into tpn). The Aymara corpus is empty.
      LANGUAGES = { "quechua" => "qwc", "guarani" => "gn", "tupi" => "tpn", "aymara" => "aym" }.freeze
      # const: crawl politeness pause, not a corpus claim.
      DELAY = 2.0
      # The whole cone (118 records) in one slice.
      SLICE = 200
      TIMEOUT_ATTEMPTS = 3
      TIMEOUT_BACKOFF = 5.0
      OUTAGE_RUN = 3
      STUCK = "timeout-stuck"
      MAX_CORPORA = 20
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
      LISTED_ID = /"fiche_document_id":"(\d+)"/n
      PAYLOAD_START = '{"data"'
      NO_TEXT_NOTE = "skipped by rule"
      # Upstream's markup: the tags its editors use (closing tags served
      # as "</i&gt>"), stripped; any other angle-bracket text stays.
      MARKUP = %r{</?(?:i|b|u|em|strong|br|p|span|sup|sub|font|div|small)\b[^<>]*>}i
      BREAK = %r{<br\s*/?\s*(?:>|&gt;)}i
      C1 = /[\u0080-\u009f]/
      # The four person roles of the author record (the site's own legends).
      ROLES = {
        "amp" => "author", # Auteur principal de la version en langue amérindienne
        "eup" => "author_european_version", # Auteur principal de la version en langue européenne
        "amaut" => "co_author", # Autres auteurs de la version en langue indigène
        "euaut" => "co_author_european_version" # Autres auteurs de la version en langue européenne
      }.freeze
      PERSON_FIELDS = {
        "traitement" => "title", "nom" => "name", "alias_nom" => "alias", "prenom" => "first_name",
        "date_naissance" => "born", "date_deces" => "died", "date_activite_debut" => "active_from",
        "date_activite_fin" => "active_to", "siecle" => "century", "charge_label" => "office",
        "type_religieux_label" => "religious", "commentaire" => "comment"
      }.freeze
      # The author record's defaults that state nothing: office "aucun",
      # religious "Non".
      PERSON_DEFAULTS = { "office" => "aucun", "religious" => "Non" }.freeze
      UNNAMED = /\A(?:inconnu|an[óo]nimo)\z/i
      LAYERS = { "text_paleo" => "paleography", "text_translit" => "transliteration",
                 "text_transcri_ori" => "original_version", "text_trad_mod" => "translation" }.freeze
      TRANSCRIBERS = { "paleo" => "paleography", "translit" => "transliteration",
                       "trans_ori" => "original_version", "trad_mod" => "translation" }.freeze
      # Record fields not carried into metadata["record"]: internal ids and
      # the numeric codes whose labels ride beside them.
      RECORD_SKIP = %w[fiche_document_id fiche_auteur_id corpus_id type_document_id chercheur_id su_autorite
                       su_presentation_langue sl_materiel sl_source_principale ouv_original].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "LANGAS — Lenguas generales de América del Sur: colonial Quechua, Guaraní and Tupi (CNRS)",
        license: "CC BY-NC-SA 2.0 FR (class nc). The site's sidebar, verbatim (langas.cnrs.fr, read " \
                 "2026-12-25): \"Creative Commons license\" over the badge linking " \
                 "https://creativecommons.org/licenses/by-nc-sa/2.0/fr/. Citation, per the site's \"Citar el " \
                 "corpus\" page: \"LANGAS (2012-), Corpus diacrónico del quechua en línea (XVI-XIX).\" (and " \
                 "likewise del guarani, 2012-, del tupi, 2016-) http://www.langas.cnrs.fr",
        license_class: "nc",
        upstream_url: "https://langas.cnrs.fr/",
        parser_family: "langas-json",
        credit: "LANGAS (2012-), Corpora diacrónicos de Lenguas generales en línea (XVI-XIX), CNRS — " \
                "langas.cnrs.fr; each record names its transcribers"
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(label: "LANGAS corpus count", zip_url: COUNT_URL, metadata_url: nil,
                                            state_subdir: "", liveness_only: true)]
      end

      # Every record id the held listings name, corpus by corpus (by corpus
      # number), each in listing order. Read at the byte level: upstream's
      # sigla are cut by bytes in its database and a listing need not be
      # valid UTF-8.
      def self.listing_ids(workdir)
        Dir.glob(File.join(workdir, MAP_DIRNAME, "corpus-*.json"))
           .filter_map { |path| (n = File.basename(path)[CORPUS_FILE, 1]) && [Integer(n, 10), path] }
           .sort.flat_map { |_, path| SourceRead.binary_file(path, &:read).scan(LISTED_ID).flatten }.uniq
      end

      # Upstream defect (record 73, 2026-12-25): a string value carrying a
      # bare quotation mark — "su_titre_complet":""Alegoría del jaguarete y
      # del mba'e mymba miri", in DE LA DIFERENCIA…" — so the answer is not
      # JSON. The narrow repair, for a single-line payload only: inside a
      # string, a quotation mark closes it only when JSON structure follows
      # (":" ; "}" or "]" ; "," and then a field name and ":" or "{");
      # any other one is escaped. The repair stands only if the result
      # parses and every key of every record is still a field name
      # (identifier-shaped); else nil, and the record is quarantined.
      CLOSER = /\G\s*(?::|[}\]]|,\s*(?:"[A-Za-z_]\w*"\s*:|\{))/
      FIELD_NAME = /\A[A-Za-z_]\w*\z/
      # Every catalogue record serves three fields twice, with the same
      # value (sp_titre_complet, sp_date_ecriture, corpus_id).
      SERVED_TWICE = { allow_duplicate_key: true }.freeze

      def self.repair_bare_quotes(json)
        return nil if json.strip.include?("\n")

        out = +""
        inside = false
        repairs = 0
        index = 0
        while index < json.length
          char = json[index]
          if inside && char == "\\"
            out << json[index, 2]
            index += 2
            next
          elsif inside && char == '"' && !json.match?(CLOSER, index + 1)
            out << '\\"'
            repairs += 1
          else
            inside = !inside if char == '"'
            out << char
          end
          index += 1
        end
        return nil if repairs.zero?

        records = Array(JSON.parse(out, **SERVED_TWICE)["data"])
        records.all? { |r| r.is_a?(Hash) && r.keys.all? { |k| k.match?(FIELD_NAME) } } ? out : nil
      rescue JSON::ParserError
        nil
      end

      # The {"data": […]} array of a held or fetched record answer: strict
      # JSON, else the narrow repair above, else the parser's own error.
      def self.record_data(json)
        Array(JSON.parse(json, **SERVED_TWICE)["data"])
      rescue JSON::ParserError
        repaired = repair_bare_quotes(json) or raise
        Array(JSON.parse(repaired, **SERVED_TWICE)["data"])
      end

      def initialize(delay: DELAY, slice: SLICE, http: Nabu::ZipFetch.default_http,
                     timeout_backoff: TIMEOUT_BACKOFF, sleeper: ->(seconds) { sleep(seconds) })
        super()
        @delay = delay
        @slice = slice
        @timeout_backoff = timeout_backoff
        @http = http
        @sleeper = sleeper
      end

      # -- fetch -------------------------------------------------------------

      # +force+ is part of the fetch interface; nothing here ever deletes.
      def fetch(workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
        FileUtils.mkdir_p(workdir)
        census = take_census!(workdir)
        progress&.call("LANGAS census: #{census}\n")
        crawl = document_crawl(workdir, progress: progress)
        report = crawl.slice!
        lines = report.lines
        lines.each { |line| progress&.call("#{line}\n") }
        abort_outage!(report) if report.outage_aborted?
        Nabu::FetchReport.new(sha: crawl_sha(workdir, crawl.ledger), fetched_at: Time.now, notes: lines.join("; "))
      end

      def paced_crawls(workdir, progress: nil)
        { DOCUMENT_CRAWL.name => document_crawl(workdir, progress: progress) }
      end

      # The crawl-list hook (PacedCrawl.seeds_census?): a crawl started on
      # a never-synced tree takes the census first; a held one is left to
      # the syncs. The census note, or nil when it was held.
      def ensure_crawl_census!(workdir, progress: nil)
        return nil if File.file?(count_path(workdir))

        FileUtils.mkdir_p(workdir)
        note = "census: #{take_census!(workdir)}"
        progress&.call("#{note}\n")
        note
      end

      # The documents lane: the held listings' ids, held = docs/<id>/
      # extracts.json (written last of the three), three paced GETs per id.
      def document_crawl(workdir, progress: nil)
        Nabu::PacedCrawl::Engine.new(
          spec: DOCUMENT_CRAWL.with(delay: @delay, slice: @slice, timeout_backoff: @timeout_backoff),
          dir: workdir, progress: progress,
          universe: -> { self.class.listing_ids(workdir) },
          held: ->(id) { File.file?(record_path(workdir, id, HELD_FILE)) },
          fetch_one: ->(id) { fetch_record!(workdir, id) }
        )
      end

      # -- discover ----------------------------------------------------------

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        held_records(workdir).each do |id, dir|
          next if text_less?(dir)

          yield Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{id}",
                                      path: File.expand_path(File.join(dir, HELD_FILE)), metadata: { "record" => id })
        end
      end

      def discovery_skips(workdir)
        files = Dir.glob(File.join(workdir, "**", "*")).select { |path| File.file?(path) }
        strays = files.reject { |path| expected_file?(path) }.map { |path| path.delete_prefix("#{workdir}/") }.sort
        text_less = held_records(workdir).select { |_, dir| text_less?(dir) }.map { |id, _| id }
        notes = text_less.map do |id|
          "#{DOCS_DIRNAME}/#{id}: no segment carries text in the paleography or the transliteration (#{NO_TEXT_NOTE})"
        end
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: text_less.size, unrecognized: strays.size,
                                          notes: notes + strays.map { |rel| "non-corpus file: #{rel}" })
      end

      # -- parse -------------------------------------------------------------

      def parse(document_ref)
        dir = File.dirname(document_ref.path)
        record = payload(File.join(dir, "document.json"), severed: true).first || {}
        author = File.file?(File.join(dir, "author.json")) ? payload(File.join(dir, "author.json")).first || {} : {}
        segments = payload(document_ref.path).sort_by { |s| s["numero_ordre"].to_i }
        corpus = (record["corpus_langue"].to_s.strip.then { |c| c.empty? ? nil : c } ||
                  segments.first&.fetch("corpus_langue", nil)).to_s.strip
        language = LANGUAGES[corpus] or raise Nabu::ParseError,
                                              "#{SLUG}: #{document_ref.id}: unknown corpus #{corpus.inspect}"

        passages, census = passages_for(document_ref.id, segments, language)
        raise Nabu::ParseError, "#{SLUG}: #{document_ref.id} carries no text segment" if passages.empty?

        document = Nabu::Document.new(urn: document_ref.id, language: language, canonical_path: document_ref.path,
                                      title: title(record, segments) || document_ref.id,
                                      metadata: metadata_for(record, author, corpus, census))
        passages.each { |passage| document << passage }
        document
      rescue JSON::ParserError => e
        raise Nabu::ParseError, "#{SLUG}: #{document_ref.path}: not JSON — #{e.message}"
      end

      private

      # -- fetch internals ---------------------------------------------------

      # The count, then every corpus list it names; each list must hold its
      # count's records. Written only when the whole census is in hand.
      def take_census!(workdir)
        count_body = get!(COUNT_URL)
        corpora = data_of(count_body, "corpus count")
        raise FetchError, "#{SLUG}: the corpus count names no corpus — upstream shape changed" if corpora.empty?
        if corpora.size > MAX_CORPORA
          raise FetchError,
                "#{SLUG}: the corpus count names #{corpora.size} corpora — refusing"
        end

        lists = corpora.to_h do |corpus|
          id = Integer(corpus.fetch("id"), 10)
          @sleeper.call(@delay)
          body = get!(format(CORPUS_URL, id))
          listed = body.b.scan(LISTED_ID).flatten.uniq.size
          expected = Integer(corpus.fetch("cpt"), 10)
          unless listed == expected
            raise FetchError, "#{SLUG}: corpus #{id} (#{corpus['langue'].to_s.strip}) list is TRUNCATED: the " \
                              "count says #{expected}, the list names #{listed} — retry"
          end
          [id, body]
        end
        store!(count_path(workdir), count_body, replace: true)
        lists.each { |id, body| store!(File.join(workdir, MAP_DIRNAME, "corpus-#{id}.json"), body, replace: true) }
        "#{self.class.listing_ids(workdir).size} record(s) over #{lists.size} corpora"
      rescue KeyError, ArgumentError, TypeError => e
        raise FetchError, "#{SLUG}: the census answered an unexpected shape: #{e.message}"
      end

      def get!(url)
        response, = Nabu::RedirectFollow.get(url, http: @http, error: Nabu::FetchError, headers: request_headers)
        response.body.to_s
      end

      # The {"data": […]} array of a body (after upstream's PHP warning).
      def data_of(body, what)
        start = body.b.index(PAYLOAD_START.b) or raise FetchError, "#{SLUG}: the #{what} answered no JSON"
        Array(JSON.parse(body.b[start..].force_encoding(Encoding::UTF_8).scrub(""))["data"])
      rescue JSON::ParserError => e
        raise FetchError, "#{SLUG}: the #{what} is not JSON: #{e.message}"
      end

      def abort_outage!(report)
        ids = report.outage[:ids]
        raise FetchError, "#{SLUG} crawl aborted — upstream outage: #{ids.size} consecutive record(s) " \
                          "failed (#{ids.join(', ')}); nothing ledgered for the run, the next sync resumes here"
      end

      # One record → an Outcome: :ok (all three answers held), :empty (the
      # catalogue record or the segments answer {"data":[]}), :denied
      # (403/404), :unserved (a 200 with no JSON — a maintenance or error
      # page, no answer about the record), :timeout. A 5xx on one record is
      # raised and read by the engine as not served (PacedCrawl::UNSERVED);
      # any other failure stops the read.
      def fetch_record!(workdir, id)
        bodies = {}
        response = nil
        RECORD_URLS.each_with_index do |(file, url), index|
          @sleeper.call(@delay) if index.positive?
          response, = Nabu::RedirectFollow.get(format(url, id), http: @http, error: Nabu::FetchError,
                                                                accept: [200, *DENIED_STATUSES],
                                                                headers: request_headers)
          return outcome(:denied, response) if DENIED_STATUSES.include?(response.status)

          body = response.body.to_s
          return outcome(:unserved, response) unless body.b.include?(PAYLOAD_START.b)
          return outcome(:empty, response) if file != "author.json" && answers_no_data?(body)

          bodies[file] = body
        end
        bodies.each { |file, body| store!(record_path(workdir, id, file), body) }
        outcome(:ok, response)
      rescue Nabu::FetchError => e
        raise unless e.message.match?(TIMEOUT_PATTERN)

        Nabu::PacedCrawl::Outcome.new(status: :timeout, evidence: { body_head: Nabu::PacedCrawl.body_head(e.message) })
      end

      # Does a record answer hold {"data":[]}? A body that is not JSON
      # holds something: it is stored verbatim, and whether it can be read
      # is the parser's question (one record never aborts the crawl).
      def answers_no_data?(body)
        start = body.b.index(PAYLOAD_START.b)
        self.class.record_data(body.b[start..].force_encoding(Encoding::UTF_8).scrub("")).empty?
      rescue JSON::ParserError
        false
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

      def count_path(workdir) = File.join(workdir, MAP_DIRNAME, COUNT_FILE)

      def record_path(workdir, id, file) = File.join(workdir, DOCS_DIRNAME, id.to_s, file)

      # The crawl identity: the census bytes, the held records, the
      # ledgered classes.
      def crawl_sha(workdir, ledger)
        census = Dir.glob(File.join(workdir, MAP_DIRNAME, "*.json")).map { |path| Digest::SHA256.file(path).hexdigest }
        held = held_records(workdir).map(&:first)
        classes = LEDGER_CLASSES.map { |key| ledger.fetch(key, []).sort }
        Digest::SHA256.hexdigest(JSON.generate([census, held, *classes]))
      end

      # -- discover internals ------------------------------------------------

      # [[id, dir], …] by record number.
      def held_records(workdir)
        Dir.glob(File.join(workdir, DOCS_DIRNAME, "*", HELD_FILE))
           .map { |path| File.dirname(path) }
           .select { |dir| File.basename(dir).match?(/\A\d+\z/) }
           .map { |dir| [File.basename(dir), dir] }
           .sort_by { |id, _| Integer(id, 10) }
      end

      def text_less?(dir)
        payload(File.join(dir, HELD_FILE)).none? { |segment| segment_text(segment) }
      rescue Nabu::ParseError, JSON::ParserError
        false
      end

      def expected_file?(path)
        name = File.basename(path)
        path.include?("/#{ATTIC_DIRNAME}/") || name.start_with?(".") || name.casecmp("readme.md").zero? ||
          path.match?(%r{/#{DOCS_DIRNAME}/\d+/(?:document|author|extracts)\.json\z}) ||
          path.match?(%r{/#{MAP_DIRNAME}/(?:#{Regexp.escape(COUNT_FILE)}|corpus-\d+\.json)\z})
      end

      # -- parse internals ---------------------------------------------------

      # The data array of a held answer. +severed+: the catalogue record
      # carries upstream's siglum cut by bytes ("[q_Ore\xC3_1598_Symb]"), so
      # its invalid bytes are dropped; every other answer must be valid
      # UTF-8 (a ParseError otherwise).
      def payload(path, severed: false)
        bytes = SourceRead.binary_file(path, &:read)
        start = bytes.index(PAYLOAD_START.b) or raise Nabu::ParseError, "#{SLUG}: #{path} holds no JSON"
        json = bytes[start..]
        text = if severed
                 json.force_encoding(Encoding::UTF_8).scrub("")
               else
                 SourceRead.utf8(json,
                                 label: "#{SLUG}: #{path}")
               end
        self.class.record_data(text)
      end

      # Upstream HTML → plain text: markup out (a break is a space),
      # entities decoded, C1 controls read as Windows-1252, NFC.
      def clean(value)
        text = value.to_s.gsub(BREAK, " ").gsub(MARKUP, "")
        text = CGI.unescapeHTML(text).gsub(C1) { |char| from_windows1252(char) }
        Nabu::Normalize.nfc(text.gsub(/[[:space:]]+/, " ").strip)
      end

      def from_windows1252(char)
        [char.ord].pack("C").force_encoding(Encoding::Windows_1252).encode(Encoding::UTF_8)
      rescue EncodingError
        char
      end

      def present(value) = clean(value).then { |text| text.match?(/\p{L}|\p{N}/) ? text : nil }

      # [text, layer] — the paleography, else the transliteration; nil when
      # the segment has neither.
      def segment_text(segment)
        if (paleo = present(segment["text_paleo"]))
          [paleo, "paleography"]
        elsif (translit = present(segment["text_translit"]))
          [translit, "transliteration"]
        end
      end

      # [passages, census] — census: the segments carrying each layer, the
      # passages by their text's layer, the segments without text.
      def passages_for(urn, segments, language)
        census = { layers: Hash.new(0), text_layers: Hash.new(0), skipped: 0 }
        seen = Hash.new(0)
        passages = []
        segments.each do |segment|
          LAYERS.each { |field, name| census[:layers][name] += 1 if present(segment[field]) }
          text, layer = segment_text(segment)
          if text.nil?
            census[:skipped] += 1
            next
          end
          census[:text_layers][layer] += 1
          base = segment["numero_ordre"].to_s.strip
          base = segment["extrait_id"].to_s if base.empty?
          occurrence = (seen[base] += 1)
          tail = occurrence > 1 ? "#{base}##{occurrence}" : base
          annotations = {
            "segment" => base, "text_layer" => layer == "paleography" ? nil : layer,
            "transliteration" => layer == "paleography" ? present(segment["text_translit"]) : nil,
            "original_version" => present(segment["text_transcri_ori"]),
            "translation" => present(segment["text_trad_mod"])
          }.compact
          passages << Nabu::Passage.new(urn: "#{urn}:#{tail}", language: language, text: text,
                                        sequence: passages.size, annotations: annotations)
        end
        [passages, census]
      end

      def title(record, segments)
        present(record["sp_titre_court"]) || present(segments.first&.fetch("sp_titre_court", nil)) ||
          present(record["su_titre_complet"])
      end

      def metadata_for(record, author, corpus, census)
        persons = persons(author)
        lead = persons.find { |p| p["role"] == "author" }
        author_name = lead && [lead["name"], lead["first_name"]].compact.grep_v(UNNAMED).join(", ")
        author_name = nil if author_name.to_s.empty?
        label = present(record["old_auteur"])
        doc_type = present(record["type_document_id_label"])
        {
          "langas_id" => record["fiche_document_id"],
          "ref" => present(record["Ref"]),
          "corpus" => corpus,
          "title_full" => present(record["su_titre_complet"]) || present(record["sp_titre_complet"]),
          "author" => author_name,
          "author_label" => label && label != author_name && !label.match?(UNNAMED) ? label : nil,
          "persons" => persons.empty? ? nil : persons,
          "recipient" => present(record["sp_destinaire"]),
          "destination" => present(record["sp_destination"]),
          "place" => present(record["sp_lieu_ecriture"]) || present(record["sp_lieu_emission"]),
          "pub_place" => present(record["sp_lieu_publication"]),
          "publisher" => present(record["sp_editeur"]),
          "date" => date(record),
          "date_issued" => present(record["sp_date_emission"]),
          "date_published" => present(record["sp_date_publication"]),
          "doc_type" => doc_type,
          "theme" => present(record["old_type_document"]),
          "comment" => present(record["sp_commentaire"]),
          "transcribers" => transcribers(record),
          "record" => record_fields(record),
          "text_layer" => text_layer(census[:text_layers]),
          "layers" => census[:layers].empty? ? nil : census[:layers].to_h,
          "segments_without_text" => census[:skipped].positive? ? census[:skipped] : nil,
          "facets" => doc_type ? { "genre" => { "value" => doc_type } } : nil
        }.compact
      end

      # The record's dating: the year of writing (sp_date_ecriture), else
      # the year of the date of issue or of publication; raw = the date of
      # issue when it is stated ("1753.07.20"), else the year field. A
      # "YYYY-YYYY" span is an envelope; anything else mints none.
      def date(record)
        candidates = %w[sp_date_ecriture sp_date_emission sp_date_publication].filter_map { |key| present(record[key]) }
        bounds = candidates.lazy.map { |value| year_bounds(value) }.find(&:itself) or return nil
        raw = present(record["sp_date_emission"]) || candidates.first
        { "not_before" => bounds.first, "not_after" => bounds.last, "raw" => raw }
      end

      def year_bounds(value)
        case value
        when %r{\A(\d{4})(?:[.\-/]\d{1,2}(?:[.\-/]\d{1,2})?)?\z} then [Integer(::Regexp.last_match(1), 10)] * 2
        when /\A(\d{4})\s*[-–]\s*(\d{4})\z/ then [Integer(::Regexp.last_match(1), 10),
                                                  Integer(::Regexp.last_match(2), 10)]
        end
      end

      def persons(author)
        ROLES.filter_map do |prefix, role|
          fields = PERSON_FIELDS.to_h { |field, key| [key, present(author["#{prefix}_#{field}"])] }.compact
          next unless fields["name"]

          PERSON_DEFAULTS.each { |key, default| fields.delete(key) if fields[key] == default }
          { "role" => role }.merge(fields)
        end
      end

      def transcribers(record)
        out = TRANSCRIBERS.to_h { |suffix, layer| [layer, transcriber(record, suffix)] }
        out.reject! { |_, value| value.empty? }
        out.empty? ? nil : out
      end

      def transcriber(record, suffix)
        { "by" => present(record["tl_responsable_#{suffix}"]), "date" => present(record["tl_date_#{suffix}"]),
          "bibliography" => present(record["tl_biblio_#{suffix}"]),
          "comment" => present(record["tl_commentaire_#{suffix}"]) }.compact
      end

      def record_fields(record)
        fields = record.except(*RECORD_SKIP).transform_values { |value| present(value) }.compact
        fields.empty? ? nil : fields
      end

      # The layer the passages' text comes from: one name, or "mixed".
      def text_layer(text_layers)
        text_layers.size == 1 ? text_layers.keys.first : "mixed"
      end
    end
  end
end
