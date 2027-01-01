# frozen_string_literal: true

require "digest"
require "fileutils"
require "uri"

require_relative "../store/timeline_builder/hetkonk_records"

module Nabu
  module Adapters
    # hetkonk — the Konkordanz der hethitischen Keilschrifttafeln (Silvin
    # Košak; Hethitologie-Portal Mainz, hethiter.net/: hetkonk), registered
    # as a FEATURE MODULE: discover mints NO documents; the held catalogue
    # feeds the timeline's Konkordanz lane (Store::TimelineBuilder::
    # HetkonkDates), which dates and places the held Hittite manuscripts —
    # tlhdig's AOxml transliterations and hittite-glossed — by their
    # fragment's script date (ah./mh./jh./sjh.) and findspot. Reader, band
    # and site rules: Store::TimelineBuilder::HetkonkRecords.
    #
    # == What upstream serves, and the grain taken
    #
    # The Konkordanz is a catalogue, not text: one row per tablet fragment
    # (inventory number, publication, CTH number, findspot, script date,
    # notes and literature), join members listed under their lead. It
    # answers a query form (hetkonk_abfrageF.php, POST to
    # hetkonk_abfrage.php) and per-fragment links (?iv=<inventory>,
    # ?p=<publication>); it offers no export file. The grain taken is the
    # query answer for one CTH span — the form's own thirteen "CTH-Bereich"
    # values (I. Historische Texte, CTH 1–219 … XIII. Varia, CTH 820–) — so
    # the whole catalogue of CTH-classified fragments arrives in thirteen
    # requests, each held verbatim at span-NN.html. Every held Hittite
    # manuscript sits in a CTH folder, so the spans reach every fragment the
    # join can use; fragments the Konkordanz assigns no CTH number are not
    # fetched (they key onto no held document). The per-fragment pages are
    # the same rows one at a time and are not taken.
    #
    # Each answer closes with upstream's own count — "(Oben 687 Tafeln,
    # 792 Fragmente)" for span VIII (cult inventories, 2027-01-01) — and a
    # fetch is all-or-nothing: every span must answer 200 and its rows must
    # agree with its count line (lead rows ~ Tafeln, all rows ~ Fragmente,
    # within the reader's DRIFT: upstream's own count runs a few rows off)
    # before anything is written. The largest span (X, Festrituale: 7,567 tablets,
    # 9,156 fragments, 8.9 MB) took 115 s to answer on 2027-01-01, so a
    # request may run READ_TIMEOUT. A held span the new fetch would shrink
    # by more than the mass-deletion threshold trips the breaker (force
    # overrides).
    #
    # == Licence (read first-hand 2027-01-01)
    #
    # Every Konkordanz page closes: "Konkordanz der hethitischen
    # Keilschrifttafeln | S. Košak, 2002–2022 | Hethitologie-Portal Mainz |
    # G.G.W. Müller 2002–2027, Ch.W. Steitler 2021–2027 | This work is
    # licensed under a Creative Commons Attribution-ShareAlike 4.0
    # International License." The prescribed citation is "S. Košak,
    # hethiter.net/: hetkonk (2.plus)".
    class Hetkonk < Nabu::Adapter
      RECORDS = Nabu::Store::TimelineBuilder::HetkonkRecords
      START_URL = "https://hethport.net/hetkonk/"
      QUERY_URL = "https://hethport.net/hetkonk/hetkonk_abfrage.php"
      # census: the query form's "CTH-Bereich" values, 0 (CTH 1–219) to 12
      # (CTH 820–) (hetkonk_abfrageF.php, read 2027-01-01).
      SPANS = (0..12).to_a.freeze
      # const: the form's fields as it posts them (hetkonk_abfrageF.php,
      # read 2027-01-01), every one empty but the span.
      FORM_FIELDS = %w[xrefnr1 xrefnr2 xcth1 xcth2 xpubl1 xpubl2 xpubl3 xtextdat xfundort xanmerk
                       xanmerkvgl xfundb xcthspan xmuseum xsortix per ori].freeze
      # const: two seconds between requests — one institute's live database.
      DELAY = 2.0
      # census: 115 s, 2027-01-01, the largest span's answer; ten minutes
      # leaves room for a slow day without hanging a sync forever.
      READ_TIMEOUT = 600
      USER_AGENT = "nabu/#{Nabu::VERSION} (+https://nabu.ac)".freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: RECORDS::SLUG,
        name: "Konkordanz der hethitischen Keilschrifttafeln (S. Košak, Hethitologie-Portal Mainz) — " \
              "script dates and findspots of the Hittite tablets",
        license: "Creative Commons Attribution-ShareAlike 4.0 International (every Konkordanz page: " \
                 "\"This work is licensed under a Creative Commons Attribution-ShareAlike 4.0 " \
                 "International License\"; S. Košak 2002–2022, Hethitologie-Portal Mainz, G.G.W. Müller " \
                 "2002–2027, Ch.W. Steitler 2021–2027; read 2027-01-01). Cite as S. Košak, " \
                 "hethiter.net/: hetkonk (2.plus)",
        license_class: "attribution",
        upstream_url: START_URL,
        parser_family: "hetkonk-html"
      )

      def self.manifest
        MANIFEST
      end

      # A crawl-style fetcher with no state file: the Konkordanz's start
      # page answers liveness; drift honestly reads unknown.
      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(label: "hetkonk start page", zip_url: START_URL, metadata_url: nil,
                                            state_subdir: "", liveness_only: true)]
      end

      # Thirteen POSTs, one per CTH span.
      def self.fetch_declaration = { requests: SPANS.size, delay: DELAY }

      def self.form_body(span)
        URI.encode_www_form(FORM_FIELDS.map { |field| [field, field_value(field, span)] })
      end

      def self.field_value(field, span)
        case field
        when "xcthspan" then span.to_s
        when "xsortix" then "0"
        else ""
        end
      end

      def initialize(delay: DELAY, http: Nabu::ZipFetch.default_http, sleeper: ->(seconds) { sleep(seconds) })
        super()
        @delay = delay
        @http = http
        @sleeper = sleeper
        @requests = 0
      end

      # A feature module mints no documents (the itkc-catalog shape).
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        nil
      end

      def parse(document_ref)
        raise ParseError, "#{document_ref.id}: hetkonk is a catalogue of tablets, not a text source — " \
                          "its records date and place the tlhdig/hittite-glossed timelines; parse is unreachable"
      end

      def fetch(workdir, progress: nil, force: false)
        fetched = SPANS.to_h { |span| [span, fetch_span(span, progress)] }
        guard_shrink!(workdir, fetched, force: force)
        atticked = write_spans!(workdir, fetched)
        tablets = fetched.values.sum { |answer| answer[:page].tablets }
        fragments = fetched.values.sum { |answer| answer[:page].fragments }
        notes = ["#{tablets} tablets, #{fragments} fragments in #{SPANS.size} CTH spans (#{@requests} requests)",
                 attic_notes(atticked)]
        FetchReport.new(sha: catalogue_sha(fetched), fetched_at: Time.now, notes: notes.compact.join("; "))
      end

      private

      def fetch_span(span, progress)
        body = post(span)
        page = RECORDS.parse_page(body)
        unless RECORDS.complete?(page)
          leads = page.records.count { |record| record.lead.nil? }
          raise Nabu::FetchError, "hetkonk span #{span}: #{leads} lead rows / #{page.records.size} rows " \
                                  "against the answer's own count (#{page.tablets} Tafeln, " \
                                  "#{page.fragments} Fragmente) — refused"
        end
        progress&.call("hetkonk span #{span}: #{page.tablets} tablets, #{page.fragments} fragments\n")
        { body: body, page: page }
      rescue Nabu::ParseError => e
        raise Nabu::FetchError, "hetkonk span #{span}: #{e.message}"
      end

      def post(span)
        @sleeper.call(@delay) if @delay.positive? && @requests.positive?
        @requests += 1
        response = @http.post(QUERY_URL, self.class.form_body(span),
                              { "User-Agent" => USER_AGENT,
                                "Content-Type" => "application/x-www-form-urlencoded" }) do |request|
          request.options.timeout = READ_TIMEOUT
        end
        raise Nabu::FetchError, "hetkonk span #{span}: HTTP #{response.status}" unless response.status == 200

        response.body.to_s.dup.force_encoding(Encoding::UTF_8)
      rescue Faraday::Error => e
        raise Nabu::FetchError, "hetkonk span #{span}: #{e.message}"
      end

      # The mass-deletion breaker over the whole catalogue: the held
      # fragments against the fetched count.
      def guard_shrink!(workdir, fetched, force:)
        return if force

        held = RECORDS.page_paths(workdir).sum do |path|
          RECORDS.parse_page(SourceRead.utf8_file(path, label: "hetkonk held span")).fragments
        end
        lost = held - fetched.values.sum { |answer| answer[:page].fragments }
        return if lost <= MASS_DELETION_THRESHOLD * held

        raise SyncAborted.new(existing_count: held, would_withdraw_count: lost, threshold: MASS_DELETION_THRESHOLD)
      rescue Nabu::ParseError
        nil # an unreadable held page is replaced, never a reason to refuse
      end

      # Write every span (tmp + rename); a held page the new fetch does not
      # name moves to the attic. Returns the atticked names.
      def write_spans!(workdir, fetched)
        FileUtils.mkdir_p(workdir)
        names = fetched.map do |span, answer|
          name = format(RECORDS::SPAN_NAME, span)
          File.binwrite(File.join(workdir, "#{name}.tmp"), answer[:body])
          File.rename(File.join(workdir, "#{name}.tmp"), File.join(workdir, name))
          name
        end
        stale = RECORDS.page_paths(workdir).map { |path| File.basename(path) }.sort - names
        stale.each do |name|
          attic = File.join(workdir, ATTIC_DIRNAME)
          FileUtils.mkdir_p(attic)
          File.rename(File.join(workdir, name), File.join(attic, name))
        end
        stale
      end

      def catalogue_sha(fetched)
        digest = Digest::SHA256.new
        fetched.each_value { |answer| digest << answer[:body] }
        digest.hexdigest
      end
    end
  end
end
