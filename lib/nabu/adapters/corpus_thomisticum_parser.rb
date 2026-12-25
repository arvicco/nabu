# frozen_string_literal: true

require "nokogiri"

require_relative "../normalize"
require_relative "source_read"

module Nabu
  module Adapters
    # The works index of the Corpus Thomisticum (corpusthomisticum.org/
    # iopera.html) — the census of the `corpus-thomisticum-html` family.
    # Read 2026-12-25. One table, two link columns; ten sections, each an
    # <A NAME> anchor around a SPAN.uno heading (OPERA MAIORA, QUAESTIONES,
    # OPUSCULA, COMMENTARIA, COMMENTARIA BIBLICA, COLLATIONES ET SERMONES,
    # DOCUMENTA, OPERA PROBABILIA AUTHENTICITATE, OPERA DUBIA
    # AUTHENTICITATE, OPERA ALIQUA FALSE ADSCRIPTA THOMAE). Inside a
    # section a bare SPAN.uno is a group (a work in the opera maiora, a
    # genre elsewhere: "Opuscula philosophica", "Sermones", "Preces"),
    # SPAN.cuatro / SPAN.cinco a part or sub-work ("Prima pars", "Liber
    # 2", "Super Iob"), SPAN.seisn an attribution or note line ("Ignoti
    # Auctoris"). Every link sits in a SPAN.negra (the text as Thomas's in
    # its section) or SPAN.falsa (the site's red: a text by another hand
    # inside a work — continuations, insertions — or an editor's note, or
    # an outside scan).
    #
    # Grains: a text page of the site (taken); an editor's note ("Nota
    # editoris", modern prose, editor-note); a scan on archive.org or a
    # catalogue record (external); the Flash outline of a work under
    # flash/ (schema); the question index of the Lectura Romana
    # (question-index). A link the index lists twice is one entry.
    #
    # Authenticity, kept as the site states it: the three authenticity
    # sections give probable / dubious / spurious; a red text page in the
    # other sections is other-hand; the rest authentic. A page listed both
    # in an authenticity section and elsewhere takes the authenticity
    # section's verdict.
    class CorpusThomisticumIndex
      HOST = "https://www.corpusthomisticum.org/"
      AUTHENTICITY_SECTIONS = { "OP" => "probable", "OD" => "dubious", "OF" => "spurious" }.freeze
      NOTE_LABEL = "Nota editoris"
      QUESTION_INDEX_LABEL = "Index quaestionum"

      Entry = Data.define(:stem, :href, :label, :section, :group, :part, :note, :authenticity, :grain) do
        def taken? = grain == "text"
      end

      Census = Data.define(:taken, :rejected)

      def self.parse(html) = new.parse(html)

      def parse(html)
        doc = Nokogiri::HTML(latin1(html), nil, "UTF-8")
        entries = {}
        walk(doc) do |row|
          href = row.fetch(:href)
          entries[href] = merge(entries[href], row)
        end
        all = entries.values
        Census.new(taken: all.select(&:taken?), rejected: all.reject(&:taken?))
      end

      # The site's bytes are ISO-8859-1 (ASCII with entities in practice).
      def latin1(bytes)
        SourceRead.utf8(bytes, label: "corpus-thomisticum page")
      rescue Nabu::ParseError
        bytes.dup.force_encoding(Encoding::ISO_8859_1).encode(Encoding::UTF_8)
      end

      private

      def walk(doc)
        state = { section: nil, section_name: nil, group: nil, part: nil, note: nil }
        doc.css("td, th").each do |cell|
          anchor = cell.at_css("a[name]")
          if anchor&.at_css("span.uno")
            state.merge!(section: anchor["name"], section_name: clean(anchor.text), group: nil, part: nil, note: nil)
            next
          end
          span = cell.at_css("span")
          next if span.nil? || state[:section].nil?

          link = span.at_css("a[href]")
          next heading!(state, span) if link.nil?

          yield row(state, span, link)
        end
      end

      def heading!(state, span)
        text = clean(span.text)
        case span["class"]
        when "uno" then state.merge!(group: text, part: nil, note: nil)
        when "cuatro", "cinco" then state.merge!(part: text, note: nil)
        when "seisn" then state[:note] = text
        end
      end

      def row(state, span, link)
        href = link["href"].to_s.strip
        label = clean(link.text)
        { href: href, label: label, section: state[:section], section_name: state[:section_name],
          group: state[:group], part: state[:part], note: state[:note], red: span["class"] == "falsa",
          grain: grain(href, label) }
      end

      def grain(href, label)
        return "external" unless href.start_with?(HOST)
        return "schema" if href.include?("/flash/")
        return "editor-note" if label == NOTE_LABEL
        return "question-index" if label == QUESTION_INDEX_LABEL

        "text"
      end

      def merge(previous, row)
        authenticity = authenticity(row)
        if previous
          return previous unless AUTHENTICITY_SECTIONS.key?(row[:section])

          return previous.with(authenticity: authenticity)
        end
        Entry.new(stem: stem(row[:href]), href: row[:href], label: row[:label], section: row[:section_name],
                  group: row[:group], part: row[:part], note: row[:note], authenticity: authenticity,
                  grain: row[:grain])
      end

      def authenticity(row)
        AUTHENTICITY_SECTIONS.fetch(row[:section]) { row[:red] ? "other-hand" : "authentic" }
      end

      def stem(href)
        return nil unless href.start_with?(HOST)

        File.basename(href.delete_prefix(HOST), ".html")
      end

      def clean(text) = Nabu::Normalize.nfc(text.to_s.gsub(/[[:space:]]+/, " ").strip)
    end

    # One text page of the Corpus Thomisticum — the `corpus-thomisticum-html`
    # family. Read 2026-12-25 on the Summa theologiae (sth1001, sth1002),
    # the Physics commentary (cpy011), Peter of Auvergne's continuation of
    # the De caelo (xcm), "Adoro te devote" (pat), an Italian poem (xtv)
    # and the second book on the Sentences (snp2000):
    #
    #   DIV.uno ×2           the author in the genitive ("Sancti Thomae de
    #                        Aquino", "Petri de Alvernia", "Ignoti
    #                        Auctoris"), then the work's title
    #   DIV.dos              the page's part ("prima pars quaestio I")
    #   DIV.tres             an authenticity verdict when the site gives one
    #                        ("authenticitate probabilis")
    #   SPAN.tres            the edition statement ("Textum Leoninum Romae
    #                        1888 editum<BR>et automato translatum a Roberto
    #                        Busa SJ …")
    #   DIV.B … DIV.G        headings (Prima pars / Quaestio 1 / Articulus 2)
    #   <P TITLE="I q. 1 a. 2 co."><A NAME="28242"><SPAN CLASS="ref">[28242]
    #   Iª q. 1 a. 2 co. </SPAN></A>text…
    #                        one numbered paragraph: TITLE is the standard
    #                        citation, NAME the site-wide paragraph number
    #
    # Passage = one numbered paragraph, urn "<document>:<citation slug>"
    # (I.q.1.a.2.co; a repeated citation gets "#<paragraph number>"), text
    # the paragraph without its number and citation label, whitespace
    # collapsed, NFC. Annotations: ref (the citation verbatim), paragraph
    # (the site's number), page (the page's file stem).
    class CorpusThomisticumPageParser
      Header = Data.define(:author, :work, :part, :verdict, :edition)
      Paragraph = Data.define(:citation, :number, :text)

      def self.citation_slug(citation)
        Nabu::Normalize.nfc(citation.to_s).gsub(/[^\p{L}\p{N}]+/, ".").delete_prefix(".").delete_suffix(".")
      end

      def document(bytes)
        Nokogiri::HTML(CorpusThomisticumIndex.new.latin1(bytes), nil, "UTF-8")
      end

      def header(doc)
        uno = doc.css("div.uno").map { |div| clean(div.text) }
        verdict = doc.css("div.tres").map { |div| clean(div.text) }.find { |text| text.start_with?("authenticitate") }
        Header.new(author: uno[0], work: uno[1], part: present(clean(doc.at_css("div.dos")&.text)),
                   verdict: verdict, edition: edition(doc))
      end

      def paragraphs(doc)
        doc.css("p[title]").filter_map do |para|
          anchor = para.at_css("a[name]")
          next unless anchor && anchor["name"].to_s.match?(/\A\d+\z/)

          body = para.dup
          body.css("a[name]").each(&:remove)
          text = clean(body.text)
          next if text.empty?

          Paragraph.new(citation: clean(para["title"]), number: Integer(anchor["name"], 10), text: text)
        end
      end

      private

      def edition(doc)
        span = doc.css("span.tres").find { |node| node.text.include?("Textum") }
        return nil unless span

        present(clean(span.xpath(".//text()").map(&:text).join(" ")))
      end

      def present(text) = text.nil? || text.empty? ? nil : text

      def clean(text) = Nabu::Normalize.nfc(text.to_s.gsub(/[[:space:]]+/, " ").strip)
    end
  end
end
