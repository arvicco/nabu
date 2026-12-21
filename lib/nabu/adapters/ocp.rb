# frozen_string_literal: true

require "json"

require_relative "ocp_tei_transcription"
require_relative "ocp_tagged_twin"

module Nabu
  module Adapters
    # The Online Critical Pseudepigrapha (OCP; pseudepigrapha.org, general
    # editors Ian W. Scott and Ken M. Penner): critical editions of the "Old
    # Testament" pseudepigrapha and related literature — 1 Enoch, 2 and 4
    # Ezra, the Psalms of Solomon, Jubilees, the Testaments, the Sibylline
    # Oracles, the fragments of the Hellenistic Jewish historians and poets
    # preserved by Eusebius and Clement — every text with its manuscript
    # witnesses: each reading is tagged with the sigla of the witnesses that
    # carry it. Greek, Latin, Syriac, Aramaic, Hebrew and Ge'ez texts, with
    # the project's own English and French translations.
    #
    # == Fetch: one repository, the editions directory
    #
    # github.com/OnlineCriticalPseudepigrapha/Online-Critical-Pseudepigrapha
    # (the project's whole site — the reader software, build scripts, notes).
    # #fetch is one sparse GitFetch with the editions directory as its cone:
    # /static/docs/ (the editions and their rejected serializations, ~77 MB)
    # plus the README and the CC BY licence file (licence provenance). Pure
    # git tree — nothing materialized beside upstream's files.
    #
    # == Grains (census of the master tree, 2026-12-20, commit bb8b0565)
    #
    # static/docs/ serves:
    # - <Work>.xml in the project's own XML (Nabu::Adapters::GrammateusParser,
    #   the "grammateus" family): book > version > unit > reading@mss. 66
    #   files. A BOOK is one work; its VERSIONS are its texts in different
    #   languages or recensions (1 Enoch: the Ge'ez, the Qumran Aramaic, the
    #   Greek, the Latin fragments) or, for a work known only from
    #   quotations, one version per quoting witness (Ezekiel the
    #   Tragedian's 17 fragments in Eusebius); beside them the project's
    #   English and French translation versions.
    #   THE DOCUMENT GRAIN IS ONE VERSION in one ancient language (a version
    #   whose title names several languages — "Polyglot (Hebrew, Greek,
    #   Latin)", "Greek and Latin" — is one document per language, split by
    #   its witnesses' languages). Why the version and not the book: a book
    #   mixes languages and independent editions (the Meyer and Mozley
    #   Latin Lives of Adam and Eve), and the version is upstream's own unit
    #   of text, editor and witness list ("Greek 106 versions" in the desk
    #   census). Why not the witness: a witness is not a text here — most
    #   units carry one reading for all witnesses, and a witness's own text
    #   is the base readings plus its variants, which the apparatus layer
    #   below already holds.
    # - translation versions (English, French — the project's own, labelled
    #   "Greek (English)", "English", "English Translation"): NOT documents;
    #   each pairs with the source version whose refs it shares and rides
    #   that version's passages as the annotation-held translation layer
    #   ("translation", "translation_fr" — Nabu::TranslationKeys). A
    #   bilingual version's English witness ("Greek and English") rides the
    #   same way.
    # - versions with no units (the Testament of Job's Coptic version, a
    #   declared placeholder): skipped by rule, counted.
    # - twin files: five books repeat, with the same base text, a version
    #   another book carries combined — 2Bar-Syr.xml (= 2Bar.xml's Syriac),
    #   Esdr.xml (= 4Ezra.xml's Latin; its divs collapsed into one), Jubi.xml
    #   (= Jub.xml's Latin), TAbA.xml and TAbB.xml (= TAbr.xml's two
    #   recensions). Dry census: the twins' base readings equal the combined
    #   file's unit for unit (2,365/2,365; 729/730; 437/437; 262/262;
    #   175/175 — TAbA/TAbB differ only in witness tagging). Skipped by
    #   rule while the combined file is present; discovered if it ever goes.
    # - <Work>.xml whose root is TEI, not <book>, carrying a DIPLOMATIC
    #   TRANSCRIPTION of one manuscript: DeathJos.xml (the Ge'ez Death of
    #   Joseph from EMML 1939, fols. 162r–168r; its header: "Draft edition
    #   (THREAD3 trial), not yet reviewed. No previous edition of the Ge‘ez
    #   text has been published."). Taken — one document,
    #   urn …:deathjos.diplomatic, one passage per manuscript column
    #   (Nabu::Adapters::OcpTeiTranscription): no other edition of the text
    #   exists, and the draft status rides metadata "edition_status"
    #   verbatim. Its in-file licence is the repository's CC BY 4.0.
    # - <Work>.xml whose root is TEI with no diplomatic transcription:
    #   ApDan_TEI.xml (the Apocalypse of Daniel lemmatized from Lexham's Old
    #   Testament Greek Pseudepigrapha with Morphology, its own header CC
    #   BY-NC 4.0). Not a document — its text is ApDan.xml's, word for word
    #   in all 170 verses — but TAKEN as a layer (Nabu::Adapters::
    #   OcpTaggedTwin): its 2,150 words, each with lemma, part of speech and
    #   morphology tag, ride the Greek version's passages as "tokens" (the
    #   lemma index's gold tier), and that document takes the twin's
    #   non-commercial class (license_override "nc"). Counted in
    #   #discovery_skips as the layer it is.
    # - tei/<Work>.xml — the TEI export of each grammateus file (67 files);
    #   drafts/ (work in progress) and backups/ (*.bak): rejected by rule,
    #   counted in #discovery_skips.
    # - intros.json — each work's introduction and rights statement (the
    #   project's database export): read for the rights note, never a
    #   document. grammateus.dtd and the ctags "tags" files: not content.
    # Reconciliation (dry parse of the master tree, 2026-12-20): upstream's
    # reader index (static/js/reader.js OCP_DOCUMENTS) lists 67 documents =
    # the 66 grammateus files + DeathJos.xml; the 68th top-level XML file is
    # ApDan_TEI.xml. 66 − 5 twins = 61 books parsed → 143 documents (grc
    # 110, lat 22, syc 5, arc 3, hbo 2, gez 1), 0 errors, 15,175 passages
    # (244,963 words); 6,367 variant readings on 1,669 passages; 12,548
    # passages carry an English and 12,221 a French translation; 6 refs
    # with an empty base text mint nothing. DeathJos.xml adds one document
    # (gez) of 27 column passages, 14 of them translated (dry parse,
    # 2026-12-21): 144 documents, 15,202 passages. Skipped by rule: the 5
    # twins, ApDan_TEI.xml (a token layer, above), TJob's empty Coptic
    # version, and 127 files under tei/ (67), drafts/ and backups/.
    #
    # == Text and apparatus
    #
    # Passage = one ref (the div path: chapter and verse, fragment and
    # line), urn …:<book>.<version>:<ref>. Its text is the edition's BASE
    # text — the reading upstream ranks first (option 0, "base") in every
    # unit of the ref, joined with single spaces (units are phrases; the
    # Ge'ez word divider ፡ stays as written). Every other reading of a
    # collated unit rides the passage as one "variants" object: {unit,
    # lemma (the base reading), lemma_mss, mss, text} — witnesses and
    # wording verbatim, an omission as text "". This is the litopys /
    # suttacentral apparatus seam (Nabu::AnnotationKeys "variants", field
    # "text": the variant wordings are searchable with `search
    # --annotations`). A ref whose base text is empty (every unit an
    # omission in the base) mints no passage and is counted ("empty_refs").
    #
    # == Languages
    #
    # Upstream names languages in English ("Ethiopic", "Syriac") or, in the
    # second dialect, by ISO code; LANGUAGES maps them onto existing
    # registry anchors: grc, lat, syc (Syriac), arc (Aramaic), hbo
    # (Hebrew), gez (Ethiopic = Ge'ez), cop. The Aramaic here is Qumran
    # Aramaic throughout (the 1 Enoch fragments, 4Q548, the Visions of
    # Amram) — config/lect_overrides.yml stages it arc:bib.
    #
    # == Dates (composition, attributed; declared coarse)
    #
    # The files carry no date. Each work's introduction (intros.json, the
    # project's own prose, by its editors) states a composition date in
    # most cases; WORK_DATES transcribes it as signed years with the
    # introduction's own sentence verbatim as "raw" (class composition,
    # basis "introduction"). A composition date belongs to the work in its
    # ORIGINAL language: it rides "date" only on the version in the
    # language the introduction says the work was composed in (or, where
    # it names none, the only ancient language upstream holds for the work);
    # every other version — a translation, the Ge'ez or Latin of a Greek or
    # Hebrew work — carries it as "work_date" instead, never as its own
    # date (the date-band lect inference must not stage a late-antique
    # Latin translation by its Greek original's century). Undated: works
    # whose introduction states no closed span ("before the mid-1st c.
    # BCE", "its date is disputed").
    #
    # == Rights
    #
    # The repository README (read 2026-12-20): "Text editions and TEI XML
    # files in static/docs/ — Creative Commons Attribution 4.0
    # International (CC BY 4.0) … with attribution to the Online Critical
    # Pseudepigrapha and the individual editor named in each document's
    # header metadata." Taken at face value → attribution. The per-work
    # rights statements of the project's older database (intros.json
    # "copyright": public domain for most, "by permission of the Society of
    # Biblical Literature" for the Holladay and Charlesworth texts, a
    # non-profit clause on the Visions of Amram, reserved reconstructions in
    # the Qumran Aramaic) ride each document verbatim as "rights_note".
    class Ocp < Adapter
      SLUG = "ocp"
      REPO_URL = "https://github.com/OnlineCriticalPseudepigrapha/Online-Critical-Pseudepigrapha"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Online Critical Pseudepigrapha — critical editions with witness-tagged readings",
        license: "CC BY 4.0 (the repository README: \"Text editions and TEI XML files in static/docs/ — " \
                 "Creative Commons Attribution 4.0 International (CC BY 4.0) … with attribution to the " \
                 "Online Critical Pseudepigrapha and the individual editor named in each document's header " \
                 "metadata\"). Each document carries its work's older rights statement as rights_note",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "grammateus"
      )

      SPARSE = ["/static/docs/", "/README.md", "/LICENSE.CC-BY-4.0"].freeze
      DOCS_DIR = File.join("static", "docs")
      INTROS = "intros.json"

      # Upstream's language names and codes → registry anchors (class note).
      LANGUAGES = {
        "greek" => "grc", "grc" => "grc", "latin" => "lat", "lat" => "lat", "syriac" => "syc", "syc" => "syc",
        "aramaic" => "arc", "arc" => "arc", "hebrew" => "hbo", "hbo" => "hbo", "ethiopic" => "gez",
        "gez" => "gez", "coptic" => "cop", "cop" => "cop", "slavonic" => "chu", "english" => "eng",
        "eng" => "eng", "french" => "fra", "fra" => "fra"
      }.freeze
      LANGUAGE_NAMES = {
        "grc" => "Greek", "lat" => "Latin", "syc" => "Syriac", "arc" => "Aramaic", "hbo" => "Hebrew",
        "gez" => "Ge'ez", "cop" => "Coptic", "chu" => "Slavonic", "eng" => "English", "fra" => "French"
      }.freeze

      # The project's translation languages → the annotation key each rides.
      TRANSLATION_KEYS = { "eng" => "translation", "fra" => "translation_fr" }.freeze

      # The language names a parallel text's title carries (class note).
      LANGUAGE_WORD = /\b(Greek|Latin|Syriac|Aramaic|Hebrew|Ethiopic|Coptic|English|French)\b/

      # Twin file → the combined file carrying the same text (class note).
      TWINS = {
        "2Bar-Syr.xml" => "2Bar.xml", "Esdr.xml" => "4Ezra.xml", "Jubi.xml" => "Jub.xml",
        "TAbA.xml" => "TAbr.xml", "TAbB.xml" => "TAbr.xml"
      }.freeze

      REJECTED_DIRS = {
        "tei" => "TEI export of a grammateus file (the rejected serialization)",
        "drafts" => "upstream draft (work in progress)",
        "backups" => "upstream backup copy"
      }.freeze

      EMPTY_VERSION = "version with no units (a declared placeholder)"

      # The TLG work a whole Greek version is (metadata "tlg" → the work
      # registry's cts token), keyed by the document urn's tail. Each line
      # verified 2026-12-20 by searching the version's opening words in the
      # live catalog: the CLLG (and, where held, First1K / GLAUx) edition of
      # that TLG number answers at its own first passage. Searched with no
      # whole-work match: the fragment authors (their hits are the quoting
      # Father — Eusebius, Clement, Origen, Josephus), the Prayer of
      # Manasseh (held only as Ode 12 inside the Septuagint Odes,
      # tlg0527.tlg028 — a part, not the work), the Testament of Solomon
      # (two TLG recensions, tlg2679.tlg001/002, neither matching at its
      # opening), the Lives of the Prophets, Pseudo-Phocylides, the History
      # of the Rechabites and the Apocalypse of Daniel.
      TLG_WORKS = {
        "1en.greek" => "tlg1463.tlg001", "3bar.greek" => "tlg1154.tlg001", "3macc.greek" => "tlg0527.tlg025",
        "4bar.greek" => "tlg1772.tlg001", "4macc.greek" => "tlg0527.tlg026", "adameve.greek" => "tlg1747.tlg001",
        "apezra.greek" => "tlg1157.tlg001", "josasen.greek" => "tlg1451.tlg001", "letaris.greek" => "tlg1183.tlg001",
        "psssol.greek" => "tlg0527.tlg035", "sedrach.greek" => "tlg2243.tlg001", "sibor.greek" => "tlg1551.tlg001",
        "t12p.greek" => "tlg1700.tlg001", "tabr.recension-a" => "tlg1701.tlg001",
        "tabr.recension-b" => "tlg1701.tlg002", "tjob.greek" => "tlg1702.tlg001"
      }.freeze

      # Each work's composition date from its introduction (class note:
      # Dates), keyed by the file stem: signed years, the introduction's own
      # words as raw (verbatim, its HTML stripped), and the ORIGINAL language
      # — stated by the introduction ("written in Greek"), else the one
      # ancient language upstream holds for the work (marked "sole"), else
      # nil (several held, none named: every version takes work_date).
      # Conversions: "1st c. BCE" → -100..-1, "mid-2nd c. BCE" → -175..-125,
      # "early 2nd c. CE" → 101..135, an "or" / "–" span → its envelope.
      # Works whose introduction gives no closed span stay out (ApocrEzek,
      # ArisEx, ClMal, ElMod, Esdl, Ps-Eup, Theoph: "before …" or
      # "disputed"; the rest name no date).
      WORK_DATES = {
        "1En" => { not_before: -300, not_after: 100, original: nil,
                   raw: "The oldest parts date from the 3rd–2nd c. BCE; the Similitudes are probably from the " \
                        "1st c. CE." },
        "2Bar" => { not_before: 70, not_after: 120, original: nil,
                    raw: "Most scholars conclude the Apocalypse of Baruch (2 Baruch) is a Jewish composition from " \
                         "the regions in or around Judea, written around the end of the first century CE" },
        "3Bar" => { not_before: 1, not_after: 200, original: "grc", # sole
                    raw: "A Jewish work of the 1st–2nd c. CE with Christian revision is the common view" },
        "3Macc" => { not_before: -100, not_after: -1, original: "grc",
                     raw: "It was written in Greek by an Egyptian Jew, probably in the 1st c. BCE" },
        "4Bar" => { not_before: 101, not_after: 135, original: "grc", # sole
                    raw: "Most date it in the early 2nd c. CE, after 70 and before the Bar Kokhba revolt." },
        "4Ezra" => { not_before: 70, not_after: 200, original: "hbo",
                     raw: "4 Ezra was originally composed as a pseudepigraphal Jewish apocalypse, most likely in " \
                          "Hebrew, at some point after 70 CE" },
        "4Macc" => { not_before: 1, not_after: 100, original: "grc",
                     raw: "It was written in Greek by a Jew trained in Stoic thought, probably in the 1st c. CE" },
        # The one manuscript's hand, not the composition (upstream: "the
        # exact date of the composition itself is unknown") — class artifact.
        "4Q548" => { not_before: -50, not_after: -1, original: "arc", class: "artifact",
                     raw: "The scribal hand of the manuscript 4Q548 has been dated to the second half of the first " \
                          "century BCE" },
        "5Ezra" => { not_before: 101, not_after: 300, original: "lat", # sole
                     raw: "Most scholars regard 5 Ezra as a Christian composition of the 2nd or 3rd century CE" },
        "6Ezra" => { not_before: 251, not_after: 300, original: "grc",
                     raw: "6 Ezra is usually dated to the late 3rd century CE and thought to be Christian." },
        "AdamEve" => { not_before: -100, not_after: 400, original: nil,
                       raw: "M.D. Johnson (OTP 2) argued for a Jewish original of c. 100 BCE–200 CE, while others " \
                            "regard the work as Christian, of the 2nd–4th c. CE." },
        "Amram" => { not_before: -200, not_after: -101, original: "arc",
                     raw: "The document was likely written in Aramaic some time in the second century BCE" },
        "ApDan" => { not_before: 801, not_after: 900, original: "grc",
                     raw: "a 9th-century Greek historicized apocalypse" },
        "ApEzra" => { not_before: 101, not_after: 900, original: "grc", # sole
                      raw: "estimates range from the 2nd to the 9th century CE." },
        "Aristob" => { not_before: -175, not_after: -125, original: "grc", # sole
                       raw: "Aristobulus is usually dated to the mid-2nd c. BCE" },
        "Artap" => { not_before: -300, not_after: -101, original: "grc", # sole
                     raw: "He is generally dated to the 3rd–2nd c. BCE, in Egypt." },
        "Demetr" => { not_before: -221, not_after: -204, original: "grc",
                      raw: "Demetrius the Chronographer (late 3rd century BCE, ca. 221-204 BCE) is the earliest " \
                           "datable Jewish author writing in Greek" },
        "Eup" => { not_before: -175, not_after: -125, original: "grc",
                   raw: "If so, he was writing in Judea in the mid-2nd c. BCE." },
        "EzekTrag" => { not_before: -200, not_after: -101, original: "grc",
                        raw: "Ezekiel is usually dated to the 2nd c. BCE and probably wrote in Alexandria." },
        "JosAsen" => { not_before: -100, not_after: 135, original: "grc",
                       raw: "Most scholars place the work in Egyptian Judaism between the 1st c. BCE and the early " \
                            "2nd c. CE" },
        "Justus" => { not_before: 66, not_after: 100, original: "grc",
                      raw: "composed in Greek in the late first century CE" },
        "LetAris" => { not_before: -200, not_after: -101, original: "grc",
                       raw: "Written in Greek by an Alexandrian Jew, the letter is generally dated to the " \
                            "2nd c. BCE." },
        "LivPro" => { not_before: 1, not_after: 100, original: "grc", # sole
                      raw: "Probably Jewish, from 1st-c. CE Palestine, with Christian additions." },
        "Mois" => { not_before: 1, not_after: 50, original: "hbo",
                    raw: "Most scholars conclude that the document was completed in the first half of the first " \
                         "century C.E." },
        "OrJos" => { not_before: 71, not_after: 150, original: "grc",
                     raw: "Composed in Greek, likely in Roman Egypt during the late first or early second century CE" },
        "PhEPoet" => { not_before: -300, not_after: -101, original: "grc",
                       raw: "He is usually dated to the 3rd–2nd c. BCE." },
        "Ps151" => { not_before: -300, not_after: -101, original: "hbo",
                     raw: "Composed in Hebrew in Hellenistic Judaea (likely 3rd-2nd century BCE)" },
        "PsHecat" => { not_before: -300, not_after: -100, original: "grc", # sole
                       raw: "composed in Egypt under the name of Hecataeus of Abdera (ca. 300-100 BCE)" },
        "PsPhoc" => { not_before: -100, not_after: 100, original: "grc", # sole
                      raw: "composed in Hellenistic Jewish circles between 100 BCE and 100 CE" },
        "PssSol" => { not_before: -63, not_after: 70, original: "grc", # sole
                      raw: "composed in Judea during the turbulent midpoint of the first century BCE (ca. 63–37 BCE) " \
                           "and brought into its final composite form prior to the fall of Jerusalem in 70 CE" },
        "TAbr" => { not_before: 1, not_after: 200, original: "grc", # sole
                    raw: "It is usually considered Jewish, from Egypt, around the 1st–2nd c. CE." },
        "TJob" => { not_before: -100, not_after: 100, original: "grc",
                    raw: "It may have been composed in the first century BCE or first century CE (so Spittler, 833)." },
        "TSol" => { not_before: 201, not_after: 235, original: "grc", # sole
                    raw: "Its present form is usually dated to the early 3rd c. CE" },
        "Thallus" => { not_before: 1, not_after: 100, original: "grc", # sole
                       raw: "written by a Samaritan or Jewish chronographer of the 1st century CE" },
        "Theod" => { not_before: -250, not_after: -101, original: "grc",
                     raw: "He is usually dated to the late 3rd or 2nd c. BCE." }
      }.freeze

      def self.manifest = MANIFEST

      def self.upstream_repo_urls = [REPO_URL]

      # The registry anchor for an upstream language name or code, or nil.
      def self.language_code(value) = value && LANGUAGES[value.to_s.strip.downcase]

      def self.slug(text)
        text.to_s.unicode_normalize(:nfkd).gsub(/\p{Mn}/, "").downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-|-\z/, "")
      end

      # A translation version (English, French): a layer, never a document.
      def self.translation?(version)
        return false if parallel?(version)

        TRANSLATION_KEYS.key?(single_language(version))
      end

      # A parallel text (class note): its title names two or more languages
      # AND its witnesses are of two or more ("Greek (English)" names two,
      # but its one witness is the translation).
      def self.parallel?(version)
        version.title.scan(LANGUAGE_WORD).uniq.size >= 2 &&
          version.witnesses.filter_map { |witness| language_code(witness.language) }.uniq.size >= 2
      end

      # A parallel text's languages → their witnesses' abbrevs.
      def self.parallel_languages(version, translations: false)
        version.witnesses.group_by { |witness| language_code(witness.language) }
                         .reject { |code, _| code.nil? || TRANSLATION_KEYS.key?(code) != translations }
                         .transform_values { |witnesses| witnesses.map(&:abbrev) }
      end

      # A single-language version's language: its own attribute, else its
      # witnesses' one ancient language.
      def self.single_language(version)
        own = language_code(version.language) || language_code(version.lang)
        return own if own

        codes = version.witnesses.filter_map { |witness| language_code(witness.language) }
        codes = codes.reject { |code| TRANSLATION_KEYS.key?(code) }.uniq
        codes.one? ? codes.first : nil
      end

      def discover(workdir)
        return enum_for(:discover, workdir) unless block_given?

        edition_paths(workdir).each do |path|
          file = File.basename(path)
          if tei?(path)
            yield Nabu::DocumentRef.new(source_id: SLUG, id: transcription_urn(path), path: path,
                                        metadata: { "file" => file })
            next
          end
          entries = begin
            plan(read_book(path), work_of(path))
          rescue Nabu::ParseError
            # A file that will not parse still yields one ref, so #parse
            # raises it into quarantine — never a silent discovery gap.
            yield Nabu::DocumentRef.new(source_id: SLUG, id: "urn:nabu:#{SLUG}:#{self.class.slug(work_of(path))}",
                                        path: path, metadata: { "file" => file })
            next
          end
          entries.each do |entry|
            yield Nabu::DocumentRef.new(
              source_id: SLUG, id: entry.fetch(:urn), path: path,
              metadata: { "file" => file, "version" => entry.fetch(:version).index,
                          "language" => entry.fetch(:language) }
            )
          end
        end
      end

      def discovery_skips(workdir)
        notes = []
        docs = File.join(workdir, DOCS_DIR)
        REJECTED_DIRS.each do |dir, why|
          Dir.glob(File.join(docs, dir, "**", "*")).each do |path|
            notes << "#{relative(workdir, path)}: #{why}" if File.file?(path)
          end
        end
        Dir.glob(File.join(docs, "*.xml")).each do |path|
          reason = file_skip_reason(path)
          notes << "#{relative(workdir, path)}: #{reason}" if reason
        end
        edition_paths(workdir).each do |path|
          next if tei?(path)

          book = book_at(path) or next
          book.versions.select { |version| version.units.empty? }.each do |version|
            notes << "#{relative(workdir, path)} version #{version.index} (#{version.title}): #{EMPTY_VERSION}"
          end
        end
        DiscoverySkips.new(skipped_by_rule: notes.size, notes: notes)
      end

      def parse(document_ref)
        path = document_ref.path
        return transcription(path).build(document_ref.id) if tei?(path)

        book = read_book(path)
        entries = plan(book, work_of(path))
        entry = entries.find { |candidate| candidate.fetch(:urn) == document_ref.id }
        raise Nabu::ParseError, "#{path}: no version answers to #{document_ref.id}" unless entry

        intro = intros(File.dirname(path))[File.basename(path)]
        DocumentBuilder.new(book, entry, work: work_of(path), path: path, intro: intro,
                                         twin: twin_for(path, entry, entries)).build
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force, sparse: SPARSE)
      end

      private

      # Seam for tests (the house local-git pattern).
      def repo_url = REPO_URL

      def edition_paths(workdir)
        Dir.glob(File.join(workdir, DOCS_DIR, "*.xml")).reject { |path| file_skip_reason(path) }
      end

      # The tagged twin whose tokens ride +entry+ (class note), or nil: the
      # twin of the entry's work in its language, when that language names
      # one version only (a twin tags one text).
      def twin_for(path, entry, entries)
        language = entry.fetch(:language)
        return nil unless entries.one? { |candidate| candidate.fetch(:language) == language }

        OcpTaggedTwin.for(File.dirname(path), work: work_of(path), language: language)
      end

      # The skip note of a tagged twin whose edition is present, or nil.
      def tagged_twin_note(path)
        name = File.basename(path)
        work = OcpTaggedTwin.edition_of(name) or return nil
        edition = File.join(File.dirname(path), "#{work}.xml")
        return nil unless File.file?(edition)

        language = OcpTaggedTwin::TWINS.fetch(name).fetch(:language)
        book = book_at(edition)
        entry = book && plan(book, work).find { |candidate| candidate.fetch(:language) == language }
        target = entry ? entry.fetch(:urn) : "#{work}.xml"
        "the lemmatized twin of #{work}.xml — its tokens ride #{target} as a token layer"
      rescue Nabu::ParseError
        nil
      end

      # Why a top-level XML file is not an edition (class note), or nil.
      def file_skip_reason(path)
        name = File.basename(path)
        twin_note = tagged_twin_note(path)
        return twin_note if twin_note

        main = TWINS[name]
        if main && File.file?(File.join(File.dirname(path), main))
          return "twin of #{main} (the same version, served again)"
        end

        root = root_name(path)
        return nil if root == "book"
        return nil if root == "TEI" && OcpTeiTranscription.transcription?(SourceRead.utf8_file(path, label: SLUG))

        "not a grammateus edition (root <#{root}> — a TEI serialization or draft)"
      end

      # A top-level TEI file that passed the edition filter: a diplomatic
      # transcription (class note).
      def tei?(path) = root_name(path) == "TEI"

      def transcription(path)
        OcpTeiTranscription.new(SourceRead.utf8_file(path, label: SLUG), work: work_of(path), path: path)
      end

      def transcription_urn(path) = "urn:nabu:#{SLUG}:#{self.class.slug(work_of(path))}.diplomatic"

      def root_name(path)
        SourceRead.binary_file(path) do |io|
          head = io.read(4096).to_s.force_encoding(Encoding::UTF_8).scrub
          head.sub(/<\?xml[^>]*\?>/, "").sub(/<!DOCTYPE[^>]*>/, "").gsub(/<!--.*?-->/m, "")[/<([A-Za-z][\w:-]*)/, 1]
        end
      end

      # One book parsed per file: a book yields several documents, parsed
      # one after another, so the last book is kept (keyed by path, size
      # and mtime — a changed file re-parses).
      def read_book(path)
        stat = File.stat(path)
        key = [path, stat.size, stat.mtime]
        return @last_book.last if @last_book&.first == key

        book = GrammateusParser.parse(SourceRead.utf8_file(path, label: SLUG), label: path)
        @last_book = [key, book]
        book
      end

      def book_at(path)
        read_book(path)
      rescue Nabu::ParseError
        nil # the census only; #discover routes a broken file to quarantine
      end

      # The work key: the file's own stem ("1En", "Ps-Eup") — what the
      # reader index, intros.json and the work tables key on.
      def work_of(path) = File.basename(path, ".xml")

      # Every document a book yields (class note: the grain), in version
      # order: {urn:, version:, language:, witnesses: (the abbrevs of a
      # parallel text's language, else nil), parallel:}.
      def plan(book, work)
        sources = book.versions.reject { |version| version.units.empty? || self.class.translation?(version) }
        entries = sources.flat_map { |version| entries_for(work, version) }
        dupes = entries.group_by { |entry| entry.fetch(:urn) }.select { |_, list| list.size > 1 }.keys
        raise Nabu::ParseError, "#{work}: version urns collide: #{dupes.join(', ')}" unless dupes.empty?

        entries
      end

      def entries_for(work, version)
        base = "urn:nabu:#{SLUG}:#{self.class.slug(work)}.#{version_slug(version)}"
        if self.class.parallel?(version)
          self.class.parallel_languages(version).map do |code, abbrevs|
            { urn: "#{base}.#{code}", version: version, language: code, witnesses: abbrevs, parallel: true }
          end
        else
          code = self.class.single_language(version)
          raise Nabu::ParseError, "#{work}: version #{version.index} names no language" unless code

          [{ urn: base, version: version, language: code, witnesses: nil, parallel: false }]
        end
      end

      # The version's title as a slug; an untitled version takes its
      # language's name ("PssSol" and "Esdl" title their one text "").
      def version_slug(version)
        slug = self.class.slug(version.title)
        return slug unless slug.empty?

        self.class.slug(LANGUAGE_NAMES.fetch(self.class.single_language(version), "text"))
      end

      def intros(dir)
        @intros ||= {}
        @intros[dir] ||= begin
          path = File.join(dir, INTROS)
          File.file?(path) ? JSON.parse(SourceRead.utf8_file(path, label: "ocp intros")).fetch("documents", {}) : {}
        rescue JSON::ParserError
          {}
        end
      end

      def relative(workdir, path) = path.delete_prefix("#{workdir}/")

      # One document from one planned entry (class note: text, apparatus,
      # translations, dates, rights).
      class DocumentBuilder
        def initialize(book, entry, work:, path:, intro:, twin: nil)
          @twin = twin
          @book = book
          @entry = entry
          @version = entry.fetch(:version)
          @language = entry.fetch(:language)
          @work = work
          @path = path
          @intro = intro || {}
          @counts = Hash.new(0)
        end

        def build
          translations = paired_translations
          passages = []
          @version.refs.each do |path, units|
            passage = passage(path, units, translations, passages.size)
            passage ? passages << passage : @counts["empty_refs"] += 1
          end
          raise Nabu::DocumentSkipped.new("#{@path}: #{EMPTY_TEXT}", reason: EMPTY_TEXT) if passages.empty?

          document = Nabu::Document.new(urn: @entry.fetch(:urn), language: @language, canonical_path: @path,
                                        title: title, metadata: metadata(translations),
                                        license_override: token_layer? ? @twin.license_class : nil)
          passages.each { |passage| document << passage }
          document
        end

        EMPTY_TEXT = "version whose base text is empty in every ref"

        private

        def title
          name = @version.title.empty? ? LANGUAGE_NAMES.fetch(@language) : @version.title
          name = "#{name}, #{LANGUAGE_NAMES.fetch(@language)}" if @entry.fetch(:parallel)
          "#{@book.title} — #{name}"
        end

        # The translation versions paired with this version (class note):
        # language code → { path => joined text }. A parallel text's own
        # translation witnesses ride per unit instead (#unit_translations).
        def paired_translations
          sources = @book.versions.reject { |version| version.units.empty? || Ocp.translation?(version) }
          @book.versions.select { |version| Ocp.translation?(version) && !version.units.empty? }
                        .each_with_object({}) do |candidate, out|
            next unless pair_of(candidate, sources)&.index == @version.index

            code = Ocp.single_language(candidate)
            out[code] = candidate.refs.transform_values do |units|
              join(units.map do |unit|
                base_text(unit.readings)
              end)
            end
          end
        end

        # The source version a translation version renders: the one whose
        # refs it shares; among several, the one its title names first.
        def pair_of(candidate, sources)
          keys = candidate.refs.keys
          matching = sources.select { |source| source.refs.keys == keys }
          return matching.first if matching.one?

          named = matching.select { |source| !source.title.empty? && candidate.title.start_with?(source.title) }
          named.max_by { |source| source.title.size }
        end

        def passage(path, units, translations, sequence)
          pieces = []
          variants = []
          in_version = Hash.new { |hash, key| hash[key] = [] }
          units.each do |unit|
            mine, rendered = split(unit.readings)
            rendered.each { |code, readings| in_version[code] << base_text(readings) }
            next if mine.empty?

            base, *others = ordered(mine)
            pieces << own(base.text)
            others.each { |reading| variants << variant(unit, base, reading) }
          end
          text = join(pieces)
          return nil if text.empty?

          @counts["variant_readings"] += variants.size
          @counts["apparatus_units"] += variants.map { |variant| variant["unit"] }.uniq.size
          annotations = annotations(path, variants, translations, in_version)
          twin_tokens(ref_segment(path), text)&.then { |tokens| annotations["tokens"] = tokens }
          Nabu::Passage.new(urn: "#{@entry.fetch(:urn)}:#{ref_segment(path)}", language: @language, text: text,
                            annotations: annotations, sequence: sequence)
        end

        # The tagged twin's tokens for one passage (class note), counted.
        def twin_tokens(ref, text)
          return nil unless @twin&.verses&.key?(ref)

          tokens = @twin.tokens_for(ref, text)
          if tokens
            @counts["twin_passages"] += 1
            @counts["twin_tokens"] += tokens.size
          else
            @counts["twin_mismatched"] += 1
          end
          tokens
        end

        def token_layer? = @counts["twin_passages"].positive?

        # The token layer's provenance (class note), when the twin tagged
        # any passage.
        def token_layer
          return nil unless token_layer?

          { "file" => File.basename(@twin.path), "licence" => @twin.licence, "annotator" => @twin.annotator,
            "source" => @twin.source, "passages" => @counts["twin_passages"], "tokens" => @counts["twin_tokens"],
            "mismatched" => @counts["twin_mismatched"] }.compact
        end

        def annotations(path, variants, translations, in_version)
          out = { "ref" => GrammateusParser.ref_label(path, @version.divisions) }
          out["variants"] = variants unless variants.empty?
          TRANSLATION_KEYS.each do |code, key|
            rendered = [translations.dig(code, path), join(in_version[code])].compact.reject(&:empty?)
            next if rendered.empty?

            @counts["translated_refs_#{code}"] += 1
            out[key] = rendered.join(" ")
          end
          out
        end

        # A unit's readings in this document's language, and its
        # translation witnesses' readings by language (class note).
        def split(readings)
          translation_mss = translation_witnesses
          rendered = Hash.new { |hash, key| hash[key] = [] }
          own = readings.select do |reading|
            code = reading.mss.filter_map { |abbrev| translation_mss[abbrev] }.first
            next true unless code

            rendered[code] << reading
            false
          end
          own = own.select { |reading| reading.mss.intersect?(@entry.fetch(:witnesses)) } if @entry.fetch(:parallel)
          [own, rendered]
        end

        def translation_witnesses
          @translation_witnesses ||= @version.witnesses.each_with_object({}) do |witness, out|
            code = Ocp.language_code(witness.language)
            out[witness.abbrev] = code if TRANSLATION_KEYS.key?(code)
          end
        end

        # Readings in upstream's rank: option 0 (or "base") first, then the
        # numbered options; document order breaks ties.
        def ordered(readings)
          readings.each_with_index.sort_by { |reading, index| [rank(reading.option), index] }.map(&:first)
        end

        def rank(option) = option.match?(/\A\d+\z/) ? option.to_i : -1

        def base_text(readings) = readings.empty? ? "" : clean(ordered(readings).first.text)

        def variant(unit, base, reading)
          { "unit" => unit.id, "lemma" => own(base.text), "lemma_mss" => base.mss, "mss" => reading.mss,
            "text" => own(reading.text) }
        end

        def clean(text) = Nabu::Normalize.nfc(squeeze(text))

        # Text in the document's own language: NFC, except the hbo/arc
        # exemption (Normalize::NFC_EXEMPT_LANGUAGES) — stored byte-verbatim.
        def own(text) = Nabu::Normalize.nfc_exempt?(@language) ? squeeze(text) : clean(text)

        def squeeze(text) = text.to_s.gsub(/\s+/, " ").strip

        def join(pieces) = pieces.reject(&:empty?).join(" ")

        # The ref as a urn segment: each div number reduced to letters,
        # digits, "_" and "-" ("{heading}" → "heading"), joined by ".".
        def ref_segment(path)
          return GrammateusParser::ROOT_REF if path.empty?

          path.map { |number| number.gsub(/[^\p{Alnum}_-]+/, "").then { _1.empty? ? "0" : _1 } }.join(".")
        end

        def metadata(translations)
          {
            "work" => @work,
            "book_title" => @book.title,
            "version_title" => @version.title.empty? ? nil : @version.title,
            "version" => @version.index,
            "editor" => @version.author,
            "fragment" => @version.fragment,
            "text_structure" => @book.text_structure,
            "divisions" => @version.divisions.filter_map(&:label),
            "witnesses" => witnesses,
            "translations" => translations.keys.sort.then { _1.empty? ? nil : _1 },
            "apparatus_units" => @counts["apparatus_units"],
            "variant_readings" => @counts["variant_readings"],
            "empty_refs" => @counts["empty_refs"],
            "rights_note" => rights_note,
            "token_layer" => token_layer,
            "tlg" => TLG_WORKS[@entry.fetch(:urn).delete_prefix("urn:nabu:#{SLUG}:")]
          }.merge(dates).reject { |_, value| value.nil? || value == [] || value == "" }
        end

        def witnesses
          own = @entry.fetch(:witnesses)
          @version.witnesses.filter_map do |witness|
            next if own && !own.include?(witness.abbrev)
            next if translation_witnesses.key?(witness.abbrev)

            { "abbrev" => witness.abbrev, "name" => witness.name, "language" => witness.language }.compact
          end
        end

        def rights_note
          note = @intro.dig("fields", "copyright").to_s.gsub(/<[^>]+>/, " ").gsub("&nbsp;", " ")
          note = Nabu::Normalize.nfc(note.gsub(/\s+/, " ").strip)
          note.empty? ? nil : note
        end

        # The work's composition date (class note: Dates) — "date" on the
        # version in the work's original language, "work_date" elsewhere.
        def dates
          entry = WORK_DATES[@work] or return {}

          date = { "not_before" => entry.fetch(:not_before), "not_after" => entry.fetch(:not_after),
                   "raw" => entry.fetch(:raw), "basis" => "introduction",
                   "class" => entry.fetch(:class, "composition") }
          entry.fetch(:original) == @language ? { "date" => date } : { "work_date" => date }
        end
      end
    end
  end
end
