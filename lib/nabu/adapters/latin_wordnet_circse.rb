# frozen_string_literal: true

require_relative "../normalize"
require_relative "source_read"
require_relative "lila_ttl_stream"

module Nabu
  module Adapters
    # Latin WordNet, CIRCSE revision — the manually revised Latin WordNet of
    # the LiLa project (github.com/CIRCSE/latinWordnet-revision): Minozzi's
    # Latin WordNet re-checked lemma by lemma against the Oxford Latin
    # Dictionary, Lewis & Short and Georges, and re-mapped from Princeton
    # WordNet 1.6 to the 3.1 synset ids (the Open English WordNet
    # identifiers, en-word.net/id/oewn-<offset>-<pos>). A word-sense shelf
    # beside the held LiLa lemma bank: every lexical entry names its LiLa
    # lemma (or hypolemma) as its canonical form, so the shelf is joined to
    # the lemma bank BY IDENTIFIER, not by spelling.
    #
    # == The file (one Turtle export, lwn31.ttl, 47,819,551 bytes)
    #
    # OntoLex-Lemon in the compact CIRCSE Turtle hand, one statement per
    # paragraph. Three node kinds, each statement possibly repeated for the
    # same subject further down the file (an entry's later senses accrete in
    # a second "wordnetLexicalEntry:h_1008 ontolex:evokes …" statement):
    #
    #   wordnetLexicalEntry:l_391   rdfs:label "babylon";
    #                               ontolex:canonicalForm lilaLemma:391
    #   wordnetLexicalSense:l_391_08936605-n
    #                               ontolex:isSenseOf      → the entry
    #                               ontolex:isLexicalizedSenseOf → the synset
    #                               vs:term_status "reviewed"
    #   wordnetSynset:08936605-n    skos:definition "the chief city of …";
    #                               wn:<relation> wordnetSynset:… (22 kinds:
    #                               hypernym, hyponym, similar, part_holonym …)
    #
    # Census of the release pinned below (dry parse of the full file,
    # 2026-12-13): 15,295 lexical entries (14,913 on a LiLa lemma, 382 on a
    # LiLa hypolemma — participles and the like), 63,824 senses, 68,394
    # synsets every one with an English definition, 89,278 synset relations
    # of 22 kinds. Every sense reads term_status "reviewed" — the repository
    # README: "This repository provides manually revised/added lemma-synset
    # pairs only". Reconciliation: the file declares 15,295
    # ontolex:LexicalEntry nodes; accepted 15,295, skipped 0. Every entry's
    # canonical form resolves to an id in the held LiLa lemma bank (15,295
    # of 15,295 against the 2026-10-19 dump, labels agreeing).
    #
    # == The shelf shape
    #
    # One DictionaryEntry per LEXICAL ENTRY (entry_id = the upstream local
    # name, "l_391" / "h_1008" — stable and unique, homographs stay apart
    # because LiLa keeps them apart). The body lists the senses in file
    # order: the synset id, its definition (the Princeton/Open English
    # WordNet gloss the export carries), then the synset's relations, each
    # target named by the Latin lemmas this file attaches to it (or by its
    # definition, shortened, when no Latin lemma evokes it), eight targets
    # per relation before the rest are counted. The gloss is
    # the first sense's definition. annotations carry the LiLa join key
    # ("lila_lemma", the full IRI the lemma bank mints) and the synset ids.
    #
    # Upstream grains: the one Turtle file is the only data file (README.md
    # is the grant). Nothing is rejected.
    #
    # == Licence (read first-hand 2026-12-13)
    #
    # README "## Copyright": "This resource is licensed under a Creative
    # Commons Attribution-NonCommercial-ShareAlike 4.0 International
    # License." The Turtle file's own Lexicon node names
    # dct:license <http://www.wikidata.org/entity/Q18199165> (CC BY-SA 4.0).
    # The two disagree; the stricter, the README's non-commercial grant, is
    # taken → class nc.
    #
    # == Fetch
    #
    # Sparse GitFetch of the file + README, pinned to the release tag the
    # counts were taken at — v2.0, commit 4e91d7ffe8 (2026-07-20; earlier
    # releases v1.5 2023-01-23, v1.0 2020-09-15). The revision is ongoing; a
    # re-pin to a later release is a deliberate one-line change with a
    # fresh count.
    class LatinWordnetCircse < Nabu::Adapter
      REPO_URL = "https://github.com/CIRCSE/latinWordnet-revision"
      RELEASE_TAG = "v2.0"

      DICTIONARY_SLUG = "latin-wordnet-circse"
      LANGUAGE = "lat"
      TITLE = "Latin WordNet (CIRCSE revision, LiLa)"
      DATA_FILE = "lwn31.ttl"
      SPARSE_PATHS = [DATA_FILE, "README.md"].freeze

      LWN_ID = "http://lila-erc.eu/data/lexicalResources/LatinWordNet/id/"
      ENTRY_BASE = "#{LWN_ID}LexicalEntry/".freeze
      SENSE_BASE = "#{LWN_ID}LexicalSense/".freeze
      SYNSET_BASE = "#{LWN_ID}LexicalConcept/".freeze
      WN = "https://globalwordnet.github.io/schemas/wn#"
      RDFS_LABEL = "http://www.w3.org/2000/01/rdf-schema#label"
      SKOS_DEFINITION = "http://www.w3.org/2004/02/skos/core#definition"
      ONTOLEX = "http://www.w3.org/ns/lemon/ontolex#"
      CANONICAL_FORM = "#{ONTOLEX}canonicalForm".freeze
      IS_SENSE_OF = "#{ONTOLEX}isSenseOf".freeze
      IS_LEXICALIZED_SENSE_OF = "#{ONTOLEX}isLexicalizedSenseOf".freeze

      # How many relation targets one relation line names before it counts
      # the rest, and how long a target definition may run when no Latin
      # lemma names the target — a reading aid, never a cut of the sense
      # itself (the sense's own definition is always whole).
      TARGETS_SHOWN = 8
      TARGET_GLOSS_CHARS = 60

      POS_NAMES = { "n" => "noun", "v" => "verb", "a" => "adjective", "s" => "adjective satellite",
                    "r" => "adverb" }.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: DICTIONARY_SLUG,
        name: "Latin WordNet — CIRCSE revision (LiLa: Linking Latin)",
        license: "CC BY-NC-SA 4.0 (README \"## Copyright\", read 2026-12-13: \"This resource is " \
                 "licensed under a Creative Commons Attribution-NonCommercial-ShareAlike 4.0 " \
                 "International License\"; the Turtle file's Lexicon node names CC BY-SA 4.0 — the " \
                 "stricter README grant is taken)",
        license_class: "nc",
        upstream_url: REPO_URL,
        parser_family: "lila-ttl",
        credit: "Latin WordNet revision, CIRCSE (Università Cattolica del Sacro Cuore) for the LiLa " \
                "project — Litta, Testori, Carboni, Petrogalli, Fratellini, Pedonese, Franzini et al.; " \
                "cite Mambrini, Passarotti, Litta & Moretti 2021, doi:10.3233/SSW210032."
      )

      def self.manifest
        MANIFEST
      end

      def self.content_kind = :dictionary

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = File.join(workdir, DATA_FILE)
        return unless File.file?(path)

        yield Nabu::DocumentRef.new(
          source_id: DICTIONARY_SLUG, id: "#{DICTIONARY_SLUG}:#{DATA_FILE}",
          path: File.expand_path(path), metadata: { "dictionary" => DICTIONARY_SLUG }
        )
      end

      def parse(document_ref)
        graph = read_graph(document_ref.path)
        raise Nabu::ParseError, "#{document_ref.id}: no lexical entries" if graph[:entries].empty?

        document = Nabu::DictionaryDocument.new(
          slug: DICTIONARY_SLUG, language: LANGUAGE, title: TITLE, canonical_path: document_ref.path
        )
        lemmas_by_synset = lemmas_by_synset(graph)
        graph[:entries].each do |entry_id, entry|
          document << build_entry(entry_id, entry, graph, lemmas_by_synset)
        end
        document
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force,
                   ref: release_tag, sparse: SPARSE_PATHS)
      end

      private

      # Seams for tests (the house local-git pattern).
      def repo_url
        REPO_URL
      end

      def release_tag
        RELEASE_TAG
      end

      # One streamed pass over the file into three small tables (insertion
      # order = file order, the stability the loader's upsert rests on):
      # entries {id => {label:, lemma:, senses: [synset ids]}}, senses
      # {id => {entry:, synset:}}, synsets {id => {definition:, relations:}}.
      def read_graph(path)
        graph = { entries: {}, senses: {}, synsets: {} }
        lines = SourceRead.utf8_lines(path, label: DICTIONARY_SLUG)
        LilaTtlStream.new.each_statement(lines) { |statement| absorb(graph, statement) }
        graph[:senses].each_value do |sense|
          entry = graph[:entries][sense[:entry]] or next
          entry[:senses] << sense[:synset] if sense[:synset] && !entry[:senses].include?(sense[:synset])
        end
        graph[:entries].select! { |_, entry| entry[:label] }
        graph
      end

      def absorb(graph, statement)
        subject = statement.subject
        if subject.start_with?(ENTRY_BASE)
          absorb_entry(graph, subject.delete_prefix(ENTRY_BASE), statement)
        elsif subject.start_with?(SENSE_BASE)
          absorb_sense(graph, subject.delete_prefix(SENSE_BASE), statement)
        elsif subject.start_with?(SYNSET_BASE)
          absorb_synset(graph, subject.delete_prefix(SYNSET_BASE), statement)
        end
      end

      def absorb_entry(graph, id, statement)
        entry = graph[:entries][id] ||= { label: nil, lemma: nil, senses: [] }
        case statement.predicate
        when RDFS_LABEL then entry[:label] ||= statement.object
        when CANONICAL_FORM then entry[:lemma] ||= statement.object
        end
      end

      def absorb_sense(graph, id, statement)
        sense = graph[:senses][id] ||= { entry: nil, synset: nil }
        case statement.predicate
        when IS_SENSE_OF then sense[:entry] = statement.object.delete_prefix(ENTRY_BASE)
        when IS_LEXICALIZED_SENSE_OF then sense[:synset] = statement.object.delete_prefix(SYNSET_BASE)
        end
      end

      def absorb_synset(graph, id, statement)
        synset = graph[:synsets][id] ||= { definition: nil, relations: [] }
        predicate = statement.predicate
        if predicate == SKOS_DEFINITION
          synset[:definition] ||= statement.object
        elsif predicate.start_with?(WN) && statement.object.start_with?(SYNSET_BASE)
          synset[:relations] << [predicate.delete_prefix(WN).tr("_", " "), statement.object.delete_prefix(SYNSET_BASE)]
        end
      end

      # synset id => the Latin lemma labels that evoke it, entry order.
      def lemmas_by_synset(graph)
        index = Hash.new { |hash, key| hash[key] = [] }
        graph[:entries].each_value do |entry|
          entry[:senses].each { |synset| index[synset] << entry[:label] unless index[synset].include?(entry[:label]) }
        end
        index
      end

      def build_entry(entry_id, entry, graph, lemmas_by_synset)
        label = entry[:label]
        lines = [header_line(entry)]
        entry[:senses].each_with_index do |synset_id, index|
          lines.concat(sense_lines(index + 1, synset_id, graph[:synsets], lemmas_by_synset))
        end
        first = entry[:senses].map { |id| graph[:synsets].dig(id, :definition) }.compact.first
        annotations = { "synsets" => entry[:senses] }
        annotations["lila_lemma"] = entry[:lemma] if entry[:lemma]
        Nabu::DictionaryEntry.new(
          entry_id: entry_id, key_raw: label, language: LANGUAGE,
          headword: Normalize.nfc(label),
          headword_folded: Normalize.search_form(label, language: LANGUAGE),
          gloss: first && Normalize.nfc(first),
          body: Normalize.nfc(lines.join("\n")),
          annotations: annotations
        )
      end

      def header_line(entry)
        senses = entry[:senses].size
        line = "Latin WordNet, CIRCSE revision — #{senses} sense#{'s' unless senses == 1} " \
               "(Princeton WordNet 3.1 synsets)."
        entry[:lemma] ? "#{line} LiLa lemma: #{entry[:lemma]}" : line
      end

      def sense_lines(number, synset_id, synsets, lemmas_by_synset)
        synset = synsets[synset_id]
        pos = POS_NAMES[synset_id[/-([a-z])\z/, 1]]
        definition = synset && synset[:definition]
        head = "#{number}. #{synset_id}#{" (#{pos})" if pos}: #{definition || '(no definition in the export)'}"
        relation_lines = (synset ? synset[:relations] : []).group_by(&:first).map do |relation, pairs|
          "   #{relation}: #{targets_text(pairs.map(&:last).uniq, lemmas_by_synset, synsets)}"
        end
        [head, *relation_lines]
      end

      def targets_text(target_ids, lemmas_by_synset, synsets)
        shown = target_ids.first(TARGETS_SHOWN).map do |id|
          lemmas = lemmas_by_synset.fetch(id, [])
          next "#{id} (#{lemmas.first(3).join(', ')})" unless lemmas.empty?

          definition = synsets.dig(id, :definition)
          definition ? "#{id} \"#{shorten(definition)}\"" : id
        end
        rest = target_ids.size - shown.size
        rest.positive? ? "#{shown.join('; ')}; … #{rest} more" : shown.join("; ")
      end

      def shorten(text)
        text.length > TARGET_GLOSS_CHARS ? "#{text[0, TARGET_GLOSS_CHARS - 1].rstrip}…" : text
      end
    end
  end
end
