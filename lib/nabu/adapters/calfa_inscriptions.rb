# frozen_string_literal: true

require "json"

require_relative "../fetch/file_fetch"
require_relative "source_read"

module Nabu
  module Adapters
    # The Calfa inscriptions adapter: the Corpus Inscriptionum Armenicarum
    # Electronicum (epigraphy.calfa.fr; data github.com/calfa-co/
    # armenian-inscriptions-data) — the inscription notices of the ten
    # printed volumes of the Divan hay vimagrutʻyan (Corpus of Armenian
    # Inscriptions, Institute of Archaeology and Ethnography of the National
    # Academy of Sciences of Armenia, 1960–2017), machine-read by Calfa's
    # vision-language pipeline and corrected by researchers through the
    # site. Armenian inscriptions on churches, khachkars, tombstones and
    # objects from the early Middle Ages to the 19th century, in Armenia,
    # Artsakh and the diaspora (vols VII–VIII: Ukraine, Moldova, Russia).
    #
    # == Grains + reconciliation (census 2026-12-11, commit bb3a9d94)
    #
    # Upstream serves: notices.jsonl (the machine extraction, one notice per
    # line — 7,592 notices, upstream's "nearly 7,600 records");
    # corrections/<id>.json (the human corrections, one file per notice) and
    # corrections.json (the same corrections in one file, the site's read);
    # the page scans (an object store, never fetched); the site's export
    # module (CSV/JSON renderings of the same two files). Taken: notices.jsonl
    # and corrections.json, overlaid — a correction's fields SHADOW the
    # extraction's (upstream's own model: "A correction shadows it"), which
    # is the state the site publishes. Document = notice. REJECTED by rule:
    # notices whose effective transcription is empty (244 — lost or
    # illegible stones the printed volume describes without a text), counted
    # in discovery_skips with their ids. 7,348 + 244 = 7,592, upstream's
    # whole file; 100 notices carry a correction (87 reviewed). Through the
    # adapter: 21,304 passages; 2,909 notices dated (853–1911).
    #
    # == Text
    #
    # Passage = one printed line of the transcription (the edition's line,
    # "\n"); the diplomatic signs ride verbatim (⎡ ⎤ restored, ⎣ ⎦ the
    # stone's error or omission, [ ] extraneous, "..." destroyed, "/" a
    # line boundary on the stone, "( )" the editors' parenthesis — usually
    # a year converted to AD). The search form drops ⎡⎤⎣⎦[]/ so a restored
    # or line-broken word is found whole (the site's own search rule;
    # .search_source, recomputable from the stored text); a printed line
    # that is a bare sign and folds to nothing (one "/" in the whole file)
    # joins no passage. Each line takes its language from its dominant
    # script — Armenian → xcl, Cyrillic → rus (the Russian side of the
    # bilingual diaspora stones, vols VII–VIII: 854 lines), Latin letters →
    # und (Polish, Latin and German epitaphs, 349 lines: the script names no
    # language, declared coarse); a document is xcl whenever any line is
    # Armenian, else its lines' commonest language. The description,
    # note and bibliography (the printed volume's editorial apparatus,
    # Armenian; vols VII–VIII notes also carry the Russian side of bilingual
    # stones) ride as metadata, never passages. Every document says how its
    # text was made: "machine-ocr" (the vision-language reading), or
    # "corrected-ocr" when an editor reviewed a correction.
    #
    # == Axes
    #
    # Date: the editors' AD conversions in the transcription — a
    # parenthesized four-digit year 1000–1950, or a three-digit one 400–999
    # with an era word (թվ/թու/թիվ…) within 30 characters, read through the
    # signs; every accepted year joins one envelope (earliest–latest), raw
    # carries the parentheses. Converted sums ("(500) ՍՊԻՏԱԿ") stay out.
    # The editors' century attributions in the notes are NOT mined: they mix
    # the monument's date with the inscription's (declared coarse).
    # Place: the volume's region (upstream's own English gloss of each
    # volume's title page), region grain — the notices do not carry the
    # village headings of the printed page. Material: stone and metal words
    # in the description (marble, granite, limestone …) as a facet; the
    # monument label rides as the object_type facet, the volume as the
    # collection facet.
    #
    # == License
    #
    # The site: "The data are released under the Creative Commons
    # Attribution-ShareAlike 4.0 licence" (epigraphy.calfa.fr, Data and How
    # to cite; the export metadata says licence "CC BY-SA 4.0"); the GitHub
    # repo carries no LICENSE file. → attribution. Credit: the printed
    # volume first, then the digital corpus (upstream's citation rule).
    #
    # == fetch / sync policy
    #
    # Two FileFetch artifacts from the PINNED commit's raw URLs, two-phase
    # (the open-etruscan choreography), sha256-verified BEFORE the tree
    # mutates; corrections arrive continuously upstream → sync_policy
    # manual, a re-pin is the owner's decision.
    class CalfaInscriptions < Nabu::Adapter
      REPO_URL = "https://github.com/calfa-co/armenian-inscriptions-data"
      SITE_URL = "https://epigraphy.calfa.fr/"
      COMMIT = "bb3a9d94cb822db889351e7733a02c2e358e5bf2" # main @ 2026-12-02
      RAW_BASE = "https://raw.githubusercontent.com/calfa-co/armenian-inscriptions-data/#{COMMIT}".freeze
      NOTICES_URL = "#{RAW_BASE}/notices.jsonl".freeze
      CORRECTIONS_URL = "#{RAW_BASE}/corrections.json".freeze

      # sha256 of the two artifacts at COMMIT (computed 2026-12-11).
      NOTICES_SHA256 = "fd4aca87b3c7ebfac4a650c6ef40bf37f9fe710ad9432c037a67b63c677c0f8e"
      CORRECTIONS_SHA256 = "15a1032ccf174e7d5310f7a9e17c38cd0f524790f6383bd945d6aa9aa5f1db22"

      NOTICES_DIRNAME = "notices"
      NOTICES_FILENAME = "notices.jsonl"
      CORRECTIONS_DIRNAME = "corrections"
      CORRECTIONS_FILENAME = "corrections.json"

      URN_PREFIX = "urn:nabu:calfa-inscriptions:"
      LANGUAGE = "xcl"

      # Line language by dominant script, in tie order (class note).
      SCRIPT_LANGUAGES = { "xcl" => /\p{Armenian}/, "rus" => /\p{Cyrillic}/, "und" => /\p{Latin}/ }.freeze

      # Each volume as upstream's site reads it off the title page (Armenian
      # title, English gloss, editors romanized, year).
      Volume = Data.define(:roman, :title, :region, :editors, :year)
      VOLUMES = {
        "1" => Volume.new("I", "ԱՆԻ ՔԱՂԱՔ", "The city of Ani", "H. A. Orbeli", 1966),
        "2" => Volume.new("II", "Գորիսի, Սիսիանի և Ղափանի շրջաններ", "Goris, Sisian and Ghapan districts",
                          "S. G. Barkhudaryan", 1960),
        "3" => Volume.new("III", "Վայոց ձոր — Եղեգնաձորի և Ազիզբեկովի շրջաններ",
                          "Vayots Dzor: Yeghegnadzor and Azizbekov districts", "S. G. Barkhudaryan", 1967),
        "4" => Volume.new("IV", "Գեղարքունիք — Կամոյի, Մարտունու և Վարդենիսի շրջաններ",
                          "Gegharkunik: Kamo, Martuni and Vardenis districts", "S. G. Barkhudaryan", 1973),
        "5" => Volume.new("V", "Արցախ", "Artsakh", "S. G. Barkhudaryan", 1982),
        "6" => Volume.new("VI", "Իջևանի շրջան", "Ijevan district", "S. A. Avagyan, H. M. Janpoladyan", 1977),
        "7" => Volume.new("VII", "Ուկրաինա, Մոլդովա", "Ukraine, Moldova", "G. M. Grigoryan", 1996),
        "8" => Volume.new("VIII", "Ռուսաստանի Դաշնություն", "Russian Federation", "Gr. M. Grigoryan", 1999),
        "9" => Volume.new("IX", "Լոռու մարզ", "Lori province",
                          "S. G. Barkhudaryan, K. Gh. Ghafadaryan, S. T. Saghumyan", 2012),
        "10" => Volume.new("X", "Շիրակի մարզ", "Shirak province", "S. G. Barkhudaryan", 2017)
      }.freeze

      # The diplomatic signs the search form drops (class note).
      SIGNS = %r{[⎡⎤⎣⎦\[\]/]}

      # The editors' parenthesized AD year, and the era words that license
      # a three-digit one (matched on the downcased, sign-stripped context).
      YEAR = /\((\d{3,4})\)/
      ERA_WORD = /թ(?:վ|ու|իվ|իւ|ւ)/
      ERA_WINDOW = 30

      # Material words of the description (downcased): stem + the case and
      # adjective endings the census found (մարմարից, գրանիտե, արծաթյա …);
      # "marble-like" and "silversmith" stay out by the closed suffix list.
      MATERIAL_SUFFIX = "(?:ից|ե|յա|ի|ին|ով|ակերտ|եղեն)?(?!\\p{L})"
      MATERIALS = {
        "marble" => "մարմար", "granite" => "գրանիտ", "limestone" => "կրաքար",
        "sandstone" => "ավազաքար", "basalt" => "բազալտ", "tuff" => "տուֆ", "felsite" => "ֆելզիտ",
        "silver" => "արծաթ", "copper" => "պղնձ"
      }.transform_values { |stem| Regexp.new("(?<!\\p{L})#{stem}#{MATERIAL_SUFFIX}") }.freeze

      OCR_NOTE = "machine-read from the printed Divan by Calfa's vision-language pipeline; the page " \
                 "scan is authoritative (epigraphy.calfa.fr)"
      CORRECTED_NOTE = "machine-read from the printed Divan, then corrected and reviewed by an editor " \
                       "against the scan (epigraphy.calfa.fr)"

      SKIP_NOTE = "no transcription — the printed notice describes a lost or illegible inscription"

      MANIFEST = Nabu::SourceManifest.new(
        id: "calfa-inscriptions",
        name: "Corpus Inscriptionum Armenicarum Electronicum — the Divan hay vimagrutʻyan, vols I–X (Calfa)",
        license: "CC BY-SA 4.0 (class attribution). epigraphy.calfa.fr verbatim: \"The data are released " \
                 "under the Creative Commons Attribution-ShareAlike 4.0 licence\" (verified 2026-12-11; the " \
                 "GitHub repo carries no LICENSE file). The inscriptions themselves are medieval and early " \
                 "modern, public domain. Cite the printed volume first, then the digital corpus",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "calfa-jsonl",
        credit: "Divan hay vimagrutʻyan (Corpus of Armenian Inscriptions), vols I–X, Institute of " \
                "Archaeology and Ethnography, NAS Armenia (1960–2017); digital version: Corpus Inscriptionum " \
                "Armenicarum Electronicum, Calfa with Inalco (epigraphy.calfa.fr), CC BY-SA 4.0"
      )

      def self.manifest = MANIFEST

      # Two HEADs against the commit-pinned raw URLs (reachability; a
      # pinned body never drifts — drift means the pin moved locally).
      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [[NOTICES_FILENAME, NOTICES_URL, NOTICES_DIRNAME],
         [CORRECTIONS_FILENAME, CORRECTIONS_URL, CORRECTIONS_DIRNAME]].map do |label, url, subdir|
          Nabu::Adapter::HttpProbeTarget.new(label: label, zip_url: url, metadata_url: nil,
                                             state_subdir: subdir, state_file: FileFetch::STATE_FILE)
        end
      end

      # The stable urn of an upstream notice id: verbatim, Armenian letters
      # included, with the three marks a urn should not carry made safe
      # ("v10-n1*" → v10-n1-star, "v2-n98—101" → v2-n98-101, "v4-n768,769"
      # → v4-n768-769). Censused unique over all 7,592 ids.
      def self.urn_for(notice_id)
        "#{URN_PREFIX}#{notice_id.gsub('*', '-star').gsub(/[—–,]/, '-')}"
      end

      # The documented search-form derivation (class note).
      def self.search_source(text) = text.gsub(SIGNS, "")

      # The sha keywords exist for the WebMock'd fetch tests — real syncs
      # keep the frozen pins.
      def initialize(notices_sha256: NOTICES_SHA256, corrections_sha256: CORRECTIONS_SHA256)
        super()
        @pins = { NOTICES_DIRNAME => notices_sha256, CORRECTIONS_DIRNAME => corrections_sha256 }
        @notices_cache = {}
        @corrections_cache = {}
      end

      # One ref per notice with a transcription, in file order. A workdir
      # without the notices file yields nothing (the pre-fetch state).
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        each_notice(workdir) do |notice, path|
          next if transcription_lines(notice).empty?

          yield Nabu::DocumentRef.new(source_id: manifest.id, id: self.class.urn_for(notice.fetch("id")),
                                      path: path, metadata: { "notice_id" => notice.fetch("id") })
        end
      end

      def discovery_skips(workdir)
        empty = []
        each_notice(workdir) { |notice, _path| empty << notice.fetch("id") if transcription_lines(notice).empty? }
        notes = empty.empty? ? [] : ["#{empty.size} notices: #{SKIP_NOTE} (#{empty.join(', ')})"]
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: empty.size, notes: notes)
      end

      def parse(document_ref)
        notice_id = document_ref.metadata.fetch("notice_id")
        raw = notices(document_ref.path)[notice_id]
        raise ParseError, "#{document_ref.path}: no notice #{notice_id}" if raw.nil?

        correction = corrections(document_ref.path)[notice_id]
        notice = overlay(raw, correction)
        build_document(document_ref, notice, correction)
      rescue ValidationError => e
        raise ParseError, "#{document_ref.path}: #{document_ref.id}: #{e.message}"
      end

      # Both artifacts two-phase: all prepare with the live tree untouched,
      # the pins verify against the held bodies, the breaker sees the
      # combined doomed set, then all complete. Drift aborts byte-unchanged.
      def fetch(workdir, progress: nil, force: false)
        fetches = file_fetches(workdir, progress)
        fetches.each_value(&:prepare!)
        verify_pins!(fetches)
        guard_mass_deletion!(workdir, fetches.values.flat_map(&:doomed_paths), force: force)
        fetches.each_value(&:complete!)
        Nabu::FetchReport.new(sha: fetches.fetch(NOTICES_DIRNAME).sha, fetched_at: Time.now,
                              notes: fetch_notes(fetches))
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "calfa-inscriptions fetch failed into #{workdir}: #{e.message}"
      end

      private

      # -- reading ---------------------------------------------------------------

      def each_notice(workdir, &)
        path = Dir.glob(File.join(workdir, NOTICES_DIRNAME, NOTICES_FILENAME)).first or return
        expanded = File.expand_path(path)
        corrected = corrections(expanded)
        notices(expanded).each_value { |notice| yield overlay(notice, corrected[notice.fetch("id")]), expanded }
      end

      # id → raw notice for one notices file, memoized per path (parse is
      # called once per ref, the file holds every ref).
      def notices(path)
        @notices_cache[path] ||= SourceRead.utf8_file(path, label: "calfa-inscriptions").each_line
                                           .reject { |line| line.strip.empty? }
                                           .to_h do |line|
          notice = JSON.parse(line)
          [notice.fetch("id"), notice]
        end
      rescue JSON::ParserError => e
        raise ParseError, "#{path}: malformed notice line: #{e.message}"
      end

      # id → correction record, from the corrections artifact beside the
      # notices (absent → no overlay).
      def corrections(notices_path)
        path = File.join(File.dirname(notices_path), "..", CORRECTIONS_DIRNAME, CORRECTIONS_FILENAME)
        @corrections_cache[path] ||= if File.file?(path)
                                       JSON.parse(SourceRead.utf8_file(path, label: "calfa-inscriptions"))
                                     else
                                       {}
                                     end
      rescue JSON::ParserError => e
        raise ParseError, "#{path}: malformed corrections: #{e.message}"
      end

      def overlay(notice, correction)
        fields = correction.is_a?(Hash) ? correction["fields"] : nil
        return notice unless fields.is_a?(Hash) && !fields.empty?

        notice.merge(fields)
      end

      # The printed lines that carry anything searchable: a line that is a
      # bare sign (one "/" alone in the whole file, v7-n305) folds to an
      # empty search form and joins no passage.
      def transcription_lines(notice)
        notice["transcription"].to_s.split("\n").map(&:strip).reject do |line|
          line.empty? || Normalize.search_form(self.class.search_source(line), language: LANGUAGE).strip.empty?
        end
      end

      # -- document building -------------------------------------------------------

      def build_document(document_ref, notice, correction)
        volume = VOLUMES[notice["volume"].to_s]
        lines = transcription_lines(notice).map { |line| Normalize.nfc(line) }
        languages = lines.map { |line| line_language(line) }
        document = Nabu::Document.new(
          urn: document_ref.id, language: document_language(languages), title: title(notice, volume),
          canonical_path: document_ref.path, metadata: metadata(notice, volume, correction)
        )
        lines.zip(languages).each_with_index do |(text, language), index|
          document << Nabu::Passage.new(
            urn: "#{document_ref.id}:#{index + 1}", language: language, text: text,
            text_normalized: Normalize.search_form(self.class.search_source(text), language: language),
            sequence: index
          )
        end
        document
      end

      # A line's language by its dominant script (class note): Armenian →
      # xcl, Cyrillic → rus, Latin letters → und (Polish, Latin or German —
      # the script names no language); a letterless line (a year, a sign)
      # → xcl.
      def line_language(line)
        counts = SCRIPT_LANGUAGES.transform_values { |pattern| line.scan(pattern).size }
        script, count = counts.max_by { |_, n| n }
        count.positive? ? script : LANGUAGE
      end

      # The document is Armenian whenever any line is; a stone with no
      # Armenian line takes its lines' commonest language.
      def document_language(languages)
        return LANGUAGE if languages.empty? || languages.include?(LANGUAGE)

        languages.tally.max_by { |_, n| n }.first
      end

      def title(notice, volume)
        divan = volume ? "Divan #{volume.roman}" : "Divan vol. #{notice['volume']}"
        head = "#{divan}, no. #{notice['numero']}"
        monument = present(notice["monument"])
        Normalize.nfc(monument ? "#{head} — #{monument}" : head)
      end

      def metadata(notice, volume, correction)
        meta = { "notice_id" => notice.fetch("id"), "volume" => notice["volume"].to_s }
        %w[page numero monument description note reference].each do |key|
          value = present(notice[key])
          meta[key] = Normalize.nfc(value) if value
        end
        lines = notice["nb_lignes"].to_s.strip
        meta["nb_lignes"] = Integer(lines, 10) if lines.match?(/\A\d+\z/)
        meta["scan_pages"] = notice["pages"] if notice["pages"].is_a?(Array) && !notice["pages"].empty?
        meta.merge!(volume_metadata(volume)) if volume
        meta.merge!(correction_metadata(correction))
        date = extract_date(notice["transcription"].to_s)
        meta["date"] = date if date
        meta["facets"] = facets(notice, volume)
        meta
      end

      def volume_metadata(volume)
        { "volume_title" => volume.title, "volume_editors" => volume.editors,
          "volume_year" => volume.year, "region" => volume.region }
      end

      def correction_metadata(correction)
        meta = {}
        status = correction.is_a?(Hash) ? present(correction["review_status"]) : nil
        meta["review_status"] = status if status
        fields = correction.is_a?(Hash) && correction["fields"].is_a?(Hash) ? correction["fields"].keys.sort : []
        meta["corrected_fields"] = fields unless fields.empty?
        reviewed = status == "reviewed" && !fields.empty?
        meta["text_nature"] = reviewed ? "corrected-ocr" : "machine-ocr"
        meta["ocr_note"] = reviewed ? CORRECTED_NOTE : OCR_NOTE
        meta
      end

      # The editors' AD conversions (class note): every accepted year joins
      # one envelope; nil when none.
      def extract_date(transcription)
        hits = []
        transcription.scan(YEAR) do
          match = Regexp.last_match
          year = Integer(match[1], 10)
          hits << [year, match[0]] if accept_year?(transcription, match, year)
        end
        return nil if hits.empty?

        years = hits.map(&:first)
        { "not_before" => years.min, "not_after" => years.max, "raw" => hits.map(&:last).join(" "),
          "evidence" => "the editors' AD conversion of the inscription's dating" }
      end

      def accept_year?(text, match, year)
        return year.between?(1000, 1950) if match[1].size == 4
        return false unless year.between?(400, 999)

        from = [match.begin(0) - ERA_WINDOW, 0].max
        context = text[from...(match.end(0) + ERA_WINDOW)].gsub(SIGNS, "").downcase
        ERA_WORD.match?(context)
      end

      def facets(notice, volume)
        facets = {}
        material = materials(notice["description"].to_s)
        facets["material"] = material if material
        monument = present(notice["monument"])
        facets["object_type"] = { "value" => Normalize.nfc(monument) } if monument
        facets["collection"] = { "value" => "Divan #{volume.roman}" } if volume
        facets
      end

      def materials(description)
        text = Normalize.nfc(description).downcase
        found = MATERIALS.filter_map do |value, pattern|
          match = pattern.match(text)
          [value, match[0]] if match
        end
        return nil if found.empty?

        { "values" => found.map(&:first), "raw" => found.map(&:last).join(" ") }
      end

      def present(value)
        text = value.to_s.strip
        text.empty? ? nil : text
      end

      # -- fetch -------------------------------------------------------------------

      def file_fetches(workdir, progress)
        {
          NOTICES_DIRNAME => file_fetch(workdir, progress, NOTICES_DIRNAME, NOTICES_FILENAME, NOTICES_URL),
          CORRECTIONS_DIRNAME => file_fetch(workdir, progress, CORRECTIONS_DIRNAME, CORRECTIONS_FILENAME,
                                            CORRECTIONS_URL)
        }
      end

      def file_fetch(workdir, progress, subdir, filename, url)
        FileFetch.new(url: url, dir: File.join(workdir, subdir), filename: filename,
                      attic_dir: File.join(workdir, ATTIC_DIRNAME, subdir), progress: progress)
      end

      def verify_pins!(fetches)
        fetches.each do |subdir, fetch|
          expected = @pins.fetch(subdir)
          next if fetch.sha == expected

          raise Nabu::FetchError,
                "calfa-inscriptions: #{subdir} artifact drifted — fetched sha256 #{fetch.sha} != pinned " \
                "#{expected}; the fetch is pinned to commit #{COMMIT[0, 12]} — review upstream and re-pin " \
                "(owner decision)"
        end
      end

      def fetch_notes(fetches)
        shas = fetches.map { |subdir, fetch| "#{subdir} #{fetch.sha[0, 12]}" }
        ["commit #{COMMIT[0, 12]}", shas.join(" · "), attic_notes(fetches.values.flat_map(&:atticked))]
          .compact.join("; ")
      end
    end
  end
end
