# frozen_string_literal: true

require_relative "../normalize"
require_relative "source_read"

module Nabu
  module Adapters
    # Streaming parser for running `form/TAG` text with `<utt>` sentence
    # boundaries (the `slash-pos` family) — the plain-text output of
    # Marieke Meelen's Middle Welsh tagger as the Marburg deposit of Oxford,
    # Jesus College MS 119 ships it (doi:10.17192/fdr/2.2). Censused over
    # all 16 deposit files, 2026-12-24:
    #
    #   tokens     whitespace-separated, 70,959 in all: 62,254 `form/TAG`,
    #              8,703 `form//TAG` (a doubled slash upstream's readme does
    #              not explain), 414 opening with `#` — the readme: "Some
    #              emendations were made following editions of the texts or
    #              parallel readings from other manuscripts, they are marked
    #              with #"; tags are Meelen's expanded Penn set (N, VBD-3SG,
    #              P-3SGM, PUNC …; Meelen 2016: 328–330).
    #   `<utt>`    the sentence boundary, normally closing its line — but a
    #              sentence may run across a line break (Beuno 218–219,
    #              three Lucidar lines), so the token stream, not the line,
    #              is segmented.
    #   dirt       one `<utt` missing its `>` (Beuno 232) — still a
    #              boundary; one tag-less token (`#dywedir`, Lucidar 689) —
    #              a form-only token, never an invented tag; nine U+0004
    #              bytes before a word (Beuno, Credo, Trindod), dropped from
    #              form and text; CRLF, LF and mixed line ends.
    #
    # == Passage minting
    #
    # - One passage per non-empty <utt> block, urn "<document-urn>:utt-<n>"
    #   (1-based among the minted blocks); a trailing block after the last
    #   <utt> mints too.
    # - text = the forms joined with " " — the transcription's own
    #   tokenization (the article `r` and punctuation stand apart); NFC.
    # - annotations = { "tokens" => [{"form", "pos"}, …] }; a `#` token
    #   adds "emended" => true; a token whose upstream spelling is not
    #   `[#]form/TAG` (the doubled slash, a control byte) keeps it verbatim
    #   as "raw". No lemma exists in the deposit: no "lemma" key is minted.
    class SlashPosParser
      BOUNDARY = /\A<utt>?\z/
      TOKEN = %r{\A(?<form>.+?)(?<sep>//?)(?<pos>[^/]+)\z}
      CONTROL = /[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/

      def parse(source, urn:, language:, title: nil, canonical_path: nil, metadata: {})
        document = Nabu::Document.new(
          urn: urn, language: language, title: title, metadata: metadata,
          canonical_path: canonical_path || source.to_s
        )
        blocks(source).each_with_index do |block, index|
          document << build_passage(block, document_urn: urn, language: language, block_no: index + 1)
        end
        raise Nabu::ParseError, "#{source}: no form/TAG tokens found" if document.empty?

        document
      end

      private

      def blocks(source)
        blocks = [[]]
        read_lines(source) do |line|
          line.split(/\s+/).each do |raw|
            next if raw.empty?

            if raw.match?(BOUNDARY)
              blocks << []
            else
              token = split_token(raw)
              blocks.last << token if token
            end
          end
        end
        blocks.reject(&:empty?)
      end

      # A String is always a path (the ConlluParser rule), read through the
      # encoding belt (invalid bytes quarantine the document).
      def read_lines(source, &)
        if source.is_a?(String)
          SourceRead.utf8_lines(source, label: "slash-pos", &)
        else
          source.each_line(&)
        end
      end

      def split_token(raw)
        clean = raw.gsub(CONTROL, "")
        emended = clean.start_with?("#")
        body = emended ? clean.delete_prefix("#") : clean
        return nil if body.empty?

        match = body.match(TOKEN)
        token = match ? { "form" => match[:form], "pos" => match[:pos] } : { "form" => body }
        token["emended"] = true if emended
        plain = "#{'#' if emended}#{token['form']}#{"/#{token['pos']}" if token.key?('pos')}"
        token["raw"] = raw unless raw == plain
        token
      end

      def build_passage(tokens, document_urn:, language:, block_no:)
        Nabu::Passage.new(
          urn: "#{document_urn}:utt-#{block_no}",
          language: language,
          text: Nabu::Normalize.nfc(tokens.map { |token| token["form"] }.join(" ")),
          annotations: { "tokens" => tokens },
          sequence: block_no - 1
        )
      end
    end
  end
end
