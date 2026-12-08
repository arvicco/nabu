# frozen_string_literal: true

require "nokogiri"
require_relative "source_read"

module Nabu
  module Adapters
    # Søren Kierkegaards Skrifter (SKS) — the critical edition of
    # Kierkegaard's complete writings (Søren Kierkegaard Forskningscenteret,
    # 55 printed volumes 1997–2013: 28 text volumes, K-volumes of
    # commentary), in the TEI release the Royal Danish Library keeps at
    # github.com/kb-dk/SKS_tei (data/v1.9, transformed from the edition's
    # own kn1 format by Karsten Kynde, bagged 2017-02-24). Every work,
    # journal, notebook, loose paper, letter group and the dedications is
    # one directory data/v1.9/<id>/ holding the text (txt.xml) beside the
    # editors' apparatus files.
    #
    # == Licence
    #
    # The repository's LICENSE file is the CC0 1.0 dedication, verbatim:
    # "Creative Commons Legal Code / CC0 1.0 Universal" — "the person
    # associating CC0 with a Work (the "Affirmer") … voluntarily elects to
    # apply CC0 to the Work and publicly distribute the Work under its
    # terms" (read in the clone, master 27a6b11, 2023-03-09); GitHub's
    # licence field says CC0-1.0 → open. The TEI headers still carry the
    # print edition's <availability status="restricted"><p>copyright</p>
    # (Søren Kierkegaard Forskningscenteret, 1997–2013) — the edition's own
    # notice, superseded by the library's CC0 release of this repository.
    # Kierkegaard's text itself (†1855) is in the public domain.
    #
    # == Upstream's delivery grains (the pinned clone)
    #
    # 860 .xml files under data/v1.9 (the bag's payload; the repository root
    # holds README.md, LICENSE, the bagit manifests, tei_allPlus.rnc and
    # utilities/ — the editors' XSLT and batch scripts — never walked):
    #
    # - <id>/txt.xml — the text, "Hovedtekst" in the directory manifest:
    #   212 files. TAKEN, one document each, except dok/txt.xml.
    # - dok/txt.xml — "Biografiske dokumenter": the editors' register of the
    #   biographical documents (baptism, school and examination
    #   certificates …) — descriptions and archive references, the documents
    #   themselves are PDF facsimiles in dok/biographical-docs/. Not
    #   Kierkegaard's text: skipped by rule.
    # - <id>/kom.xml — the editors' commentary ("Tekstkommentarer", 211
    #   incl. kort/kom.xml, the maps): modern scholarship, keyed to the SKS
    #   page and line. Skipped by rule — the default the source was adopted
    #   with: Kierkegaard's text loads, the K-volume commentary does not.
    # - <id>/txr.xml — the editors' textual account ("Tekstredegørelse",
    #   209): modern scholarship, skipped by rule.
    # - <id>/int_1.xml, int_2.xml — the editors' introductions ("Indledning",
    #   13 in b1, b127, bi, cc, ded, not9, not11, oi1, oia, p1): skipped by rule.
    # - <id>/capabilities.xml — each directory's file manifest (213): skipped.
    # - ATTIC/toc.xml — the title table extracted from sks.dk (an XHTML
    #   page: volume, page, short title, Danish and English titles,
    #   pseudonym, date and end date for 206 rows): skipped as a document,
    #   READ for the English title, the pseudonym and the date of every
    #   directory it names (the letters, dok and ded are not in it).
    # - red/teidoc.xml — the edition's encoding documentation (a <specs>
    #   file, not TEI): skipped by rule.
    # - Images (facsimiles, maps, vignettes: 638 .jpg), PDFs, CSS/JS, DTDs,
    #   the kort/ build scripts: never walked.
    # Any other .xml is unrecognized; so is any directory under data/ but
    # v1.9 (a new release lands as a new directory and must be looked at).
    #
    # == The documents and passages
    #
    #   urn:nabu:sks:<id>               e.g. urn:nabu:sks:ee1, …:nb36, …:b70
    #   urn:nabu:sks:<id>:<page>.<k>    e.g. urn:nabu:sks:nb36:417.2
    #
    # Document = one directory's txt.xml — a work (Enten – Eller's first
    # part, a discourse collection, a newspaper article), a journal or
    # notebook, a group of loose papers, a letter group, the dedications.
    # The directory is the edition's own id (sks.dk/<id>/txt.xml), so the
    # URN is stable and the document is the unit SKS publishes.
    #
    # Passage = one text block: a paragraph <p>, a verse line <l>, a
    # heading, a table row (cells joined " | "), an opener / closer /
    # salute / signed / dateline / trailer / item; Kierkegaard's own notes
    # (<note type="author">, footnotes and marginal notes — 2,649 note
    # passages) come out of their host and follow it as their own passage,
    # "type" note, "place" margin/bottom. The tail is the SKS page the block
    # starts on — the last <pb edRef="#SKS" n> before it ("SKS 26, 417" is
    # the edition's citation; the volume rides the document as
    # sks_volume) — and its 1-based ordinal on that page; "0" before any
    # SKS page break. A page number recurring in one file takes "~2" … so
    # every tail is unique. A page break or Papirer milestone at the very
    # start of a block (before any text) applies to that block; one inside
    # it applies after it. Page breaks of other witnesses (the manuscript's
    # leaves, Samlede Værker, Efterladte Papirer) never cite.
    #
    # The reading text is the edition's: the critical apparatus' lemma
    # (<app>: <lem>, never <rdg>/<rdgGrp>; the editors' <witDetail>
    # dropped), the abbreviation as written (<choice>: <abbr>, never the
    # editors' <expan>), the editors' regularization/correction where they
    # give one (<reg>, <corr> — upstream's own reading-text stylesheet
    # does the same), additions in, supplied and unclear letters in; struck
    # text (<del>, 290 outside the variant readings) OUT — the house
    # reading-text rule (struck is not the text). The editors' reference
    # markers (<seg type="refMarker">), figures and their captions, the
    # empty navigation heads (<head type="topText"/"letterHeader"/
    # "workHeader"/"workTitle"> carry only @n) mint nothing; the topText /
    # workTitle @n rides as "section". Whitespace collapsed, otherwise
    # verbatim (Kierkegaard's orthography: "Kjerlighed", "Msk", "fE").
    #
    # Annotations: "entry" (the journal/notebook/papers entry number — the
    # SKS citation NB36:11), "date" (the entry's or letter's date verbatim,
    # YYYYMMDD with 00 for unknown parts; "date_not_after" when given),
    # "pap" (the Papirer reference, "XI2A250" — the older edition's
    # citation, from <milestone edRef="#Pap.">), "letter" (the SKS letter
    # number), "from"/"to" (the letter's correspDesc names), "dedication",
    # "section", "type", "place".
    #
    # Language: no xml:lang marks the Danish; 43 <foreign xml:lang="de">
    # and the many Latin, Greek (90 files hold Greek letters), German and
    # French quotations are not tagged by language — the "#lat" rendition
    # is the Latin HAND/typeface, not the language. Every passage is da;
    # the quotations stay da (declared coarse).
    #
    # == Mined axes
    #
    # - Group (→ kind, config/kind_map.yml metadata sks_group): by the
    #   edition's directory ids — journal (aa–kk, nb, nb2–nb36), notebook
    #   (not1–not15), papers (p<n>, SKS 27), letters (b<n>, SKS 28),
    #   dedications (ded), work (everything else: the published and the
    #   posthumous works, SKS 1–16).
    # - Date: a work's first publication, sourceDesc <bibl><date @when>
    #   ("1843-02-20" — upstream added it from the title table); every other
    #   group by the envelope of its own dated entries and letters
    #   (dateline/correspDesc @when and @notAfter), years outside
    #   Kierkegaard's life (1813–1855) treated as upstream slips and kept
    #   raw only ("date_rejected": EE's notAfter 19390721, NB2's 18740000,
    #   NB15's 18000000); a group with neither falls back to the header
    #   date, then the title table. The class is left unset: these are the
    #   texts' own typed dates, never an author-life envelope.
    # - Title table: title_en, pseudonym (Victor Eremita, Johannes
    #   Climacus, Anti-Climacus …), toc_date/toc_date_to raw.
    # - Header: short title, SKS volume, editors, the authority and year,
    #   the witnesses, the periodical a newspaper article appeared in.
    # - Places: placeName tags are mentions inside the text; no file names a
    #   place of writing as data — unplaced (postures).
    #
    # == Reconciliation (whole-tree dry parse of the pinned clone, 2026-12-08)
    #
    # master 27a6b11 (2023-03-09): 860 .xml under data/v1.9 (140.9 MB; the
    # 861st, utilities/rendition.xml, is tooling outside data/, and
    # data/samplefile is the bag's "Hello Bag!" placeholder) = 211 documents
    # + 649 skipped by rule (213 capabilities + 211 kom + 209 txr + 13
    # introductions + toc + teidoc + dok/txt.xml), 0 unrecognized. The 211
    # parse to 44,242 passages, 0 errors: 87 works, 46 journals, 15
    # notebooks, 48 loose-paper groups, 14 letter groups, the dedications;
    # 39,251 paragraphs/lines, 2,649 notes, 919 table rows, 601 heads, the
    # rest closers, openers, trailers, signatures, salutes, datelines. Every
    # text node of every body lands in a passage or a by-rule exclusion (no
    # unreached text); no page number recurs in a file (no "~n" tail); 3
    # passages precede any SKS page break (tail "0."). Dated: 87 works by
    # first publication, 110 by their entries, 14 by their letters — all
    # 211; 3 upstream slips rejected (EE, NB2, NB15). 23 works carry a
    # pseudonym from the title table.
    class Sks < Nabu::Adapter
      SLUG = "sks"
      REPO_URL = "https://github.com/kb-dk/SKS_tei"
      DATA_DIR = "data"
      EDITION = "v1.9"
      ROOT = "#{DATA_DIR}/#{EDITION}".freeze
      TOC = "ATTIC/toc.xml"
      URN_PREFIX = "urn:nabu:sks:"
      LANGUAGE = "da"
      AUTHOR = "Søren Kierkegaard"
      LIFE = (1813..1855)

      # Files that are never documents, by their path under data/v1.9.
      SKIPPED_PATHS = {
        TOC => "the edition's title table (an HTML page): read for the English titles, pseudonyms and " \
               "dates, never a document",
        "red/teidoc.xml" => "the edition's encoding documentation, not a text",
        "dok/txt.xml" => "the editors' register of the biographical documents (descriptions and archive " \
                         "references; the documents are PDF facsimiles), not Kierkegaard's text"
      }.freeze
      # Per-directory files that are never documents, by name.
      SKIPPED_NAMES = {
        /\Acapabilities\.xml\z/ => "the directory's file manifest, not a text",
        /\Akom\.xml\z/ => "the editors' commentary (Tekstkommentarer): modern scholarship, not Kierkegaard's text",
        /\Atxr\.xml\z/ => "the editors' textual account (Tekstredegørelse): modern scholarship, not " \
                          "Kierkegaard's text",
        /\Aint_\d+\.xml\z/ => "an editors' introduction (Indledning): modern scholarship, not Kierkegaard's text"
      }.freeze
      TEXT_FILE = "txt.xml"

      GROUPS = [
        [/\A(?:aa|bb|cc|dd|ee|ff|gg|hh|jj|kk|nb\d*)\z/, "journal"],
        [/\Anot\d+\z/, "notebook"],
        [/\Ap\d+\z/, "papers"],
        [/\Ab\d+\z/, "letters"],
        [/\Aded\z/, "dedications"]
      ].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Søren Kierkegaards Skrifter — Kierkegaard's writings in the SKS edition (TEI)",
        license: "CC0 1.0 Universal — the repository's LICENSE file (github.com/kb-dk/SKS_tei); the TEI " \
                 "headers' \"copyright\" notice is the print edition's, superseded by the CC0 release",
        license_class: "open",
        upstream_url: REPO_URL,
        parser_family: "sks-tei",
        credit: "Søren Kierkegaards Skrifter, Søren Kierkegaard Forskningscenteret; TEI release by Det Kgl. " \
                "Bibliotek (the Royal Danish Library), https://github.com/kb-dk/SKS_tei"
      )

      Census = Data.define(:refs, :skipped, :unrecognized)

      def self.manifest = MANIFEST

      # #parse re-reads only its own file plus the small title table.
      def self.parallel_parse? = true

      # The group of an edition directory id (class note).
      def self.group(dir)
        GROUPS.find { |pattern, _| pattern.match?(dir) }&.last || "work"
      end

      # The year of a @when / @notAfter value ("18540000", "1842-05",
      # "1845") when it falls in Kierkegaard's life; nil otherwise.
      def self.life_year(value)
        match = /\A(\d{4})/.match(value.to_s)
        year = match && Integer(match[1], 10)
        year if year && LIFE.cover?(year)
      end

      # Whitespace runs collapsed to one space, stripped ("" for nil).
      def self.collapse(text)
        text.to_s.gsub(/\s+/, " ").strip
      end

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
        raise ParseError, "#{document_ref.path}: no TEI text" if text.nil?

        header = Header.new(xml)
        passages = Body.new(text, letters: header.letters).passages
        raise ParseError, "#{document_ref.path}: no text block in the TEI text" if passages.empty?

        build_document(document_ref, header, passages)
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force)
      end

      # The title table's rows: directory id → {title_en, pseudonym, toc_date, toc_date_to}.
      def self.toc_rows(html)
        Nokogiri::HTML(html).xpath("//tr[count(td) = 11]").each_with_object({}) do |tr, rows|
          cells = tr.xpath("td")
          cells[6].xpath(".//span").each(&:remove)
          key = collapse(cells[3].text).downcase
          next if key.empty? || key.include?("#")

          rows[key] = { "title_en" => collapse(cells[5].text), "pseudonym" => collapse(cells[6].text),
                        "toc_date" => collapse(cells[8].text), "toc_date_to" => collapse(cells[10].text) }
                      .reject { |_, value| value.empty? }
        end
      end

      private

      # Seam for tests (the house local-git pattern).
      def repo_url = REPO_URL

      # -- the census ----------------------------------------------------------

      def census(workdir)
        data = File.join(workdir, DATA_DIR)
        return Census.new(refs: [], skipped: {}, unrecognized: []) unless File.directory?(data)

        # Only directories are editions; a plain file beside them (the bag's
        # "Hello Bag!" samplefile) is never walked.
        unrecognized = Dir.children(data).sort
                          .select { |name| name != EDITION && File.directory?(File.join(data, name)) }
                          .map { |name| "#{DATA_DIR}/#{name}: unrecognized edition directory" }
        root = File.join(workdir, ROOT)
        toc = toc(root)
        refs = []
        skipped = {}
        Dir.glob("**/*.xml", base: root).sort.each do |rel|
          classify(rel, root, toc, refs, skipped, unrecognized)
        end
        Census.new(refs: refs, skipped: skipped, unrecognized: unrecognized.sort)
      end

      def classify(rel, root, toc, refs, skipped, unrecognized)
        label = "#{ROOT}/#{rel}"
        dir, name, extra = rel.split("/")
        if (why = SKIPPED_PATHS[rel])
          skipped[label] = why
        elsif extra.nil? && name && (rule = SKIPPED_NAMES.find { |pattern, _| pattern.match?(name) })
          skipped[label] = rule.last
        elsif extra.nil? && name == TEXT_FILE
          refs << ref(File.join(root, rel), dir, toc.fetch(dir, {}))
        else
          unrecognized << "#{label}: unrecognized file"
        end
      end

      def toc(root)
        path = File.join(root, TOC)
        File.file?(path) ? self.class.toc_rows(SourceRead.utf8_file(path, label: "#{SLUG} toc")) : {}
      end

      def ref(path, dir, row)
        Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{dir}", path: File.expand_path(path),
                              metadata: { "sks_id" => dir, "sks_group" => self.class.group(dir) }.merge(row))
      end

      # -- the document ----------------------------------------------------------

      def build_document(document_ref, header, passages)
        document = Nabu::Document.new(urn: document_ref.id, language: LANGUAGE,
                                      title: header.title, canonical_path: document_ref.path,
                                      metadata: document_metadata(document_ref.metadata, header, passages))
        passages.each_with_index do |passage, sequence|
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{passage[:tail]}", language: LANGUAGE,
                                        text: SourceRead.nfc(passage[:text], language: LANGUAGE, source: SLUG),
                                        annotations: passage[:annotations], sequence: sequence)
        end
        document
      end

      def document_metadata(info, header, passages)
        metadata = info.merge(header.metadata)
        metadata["date"], rejected = date(info, header, passages)
        metadata["date_rejected"] = rejected
        metadata.reject { |_, value| value.nil? || value == "" || value == [] || value == {} }
      end

      # [date hash, rejected raw values] per the class note's precedence.
      def date(info, header, passages)
        published = header.first_published
        if info["sks_group"] == "work" && (year = self.class.life_year(published))
          return [{ "not_before" => year, "not_after" => year, "raw" => "first published #{published}" }, []]
        end

        values = header.dated_values + passages.filter_map { |passage| passage[:dated] }.flatten
        years, rejected = values.uniq.partition { |value| self.class.life_year(value) }
        years = years.map { |value| self.class.life_year(value) }
        return [envelope(years, info["sks_group"]), rejected] unless years.empty?

        [fallback_date(published, info), rejected]
      end

      def envelope(years, group)
        first, last = years.minmax
        noun = group == "letters" ? "letters" : "entries"
        span = first == last ? first.to_s : "#{first}–#{last}"
        { "not_before" => first, "not_after" => last, "raw" => "#{noun} #{span}" }
      end

      def fallback_date(published, info)
        if (year = self.class.life_year(published))
          return { "not_before" => year, "not_after" => year, "raw" => "header date #{published}" }
        end

        first = self.class.life_year(info["toc_date"])
        return nil unless first

        last = self.class.life_year(info["toc_date_to"]) || first
        { "not_before" => first, "not_after" => [first, last].max,
          "raw" => ["title table #{info['toc_date']}", info["toc_date_to"]].compact.join(" – ") }
      end

      # The teiHeader fields the document carries.
      class Header
        def initialize(xml)
          @xml = xml
        end

        def work_title = value("//titleStmt/title[not(@level) and not(@type)]")

        def title
          [AUTHOR, work_title].reject(&:empty?).join(", ")
        end

        def first_published = @xml.at_xpath("//sourceDesc/bibl/date")&.[]("when").to_s

        # Every @when/@notAfter of the letters' correspDesc.
        def dated_values
          dates = @xml.xpath("//profileDesc/correspDesc//date")
          dates.flat_map { |date| [date["when"], date["notAfter"]] }.compact.reject(&:empty?)
        end

        # The letters' correspDesc by id: from, to, date.
        def letters
          @xml.xpath("//profileDesc/correspDesc[@id]").to_h do |desc|
            [desc["id"], { "from" => value_in(desc, "correspAction[@type='sent']/name"),
                           "to" => value_in(desc, "correspAction[@type='received']/name"),
                           "date" => desc.at_xpath("correspAction[@type='sent']/date")&.[]("when") }]
          end
        end

        def metadata
          {
            "author" => value("//titleStmt/author/name"), "work_title" => work_title,
            "short_title" => value("//titleStmt/title[@type='short']"),
            "published_in" => value("//titleStmt/title[@level='j']"),
            "sks_volume" => value("//seriesStmt/biblScope[@unit='volume']"),
            "authority" => value("//publicationStmt/authority"),
            "editors" => editors, "witnesses" => values("//sourceDesc//witness"),
            "first_published" => first_published
          }
        end

        private

        def editors
          (values("//titleStmt/editor/name") +
            values("//titleStmt/respStmt[resp='udgivet af']/name")).uniq
        end

        def value(path) = Sks.collapse(@xml.at_xpath(path)&.text)

        def value_in(node, path) = Sks.collapse(node.at_xpath(path)&.text)

        def values(path)
          @xml.xpath(path).map { |node| Sks.collapse(node.text) }.reject(&:empty?)
        end
      end

      # The text blocks with their page tails (class note).
      class Body
        BLOCKS = %w[p l head trailer opener closer salute signed dateline byline docDate item row].freeze
        # Elements that never mint text: images and their captions, gaps,
        # the apparatus' variants and witness notes, struck text, pointers.
        SKIPPED = %w[figure gap rdg rdgGrp witDetail del ptr].freeze
        # Empty navigation heads carrying their label in @n.
        NAV_HEADS = %w[topText letterHeader workHeader workTitle].freeze
        SECTION_HEADS = %w[topText workTitle].freeze
        # <choice>: the child that is the reading, in preference order.
        READINGS = %w[abbr reg corr sic orig expan].freeze
        SKS = "#SKS"
        PAP = "#Pap."

        def initialize(text, letters:)
          @text = text
          @letters = letters
          @page = "0"
          @page_seen = Hash.new(0)
          @ordinal = Hash.new(0)
          @section = nil
          @pap = nil
          @passages = []
        end

        def passages
          walk(@text, {})
          @passages
        end

        private

        def walk(node, context)
          node.element_children.each do |child|
            case child.name
            when "pb" then turn_page(child)
            when "milestone" then mark(child)
            when "note" then emit(child, context.merge(type: "note", place: child["place"]))
            when *SKIPPED then skip(child)
            when "head" then head(child, context)
            when "div" then walk(child, descend(child, context))
            else
              BLOCKS.include?(child.name) ? emit(child, context) : walk(child, context)
            end
          end
        end

        def head(node, context)
          type = node["type"].to_s
          return emit(node, context) unless NAV_HEADS.include?(type)

          @section = Sks.collapse(node["n"]) if SECTION_HEADS.include?(type)
        end

        # A div's own <dateline><date> dates what it holds (the journal
        # entries, the dedications' works); entries, letters and
        # dedications carry their numbers.
        def descend(div, context)
          if (when_ = dateline(div))
            context = context.merge(date: when_, date_not_after: dateline(div, "notAfter"))
          end
          case div["type"]
          when "entry"
            @pap = nil
            context.merge(entry: div["n"])
          when "letter" then context.merge(letter_context(div))
          when "dedication" then context.merge(dedication: div["n"])
          else context
          end
        end

        def dateline(div, attribute = "when")
          div.at_xpath("dateline/date")&.[](attribute)
        end

        def letter_context(div)
          info = @letters.fetch(div["corresp"].to_s.delete_prefix("#"), {})
          { letter: div["n"], from: info["from"], to: info["to"], date: info["date"] }.compact
        end

        # A skipped subtree still turns the SKS pages it holds.
        def skip(node)
          node.xpath(".//pb").each { |page_break| turn_page(page_break) }
        end

        def turn_page(page_break)
          return unless page_break["edRef"] == SKS

          number = Sks.collapse(page_break["n"])
          return if number.empty?

          @page_seen[number] += 1
          clean = number.gsub(/\s+/, "_").tr(":", "_")
          @page = @page_seen[number] == 1 ? clean : "#{clean}~#{@page_seen[number]}"
        end

        def mark(milestone)
          @pap = Sks.collapse(milestone["n"]) if milestone["edRef"] == PAP
        end

        # One block → its passage (when it has text), then its inner page
        # turns, Papirer marks and notes in document order.
        def emit(node, context)
          events = []
          buffer = +""
          collect(node, buffer, events, row: node.name == "row")
          text = Sks.collapse(buffer)
          record(node, text, context) unless text.empty?
          events.each do |event|
            case event.name
            when "pb" then turn_page(event)
            when "milestone" then mark(event)
            else emit(event, context.merge(type: "note", place: event["place"]))
            end
          end
        end

        def record(node, text, context)
          @ordinal[@page] += 1
          annotations = {
            "entry" => context[:entry], "letter" => context[:letter], "from" => context[:from],
            "to" => context[:to], "dedication" => context[:dedication], "date" => context[:date],
            "date_not_after" => context[:date_not_after], "pap" => @pap, "section" => @section,
            "type" => context[:type] || (%w[p l].include?(node.name) ? nil : node.name), "place" => context[:place]
          }
          dated = [context[:date], context[:date_not_after]].compact.reject(&:empty?)
          @passages << { tail: "#{@page}.#{@ordinal[@page]}", text: text, dated: dated,
                         annotations: annotations.reject { |_, value| value.nil? || value == "" } }
        end

        # The block's reading text into +buffer+; its notes, SKS page breaks
        # and Papirer marks into +events+ — or applied at once while the
        # buffer is still blank (they precede the block's first word).
        def collect(node, buffer, events, row: false)
          node.children.each do |child|
            if child.text? || child.cdata?
              buffer << child.text
            elsif child.element?
              inline(child, buffer, events, row)
            end
          end
        end

        def inline(child, buffer, events, row)
          case child.name
          when "note" then events << child
          when "pb", "milestone" then boundary(child, buffer, events)
          when "lb" then buffer << " "
          when "seg" then child["type"] == "refMarker" ? nil : collect(child, buffer, events)
          when *SKIPPED then events.concat(child.xpath(".//pb[@edRef='#{SKS}']").to_a)
          when "app" then reading(child.xpath("lem"), child, buffer, events)
          when "choice" then reading([READINGS.lazy.filter_map { |name| child.at_xpath(name) }.first].compact,
                                     child, buffer, events)
          else
            buffer << " | " if row && child.name == "cell" && !Sks.collapse(buffer).empty?
            buffer << " " if child.name == "l"
            collect(child, buffer, events)
          end
        end

        def boundary(child, buffer, events)
          if Sks.collapse(buffer).empty?
            child.name == "pb" ? turn_page(child) : mark(child)
          else
            events << child
          end
        end

        # The chosen readings' text; page breaks in the alternatives still turn.
        def reading(chosen, parent, buffer, events)
          chosen.each { |node| collect(node, buffer, events) }
          parent.element_children.each do |alternative|
            next if chosen.include?(alternative)

            events.concat(alternative.xpath("descendant-or-self::pb[@edRef='#{SKS}']").to_a)
          end
        end
      end
    end
  end
end
