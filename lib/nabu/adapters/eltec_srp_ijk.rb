# frozen_string_literal: true

require_relative "eltec_tei_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # eltec-srp-ijk — srpELTeC-ijk, the ijekavian companion of the Serbian
    # ELTeC collection: Serbian prose of the ijekavian pronunciation
    # (Bosnia, Herzegovina, Dalmatia, Vojvodina and Montenegro writers),
    # first editions 1867–1913, digitized and encoded in the ELTeC-plus
    # level-1 TEI by the Centre for Digital Humanities of the Faculty of
    # Philosophy, University of East Sarajevo (Pale; project lead Jelena
    # Marković, principal researcher Srđan Šućur; funded by the Republika
    # Srpska Ministry for Scientific-Technological Development and Higher
    # Education), supported by JeRTeH; encoding by Cvetana Krstev
    # (github.com/jerteh/srpELTeC-ijk; jerteh.github.io/srpELTeC-ijk).
    #
    # == Why a sibling of eltec-srp, not a widening
    #
    # Another repository and publisher (the East Sarajevo centre, not the
    # COST Action), another id scheme (SRP1867a — year + letter, not
    # ELTeC's SRP18520), "ELTeC-plus" texts that are not ELTeC novels (the
    # header's own comment: "ovo više nije ELTeC izdanje" — short stories,
    # travel sketches and novellas beside novels), and no licence statement
    # where eltec-srp has a CC BY grant. The format is the same eltec-1
    # level-1 TEI, so the eltec-tei parser family is composed unchanged.
    #
    # == Census (2027-01-01, commit 4bc4568b8c4d, 2025-12-22)
    #
    # Delivery grains upstream serves, and which the adapter takes:
    # - level1/SRP<year><letter>_<Author>_<Title>.xml — 46 TEI texts
    #   (the project page says 47 with the readme beside them): TAKEN when
    #   the author's death year is established at or before
    #   AUTHOR_DEATH_CUTOFF (42), one document each.
    # - html-ext/SRP18801.html, SRP19191.html, SRP1920a.html — three
    #   CETEIcean viewer pages that pull their TEI from ANOTHER repository
    #   (COST-ELTeC/ELTeC-srp-ext): no text here. REJECTED by rule
    #   (discovery_skips); SRP1920a is Ivo Andrić's "Алија Ђерзелез" (1920;
    #   Andrić died 1975 — in copyright in any case).
    # - html/ (46 viewer pages of the level1 files), index.html,
    #   level1.html (the project pages), css/, imgs/: outside the cone.
    # Reconciliation: 46 level-1 texts = 42 taken + 4 skipped by rule.
    #
    # == Identity
    #
    # Document = one text: urn:nabu:eltec-srp-ijk:<file id downcased>
    # (SRP1867a_KonstantinH_IzBosneOBosni.xml → srp1867a). The FILE NAME's
    # id, not the root xml:id: SRP1900c_MilkaG_Ciganka.xml carries the root
    # xml:id SRP1898c (a copy of the 1898 story's header; its body div says
    # SRP1900c), which would collide — the root id rides as "xml_id" when
    # it differs. Passages = the eltec-tei family's blocks, citation <div
    # ordinals>.<block>.
    #
    # == The admission rule — authors and death years
    #
    # No licence statement anywhere upstream (no LICENSE, no README terms,
    # empty publicationStmt licence in every header); the texts are in the
    # public domain by the author's death (life + 70: an author who died in
    # 1956 or before is free on 1 January 2027), and that is the only
    # ground for admission — a text is admitted only when its author's
    # death year is ESTABLISHED at or before AUTHOR_DEATH_CUTOFF. Death
    # years from the headers' own "(birth-death)" and the project's
    # level1.html table, checked against Serbian Wikipedia and the
    # literature named (2027-01-01):
    #   Хаџиристић, Константин 1845–1870 (1 text) · Бесаровић, Ристо 1853–1908
    #   (1) · Пјешчић, Сава 1860–1924 (1) · Грђић Бјелокосић, Лука 1857–1918
    #   (1) · Поповић, Марко С. 1869–1936 (4) · Гргурова, Милка 1840–1924 (6)
    #   · Ћоровић, Светозар 1875–1919 (5) · Чокорило, Ђорђе 1874–1923 (1) ·
    #   Кочић, Петар 1877–1916 (6) · Милановић, Михајло 1874–1929 (3) ·
    #   Трифуновић, Милан М. 1885?–1907 (4; the header's "?" on the birth
    #   year defeats the family's date split, so the death is read here) ·
    #   Тунгуз-Перовић, Радован 1879–1944 (4; d. Podgorica 5 May 1944) ·
    #   Беловић-Бернаџиковска, Јелица 1870–1946 (1) · Кондић, Васо
    #   1868–1909 (3) · Цар, Марко 1859–1953 (1; d. Belgrade 1 November
    #   1953, sr.wikipedia) — 42 texts.
    # Left out, death year not established (header "????-????" or no
    # dates; no reference found): Бесаровић, Јово Х.Н. — "Из Стамбола у
    # Сарајево" (1886, Босанска вила); Поповић, Љубица — "Бјелка" (1899,
    # Босанска вила); Ракић, Олга — "Провала" (1899, Босанска вила);
    # Видаковић, Никола — "Вићо: црта из живота" (1904, Sarajevo). They are
    # discovery skips by rule, named; a death year found later admits them
    # through the header or a code change, never silently.
    #
    # Dry parse of the pin (2027-01-01, 0.9 s): 42 documents / 7,089 passages
    # (blocks), 0 parse errors, 7 skipped by rule (4 undated authors, 3
    # html-ext pages).
    #
    # == Axes
    #
    # As eltec-srp: date = the firstEdition bibl's typed <date>s (an
    # envelope), else the year in the file id; place = the firstEdition
    # pubPlace (coarse; Сарајево, Мостар, Нови Сад, Београд, Беч …); the
    # respStmt chain as "responsibility"; script from the root xml:lang
    # (sr-Cyrl; the one sr-Lat text, Видаковић's, is excluded); text_nature corrected-ocr
    # when the header names an OCR step and a correction step (every text
    # at the census: "OCR и корекција текста", or "Књига, сканирање и OCR" +
    # "Корекција текста").
    class EltecSrpIjk < Nabu::Adapter
      REPO_URL = "https://github.com/jerteh/srpELTeC-ijk.git"
      SPARSE_PATHS = ["level1", "html-ext", "README.md"].freeze
      TEXT_DIR = "level1"
      EXTERNAL_DIR = "html-ext"
      LANGUAGE = "srp"
      URN_PREFIX = "urn:nabu:eltec-srp-ijk:"
      FILE_ID = /\A(SRP\d{4}[a-z]?)_/

      # const: the life+70 boundary as of 1 January 2027 — advance each January, not a corpus claim
      AUTHOR_DEATH_CUTOFF = 1956

      MANIFEST = Nabu::SourceManifest.new(
        id: "eltec-srp-ijk",
        name: "srpELTeC-ijk — Serbian prose of the ijekavian pronunciation, 1867–1913 (ELTeC-plus; Centre for " \
              "Digital Humanities, Faculty of Philosophy, University of East Sarajevo)",
        license: "No licence statement upstream (no LICENSE file, no README terms, no header licence). The " \
                 "texts are public domain: every admitted author died in or before #{AUTHOR_DEATH_CUTOFF} " \
                 "(life + 70); texts whose author's death year is not established are excluded by rule. " \
                 "Credit: srpELTeC-ijk, Centre for Digital Humanities, Faculty of Philosophy, University of " \
                 "East Sarajevo, with JeRTeH; encoding Cvetana Krstev",
        license_class: "open",
        upstream_url: "https://github.com/jerteh/srpELTeC-ijk",
        parser_family: "eltec-tei"
      )

      def self.manifest = MANIFEST

      # One shallow sparse clone; no paced requests.
      def self.fetch_declaration = { requests: 1, delay: 0.0 }

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force, sparse: SPARSE_PATHS)
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        candidates(workdir).each do |path, header|
          next unless admitted?(header)

          yield Nabu::DocumentRef.new(source_id: MANIFEST.id, id: urn_for(path), path: File.expand_path(path),
                                      metadata: {})
        end
      end

      def discovery_skips(workdir)
        excluded = candidates(workdir).reject { |_path, header| admitted?(header) }
        external = Dir.glob(File.join(workdir, EXTERNAL_DIR, "*.html"))
        notes = excluded.map do |path, header|
          "#{File.basename(path)}: #{author_name(header)} — death year not established (life + 70; cutoff " \
            "#{AUTHOR_DEATH_CUTOFF})"
        end
        notes += external.map do |path|
          "#{EXTERNAL_DIR}/#{File.basename(path)}: a viewer page for a text in another repository " \
            "(#{external_target(path)}) — no text here"
        end
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: excluded.size + external.size, notes: notes)
      end

      def parse(document_ref)
        parsed = parser.parse(document_ref.path)
        header = parsed.header
        unless urn_for(document_ref.path) == document_ref.id
          raise Nabu::ParseError, "#{document_ref.path}: file id does not match #{document_ref.id}"
        end

        document = Nabu::Document.new(urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
                                      title: title_of(header), metadata: metadata_for(document_ref.path, header))
        parsed.blocks.each_with_index do |block, index|
          annotations = { "kind" => block.kind }
          annotations["page"] = block.page if block.page
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{block.citation}", language: LANGUAGE,
                                        text: block.text, sequence: index + 1, annotations: annotations)
        end
        raise Nabu::ParseError, "#{document_ref.id}: no text blocks" if document.empty?

        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "#{document_ref.path}: #{e.message}"
      end

      private

      # Split out so a fetch test can point a singleton at a local repo.
      def repo_url = REPO_URL

      def parser = @parser ||= EltecTeiParser.new

      def candidates(workdir)
        Dir.glob(File.join(workdir, TEXT_DIR, "*.xml")).map { |path| [path, parser.header(path)] }
      end

      def admitted?(header)
        death = author_death(header)
        !death.nil? && death <= AUTHOR_DEATH_CUTOFF
      end

      # The family's split, else the header's "(1885?-1907)" form (a
      # qualified birth year the family's split does not read).
      def author_death(header)
        header.author_death || header.author.to_s[/\([0-9?]{4,5}\s*[-–]\s*(\d{4})\)\s*\z/, 1]&.to_i
      end

      # The family strips " : ELTeC издање"; this collection writes " : ELTeC-plus издање".
      def title_of(header) = header.title.to_s.sub(/\s*:\s*ELTeC-plus издање\s*\z/, "")

      def author_name(header)
        header.author.to_s.sub(/\s*\([^()]*\)\s*\z/, "")
      end

      def external_target(path)
        SourceRead.utf8_file(path, label: "srpELTeC-ijk viewer page")[/getHTML5\("([^"]+)"/, 1] || "no target named"
      end

      def file_id(path) = File.basename(path)[FILE_ID, 1] || File.basename(path, ".xml")

      def urn_for(path) = "#{URN_PREFIX}#{file_id(path).downcase}"

      def metadata_for(path, header)
        {
          "eltec_id" => file_id(path),
          "xml_id" => (header.xml_id == file_id(path) ? nil : header.xml_id),
          "title_en" => header.title_en,
          "author" => author_name(header),
          "author_birth" => header.author_birth,
          "author_death" => author_death(header),
          "author_refs" => presence(header.author_refs),
          "title_refs" => presence(header.title_refs),
          "words" => header.words,
          "script" => header.lang_tag.to_s.match?(/-Lat/) ? "Latn" : "Cyrl",
          "date" => date_for(path, header),
          "place" => header.first_edition&.place,
          "first_edition" => presence(header.first_edition&.to_h),
          "print_source" => presence(header.print_source&.to_h),
          "digital_source" => presence(header.digital_source&.to_h),
          "responsibility" => presence(header.responsibility),
          "eltec" => presence(header.text_desc),
          "text_nature" => text_nature(header)
        }.compact
      end

      # An OCR step and a correction step named in the respStmt chain.
      def text_nature(header)
        steps = header.responsibility.map { |entry| entry["resp"].to_s }
        "corrected-ocr" if steps.any? { |resp| resp.include?("OCR") } && steps.any? { |resp| resp.match?(/орекција/) }
      end

      def date_for(path, header)
        years = header.first_edition&.years.to_a
        unless years.empty?
          return { "not_before" => years.min, "not_after" => years.max, "raw" => header.first_edition.raw_date }
        end

        year = file_id(path)[/\ASRP(\d{4})/, 1]&.to_i or return nil
        { "not_before" => year, "not_after" => year, "raw" => "#{year} (the year in the file id)" }
      end

      def presence(value)
        value.nil? || (value.respond_to?(:empty?) && value.empty?) ? nil : value
      end
    end
  end
end
