# frozen_string_literal: true

require_relative "korp_jsonl_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # The Agricola adapter: the Morpho-Syntactic Database of Mikael
    # Agricola's Works (Mikael Agricolan teosten morfosyntaktinen
    # tietokanta; University of Turku, Finnish department, with the
    # Institute for the Languages of Finland — Kielipankki Korp version 1.1,
    # urn:nbn:fi:lb-2019121803, metadata urn:nbn:fi:lb-2019121804). The
    # Finnish parts of Agricola's nine works — Abckiria (1543), Rucouskiria
    # (1544), Se Wsi Testamenti (1548), Käsikiria, Messu and Piina (1549),
    # Dauidin Psaltari and Weisut ia Ennustoxet (1551), Ne Prophetat (1552)
    # — coded and annotated by hand 2004–2008 on the model of the Finnish
    # Dialect Syntax Archive: every word with its lemma (modern dictionary
    # form), part of speech, morphology and syntactic function, foreign
    # words with their language, compound tenses marked; every unit placed
    # by work page and Bible verse. 522,237 Korp tokens / 38,222 sentences /
    # 73 text files.
    #
    # The TEXT is held already (vks, VKS_AGRICOLA, keyed from the same
    # Kotus files); this source adds the hand-made annotation layer, kept
    # verbatim (no-derivatives licence), as its own documents.
    #
    # == Upstream and grains (the acquisition route)
    #
    # Korp only (no download): Nabu::KorpFetch harvests the nine version-1.1
    # corpora AGRICOLA_<WORK> with every token attribute landed verbatim
    # (elide_equal: false — a null lemma is "no lemma", never "the word").
    # Grains upstream serves:
    #   corpus (AGRICOLA_<WORK>, 9) — the harvest unit; the older
    #       AGRICOLA_V1_* and AGRICOLA_TEST_* versions of the same works are
    #       NOT harvested (superseded / test builds of the same text)
    #   text file (text_filename, 73: a Bible book, its preface "_ap", the
    #       work's register "_r", a work whole) — THE DOCUMENT
    #   paragraph (paragraph_id = div_id; a verse in the scripture works) —
    #       THE PASSAGE (KorpJsonlParser, code_key paragraph_id)
    #   Korp sentence (sentence_id, numbered within its paragraph) — folded
    #   clause (clause_id, type, depth) — not taken (sub-sentence spans the
    #       kwic rows cannot carry as token ranges) — declared coarse
    #   token — word (text) + lemma, lemmacomp, pos, nrm, type (language),
    #       mrp (morphology), fun (function), com, tunit → the "tokens"
    #       layer; lex (lemma + POS code, derivable) dropped
    #
    # == Reconciliation (census, 2026-12-23)
    #
    # corpus_info: 9 corpora, 522,237 tokens, 38,222 sentences (the
    # resource page's "428,314 word tokens" counts words without
    # punctuation); struct_values text_filename: 73 files (sewsitestamenti
    # 52 · profeetat 9 · psaltari 3 · kasikiria 2 · messu 2 · veisut 2 ·
    # abckiria 1 · piina 1 · rucouskiria 1). Accepted documents = the files
    # served (the hit-total check refuses a short corpus).
    #
    # == Identity
    #
    #   document urn  urn:nabu:agricola:<work>.<file stem, "_GM" dropped,
    #                 lowercased>   (urn:nabu:agricola:sewsitestamenti.1kor)
    #   passage urn   <document urn>:<paragraph_id>   (…:168)
    #
    # == License
    #
    # CC BY-ND 4.0. Kielipankki's Korp configuration for every Agricola
    # corpus (CSCfi/Kielipankki-korp-corpus-config, read 2026-12-23),
    # verbatim: licence name "CC BY-ND 4.0 (PUB)", description "Creative
    # Commons Attribution-NoDerivatives 4.0", licence page
    # urn:nbn:fi:lb-2021120231; IPR holders "Turun yliopisto; Kotimaisten
    # kielten keskus". The resource page: "All versions of this resource
    # are available publicly (PUB)". ND → license_class research_private
    # (the Freising and tipitaka.lk precedent: private research lawful,
    # adaptations not distributed; default-excluded from the MCP surface).
    #
    # == Axes
    #
    # date — the text's text_datefrom/text_dateto (the work's print year)
    # on the :structured lane. author — Mikael Agricola (upstream's own
    # resource name: "Mikael Agricola's works"). work — the corpus's work
    # title. lect — fi, staged fi:old by the date band; tokens typed lat /
    # swe / gre / heb keep their language in the token layer only (the
    # passage reads fi — declared). places — none carried — unplaced.
    #
    # == fetch / sync policy
    #
    # ~38,000 sentences: about two minutes off the VKS harvest rate.
    # Upstream frozen since 2019 → sync_policy manual.
    class Agricola < Nabu::Adapter
      BASE_URL = "https://www.kielipankki.fi/korp/api8"
      WORKS = {
        "ABCKIRIA" => "Abckiria", "RUCOUSKIRIA" => "Rucouskiria", "SEWSITESTAMENTI" => "Se Wsi Testamenti",
        "KASIKIRIA" => "Käsikiria", "MESSU" => "Messu", "PIINA" => "Piina", "PSALTARI" => "Dauidin Psaltari",
        "VEISUT" => "Weisut ia Ennustoxet", "PROFEETAT" => "Ne Prophetat"
      }.freeze
      CORPORA = WORKS.keys.map { |work| "AGRICOLA_#{work}" }.sort.freeze
      ATTRS = %w[word lemma lemmacomp pos nrm type mrp fun com tunit lex].freeze
      TOKEN_KEYS = ["form", "lemma", "compound", "pos", "norm", "lang", "morph", "function", "comment", "tense",
                    nil].freeze
      STRUCTS = %w[text_filename text_title text_date_orig text_datefrom text_dateto div_id paragraph_id
                   sentence_id sentence_type sentence_biblia sentence_loc].freeze
      URN_PREFIX = "urn:nabu:agricola:"
      LANGUAGE = "fi"
      AUTHOR = "Mikael Agricola"

      MANIFEST = Nabu::SourceManifest.new(
        id: "agricola",
        name: "The Morpho-Syntactic Database of Mikael Agricola's Works (Turku and Kotus, via Kielipankki Korp)",
        license: "CC BY-ND 4.0 (Kielipankki's Korp configuration for the Agricola corpora: licence " \
                 "\"CC BY-ND 4.0 (PUB)\" — \"Creative Commons Attribution-NoDerivatives 4.0\", licence page " \
                 "urn:nbn:fi:lb-2021120231). No derivatives: held for private research, the annotation kept " \
                 "verbatim. Credit Mikael Agricolan teosten morfosyntaktinen tietokanta, Turun yliopisto and " \
                 "Kotimaisten kielten keskus, Kielipankki, urn:nbn:fi:lb-2019121803",
        license_class: "research_private",
        upstream_url: "https://urn.fi/urn:nbn:fi:lb-2021051204",
        parser_family: "korp-jsonl"
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "Korp corpus_info (Agricola)", zip_url: "#{BASE_URL}/corpus_info?corpus=#{CORPORA.join(',')}",
          metadata_url: nil, state_subdir: "", liveness_only: true
        )]
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        jsonl_paths(workdir).map { |path| ref(path) }.sort_by(&:id).each(&block)
      end

      def discovery_skips(workdir)
        root = File.join(workdir, KorpFetch::TEXTS_DIR)
        dirs = Dir.exist?(root) ? Dir.children(root).select { |d| File.directory?(File.join(root, d)) } : []
        stray = (dirs - CORPORA).sort
        Nabu::Adapter::DiscoverySkips.new(unrecognized: stray.size,
                                          notes: stray.map { |dir| "corpus outside the Agricola scope: #{dir}" })
      end

      def parse(document_ref)
        text = SourceRead.utf8_file(document_ref.path, label: "agricola")
        units, rows = parser.parse(text, label: document_ref.path)
        meta = document_ref.metadata.merge(text_metadata(rows))
        document = Nabu::Document.new(urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
                                      title: meta["title"] || meta["agricola_file"], metadata: meta.except("title"))
        units.each_with_index do |unit, sequence|
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{unit.citation}", language: LANGUAGE,
                                        text: unit.text, annotations: unit.annotations, sequence: sequence)
        end
        document
      rescue Nabu::ValidationError => e
        raise ParseError, "#{document_ref.path}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        result = Nabu::KorpFetch.sync!(
          base_url: BASE_URL, dir: workdir, attic_dir: File.join(workdir, ATTIC_DIRNAME),
          attrs: ATTRS, structs: STRUCTS, text_key: "text_filename", progress: progress, elide_equal: false,
          guard: ->(doomed) { guard_mass_deletion!(workdir, doomed, force: force) }, **fetch_options
        )
        notes = ["harvested #{result.sentences} sentences / #{result.texts} texts from #{result.corpora.size} corpora",
                 attic_notes(result.atticked)].compact.join("; ")
        FetchReport.new(sha: result.sha, fetched_at: Time.now, notes: notes)
      rescue KorpFetch::Error => e
        raise Nabu::FetchError, "agricola fetch failed into #{workdir}: #{e.message}"
      end

      private

      def fetch_options = { corpora: CORPORA }

      def parser
        @parser ||= KorpJsonlParser.new(code_key: "paragraph_id", token_keys: TOKEN_KEYS,
                                        refs_key: "sentence_biblia", page_key: "sentence_loc")
      end

      def jsonl_paths(workdir)
        Dir.glob(File.join(workdir, KorpFetch::TEXTS_DIR, "*", "*.jsonl"))
      end

      def ref(path)
        corpus = File.basename(File.dirname(path))
        stem = Normalize.nfc(File.basename(path, ".jsonl")).sub(/_GM\z/, "").downcase
        id = "#{URN_PREFIX}#{corpus.delete_prefix('AGRICOLA_').downcase}.#{stem}"
        work = WORKS[corpus.delete_prefix("AGRICOLA_")]
        Nabu::DocumentRef.new(source_id: MANIFEST.id, id: id, path: File.expand_path(path),
                              metadata: { "language" => LANGUAGE, "korp_corpus" => corpus, "work" => work,
                                          "author" => AUTHOR }.compact)
      end

      def text_metadata(rows)
        first = rows.first["structs"]
        meta = { "agricola_file" => first["text_filename"] }
        title = Normalize.nfc(first["text_title"].to_s.strip)
        meta["title"] = title unless title.empty?
        date = envelope(rows.map { |row| row["structs"] })
        meta["date"] = date if date
        meta
      end

      def envelope(structs)
        froms = structs.map { |s| s["text_datefrom"].to_s[0, 4] }.grep(/\A\d{4}\z/).map { |y| Integer(y, 10) }
        tos = structs.map { |s| s["text_dateto"].to_s[0, 4] }.grep(/\A\d{4}\z/).map { |y| Integer(y, 10) }
        return nil if froms.empty? || tos.empty?

        { "not_before" => froms.min, "not_after" => tos.max, "raw" => "Agricola text_datefrom/text_dateto" }
      end
    end
  end
end
