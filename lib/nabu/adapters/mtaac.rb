# frozen_string_literal: true

require_relative "mtaac_conll_parser"
require_relative "mtaac_lemma_crosswalk"
require_relative "cdli"

module Nabu
  module Adapters
    # The MTAAC gold corpus — Sumerian morphology of Ur III texts, word by
    # word: lemma (citation form + English guide word), the morphological
    # segmentation and the MTAAC morphological tag, over the CDLI
    # transliterations of the tablets (Machine Translation and Automated
    # Analysis of Cuneiform Languages; Chiarcos, Khait, Pagé-Perron,
    # Schenk et al., Information 9(11):290, 2018). A gold annotation
    # source: the passages are the tablets' lines and every word carries
    # its annotation, lemma tier gold (the default). Parser family
    # mtaac-conll (MtaacConllParser).
    #
    # == Two halves, one per directory
    #
    # - morph/to_dict — annotated by hand within MTAAC ("manually
    #   annotated within the MTAAC project, balanced for genres", README);
    #   the lemma is MTAAC's normalized citation form (convention :manual).
    # - morph/external — "annotations automatically derived from the
    #   ETSCRI corpus" (README): ETCSRI's hand annotation of royal
    #   inscriptions projected onto the CDLI transcription of each
    #   exemplar; each file names its ETCSRI composite ("#source: …
    #   annotation: ETCSRI (Q001444)", kept as metadata "etcsri"). The
    #   lemma is the transliterated stem (convention :etcsri). Gold: a
    #   projection of a hand annotation, not a tagger's guess — declared.
    # Rejected grain: morph/to_annotate holds the queue of texts still to
    # annotate — word ids and forms only, no annotation at all (3,075
    # files). Each is counted in discovery_skips by rule, never parsed.
    #
    # == Identity
    #
    # document urn  urn:nabu:mtaac:<P-number>, upstream's own file name
    #               and "#new_text=" id (urn:nabu:mtaac:P100065)
    # passage urn   <document urn>:<line id> — the word ID less its word
    #               number (o.1, r.1', s1.2, .col1.1)
    #
    # Every text is a CDLI tablet: metadata "related" names its CDLI
    # record (urn:nabu:cdli:p100065), the reference edge and the work
    # registry's join — the dates, places, genre and period of the tablet
    # live on that record (and on the Oracc edition where one is held),
    # reached through the link; the MTAAC files carry none of them.
    #
    # == The overlap with the held Oracc gold (counted once)
    #
    # Measured 2026-12-20 against canonical/oracc: 365 of the 371 hand-
    # annotated texts and 396 of the 609 ETCSRI-derived ones are held as
    # Oracc editions of the same tablet (epsd2/admin/ur3, lemma tier gold).
    # The passage text reads in Unicode ATF (MtaacConllParser), so the same
    # line folds to the same key: 4,308 of the 4,995 hand-annotated lines
    # on held tablets and 2,713 of the 2,829 ETCSRI-derived ones have an
    # identical Oracc line on that tablet. The same-sentence link
    # (Store::SameSentenceLinks) counts such a line once — the tablet is
    # one witness (Store::SentenceIdentity's "tablet:" identity, which both
    # sources carry), and config/same_sentence.yml ranks oracc above mtaac,
    # so the Oracc copy stays the counted one. A line the two editions read
    # differently (a restoration, a correction, a broken sign spelled
    # "..." against "x") does not link and counts in both — declared
    # coarseness.
    #
    # == Lemma spellings matched to Oracc's
    #
    # The lemma conventions differ in places (MTAAC gig, iti against Oracc
    # giŋ, itud; the ETCSRI half cites transliterated stems, arad₂,
    # dub-sar). MtaacLemmaCrosswalk holds the mapping, rule by rule, with
    # its census: a token whose (lemma, sense) it lists takes the Oracc
    # citation form as its "lemma" and keeps MTAAC's own as "lemma_mtaac",
    # so the two layers' lemma keys meet in the lemma index. Personal names
    # and words the two sides analyse differently stay as MTAAC has them.
    #
    # == Upstream count reconciliation (branch workflow, commit 66e0643e,
    # 2021-12-15, the repository's last change)
    #
    # README (2020-11-21): "15,502 tokens (372 texts) with morphological
    # annotation from the Ur III corpus, manually annotated" and "9,075
    # tokens (610 texts) … automatically derived from the ETSCRI corpus".
    # The tree serves 371 files in to_dict (16,037 word rows — the hand
    # half grew after the README count) and 609 in external (9,075 word
    # rows, exactly the README's tokens); the one-text differences are not
    # in the tree. Dry parse of the whole tree through this adapter
    # (2026-12-20): 977 documents (371 + 606) / 10,461 passages / 25,110
    # words, 22,471 of them lemma-bearing, 0 errors. Skipped by rule: the
    # 3,075 to_annotate files (discovery) and three external files that are
    # the header alone (P432299, P432323, P432355; parse, DocumentSkipped).
    # Two word rows carry no word (an all-"_" row in P100723, a formless
    # placeholder in P101455) and read as nothing. to_dict/
    # reduce-to-first.sh, progress.json and settings.json are tooling, not
    # texts. The master branch is an older state (202 to_dict files, no
    # external).
    #
    # == License (provenance facts)
    #
    # README: "To the extent possible under law, the person who associated
    # CC0 with MTAAC Gold Corpus has waived all copyright and related or
    # neighboring rights to MTAAC Gold Corpus"; LICENSE is the CC0 1.0
    # legal code; the external half is "released to the public domain just
    # like the rest", ETCSRI (Zólyomi, Tanos, Sövegjártó) credited. → open.
    class Mtaac < Adapter
      REPO_URL = "https://github.com/cdli-gh/mtaac_gold_corpus"
      # The default branch (static since 2021-12-15, commit 66e0643e); the
      # external half exists only here, never on master.
      BRANCH = "workflow"
      LANGUAGE = "sux"
      URN_PREFIX = "urn:nabu:mtaac:"
      PRODUCER = "mtaac"
      # directory => [lemma convention, metadata "annotation"]
      HALVES = {
        "morph/to_dict" => [:manual, "manual"],
        "morph/external" => [:etcsri, "etcsri-projected"]
      }.freeze
      QUEUE = "morph/to_annotate"
      P_NUMBER = /\AP\d{6}\z/

      MANIFEST = Nabu::SourceManifest.new(
        id: "mtaac",
        name: "MTAAC gold corpus — Sumerian morphology of Ur III texts",
        license: "CC0 1.0 (README, verbatim: \"To the extent possible under law, the person who associated " \
                 "CC0 with MTAAC Gold Corpus has waived all copyright and related or neighboring rights to " \
                 "MTAAC Gold Corpus\"; LICENSE: CC0 1.0 Universal)",
        license_class: "open",
        upstream_url: REPO_URL,
        parser_family: "mtaac-conll"
      )

      def self.manifest = MANIFEST

      # The CDLI record edge (metadata "related").
      def self.reference_edges? = true

      def self.reference_producer(catalog:, journal:)
        LibraryReferences.new(catalog: catalog, journal: journal, producer: PRODUCER)
      end

      # One DocumentRef per annotated file, sorted by urn; the half rides
      # the ref's metadata.
      def discover(workdir, &)
        return enum_for(:discover, workdir) unless block_given?

        HALVES.flat_map do |dir, (convention, annotation)|
          conll_files(workdir, dir).map do |path|
            DocumentRef.new(source_id: manifest.id, id: "#{URN_PREFIX}#{File.basename(path, '.conll')}",
                            path: File.expand_path(path),
                            metadata: { "convention" => convention.to_s, "annotation" => annotation })
          end
        end.sort_by(&:id).each(&)
      end

      # The to_annotate queue (no annotation) is skipped by rule.
      def discovery_skips(workdir)
        queued = conll_files(workdir, QUEUE)
        Nabu::Adapter::DiscoverySkips.new(
          skipped_by_rule: queued.size,
          notes: queued.empty? ? [] : ["#{queued.size} #{QUEUE} files: texts queued for annotation, no annotation"]
        )
      end

      def parse(document_ref)
        path = document_ref.path
        convention = document_ref.metadata.fetch("convention").to_sym
        text = parser.parse_file(path, convention: convention)
        number = File.basename(path, ".conll")
        unless text.id == number && number.match?(P_NUMBER)
          raise ParseError, "#{path}: declares #{text.id.inspect}, not its file's P-number #{number}"
        end

        build(document_ref, text, number)
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force, ref: BRANCH)
      end

      private

      # Seam for tests (the house local-git pattern).
      def repo_url = REPO_URL

      def parser
        @parser ||= MtaacConllParser.new
      end

      def conll_files(workdir, dir)
        Dir.glob(File.join(workdir, dir, "*.conll"))
      end

      def build(document_ref, text, number)
        document = Nabu::Document.new(urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
                                      title: number, metadata: metadata(document_ref, text, number))
        text.lines.each do |line|
          line_text = MtaacConllParser.text(line.tokens)
          next if line_text.empty? # a line of formless placeholders only: nothing to read

          tokens = line.tokens.map { MtaacLemmaCrosswalk.apply(_1) }
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{line.id}", language: LANGUAGE,
                                        text: line_text, annotations: { "tokens" => tokens },
                                        sequence: document.passages.size)
        end
        if document.passages.empty?
          # Three external files are the header alone (P432299, P432323,
          # P432355): counted, never quarantined.
          raise Nabu::DocumentSkipped.new("#{number}: header only, no words upstream", reason: "header-only file")
        end

        document
      end

      def metadata(document_ref, text, number)
        {
          "cdli_p" => number,
          "related" => [Cdli.urn_for(number)],
          "annotation" => document_ref.metadata["annotation"],
          "etcsri" => text.source_note.to_s[/ETCSRI \((Q\d{6})\)/, 1],
          "source_note" => text.source_note
        }.compact
      end
    end
  end
end
