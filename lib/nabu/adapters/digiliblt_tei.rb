# frozen_string_literal: true

require "nokogiri"
require_relative "cllg_tei_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # digilibLT in CapiTainS TEI — the second, small digilibLT lane
    # (github.com/lascivaroma/digiliblt, the Lasciva Roma conversion of the
    # digiliblt.uniupo.it TEI to CapiTainS/DTS: one edition per text under
    # data/<textgroup>/<work>/<urn>.xml, a __cts__.xml catalog file per
    # textgroup and per work, citation declared as <citeStructure> trees).
    # No lemmas. It exists for exactly the texts the lemmatized `digiliblt`
    # lane (CIRCSE's CoNLL-U archives) does not carry, so the two lanes
    # never double a text: the selection is a DECLARED list keyed on the
    # digilibLT id (ACCEPTED, each with its reason), every other edition is
    # skipped by rule as held in the lemmatized lane.
    #
    # == The parser family
    #
    # The editions cite through refsDecl[@n='default']/citeStructure trees
    # (match "/TEI/text/body/div" @n, "./p" @n, page milestones) and carry no
    # CTS cRefPattern and no div[@type='edition'] wrapper — the shape the
    # cllg-tei family (CllgTeiParser, the Dapytains citeStructure reader)
    # was built for, not the EpiDoc family Perseus uses. Two editions here
    # (the Hermeneumata Bruxellensia and the Fragmentum Parisinum) declare
    # a level as dap:self-closing(milestone…) / dap:self-closing(lb), read
    # as the family's milestone units. The default tree is the citation
    # scheme even where it is coarse: three glossaries (Hermeneumata
    # Amploniana, Vaticana; De ordinatione partium orationis) and Nipsus'
    # Fluminis varatio declare one p or div for the whole text, so each is
    # ONE long passage — upstream's declared grain, kept (the Vaticana's
    # second "page" tree is not the default and is not read).
    #
    # <del> is kept as text (keep_deleted: true): digilibLT's editorialDecl
    # defines it as the editor's expunction, printed in square brackets as
    # part of the edited text ("espunzioni: <del>testo</del> si visualizza
    # [testo]"), not letters a witness struck. Ps.-Scaurus' De ordinatione
    # partium orationis sits wholly inside one <del>; the family default
    # would reduce it to its 30-character heading.
    #
    # == Identity and dedup
    #
    # document urn  the edition's own CTS urn (the filename and the body's
    #               @n): urn:cts:latinLit:dlt000571.dlt000571.digilibLT-lat1
    # passage urn   <document-urn>:<citeStructure ref> (…:1S, …:fragment:p.393col.aGoetz)
    #
    # The CTS urns use stoa/phi/tlg ids where the conversion found one, so
    # the dedup key is the digilibLT id the header carries
    # (publicationStmt/idno, "DLT000571" / "dlt000233 " — case and spacing
    # vary), the same id the lemmatized lane's documents carry
    # (urn:nabu:digiliblt:<dlt-id>). Three upstream source files carry a
    # wrong idno (IDNO_CORRECTIONS, each verified against the title of the
    # digilibLT source file in the repository's sources/); none is
    # selected, the correction only keeps the skip census true.
    #
    # == dlt000079 (Cassius Felix, De medicina)
    #
    # The lemmatized lane's file is damaged upstream (read 2026-12-13): a
    # stray "http" glued before its first header comment, token lines with
    # spaces for tabs, stray "Linked"/"Data" and bare-IRI lines mid-file; it
    # quarantines whole, so the library holds no reading text of it. The
    # TEI copy here is clean and stands BESIDE it as its own document (its
    # own urn; nothing is replaced): today it is the only readable De
    # medicina, and should CIRCSE ever repair the CoNLL-U, both stay
    # visible — the lemmas there, this edition here.
    #
    # == Upstream count reconciliation (clone 8132d70, 2026-12-09; read 2026-12-13)
    #
    # Upstream serves 395 edition files (and 630 __cts__.xml catalog files)
    # under data/. By corrected digilibLT id they are 387 texts (8 texts
    # split over 18 editions: dlt000170 over 7, dlt000024 / 072 / 319 / 554
    # over 2 each — the remaining duplicates are the mis-stamped idnos, see
    # above). Against the lemmatized lane's 373 ids: 18 texts are not held
    # there (ACCEPTED, all but dlt000079) and 4 of its ids have no TEI
    # edition (dlt000604 605 619 631). Accepted: 19 editions = 19
    # documents (each selected id has one edition); skipped by rule: 376
    # editions (held in the lemmatized lane). 19 + 376 = 395, residue 0.
    # Dry parse of the full tree through this adapter: 19 documents /
    # 2,524 passages, 0 errors.
    #
    # == License (provenance facts)
    #
    # LICENSE.md: "Creative Commons Attribution-NonCommercial-ShareAlike 4.0
    # International" (the full legal code) → class nc. The per-file headers
    # still point at the digilibLT site's licence (licence/@target
    # creativecommons.org/licenses/by-nc-sa/3.0/it/) — the same NC-SA
    # terms, older version; the repository's LICENSE.md governs the files
    # as served. Credit digilibLT (Università del Piemonte Orientale) and
    # the Lasciva Roma conversion.
    #
    # == Metadata mining
    #
    # From the teiHeader: "work" (titleStmt title), "author" (the
    # titleStmt author's usual name, else the textgroup __cts__.xml
    # groupname unless it merely repeats the work title, as it does for the
    # anonymous itineraries), "digiliblt_id", "edition" (the sourceDesc
    # printed edition, verbatim), "genre" (the classDecl categories'
    # English labels, pipe-joined — digilibLT's subject taxonomy, folded in
    # config/kind_map.yml; 10 of the 19 carry categories). "date": the
    # profileDesc creation date, class composition — a stated year range
    # in its label ("560-570", "555-556 d.C.") is the envelope; otherwise
    # its @from/@to, which digilibLT codes by century ("0399" = saec. IV)
    # → the century envelope; a text with no creation date but a title
    # naming its year ("Romae a. 389 p. Chr.") takes that year. 14 of the
    # 19 date; 5 carry nothing (declared). The creation place element is
    # empty in every selected header (rs type="city", no text): unplaced.
    class DigilibltTei < Adapter
      REPO_URL = "https://github.com/lascivaroma/digiliblt"

      # The edition tree + the licence and README; sources/ (the 66 MB of
      # original digilibLT TEI the conversion started from) never transfers.
      SPARSE_PATHS = ["data", "LICENSE.md", "README.md"].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "digiliblt-tei",
        name: "digilibLT — Biblioteca digitale di testi latini tardoantichi (CapiTainS TEI, texts not in the " \
              "lemmatized lane)",
        license: "CC BY-NC-SA 4.0 (LICENSE.md: \"Creative Commons Attribution-NonCommercial-ShareAlike 4.0 " \
                 "International\"; the per-file headers point at the digilibLT site's CC BY-NC-SA 3.0 IT). " \
                 "Credit digilibLT (Università del Piemonte Orientale) and the Lasciva Roma CapiTainS conversion",
        license_class: "nc",
        upstream_url: REPO_URL,
        parser_family: "cllg-tei"
      )

      NOT_HELD = "not in the lemmatized lane (absent from CIRCSE's CoNLL-U archives)"

      # The declared selection: digilibLT id → why this lane carries it.
      ACCEPTED = {
        "dlt000079" => "clean copy: the lemmatized lane's file is damaged upstream and quarantines whole",
        "dlt000159" => NOT_HELD, # Dositheus, Ars grammatica
        "dlt000160" => NOT_HELD, # Hermeneumata Leidensia
        "dlt000231" => NOT_HELD, # Gargilius Martialis, Medicinae ex holeribus et pomis
        "dlt000233" => NOT_HELD, # Gargilius Martialis, De hortis
        "dlt000299" => NOT_HELD, # Itinerarium Eucherii
        "dlt000384" => NOT_HELD, # Palladius, De arte ueterinaria
        "dlt000387" => NOT_HELD, # Pacatus, Panegyric to Theodosius (Rome, 389)
        "dlt000441" => NOT_HELD, # Ps.-Scaurus, De ordinatione partium orationis
        "dlt000571" => NOT_HELD, # Itinerarium Antonini Placentini, recensio prior
        "dlt000584" => NOT_HELD, # Hermeneumata Monacensia
        "dlt000588" => NOT_HELD, # Hermeneumata Amploniana
        "dlt000589" => NOT_HELD, # Hermeneumata Bruxellensia
        "dlt000590" => NOT_HELD, # Hermeneumata Vaticana
        "dlt000597" => NOT_HELD, # Fragmentum Parisinum (Hermeneumata)
        "dlt000656" => NOT_HELD, # Iulianus, Epitome Latina Novellarum Iustiniani
        "dlt000657" => NOT_HELD, # Nipsus, Fluminis varatio
        "dlt000659" => NOT_HELD, # Itinerarium Antonini Placentini, recensio altera
        "dlt000660" => NOT_HELD # Theodosius, De situ terrae sanctae
      }.freeze

      # Editions whose header idno is wrong upstream (the digilibLT source
      # file carried it so): edition urn → the true digilibLT id, verified
      # by title against sources/<id>.xml (2026-12-13).
      IDNO_CORRECTIONS = {
        # idno DLT000554 (Vita Lucani); the text is the Vita Terentii, sources/dlt000154.xml
        "urn:cts:latinLit:stoa0110.stoa010.digilibLT-lat1" => "dlt000154",
        # idno DLT000024 (Asper's Ars); the text is σχήματα λόγου, sources/dlt000570.xml
        "urn:cts:latinLit:phi1363.phi002.digilibLT-lat1" => "dlt000570",
        # idno DLT000000; the text is the Gynaecia epitome recensio M, sources/dlt000514.xml
        "urn:cts:latinLit:stoa0293b.stoa003.digilibLT-lat1" => "dlt000514"
      }.freeze

      LANGUAGES = { "la" => "lat", "lat" => "lat" }.freeze
      CTS_NS = { "ti" => "http://chs.harvard.edu/xmlns/cts" }.freeze
      IDNO = %r{<idno>\s*(dlt\d+)\s*</idno>}i
      HEADER_PUBLICATION_END = "</publicationStmt>"
      YEAR_RANGE = /\A(?<from>\d{3,4})\s*[-–]\s*(?<to>\d{3,4})(?:\s*d\.\s*C\.)?\z/
      TITLE_YEAR = /\ba\. (?<year>\d{3}) p\. Chr\./
      private_constant :CTS_NS, :IDNO, :HEADER_PUBLICATION_END, :YEAR_RANGE, :TITLE_YEAR

      def self.manifest = MANIFEST

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force, sparse: SPARSE_PATHS)
      end

      # One ref per edition whose digilibLT id is declared in ACCEPTED,
      # sorted by urn.
      def discover(workdir)
        return enum_for(:discover, workdir) unless block_given?

        editions(workdir).select { |edition| ACCEPTED.key?(edition[:id]) }.each do |edition|
          yield DocumentRef.new(source_id: manifest.id, id: edition[:urn], path: edition[:path],
                                metadata: { "digiliblt_id" => edition[:id] })
        end
      end

      def discovery_skips(workdir)
        all = editions(workdir)
        held = all.select { |edition| edition[:id] && !ACCEPTED.key?(edition[:id]) }
        unidentified = all.reject { |edition| edition[:id] }
        notes = []
        unless held.empty?
          notes << "#{held.size} edition#{'s' unless held.size == 1} held in the lemmatized lane (digiliblt): " \
                   "#{listing(held.map { |edition| edition[:id] }.uniq)}"
        end
        unless unidentified.empty?
          notes << "#{unidentified.size} edition#{'s' unless unidentified.size == 1} with no digilibLT idno: " \
                   "#{listing(unidentified.map { |edition| edition[:urn] })}"
        end
        Adapter::DiscoverySkips.new(skipped_by_rule: held.size, unrecognized: unidentified.size, notes: notes)
      end

      def parse(document_ref)
        header = CllgTeiParser.header(document_ref.path)
        tei = header_dom(document_ref.path)
        CllgTeiParser.new.parse(
          document_ref.path, urn: document_ref.id, language: language(header, document_ref.path),
                             title: header.title, header: header, keep_deleted: true,
                             metadata: metadata(document_ref, tei, header)
        )
      end

      private

      def repo_url = REPO_URL

      # Every edition file under data/<tg>/<work>/ with its urn and
      # (corrected) digilibLT id; sorted by urn.
      def editions(workdir)
        paths = Dir.glob(File.join(workdir, "data", "*", "*", "*.xml")).reject do |path|
          File.basename(path) == "__cts__.xml"
        end
        editions = paths.map do |path|
          urn = "urn:cts:latinLit:#{File.basename(path, '.xml')}"
          { urn: urn, path: File.expand_path(path), id: IDNO_CORRECTIONS[urn] || idno(path) }
        end
        editions.sort_by { |edition| edition[:urn] }
      end

      # The publicationStmt idno, read line by line up to the statement's end.
      def idno(path)
        SourceRead.utf8_lines(path, label: "digilibLT edition") do |line|
          found = line[IDNO, 1] and return found.downcase
          return nil if line.include?(HEADER_PUBLICATION_END)
        end
        nil
      end

      def listing(items)
        "#{items.sort.first(5).join(', ')}#{', …' if items.size > 5}"
      end

      def header_dom(path)
        doc = Nokogiri::XML(CllgTeiParser.header_slice(path))
        doc.remove_namespaces!
        doc.at_xpath("/TEI/teiHeader")
      end

      def language(header, path)
        declared = header.languages.first or return "lat"
        LANGUAGES.fetch(declared) { raise ParseError, "#{path}: unclassed langUsage #{declared.inspect}" }
      end

      def metadata(document_ref, tei, header)
        id = document_ref.metadata.fetch("digiliblt_id")
        work = header.title || work_title(document_ref.path)
        {
          "digiliblt_id" => id,
          "selection" => ACCEPTED.fetch(id),
          "work" => work,
          "author" => author(tei, document_ref.path, work),
          "edition" => squash(tei.at_xpath("fileDesc/sourceDesc/*[1]")&.text),
          "genre" => genre(tei),
          "date" => creation_date(tei) || title_date(work)
        }.compact
      end

      def author(tei, path, work)
        usual = squash(tei.at_xpath("fileDesc/titleStmt/author/persName[@type='usualname']")&.text)
        return usual if usual

        group = groupname(path)
        group unless group == work
      end

      def groupname(path)
        cts = File.join(File.dirname(path, 2), "__cts__.xml")
        return nil unless File.file?(cts)

        squash(Nokogiri::XML(SourceRead.utf8_file(cts, label: "digilibLT cts record")).at_xpath(
          "//ti:textgroup/ti:groupname", CTS_NS
        )&.text)
      end

      def work_title(path)
        cts = File.join(File.dirname(path), "__cts__.xml")
        return nil unless File.file?(cts)

        squash(Nokogiri::XML(SourceRead.utf8_file(cts, label: "digilibLT cts record")).at_xpath("//ti:work/ti:title",
                                                                                                CTS_NS)&.text)
      end

      # The classDecl categories' English labels (digilibLT's subject
      # taxonomy), pipe-joined; nil when the header declares none.
      def genre(tei)
        labels = tei.xpath("encodingDesc/classDecl//category/catDesc").filter_map do |desc|
          squash(desc.text) if desc.attribute("lang")&.value == "en"
        end
        labels.empty? ? nil : labels.uniq.join("|")
      end

      # profileDesc/creation/date, class composition: a year range stated
      # in the label wins; else the century-coded @from/@to (class note).
      # Non-positive bounds are upstream's "unknown" (-1) and mint nothing.
      def creation_date(tei)
        node = tei.at_xpath("profileDesc/creation/date") or return nil
        label = squash(node.text)
        if label && (range = YEAR_RANGE.match(label))
          return envelope(Integer(range[:from], 10), Integer(range[:to], 10), label)
        end

        from = year(node["from"])
        to = year(node["to"])
        return nil unless from&.positive? && to&.positive?

        raw = from == to ? node["from"] : "#{node['from']}–#{node['to']}"
        envelope(((from / 100) * 100) + 1, ((to / 100) + 1) * 100, raw)
      end

      def title_date(work)
        match = TITLE_YEAR.match(work.to_s) or return nil
        year = Integer(match[:year], 10)
        envelope(year, year, match[0])
      end

      def envelope(not_before, not_after, raw)
        { "not_before" => not_before, "not_after" => not_after, "raw" => raw, "class" => "composition" }
      end

      def year(value)
        Integer(value.to_s.strip, 10)
      rescue ArgumentError
        nil
      end

      def squash(value) = CllgTeiParser.squash(value)
    end
  end
end
