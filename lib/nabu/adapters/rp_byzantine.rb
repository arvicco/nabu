# frozen_string_literal: true

require_relative "rp_byzantine_csv_parser"
require_relative "opengnt"

module Nabu
  module Adapters
    # The Robinson–Pierpont Byzantine Majority Text (byztxt/byzantine-
    # majority-text): Maurice A. Robinson and William G. Pierpont, The New
    # Testament in the Original Greek: Byzantine Textform — the 2018 print
    # edition with the 2023 adjustments (upstream's current text,
    # "rp2018-2023"), with Robinson's variant notes, parsings and Strong's
    # numbers. The Byzantine text form of the Greek New Testament, beside
    # the critical texts already held (sblgnt, opengnt, macula-greek,
    # stepbible-tagnt, tischendorf) — distinct editions, never a dedupe.
    #
    # == Delivery grains (enumerated at fixture time, 2026-12-23)
    #
    # The repository serves four curated editions under editions/ (rp2005
    # and rp2018 — the official prints; rp2005-2019 — the 2019 revision of
    # the 2005 line; rp2018-2023 — the current text), each in CSV and TEI
    # views, plus the Beta-code inputs (data/raw/), the two print PDFs,
    # Robinson's essay, reports, code and specifications. The fetch is a
    # SPARSE GitFetch of the current edition and the LICENSE only; the
    # older editions and everything outside editions/rp2018-2023/ never
    # reach canonical/.
    #
    # Inside the fetched edition:
    # - csv/accented/no-variants/<BOOK>.csv — THE documents: 27 books plus
    #   upstream's two appendix sections, PA.csv (the Pericope Adulterae,
    #   John 7:53–8:11, in the appendix form the print gives beside the
    #   text) and ACT24.csv (Acts 24:6–8 with the longer reading the
    #   Byzantine text does not print);
    # - csv/accented/with-variants and csv/strongs/with-parsing — read as
    #   sidecars of their book (the "apparatus" and "tokens" annotations);
    # - SKIPPED BY RULE (counted in discovery_skips): csv/unaccented and
    #   csv/strongs/no-parsing (lesser views of the same words), the TEI
    #   views tei/accented and tei/unaccented with their whole-New-Testament
    #   files BYZ/byz.xml (the same text as the CSV, word by word
    #   in TEI markup), manifest.json and README.md
    #   (provenance and documentation), the root LICENSE. Anything else is
    #   UNRECOGNIZED, never dropped silently.
    #
    # == Identity (FROZEN minting) — the sblgnt conventions
    #
    # One document per book on the sblgnt stems (urn:nabu:rp-byzantine:
    # matt, …:1cor, …:rev), passages <doc-urn>:<chapter>.<verse>, so the
    # edition files under the New Testament book works and aligns verse
    # for verse in the nt hub. The appendices are urn:nabu:rp-byzantine:pa
    # and urn:nabu:rp-byzantine:act24 (upstream's own section names); they
    # join no book work. Verses the edition does not print (upstream's
    # empty records: Luke 17:36, Acts 8:37, 15:34, 24:7) mint no passage
    # and are listed in the document metadata "omitted_verses".
    #
    # == Text and annotations
    #
    # The passage text is the accented no-variants row verbatim, with
    # upstream's paragraph mark ¶ in place. Annotations: "citation"
    # (upstream's book code and C:V); "apparatus" — the verse's variant
    # notes from the with-variants view, verbatim ("NA Βοὸζ ἐκ > Βόες
    # ἐκ"); "tokens" — one per word: "form" (the accented word, punctuation
    # off), "unaccented" (upstream's tagged form), "strong" (G-prefixed
    # Strong's number, Robinson's renumbering), "rmac" (Robinson's parsing
    # code, verbatim) and, for an ambiguous form, "alt_strong"/"alt_rmac".
    # The accented and the tagged words are paired by position; every one
    # of the 7,953 non-empty verses agreed in count at fixture time (a
    # verse that does not agree carries no tokens rather than a guessed
    # pairing). The edition carries no lemmas: the Strong's number is the
    # lexical key. The appendices carry no tagged view.
    #
    # == Dating (the mining law)
    #
    # The edition's year rides the metadata ("edition_year" 2018 — the
    # print edition the current text revises). Each book's attributed
    # composition era is ruled in config/work_eras.yml, keyed on metadata
    # "book" (the stem) — class composition; the appendices are declared
    # there without an era.
    #
    # == License
    #
    # Public domain, CC0 → license_class "open". LICENSE verbatim:
    # "THIS REPOSITORY, INCLUDING CODE AND TEXTUAL CONTENTS, IS IN THE
    # PUBLIC DOMAIN." followed by the CC0 1.0 Universal legal code.
    #
    # == Reconciliation (fixture-time census of the full edition, 2026-12-23)
    #
    # Upstream's edition README: "7972 accented CSV rows and 7957
    # unaccented/Strong's CSV rows, each with four empty rows". Read here:
    # 29 accented files = 7,957 book rows + 12 (PA) + 3 (ACT24) = 7,972
    # rows; minus the 4 empty records = 7,968 passages in 29 documents
    # (7,953 in the 27 books). Expected discovery_skips on the full tree:
    # 27 + 27 (csv views) + 28 + 28 (TEI) + 2 (manifest, README) + 1
    # (LICENSE) = 113 skipped by rule, 0 unrecognized.
    #
    # == fetch
    #
    # The shared git path (Adapter#git_fetch! → GitFetch: attic +
    # mass-deletion breaker), sparse to SPARSE. Not pinned: upstream is
    # maintained (release v4.0.0, 2026-11-26) and its corrections are the
    # point of re-syncing.
    class RpByzantine < Nabu::Adapter
      EDITION = "rp2018-2023"
      EDITION_DIR = File.join("editions", EDITION).freeze
      TEXT_DIR = File.join(EDITION_DIR, "csv", "accented", "no-variants").freeze
      VARIANTS_DIR = File.join(EDITION_DIR, "csv", "accented", "with-variants").freeze
      PARSING_DIR = File.join(EDITION_DIR, "csv", "strongs", "with-parsing").freeze
      SPARSE = ["/#{EDITION_DIR}/", "/LICENSE"].freeze

      URN_PREFIX = "urn:nabu:rp-byzantine:"
      LANGUAGE = "grc"
      EDITION_YEAR = 2018
      EDITION_NAME = "Robinson–Pierpont, The New Testament in the Original Greek: Byzantine Textform, " \
                     "2018, with the 2023 adjustments"

      # Upstream's book codes in canonical order (Matthew … Revelation).
      BOOK_CODES = %w[MAT MAR LUK JOH ACT ROM 1CO 2CO GAL EPH PHP COL 1TH 2TH 1TI 2TI TIT PHM HEB JAM
                      1PE 2PE 1JO 2JO 3JO JUD REV].freeze
      # Upstream code → [sblgnt stem, English title].
      BOOKS = BOOK_CODES.each_with_index.to_h { |code, index| [code, Opengnt::BOOKS.fetch(40 + index)] }.freeze
      # The two appendix sections → [urn tail, title, metadata "book"].
      APPENDICES = {
        "PA" => ["pa", "John 7:53–8:11 (the Pericope Adulterae, appendix)", "john-pa"],
        "ACT24" => ["act24", "Acts 24:6–8 (the longer reading, appendix)", "acts-24-longer"]
      }.freeze

      # Tree files skipped by rule, with the note each one's count carries.
      SKIP_RULES = [
        [%r{\A#{Regexp.escape(EDITION_DIR)}/csv/(?:unaccented|strongs/no-parsing)/[^/]+\.csv\z},
         "a lesser CSV view of the same words (unaccented / numbers only)"],
        [%r{\A#{Regexp.escape(EDITION_DIR)}/tei/(?:un)?accented/(?:BYZ/)?[^/]+\.xml\z},
         "a TEI view of the same text (per book or the whole New Testament)"],
        [%r{\A#{Regexp.escape(EDITION_DIR)}/(?:manifest\.json|README\.md)\z}, "edition provenance / documentation"],
        [/\ALICENSE\z/, "the repository licence"]
      ].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "rp-byzantine",
        name: "Robinson–Pierpont Byzantine Majority Text (RP 2018)",
        license: "Public domain / CC0 1.0 (LICENSE verbatim: \"THIS REPOSITORY, INCLUDING CODE AND " \
                 "TEXTUAL CONTENTS, IS IN THE PUBLIC DOMAIN.\")",
        license_class: "open",
        upstream_url: "https://github.com/byztxt/byzantine-majority-text",
        parser_family: "rp-byzantine-csv"
      )

      def self.manifest
        MANIFEST
      end

      # One DocumentRef per accented no-variants file (27 books + the two
      # appendices), sorted by urn. An unknown book code is a loud
      # ParseError, never a guess.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        Dir.glob(File.join(workdir, TEXT_DIR, "*.csv")).map { |path| book_ref(path) }.sort_by(&:id).each(&block)
      end

      # Every tree file outside the accepted grains (the three CSV views):
      # skipped by rule when a SKIP_RULES pattern names it, else
      # unrecognized. Git and fetch bookkeeping are not content.
      def discovery_skips(workdir)
        others = tree_files(workdir).reject { |rel| accepted?(rel) }
        notes = []
        skipped = 0
        unknown = 0
        others.each do |rel|
          rule = SKIP_RULES.find { |pattern, _| pattern.match?(rel) }
          if rule
            skipped += 1
            notes << "#{rule[1]}: #{rel}"
          else
            unknown += 1
            notes << "unexpected file in the edition tree: #{rel}"
          end
        end
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: skipped, unrecognized: unknown, notes: notes)
      end

      def parse(document_ref)
        meta = document_ref.metadata
        code = meta.fetch("code")
        verses = parser.verses(document_ref.path)
        notes = sidecar(document_ref.path, VARIANTS_DIR) { |path| parser.apparatus(path) }
        words = sidecar(document_ref.path, PARSING_DIR) { |path| parser.analyses(path) }
        empty, printed = verses.partition { |v| v.text.empty? }
        document = Nabu::Document.new(
          urn: document_ref.id, language: LANGUAGE, title: meta.fetch("title"),
          canonical_path: document_ref.path, metadata: document_metadata(meta, empty)
        )
        printed.each { |verse| document << passage(document_ref.id, code, verse, notes, words, document.size) }
        raise ParseError, "#{document_ref.path}: no verse rows" if document.empty?

        document
      rescue Nabu::ValidationError => e
        raise ParseError, "rp-byzantine #{document_ref.id}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force, sparse: SPARSE)
      end

      private

      # Split out so fetch tests can point a singleton at a local git tmpdir.
      def repo_url
        manifest.upstream_url
      end

      def parser
        @parser ||= RpByzantineCsvParser.new
      end

      def book_ref(path)
        code = File.basename(path, ".csv")
        tail, title, book = if (appendix = APPENDICES[code])
                              appendix
                            else
                              stem, name = BOOKS.fetch(code) do
                                raise ParseError, "rp-byzantine #{path}: #{code} is not a New Testament book code"
                              end
                              [stem, name, stem]
                            end
        Nabu::DocumentRef.new(
          source_id: manifest.id, id: "#{URN_PREFIX}#{tail}", path: File.expand_path(path),
          metadata: { "title" => title, "code" => code, "book" => book, "language" => LANGUAGE }
        )
      end

      def document_metadata(meta, empty)
        out = { "book" => meta.fetch("book"), "code" => meta.fetch("code"), "edition" => EDITION_NAME,
                "edition_year" => EDITION_YEAR, "text_version" => EDITION }
        out["appendix"] = true if APPENDICES.key?(meta.fetch("code"))
        out["omitted_verses"] = empty.map(&:key) unless empty.empty?
        out
      end

      def passage(doc_urn, code, verse, notes, words, sequence)
        annotations = { "citation" => "#{code} #{verse.chapter}:#{verse.verse}" }
        apparatus = notes[verse.key]
        annotations["apparatus"] = apparatus if apparatus
        tokens = words[verse.key]&.then { |analysed| parser.tokens(verse.text, analysed) }
        annotations["tokens"] = tokens if tokens
        Nabu::Passage.new(urn: "#{doc_urn}:#{verse.key}", language: LANGUAGE, text: verse.text,
                          sequence: sequence, annotations: annotations)
      end

      # The book's file in a sibling view, read by +block+; {} when the view
      # carries no file for it (the appendices have no tagged view).
      def sidecar(text_path, dir)
        path = text_path.sub(%r{/#{Regexp.escape(TEXT_DIR)}/}, "/#{dir}/")
        return {} if path == text_path || !File.file?(path)

        yield path
      end

      def accepted?(rel)
        [TEXT_DIR, VARIANTS_DIR, PARSING_DIR].any? { |dir| rel.match?(%r{\A#{Regexp.escape(dir)}/[^/]+\.csv\z}) }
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
