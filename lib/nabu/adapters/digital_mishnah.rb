# frozen_string_literal: true

require_relative "source_read"
require_relative "digital_mishnah_tei_parser"

module Nabu
  module Adapters
    # digital-mishnah: the Digital Mishnah Project's TEI transcriptions of
    # the Mishnah's witnesses (Hayim Lapin and the Joseph and Rebecca
    # Meyerhoff Center for Jewish Studies, University of Maryland; MITH) —
    # github.com/umd-mith/mishnah-data, a finished data repository (last
    # push 2022-04-06). The manuscripts (Kaufmann A50, Parma 3173, Cambridge
    # Add. 470.1, Paris 328-329, Maimonides' autograph), the Cairo Genizah
    # fragments, the printed editions (Naples 1492, the Vilna Yakhin
    # u-Boaz), and the Mishnah text extracted from Talmud manuscripts and
    # prints (Leiden Or. 4720, Vatican Ebr. 133, Hamburg 165 …) — each
    # transcribed diplomatically with the scribes' corrections tagged.
    #
    # == The document and the passage
    #
    # One document per WITNESS PER TRACTATE —
    # urn:nabu:digital-mishnah:<siglum>:<tractate> — and one passage per
    # mishnah, cited <chapter>.<mishnah> (urn …:S07326:berakhot:1.1). The
    # siglum (the file stem, the project's own stable witness id) keeps the
    # witness identity; the tractate grain is what lets a witness line up
    # with the held Mishnah: Sefaria's Mishnah is one document per tractate
    # per version (urn:nabu:sefaria:mishnah-berakhot:he:<version>:1.1), and
    # the work registry joins documents, not passages — so every witness
    # of Berakhot and every Sefaria version of Berakhot file under one work
    # ("mishnah:mishnah-berakhot", the "mishnah_work" metadata key), and
    # `nabu align` / `search --by-work` see them together at the same
    # citation. The project's full reference (order.tractate.chapter.
    # mishnah, "1.1.1.1") rides the document's "dm_ref" (order.tractate)
    # and the citation; the order is the "seder" facet (the dicta-bavli /
    # sefaria values).
    #
    # == Upstream's delivery grains (the whole tree, censused 2026-12-20 at
    # commit 39389be)
    #
    # - mishnah/<siglum>.xml — 54 top-level files: 51 witness files and 3
    #   project files (index.xml, index-m.xml: the reference skeleton; ref.xml:
    #   the reference text with the witness list). THE ACCEPTED GRAIN.
    # - mishnah/<siglum>/ — per-tractate splits of three witness files
    #   (P00001, P00002, S07319: 16 files), the same text again.
    # - mishnah/w-sep/ (109 word-separated derivatives of the witness files),
    #   mishnah/collations/ (20 collation outputs), mishnah/ref/ and
    #   mishnah/ref-t/ (the reference text per tractate, Mishnah and
    #   Tosefta).
    # - tosefta/ — the Tosefta (127 files: one witness, the Vienna
    #   manuscript, with its splits and the reference text): another work,
    #   taken by the sibling source digital-mishnah-tosefta, which reads
    #   this same clone (DigitalMishnahTosefta).
    # - standoff/, txt/ (plain-text exports), tei-facs/ (facsimile zones),
    #   ography/ (person and place authority lists), and the root furniture
    #   (README, the eXist build files).
    # Every non-accepted file is skipped by rule and counted
    # (discovery_skips, one note per group with its file count).
    #
    # == The licence gate (per file — the stricter reading governs)
    #
    # The repository carries no LICENSE; each file states its own licence in
    # teiHeader/publicationStmt/availability, and the wording and the link
    # disagree in a dozen files (Parma S00483: text "Attribution International
    # 4.0", link by-nc/3.0; the Genizah fragments: text "Attribution-
    # NonCommercial 3.0", link by/4.0; Vilna P179204: text "Attribution", link
    # by-sa/4.0). Both are read; the STRICTER class governs (nc over
    # attribution); share-alike is recorded in the licence line. Census of
    # the 51 witness files: 17 attribution, 24 nc, 10 with no licence
    # statement at all (S00912, S04624 and S04944 with an empty <licence/>,
    # S07204 Munich, S07393–S07397 Vatican, S08665). Those ten are taken
    # too — transcriptions of medieval manuscripts are acquired and
    # credited; a missing statement is not a refusal — but carried honestly
    # as research_private (held for private research: never served through
    # the assistant interface, never redistributed), with the metadata note
    # "no licence statement in the file"; their fixture specimens live in
    # the restricted tree (local/fixtures/digital-mishnah/). No file carries
    # an image-holder restriction (the "transcription from online images at
    # …" notes are provenance). The source's class is nc; the attribution
    # and research_private files carry their class as license_override.
    #
    # == Reconciliation (upstream's own count: 54 top-level files)
    #
    # 51 witness files taken (41 licensed + 10 research_private) + 3 project
    # files skipped = 54. Upstream's witness list (ref.xml listWit) names 47
    # witnesses, one without a file (ParmB), one pointing at another file
    # (S06241 → S04561.xml), and omits Vilna.xml, S04561, S00912 and S08665 —
    # the files, not the list, are the census. One tractate group inside a
    # taken file is skipped by rule: Kaufmann's "3.8" (one ab, a text the
    # codex carries after Qiddushin under the head עריות — no tractate of the
    # reference numbering).
    #
    # == Dates and places (the aggressive-mining law)
    #
    # The artifact's own date, typed: the first scribe's handNote date in
    # msDesc (notBefore/notAfter, else a century phrase "11th Century" →
    # 1001–1100), else an msDesc date with bounds outside the hands, else
    # the print's imprint year (biblStruct), else WITNESS_DATES — the
    # declared rows for the Synopsis-derived and print files whose header is
    # silent, each transcribing the file's own note or the project's
    # witness list verbatim. A later hand's date (P00001's 1535–1536
    # marginalia) never dates the witness. Place: the first hand's region
    # (Italy, Spain, North Africa), else the imprint's town; the holding
    # library (settlement/repository/shelfmark) rides metadata only — a
    # present location, never "place".
    class DigitalMishnah < Nabu::Adapter
      REPO_URL = "https://github.com/umd-mith/mishnah-data"
      URN_PREFIX = "urn:nabu:digital-mishnah:"
      LANGUAGE = DigitalMishnahTeiParser::LANGUAGE
      WITNESS_DIR = "mishnah"

      CREDIT = "Digital Mishnah Project — Hayim Lapin and the Joseph and Rebecca Meyerhoff Center for " \
               "Jewish Studies, University of Maryland (MITH); licensed per file under Creative Commons"

      MANIFEST = Nabu::SourceManifest.new(
        id: "digital-mishnah",
        name: "Digital Mishnah — TEI transcriptions of the Mishnah's manuscripts, Genizah fragments " \
              "and early prints",
        license: "Per file (teiHeader availability; the repository has no LICENSE): \"This work is " \
                 "copyright Hayim Lapin and the Joseph and Rebecca Meyerhoff Center for Jewish Studies " \
                 "and licensed under a Creative Commons …\" — CC BY 4.0 / BY 3.0 / BY-SA 4.0 " \
                 "(attribution) or CC BY-NC 3.0 / BY-NC-SA 4.0 (nc); where a file's wording and link " \
                 "disagree the stricter governs; files without a licence statement are held " \
                 "research_private (private research only, never served or redistributed)",
        license_class: "nc",
        upstream_url: REPO_URL,
        parser_family: "digital-mishnah-tei",
        credit: CREDIT
      )

      # The project's six orders and 63 tractates in its reference numbering
      # (ref.xml), each with the house slug and the Sefaria work segment the
      # held Mishnah is cited under (urn:nabu:sefaria:<work>:…). The seder
      # facet values are the dicta-bavli ones.
      ORDERS = [
        ["Zeraim", "seder-zeraim", [
          %w[Berakhot berakhot mishnah-berakhot], %w[Peah peah mishnah-peah], %w[Demai demai mishnah-demai],
          %w[Kilayim kilayim mishnah-kilayim], %w[Sheviit sheviit mishnah-sheviit],
          %w[Terumot terumot mishnah-terumot], %w[Maaserot maaserot mishnah-maasrot],
          ["Maaser Sheni", "maaser-sheni", "mishnah-maaser-sheni"], %w[Hallah hallah mishnah-challah],
          %w[Orlah orlah mishnah-orlah], %w[Bikkurim bikkurim mishnah-bikkurim]
        ]],
        ["Moed", "seder-moed", [
          %w[Shabbat shabbat mishnah-shabbat], %w[Eruvin eruvin mishnah-eruvin],
          %w[Pesahim pesahim mishnah-pesachim], %w[Sheqalim sheqalim mishnah-shekalim],
          %w[Yoma yoma mishnah-yoma], %w[Sukkah sukkah mishnah-sukkah], %w[Besah besah mishnah-beitzah],
          ["Rosh Hashanah", "rosh-hashanah", "mishnah-rosh-hashanah"], %w[Taanit taanit mishnah-ta-anit],
          %w[Megillah megillah mishnah-megillah], ["Moed Qatan", "moed-qatan", "mishnah-moed-katan"],
          %w[Hagigah hagigah mishnah-chagigah]
        ]],
        ["Nashim", "seder-nashim", [
          %w[Yevamot yevamot mishnah-yevamot], %w[Ketubot ketubot mishnah-ketubot],
          %w[Nedarim nedarim mishnah-nedarim], %w[Nazir nazir mishnah-nazir], %w[Sotah sotah mishnah-sotah],
          %w[Gittin gittin mishnah-gittin], %w[Qiddushin qiddushin mishnah-kiddushin]
        ]],
        ["Neziqin", "seder-nezikin", [
          ["Bava Qamma", "bava-qamma", "mishnah-bava-kamma"], ["Bava Metsia", "bava-metsia", "mishnah-bava-metzia"],
          ["Bava Batra", "bava-batra", "mishnah-bava-batra"], %w[Sanhedrin sanhedrin mishnah-sanhedrin],
          %w[Makkot makkot mishnah-makkot], %w[Shevuot shevuot mishnah-shevuot], %w[Eduyot eduyot mishnah-eduyot],
          ["Avodah Zarah", "avodah-zarah", "mishnah-avodah-zarah"], %w[Avot avot pirkei-avot],
          %w[Horayot horayot mishnah-horayot]
        ]],
        ["Qodashim", "seder-kodashim", [
          %w[Zevahim zevahim mishnah-zevachim], %w[Menahot menahot mishnah-menachot], %w[Hullin hullin mishnah-chullin],
          %w[Bekhorot bekhorot mishnah-bekhorot], %w[Arakhin arakhin mishnah-arakhin],
          %w[Temurah temurah mishnah-temurah], %w[Keritot keritot mishnah-keritot], %w[Meilah meilah mishnah-meilah],
          %w[Tamid tamid mishnah-tamid], %w[Middot middot mishnah-middot], %w[Qinnim qinnim mishnah-kinnim]
        ]],
        ["Toharot", "seder-tahorot", [
          %w[Kelim kelim mishnah-kelim], %w[Ohalot ohalot mishnah-oholot], %w[Negaim negaim mishnah-negaim],
          %w[Parah parah mishnah-parah], %w[Toharot toharot mishnah-tahorot], %w[Miqvaot miqvaot mishnah-mikvaot],
          %w[Niddah niddah mishnah-niddah], %w[Makhshirin makhshirin mishnah-makhshirin], %w[Zavim zavim mishnah-zavim],
          ["Tevul Yom", "tevul-yom", "mishnah-tevul-yom"], %w[Yadayim yadayim mishnah-yadayim],
          %w[Uqtsin uqtsin mishnah-oktzin]
        ]]
      ].freeze

      Tractate = Data.define(:order, :number, :order_name, :seder, :title, :slug, :work)

      # [order, tractate] => Tractate.
      TRACTATES = ORDERS.each_with_index.flat_map do |(order_name, seder, tractates), order_index|
        tractates.each_with_index.map do |(title, slug, work), index|
          tractate = Tractate.new(order: order_index + 1, number: index + 1, order_name: order_name, seder: seder,
                                  title: title, slug: slug, work: work)
          [[tractate.order, tractate.number], tractate]
        end
      end.to_h.freeze

      # The project files beside the witnesses in mishnah/ (not witnesses).
      PROJECT_FILES = {
        "index.xml" => "the reference skeleton (orders/tractates/chapters/mishnayot, no text)",
        "index-m.xml" => "the reference skeleton as empty <ab> slots (no text)",
        "ref.xml" => "the project's reference text and witness list, not a witness"
      }.freeze

      # Rejected directories (path prefix => why), checked in order; a
      # mishnah/<other>/ directory is a witness file's per-tractate split.
      REJECTED_DIRS = [
        ["mishnah/w-sep/", "word-separated derivatives of the witness files"],
        ["mishnah/collations/", "collation outputs (derived from the witnesses)"],
        ["mishnah/ref/", "the reference text split per tractate"],
        ["mishnah/ref-t/", "the Tosefta reference text split per tractate"],
        ["tosefta/", "the Tosefta — another work, the sibling source digital-mishnah-tosefta"],
        ["standoff/", "standoff alignment and annotation files"],
        ["txt/", "plain-text exports"],
        ["tei-facs/", "facsimile zone layout"],
        ["ography/", "person and place authority lists"]
      ].freeze

      # Declared dates/places for files whose header carries no typed date
      # (class note): each row transcribes the file's own notesStmt or the
      # project's witness list (ref.xml listWit) verbatim in "raw".
      # P000308265 stays undated on purpose: its title says the Venice
      # print of the Yerushalmi, its note the Leiden manuscript, the witness
      # list "1532" — the file contradicts itself.
      WITNESS_DATES = {
        "P00001" => [1492, 1492, "Naples First Edition, Published by Joshua Soncino, 1492 (notesStmt)", "Naples"],
        "P1143297-eSc" => [1492, 1492, "the Naples 1492 edition of Mishnah (notesStmt)", "Naples"],
        "P000119941" => [1521, 1527, "the print En Yaaqov Saloniki (1521/1527) (notesStmt)", "Saloniki"],
        "P000176194" => [1501, 1506, "the print Yalqut Shimoni Saloniki 1501/1506 (notesStmt)", "Saloniki"],
        "P000308214" => [1662, 1662, "the print Sede Yehoshua Constantinople 1662 (notesStmt)", "Constantinople"],
        "P000308260" => [1710, 1710, "the print edition Yerushalmi Amsterdam 1710 (notesStmt)", "Amsterdam"],
        "P000333345" => [1520, 1523, "the print edition Babylonian Talmud Venice 1520-1523 (notesStmt)", "Venice"],
        "S000127856" => [1101, 1200, "Text of Mishnah Sheqalim from Sefer We-Hizhir, Munich, 12th C. (listWit)", nil],
        "S07406" => [1251, 1350, "Ms. Vatican Ebr. 133 … late 13th-early 14th (listWit)", nil],
        "S01062" => [1558, 1558, "British Library Or. 2822-2844, ca. 1558 (listWit)", nil],
        "S08221" => [1558, 1558, "BNF, Ms. Paris Heb. 1389, ca 1558 (listWit)", nil],
        "S08493" => [1558, 1558, "Ms. Guenzburg 1135, ca. 1558 (listWit)", nil],
        "S07204" => [1342, 1342, "Bayerische Staatsbibliothek Handschrift Cod.Hebr.95 (1342) (listWit)", nil],
        # The automatic transcription of the Paris manuscript S08174 (listWit:
        # "MS Hébreu 328-329, prepared with kraken and eScriptorium") — the
        # manuscript's date and region as S08174's own msDesc states them.
        "S08174-eSc" => [1399, 1401, "1399-1401 (S08174's msDesc: the same manuscript, BnF hébreu 328-329)",
                         "Italy"]
      }.freeze

      # A century phrase in a date's text: "11th Century", "15th C",
      # "11th-13th c.".
      CENTURY = /(\d{1,2})(?:st|nd|rd|th)\s*(?:[-–]\s*(\d{1,2})(?:st|nd|rd|th)\s*)?c/i
      YEARS = /\A\s*(\d{4})(?:\s*[-–]\s*(\d{4}))?\s*\z/
      NO_REGION = /\A(?:NeedsTyping|TBD|)\z/

      # A file's licence: class (attribution | nc | research_private), the
      # statement, the link.
      Licence = Data.define(:klass, :statement, :link)

      # The class and note of a witness file with no licence statement.
      UNLICENSED_CLASS = "research_private"
      UNLICENSED_NOTE = "no licence statement in the file"

      # One discovery walk: refs, rule-skip notes (+ their file count),
      # unrecognized notes.
      Scan = Data.define(:refs, :skipped, :skipped_count, :unrecognized)

      def self.manifest = MANIFEST

      # The licence a witness header states, the stricter of wording and
      # link (class note), or nil when the file states none usable.
      def self.licence(header)
        availability = header&.at_xpath(".//publicationStmt/availability") or return nil
        statement = availability.text.gsub(/[[:space:]]+/, " ").strip
        link = availability.at_xpath(".//ref/@target")&.value.to_s.strip
        classes = [wording_class(statement), link_class(link)].compact
        return nil if classes.empty?

        Licence.new(klass: classes.include?("nc") ? "nc" : "attribution", statement: statement,
                    link: link.empty? ? nil : link)
      end

      def self.wording_class(statement)
        return "nc" if statement.match?(/non-?commercial/i)

        statement.match?(/creative commons attribution/i) ? "attribution" : nil
      end

      # creativecommons.org/licenses/by-nc/3.0 → nc; …/by/4.0, …/by-sa/4.0
      # and the project's malformed "licensesby/4.0" → attribution.
      def self.link_class(link)
        path = link[%r{creativecommons\.org/licenses/?([a-z-]+)/}i, 1] or return nil
        path = path.downcase
        return "nc" if path.include?("nc")

        %w[by by-sa by-nd].include?(path) ? "attribution" : nil
      end

      # The witness metadata a header yields (class note).
      def self.witness_metadata(header, siglum)
        manuscript = header.at_xpath(".//sourceDesc/msDesc")
        identifier = manuscript&.at_xpath("msIdentifier")
        date, place = dating(header, manuscript, siglum)
        {
          "siglum" => siglum,
          "witness_title" => folded(header.at_xpath(".//titleStmt/title")),
          "settlement" => folded(identifier&.at_xpath("settlement")),
          "repository" => folded(identifier&.at_xpath("repository")),
          "shelfmark" => folded(identifier&.at_xpath("idno")),
          "transcription" => siglum.end_with?("-eSc") ? "automatic (kraken via eScriptorium)" : nil,
          "date" => date,
          "place" => place
        }.compact
      end

      def self.dating(header, manuscript, siglum)
        hands = manuscript ? manuscript.xpath(".//handNote").to_a : []
        hands = hands.select { |hand| [nil, "first"].include?(hand["scribe"]) }
        date = hands.lazy.filter_map { |hand| hand.at_xpath(".//date")&.then { date_claim(_1) } }.first
        bare = manuscript ? manuscript.xpath(".//date[@notBefore and @notAfter][not(ancestor::handNote)]") : []
        date ||= bare.lazy.filter_map { date_claim(_1) }.first
        imprint = header.at_xpath(".//sourceDesc//biblStruct//imprint") || header.at_xpath(".//sourceDesc/bibl")
        date ||= imprint&.at_xpath("date")&.then { date_claim(_1) }
        regions = hands.filter_map { |hand| folded(hand.at_xpath(".//region")) }
        region = regions.find { |text| !text.match?(NO_REGION) }
        place = region || folded(imprint&.at_xpath("pubPlace"))
        if date.nil? && (row = WITNESS_DATES[siglum])
          date = { "not_before" => row[0], "not_after" => row[1], "raw" => row[2] }
          place ||= row[3]
        end
        [date, place]
      end

      # A <date> element as a {not_before, not_after, raw} envelope, or nil.
      def self.date_claim(node)
        raw = folded(node)
        bounds = %w[notBefore notAfter].map { |key| node[key].to_s[/\A-?\d{1,4}\z/]&.then { Integer(_1, 10) } }
        year = node["when"].to_s[/\A\d{4}/]
        bounds = [Integer(year, 10)] * 2 if bounds.any?(&:nil?) && year
        bounds = text_bounds(raw) if bounds.any?(&:nil?)
        return nil if bounds.nil? || bounds.any?(&:nil?)

        { "not_before" => bounds[0], "not_after" => bounds[1],
          "raw" => raw || "#{bounds[0]}–#{bounds[1]}" }
      end

      def self.text_bounds(text)
        return nil if text.nil?

        if (years = YEARS.match(text))
          first = Integer(years[1], 10)
          return [first, years[2] ? Integer(years[2], 10) : first]
        end
        century = CENTURY.match(text) or return nil
        first = Integer(century[1], 10)
        last = century[2] ? Integer(century[2], 10) : first
        [((first - 1) * 100) + 1, last * 100]
      end

      def self.folded(node)
        text = node&.text.to_s.gsub(/[[:space:]]+/, " ").strip
        text.empty? ? nil : Normalize.nfc(text)
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        scan(workdir).refs.each(&block)
      end

      def discovery_skips(workdir)
        result = scan(workdir)
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: result.skipped_count,
                                          unrecognized: result.unrecognized.size,
                                          notes: result.skipped + result.unrecognized)
      end

      def parse(document_ref)
        meta = document_ref.metadata
        tractate = TRACTATES.fetch([meta.fetch("order"), meta.fetch("tractate")])
        witness = witness(document_ref.path)
        licence = self.class.licence(witness.header) ||
                  Licence.new(klass: UNLICENSED_CLASS, statement: nil, link: nil)

        units = witness.units.select { |unit| [unit.order, unit.tractate] == [tractate.order, tractate.number] }
        citable, textless = units.partition { |unit| citable?(unit) }
        metadata = document_metadata(tractate, witness.header, meta.fetch("siglum"), licence)
        metadata["textless_units"] = textless.size unless textless.empty?
        document = Nabu::Document.new(
          urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
          title: title(tractate, witness.header), metadata: metadata,
          license_override: licence.klass == MANIFEST.license_class ? nil : licence.klass
        )
        append_passages(document, citable)
        raise ParseError, "#{document_ref.path}: no text for #{tractate.title}" if document.empty?

        document
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force)
      end

      private

      # Seam for tests (the house local-git pattern).
      def repo_url
        REPO_URL
      end

      # The parsed witness file, memoized for the file most recently read —
      # discovery yields a witness's tractates consecutively, so each file
      # is parsed once per sync.
      def witness(path)
        @witness = [path, DigitalMishnahTeiParser.new.parse(path)] unless @witness&.first == path
        @witness.last
      end

      def scan(workdir)
        state = { refs: [], skipped: [], skipped_count: 0, unrecognized: [] }
        if Dir.exist?(workdir)
          scan_witness_dir(workdir, state)
          scan_other_files(workdir, state)
        end
        Scan.new(refs: state[:refs].sort_by(&:id), skipped: state[:skipped], skipped_count: state[:skipped_count],
                 unrecognized: state[:unrecognized])
      end

      def skip(state, note, count: 1)
        state[:skipped] << note
        state[:skipped_count] += count
      end

      def scan_witness_dir(workdir, state)
        dir = File.join(workdir, WITNESS_DIR)
        return unless Dir.exist?(dir)

        Dir.glob("*.xml", base: dir).sort.each do |name|
          next skip(state, "#{WITNESS_DIR}/#{name}: #{PROJECT_FILES[name]}") if PROJECT_FILES.key?(name)

          scan_witness(File.join(dir, name), name, state)
        end
      end

      def scan_witness(path, name, state)
        siglum = name.delete_suffix(".xml")
        text = SourceRead.utf8_file(path, label: "digital-mishnah")
        header = DigitalMishnahTeiParser.header_of(text)
        return state[:unrecognized] << "#{WITNESS_DIR}/#{name}: no teiHeader" unless header

        groups, unreferenced = tractate_groups(text)
        # Munich S07204: three tractate-title abs ("מסכת שביעית") and one
        # truncated id ("S07204.1.3.3.") — no mishnah to cite them under.
        unless unreferenced.zero?
          skip(state, "#{WITNESS_DIR}/#{name}: #{unreferenced} body <ab> without a mishnah reference " \
                      "(tractate-title lines, a truncated id) — not citable", count: unreferenced)
        end
        groups.each do |(order, number), count|
          tractate = TRACTATES[[order, number]]
          if tractate.nil?
            skip(state, "#{WITNESS_DIR}/#{name}: #{order}.#{number} is no tractate of the project's reference " \
                        "numbering (#{count} ab)")
            next
          end
          state[:refs] << Nabu::DocumentRef.new(
            source_id: manifest.id, id: "#{URN_PREFIX}#{siglum}:#{tractate.slug}", path: File.expand_path(path),
            metadata: { "siglum" => siglum, "order" => order, "tractate" => number }
          )
        end
      end

      # { [order, tractate] => ab count } over the body's live (uncommented)
      # abs, and the count of body abs whose id is no reference.
      def tractate_groups(text)
        body = text.sub(%r{\A.*?</teiHeader>}m, "").gsub(/<!--.*?-->/m, "")
        groups = Hash.new(0)
        unreferenced = 0
        body.scan(/<ab\b([^>]*)>/) do |(attributes)|
          reference = DigitalMishnahTeiParser.reference(attributes[/xml:id="([^"]*)"/, 1])
          reference ? groups[reference.first(2)] += 1 : unreferenced += 1
        end
        [groups, unreferenced]
      end

      # Every file outside the accepted grain, grouped and counted by rule.
      def scan_other_files(workdir, state)
        groups = Hash.new { |hash, key| hash[key] = [] }
        Dir.glob("**/*", base: workdir).sort.each do |relative|
          next if relative.split("/").any? { |part| part.start_with?(".") }
          next unless File.file?(File.join(workdir, relative))
          next if relative.match?(%r{\A#{WITNESS_DIR}/[^/]+\.xml\z})

          groups[other_group(relative)] << relative
        end
        groups.each do |(group, reason), files|
          note = "#{group}: #{files.size} file#{'s' unless files.size == 1} — #{reason}"
          reason ? skip(state, note, count: files.size) : state[:unrecognized] << "#{group}: #{files.size} unrecognized"
        end
      end

      def other_group(relative)
        REJECTED_DIRS.each { |prefix, reason| return [prefix, reason] if relative.start_with?(prefix) }
        if (split = relative[%r{\A#{WITNESS_DIR}/([^/]+)/}, 1])
          return ["#{WITNESS_DIR}/#{split}/", "per-tractate splits of the witness file #{split}.xml"]
        end
        return ["(root)", "repository furniture (README, the eXist build files)"] unless relative.include?("/")

        [relative.sub(%r{/[^/]*\z}, "/"), nil]
      end

      def title(tractate, header)
        witness_title = self.class.folded(header.at_xpath(".//titleStmt/title"))
        ["Mishnah #{tractate.title}", witness_title].compact.join(" — ")
      end

      def document_metadata(tractate, header, siglum, licence)
        self.class.witness_metadata(header, siglum).merge(
          "genre" => "Mishnah",
          "tractate" => tractate.title,
          "order_name" => tractate.order_name,
          "dm_ref" => "#{tractate.order}.#{tractate.number}",
          "mishnah_work" => tractate.work,
          "licence" => licence.statement,
          "licence_note" => licence.statement ? nil : UNLICENSED_NOTE,
          "licence_link" => licence.link,
          "facets" => { "seder" => { "value" => tractate.seder, "raw" => tractate.order_name } }
        ).compact
      end

      # A mishnah whose reading is empty or lacunae only (an ab holding
      # nothing but an omission or a gap) is not citable text: skipped,
      # counted in the document's "textless_units".
      def citable?(unit)
        !unit.text.empty? && !CelticLeiden.gap_only?(unit.text)
      end

      def append_passages(document, units)
        seen = {}
        units.each do |unit|
          if seen[unit.citation]
            raise ParseError, "#{document.canonical_path}: mishnah #{unit.citation} occurs twice in #{document.urn}"
          end

          seen[unit.citation] = true
          document << Nabu::Passage.new(urn: "#{document.urn}:#{unit.citation}", language: LANGUAGE,
                                        text: unit.text, sequence: document.size, annotations: unit.annotations)
        end
      end
    end
  end
end
