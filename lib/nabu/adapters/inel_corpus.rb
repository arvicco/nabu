# frozen_string_literal: true

require_relative "../fetch/zip_range_fetch"
require_relative "exmaralda_coma_parser"
require_relative "exmaralda_exb_parser"

module Nabu
  module Adapters
    # The INEL corpora (Grammatical Descriptions, Corpora and Language
    # Technology for Indigenous Northern Eurasian Languages, Akademie der
    # Wissenschaften in Hamburg at the Universität Hamburg, 2016–2033):
    # hand-transcribed and hand-glossed texts of the small languages of
    # Siberia, each corpus a versioned record of the university's research
    # data repository (fdr.uni-hamburg.de), "Dataset Open Access" under
    # "Creative Commons Attribution Non Commercial Share Alike 4.0
    # International". One subclass per corpus (one record, one slug); this
    # base is the shared reader.
    #
    # == Delivery grains (every INEL corpus zip, read 2026-12-23)
    #
    # Per text, one directory <genre>/<TEXT>/ holding the same text in up
    # to five formats: <TEXT>.exb (EXMARaLDA basic transcription — the
    # partitur with every tier), <TEXT>_s.exs (the segmented
    # transcription EXMARaLDA derives from it), <TEXT>.eaf (an ELAN
    # export), <TEXT>_tei.xml (an ISO/TEI export), sometimes <TEXT>.pdf
    # (a rendered partitur or a scan) and .flextext. At the root: the
    # corpus catalogue <corpus>.coma (one Communication per text with its
    # recording metadata), the documentation PDF, sometimes
    # coma_overview.html and corpus-utilities/ (annotation panels).
    #
    # TAKEN: the .exb (the source format every other is generated from —
    # the DOCUMENT) and the .coma (its metadata). REJECTED, outside the
    # Range cone and never fetched: the .exs/.eaf/_tei.xml/.flextext
    # exports (the same tiers re-serialized), the PDFs, the HTML overview,
    # the utilities, and every audio/video zip of the record. A coma
    # Communication with no .exb Transcription (a recording catalogued
    # without a transcript) is skipped by rule and counted.
    #
    # == Document and passage
    #
    # Document = one text (one Communication), urn:nabu:<slug>:<TEXT>.
    # Passage = one sentence of the ref tier, cited by the ref label with
    # the text's name cut off (":001", or ":NVP.001" in a conversation),
    # in timeline order. The passage text is the ts tier (the sentence's
    # transcription); the words (tx) ride annotations "tokens", each with
    # its aligned tiers verbatim by INEL's own names (mb morphemes, mp
    # underlying morphemes, ge English gloss, gr Russian gloss, mc
    # morpheme categories, ps part of speech, SeR semantic roles, SyF
    # syntactic functions, IST information status, BOR borrowing, CS
    # code-switching, …); the sentence's other layers ride verbatim under
    # their tier names (stl/st older transcriptions, fe/fr/fg/fh free
    # translations, ltg/ltr literal translations, nt notes).
    #
    # == Axes from the coma
    #
    # Date = "Date of recording" (Nganasan: "Year of recording"), read
    # from the value's head (before any
    # parenthesized comment): every year (1914, the 2008 of 2008-08-19)
    # and every decade (196X, 1990s) it names, the envelope from the
    # earliest to the latest ("1964-1969", "earliest 1969, latest 1984",
    # "1970s to 1990s", "1995 or 1996"); "N or earlier" opens the lower
    # bound. The comment and the whole value ride raw ("1990 (or 1991
    # according to SB2005)" dates 1990). Place = the Communication's
    # Location: Settlement, its own coordinate pair, Region, Country —
    # where the text was recorded. Lect = the Communication's LanguageCode
    # (ISO 639-3); a text coded with two languages (Enets "enh; enf", a
    # conversation between speakers of both) takes the subclass's
    # DIALECT_LANGUAGES reading of the coma's Dialect, and each sentence
    # the language of its speaker's L1 when that is one of the text's own.
    # Kind = upstream's genre code (flk, nar, conv, song, …) as the genre
    # facet, folded in config/kind_map.yml.
    class InelCorpus < Nabu::Adapter
      # The fetch cone: the catalogue and the transcriptions.
      KEEP = %r{\A(?:[^/]+\.coma|.+\.exb)\z}
      # a decade (196X, 1990s) or a year, never the month/day of an ISO date.
      DATE_TOKEN = /(?<!\d)(?:(?<decade>\d{3})(?:X|0s)|(?<year>\d{4}))(?!\d)/
      OR_EARLIER = /\bor (?:slightly )?earlier\b/
      DIALECT_LANGUAGES = {}.freeze
      PLACE_FIELDS = { "name_ru" => "Settlement (RU)", "region" => "Region", "country" => "Country" }.freeze
      FACET_FIELDS = { "genre" => "Genre", "variety" => "Variety", "dialect_group" => "Dialect group",
                       "dialect" => "Dialect" }.freeze
      # coma values that say "no value here" (never a facet claim).
      NO_VALUE = ["not relevant", "unknown", "?"].freeze

      def self.keep?(rel) = KEEP.match?(rel)

      # #parse reads one .exb and the coma record handed in the ref.
      def self.parallel_parse? = true

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(label: "fdr #{self::RECORD_ID}", zip_url: self::ZIP_URL,
                                            metadata_url: nil, state_subdir: "",
                                            state_file: Nabu::ZipRangeFetch::STATE_FILE, liveness_only: true)]
      end

      # The recording date as [not_before, not_after], or nil.
      def self.date_bounds(raw)
        head = raw.to_s.split("(", 2).first.to_s
        bounds = head.scan(DATE_TOKEN).flat_map do |decade, year|
          decade ? [Integer("#{decade}0", 10), Integer("#{decade}9", 10)] : [Integer(year, 10)] * 2
        end
        return nil if bounds.empty?

        OR_EARLIER.match?(head) ? [nil, bounds.max] : bounds.minmax
      end

      def initialize(range_fetch: ->(**kwargs) { Nabu::ZipRangeFetch.new(**kwargs) })
        super()
        @range_fetch = range_fetch
      end

      def manifest = self.class.manifest

      def discover(workdir)
        return enum_for(:discover, workdir) unless block_given?

        catalogue = catalogue(workdir) or return
        catalogue.communications.sort_by(&:name).each do |communication|
          next unless communication.exb

          path = File.join(workdir, communication.exb)
          next unless File.file?(path)

          yield Nabu::DocumentRef.new(source_id: self.class::SLUG, id: "#{urn_prefix}#{communication.name}",
                                      path: File.expand_path(path), metadata: ref_metadata(communication))
        end
      end

      def discovery_skips(workdir)
        found = Dir.glob("**/*.exb", base: workdir).sort
        catalogue = catalogue(workdir)
        return Nabu::Adapter::DiscoverySkips.new(unrecognized: found.size, notes: missing_coma(found)) unless catalogue

        listed = catalogue.communications.filter_map(&:exb).to_set
        no_transcript = catalogue.communications.reject(&:exb).map(&:name)
        strays = found.reject { |rel| listed.include?(rel) }
        absent = catalogue.communications.select { |c| c.exb && !File.file?(File.join(workdir, c.exb)) }.map(&:name)
        notes = []
        unless no_transcript.empty?
          notes << "coma communications without an .exb transcript (skipped by rule): #{no_transcript.join(', ')}"
        end
        notes << ".exb files the coma does not list: #{strays.join(', ')}" unless strays.empty?
        notes << "coma transcripts missing on disk: #{absent.join(', ')}" unless absent.empty?
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: no_transcript.size,
                                          unrecognized: strays.size + absent.size, notes: notes)
      end

      def parse(document_ref)
        meta = document_ref.metadata
        transcription = ExmaraldaExbParser.parse(document_ref.path)
        language = meta["language"]
        document = Nabu::Document.new(urn: document_ref.id, language: language, canonical_path: document_ref.path,
                                      title: title(meta), metadata: document_metadata(meta, transcription))
        voices = voices(meta, language)
        transcription.sentences.each_with_index do |sentence, sequence|
          passage = passage_for(document_ref.id, sentence, sequence, voices.fetch(sentence.speaker, language))
          document << passage if passage
        end
        raise Nabu::ParseError, "#{self.class::SLUG}: #{document_ref.path}: no sentences" if document.empty?

        document
      rescue KeyError, TypeError, Nabu::ValidationError => e
        raise Nabu::ParseError, "#{self.class::SLUG}: #{document_ref.path}: #{e.class}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        fetch = @range_fetch.call(url: self.class::ZIP_URL, dir: workdir,
                                  attic_dir: File.join(workdir, ATTIC_DIRNAME),
                                  select: ->(rel) { self.class.keep?(rel) }, progress: progress)
        fetch.prepare!
        result = fetch.result
        unless fetch.not_modified?
          verify_pin!(result.sha)
          guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
        end
        fetch.complete!
        Nabu::FetchReport.new(sha: result.sha, fetched_at: Time.now,
                              notes: [fetch_note(fetch, result), attic_notes(result.atticked)].compact.join("; "))
      rescue Nabu::ZipRangeFetch::Error => e
        raise Nabu::FetchError, "#{self.class::SLUG} fetch failed into #{workdir}: #{e.message}"
      end

      private

      def urn_prefix = "urn:nabu:#{self.class::SLUG}:"

      def catalogue(workdir)
        path = File.join(workdir, self.class::COMA)
        File.file?(path) ? ExmaraldaComaParser.parse(path) : nil
      end

      def missing_coma(found)
        found.empty? ? [] : ["#{self.class::COMA} missing — #{found.size} .exb file(s) cannot be catalogued"]
      end

      # Everything parse needs from the coma rides the ref (parse reads
      # only its own .exb — parallel-safe).
      def ref_metadata(communication)
        description = communication.description
        {
          "text" => communication.name,
          "language" => language_of(codes = language_codes(communication.languages), description),
          "languages" => codes,
          "description" => description,
          "location" => communication.location,
          "speakers" => communication.speakers
        }
      end

      # "enh; enf" (a mixed text) is two codes; the document's language is
      # the one code when there is one, else the corpus default.
      def language_codes(values) = values.flat_map { |value| value.split(/[;,\s]+/) }.reject(&:empty?).uniq

      def language_of(codes, description)
        return codes.first if codes.size == 1

        reading = self.class::DIALECT_LANGUAGES[description["Dialect"]]
        codes.include?(reading) ? reading : self.class::LANGUAGE
      end

      # {speaker sigle => language} for the speakers whose L1 is one of
      # the text's own codes (other speakers — an interviewer whose L1 is
      # Russian — keep the text's language).
      def voices(meta, language)
        codes = Array(meta["languages"])
        return {} if codes.size < 2

        Array(meta["speakers"]).each_with_object({}) do |speaker, out|
          own = Array(speaker["l1"]) & codes
          out[speaker["sigle"]] = own.size == 1 ? own.first : language
        end
      end

      def title(meta)
        title = meta.dig("description", "Title")
        title ? "#{title} (#{meta['text']})" : meta["text"]
      end

      def document_metadata(meta, transcription)
        description = meta.fetch("description")
        genre = description["Genre"]
        {
          "corpus" => self.class::CORPUS, "corpus_version" => self.class::VERSION, "text" => meta["text"],
          "title" => description["Title"], "title_ru" => description["Title (RU)"] || description["Title (RUS)"],
          "genre" => genre, "languages" => presence(meta["languages"]),
          "date" => date(description["Date of recording"] || description["Year of recording"]),
          "place" => place(meta["location"]),
          "speakers" => presence(meta["speakers"]), "transcript_speakers" => presence(transcription.speakers),
          "coma" => description, "facets" => facets(description)
        }.compact
      end

      # Upstream's own labels as facets, verbatim: the genre code (folded
      # by the kind map), and the variety / dialect group / dialect the
      # coma names (the lect rules read variety and dialect).
      def facets(description)
        facets = FACET_FIELDS.each_with_object({}) do |(facet, field), out|
          value = description[field]
          out[facet] = { "value" => value, "raw" => value } if value && !NO_VALUE.include?(value.downcase)
        end
        facets.empty? ? nil : facets
      end

      def date(raw)
        return nil if raw.nil?

        bounds = self.class.date_bounds(raw)
        return { "raw" => raw } unless bounds

        { "not_before" => bounds.first, "not_after" => bounds.last, "raw" => raw }
      end

      # The recording place: the Settlement by its upstream name, its own
      # coordinate pair turned to the house "lat, lon" — the key names the
      # order ("Settlement (LngLat)" in Kamas, "(LatLng)" in Nenets/Enets).
      def place(location)
        name = location["Settlement"]
        return nil unless name

        { "ancient" => name, "geo" => geo(location) }
          .merge(PLACE_FIELDS.transform_values { |key| location[key] }).compact
      end

      def geo(location)
        lat, lon = location["Settlement (LatLng)"].to_s.split(",", 2).map(&:strip)
        lon, lat = location["Settlement (LngLat)"].to_s.split(",", 2).map(&:strip) if lat.nil?
        return nil unless lat && lon && [lat, lon].all? { |part| part.match?(/\A-?\d+(?:\.\d+)?\z/) }

        "#{lat}, #{lon}"
      end

      def passage_for(urn, sentence, sequence, language)
        text = sentence.tiers["ts"] || sentence.tokens.map { |token| token["form"] }.join(" ")
        return nil if text.strip.empty?

        layers = sentence.tiers.except("ts")
        annotations = { "speaker" => sentence.speaker, "ref" => sentence.ref }.merge(layers)
        annotations["nt"] = sentence.notes unless sentence.notes.empty?
        annotations["tokens"] = sentence.tokens unless sentence.tokens.empty?
        Nabu::Passage.new(urn: "#{urn}:#{sentence.citation}", language: language, text: text, sequence: sequence,
                          annotations: annotations)
      end

      def presence(list) = list.nil? || list.empty? ? nil : list

      def fetch_note(fetch, result)
        return "not modified (directory pin, every kept member on disk)" if fetch.not_modified?

        "fdr record #{self.class::RECORD_ID} directory pin verified; #{result.kept} members kept by Range, " \
          "#{result.skipped} never read"
      end

      def verify_pin!(sha)
        return if sha == self.class::DIRECTORY_SHA256

        raise Nabu::FetchError,
              "#{self.class::SLUG}: the zip directory misses the pin (expected #{self.class::DIRECTORY_SHA256}, " \
              "got #{sha}) — a repository record's files are immutable, so this is corruption or a new " \
              "version; read #{self.class::RECORD_URL} and re-pin"
      end
    end
  end
end
