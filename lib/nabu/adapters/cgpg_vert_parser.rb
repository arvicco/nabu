# frozen_string_literal: true

require_relative "source_read"
require_relative "../normalize"

module Nabu
  module Adapters
    # Parser for the cgpg-vert family (P153): the Sketch Engine vertical
    # files of the CGPG Patrologia Graeca deposit (Zenodo 19915273) — the
    # OCR of a Migne volume, lemmatized and POS-tagged by machine.
    #
    # == The format (censused over all 33 deposit files, 2026-11-02)
    #
    # CRLF lines (PG 123/124/126 are LF — read either way). One
    # <doc id="PG 101 - AI processed"> wrapper per file, then one block
    # per token:
    #
    #   <w id="PDF Page 14, Line 1 - word id 1">
    #   «Ἐπειδὴ<TAB>επειδη<TAB>ἐπειδή<TAB>επειδη<TAB>I+Conj
    #   </w>
    #
    # The five columns are the OCR surface (punctuation attached), a folded
    # (lowercased, accentless) copy of it, the lemma, a folded lemma, and
    # the POS. The id carries the token's position on the page IMAGE of the
    # scanned volume (PDF page, OCR line, running word id). It is not
    # well-formed XML (the form lines are bare), so this is a line reader,
    # not an XML parser — streaming, one file at a time.
    #
    # == Grain
    #
    # Passage = one PDF page (urn <doc-urn>:p<page>): the page is the only
    # citable unit the deposit has (no work, chapter or column markup —
    # Migne's column numbers are not in the files). Passage text = the
    # page's tokens, space-joined per OCR line, lines joined by "\n";
    # line-end word breaks stay split as OCR'd ("γεν" / "ναίαις").
    # Tokens ride the "tokens" annotation as {form, lemma, pos, line} —
    # the Indexer's lemma lane reads form + lemma. The folded columns are
    # recomputable and are not stored.
    #
    # == Quirks (kept honest, never repaired)
    #
    # - "∅" in an analysis column (unanalysed punctuation, »): the surface
    #   rides, the lemma/pos keys are left out — no "∅" lemma ever reaches
    #   the index.
    # - empty form column (2,229 tokens deposit-wide, "\t∅\t∅\t∅\t∅" or
    #   "\t\t∅\t∅\t∅"): nothing to show; counted as empty_form_tokens.
    # - a lone "#NOM?" line in place of the token row, its </w> missing (66
    #   deposit-wide) — a spreadsheet formula error upstream that ate the
    #   token: counted as lost_tokens.
    #
    # == Dialects: the Digital Matenagirk Hayots verticals (2026-12-13)
    #
    # The same GREgORI/Calfa pipeline produced the Classical Armenian
    # verticals of the matenagirk source (Zenodo 14841249) in the same
    # one-block-per-token, five-column shape. A Dialect names the three
    # places those files differ; DEFAULT is CGPG's, byte for byte:
    #
    # - token id: CGPG's "PDF Page P, Line L - word id N" vs Matenagirk's
    #   "ed. page E - PDF page P (word id N)", "N (ed. page E - word id N)"
    #   (paragraph-numbered letters) and "text T, chap. C, par. P (ed. page
    #   E - word id N)" (Mambre's homilies). +position+ maps an id to
    #   [page, line]; an id it does not know (nil) falls through to the
    #   token-row reader exactly as before (CGPG: a lost token). Upstream's
    #   <w> lines sometimes end in a stray TAB; the open tag allows it.
    # - the lemma column: CGPG's third column is the lemma and the fourth
    #   its folded copy; Matenagirk's third column is the segmented analysis
    #   ("զ@բան@ն" — preposition @ lemma @ article; "այր (արանց)" — the
    #   headword with its disambiguating form) and the fourth the bare
    #   lemma. +lemma_column+ picks the lemma; +analysis_column+ keeps the
    #   segmented analysis as "analysis" where it differs from the lemma.
    # - a one-column row: CGPG's "#NOM?" (a lost token) vs Matenagirk's
    #   bare apparatus words ("(var.", the edition's variant marker,
    #   unanalysed): +bare_forms+ keeps such a row as a form-only token.
    #
    # +line_key+ names the line grouping on the token ("line" for CGPG's OCR
    # line; "section" for Matenagirk's paragraph labels, which group a
    # page's tokens by upstream section in the page text).
    #
    # == Two reads
    #
    # #parse mints the whole volume as one document (the volume grain);
    # #pages returns the same pages as values — text, tokens and a PER-PAGE
    # loss census — for the work carve, which takes a set of pages out of
    # a volume (Cgpg's carve plan) and must sum only its own losses.
    class CgpgVertParser
      DOC_OPEN = /\A<doc id="([^"]*)">\s*\z/
      W_OPEN = /\A<w id="([^"]*)">\s*\z/
      CGPG_ID = /\APDF Page (\d+), Line (\d+) - word id (\d+)\z/
      NO_ANALYSIS = "∅"

      # How one producer's verticals differ (see "Dialects" above).
      Dialect = Data.define(:label, :position, :lemma_column, :analysis_column, :bare_forms, :line_key)

      DEFAULT = Dialect.new(
        label: "cgpg",
        position: lambda { |id|
          match = id.match(CGPG_ID) or next nil
          [Integer(match[1], 10), Integer(match[2], 10)]
        },
        lemma_column: 2, analysis_column: nil, bare_forms: false, line_key: "line"
      )

      # One PDF page: its text (tokens space-joined per OCR line, lines
      # "\n"-joined), its tokens, and the tokens upstream lost on it.
      Page = Data.define(:number, :text, :tokens, :empty_form_tokens, :lost_tokens)

      # A volume file's pages in file order (page number → Page), and the
      # whole file's loss totals (a page whose every token was lost has no
      # Page, but its losses still count here).
      Volume = Data.define(:doc_id, :pages, :empty_form_tokens, :lost_tokens)

      def initialize(dialect: DEFAULT)
        @dialect = dialect
      end

      def parse(path, urn:, language:, title:, metadata: {})
        volume = pages(path)
        document = Nabu::Document.new(
          urn: urn, language: language, canonical_path: path, title: title,
          metadata: metadata.merge(
            "doc_id" => volume.doc_id,
            "empty_form_tokens" => volume.empty_form_tokens,
            "lost_tokens" => volume.lost_tokens
          ).compact
        )
        volume.pages.each_value.with_index do |page, index|
          document << Nabu::Passage.new(
            urn: "#{urn}:p#{page.number}", language: language, sequence: index, text: page.text,
            annotations: { "pdf_page" => page.number, "tokens" => page.tokens }
          )
        end
        document
      end

      # The volume's pages as values; a file with no tokens is a ParseError.
      def pages(path)
        state = read(path)
        raise ParseError, "#{path}: no tokens" if state[:pages].empty?

        pages = state[:pages].to_h do |number, lines|
          losses = state[:losses].fetch(number, [0, 0])
          text = lines.values.map { |tokens| tokens.map { |t| t["form"] }.join(" ") }.join("\n")
          [number, Page.new(number: number, text: text, tokens: lines.values.flatten,
                            empty_form_tokens: losses[0], lost_tokens: losses[1])]
        end
        Volume.new(doc_id: state[:doc_id], pages: pages,
                   empty_form_tokens: state[:losses].each_value.sum(&:first),
                   lost_tokens: state[:losses].each_value.sum(&:last))
      end

      private

      def read(path)
        state = { doc_id: nil, pages: {}, losses: {}, position: nil }
        SourceRead.utf8_file(path, label: @dialect.label).each_line(chomp: true) { |line| step(state, line, path) }
        state
      end

      def step(state, line, path)
        if (position = token_position(line))
          state[:position] = position
        elsif (match = line.match(DOC_OPEN))
          raise ParseError, "#{path}: a second <doc> element (#{match[1]})" if state[:doc_id]

          state[:doc_id] = match[1]
        elsif !line.empty? && !line.start_with?("</")
          token_row(state, line, path)
        end
      end

      def token_position(line)
        match = line.match(W_OPEN) or return nil
        @dialect.position.call(match[1])
      end

      def token_row(state, line, path)
        columns = line.split("\t", -1)
        raise ParseError, "#{path}: a token row outside any <w> block" if state[:position].nil?

        page, line_no = state[:position]
        losses = state[:losses][page] ||= [0, 0]
        return losses[1] += 1 unless columns.size == 5 || bare_form?(columns)
        return losses[0] += 1 if columns[0].empty?

        lines = state[:pages][page] ||= {}
        (lines[line_no] ||= []) << token(columns, line_no)
      end

      def bare_form?(columns)
        @dialect.bare_forms && columns.size == 1 && !columns[0].strip.empty?
      end

      def token(columns, line_no)
        lemma = analysis(columns[@dialect.lemma_column].to_s)
        segmented = @dialect.analysis_column && analysis(columns[@dialect.analysis_column].to_s)
        { "form" => Normalize.nfc(columns[0]), "lemma" => lemma && Normalize.nfc(lemma),
          "analysis" => (Normalize.nfc(segmented) if segmented && segmented != lemma),
          "pos" => analysis(columns[4].to_s), @dialect.line_key => line_no }.compact
      end

      def analysis(value)
        value unless value.empty? || value == NO_ANALYSIS
      end
    end
  end
end
