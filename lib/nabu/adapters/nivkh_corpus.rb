# frozen_string_literal: true

require "json"

require_relative "../normalize"
require_relative "../fetch/zip_fetch"
require_relative "source_read"

module Nabu
  module Adapters
    # nivkh-corpus — the Nivkh corpus of the Research Computing Center of
    # Moscow State University (Нивхский корпус НИВЦ МГУ,
    # corpora.rcc.msu.ru/nivkh; platform and data at
    # github.com/lunadunkel/NivkhCorpus). 34 Nivkh texts of many hands and
    # periods — tales and legends Sternberg wrote down on Sakhalin in the
    # 1890s, Panfilov's 1957 Amur legends, Shiraishi's recordings of
    # 2000–2006, Sangi's tales, Bible stories and the Lord's Prayer in
    # Amur and Sakhalin Nivkh, school-book sentences, newspaper greetings
    # of 2022 — in the Cyrillic orthography, each sentence segmented,
    # glossed (partly by machine, "автоматическое глоссирование" in the
    # credits), translated into Russian and tagged with Universal
    # Dependencies parts of speech and features. Modern documentation of a
    # language isolate: the oldest text was told in 1890.
    #
    # == License
    #
    # The repository's LICENSE: "MIT License / Copyright (c) 2025–2026
    # NivkhCorpus contributors" (read 2026-12-23). The data ship as release
    # assets of that repository and carry no separate statement, so the
    # repository's licence is taken as stated; its notice travels with
    # copies → license_class attribution (the house MIT precedent). The
    # texts are re-keyed from published and recorded sources, each named
    # in its "source" field.
    #
    # == Grains (release data-v3, data.zip)
    #
    # nivkh/<file>.json ACCEPTED — one JSON array per text, one object per
    # sentence: id, metadata (title_n/title_r, genre, dialect, author,
    # interviewer, date, source — the same on every sentence of a text),
    # text, segmented_text, glossed_text, russian_text, tokens (token,
    # lemma, segmentation, gloss, tagsets, translation, dependency fields),
    # constituents. nivkh/corpus_stats.json — the corpus's own count of
    # texts, sentences and tokens: the reconciliation basis, no document.
    # karaim/ and khwarshi/ REJECTED — the platform's Karaim and Khwarshi
    # corpora riding the same release (other languages, other projects),
    # one skip each. .DS_Store is packaging debris.
    #
    # Document = text (urn :<file stem>), passage = sentence (urn :s<n>,
    # the sentence's position in the file — upstream's ids repeat inside
    # 26_shrsh, six of them twice; the id rides as sentence_id).
    # Text = the Nivkh sentence; segmented_text, glossed_text and
    # russian_text ride verbatim under upstream's keys. Tokens take the
    # house treebank shape: form (upstream's "token"), lemma, upos and
    # feats (the one tagset: UPOS first, then the features "|"-joined),
    # with segmentation, gloss and translation beside them. Upstream's
    # "None" (a null written out) mints no lemma, tag or translation. The
    # dependency fields are "-" on every token and the constituents
    # repeat the tokens, so neither is carried.
    #
    # Upstream reconciliation: corpus_stats.json — 34 texts, 1,941
    # sentences, 11,010 tokens (the about page says the same). Full dry
    # parse 2026-12-23: 34 documents, 1,940 passages; the one sentence
    # with an empty Nivkh line (26_shrsh id 158, Russian "А?") is skipped
    # by rule. 11,019 token rows (stats count 11,010).
    #
    # == Axes
    #
    # date: the text's own date — of recording, telling or publication as
    # the source has it (1890–2026, no class); "01.01.YYYY" is how the
    # corpus writes a bare year, so every date is a one-year envelope with
    # the string as raw. genre: the corpus's Russian label as the genre
    # facet (folded in config/kind_map.yml). dialect (Amur, Sakhalin,
    # Schmidt) rides metadata and the dialect facet, which the niv-dialect
    # rule (config/lect_facet_rules.yml) maps onto the registry's three
    # Nivkh varieties. No place fields.
    class NivkhCorpus < Nabu::Adapter
      RELEASE_TAG = "data-v3"
      RELEASE_URL = "https://github.com/lunadunkel/NivkhCorpus/releases/download/#{RELEASE_TAG}/data.zip".freeze
      RELEASE_SHA256 = "c27155a7ab0d9bd23a8cf38e18ed54bb4296e941ff3b788baadd843edcd6be1d"
      TEXT_DIR = "nivkh"
      STATS_FILE = "corpus_stats.json"
      URN_PREFIX = "urn:nabu:nivkh-corpus:"
      LANGUAGE = "niv"
      REJECTED_GRAINS = {
        "karaim" => "the platform's Karaim corpus in the same release",
        "khwarshi" => "the platform's Khwarshi corpus in the same release"
      }.freeze
      # Upstream's serialized null ("None") and its no-value dash.
      NULLS = ["None", "-", ""].freeze
      # "26.08.2000"; "01.01.1989" is a bare year.
      DATE = /\A(?<day>\d{2})\.(?<month>\d{2})\.(?<year>\d{4})\z/
      SENTENCE_LAYERS = %w[segmented_text glossed_text russian_text miscellaneous].freeze
      TEXT_FIELDS = %w[genre dialect author interviewer source].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "nivkh-corpus",
        name: "Нивхский корпус НИВЦ МГУ — the Nivkh corpus of Moscow State University (NivkhCorpus data-v3)",
        license: "MIT (the repository's LICENSE: \"MIT License / Copyright (c) 2025–2026 NivkhCorpus " \
                 "contributors\", read 2026-12-23; the data ship as that repository's release assets " \
                 "with no separate statement — taken as stated). Credit the NivkhCorpus contributors " \
                 "and each text's own source",
        license_class: "attribution",
        upstream_url: "https://corpora.rcc.msu.ru/nivkh",
        parser_family: "nivkh-json"
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "#{RELEASE_TAG}/data.zip", zip_url: RELEASE_URL, metadata_url: nil,
          state_subdir: "", state_file: Nabu::ZipFetch::STATE_FILE
        )]
      end

      def initialize(pin: RELEASE_SHA256)
        super()
        @pin = pin
      end

      def fetch(workdir, progress: nil, force: false)
        fetch = Nabu::ZipFetch.new(url: RELEASE_URL, dir: workdir,
                                   attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress)
        begin
          fetch.prepare!
          verify_pin!(fetch)
          guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
          fetch.complete!
        ensure
          fetch.cleanup!
        end
        note = fetch.not_modified? ? "not modified (304)" : "#{RELEASE_TAG} sha pin verified"
        notes = [note, attic_notes(fetch.atticked)].compact.join("; ")
        Nabu::FetchReport.new(sha: fetch.sha, fetched_at: Time.now, notes: notes)
      rescue ZipFetch::Error, Nabu::Shell::Error => e
        raise Nabu::FetchError, "nivkh-corpus fetch failed into #{workdir}: #{e.message}"
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        Dir.glob(File.join(workdir, TEXT_DIR, "*.json")).each do |path|
          next if File.basename(path) == STATS_FILE

          stem = File.basename(path, ".json")
          yield Nabu::DocumentRef.new(source_id: MANIFEST.id, id: "#{URN_PREFIX}#{stem.downcase}",
                                      path: File.expand_path(path), metadata: {})
        end
      end

      def discovery_skips(workdir)
        present = REJECTED_GRAINS.select { |dir, _| File.directory?(File.join(workdir, dir)) }
        Nabu::Adapter::DiscoverySkips.new(
          skipped_by_rule: present.size,
          notes: present.map { |dir, note| "#{note}, not ingested: #{dir}/" }
        )
      end

      def parse(document_ref)
        sentences = read(document_ref.path)
        header = sentences.first&.fetch("metadata", nil) || {}
        document = Nabu::Document.new(
          urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
          title: title_for(header, document_ref.id), metadata: metadata_for(header)
        )
        sentences.each_with_index do |sentence, index|
          text = Normalize.nfc(sentence["text"].to_s.strip)
          next if text.empty? # a sentence with no Nivkh line (skipped by rule)

          document << passage(document_ref.id, sentence, text, index)
        end
        raise Nabu::ParseError, "#{document_ref.id}: no sentence carries Nivkh text" if document.empty?

        document
      end

      private

      def verify_pin!(fetch)
        return if fetch.not_modified? || fetch.sha == @pin

        raise Nabu::FetchError, "nivkh-corpus: #{RELEASE_TAG}/data.zip sha #{fetch.sha} misses the pin #{@pin} — " \
                                "the release asset was replaced; read the release and re-pin"
      end

      def read(path)
        data = JSON.parse(SourceRead.utf8_file(path, label: "nivkh-corpus"))
        raise Nabu::ParseError, "#{path}: expected a JSON array of sentences" unless data.is_a?(Array)

        data
      rescue JSON::ParserError => e
        raise Nabu::ParseError, "#{path}: #{e.message}"
      end

      def title_for(header, fallback)
        nivkh = Normalize.nfc(header["title_n"].to_s.strip)
        russian = Normalize.nfc(header["title_r"].to_s.strip)
        return fallback if nivkh.empty? && russian.empty?
        return russian if nivkh.empty?
        return nivkh if russian.empty?

        "#{nivkh} (#{russian})"
      end

      def metadata_for(header)
        meta = { "title_nivkh" => header["title_n"], "title_russian" => header["title_r"] }
        TEXT_FIELDS.each { |field| meta[field] = header[field] }
        meta = meta.transform_values { |value| value.nil? ? nil : Normalize.nfc(value.to_s.strip) }
                   .reject { |_key, value| value.nil? || value.empty? }
        date = date_for(header["date"].to_s.strip)
        meta["date"] = date if date
        facets = { "genre" => meta["genre"], "dialect" => meta["dialect"] }.compact
        meta["facets"] = facets.transform_values { |value| { "value" => value } } unless facets.empty?
        meta
      end

      def date_for(raw)
        match = DATE.match(raw) or return nil

        year = Integer(match[:year], 10)
        { "not_before" => year, "not_after" => year, "raw" => raw }
      end

      def passage(urn, sentence, text, index)
        annotations = { "sentence_id" => sentence["id"].to_s }
        SENTENCE_LAYERS.each do |key|
          value = Normalize.nfc(sentence[key].to_s.strip)
          annotations[key] = value unless NULLS.include?(value)
        end
        tokens = Array(sentence["tokens"]).map { |token| token_for(token) }
        annotations["tokens"] = tokens unless tokens.empty?
        Nabu::Passage.new(urn: "#{urn}:s#{index + 1}", language: LANGUAGE, text: text,
                          sequence: index + 1, annotations: annotations)
      end

      def token_for(token)
        tags = Array(Array(token["tagsets"]).first).map(&:to_s).reject { |tag| NULLS.include?(tag) }
        {
          "form" => token["token"], "lemma" => token["lemma"],
          "upos" => tags.first, "feats" => (tags.drop(1).join("|") if tags.size > 1),
          "segmentation" => token["segmentation"], "gloss" => token["gloss"], "translation" => token["translation"]
        }.transform_values { |value| value.nil? ? nil : Normalize.nfc(value.to_s.strip) }
         .reject { |_key, value| value.nil? || NULLS.include?(value) }
      end
    end
  end
end
