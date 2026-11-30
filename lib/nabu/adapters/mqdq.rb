# frozen_string_literal: true

require "nokogiri"
require_relative "source_read"
require_relative "../fetch/zip_fetch"

module Nabu
  module Adapters
    # Musisque Deoque (MQDQ) — "the whole corpus of the Latin poets, from
    # the beginnings to the end of VIIth century" (the deposit's own
    # description): Latin verse from the archaic cult hymns and Livius
    # Andronicus through Plautus, Ennius, Lucretius, Catullus, Vergil,
    # Horace, Ovid, Lucan, Statius, Martial, Juvenal, Claudian, Prudentius,
    # Ausonius, Boethius and Venantius Fortunatus to the 7th-century
    # Visigothic poets, with the fragments and the inscribed verse. Built
    # at Università Ca' Foscari Venezia (PI Paolo Mastandrea; encoded
    # collection Luigi Tessarolo; data migration Daniele Fusi), deposited
    # in the CLARIN-IT repository of ILC-CNR as one zip
    # (hdl:20.500.11752/OPEN-555, "MQDQ.zip", 2021-04-29). Each work is a
    # TEI P5 file ("MQDQ profile") naming the edition it transcribes
    # (Ribbeck, Blänsdorf, Mynors …), every verse an <l> with its number
    # and, for most works, every word a <w>.
    #
    # == Upstream's delivery grains (census of the pinned zip, 2026-11-30)
    #
    # The zip holds 276 author directories and 886 files, no other entry:
    # - <AUTHOR>/<AUTHOR>-<work>.xml — 642 TEXT files (one work, or one
    #   book of a work: HOR-car1 … HOR-car4, MART-ep01 …): TAKEN, one
    #   document each.
    # - <AUTHOR>/<AUTHOR>-<work>-app.xml — 244 APPARATUS files, one beside
    #   its text file (no orphan): REJECTED BY RULE, counted in
    #   discovery_skips. The apparatus is a separate scholarly layer, not
    #   text: <app from="#d001w6" to="#d001w6"> entries anchored on the
    #   text file's WORD ids (spans cross verse boundaries), lemma and
    #   readings with witness sigla that resolve only through per-section
    #   <listWit>/<listBibl> lists, margin notes of loci similes and the
    #   ancient "contextus" quoting a fragment. Attaching it to passages
    #   needs the witness resolution and a word→line join over word ids
    #   that upstream itself duplicates in places (ID errors below) — a
    #   lane of its own, never a rider on the text parse.
    # Anything else counts unrecognized.
    #
    # == The documents and passages
    #
    #   urn:nabu:mqdq:<AUTHOR>-<work>                 e.g. urn:nabu:mqdq:VERG-aene
    #   urn:nabu:mqdq:<AUTHOR>-<work>:<tail>          e.g. …:VERG-aene:1.1
    #
    # The id is upstream's own (the file stem = the title's xml:id).
    # Passage = one body <l> (a verse) or <p> (an extra-text line upstream
    # marks non-metrical: "LIBER PRIMUS", a rubric, a poem's title — its
    # metDecl's "X Linea non metrica / Extra-text"), annotated
    # "extra_text". Text = the element's text (the <w> tokens joined by
    # the whitespace between them), whitespace collapsed, otherwise
    # VERBATIM — the edition's <…> supplements, †cruces† and
    # bracketed metrical notes stay.
    #
    # Tail = upstream's own numbering, as the citation reads: the <head>
    # label (abbr, else title) of each enclosing <div1>/<div2> — the book
    # (VERG-aene 1), the poem (HOR-car1 1), the carmen inside a book
    # (BOETH-cons 1.1) — then the verse's n. A label's closing period
    # drops ("praef." → praef) and inner spaces become "_" ("prol. 9" →
    # prol_9); a ":" becomes "_". A div without a label is cited by its
    # 1-based position among its siblings, "s<k>", unless it is the only
    # one (then it adds no segment). An extra-text <p>'s n ("0|1": the
    # first extra line after verse 0) reads with "+" for "|" (0+1);
    # "tit." → tit. An element without n is "@<k>" (its position in its
    # div). Upstream repeats a verse number in places (a fragment
    # collection numbering each fragment's lines from 1 in one div, a
    # double-numbered verse); the repeat takes "~2", "~3" … in document
    # order, so every tail is unique and stable for the pinned zip. The
    # raw n rides as "n".
    #
    # Language: the corpus is Latin (every header: <language
    # ident="lat">); a verse written wholly in Greek letters (no Latin
    # letter — Ausonius' and Terentianus Maurus' Greek lines) is grc, the
    # document stays lat. Greek WORDS inside a Latin verse stay in the lat
    # passage (declared coarse).
    #
    # == Malformed files (declared)
    #
    # 29 text files raise libxml ERRORS that are ID-validity complaints,
    # never structure: a duplicated xml:id ("ID d017w3000 already
    # defined": ANTH-anth, CALV-frag, CE-appe, CIC-phae, HOR-epi1,
    # SEN-agam, SEN-phae) or a div2 xml:id that is not an NCName ("001c000"
    # in the Claudian, Prudentius-group and Ps.-Cato files). The tree is
    # whole; they parse as is and carry "xml_errors" (the count and the
    # first message) in metadata.
    #
    # == Mined axes
    #
    # - Date: every header's <author><date ana="N"> — upstream's 8-step era
    #   code, the label beside it (verbatim, census of 642 files):
    #
    #     1 peruetusta                   2  files  UNDATED
    #     2 aetas liberae rei publicae   129       -509 … -27
    #     3 aetas Augusti et Tiberii     100        -44 …  37
    #     4 saec. I me. - II             112         50 … 200
    #     5 saec. III - IV me.            37        201 … 350
    #     6 saec. IV me. - V             161        350 … 500
    #     7 saec. VI - VII ex.            97        501 … 700
    #     8 aetatis uariae                4  files  UNDATED
    #
    #   Each envelope reads the LABEL itself: 2 = the free Republic, from
    #   the expulsion of the kings (509, the traditional date) to the
    #   settlement of 27 BCE that made Octavian Augustus; 3 = the ages of
    #   Augustus and Tiberius, from Caesar's death (44 BCE, Octavian's
    #   entry) to Tiberius' death in 37 CE; 4 = the mid-1st century to the
    #   end of the 2nd; 5 = the 3rd century to the mid-4th; 6 = the mid-4th
    #   to the end of the 5th; 7 = the 6th to the end of the 7th. 1
    #   "peruetusta" ("very ancient" — the Carmen Arvale and the Carmen
    #   Saliare) states no bound a year can be read from; 8 "aetatis
    #   uariae" ("of various ages" — the Anthologia Latina, the Carmina
    #   Epigraphica, the incerti versus) spans the whole corpus: both stay
    #   undated, the label riding raw. A code whose label is not the one
    #   in this table dates nothing (upstream re-coding never mis-dates).
    #   The envelope is upstream's CLASS for the author, class
    #   "composition": an author whose own life strays past it (a consul of
    #   44 CE in class 3) keeps the class's envelope, never a per-author
    #   correction. The author's own life dates ("239 -169 a.", "fere 310 -
    #   394", "saec. V in.?", "† 601", "aetate Hadriani" — 170 free-form
    #   shapes) ride raw as "author_dates", not converted (declared coarse).
    # - Kind: every header says <term type="form">poetry</term> — the
    #   whole-source declaration in config/kind_map.yml. The verse drama
    #   (Plautus, Terence, Seneca, the tragic fragments) carries the same
    #   label upstream; no per-file genre field exists, so none is guessed.
    #   The header's metre term ("Hexameters", "Elegiac couplet",
    #   "various" …) rides as "metre"; per verse the met code (the file's
    #   own metDecl: H, E, G, T …, the verse's or its div's) rides as
    #   "met" with its English label as "metre".
    # - Places: none — the files name no place of composition (the
    #   pubPlace "Venezia" is the publisher's).
    # - Author: name, full Latin name (persName), the MQDQ author id and
    #   abbreviation; the work's title, short title and abbreviation; the
    #   printed edition transcribed ("O. Ribbeck, TRF, 1897"); upstream's
    #   word count; the source term (literary, or epigraphic for the two
    #   Carmina Epigraphica files).
    #
    # Overlap: Perseus-Latin and LASLA hold some of the same classical
    # works in other editions; MQDQ's text is its own edition-by-edition
    # transcription and its late-antique and fragmentary poets are mostly
    # held nowhere else, so the whole collection is taken.
    #
    # == Reconciliation (whole-tree dry parse of the pinned zip, 2026-11-30)
    #
    # Upstream: 276 authors, 642 text + 244 apparatus files = 886
    # (the deposit: "2,300,000 tokens"; the headers' word counts sum to
    # 2,286,612). The tree: 642 documents / 346,887 passages (343,739
    # verses + 3,148 extra-text lines; the 10 elements without text — 7
    # <l>, 3 <p> — mint nothing), 0 errors; 244 skipped by rule (the
    # apparatus files), 0 unrecognized. 636 documents dated by the era
    # code, 6 undated (classes 1 and 8); 29 carry xml_errors; 101
    # passages wholly Greek.
    #
    # == Licence
    #
    # The CLARIN-IT deposit (hdl:20.500.11752/OPEN-555), dc.rights
    # verbatim: "Creative Commons - Attribution-ShareAlike 4.0
    # International (CC BY-SA 4.0)", dc.rights.uri
    # http://creativecommons.org/licenses/by-sa/4.0/; every one of the 886
    # files: <licence target="http://creativecommons.org/licenses/by-sa/4.0">
    # "Distributed under a Creative Commons Attribution-ShareAlike 4.0
    # Unported License" (with "Copyright 2020 - MQDQ Project"). The
    # project site mqdq.it reserves its rights and bars commercial use in
    # its footer; that governs the site, not this deposit — the deposit's
    # licence and the files' own headers are taken as governing →
    # attribution (the house class for BY-SA).
    #
    # == fetch / pin
    #
    # ONE ZipFetch of the deposit's bitstream (17,784,940 bytes; the
    # repository's own md5 1c30b8203f6838120031b8f064991140, matched at
    # pin time), sha256-verified BEFORE the tree mutates. The zip has no
    # single top directory: its root (the author directories) is the
    # workdir. A new deposit would be a new bitstream → a re-pin, an owner
    # decision → sync_policy manual.
    class Mqdq < Nabu::Adapter
      SLUG = "mqdq"
      HANDLE_URL = "http://hdl.handle.net/20.500.11752/OPEN-555"
      ZIP_URL = "https://dspace-clarin-it.ilc.cnr.it/server/api/core/bitstreams/" \
                "8c22928e-ad3d-429f-873a-780a72a90181/content"
      ZIP_SHA256 = "bf5cd317e3d465257cb09ced24388c7cb2024163dba3fa2e7490cb8d333d6876"
      ZIP_MD5 = "1c30b8203f6838120031b8f064991140"

      URN_PREFIX = "urn:nabu:mqdq:"
      LANGUAGE = "lat"
      GREEK = "grc"

      TEXT_FILE = %r{\A([A-Z][A-Z0-9_]*)/\1-([a-z0-9_]+)\.xml\z}
      APPARATUS_FILE = %r{\A([A-Z][A-Z0-9_]*)/\1-([a-z0-9_]+)-app\.xml\z}
      # This directory's own files in a fixture tree — never upstream data
      # (the zip's root holds directories only).
      FIXTURE_FILES = %w[README.md manifest.yml].freeze

      # Upstream's era code → [its label, verbatim; the signed-year
      # envelope or nil] (class note: each bound reads the label).
      ERAS = {
        "1" => ["peruetusta", nil],
        "2" => ["aetas liberae rei publicae", [-509, -27]],
        "3" => ["aetas Augusti et Tiberii", [-44, 37]],
        "4" => ["saec. I me. - II", [50, 200]],
        "5" => ["saec. III - IV me.", [201, 350]],
        "6" => ["saec. IV me. - V", [350, 500]],
        "7" => ["saec. VI - VII ex.", [501, 700]],
        "8" => ["aetatis uariae", nil]
      }.freeze

      GREEK_LETTER = /[Ͱ-Ͽἀ-῿]/
      LATIN_LETTER = /[A-Za-z]/
      # A div met value that names no one metre.
      MIXED_METRE = %w[various].freeze

      LICENSE = "CC BY-SA 4.0 — the CLARIN-IT deposit #{HANDLE_URL}, dc.rights verbatim: \"Creative " \
                "Commons - Attribution-ShareAlike 4.0 International (CC BY-SA 4.0)\"; every file's header: " \
                "<licence target=\"http://creativecommons.org/licenses/by-sa/4.0\"> \"Distributed under a " \
                "Creative Commons Attribution-ShareAlike 4.0 Unported License\". The mqdq.it site footer's " \
                "reserved rights govern the site, not the deposit".freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Musisque Deoque — Latin poetry from the beginnings to the 7th century",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: HANDLE_URL,
        parser_family: "mqdq-tei",
        credit: "Musisque Deoque (MQDQ), Università Ca' Foscari Venezia (P. Mastandrea et al.), " \
                "CLARIN-IT hdl:20.500.11752/OPEN-555, CC BY-SA 4.0"
      )

      def self.manifest = MANIFEST

      # #parse re-reads only the one file its ref names.
      def self.parallel_parse? = true

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(label: "MQDQ.zip", zip_url: ZIP_URL, metadata_url: nil,
                                            state_subdir: "")]
      end

      # +pin+ exists for the WebMock'd fetch tests — real syncs keep the
      # frozen ZIP_SHA256.
      def initialize(pin: ZIP_SHA256)
        super()
        @pin = pin
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        census(workdir).fetch(:accepted).sort.each do |stem, rel|
          block.call(Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{stem}",
                                           path: File.expand_path(File.join(workdir, rel)),
                                           metadata: { "mqdq_id" => stem }))
        end
      end

      def discovery_skips(workdir)
        result = census(workdir)
        notes = result.fetch(:skipped).map { |rel, why| "#{rel}: skipped by rule — #{why}" } +
                result.fetch(:unrecognized).map { |rel| "#{rel}: unrecognized file in the MQDQ tree" }
        DiscoverySkips.new(skipped_by_rule: result.fetch(:skipped).size,
                           unrecognized: result.fetch(:unrecognized).size, notes: notes)
      end

      def parse(document_ref)
        stem = document_ref.metadata.fetch("mqdq_id")
        xml = Nokogiri::XML(SourceRead.utf8_file(document_ref.path, label: SLUG))
        errors = xml.errors.select { |error| error.error? || error.fatal? }
        xml.remove_namespaces!
        header = Header.new(xml)
        passages = Body.new(xml, header.metres).passages
        raise ParseError, "#{document_ref.path}: no verse or extra-text line in the TEI body" if passages.empty?

        document = Nabu::Document.new(urn: document_ref.id, language: LANGUAGE, title: header.title,
                                      canonical_path: document_ref.path,
                                      metadata: document_metadata(header, stem, errors))
        passages.each_with_index do |passage, sequence|
          language = greek_only?(passage[:text]) ? GREEK : LANGUAGE
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{passage[:tail]}", language: language,
                                        text: SourceRead.nfc(passage[:text], language: language, source: SLUG),
                                        annotations: passage[:annotations], sequence: sequence)
        end
        document
      end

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
        raise Nabu::FetchError, "#{SLUG} fetch failed into #{workdir}: #{e.message}"
      end

      # The era code + label → the date envelope (class note), or nil.
      def self.era_date(code, label)
        expected, years = ERAS[code.to_s]
        return nil unless years && expected == label

        { "not_before" => years.first, "not_after" => years.last, "raw" => "#{code} #{label}",
          "class" => "composition" }
      end

      # Whitespace runs collapsed to one space, stripped ("" for nil).
      def self.collapse(text)
        text.to_s.gsub(/\s+/, " ").strip
      end

      private

      # -- the tree census -----------------------------------------------------

      def census(workdir)
        result = { accepted: [], skipped: {}, unrecognized: [] }
        return result unless File.directory?(workdir)

        Dir.glob("**/*", File::FNM_DOTMATCH, base: workdir).sort.each do |rel|
          next if rel == ATTIC_DIRNAME || rel.start_with?("#{ATTIC_DIRNAME}/")
          next if rel == Nabu::ZipFetch::STATE_FILE || FIXTURE_FILES.include?(rel)
          next unless File.file?(File.join(workdir, rel))

          classify(rel, result)
        end
        result
      end

      def classify(rel, result)
        if (match = TEXT_FILE.match(rel))
          result[:accepted] << ["#{match[1]}-#{match[2]}", rel]
        elsif APPARATUS_FILE.match?(rel)
          result[:skipped][rel] = "the critical apparatus of its text file (word-id-anchored readings, " \
                                  "witness sigla, loci similes) — a separate layer, not text"
        else
          result[:unrecognized] << rel
        end
      end

      # -- the document --------------------------------------------------------

      def document_metadata(header, stem, errors)
        metadata = header.metadata.merge("mqdq_id" => stem, "upstream_url" => HANDLE_URL)
        date = self.class.era_date(header.era_code, header.era_label)
        metadata["date"] = date if date
        metadata["xml_errors"] = "#{errors.size} libxml error(s); first: #{errors.first.message.strip}" if
          errors.any?
        metadata.reject { |_, value| value.nil? || value == "" || value == [] }
      end

      def greek_only?(text)
        GREEK_LETTER.match?(text) && !LATIN_LETTER.match?(text)
      end

      def verify_pin!(fetch)
        return if fetch.not_modified? || fetch.sha == @pin

        raise Nabu::FetchError,
              "#{SLUG}: the deposit's MQDQ.zip misses its sha256 pin (expected #{@pin}, got #{fetch.sha}) — " \
              "the bitstream changed or the body is corrupt; re-verify #{ZIP_URL} (repository md5 " \
              "#{ZIP_MD5}) and re-pin ZIP_SHA256 deliberately"
      end

      def fetch_notes(fetch)
        base = fetch.not_modified? ? "not modified (304)" : "MQDQ.zip sha256 pin verified"
        [base, attic_notes(fetch.atticked)].compact.join("; ")
      end

      # The teiHeader fields the document carries.
      class Header
        def initialize(xml)
          @xml = xml
        end

        def era_code = value("//titleStmt/author/date[@ana]/@ana")
        def era_label = value("//titleStmt/author/date[@ana]")
        def work = value("//titleStmt/title/title[not(@type)]")

        def author = value("//titleStmt/author/name")

        def title
          [author, work].reject(&:empty?).join(", ").then { |title| title.empty? ? nil : title }
        end

        def metadata
          {
            "author" => author, "author_full" => value("//titleStmt/author/persName"),
            "author_id" => value("//titleStmt/author/@id"), "author_abbr" => value("//titleStmt/author/abbr"),
            "author_dates" => value("//titleStmt/author/date[not(@ana)]"),
            "era" => [era_code, era_label].reject(&:empty?).join(" "),
            "work" => work, "work_short" => value("//titleStmt/title/title[@type='short']"),
            "work_abbr" => value("//titleStmt/title/abbr"), "edition" => value("//titleStmt/title/bibl"),
            "words" => words, "metre" => value("//keywords/term[@type='meter']"),
            "form" => value("//keywords/term[@type='form']"),
            "source_type" => value("//keywords/term[@type='source']")
          }
        end

        # metDecl symbol → its English label ("Esametri / Hexameters" →
        # Hexameters; a label without the slash rides whole).
        def metres
          @xml.xpath("//metDecl/metSym").to_h do |sym|
            label = Mqdq.collapse(sym.text)
            [sym["value"].to_s, label.split(" / ", 2).last]
          end
        end

        private

        def words
          quantity = value("//extent/measure[@unit='words']/@quantity")
          quantity.match?(/\A\d+\z/) ? Integer(quantity, 10) : nil
        end

        def value(path)
          Mqdq.collapse(@xml.at_xpath(path)&.text)
        end
      end

      # The body's verses and extra-text lines with their citation tails.
      class Body
        LINE_ELEMENTS = %w[l p].freeze

        def initialize(xml, metres)
          @xml = xml
          @metres = metres
          @seen = Hash.new(0)
        end

        def passages
          @xml.xpath("//body//l | //body//p").filter_map { |node| passage(node) }
        end

        private

        def passage(node)
          text = Mqdq.collapse(node.text)
          return nil if text.empty?

          { tail: unique(tail(node)), text: text, annotations: annotations(node) }
        end

        def tail(node)
          (node.ancestors.select { |a| a.name.match?(/\Adiv\d\z/) }.reverse.filter_map { |div| div_segment(div) } +
            [line_segment(node)]).join(".")
        end

        def unique(tail)
          @seen[tail] += 1
          @seen[tail] == 1 ? tail : "#{tail}~#{@seen[tail]}"
        end

        def div_segment(div)
          label = Mqdq.collapse(div.at_xpath("head/abbr")&.text)
          label = Mqdq.collapse(div.at_xpath("head/title")&.text) if label.empty?
          return clean(label) unless clean(label).empty?

          siblings = div.parent.element_children.select { |sibling| sibling.name == div.name }
          siblings.size == 1 ? nil : "s#{siblings.index(div) + 1}"
        end

        def line_segment(node)
          number = clean(node["n"].to_s.tr("|", "+"))
          return number unless number.empty?

          lines = node.parent.element_children.select { |child| LINE_ELEMENTS.include?(child.name) }
          "@#{lines.index(node) + 1}"
        end

        # A label or number as a tail segment (class note).
        def clean(label)
          Mqdq.collapse(label).gsub(/\.(?=\s|\z)/, "").strip.gsub(/\s+/, "_").tr(":", "_")
        end

        def annotations(node)
          annotations = {}
          number = Mqdq.collapse(node["n"])
          annotations["n"] = number unless number.empty?
          annotations["extra_text"] = true if node.name == "p"
          met = metre_code(node)
          if met
            annotations["met"] = met
            annotations["metre"] = @metres[met] if @metres[met]
          end
          part = Mqdq.collapse(node["part"])
          annotations["part"] = part unless part.empty?
          annotations
        end

        # The verse's own met, else its nearest div's (never "various").
        def metre_code(node)
          return nil if node.name == "p"

          [node, *node.ancestors].each do |element|
            next unless element.element?

            met = Mqdq.collapse(element["met"])
            next if met.empty?

            return MIXED_METRE.include?(met) ? nil : met
          end
          nil
        end
      end
    end
  end
end
