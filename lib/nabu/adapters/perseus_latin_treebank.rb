# frozen_string_literal: true

require_relative "agdt_xml_parser"
require_relative "mqdq"

module Nabu
  module Adapters
    # The Latin Dependency Treebank 2.1 — the Latin half of the Perseus
    # Ancient Greek and Latin Dependency Treebank (AGLDT; Bamman, Crane,
    # Celano, Mellano and the Tufts annotators), github.com/PerseusDL/
    # treebank_data, v2.1/Latin: twelve Latin works, every word annotated
    # by hand for lemma, 9-place morphology (postag) and dependency head and
    # relation under the Guidelines for the Syntactic Annotation of Latin
    # Treebanks 1.3. The README calls the data "semi-automatically
    # annotated" (Arethusa's suggestions, every token decided by an
    # annotator; a second annotator, Anastasia Mellano, revised the texts
    # it names) — the treebank IS the hand annotation, so lemma tier gold
    # (the default; sources.yml declares nothing). A thin composition of
    # the agdt-xml family (AgdtXmlParser); the adapter owns identity, the
    # work table, the dating and the sparse fetch.
    #
    # == Identity
    #
    # document urn  the file's own treebank CTS urn (<treebank @cts>):
    #               urn:cts:latinLit:phi0448.phi001.perseus-lat1.tb — the
    #               ".tb" edition id keeps it apart from perseus-latin's
    #               reading editions of the same works
    # passage urn   <document urn>:<sentence @id> — the id UD_Latin-Perseus
    #               carries in its sent_ids ("phi0448.phi001.perseus-lat1.tb.xml@5")
    #
    # The Vulgate file is the Apocalypse (biblScope "Apocalypsis") under
    # the Greek New Testament's CTS work, urn:cts:greekLit:tlg0031.tlg027 —
    # upstream's own urn, kept.
    #
    # == The work table (WORKS)
    #
    # Author and work are transcribed from upstream's own catalogue, the
    # table in v2.1/Latin/README.md, keyed by the CTS work of each file;
    # the header's biblStruct rides beside it verbatim (bibl_*). They
    # disagree once: the Tacitus file (phi1351.phi005, the PHI number of
    # the Annales) is titled "Annales" in its biblStruct, but the README
    # lists Historiae 1.1-21 and the text is the Historiae ("Initium mihi
    # operis Servius Galba iterum Titus Vinius consules erunt", Hist. 1.1)
    # — the README's work is the title. The same README names the four
    # files left unrevised (Bellum Catilinae, Metamorphoses, Satyricon,
    # Vulgata), whose bare enclitics precede their host
    # (+enclitics_precede+, AgdtXmlParser class note).
    #
    # == Dating
    #
    # The asset carries no composition date. The four poets take the era
    # class the held mqdq source assigns their works (Mqdq.era_date, its
    # header code 3 "aetas Augusti et Tiberii", −44…37, class composition:
    # Propertius, Vergil, Ovid, Phaedrus — read from mqdq's live documents
    # 2026-12-13), reused, not restated. No held source dates the prose
    # works (perseus-latin dates its editions by imprint, lasla carries no
    # date), so they take the biblStruct imprint year of the edition the
    # text was treebanked from, class edition — the perseus-latin
    # precedent (Caesar 1914, Cicero 1908, Sallust 1919, Petronius 1913,
    # Tacitus 1906); the Res Gestae, Suetonius and the Vulgate name none
    # and stay undated.
    #
    # == Upstream count reconciliation (v2.1, 2026-12-13)
    #
    # The Latin README advertises 12 texts; v2.1/Latin/texts serves 12
    # files, 4,936 sentences / 79,670 words. Dry parse of all 12 through
    # this adapter: 12 documents / 4,935 passages, 0 errors — the one
    # sentence short is Vulgate sentence 253, a lone elliptic node with no
    # surface; 67,032 tokens carry a lemma. Against the live catalogue's
    # UD_Latin-Perseus, 1,936 of its 1,951 sentences of five words or more
    # find this source's copy by the same-sentence key (the residue: the
    # unrevised files' few enclitics placed after their host, and "nec"
    # split as "ne"+"c" — declared coarseness). The Greek half (v2.1/Greek/texts, 34 files, 33,555
    # sentences) lies outside the sparse cone and is skipped by rule
    # wherever a Greek file is present: the library holds those trees
    # through ud's UD_Ancient_Greek-Perseus conversion and GLAUx's
    # hand-annotated copy of the AGDT (a sample of 200 v2.1 Greek
    # sentences, 2026-12-13: 185 found as a gold copy by the same-sentence
    # key — 182 in GLAUx's hand-annotated sentences, 83 in ud — and the 15
    # others differ in tokenization, not held at all by that key).
    #
    # == License (provenance facts)
    #
    # The repository README: "Contents of this repository are licensed
    # under a Creative Commons Attribution-ShareAlike 3.0 United States
    # License" (creativecommons.org/licenses/by-sa/3.0/us/), "Copyright
    # 2014 The Perseus Digital Library, Tufts University" → class
    # attribution. No separate LICENSE file is served.
    class PerseusLatinTreebank < Adapter
      REPO_URL = "https://github.com/PerseusDL/treebank_data"

      # The Latin release (texts, README, tagset) and the root README that
      # states the licence; the Greek half and the older releases never
      # transfer.
      SPARSE_PATHS = ["v2.1/Latin", "README.md"].freeze
      LATIN_TEXTS = File.join("v2.1", "Latin", "texts")
      GREEK_TEXTS = File.join("v2.1", "Greek", "texts")
      LANGUAGE = "lat"
      CTS_ATTRIBUTE = /\bcts="([^"]+)"/
      CTS_WORK = /:((?:tlg|phi|stoa)\d{4}[a-z]?\.(?:tlg|phi|abo|stoa)\d{3})\./
      private_constant :CTS_ATTRIBUTE, :CTS_WORK

      # CTS work → upstream's README row (author | text (extent)), plus the
      # README's unrevised list and the mqdq work whose era class dates a
      # poet (class note).
      WORKS = {
        "phi0448.phi001" => { author: "Caesar", work: "Commentarii de Bello Gallico",
                              extent: "2.1-2.3; 2.5; 2.7; 2.9; 2.14-2.18; 2.32-2.33" },
        "phi0474.phi013" => { author: "Cicero", work: "In Catilinam", extent: "1.1-2.11" },
        "phi0620.phi001" => { author: "Propertius", work: "Elegiae", extent: "1.1-1.22",
                              era: ["3", "aetas Augusti et Tiberii", "Propertius, elegiae 1"] },
        "phi0631.phi001" => { author: "Sallust", work: "Bellum Catilinae", enclitics_precede: true },
        "phi0690.phi003" => { author: "Vergil", work: "Aeneid", extent: "6.1-6.336",
                              era: ["3", "aetas Augusti et Tiberii", "Vergilius, Aeneis"] },
        "phi0959.phi006" => { author: "Ovid", work: "Metamorphoses", extent: "1.1-1.778", enclitics_precede: true,
                              era: ["3", "aetas Augusti et Tiberii", "Ouidius, metamorphoses"] },
        "phi0972.phi001" => { author: "Petronius", work: "Satyricon", extent: "26-78", enclitics_precede: true },
        "phi0975.phi001" => { author: "Phaedrus", work: "Fabulae", extent: "1-3",
                              era: ["3", "aetas Augusti et Tiberii", "Phaedrus, fabulae 1"] },
        "phi1221.phi007" => { author: "Augustus", work: "Res Gestae" },
        "phi1348.abo012" => { author: "Suetonius", work: "Life of Augustus", extent: "1-55" },
        "phi1351.phi005" => { author: "Tacitus", work: "Historiae", extent: "1.1.21" },
        "tlg0031.tlg027" => { author: "Jerome", work: "Vulgata", enclitics_precede: true }
      }.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "perseus-latin-treebank",
        name: "Latin Dependency Treebank 2.1 (Perseus AGLDT)",
        license: "CC BY-SA 3.0 US (repository README, verbatim: \"Contents of this repository are licensed " \
                 "under a Creative Commons Attribution-ShareAlike 3.0 United States License\"; \"Copyright " \
                 "2014 The Perseus Digital Library, Tufts University\")",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "agdt-xml"
      )

      def self.manifest = MANIFEST

      # The date one work carries (class note "Dating"): the mqdq era class
      # for a poet, else the edition's imprint year, else nil.
      def self.date_for(cts_work, bibl)
        code, label, = WORKS.dig(cts_work, :era)
        return Mqdq.era_date(code, label) if code

        year = bibl["date"].to_s[/\A\d{4}\z/]&.to_i
        return nil unless year

        place = [bibl["editor"], bibl["pubPlace"]].compact.join(", ")
        { "not_before" => year, "not_after" => year, "raw" => place.empty? ? year.to_s : "#{year} (#{place})",
          "class" => "edition" }
      end

      # One DocumentRef per Latin file, id = its treebank CTS urn (a header
      # peek), sorted.
      def discover(workdir, &)
        return enum_for(:discover, workdir) unless block_given?

        files(workdir, LATIN_TEXTS).map { |path| ref(path) }.sort_by(&:id).each(&)
      end

      def discovery_skips(workdir)
        greek = files(workdir, GREEK_TEXTS)
        return Adapter::DiscoverySkips.new if greek.empty?

        note = "#{greek.size} Greek treebank file#{'s' unless greek.size == 1} (the Latin lane only: the Greek " \
               "trees are held through ud's UD_Ancient_Greek-Perseus conversion and GLAUx's hand-annotated copy)"
        Adapter::DiscoverySkips.new(skipped_by_rule: greek.size, notes: [note])
      end

      def parse(document_ref)
        path = document_ref.path
        header = AgdtXmlParser.header(path)
        raise ParseError, "#{path}: xml:lang #{header.lang.inspect}, not Latin" unless header.lang == "la"

        cts_work = document_ref.id[CTS_WORK, 1]
        work = WORKS.fetch(cts_work, {})
        AgdtXmlParser.new.parse(path, urn: document_ref.id, language: LANGUAGE, title: title(work, header),
                                      metadata: metadata(document_ref.id, cts_work, work, header),
                                      enclitics_precede: work.fetch(:enclitics_precede, false))
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force, sparse: SPARSE_PATHS)
      end

      private

      # Seam for tests (the house local-git pattern).
      def repo_url = REPO_URL

      def files(workdir, dir)
        Dir.glob(File.join(workdir, dir, "*.xml"))
      end

      def ref(path)
        cts = SourceRead.binary_file(path) do |io|
          io.read(2048)
        end.to_s.force_encoding(Encoding::UTF_8).scrub[CTS_ATTRIBUTE, 1]
        id = cts || "urn:nabu:perseus-latin-treebank:#{File.basename(path, '.xml')}"
        DocumentRef.new(source_id: manifest.id, id: id, path: File.expand_path(path))
      end

      def title(work, header)
        author = work[:author] || header.bibl["author"]
        name = work[:work] || header.bibl["title"]
        [author, name].compact.join(" — ").then { |t| t.empty? ? nil : t }
      end

      def metadata(urn, cts_work, work, header)
        bibl = header.bibl
        {
          "cts_work" => cts_work,
          "work_urn" => cts_work && (urn[/\Aurn:cts:\w+:/] + cts_work),
          "author" => work[:author] || bibl["author"],
          "work" => work[:work] || bibl["title"],
          "extent" => work[:extent] || bibl["biblScope"],
          "bibl_author" => bibl["author"], "bibl_title" => bibl["title"], "bibl_scope" => bibl["biblScope"],
          "editor" => bibl["editor"], "publisher" => bibl["publisher"], "pub_place" => bibl["pubPlace"],
          "edition_date" => bibl["date"],
          "release" => header.version, "release_date" => header.release_date,
          "annotation_scheme" => header.annotation_scheme, "annotation_format" => header.format,
          "annotators" => (header.responsibilities unless header.responsibilities.empty?),
          "date" => self.class.date_for(cts_work, bibl),
          "date_basis" => work[:era] && "the mqdq era class of #{work[:era].last}"
        }.compact
      end
    end
  end
end
