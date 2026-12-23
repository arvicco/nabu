# frozen_string_literal: true

require_relative "tischendorf_parser"
require_relative "opengnt"
require_relative "source_read"

module Nabu
  module Adapters
    # Tischendorf's eighth edition of the Greek New Testament with
    # morphology (morphgnt/tischendorf-data, version 2.8, 2019): Constantin
    # von Tischendorf's Novum Testamentum Graece, editio octava critica
    # maior (Leipzig 1869–1872), the text without the apparatus, as G. Clint
    # Yale keyed it, with parsings, Strong's numbers and two lemmas by Ulrik
    # Sandborg-Petersen (ported from Maurice A. Robinson's analysed
    # Westcott–Hort text, then checked by hand). The nineteenth-century
    # critical text beside the held twentieth-century ones (sblgnt, opengnt,
    # macula-greek) and the Byzantine text (rp-byzantine) — distinct
    # editions, never a dedupe. PROIEL's greek-nt treebank annotates the
    # same Tischendorf text in part; this is the whole edition.
    #
    # == Which repository
    #
    # morphgnt/tischendorf is the development repository (Beta-code text
    # files, code, consistency queries); its README sends readers to
    # morphgnt/tischendorf-data, where each release is published: word-per-
    # line files in Beta code and in Unicode NFC for every version 1.0–2.8,
    # and an OSIS XML of 2.8. The fetch takes the release repository, sparse
    # to the current version, so the text is upstream's own Unicode and no
    # Beta-code conversion of ours stands between it and the library.
    #
    # == Delivery grains (enumerated at fixture time, 2026-12-23)
    #
    # In tischendorf-data: word-per-line/<version>/{BETA,Unicode}/ for 15
    # versions, OSIS-XML/2.8/ (one 11.5 MB file of the same words), the root
    # README.md. Fetched (SPARSE): word-per-line/2.8/ and README.md; the
    # older versions and the OSIS file never reach canonical/.
    # - word-per-line/2.8/Unicode/<BOOK>.txt — THE documents (27 books);
    # - SKIPPED BY RULE (discovery_skips): word-per-line/2.8/BETA/<BOOK>.txt
    #   (the same words in Beta code), README.txt, README-short.txt and
    #   parsing.txt (documentation), the root README.md. Anything else is
    #   UNRECOGNIZED, never dropped silently.
    #
    # == Identity (FROZEN minting) — the sblgnt conventions
    #
    # One document per book on the sblgnt stems (urn:nabu:tischendorf:matt
    # … :rev), passages <doc-urn>:<chapter>.<verse>, so the edition files
    # under the New Testament book works and aligns in the nt hub. The
    # edition prints John 7:53–8:11 twice — first unaccented, then accented
    # in the running text. The accented run stays in John; the first run
    # is its own document, urn:nabu:tischendorf:john-first-form (joins no
    # book work). Any other book printing a verse twice would split the
    # same way; a verse printed three times is a ParseError.
    #
    # == Text and annotations
    #
    # The passage text is the printed text (kethiv) of the verse's words,
    # punctuation attached, single-space joined. Annotations: "citation"
    # (upstream's book code and C:V) and "tokens", one per word: "form"
    # (the printed word, punctuation off), "qere" (the editor's corrected
    # reading, only where it differs: 11 words in the whole edition),
    # "rmac" (Robinson's parsing, which follows the qere), "strong"
    # (G-prefixed), "lemma" (the ANLEX lemma — the finer, later lexicon),
    # "strongs_lemma" (the Strong's-dictionary lemma, only where it
    # differs) and "break" (P paragraph / C chapter, on the word that opens
    # it; Tischendorf's chapter breaks do not always fall on the verse
    # numbering's — Rev 12:18 opens his chapter 13).
    #
    # == Dating (the mining law)
    #
    # The edition years ride the metadata ("edition_year": 1869 for the
    # Gospels, volume 1; 1872 for Acts to Revelation, volume 2). Each book's
    # attributed composition era is ruled in config/work_eras.yml, keyed on
    # metadata "book" (the stem) — class composition; the pericope's first
    # form is declared there without an era.
    #
    # == License
    #
    # Public domain → license_class "open". Verbatim (README.txt of 2.8):
    # "This text and its analysis are in the Public Domain. Copy freely."
    # (README-short.txt: "The text and its analysis are in the Public
    # Domain. Copy freely.").
    #
    # == Reconciliation (fixture-time census of version 2.8, 2026-12-23)
    #
    # Upstream advertises no word or verse count. Read here: 27 Unicode
    # files, 137,711 word lines, 7,951 verse runs = 7,939 distinct verses +
    # the 12 verses of the pericope's first form. Expected: 28 documents /
    # 7,951 passages / 137,711 tokens; discovery_skips on the full tree 27
    # (BETA) + 3 (README.txt, README-short.txt, parsing.txt) + 1 (README.md)
    # = 31 skipped by rule, 0 unrecognized.
    #
    # == fetch
    #
    # The shared git path, sparse to SPARSE. Not pinned: the repository
    # has been dormant since the 2.8 release (2019-02-05); a new release
    # would arrive as a new version directory and need a code change here.
    class Tischendorf < Nabu::Adapter
      VERSION = "2.8"
      VERSION_DIR = File.join("word-per-line", VERSION).freeze
      TEXT_DIR = File.join(VERSION_DIR, "Unicode").freeze
      SPARSE = ["/#{VERSION_DIR}/", "/README.md"].freeze

      URN_PREFIX = "urn:nabu:tischendorf:"
      LANGUAGE = "grc"
      EDITION_NAME = "Tischendorf, Novum Testamentum Graece, editio octava critica maior (Leipzig 1869–1872), " \
                     "morphgnt version #{VERSION}".freeze

      # Upstream's book codes in canonical order (Matthew … Revelation).
      BOOK_CODES = %w[MT MR LU JOH AC RO 1CO 2CO GA EPH PHP COL 1TH 2TH 1TI 2TI TIT PHM HEB JAS
                      1PE 2PE 1JO 2JO 3JO JUDE RE].freeze
      BOOKS = BOOK_CODES.each_with_index.to_h { |code, index| [code, Opengnt::BOOKS.fetch(40 + index)] }.freeze
      # Volume 1 (1869) holds the Gospels; volume 2 (1872) the rest.
      GOSPELS = %w[MT MR LU JOH].freeze
      FIRST_FORM = "first"

      SKIP_RULES = [
        [%r{\A#{Regexp.escape(VERSION_DIR)}/BETA/[^/]+\.txt\z}, "the same words in Beta code"],
        [%r{\A#{Regexp.escape(VERSION_DIR)}/(?:README|README-short|parsing)\.txt\z}, "release documentation"],
        [/\AREADME\.md\z/, "the repository README"]
      ].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "tischendorf",
        name: "Tischendorf's 8th edition Greek New Testament with morphology (morphgnt 2.8)",
        license: "Public domain (README.txt verbatim: \"This text and its analysis are in the Public " \
                 "Domain. Copy freely.\")",
        license_class: "open",
        upstream_url: "https://github.com/morphgnt/tischendorf-data",
        parser_family: "tischendorf-wpl"
      )

      def self.manifest
        MANIFEST
      end

      # One DocumentRef per book file, plus one for the first form of a run
      # the book prints twice; sorted by urn.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        Dir.glob(File.join(workdir, TEXT_DIR, "*.txt")).flat_map { |path| refs(path) }.sort_by(&:id).each(&block)
      end

      def discovery_skips(workdir)
        notes = []
        skipped = 0
        unknown = 0
        tree_files(workdir).grep_v(%r{\A#{Regexp.escape(TEXT_DIR)}/[^/]+\.txt\z}).each do |rel|
          rule = SKIP_RULES.find { |pattern, _| pattern.match?(rel) }
          if rule
            skipped += 1
            notes << "#{rule[1]}: #{rel}"
          else
            unknown += 1
            notes << "unexpected file in the release tree: #{rel}"
          end
        end
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: skipped, unrecognized: unknown, notes: notes)
      end

      def parse(document_ref)
        meta = document_ref.metadata
        main, first = parser.split_repeats(parser.verses(parser.words(document_ref.path)))
        verses = meta["part"] == FIRST_FORM ? first : main
        document = Nabu::Document.new(urn: document_ref.id, language: LANGUAGE, title: meta.fetch("title"),
                                      canonical_path: document_ref.path, metadata: document_metadata(meta))
        verses.each { |verse| document << passage(document_ref.id, meta.fetch("code"), verse, document.size) }
        raise ParseError, "#{document_ref.path}: no verses" if document.empty?

        document
      rescue Nabu::ValidationError => e
        raise ParseError, "tischendorf #{document_ref.id}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force, sparse: SPARSE)
      end

      private

      def repo_url
        manifest.upstream_url
      end

      def parser
        @parser ||= TischendorfParser.new
      end

      def refs(path)
        code = File.basename(path, ".txt")
        stem, name = BOOKS.fetch(code) do
          raise ParseError, "tischendorf #{path}: #{code} is not a New Testament book code"
        end
        base = { "code" => code, "language" => LANGUAGE }
        refs = [ref(path, stem, base.merge("title" => name, "book" => stem, "part" => "main"))]
        first = repeated_run(path)
        if first
          refs << ref(path, "#{stem}-first-form",
                      base.merge("title" => "#{name} #{first} (the first, unaccented form)",
                                 "book" => "#{stem}-first-form", "part" => FIRST_FORM))
        end
        refs
      end

      def ref(path, tail, metadata)
        Nabu::DocumentRef.new(source_id: manifest.id, id: "#{URN_PREFIX}#{tail}", path: File.expand_path(path),
                              metadata: metadata)
      end

      # "7:53–8:11" when the book prints a verse run twice (read from the
      # reference column alone), else nil.
      def repeated_run(path)
        keys = SourceRead.utf8_lines(path, label: "tischendorf").filter_map { |line| line[/\A\S+ (\d+:\d+)\./, 1] }
        runs = keys.chunk_while { |a, b| a == b }.map(&:first)
        repeated = runs.tally.select { |_, n| n > 1 }.keys
        return nil if repeated.empty?

        "#{repeated.first}–#{repeated.last}"
      end

      def document_metadata(meta)
        code = meta.fetch("code")
        out = { "book" => meta.fetch("book"), "code" => code, "edition" => EDITION_NAME,
                "edition_year" => GOSPELS.include?(code) ? 1869 : 1872, "text_version" => VERSION }
        out["first_form"] = true if meta["part"] == FIRST_FORM
        out
      end

      def passage(doc_urn, code, verse, sequence)
        Nabu::Passage.new(
          urn: "#{doc_urn}:#{verse.key}", language: LANGUAGE, text: verse.text, sequence: sequence,
          annotations: { "citation" => "#{code} #{verse.chapter}:#{verse.verse}",
                         "tokens" => verse.words.map { |word| parser.token(word) } }
        )
      end

      def tree_files(workdir)
        return [] unless File.directory?(workdir)

        Dir.glob("**/*", File::FNM_DOTMATCH, base: workdir)
           .select { |rel| File.file?(File.join(workdir, rel)) }
           .select { |rel| in_cone?(rel) }
           .sort
      end

      # The sparse cone is the whole fetched tree: a file outside it (git
      # and fetch bookkeeping, the attic) is never upstream content.
      def in_cone?(rel)
        SPARSE.any? { |entry| entry.end_with?("/") ? rel.start_with?(entry[1..]) : rel == entry[1..] }
      end
    end
  end
end
