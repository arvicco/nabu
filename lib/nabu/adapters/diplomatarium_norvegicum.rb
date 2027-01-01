# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"

require_relative "diplomatarium_norvegicum_parser"
require_relative "../fetch/zip_fetch"
require_relative "../redirect_follow"
require_relative "../paced_crawl"
require_relative "source_read"

module Nabu
  module Adapters
    # Diplomatarium Norvegicum — the charters and letters of medieval Norway
    # and of Norway's dealings abroad, 991–1590 (with a few later copies to
    # 1727), as printed in the 23 volumes of the series (Christiania/Oslo
    # 1847–2011) and keyed from the print by the Dokumentasjonsprosjektet,
    # University of Oslo. Latin, Old and Middle Norwegian, Danish, Swedish,
    # Middle Low German, German and a few English letters. Parser family
    # dipnorv-html.
    #
    # == Upstream (read 2027-01-01)
    #
    # https://www.dokpro.uio.no/dipl_norv/diplom_felt.html is the search
    # form ("bind I-XXIII … rundt 20000 brev og dokumenter fra perioden
    # 1050 til 1590"). Two answers are read:
    #
    # * the quick list of a volume, diplom_soek.cgi?s=n&BIND=<n>&
    #   konkordanse_streng=hurtigliste — "Det er funnet N brev." and one row
    #   per letter (volume, number, date, place, the letter link). Volumes
    #   1–23 list 1,123 … 555 letters, 19,113 in all; volume 24 answers
    #   "Det er funnet 0 brev." (the walk's end).
    # * the letter, diplom_vise_tekst.cgi?b=<id>&s=n — one letter per page
    #   (DiplomatariumNorvegicumParser). The ids run 1–19,114 in print
    #   order; 13176 is not in any list and answers the bare page head (no
    #   letter). UTF-8, Old Norse letters as characters (þ ð æ ø œ),
    #   the odd one as a numeric entity (&#585;).
    #
    # No licence or terms are stated on the site. The answers carry the
    # University of Oslo's site-wide headers "tdm-reservation: 1",
    # "content-signal: ai-train=no, search=yes, ai-input=yes" and
    # "x-robots-tag: noai, noml" (read 2027-01-01); a plain GET with the
    # library's User-Agent is answered 200 at one request a second.
    #
    # == Grains + reconciliation (2027-01-01)
    #
    # Taken: the letter (document = letter, urn:nabu:diplomatarium-
    # norvegicum:<volume>:<number>, the series' own citation "DN III 710";
    # a number with a letter suffix keeps it, "587. a" → 587a). Passage =
    # the letter's text on one printed page, …:<volume>:<number>:s<page>,
    # its printed lines joined by line breaks. Held as census, never
    # documents: the 23 volume lists (map/volume-NN.html). Rejected: the
    # search answers and the KWIC concordance (derived from the same
    # letters), the Regesta Norvegica database beside it (the modern regest
    # series, no letter text), the facsimile links (Digitalarkivet images),
    # and the bare page an id without a letter answers — skipped by rule
    # where one is held. Count: 23 lists × their rows = 19,113 letters =
    # the upstream lists' own "Det er funnet" totals; ids 1–19,114 less the
    # one empty id 13176.
    #
    # == Editorial matter (the seventy-year line)
    #
    # Each letter page carries, beside the letter, the volume editors' own
    # Norwegian (Dano-Norwegian in the older volumes) regest (Sammendrag),
    # witness note (Kilde), dorse and seal notes (Tillegg) and footnotes.
    # Volumes I–XX (1847–1915) were edited by C. C. A. Lange (d. 1861),
    # C. R. Unger (d. 1897), H. J. Huitfeldt-Kaas (d. 1905), G. Storm
    # (d. 1903), A. Bugge (d. 1929), Chr. Brinchmann (d. 1940) and
    # O. Kolsrud (d. 1945), all dead more than seventy years: their
    # editorial matter rides the document's metadata as labelled parts
    # (regest, source_note, addendum, footnotes), never mixed into the
    # letter's passages. Volumes XXI (1970–76, H. Magerøy, d. 1994), XXII
    # (1990–95, F. L. Næshagen) and XXIII (2011, T. Ulset) are the work of
    # editors dead less than seventy years or living: their editorial
    # matter is left out, and those letters carry their text, date and
    # place only (EDITORIAL_FREE_VOLUMES).
    #
    # == Language (the adapter's reading, declared)
    #
    # Upstream states no language per letter. The parser reads the letter
    # text's family off its function words (language_family): Latin → lat,
    # Middle Low German → gml, the German chancery letters → de, English →
    # enm to 1500 and en after, and the Nordic vernacular → no (Old and
    # Middle Norwegian, staged by the registry's date bands) for letters
    # dated to 1525 or undated, da for those dated wholly after 1525 (the
    # written Norwegian of the Reformation era is the Danish norm, the no:mid
    # note). Danish and Swedish letters before 1526 are not told apart from
    # the Norwegian ones and sit under no — coarse, and declared; a letter
    # whose text carries too few marker words is und.
    #
    # == fetch: the paced-crawl rail (architecture §19)
    #
    # Each sync reads the volume lists (volume 1 upward until a list names
    # no letter: 24 GETs) into map/, then runs the one "letters" lane: one
    # paced GET per listed letter not yet held, letters/<VV>/<id>.html.
    # A full read is 24 + 19,113 = 19,137 requests at DELAY (one second)
    # ≈ 5.3 hours; SLICE is one hour of it.
    class DiplomatariumNorvegicum < Nabu::Adapter
      SLUG = "diplomatarium-norvegicum"
      HOST = "https://www.dokpro.uio.no"
      FORM_URL = "#{HOST}/dipl_norv/diplom_felt.html".freeze
      LIST_URL = "#{HOST}/cgi-bin/middelalder/diplom_soek.cgi?s=n&BIND=%d&konkordanse_streng=hurtigliste" \
                 "&med_sted=on&med_dato=on&sort_bindnr=1&sort_brevnr=2".freeze
      LETTER_URL = "#{HOST}/cgi-bin/middelalder/diplom_vise_tekst.cgi?b=%s&s=n".freeze
      MAP_DIRNAME = "map"
      LETTERS_DIRNAME = "letters"
      LEDGER_FILE = ".diplomatarium-norvegicum-crawl.json"
      URN_PREFIX = "urn:nabu:diplomatarium-norvegicum:"
      # const: the volume walk's ceiling — the series has 23; a list past
      # it that still names letters is a new volume, read up to here.
      MAX_VOLUMES = 40
      # const: the volumes whose editors are all dead more than seventy
      # years (I–XX, 1847–1915; the class comment names them and their
      # years). Their regests, notes and footnotes ride the metadata.
      EDITORIAL_FREE_VOLUMES = (1..20)
      # census: 19,137, 2027-01-01, the requests of a full read — 24 volume
      # lists (23 and the empty 24th) and 19,113 letters.
      FETCH_REQUESTS = 24 + 19_113
      ROMAN = %w[0 I II III IV V VI VII VIII IX X XI XII XIII XIV XV XVI XVII XVIII XIX XX XXI XXII XXIII XXIV
                 XXV XXVI XXVII XXVIII XXIX XXX XXXI XXXII XXXIII XXXIV XXXV XXXVI XXXVII XXXVIII XXXIX
                 XL].freeze
      # const: the year after which a Nordic-vernacular letter is Danish —
      # the registry's no:mid band ends at 1525.
      DANISH_AFTER = 1525
      # const: the last year an English letter is Middle English (the
      # registry's en:early opens at 1500).
      MIDDLE_ENGLISH_UNTIL = 1500
      FAMILY_LANGUAGES = { "lat" => "lat", "gml" => "gml", "gmh" => "de", "und" => "und" }.freeze
      LANGUAGE_BASIS = "read by the adapter from the letter text's function words (upstream states no " \
                       "language); Nordic vernacular letters to 1525 are no, after it da"
      EDITORIAL_OMITTED = "the regest, witness note, dorse notes and footnotes of volumes XXI–XXIII " \
                          "(1970–2011) are the work of editors dead less than seventy years and are " \
                          "left out"
      # Value errors raised while a letter is built: its ParseError.
      VALUE_ERRORS = [ArgumentError, RangeError, TypeError, IndexError].freeze

      # const: crawl politeness pause, one request a second.
      DELAY = 1.0
      # Requests per sync: one hour at DELAY.
      SLICE = 3600
      TIMEOUT_ATTEMPTS = 3
      TIMEOUT_BACKOFF = 10.0
      OUTAGE_RUN = 3
      DENIED_STATUSES = [403, 404, 410].freeze
      RATE_LIMITED = 429
      LETTER_CRAWL = Nabu::PacedCrawl::Spec.new(
        name: "letters", ledger_file: LEDGER_FILE,
        classes: { denied: "denied", empty: "no-letter", timeout: "timeout-stuck" },
        delay: DELAY, slice: SLICE, timeout_attempts: TIMEOUT_ATTEMPTS, timeout_backoff: TIMEOUT_BACKOFF,
        outage_statuses: [:timeout], outage_run: OUTAGE_RUN,
        schedule: Nabu::PacedCrawl::Schedule.new(cadence: :per_phase, slices_per_phase: 6, stop_after_zero_slices: 3)
      )
      LEDGER_CLASSES = LETTER_CRAWL.class_names.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Diplomatarium Norvegicum — the medieval Norwegian charters and letters, volumes I–XXIII",
        license: "No licence or terms stated (read 2027-01-01). The letters are medieval texts as printed in " \
                 "Diplomatarium Norvegicum I–XXIII (Christiania/Oslo 1847–2011); the keyed text is the " \
                 "Dokumentasjonsprosjektet's, University of Oslo, credited. The editorial regests and notes " \
                 "are carried only for volumes I–XX, whose editors died before 1946",
        license_class: "attribution",
        upstream_url: FORM_URL,
        parser_family: "dipnorv-html",
        credit: "Diplomatarium Norvegicum I–XXIII, ed. C. C. A. Lange, C. R. Unger, H. J. Huitfeldt-Kaas, " \
                "G. Storm, A. Bugge, Chr. Brinchmann, O. Kolsrud, H. Magerøy, F. L. Næshagen and T. Ulset " \
                "(Christiania/Oslo 1847–2011); electronic text by the Dokumentasjonsprosjektet, University " \
                "of Oslo (dokpro.uio.no)"
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(label: "Diplomatarium Norvegicum search form", zip_url: FORM_URL,
                                            metadata_url: nil, state_subdir: "", liveness_only: true)]
      end

      # The whole read's requests and pace (Ops::LongRuns.sync_price).
      def self.fetch_declaration = { requests: FETCH_REQUESTS, delay: DELAY }

      # A printed letter number as a URN segment: "587. a" → "587a",
      # "1083_2" stays.
      def self.number_key(number) = number.to_s.downcase.gsub(/[^0-9a-z_]/, "")

      # The printed text's search form (conventions §9): a line-end hyphen
      # joins the word's halves, every other line break reads as a space.
      def self.search_source(text) = text.gsub("-\n", "").tr("\n", " ")

      # The document language of a letter: its text's family (the parser's
      # function-word reading), the Nordic and English ones split by date.
      def self.language(family, years)
        case family
        when "nordic" then years && years[0] > DANISH_AFTER ? "da" : "no"
        when "en" then years && years[0] > MIDDLE_ENGLISH_UNTIL ? "en" : "enm"
        else FAMILY_LANGUAGES.fetch(family)
        end
      end

      def initialize(delay: DELAY, slice: SLICE, http: Nabu::ZipFetch.default_http,
                     timeout_backoff: TIMEOUT_BACKOFF, sleeper: ->(seconds) { sleep(seconds) })
        super()
        @delay = delay
        @slice = slice
        @http = http
        @timeout_backoff = timeout_backoff
        @sleeper = sleeper
      end

      # -- fetch -------------------------------------------------------------

      # +force+ is part of the fetch interface; nothing here ever deletes.
      def fetch(workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
        FileUtils.mkdir_p(workdir)
        lists = refresh_lists!(workdir)
        progress&.call("Diplomatarium Norvegicum lists: #{lists.size} volume(s), " \
                       "#{lists.sum { |list| list.rows.size }} letter(s)\n")
        crawl = letter_crawl(workdir, progress: progress)
        report = crawl.slice!
        lines = report.lines
        lines.each { |line| progress&.call("#{line}\n") }
        abort_outage!(report) if report.outage_aborted?
        Nabu::FetchReport.new(sha: crawl_sha(workdir, crawl.ledger), fetched_at: Time.now, notes: lines.join("; "))
      end

      def paced_crawls(workdir, progress: nil)
        { LETTER_CRAWL.name => letter_crawl(workdir, progress: progress) }
      end

      # The crawl-list hook (PacedCrawl.seeds_census?): a crawl started on a
      # tree holding no volume list reads the lists first (24 GETs, DELAY
      # apart); held lists are left to the syncs.
      def ensure_crawl_census!(workdir, progress: nil)
        return nil unless held_lists(workdir).empty?

        FileUtils.mkdir_p(workdir)
        lists = refresh_lists!(workdir)
        note = "volume lists: #{lists.size} volume(s), #{lists.sum { |list| list.rows.size }} letter(s)"
        progress&.call("#{note}\n")
        note
      end

      # The letters lane: the held lists' letters in volume and list order,
      # each as "<VV>/<id>" (its path under letters/), one paced GET each.
      def letter_crawl(workdir, progress: nil)
        Nabu::PacedCrawl::Engine.new(
          spec: LETTER_CRAWL.with(delay: @delay, slice: @slice, timeout_backoff: @timeout_backoff),
          dir: workdir, progress: progress,
          universe: -> { listed_rows(workdir).map { |row| crawl_id(row) } },
          held: ->(id) { File.file?(letter_path(workdir, id)) },
          fetch_one: ->(id) { fetch_letter!(workdir, id) }
        )
      end

      # -- discover ----------------------------------------------------------

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        listed_rows(workdir).each do |row|
          path = letter_path(workdir, crawl_id(row))
          next unless File.file?(path) && DiplomatariumNorvegicumParser.letter?(read(path))

          block.call(ref_for(row, path))
        end
      end

      def discovery_skips(workdir)
        listed = listed_rows(workdir).to_h { |row| [crawl_id(row), row] }
        notes = []
        unrecognized = 0
        Dir.glob(File.join(workdir, LETTERS_DIRNAME, "**", "*")).each do |path|
          next unless File.file?(path)

          rel = path.delete_prefix("#{File.join(workdir, LETTERS_DIRNAME)}/")
          id = rel.delete_suffix(".html")
          if !DiplomatariumNorvegicumParser.letter?(read(path))
            notes << "no letter: #{LETTERS_DIRNAME}/#{rel} — the bare page head upstream answers for an id " \
                     "without a letter"
          elsif !listed.key?(id)
            unrecognized += 1
            notes << "letter page not in any volume list: #{LETTERS_DIRNAME}/#{rel}"
          end
        end
        map_notes = held_list_paths(workdir).filter_map do |path|
          next unless DiplomatariumNorvegicumParser.listing(read(path)).rows.empty?

          "empty list: #{MAP_DIRNAME}/#{File.basename(path)} — a volume list naming no letter (the walk's end)"
        end
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: notes.size - unrecognized + map_notes.size,
                                          unrecognized: unrecognized, notes: notes + map_notes)
      end

      # -- parse -------------------------------------------------------------

      def parse(document_ref)
        letter = DiplomatariumNorvegicumParser.letter(read(document_ref.path)) or
          raise ParseError, "#{document_ref.path}: the page carries no letter"
        text = letter.pages.flat_map(&:lines).join("\n")
        years = DiplomatariumNorvegicumParser.year_envelope(letter.date)
        language = self.class.language(DiplomatariumNorvegicumParser.language_family(text), years)
        meta = metadata(document_ref, letter, years)
        document = Nabu::Document.new(urn: document_ref.id, language: language, title: title(letter, meta),
                                      canonical_path: document_ref.path, metadata: meta)
        letter.pages.each { |page| append(document, page, language) }
        raise ParseError, "#{document_ref.path}: the letter has no text line" if document.empty?

        document
      rescue Nabu::ValidationError => e
        raise ParseError, "#{document_ref.path}: #{e.message}"
      rescue *VALUE_ERRORS => e
        raise ParseError, "#{document_ref.path}: #{e.class}: #{e.message}"
      end

      # The wider sample's hook (PacedCrawl::Sample): the letters +fresh+
      # files (the pages a sample just stored) are, as the refs a load builds.
      def sample_refs(workdir, fresh)
        wanted = fresh.to_set { |path| File.expand_path(path) }
        listed_rows(workdir).filter_map do |row|
          path = File.expand_path(letter_path(workdir, crawl_id(row)))
          ref_for(row, path) if wanted.include?(path)
        end
      end

      private

      def ref_for(row, path)
        Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{row.volume}:#{self.class.number_key(row.number)}",
                              path: File.expand_path(path), metadata: { "letter_id" => row.id })
      end

      def append(document, page, language)
        text = page.lines.join("\n")
        urn = "#{document.urn}:s#{page.page}"
        document << Nabu::Passage.new(
          urn: urn, language: language, text: text,
          text_normalized: Normalize.passage_form(self.class.search_source(text), language: language, urn: urn),
          annotations: { "page" => page.page, "lines" => page.lines.size }, sequence: document.size
        )
      end

      def metadata(document_ref, letter, years)
        place, inferred = DiplomatariumNorvegicumParser.place(letter.place)
        id = document_ref.metadata.fetch("letter_id")
        {
          "volume" => letter.volume, "volume_roman" => ROMAN.fetch(letter.volume), "number" => letter.number,
          "page" => letter.page, "letter_id" => id, "date_line" => letter.date,
          "date" => years && { "not_before" => years[0], "not_after" => years[1], "raw" => letter.date },
          "place_line" => letter.place, "place" => place, "place_inferred" => inferred || nil,
          "language_basis" => LANGUAGE_BASIS,
          "permalink" => format(LETTER_URL, id)
        }.merge(editorial(letter)).compact
      end

      # The editors' matter for volumes I–XX; a note that it is left out
      # for XXI–XXIII (the seventy-year line, class comment).
      def editorial(letter)
        return { "editorial_matter" => EDITORIAL_OMITTED } unless EDITORIAL_FREE_VOLUMES.cover?(letter.volume)

        { "regest" => letter.regest, "source_note" => letter.source_note, "addendum" => letter.addendum,
          "footnotes" => (letter.footnotes.empty? ? nil : letter.footnotes) }
      end

      def title(letter, meta)
        detail = [letter.date, meta["place"]].compact.map { |part| part.sub(/\.\z/, "") }.join(", ")
        base = "Diplomatarium Norvegicum #{meta['volume_roman']} #{letter.number.to_s.sub(/\.\z/, '')}"
        detail.empty? ? base : "#{base} (#{detail})"
      end

      # -- fetch internals ---------------------------------------------------

      # Volume lists 1, 2, … until one names no letter (or MAX_VOLUMES),
      # each stored over its old copy; the empty one is not stored.
      def refresh_lists!(workdir)
        lists = []
        (1..MAX_VOLUMES).each do |volume|
          pause unless volume == 1
          body = get_page(format(LIST_URL, volume))
          list = DiplomatariumNorvegicumParser.listing(body)
          break if list.rows.empty?

          store!(list_path(workdir, volume), body, replace: true)
          lists << list
        end
        raise FetchError, "#{SLUG}: volume 1's list names no letter — upstream shape changed" if lists.empty?

        lists
      end

      def get_page(url)
        response, = Nabu::RedirectFollow.get(url, http: @http, error: Nabu::FetchError, headers: request_headers)
        response.body.to_s
      end

      def pause = @delay.positive? && @sleeper.call(@delay)

      # One GET → an Outcome: :ok (a letter page, stored), :empty (the bare
      # page head of an id without a letter), :denied (403/404/410),
      # :timeout; a 429 is the clean stop.
      def fetch_letter!(workdir, id)
        response, = Nabu::RedirectFollow.get(format(LETTER_URL, id.split("/").last), http: @http,
                                                                                     error: Nabu::FetchError,
                                                                                     accept: [200, *DENIED_STATUSES,
                                                                                              RATE_LIMITED],
                                                                                     headers: request_headers)
        return rate_limited(response) if response.status == RATE_LIMITED
        return outcome(:denied, response) if DENIED_STATUSES.include?(response.status)

        body = response.body.to_s
        return outcome(:empty, response) unless DiplomatariumNorvegicumParser.letter?(body)

        store!(letter_path(workdir, id), body)
        outcome(:ok, response)
      rescue Nabu::FetchError => e
        Nabu::PacedCrawl.timeout_outcome(e)
      end

      def rate_limited(response)
        Nabu::PacedCrawl::Outcome.halt(reason: "HTTP 429 (rate limited)",
                                       evidence: { http_status: response.status,
                                                   retry_after: response.headers["retry-after"] }.compact)
      end

      def outcome(status, response)
        Nabu::PacedCrawl::Outcome.from_body(status, http_status: response.status, body: response.body)
      end

      def abort_outage!(report)
        ids = report.outage[:ids]
        raise FetchError, "#{SLUG} crawl aborted — upstream outage: #{ids.size} consecutive letter(s) failed " \
                          "(#{ids.join(', ')}); the next sync resumes here"
      end

      def request_headers = { "User-Agent" => Nabu::WikiFetch::USER_AGENT }

      def store!(target, body, replace: false)
        return if !replace && File.file?(target)

        FileUtils.mkdir_p(File.dirname(target))
        File.binwrite("#{target}.tmp", body)
        File.rename("#{target}.tmp", target)
      end

      def crawl_sha(workdir, ledger)
        lists = held_list_paths(workdir).map { |path| Digest::SHA256.file(path).hexdigest }
        held = Dir.glob(File.join(workdir, LETTERS_DIRNAME, "*", "*.html")).map do |path|
          path.delete_prefix(workdir)
        end.sort
        classes = LEDGER_CLASSES.map { |key| ledger.fetch(key, []).sort }
        Digest::SHA256.hexdigest(JSON.generate([lists, held, *classes]))
      end

      # -- the held tree -----------------------------------------------------

      def held_list_paths(workdir) = Dir.glob(File.join(workdir, MAP_DIRNAME, "volume-*.html"))

      def held_lists(workdir)
        held_list_paths(workdir).map do |path|
          DiplomatariumNorvegicumParser.listing(read(path))
        end
      end

      def listed_rows(workdir) = held_lists(workdir).flat_map(&:rows)

      def crawl_id(row) = format("%<volume>02d/%<id>s", volume: row.volume, id: row.id)

      def list_path(workdir, volume) = File.join(workdir, MAP_DIRNAME, format("volume-%02d.html", volume))

      def letter_path(workdir, id) = File.join(workdir, LETTERS_DIRNAME, "#{id}.html")

      def read(path) = SourceRead.utf8_file(path, label: SLUG)
    end
  end
end
