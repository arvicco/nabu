# frozen_string_literal: true

require_relative "cag_tei_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # CAG-TEI — the Commentaria in Aristotelem Graeca (Berlin: Reimer,
    # 1882–1909, CAG I–XXIII) in TEI P5, by Naoya Iwata and Tomomi Nakayama
    # (Graduate School of Humanities, Nagoya University; the Humanitext
    # project): the Greek commentators on Aristotle from Aspasius and
    # Alexander of Aphrodisias to Sophonias, with the Berlin edition's
    # critical apparatus attached to its lines, its Bekker references and
    # the margin's references to the older editions. Parser family cag-tei.
    #
    # == Upstream (read 2026-12-25, v1.3.0 of 2026-12-22; Zenodo DOI
    # 10.5281/zenodo.25514392, latest 10.5281/zenodo.24301130)
    #
    # github.com/iwatanaoyay7/cag-tei — tei/<textgroup>/<work>/<urn>.xml,
    # one file per commentary (59: 57 Greek and the two Latin versions,
    # made from the Hebrew, of Themistius' paraphrases of De caelo and
    # Metaphysics Λ in CAG V.4–5), metadata/works.tsv (one row per file:
    # CAG volume, title, editor, year, pages, URN, scans, counts),
    # provenance/ (two TSV lists of encoding decisions for CAG XXI.2),
    # docs/encoding.md. About 78 MB; a full clone is 138 MB.
    #
    # == Grains
    #
    # Taken: the commentary file → one document, its urn the file's own
    # CTS urn (urn:cts:greekLit:tlg0732.tlg005.humanitext-grc1); passage =
    # one printed LINE, cited <page>.<line> as the CAG is cited
    # (…humanitext-grc1:17.4), with the apparatus entries, Bekker
    # references and older-edition references of that line as
    # annotations (CagTeiParser). The works.tsv row is read as the
    # document's catalogue metadata. Rejected, by rule and counted in
    # #discovery_skips: the provenance TSV lists (records of how upstream
    # encoded the Bekker marks and bracketed folios of CAG XXI.2, not
    # text). docs/ and the repository files are not text.
    #
    # Reconciliation against upstream's own count (README table, v1.3.0):
    # Files 59 → 59 documents. Lines 474,795 → 474,127 passages + 668
    # lines empty of text (an lb carrying only an apparatus entry, a
    # milestone or a figure's place — counted, their annotations moved on
    # to the next line); 99 keys carry a letter: 47 uncounted lines and 52
    # repeats of a counted number on one page (47 of them on Simplicius in
    # De caelo p. 361 and nearby, where Heiberg prints Moerbeke's Latin
    # beside its Greek retroversion with two line counts). Apparatus
    # entries 217,044 → 217,044 annotated. Older-edition references
    # 71,482 → 71,482. Dry parse of the whole clone: 15 s.
    #
    # == Twins
    #
    # 57 of the 59 works are held in First1KGreek (first1k-greek) from the
    # SAME Berlin edition — the README: "First1KGreek … has TEI files for
    # many CAG volumes; this dataset is an independent transcription and
    # adds the apparatus, the older-edition references, line-exact
    # page/line citation and page images" (upstream collated against them,
    # copying no text). By the library's standing practice (another
    # edition, or the same edition with apparatus added, is held as a
    # sibling), all 59 are taken: the First1K files carry no apparatus
    # entries (their OCR footnotes are unattached page-foot text) and no
    # line citation. Each of the 57 names its twin in metadata "twin" (the
    # First1K urn): the 51 upstream collated (works.tsv first1k_collated)
    # and 6 it did not (UNCOLLATED_TWINS, each First1K sourceDesc read: the
    # same CAG volume). Not held anywhere before:
    # Eustratius on Posterior Analytics II (CAG XXI.1) and Stephanus on the
    # Rhetoric (CAG XXI.2). The CTS urns file the 57 under the First1K
    # edition's work in the work registry with no rule of their own.
    #
    # == Text quality
    #
    # Machine-read by models (Gemini) from the page images, collated with
    # First1KGreek where a file of the same edition exists, doubtful lines
    # re-read by further models, and checked on the page images by the
    # editors, student assistants and AI-assisted checking under the
    # editors' supervision (each header's editorialDecl and revisionDesc):
    # text_nature "corrected-ocr", the file's own editorial statement in
    # "ocr_note".
    #
    # == Licence
    #
    # LICENSE, verbatim: "The printed edition reproduced here (Commentaria
    # in Aristotelem Graeca, Berlin: Reimer, 1882–1909) is in the public
    # domain. The transcription, encoding and metadata in this repository
    # are licensed under the Creative Commons Attribution 4.0 International
    # License (CC BY 4.0)." "Copyright (c) 2026 Tomomi Nakayama and Naoya
    # Iwata." → attribution.
    class CagTei < Nabu::Adapter
      SLUG = "cag-tei"
      REPO_URL = "https://github.com/iwatanaoyay7/cag-tei.git"
      CATALOG = File.join("metadata", "works.tsv")
      URN_PREFIX = "urn:cts:greekLit:"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "CAG-TEI — the Commentaria in Aristotelem Graeca in TEI (Nagoya University / Humanitext)",
        license: "CC BY 4.0 (LICENSE verbatim: \"The printed edition reproduced here (Commentaria in " \
                 "Aristotelem Graeca, Berlin: Reimer, 1882–1909) is in the public domain. The transcription, " \
                 "encoding and metadata in this repository are licensed under the Creative Commons " \
                 "Attribution 4.0 International License (CC BY 4.0).\" — Copyright (c) 2026 Tomomi Nakayama " \
                 "and Naoya Iwata)",
        license_class: "attribution",
        upstream_url: "https://github.com/iwatanaoyay7/cag-tei",
        parser_family: "cag-tei",
        credit: "CAG-TEI, Tomomi Nakayama and Naoya Iwata (Nagoya University, Humanitext), " \
                "doi:10.5281/zenodo.24301130 — after the Commentaria in Aristotelem Graeca, Berlin 1882–1909"
      )

      OCR_NOTE = "Machine-read from the page images by vision-language models (Gemini), collated with " \
                 "First1KGreek where a file of the same edition exists (no text copied), doubtful lines " \
                 "re-read, and checked on the page images by the editors, student assistants and " \
                 "AI-assisted checking under the editors' supervision; accuracy measured on a stratified " \
                 "sample (upstream README)."

      # The attributed composition era of each commentary — the
      # commentator's working years from the standard handbooks (Sorabji
      # ed., Aristotle Transformed, 1990, and the Ancient Commentators on
      # Aristotle series introductions; Ebbesen 1981 for the Byzantine
      # pseudepigrapha; Conley 1990 for the Rhetoric commentaries) — keyed
      # by the TLG author.work of the urn, an author-wide row under the
      # bare author. A work with no row (an anonymous paraphrase whose
      # date the handbooks leave open) is undated, never guessed. The two
      # Latin files are dated by their Latin: printed translations of the
      # sixteenth century (class edition), the Greek being lost.
      ERAS = {
        "tlg0615" => [100, 150, "Aspasius, Peripatetic of the first half of the 2nd c. CE"],
        "tlg0732" => [190, 230, "Alexander of Aphrodisias, fl. c. 200 CE (De fato dedicated to " \
                                "Septimius Severus and Caracalla, 198–209)"],
        "tlg0732.tlgX01" => [1100, 1150, "Pseudo-Alexander on the Sophistici elenchi, ascribed to Michael " \
                                         "of Ephesus (fl. early 12th c.; Ebbesen 1981)"],
        "tlg2034" => [268, 305, "Porphyry (c. 234–c. 305), after he joined Plotinus in Rome (263) and " \
                                "left for Sicily (c. 268)"],
        "tlg2036" => [330, 370, "Dexippus, pupil of Iamblichus, fl. mid-4th c."],
        "tlg2001" => [340, 388, "Themistius (c. 317–c. 388); the paraphrases are early works"],
        "tlg2001.tlg041" => [1280, 1320, "Pseudo-Themistius on the Parva naturalia, by Sophonias (fl. c. 1300)"],
        "tlg2001.tlg042" => nil, # the Prior Analytics paraphrase "quae fertur": Byzantine, author and date open
        "tlg2001.tlg043" => [1574, 1574, "the Latin version from the Hebrew by Moses Alatino, printed at " \
                                         "Venice 1574 (Themistius' Greek, 4th c., is lost)", "edition"],
        "tlg2001.tlg044" => [1558, 1558, "the Latin version from the Hebrew by Moses Finzi, printed at " \
                                         "Venice 1558 (Themistius' Greek, 4th c., is lost)", "edition"],
        "tlg4013" => [529, 560, "Simplicius (c. 480–c. 560), the commentaries written after the closing " \
                                "of the Athenian school in 529"],
        "tlg4015" => [510, 570, "John Philoponus (c. 490–c. 570); in Physica dated 517 by its own text"],
        "tlg4015.tlg007" => [1100, 1150, "Pseudo-Philoponus on De generatione animalium, by Michael of " \
                                         "Ephesus (fl. early 12th c.)"],
        "tlg4016" => [470, 520, "Ammonius son of Hermias (c. 440–c. 520), head of the Alexandrian school"],
        "tlg4017" => [420, 437, "Syrianus, head of the Athenian school, d. c. 437"],
        "tlg4018" => [520, 570, "Asclepius of Tralles, pupil of Ammonius, 6th c."],
        "tlg4019" => [530, 570, "Olympiodorus of Alexandria (c. 495–after 565)"],
        "tlg4020" => [530, 580, "Elias, pupil of Olympiodorus, 6th c."],
        "tlg4021" => [550, 600, "David, Alexandrian commentator of the later 6th c."],
        "tlg4026" => nil, # the anonymous Rhetoric fragments: Byzantine, date open
        "tlg4026.tlg001" => [1100, 1200, "the anonymous commentary on the Rhetoric, Byzantine of the 12th c. " \
                                         "(Rabe; Conley 1990)"],
        "tlg4027" => nil, # the anonymous paraphrase of the Categories: Byzantine, date open
        "tlg4030" => [1280, 1320, "Sophonias, fl. c. 1300"],
        "tlg4031" => [1100, 1140, "Eustratius of Nicaea (c. 1050–c. 1120) and Michael of Ephesus, " \
                                  "the commentaries made in the circle of Anna Komnene"],
        "tlg4033" => nil, # the paraphrase of the Nicomachean Ethics under Heliodorus' name: author and date open
        "tlg4034" => [1100, 1150, "Michael of Ephesus, fl. early 12th c. (the circle of Anna Komnene)"],
        "tlg4193" => nil, # the anonymous paraphrase of the Sophistici elenchi: Byzantine, date open
        "tlg9004" => nil, # the anonymous commentary on Posterior Analytics II: date open
        "tlg9019" => [580, 630, "Stephanus of Alexandria, fl. c. 610"],
        "tlg9020" => [1100, 1200, "Stephanus on the Rhetoric, a Byzantine scholar of the 12th c. " \
                                  "(Rabe; not Stephanus of Alexandria)"]
      }.freeze

      # The work of Aristotle (or Porphyry) a commentary takes up, as the
      # work registry keys it — only where the library holds that work
      # (Perseus/First1K, census 2026-12-25). The Posterior Analytics and
      # the Parva naturalia as a group are not held as one work; Prolegomena
      # and Porphyry's Isagoge itself comment on none.
      COMMENTS_ON = {
        "Metaph" => "cts:tlg0086.tlg025", "APr" => "cts:tlg0086.tlg001", "Top" => "cts:tlg0086.tlg044",
        "SE" => "cts:tlg0086.tlg040", "Sens" => "cts:tlg0086.tlg041", "Meteor" => "cts:tlg0086.tlg026",
        "Cat" => "cts:tlg0086.tlg006", "Int" => "cts:tlg0086.tlg017", "Phys" => "cts:tlg0086.tlg031",
        "DA" => "cts:tlg0086.tlg002", "Cael" => "cts:tlg0086.tlg005", "GC" => "cts:tlg0086.tlg013",
        "GA" => "cts:tlg0086.tlg012", "EN" => "cts:tlg0086.tlg010", "Rhet" => "cts:tlg0086.tlg038",
        "PA" => "cts:tlg0086.tlg030", "Isag" => "cts:tlg2034.tlg006", "Incessu" => "cts:tlg0086.tlg015",
        "Motu" => "cts:tlg0086.tlg021"
      }.freeze
      # The file name's work abbreviation: "…_in-APr-1.xml", "…_de-Incessu.xml".
      FILE_WORK = /_(?:in|de)-([A-Za-z]+)/

      # The First1KGreek files of the same Berlin edition that upstream did
      # not collate (works.tsv first1k_collated empty), each read from the
      # First1K file's own sourceDesc (census 2026-12-25): CAG II.3 (Wallies
      # 1898), V.4–5 (Landauer 1902/1903, the Latin) and XXI.2 (Rabe 1896).
      UNCOLLATED_TWINS = {
        "tlg0732.tlgX01" => "tlg0732.tlgX01.1st1K-grc1",
        "tlg2001.tlg043" => "tlg2001.tlg043.1st1K-lat1",
        "tlg2001.tlg044" => "tlg2001.tlg044.1st1K-lat1",
        "tlg4026.tlg001" => "tlg4026.tlg001.1st1K-grc1",
        "tlg4026.tlg002" => "tlg4026.tlg002.1st1K-grc1",
        "tlg4026.tlg003" => "tlg4026.tlg003.1st1K-grc1"
      }.freeze

      def self.manifest = MANIFEST

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        catalog = catalog(workdir)
        tei_files(workdir).each do |path|
          urn = "#{URN_PREFIX}#{File.basename(path, '.xml')}"
          yield Nabu::DocumentRef.new(source_id: SLUG, id: urn, path: File.expand_path(path),
                                      metadata: catalog.fetch(urn, {}))
        end
      end

      # The provenance lists are records of encoding decisions, not text.
      def discovery_skips(workdir)
        lists = Dir.glob(File.join(workdir, "provenance", "*")).select { |path| File.file?(path) }.sort
        Nabu::Adapter::DiscoverySkips.new(
          skipped_by_rule: lists.size,
          notes: lists.map do |path|
            "provenance/#{File.basename(path)}: skipped by rule — a list of upstream's encoding decisions, not text"
          end
        )
      end

      def parse(document_ref)
        result = CagTeiParser.new.parse(document_ref.path)
        header = result.header
        unless header.urn == document_ref.id
          raise ParseError,
                "#{document_ref.path}: edition urn #{header.urn.inspect} is not the file's #{document_ref.id}"
        end

        row = document_ref.metadata
        document = Nabu::Document.new(urn: document_ref.id, language: header.language, title: title(row, header),
                                      canonical_path: document_ref.path,
                                      metadata: metadata(document_ref.id, row, header, result))
        result.lines.each_with_index do |line, sequence|
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{line.key}",
                                        language: line_language(line.text, header.language),
                                        text: line.text, sequence: sequence, annotations: line.annotations)
        end
        raise ParseError, "#{document_ref.path}: no lines" if document.empty?

        document
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: REPO_URL, workdir: workdir, progress: progress, force: force)
      end

      private

      # A Greek document's line in Latin words and no Greek letter is Latin
      # (census of v1.3.0: 75 such lines — Moerbeke's Latin printed where
      # Heiberg's Simplicius in De caelo lacks the Greek, a few Latin
      # titles); single-letter diagram labels stay with the document.
      def line_language(text, language)
        return language unless language == "grc"
        return language if text.match?(/\p{Greek}/) || !text.match?(/\p{Latin}{3,}/)

        "lat"
      end

      def tei_files(workdir)
        Dir.glob(File.join(workdir, "tei", "*", "*", "*.xml"))
      end

      # works.tsv: {urn => the row's fields}, empty when absent.
      def catalog(workdir)
        path = File.join(workdir, CATALOG)
        return {} unless File.file?(path)

        header, *rows = SourceRead.utf8_file(path, label: SLUG).split("\n").map { |line| line.split("\t", -1) }
        rows.each_with_object({}) do |cells, out|
          row = header.zip(cells).to_h { |key, value| [key, value.to_s.strip] }
          out[row["urn"]] = row.reject { |_key, value| value.empty? } if row["urn"]
        end
      end

      def title(row, header)
        return header.title if row["title"].nil?

        "#{row['title']} (CAG #{row['cag_volume']})"
      end

      def metadata(urn, row, header, result)
        work = urn.delete_prefix(URN_PREFIX).split(".").first(2).join(".")
        {
          "author" => row["title"]&.split(",")&.first,
          "cag_volume" => row["cag_volume"],
          "editor" => row["editor"],
          "edition_year" => row["year"]&.to_i,
          "cag_pages" => row["cag_pages"],
          "edition" => header.edition,
          "scans" => row["scans"]&.split,
          "twin" => twin(work, row),
          "comments_on" => comments_on(row["file"]),
          "text_nature" => "corrected-ocr",
          "ocr_note" => OCR_NOTE,
          "editorial" => header.editorial,
          "empty_lines" => result.empty_lines,
          "date" => date(work)
        }.compact
      end

      # The First1KGreek file of the same edition: upstream's collation
      # witness, else the verified uncollated one.
      def twin(work, row)
        id = row["first1k_collated"] || UNCOLLATED_TWINS[work]
        id && "#{URN_PREFIX}#{id}"
      end

      def comments_on(file)
        abbreviation = file.to_s[FILE_WORK, 1]
        abbreviation && COMMENTS_ON[abbreviation]
      end

      # The work's row, else the author's; an explicit nil leaves it undated.
      def date(work)
        author = work.split(".").first
        row = ERAS.key?(work) ? ERAS[work] : ERAS[author]
        return nil unless row

        not_before, not_after, raw, klass = row
        { "not_before" => not_before, "not_after" => not_after, "raw" => raw, "class" => klass || "composition" }
      end
    end
  end
end
