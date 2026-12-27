# frozen_string_literal: true

require "fileutils"
require "nokogiri"
require "uri"
require_relative "source_read"
require_relative "../redirect_follow"
require_relative "../fetch/zip_fetch"

module Nabu
  module Adapters
    # Arkiv for Dansk Litteratur (ADL, the Archive of Danish Literature) —
    # the Royal Danish Library's and Det Danske Sprog- og Litteraturselskab's
    # (DSL) digital library of Danish literature from the 17th century to
    # the early 20th: Holberg's and Wessel's age through Baggesen,
    # Oehlenschläger, Ingemann, Grundtvig, Gyllembourg and Heiberg, Hertz,
    # Goldschmidt and Fibiger to the Modern Breakthrough (Georg and Edvard
    # Brandes, Drachmann, Schandorph, Bang, Gjellerup) and Aakjær, Skjoldborg,
    # Jakob Knudsen, Kidde and Rode. Each volume of a printed edition (a
    # "Samlede Værker" volume, a single novel, a play) is one TEI file in
    # the public git repository github.com/kb-dk/public-adl-text-sources
    # (texts/<volume>.xml); the works inside a volume (a poem, a story, a
    # play) are divs or nested texts pointing at a header <bibl> by @decls.
    #
    # == Only the FRI volumes (the rights cut)
    #
    # Rights are PER VOLUME. The library's copyright overview
    # (tekster.kb.dk/pages/adl-overview-copyright, "Oversigt over ophavsret
    # i Arkiv for Dansk Litteratur") lists every volume with its TEI file
    # name and one of three marks: FRI ("Fri af ophavsret" — free of
    # copyright), DSL ("Ophavsret: Det Danske Sprog- og
    # Litteraturselskab") and "SATS m.v." (typesetting protection and
    # related rights, DSL). The Royal Danish Library stated by e-mail on
    # 2026-12-03 that the works marked FRI are free of copyright; ONLY those
    # load. A DSL or SATS volume is skipped by rule, its note naming the
    # class; a file the list does not name is skipped by rule as unmatched —
    # never loaded on a guess.
    #
    # The TEI headers carry no equivalent mark: 32 files hold an
    # <availability>, all "© <year> by <publisher>" print notices, on 28
    # FRI and 4 SATS volumes and no DSL one (census 2026-12-07) — the
    # printed book's notice, not the archive's ruling. So #fetch
    # materializes the overview page itself, verbatim, as
    # adl-copyright.html at the canonical root (DECLARED in
    # materialized_paths) and discover reads the class from it: the row's
    # first cell, and the TEI file name in its last. A fetch with the page
    # unreachable keeps the held copy (noted); with none held it fails
    # before cloning. A workdir without the page yields nothing and says so
    # (unrecognized).
    #
    # == Upstream's delivery grains (the pinned clone, master 582a264, 2026-08-25)
    #
    # - texts/<volume>.xml — 498 volume files (the README: "498 volumes"):
    #   TAKEN when the list marks them FRI, one document each.
    # - texts/schemas.xml — the editors' schema locating-rules file
    #   (rnc lookup for nine volumes, not TEI): skipped by rule.
    # - The repository root — README.md and five more Markdown notes on the
    #   encoding, the XSLT/shell extraction scripts, the TEI schema
    #   (tei_all.rng/.rnc) and adl-volumes.csv (a volume catalogue: author,
    #   title, imprint, catalogue id, file, URL — the TEI headers and the
    #   overview carry every field it has) — documentation and tooling,
    #   never walked.
    # - Inside a volume: the works (div or nested <text> with @decls →
    #   a listBibl <bibl>): not documents of their own — the rights unit is
    #   the volume — but every passage carries its work's id and the
    #   document metadata maps the ids to their titles.
    # - Facsimile-only skeletons: a volume upstream holds as page images
    #   only (<pb/>s, no transcribed character — the "…tom.xml" stubs and a
    #   few more). #parse declines such an FRI volume as Nabu::DocumentSkipped
    #   (skipped by rule, never quarantined); a volume WITH text that yields
    #   no passage is damage (ParseError).
    #
    # == The documents and passages
    #
    #   urn:nabu:adl:<volume>               e.g. urn:nabu:adl:aakjaer01val
    #   urn:nabu:adl:<volume>:<page>.<k>    e.g. …:aakjaer01val:75.3
    #
    # The id is upstream's file stem. Passage = one verse line <l>, one
    # paragraph <p>, or one other text block: a heading, a stage direction
    # standing alone, a trailer/opener/closer/salute/signed/dateline/byline/
    # docDate, a list item, a table row (cells joined " | "), a bibl, a
    # note. A <p> holding quoted verse is one passage. In drama each line
    # or paragraph of a speech (<sp>) is a passage carrying "speaker" (the
    # speaker label verbatim); a stage direction inside a line stays in its
    # text, as printed. Notes (17,489 in the tree, footnotes mostly
    # anchored inside a paragraph) come out of their host's text and follow
    # it as their own passage, "type" note. Text = the element's text,
    # <lb/> a space, whitespace collapsed, otherwise VERBATIM (the edition's
    # spelling, "Aa", "Kjærlighed" …).
    #
    # Tail = the printed page the passage starts on (the last <pb n> before
    # it, cleaned: spaces → "_", ":" → "_"; "0" before any pb) and its 1-based
    # ordinal among the passages starting on that page. A page number that
    # recurs in one file (front matter re-paginated, a second pagination in
    # a nested text) takes "~2", "~3" … in document order, so every tail is
    # unique and stable for the pinned tree.
    #
    # Taken parts: the <body>s (nested texts included) and the <front> and
    # <back> matter (prefaces, dedications, the author's notes, afterwords),
    # the latter two marked "part". Skipped as book furniture: <titlePage>,
    # <figure> (images and the encoders' figDesc), <gap>, and the divs typed
    # toc/hoc (contents lists), copyright, trykinfo (printer's colophon),
    # titlepage/half_titlepage.
    #
    # Annotations: "work" (the enclosing work's xml:id), "speaker",
    # "type" (the element when not l/p), "part" (front/back).
    #
    # Language: the tree carries no xml:lang anywhere; every FRI volume is
    # Danish (authors born 1731–1912) → da, the modern bare anchor. A
    # foreign phrase or quotation inside a Danish text stays da (declared
    # coarse).
    #
    # == Mined axes
    #
    # - Author: the header's sourceDesc <bibl><author><name> ("Aakjær,
    #   Jeppe"), the overview's birth and death years.
    # - Date: the envelope from the author's life — not_before = birth
    #   year, not_after = the death year (class "lifetime": the author's
    #   life, never labelled composition) or, when the volume's edition
    #   appeared in the author's lifetime, the edition's last year (class
    #   "composition": the work existed by then). Without both life
    #   years the edition's own date (sourceDesc <bibl><date>, "1918-19",
    #   "1904-1909") dates the volume, class "edition". The edition date,
    #   imprint and catalogue id ride raw.
    # - Kind: no genre field exists upstream (no keywords, no textClass);
    #   the encoding itself is the label — verse <l>, prose <p>, drama
    #   <sp>. The volume's "form" is the one holding the largest share of
    #   its l/p characters ("verse", "prose", "drama"); "form_also" names a
    #   second form holding ≥ 25 % (a poems-and-plays volume) —
    #   config/kind_map.yml folds both.
    # - Places: none — the only place the files name is the imprint's
    #   pubPlace (København), which rides raw as "pub_place".
    #
    # == Reconciliation (whole-tree dry parse of the pinned clone, 2026-12-07)
    #
    # The overview: 502 rows — FRI 269, DSL 166, SATS m.v. 67 (its own
    # header counts match its rows). 498 of them name a file in texts/;
    # four name a file the repository does not hold (ingemann03val FRI;
    # gyllem13, kidde05val, oehl07val SATS). The tree: 498 volume files, all
    # 498 on the list, none unmatched; + schemas.xml. So discover yields
    # 268 FRI volumes and skips by rule 166 DSL + 64 SATS + 1 schemas file;
    # of the 268, 107 are facsimile-only skeletons (DocumentSkipped) and
    # 161 parse to 520,701 passages, 0 errors (495,587 lines/paragraphs,
    # 8,192 stage directions, 8,059 heads, 7,413 notes, the rest trailers,
    # items, bibls, openers …); forms 117 prose / 23 verse / 21 drama (9
    # with a form_also); all 161 dated by the author's life (composition).
    # Every page number is unique within its file in the FRI set (no "~n"
    # tail minted).
    #
    # == Licence
    #
    # Per volume, from the Royal Danish Library (by e-mail, 2026-12-03): the
    # works marked FRI on the ADL copyright list are free of copyright →
    # open. Every other volume stays out.
    #
    # == fetch
    #
    # The overview page is GET first (held in memory, checked to list FRI
    # rows), then the repository through Nabu::GitFetch (never a plain
    # pull; upstream deletions go to the attic), then the page lands —
    # rewritten only when its bytes change, so an unchanged re-fetch leaves
    # the canonical identity untouched.
    class Adl < Nabu::Adapter
      SLUG = "adl"
      REPO_URL = "https://github.com/kb-dk/public-adl-text-sources"
      COPYRIGHT_URL = "https://tekster.kb.dk/pages/adl-overview-copyright"
      TEXT_URL = "https://tekster.kb.dk/text/adl-texts-%s-root"
      SIDECAR = "adl-copyright.html"
      TEXTS_DIR = "texts"
      URN_PREFIX = "urn:nabu:adl:"
      LANGUAGE = "da"

      # The overview's first-cell mark that admits a volume.
      FREE = "FRI"
      # What the other marks mean (the overview's own legend, in English).
      CLASS_NOTES = {
        "DSL" => "copyright: Det Danske Sprog- og Litteraturselskab",
        "SATS m.v." => "typesetting protection and related rights: Det Danske Sprog- og Litteraturselskab"
      }.freeze
      # Files in texts/ that are not volumes.
      NON_VOLUMES = {
        "schemas.xml" => "the editors' schema locating-rules file (not TEI) — not a volume"
      }.freeze
      VOLUME_FILE = %r{\A[^/]+\.xml\z}
      ROWS = "//table[contains(concat(' ', @class, ' '), ' cp ')]//tr[count(td) = 7]"
      # This directory's own files in a fixture tree — never upstream data.
      FIXTURE_FILES = %w[README.md manifest.yml].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Arkiv for Dansk Litteratur — the Archive of Danish Literature (the volumes free of copyright)",
        license: "Per volume: the Royal Danish Library, by e-mail, 2026-12-03: the works marked FRI on the " \
                 "ADL copyright list (#{COPYRIGHT_URL}) are free of copyright. Only those volumes are " \
                 "loaded; the DSL and SATS m.v. volumes stay out",
        license_class: "open",
        upstream_url: REPO_URL,
        parser_family: "adl-tei",
        credit: "Arkiv for Dansk Litteratur — Det Kgl. Bibliotek (the Royal Danish Library) and Det Danske " \
                "Sprog- og Litteraturselskab, https://tekster.kb.dk/adl"
      )

      Census = Data.define(:refs, :skipped, :unrecognized)
      Row = Data.define(:mark, :author, :born, :died, :title, :url)

      def self.manifest = MANIFEST

      # #parse re-reads only the one file its ref names; the list row rides the ref.
      def self.parallel_parse? = true

      def self.materialized_paths = [SIDECAR]

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        census(workdir).refs.each(&block)
      end

      def discovery_skips(workdir)
        result = census(workdir)
        notes = result.skipped.map { |rel, why| "#{rel}: skipped by rule — #{why}" } + result.unrecognized
        DiscoverySkips.new(skipped_by_rule: result.skipped.size, unrecognized: result.unrecognized.size,
                           notes: notes)
      end

      def parse(document_ref)
        xml = Nokogiri::XML(SourceRead.utf8_file(document_ref.path, label: SLUG))
        xml.remove_namespaces!
        text = xml.at_xpath("/TEI/text")
        if text.nil? || self.class.collapse(text.text).empty?
          raise DocumentSkipped.new("#{document_ref.path}: a facsimile-only skeleton (page breaks, no " \
                                    "transcribed text)", reason: "facsimile-only skeleton")
        end

        header = Header.new(xml)
        passages = Body.new(text).passages
        raise ParseError, "#{document_ref.path}: no text block in the TEI text" if passages.empty?

        build_document(document_ref, header, passages)
      end

      def fetch(workdir, progress: nil, force: false)
        page, page_note = copyright_page(workdir)
        report = git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force)
        written = !write_sidecar!(workdir, page).nil?
        state = page_note || (written ? "#{SIDECAR} updated" : "#{SIDECAR} unchanged")
        notes = ["copyright list: #{self.class.marks_note(page)} (#{state})", report.notes].compact.join("; ")
        Nabu::FetchReport.new(sha: report.sha, fetched_at: report.fetched_at, notes: notes)
      end

      # The overview page's rows: TEI file name → Row (mark verbatim).
      def self.copyright_rows(html)
        doc = Nokogiri::HTML(html)
        doc.xpath(ROWS).each_with_object({}) do |tr, rows|
          cells = tr.xpath("td").map { |td| collapse(td.text) }
          next unless cells.last.match?(/\.xml\z/)

          link = tr.at_xpath("td[6]//a/@href")&.value.to_s
          rows[cells.last] = Row.new(mark: cells[0], author: cells[1], born: cells[2], died: cells[3],
                                     title: cells[4], url: link.empty? ? nil : URI.join(COPYRIGHT_URL, link).to_s)
        end
      end

      def self.marks_note(html)
        tally = copyright_rows(html).values.map(&:mark).tally
        tally.sort.map { |mark, count| "#{count} #{mark}" }.join(" + ")
      end

      # The envelope from the author's life years: capped by the edition's
      # last year when it fell inside the life, it bounds the work's
      # composition (class composition); uncapped it is the author's
      # lifetime (class lifetime); else the edition's own years (class
      # edition); else nil.
      def self.date(born:, died:, edition:)
        birth = year(born)
        death = year(died)
        first, last = edition_years(edition)
        if birth && death && birth <= death
          cap = last&.between?(birth, death) ? last : death
          raw = ["author #{collapse(born)}–#{collapse(died)}", edition_raw(edition)].compact.join("; ")
          klass = cap == death ? "lifetime" : "composition"
          return { "not_before" => birth, "not_after" => cap, "class" => klass, "raw" => raw }
        end
        return nil unless first

        { "not_before" => first, "not_after" => last, "class" => "edition", "raw" => edition_raw(edition) }
      end

      def self.edition_raw(edition)
        text = collapse(edition)
        text.empty? ? nil : "edition #{text}"
      end

      # "1866" / "ca. 1160" → the year; anything else nil.
      def self.year(text)
        match = /\A(?:ca\.\s*)?(\d{3,4})\z/.match(collapse(text))
        match && Integer(match[1], 10)
      end

      # "1918-19" → [1918, 1919]; "1904-1909", "[1968]-1994", "1851" → the
      # bounds; "1969-1971" … nil when no leading year.
      def self.edition_years(text)
        match = /\A\[?(\d{4})\]?(?:\s*-\s*\[?(\d{2,4})\]?)?/.match(collapse(text))
        return [nil, nil] unless match

        first = Integer(match[1], 10)
        tail = match[2]
        return [first, first] unless tail

        last = Integer(tail.length == 4 ? tail : match[1][0, 4 - tail.length] + tail, 10)
        last >= first ? [first, last] : [first, first]
      end

      # Whitespace runs collapsed to one space, stripped ("" for nil).
      def self.collapse(text)
        text.to_s.gsub(/\s+/, " ").strip
      end

      private

      # Seams for tests (the house local-git pattern; WebMock answers the page).
      def repo_url = REPO_URL

      def http = Nabu::ZipFetch.default_http

      # -- the census ----------------------------------------------------------

      def census(workdir)
        texts = File.join(workdir, TEXTS_DIR)
        return Census.new(refs: [], skipped: {}, unrecognized: []) unless File.directory?(texts)

        sidecar = File.join(workdir, SIDECAR)
        unless File.file?(sidecar)
          return Census.new(refs: [], skipped: {}, unrecognized: [
                              "#{SIDECAR} absent — no volume can be matched to the copyright list " \
                              "(fetch materializes it)"
                            ])
        end

        classify(texts, self.class.copyright_rows(SourceRead.utf8_file(sidecar, label: "#{SLUG} #{SIDECAR}")))
      end

      def classify(texts, rows)
        refs = []
        skipped = {}
        unrecognized = []
        Dir.children(texts).sort.each do |name|
          rel = "#{TEXTS_DIR}/#{name}"
          path = File.join(texts, name)
          if File.directory?(path)
            unrecognized << "#{rel}: unrecognized directory in texts/"
          elsif NON_VOLUMES.key?(name)
            skipped[rel] = NON_VOLUMES.fetch(name)
          elsif !VOLUME_FILE.match?(name)
            unrecognized << "#{rel}: unrecognized file in texts/"
          elsif (row = rows[name]).nil?
            skipped[rel] = "unmatched: the file is not on the ADL copyright list, so its rights are unknown"
          elsif row.mark == FREE
            refs << ref(path, name, row)
          else
            skipped[rel] = "#{row.mark} (#{CLASS_NOTES.fetch(row.mark, 'not FRI')}) on the ADL copyright list"
          end
        end
        Census.new(refs: refs, skipped: skipped, unrecognized: unrecognized)
      end

      def ref(path, name, row)
        stem = name.delete_suffix(".xml")
        Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{stem}", path: File.expand_path(path),
                              metadata: { "adl_id" => stem, "copyright" => row.mark,
                                          "list_author" => row.author, "author_born" => row.born,
                                          "author_died" => row.died, "list_title" => row.title,
                                          "upstream_url" => row.url || format(TEXT_URL, stem) })
      end

      # -- the document ----------------------------------------------------------

      def build_document(document_ref, header, passages)
        info = document_ref.metadata
        document = Nabu::Document.new(urn: document_ref.id, language: LANGUAGE,
                                      title: header.title, canonical_path: document_ref.path,
                                      metadata: document_metadata(info, header, passages))
        passages.each_with_index do |passage, sequence|
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{passage[:tail]}", language: LANGUAGE,
                                        text: SourceRead.nfc(passage[:text], language: LANGUAGE, source: SLUG),
                                        annotations: passage[:annotations], sequence: sequence)
        end
        document
      end

      def document_metadata(info, header, passages)
        metadata = info.merge(header.metadata)
        metadata["date"] = self.class.date(born: info["author_born"], died: info["author_died"],
                                           edition: header.edition_date)
        metadata.merge!(forms(passages))
        metadata.reject { |_, value| value.nil? || value == "" || value == [] || value == {} }
      end

      # The volume's forms by character share of its l/p passages (class note).
      def forms(passages)
        shares = Hash.new(0)
        passages.each { |passage| shares[passage[:form]] += passage[:text].length if passage[:form] }
        total = shares.values.sum
        return {} if total.zero?

        ranked = shares.sort_by { |form, chars| [-chars, form] }
        also = ranked.drop(1).find { |_, chars| chars * 4 >= total }
        { "form" => ranked.first.first, "form_also" => also&.first,
          "form_shares" => ranked.to_h { |form, chars| [form, (100.0 * chars / total).round(1)] } }
      end

      # -- fetch -----------------------------------------------------------------

      # [page bytes, note] — a fresh GET, else the held copy (noted), else a
      # FetchError before anything is cloned.
      def copyright_page(workdir)
        response, = Nabu::RedirectFollow.get(COPYRIGHT_URL, http: http, error: Nabu::FetchError)
        body = response.body.to_s.dup.force_encoding(Encoding::UTF_8)
        unless self.class.copyright_rows(body).values.any? { |row| row.mark == FREE }
          raise Nabu::FetchError, "#{COPYRIGHT_URL} lists no FRI volume — the page shape changed"
        end

        [body, nil]
      rescue Nabu::FetchError => e
        held = File.join(workdir, SIDECAR)
        raise Nabu::FetchError, "#{SLUG}: the copyright list failed and no #{SIDECAR} is held: #{e.message}" unless
          File.file?(held)

        [SourceRead.utf8_file(held, label: "#{SLUG} #{SIDECAR}"),
         "the list failed (#{e.message}) — held #{SIDECAR} kept"]
      end

      # Writes the page unless the held copy is byte-identical (tmp + rename);
      # the written path, nil when unchanged.
      def write_sidecar!(workdir, page)
        path = File.join(workdir, SIDECAR)
        return nil if File.file?(path) && SourceRead.binary_file(path, &:read) == page.b

        FileUtils.mkdir_p(workdir)
        File.binwrite("#{path}.tmp", page)
        File.rename("#{path}.tmp", path)
        path
      end

      # The teiHeader fields the document carries.
      class Header
        def initialize(xml)
          @xml = xml
        end

        def author
          name = value("//sourceDesc/bibl/author/name")
          name.empty? ? value("//titleStmt/author") : name
        end

        def volume_title
          @xml.xpath("//sourceDesc/bibl/title").map { |title| Adl.collapse(title.text) }.reject(&:empty?).join(". ")
        end

        def edition_date = value("//sourceDesc/bibl/date")

        # "Forename Surname, volume title" — the name turned from the
        # catalogue's "Surname, Forename".
        def title
          name = author.split(", ", 2).reverse.join(" ")
          [name, volume_title].reject(&:empty?).join(", ").then { |title| title.empty? ? nil : title }
        end

        def metadata
          {
            "author" => author, "volume_title" => volume_title, "edition" => value("//titleStmt/title"),
            "editors" => values("//titleStmt/respStmt/resp"),
            "publisher" => value("//sourceDesc/bibl/publisher"),
            "pub_place" => values("//sourceDesc/bibl/pubPlace").join("; "),
            "edition_date" => edition_date,
            "catalogue_id" => value("//publicationStmt/idno[not(@type)]"),
            "works" => works
          }
        end

        private

        # The works' ids → their titles: the div/text bearing @decls → the bibl it points at.
        def works
          titles = @xml.xpath("//sourceDesc/listBibl//bibl[@id]").to_h do |bibl|
            [bibl["id"], Adl.collapse(bibl.xpath("title").map(&:text).join(". "))]
          end
          @xml.xpath("/TEI/text/descendant-or-self::*[@decls]").each_with_object({}) do |node, map|
            id = node["id"].to_s
            next if id.empty?

            map[id] = titles[node["decls"].to_s.delete_prefix("#")].to_s
          end
        end

        def value(path)
          Adl.collapse(@xml.at_xpath(path)&.text)
        end

        def values(path)
          @xml.xpath(path).map { |node| Adl.collapse(node.text) }.reject(&:empty?)
        end
      end

      # The text blocks of a volume with their page tails (class note).
      class Body
        # Elements that are one passage each.
        BLOCKS = %w[l p head stage trailer opener closer salute signed dateline byline docDate item row bibl].freeze
        # Elements that never mint text (book furniture, images, gaps).
        SKIPPED = %w[titlePage figure gap speaker].freeze
        # Div types that are book furniture.
        SKIPPED_DIVS = %w[toc hoc copyright trykinfo titlepage half_titlepage].freeze
        PARTS = %w[front back].freeze
        FORMS = { "l" => "verse", "p" => "prose" }.freeze

        def initialize(text)
          @text = text
          @page = "0"
          @page_seen = Hash.new(0)
          @ordinal = Hash.new(0)
          @passages = []
        end

        def passages
          walk(@text, descend(@text, {}))
          @passages
        end

        private

        def walk(node, context)
          node.element_children.each do |child|
            name = child.name
            if name == "pb"
              turn_page(child)
            elsif name == "note"
              emit(child, context.merge(type: "note"))
            elsif skipped?(child)
              child.xpath(".//pb").each { |pb| turn_page(pb) }
            elsif name == "sp"
              walk(child, context.merge(speaker: Adl.collapse(child.at_xpath("speaker")&.text)))
            elsif BLOCKS.include?(name)
              emit(child, context)
            else
              walk(child, descend(child, context))
            end
          end
        end

        def skipped?(node)
          SKIPPED.include?(node.name) ||
            (node.name == "div" && SKIPPED_DIVS.include?(node["type"].to_s.downcase))
        end

        def descend(node, context)
          context = context.merge(part: node.name) if PARTS.include?(node.name)
          context = context.merge(part: nil) if node.name == "body"
          context = context.merge(work: node["id"]) if node["decls"] && node["id"]
          context
        end

        def turn_page(page_break)
          number = Adl.collapse(page_break["n"])
          return if number.empty?

          @page_seen[number] += 1
          clean = number.gsub(/\s+/, "_").tr(":", "_")
          @page = @page_seen[number] == 1 ? clean : "#{clean}~#{@page_seen[number]}"
        end

        # One block → its passage (when it has text), then its inner page
        # turns and notes in document order (a note sits on the page where
        # its anchor stands).
        def emit(node, context)
          events = []
          buffer = +""
          collect(node, buffer, events, row: node.name == "row")
          text = Adl.collapse(buffer)
          record(node, text, context) unless text.empty?
          events.each do |event|
            event.name == "pb" ? turn_page(event) : emit(event, context.merge(type: "note"))
          end
        end

        def record(node, text, context)
          @ordinal[@page] += 1
          annotations = { "work" => context[:work], "speaker" => context[:speaker], "part" => context[:part] }
          type = context[:type] || (FORMS.key?(node.name) ? nil : node.name)
          annotations["type"] = type
          form = form_of(node, type, context)
          @passages << { tail: "#{@page}.#{@ordinal[@page]}", text: text, form: form,
                         annotations: annotations.reject { |_, value| value.nil? || value == "" } }
        end

        # A verse line or paragraph's form: drama inside a speech, else by
        # the element; other blocks (heads, notes, stage directions) none.
        def form_of(node, type, context)
          return nil unless type.nil?
          return "drama" if context[:speaker]

          FORMS[node.name]
        end

        # The block's text into +buffer+; its notes and page breaks into
        # +events+, in document order.
        def collect(node, buffer, events, row: false)
          node.children.each do |child|
            if child.text? || child.cdata?
              buffer << child.text
            elsif child.element?
              case child.name
              when "note", "pb" then events << child
              when "lb" then buffer << " "
              when "figure", "gap" then nil
              else
                buffer << " | " if row && child.name == "cell" && !Adl.collapse(buffer).empty?
                buffer << " " if child.name == "l"
                collect(child, buffer, events)
              end
            end
          end
        end
      end
    end
  end
end
