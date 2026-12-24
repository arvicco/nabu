# frozen_string_literal: true

module Nabu
  module Adapters
    # The freem-tsv family: the token-per-line TSV of the FreEM LPM corpora
    # (github.com/FreEM-corpora/FreEMlpm). Two column schemes share one
    # reader:
    #
    # - :cattex (cornMol, presto_gold, setaf, Gallicorpora) — form, lemma,
    #   POS (the CATTEX tagset: NOMcom, VERcjg, PONfrt …), morphology
    #   ("NOMB.=s|GENRE=f", "MORPH=empty" for none). The files carry no
    #   sentence ids or blank lines: a sentence closes after a run of strong
    #   punctuation (POS PONfrt: . ? ! … ¶), provided it already holds a
    #   word — a leading pilcrow or ellipsis opens the next sentence instead
    #   of standing alone. A trailing run without strong punctuation is a
    #   sentence too. Gallicorpora's rows end in CRLF; the CR is dropped.
    # - :presto (presto_max) — form, lemma, POS (Presto's tagset: Nc, Vvc,
    #   Fs …), four named-entity columns (BIO coarse type "B-pers", fine type
    #   "B-pers.ind", component "B-comp.name", nested type) and a Wikidata
    #   id ("Q1402", "_" for none). Upstream separates sentences by a blank
    #   line — that block IS the passage. A few rows carry one column fewer
    #   or more; the first three columns are always form, lemma, POS.
    #
    # Header rows ("form\tlemma\tPOS…") are skipped wherever they stand.
    #
    # == Tokens
    #
    # {"form", "lemma", "pos", "msd"} — "msd" only for a CATTEX morphology
    # that says something (MORPH=empty is no claim; the decoder seam
    # Query::MorphFacets reads it). A lemma that is one of upstream's
    # placeholders ("@card" a number, "@latin" a Latin word, "@greek" …)
    # is no lemma: it rides as "lemma_tag", and the token mints no lemma
    # row. An empty or "_" lemma likewise.
    #
    # == Entities (presto only)
    #
    # One record per span of the coarse BIO column: a row whose tag opens
    # with B (upstream writes "B-" and, as a slip, "BI-") or an I- row whose
    # type differs from the open span starts a span; I- rows of the same
    # type continue it. Record: type (the coarse type, "pers"/"loc"/"org"…),
    # subtype (the fine type of the span's first row, "pers.ind"), text (the
    # span's forms, joined like the text), key (the span's lemmas, the
    # normalized name: "Jean de Flores" for "Jehan de Flores") and identity
    # (the first Wikidata id the span carries). Spans never cross a
    # sentence. The component and nested columns are not projected.
    #
    # == The reading text
    #
    # Forms joined by single spaces, French typography otherwise: no space
    # before , . … ) ] or a clitic opening with a hyphen ("-il"), none after
    # ( [ or an elided form ending in an apostrophe ("j'", "qu’"); a bare
    # hyphen token joins both neighbours ("Belles - Lettres" →
    # "Belles-Lettres"); ; : ! ? keep the French space before them.
    class FreemTsvParser
      Sentence = Data.define(:text, :tokens, :entities)

      SCHEMES = %i[cattex presto].freeze
      STRONG = "PONfrt"
      PUNCTUATION_POS = /\A(?:PON|F)/
      HEADER = /\Aform\tlemma\tPOS(?:\t|\z)/
      NO_LEMMA = ["", "_"].freeze
      NO_MORPHOLOGY = ["", "_", "MORPH=empty"].freeze
      NO_SPACE_BEFORE = /\A(?:[,.…)\]]+|-.+)\z/
      NO_SPACE_AFTER = /[(\['’]\z/
      HYPHEN = "-"
      BEGIN_TAG = /\ABI?-(.+)\z/
      INSIDE_TAG = /\AI-(.+)\z/
      ENTITY_TYPE = 3
      ENTITY_SUBTYPE = 4
      ENTITY_ID = 7
      QID = /\AQ\d+\z/

      # The sentences of +text+ (UTF-8 rows of one document) under +scheme+.
      def sentences(text, scheme:)
        raise ArgumentError, "unknown scheme #{scheme.inspect}" unless SCHEMES.include?(scheme)

        rows = []
        out = []
        text.each_line do |line|
          line = line.chomp.delete_suffix("\r")
          if line.strip.empty?
            flush(rows, out, scheme) if scheme == :presto
            next
          end
          next if HEADER.match?(line)

          fields = line.split("\t", -1)
          rows << fields
          close_cattex(rows, out) if scheme == :cattex
        end
        flush(rows, out, scheme)
        out
      end

      # Forms → the reading text (class note).
      def detokenize(forms)
        text = +""
        glue = false
        forms.each do |form|
          hyphen = form == HYPHEN && !text.empty?
          joined = text.empty? || hyphen || glue || NO_SPACE_BEFORE.match?(form) || NO_SPACE_AFTER.match?(text)
          text << " " unless joined
          text << form
          glue = hyphen
        end
        text
      end

      private

      # A CATTEX sentence closes after its strong-punctuation run, once it
      # holds a word: the run is complete when the row just read is not
      # strong but the one before it was — so the close happens one row
      # late, and the row just read opens the next sentence.
      def close_cattex(rows, out)
        return if rows.size < 2

        last = rows[-1]
        previous = rows[-2]
        return unless strong?(previous) && !strong?(last)
        return unless rows[0...-1].any? { |row| !punctuation?(row) }

        carried = rows.pop
        flush(rows, out, :cattex)
        rows << carried
      end

      def strong?(row) = row[2].to_s.strip == STRONG
      def punctuation?(row) = PUNCTUATION_POS.match?(row[2].to_s.strip)

      def flush(rows, out, scheme)
        return if rows.empty?

        forms = rows.map { |row| Normalize.nfc(row[0].to_s.strip) }
        tokens = rows.each_with_index.map { |row, index| token(row, forms[index], scheme) }
        entities = scheme == :presto ? entities(rows, forms) : []
        text = detokenize(forms.reject(&:empty?))
        out << Sentence.new(text: text, tokens: tokens, entities: entities) unless text.empty?
        rows.clear
      end

      def token(row, form, scheme)
        token = { "form" => form }
        lemma = Normalize.nfc(row[1].to_s.strip)
        if lemma.start_with?("@")
          token["lemma_tag"] = lemma
        elsif !NO_LEMMA.include?(lemma)
          token["lemma"] = lemma
        end
        pos = row[2].to_s.strip
        token["pos"] = pos unless pos.empty?
        if scheme == :cattex
          msd = row[3].to_s.strip
          token["msd"] = msd unless NO_MORPHOLOGY.include?(msd)
        end
        token
      end

      def entities(rows, forms)
        spans = []
        open = nil
        rows.each_with_index do |row, index|
          tag = row[ENTITY_TYPE].to_s.strip
          if (match = BEGIN_TAG.match(tag)) || ((match = INSIDE_TAG.match(tag)) && open&.fetch(:type) != match[1])
            open = { type: match[1], subtype: row[ENTITY_SUBTYPE].to_s.strip.sub(/\A(?:B|BI|I)-/, ""), rows: [] }
            spans << open
          elsif !INSIDE_TAG.match?(tag)
            open = nil
            next
          end
          open[:rows] << index
        end
        spans.map { |span| entity(span, rows, forms) }
      end

      def entity(span, rows, forms)
        lemmas = span[:rows].map { |index| Normalize.nfc(rows[index][1].to_s.strip) }
        identity = span[:rows].map { |index| rows[index][ENTITY_ID].to_s.strip }.find { |id| QID.match?(id) }
        { "type" => span[:type], "subtype" => (span[:subtype] unless span[:subtype].empty?),
          "text" => detokenize(span[:rows].map { |index| forms[index] }),
          "key" => detokenize(lemmas.reject { |lemma| lemma.start_with?("@") || NO_LEMMA.include?(lemma) }),
          "identity" => identity }.compact.reject { |_key, value| value.empty? }
      end
    end
  end
end
