# frozen_string_literal: true

require_relative "wulfila_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # Project Wulfila — the Gothic Bible and minor fragments in the
    # electronic edition of Tom De Herdt (University of Antwerp, 2004;
    # TEI P5 2026), a transcription of the Gothic text of Wilhelm
    # Streitberg's Die gotische Bibel (2nd ed., Heidelberg 1919): the four
    # Gospels and the Pauline epistles of Wulfila's fourth-century
    # translation from the Codex Argenteus, the Ambrosiani A–E, Carolinus,
    # Gissensis and the Speyer leaf; the Nehemiah fragment; the Skeireins
    # (a commentary on John); the signatures of the Naples and Arezzo
    # deeds; the Gothic Calendar. Every word lemmatized, part-of-speech
    # tagged and inflected by the project.
    #
    # == Upstream's delivery grains (census of the 2026-09-03 release)
    #
    # https://www.wulfila.be/gothic/download/ serves each data file on its
    # own URL and "Data files and schemas are also available in one ZIP
    # archive (version 2026-09-03)": data.zip, 1,521,726 bytes, no top
    # directory —
    # - edition.xml — the TEI P5 edition (21 books) → THE DOCUMENT GRAIN
    #   is the BOOK (urn:nabu:wulfila:<upstream's book abbreviation
    #   downcased> — mt, jn, lk, mk, rom, 1cor … phm, neh, sk, sign, cal),
    #   the PASSAGE the READING (below);
    # - tokens.xml (67,406 tokens), lemmas.xml (3,654 lemma records),
    #   grammar.xml (44 part-of-speech classes, 180 morphological tags) —
    #   the annotation layer, JOINED onto the edition's tokens by T-id
    #   (WulfilaAnnotations), never documents of their own;
    # - schema/*.rng (6: the TEI all schema and the five ad hoc schemas) —
    #   SKIPPED BY RULE, validation grammar, not text.
    # Served beside the zip but never fetched: the derived formats
    # (gotica.txt, data.json, the pre-TEI gotica.html), the retired MS
    # Access database (gotica.mdb.zip and its XML export), and Streitberg's
    # dictionary (below). Anything else in the workdir counts UNRECOGNIZED.
    #
    # == Grain: one passage per reading
    #
    # Streitberg transcribes every witness in extenso (parallel
    # segmentation): a verse holds one <rdg> per manuscript that carries it
    # — 3,163 verses one, 577 two (the Ambrosiani A and B side by side in
    # the epistles, CA beside C or the Speyer leaf in the Gospels). The
    # READING is the edition's own unit: it is what the project's derived
    # plain text prints one line per (gotica.txt, 4,340 lines), what
    # tokens.xml calls a segment (4,340, with the same S-ids), and the only
    # grain whose text is one witness's text. Passage urns:
    #   <doc-urn>:<chapter>.<verse>           the verse's FIRST reading;
    #   <doc-urn>:<chapter>.<verse>.<siglum>  each further reading, its
    #                                         witness siglum downcased
    #                                         (rom:12.17.b beside rom:12.17)
    #   <doc-urn>:incipit / :explicit         the <opener>/<closer>
    #                                         (upstream numbers them verse
    #                                         0 / 255; the words keep them
    #                                         clear of every verse ref)
    # The bare <chapter>.<verse> is what the nt alignment hub's cts-verse
    # extractor reads; the siglum tail folds to a distinct ref (the CCMH
    # ".B2" precedent), so the second witness never false-aligns, and the
    # incipit/explicit tails align with nothing. The minor fragments ride
    # the same three-level shape the edition imposes on them (Skeireins
    # leaf.sentence, the deeds deed.signature, the Calendar month.day).
    #
    # == Text: upstream's own rendering, verified line for line
    #
    # WulfilaParser renders each reading exactly as the project's own
    # style sheet does for gotica.txt — < > Streitberg's additions, [ ]
    # his deletions, ( ) uncertain letters, ". . . ." lacunae and
    # illegible gaps, « » and ‘ ’ quotations, a numeral's value in
    # parentheses. The dry parse of the pinned release reproduced all
    # 4,340 gotica.txt lines byte for byte (2026-11-29). The token forms
    # (tokens.xml) are the readings without the signs.
    #
    # == Reconciliation (dry parse of the pinned release, 2026-11-29)
    #
    # Upstream advertises 21 books (the edition's own Index of Books),
    # 67,406 words (the TEI extent) and, by its derived text, 4,340
    # readings: 21 documents / 4,340 passages / 67,406 tokens, every T-id
    # joined to its tokens.xml record (66,405 analysed, 1,001 bare forms),
    # 0 errors; 6 schema files skipped by rule, 0 unrecognized.
    #
    # == Mined axes
    #
    # - Date: the edition's own creation note — "a Bible translation made
    #   in the 4th century CE by the Visigothic bishop Wulfila" — as the
    #   composition-class envelope 301–400 on the 18 biblical books; the
    #   Skeireins, deed signatures and Calendar carry no date upstream and
    #   stay undated (the note dates the Bible translation only).
    # - Kind: the segments' own type (tokens.xml: biblical / skeireins /
    #   calendar / signature) → "text_type", folded in config/kind_map.yml.
    # - Witnesses: each reading's siglum and its tokens.xml var class;
    #   the document's witness census rides "witnesses"; the Codex
    #   Argenteus page milestones ride each reading's "pages".
    # - Lect: got, bare — the registry's Gothic node has no stages.
    # - Place: none stated as a field; the creation note's "northern Italy"
    #   is prose about the manuscripts, and Antwerpen/Heidelberg are the
    #   editions' imprints.
    #
    # == The sibling edition: PROIEL's Gothic Bible
    #
    # The same translation is held as urn:nabu:proiel:gothic-nt, the
    # PROIEL treebank's syntactic annotation of the Streitberg text: two
    # editions, never a dedupe (conventions §3). This one carries every
    # witness and Streitberg's editorial signs; both join the nt alignment
    # hub (config/alignments.yml), so `nabu align "MARK 1.1"` renders them
    # side by side.
    #
    # == Streitberg's dictionary: a recorded residue
    #
    # dictionary.xml (wulfila.be/lib/streitberg/1910/text/, 760,356 bytes
    # on 2026-11-29) is a PARTIAL transcription of Streitberg's 1910
    # Gotisch-griechisch-deutsches Wörterbuch in an ad hoc namespace
    # ("Entries will be completed gradually (and quite randomly)"),
    # outside the zip and versioned on its own. No held dictionary parser
    # reads it, so it is not taken here. The join key survives: every token
    # analysis carries "lemma_id", the id the dictionary entries carry as
    # dbref.
    #
    # == License
    #
    # https://www.wulfila.be/project/copyright (verbatim in
    # MANIFEST.license): the Gothic text is public domain; the
    # annotations are free for non-commercial use with credit → nc.
    #
    # == fetch / sync policy
    #
    # ONE zip, sha256-pinned and checked BETWEEN download and any tree
    # mutation (the icepahc ZipFetch mold). The download page warns that
    # "the data files … are subject to change, if only because the
    # automatically generated annotations are still being disambiguated":
    # a changed zip fails the pin loudly, and a re-pin is an owner
    # decision → sync_policy manual.
    class Wulfila < Nabu::Adapter
      SLUG = "wulfila"
      ZIP_URL = "https://www.wulfila.be/gothic/text/data.zip"
      # sha256 of the 1,521,726-byte data.zip ("version 2026-09-03"),
      # downloaded 2026-11-29.
      RELEASE_SHA256 = "1f6498c8f4e31d984543d4e48e9a448f77f531c823cf98aa6618708428074f73"
      LANGUAGE = "got"
      URN_PREFIX = "urn:nabu:wulfila:"

      # The edition's book n → [urn code (upstream's abbreviation
      # downcased), English name (tokens.xml)]. Frozen minting: a book
      # number outside this table is unrecognized, never guessed.
      BOOKS = {
        "1" => %w[mt Matthew], "2" => %w[jn John], "3" => %w[lk Luke], "4" => %w[mk Mark],
        "5" => %w[rom Romans], "6" => ["1cor", "Corinthians I"], "7" => ["2cor", "Corinthians II"],
        "8" => %w[eph Ephesians], "9" => %w[gal Galatians], "10" => %w[php Philippians],
        "11" => %w[col Colossians], "12" => ["1thess", "Thessalonians I"],
        "13" => ["2thess", "Thessalonians II"], "14" => ["1tim", "Timothy I"], "15" => ["2tim", "Timothy II"],
        "16" => %w[tit Titus], "17" => %w[phm Philemon], "18" => %w[neh Nehemiah],
        "19" => %w[sk Skeireins], "20" => ["sign", "Gothic Signatures"], "21" => ["cal", "Gothic Calendar"]
      }.freeze

      # The segment types that are the Bible (the creation note's dating).
      BIBLICAL = "biblical"
      FRAME_TYPES = %w[incipit explicit].freeze
      COMPOSITION_DATE = { "not_before" => 301, "not_after" => 400, "class" => "composition",
                           "raw" => "4th century CE — the edition's creation note: \"a Bible translation " \
                                    "made in the 4th century CE by the Visigothic bishop Wulfila\"" }.freeze

      EDITION = "edition.xml"
      SIDECARS = %w[tokens.xml lemmas.xml grammar.xml].freeze
      SCHEMA_DIR = "schema"
      HOUSEKEEPING = [ATTIC_DIRNAME, Nabu::ZipFetch::STATE_FILE].freeze

      LICENSE_STATEMENT = "The Gothic text, dictionary and facsimile editions reproduced on this website are " \
                          "based on historical works in the public domain and carry no copyright restrictions " \
                          "of our own. The software, database, linguistic annotations, and other editorial " \
                          "enhancements were initially developed as part of two research projects at the " \
                          "University of Antwerp (2002-2004). These contributions are freely available for " \
                          "non-commercial use, provided that appropriate credit is given to the Wulfila project."

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Project Wulfila — the Gothic Bible (Streitberg 1919), lemmatized and tagged",
        license: "Non-commercial use with credit. https://www.wulfila.be/project/copyright, verbatim: " \
                 "\"#{LICENSE_STATEMENT}\" The edition's TEI header: \"This file is freely available for " \
                 "non-commercial use, provided that a source description and reference to the project is " \
                 "included with any copy distributed.\"",
        license_class: "nc",
        upstream_url: "https://www.wulfila.be/gothic/download/",
        parser_family: "wulfila",
        credit: "Project Wulfila (Tom De Herdt, University of Antwerp), https://www.wulfila.be — the Gothic " \
                "Bible after Wilhelm Streitberg, Die gotische Bibel (2nd ed., Heidelberg 1919)"
      )

      def self.manifest = MANIFEST

      # HEAD the zip: reachability + Last-Modified drift against the
      # .zip-fetch.json pin.
      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: File.basename(ZIP_URL), zip_url: ZIP_URL, metadata_url: nil, state_subdir: ""
        )]
      end

      # +pin+ overrides the release sha (tests; a future re-pin drill).
      def initialize(pin: RELEASE_SHA256)
        super()
        @pin = pin
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        known_books(workdir).each do |number, (code, name)|
          block.call(Nabu::DocumentRef.new(
                       source_id: SLUG, id: "#{URN_PREFIX}#{code}",
                       path: File.expand_path(File.join(workdir, EDITION)),
                       metadata: { "book_number" => number, "book" => code, "book_name" => name }
                     ))
        end
      end

      def discovery_skips(workdir)
        skipped = []
        unknown = []
        book_index(workdir).each do |number, id, head|
          next if BOOKS.key?(number)

          unknown << "#{EDITION} book n=#{number} (#{id}, #{head}): not in the book table — unrecognized, review"
        end
        files(workdir).each do |rel|
          next if rel == EDITION || SIDECARS.include?(rel)
          next skipped << "#{rel}: a RELAX NG schema — validation grammar, not text" if schema?(rel)

          unknown << "#{rel}: not a release grain — unrecognized, review"
        end
        DiscoverySkips.new(skipped_by_rule: skipped.size, unrecognized: unknown.size, notes: skipped + unknown)
      end

      def parse(document_ref)
        workdir = File.dirname(document_ref.path)
        number = document_ref.metadata.fetch("book_number")
        layer = annotations(workdir)
        book = edition(workdir).book(number, annotate: ->(id) { layer.token(id) })
        raise ParseError, "#{document_ref.path}: book n=#{number} is absent" unless book

        build_document(document_ref, book, layer)
      rescue WulfilaParser::Error, Nabu::ValidationError => e
        raise ParseError, "#{document_ref.path}: #{e.message}"
      end

      # Download + verify the hard sha pin + unpack; the pin check runs
      # BETWEEN download and any tree mutation (prepare → pin → breaker →
      # complete); a 304 replays the stored pin and touches nothing.
      def fetch(workdir, progress: nil, force: false)
        fetch = Nabu::ZipFetch.new(url: ZIP_URL, dir: workdir,
                                   attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress)
        begin
          fetch.prepare!
          verify_pin!(fetch)
          guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
          fetch.complete!
        ensure
          fetch.cleanup!
        end
        Nabu::FetchReport.new(sha: fetch.sha, fetched_at: Time.now, notes: fetch_notes(fetch))
      rescue ZipFetch::Error, Nabu::Shell::Error => e
        raise Nabu::FetchError, "wulfila fetch failed into #{workdir}: #{e.message}"
      end

      private

      def known_books(workdir)
        book_index(workdir).filter_map { |number, _id, _head| BOOKS.key?(number) && [number, BOOKS.fetch(number)] }
      end

      def book_index(workdir)
        return [] unless File.file?(File.join(workdir, EDITION))

        edition(workdir).book_index
      end

      # One parse of each file per adapter instance and workdir: the
      # edition DOM (3.4 MB) and the streamed token layer serve all books.
      def edition(workdir)
        @editions ||= {}
        @editions[workdir] ||= WulfilaParser.new(SourceRead.utf8_file(File.join(workdir, EDITION), label: SLUG))
      end

      def annotations(workdir)
        @annotations ||= {}
        @annotations[workdir] ||= begin
          paths = SIDECARS.to_h { |name| [name, File.join(workdir, name)] }
          missing = paths.reject { |_, path| File.file?(path) }.keys
          raise ParseError, "#{workdir}: missing #{missing.join(', ')}" unless missing.empty?

          WulfilaAnnotations.new(tokens_path: paths["tokens.xml"], lemmas_path: paths["lemmas.xml"],
                                 grammar_path: paths["grammar.xml"])
        end
      end

      def build_document(document_ref, book, layer)
        meta = document_ref.metadata
        types = book.readings.filter_map { |reading| layer.segments[reading.id]&.type }.uniq - FRAME_TYPES
        metadata = { "book" => meta.fetch("book"), "book_name" => meta.fetch("book_name"),
                     "head" => book.head, "file" => EDITION, "text_type" => types.join("|"),
                     "witnesses" => book.readings.map(&:witness).tally.sort.to_h }.compact
        metadata["date"] = COMPOSITION_DATE.dup if types == [BIBLICAL]
        document = Nabu::Document.new(urn: document_ref.id, language: LANGUAGE, title: meta.fetch("book_name"),
                                      canonical_path: document_ref.path, metadata: metadata)
        cited = Hash.new(0)
        book.readings.each_with_index do |reading, sequence|
          document << passage(document_ref.id, reading, sequence, cited, layer)
        end
        document
      end

      def passage(doc_urn, reading, sequence, cited, layer)
        cite = citation(reading)
        cited[cite] += 1
        tail = cited[cite] == 1 ? cite : "#{cite}.#{reading.witness.downcase}"
        segment = layer.segments[reading.id]
        annotations = { "reading" => reading.id, "witness" => reading.witness, "type" => segment&.type,
                        "var" => segment&.var, "pages" => reading.pages.empty? ? nil : reading.pages,
                        "lacuna" => reading.lacuna.empty? ? nil : reading.lacuna,
                        "tokens" => reading.tokens }.compact
        Nabu::Passage.new(urn: "#{doc_urn}:#{tail}", language: LANGUAGE, text: Normalize.nfc(reading.text),
                          annotations: annotations, sequence: sequence)
      end

      def citation(reading)
        return reading.verse.to_s if reading.verse.is_a?(Symbol)

        "#{reading.division}.#{reading.verse}"
      end

      def files(workdir)
        return [] unless File.directory?(workdir)

        Dir.glob("**/*", File::FNM_DOTMATCH, base: workdir).sort.select do |rel|
          File.file?(File.join(workdir, rel)) && HOUSEKEEPING.none? { |h| rel == h || rel.start_with?("#{h}/") }
        end
      end

      def schema?(rel)
        rel.start_with?("#{SCHEMA_DIR}/") && rel.end_with?(".rng")
      end

      def verify_pin!(fetch)
        return if fetch.not_modified? || fetch.sha == @pin

        raise Nabu::FetchError,
              "wulfila: downloaded data.zip misses its sha256 pin (expected #{@pin}, got #{fetch.sha}) — " \
              "the file at #{ZIP_URL} changed (upstream says the data files are subject to change); review " \
              "the release and re-pin RELEASE_SHA256 only after reading it (owner decision)"
      end

      def fetch_notes(fetch)
        base = fetch.not_modified? ? "not modified (304)" : "data.zip 2026-09-03 sha pin verified"
        [base, attic_notes(fetch.atticked)].compact.join("; ")
      end
    end
  end
end
