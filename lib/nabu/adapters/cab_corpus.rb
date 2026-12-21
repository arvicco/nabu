# frozen_string_literal: true

require_relative "cab_corpus_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # The CAB Linguistic Corpus — the Avestan texts in the edition of the
    # Corpus Avesticum Berolinense (Alberto Cantera, Freie Universität
    # Berlin): "the Avestan texts without repetitions … mainly intended for
    # lexical or linguistic research" (the corpus's own header). A second,
    # manuscript-based critical edition beside the held TITUS Avesta
    # (Geldner-based): CAB's own text and numbering, the Nērangestān and
    # Hērbedestān with their Pahlavi, the Frahang ī Ōīm glossary, the
    # Paragnā. Parser family cab-tei (CabCorpusParser).
    #
    # == Upstream (read 2026-12-21)
    #
    # https://cab.geschkult.fu-berlin.de/exist/apps/cab/modules/get_corpus_xml.xql
    # — the endpoint behind the "Save the Corpus as: XML" button of
    # pages/tools/static_linguistic_corpus.html: one TEI file of 2,480,893
    # bytes (no Last-Modified, chunked), 17,177 <ab> blocks in 4,823
    # stanza <div>s across ten <text>s. The same corpus is served as JSON
    # and plain text (get_corpus_json.xql / get_corpus_plain.xql) — other
    # serializations of the one grain, not taken; the LITURGICAL corpus's
    # buttons answered 404 at the desk census of 2026-12-10.
    #
    # == Grains + reconciliation
    #
    # Document = one book: the alphabetic head of CAB's stanza ids (Y, VS,
    # VrS, YtMihr, N, FO …; CabCorpusParser), titled from the Geldner book
    # its stanzas name or the text's own id. Passage = one <ab> block; an
    # empty block (no letters) is skipped by rule and counted. Passage urn
    # tail = the block's xml:id, else its stanza id with the block's
    # language ("H1.1.av", "H1.1.pal" — the Hērbedestān's Avestan and its
    # Pahlavi), and "#<n>" on a repeat within the book (the formula inserts
    # whose ids recur — the titus-avestan repetition shape). Dry parse of
    # the file of 2026-12-21: see config/sources/cab-corpus.yml EXPECT.
    #
    # == Alignment with the held Avesta
    #
    # Every stanza naming a Geldner stanza in @corresp ("#GY28.1") carries
    # it as the "geldner" annotation ("Y 28.1"); the titus-avestan pages
    # are keyed by the same Geldner numbers. config/alignments.yml's
    # `avesta` work registers both editions on the geldner-stanza
    # extractor, so `nabu align "Y 28.1"` sets CAB's stanza beside TITUS's
    # lines. CAB's own stanza number rides "stanza".
    #
    # == Licence (read 2026-12-21)
    #
    # The site-wide notice (footer and pages/misc/disclaimer.html),
    # verbatim: "Corpus Avesticum Berolinense © 2018 by Alberto Cantera is
    # licensed under Creative Commons Attribution-NonCommercial-ShareAlike
    # 4.0 International"; the corpus header: "® Corpus Avesticum
    # Berolinense (https://cab.geschkult.fu-berlin.de)" → class nc.
    # robots.txt answers 404 (no rules).
    #
    # == fetch / sync policy
    #
    # Single-file HTTP via Nabu::FileFetch (sha256 pin in .file-fetch.json,
    # attic + mass-deletion guard) — the bartholomae mold, same host.
    class CabCorpus < Nabu::Adapter
      SLUG = "cab-corpus"
      URL = "https://cab.geschkult.fu-berlin.de/exist/apps/cab/modules/get_corpus_xml.xql"
      FILENAME = "cab_linguistic_corpus.xml"
      URN_PREFIX = "urn:nabu:cab-corpus:"
      TITLE_HEAD = "CAB Linguistic Corpus"

      # Geldner's book sigla (the @corresp vocabulary) → names.
      GELDNER_BOOKS = {
        "Y" => "Yasna", "V" => "Videvdad", "Vr" => "Visperad", "Yt" => "Yašt", "Ny" => "Niyāyišn",
        "G" => "Gāh", "A" => "Āfrīnagān", "Vyt" => "Vištāsp Yašt"
      }.freeze
      # The named texts and ceremonies, by book key (before the Geldner name).
      NAMED_BOOKS = {
        "N" => "Nērangestān", "H" => "Hērbedestān", "HN" => "Hādōxt Nask", "VaethaNask" => "Vaēθā Nask",
        "Aog" => "Aogəmadaēcā", "FO" => "Frahang ī Ōīm", "Blocks" => "liturgical formulae",
        "ParagnaLL" => "Paragnā", "VrS" => "Visperad", "YR" => "Yasna Rapithwin"
      }.freeze

      # The genre facet (config/kind_map.yml folds it): the two meta-ritual
      # treatises, the glossary, the formula blocks; everything else is the
      # Avestan liturgy.
      GENRES = {
        "N" => "ritual treatise", "H" => "ritual treatise", "FO" => "glossary", "Blocks" => "liturgical formula"
      }.freeze
      LITURGY = "Avestan liturgy"

      # The avestan-stage facet, the titus-avestan rule's shape: the Yasna
      # books carry the Gāthās and the Yasna Haptaŋhāiti beside Young
      # Avestan chapters; the treatises, the glossary, the formula blocks
      # and the Paragnā quote Gathic lines — no claim for those. Every other
      # book is Young Avestan (the TITUS division).
      MIXED_STAGE = %w[Y YR N H FO Blocks ParagnaLL].freeze
      YOUNG = "young-avestan"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "CAB Linguistic Corpus — the Avestan texts, Corpus Avesticum Berolinense edition",
        license: "CC BY-NC-SA 4.0 (class nc). Site-wide notice, verbatim (cab.geschkult.fu-berlin.de, " \
                 "read 2026-12-21): \"Corpus Avesticum Berolinense © 2018 by Alberto Cantera is licensed " \
                 "under Creative Commons Attribution-NonCommercial-ShareAlike 4.0 International\"",
        license_class: "nc",
        upstream_url: URL,
        parser_family: "cab-tei",
        credit: "Corpus Avesticum Berolinense (Alberto Cantera, Freie Universität Berlin)"
      )

      class << self
        def manifest = MANIFEST

        def remote_probe_strategy = :http_zip

        def http_probe_targets
          [Nabu::Adapter::HttpProbeTarget.new(
            label: FILENAME, zip_url: URL, metadata_url: nil,
            state_subdir: "", state_file: Nabu::FileFetch::STATE_FILE
          )]
        end
      end

      def initialize
        super
        @books = {}
      end

      # One ref per book. Discover reads the file (2.5 MB, DOM) once per
      # workdir; parse reuses the grouping.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = corpus_path(workdir) or return
        books_for(path).each do |book|
          yield Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{book.key}", path: path,
                                      metadata: { "book" => book.key })
        end
      end

      # Empty blocks (no letters), skipped by rule.
      def discovery_skips(workdir)
        path = corpus_path(workdir) or return Nabu::Adapter::DiscoverySkips.new
        empty = books_for(path).sum { |book| book.blocks.count { |b| !b.text.match?(/\p{L}/) } }
        Nabu::Adapter::DiscoverySkips.new(
          skipped_by_rule: empty,
          notes: empty.zero? ? [] : ["#{empty} empty <ab> block(s) (no letters) skipped by rule"]
        )
      end

      def parse(document_ref)
        key = document_ref.metadata.fetch("book")
        book = books_for(document_ref.path).find { |b| b.key == key } ||
               raise(Nabu::ParseError, "#{SLUG}: no book #{key} in #{document_ref.path}")
        blocks = book.blocks.select { |b| b.text.match?(/\p{L}/) }
        raise Nabu::ParseError, "#{SLUG}: book #{key} holds no text" if blocks.empty?

        document = Nabu::Document.new(
          urn: document_ref.id, language: majority_language(blocks), canonical_path: document_ref.path,
          title: "#{TITLE_HEAD} — #{book_name(book)} (#{key})", metadata: metadata_for(book)
        )
        seen = Hash.new(0)
        blocks.each_with_index do |block, sequence|
          base = block.id || [block.stanza, block.upstream_language || "av"].compact.join(".")
          occurrence = (seen[base] += 1)
          tail = occurrence > 1 ? "#{base}##{occurrence}" : base
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{tail}", language: block.language,
                                        text: block.text, sequence: sequence,
                                        annotations: annotations_for(block, occurrence))
        end
        document
      end

      def fetch(workdir, progress: nil, force: false)
        result = Nabu::FileFetch.sync!(
          url: URL, dir: workdir, filename: FILENAME,
          attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress,
          guard: ->(doomed) { guard_mass_deletion!(workdir, doomed, force: force) }
        )
        FetchReport.new(sha: result.sha, fetched_at: Time.now, notes: attic_notes(result.atticked))
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "#{SLUG} fetch failed into #{workdir}: #{e.message}"
      end

      private

      def corpus_path(workdir)
        path = Dir.glob(File.join(workdir, "**", FILENAME)).reject { |p| p.include?("/#{ATTIC_DIRNAME}/") }.min
        path && File.expand_path(path)
      end

      def books_for(path)
        @books[path] ||= CabCorpusParser.new.books(SourceRead.utf8_file(path, label: SLUG), label: SLUG)
      end

      # The named text; else the book's Geldner book (and Yašt number) when
      # its stanzas name one; else CAB's own siglum.
      def book_name(book)
        return NAMED_BOOKS.fetch(book.key) if NAMED_BOOKS.key?(book.key)

        refs = book.blocks.flat_map(&:geldner).uniq
        books = refs.map { |ref| ref.split.first }.uniq
        if books.size == 1 && GELDNER_BOOKS.key?(books.first)
          name = GELDNER_BOOKS.fetch(books.first)
          chapters = refs.map { |ref| ref.split.last.split(".").first }.uniq
          return books.first == "Yt" && chapters.size == 1 ? "#{name} #{chapters.first}" : name
        end
        book.key
      end

      def metadata_for(book)
        facets = { "genre" => { "value" => GENRES.fetch(book.key, LITURGY) } }
        facets["avestan-stage"] = { "value" => YOUNG } unless MIXED_STAGE.include?(book.key)
        { "book" => book.key, "text" => book.text_id, "facets" => facets }.compact
      end

      def majority_language(blocks)
        blocks.map(&:language).tally.max_by { |language, count| [count, language == "ave" ? 1 : 0] }.first
      end

      def annotations_for(block, occurrence)
        {
          "stanza" => block.stanza, "block" => block.id, "type" => block.type, "n" => block.n,
          "geldner" => block.geldner.empty? ? nil : block.geldner,
          "stanza_corresp" => block.stanza_corresp, "same_as" => block.same_as,
          "corresp" => block.corresp, "quote" => block.quote,
          "speaker" => block.speakers.empty? ? nil : block.speakers.join("; "),
          "upstream_language" => %w[paz pes].include?(block.upstream_language) ? block.upstream_language : nil,
          "repetition" => occurrence > 1 ? occurrence : nil
        }.compact
      end
    end
  end
end
