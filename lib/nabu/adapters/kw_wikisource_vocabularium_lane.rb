# frozen_string_literal: true

require "json"
require_relative "../normalize"
require_relative "cornish_wikisource_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # kw-wikisource's declared secondary dictionary lane
    # (Adapter.dictionary_lane, the multi-shelf seam): the Vocabularium
    # Cornicum, the Latin–Old Cornish glossary of c. 1100 (London, BL
    # Cotton MS Vespasian A.xiv), as a dictionary shelf — slug
    # "vocabularium-cornicum", language oco. The library's first Old
    # Cornish dictionary entries.
    #
    # == What it reads
    #
    # No fetch of its own: the shelf is read from the page kw-wikisource
    # already holds, "Vocabularium Cornicum (Campanile edition)" (pageid
    # 8133), the word list in the alphabetical order of the manuscript's
    # Cornish spellings with Enrico Campanile's entry numbers. The lane
    # runs the very parser the text load runs (CornishWikisourceParser, the
    # page's :entries profile) over the same rendering, so entry n IS
    # passage n of the text document. The page stays one text document;
    # the shelf adds entries, never passages or documents, so the text is
    # counted once. The diplomatic transcription (pageid 391626) is the
    # manuscript's own running text and is not a word list; it stays text
    # only.
    #
    # == Entry shape
    #
    # - entry_id: the line's ordinal on the page (= the passage sequence;
    #   the page is pinned to its revid like every kw-wikisource page).
    #   Campanile's number is not unique — a word is listed under each
    #   Cornish spelling of a phrase ("a: in guan a scient" and "guan: …"
    #   are both 391) — so it rides annotations as "entry".
    # - headword: the Cornish form before the colon ("abarth" of "abarth:
    #   in euiter abarth mam"), the edition's bracketed notes set apart.
    # - gloss: the Latin lemma as printed, "l." (vel) alternatives kept;
    #   nil for the two lines that print a number and no Latin (pi 137,
    #   pi 830).
    # - body: the headword with its Latin, the phrase the manuscript has
    #   it in, the edition's notes, Campanile's number and the passage urn.
    # - annotations: latin, phrase, notes, entry, citation ("VC 391" — the
    #   text load's citation), passage (the passage urn).
    #
    # The edition's notes are kept verbatim: [Welsh] / [Welsh?] / [?Welsh]
    # (six forms the list marks as Welsh), [Tobia] (three glosses from a
    # manuscript of Tobit at the end of the list), [corrupt?], readings
    # offered ([or bleuyn?], [pi lecur?], [?laianes]) and, on the Latin
    # side, [sic] and [=x] normalizations. The page carries no Old English
    # and no Welsh column: the Welsh marks are the editor's notes.
    #
    # == Census (the live page, revid 1389193, 2026-12-26)
    #
    # 1,034 lines → 1,034 entries of 973 distinct headwords; 1,030 carry a
    # number (four do not: eskidieu [Welsh] and the three Tobia glosses),
    # 934 distinct Campanile numbers, the highest 964; 1,032 carry Latin.
    #
    # == License
    #
    # The glossary is public domain; the transcription layer is the site's
    # (kw-wikisource's manifest: "Text is available under the Creative
    # Commons Attribution-ShareAlike License; additional terms may
    # apply.") → attribution.
    class KwWikisourceVocabulariumLane < Nabu::Adapter
      SLUG = "vocabularium-cornicum"
      LANGUAGE = "oco"
      PAGEID = 8133
      PAGE_TITLE = "Vocabularium Cornicum (Campanile edition)"
      REF_ID = "kw-wikisource-glossary:#{SLUG}".freeze
      TITLE = "Vocabularium Cornicum — the Latin–Old Cornish glossary (c. 1100), the word list of " \
              "Campanile's edition"
      # An edition note standing apart from the word ("ulair [corrupt?]");
      # a bracket fused to a word is a restoration and stays ("membra[na]").
      NOTE = /\s+(\[[^\]]*\])/

      def self.manifest = KwWikisource::MANIFEST

      def self.content_kind = :dictionary

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = File.join(workdir, KwWikisource::PAGES_DIRNAME, "#{PAGEID}.json")
        return unless File.file?(path)

        yield Nabu::DocumentRef.new(source_id: KwWikisource::MANIFEST.id, id: REF_ID,
                                    path: File.expand_path(path), metadata: { "dictionary" => SLUG })
      end

      def parse(document_ref)
        envelope = read_envelope(document_ref.path)
        title = envelope["title"]
        raise Nabu::ParseError, "#{document_ref.path}: page #{PAGEID} is #{title.inspect}, not the word list" \
          unless title == PAGE_TITLE

        profile = KwWikisource::WORK_BY_TITLE.fetch(PAGE_TITLE).profile
        lines = CornishWikisourceParser.new.parse(envelope["html"].to_s, profile).lines
        raise Nabu::ParseError, "#{document_ref.path}: the word list parsed to no entries" if lines.empty?

        document = Nabu::DictionaryDocument.new(slug: SLUG, language: LANGUAGE, title: TITLE,
                                                canonical_path: document_ref.path)
        lines.each_with_index { |line, index| document << build_entry(line, index + 1) }
        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "#{SLUG} #{document_ref.id}: #{e.message}"
      end

      private

      def read_envelope(path)
        JSON.parse(SourceRead.utf8_file(path, label: SLUG))
      rescue JSON::ParserError => e
        raise Nabu::ParseError, "#{path}: unreadable page envelope: #{e.message}"
      end

      def build_entry(line, sequence)
        form, notes = split_notes(line.text)
        headword, phrase = form.split(":", 2).map(&:strip)
        latin = line.gloss
        Nabu::DictionaryEntry.new(
          entry_id: sequence.to_s, key_raw: line.text, language: LANGUAGE,
          headword: Normalize.nfc(headword),
          headword_folded: Normalize.search_form(headword, language: LANGUAGE),
          gloss: latin && Normalize.nfc(split_notes(latin).first),
          body: Normalize.nfc(body_lines(headword, phrase, latin, notes, line.entry, sequence).join("\n")),
          annotations: {
            "latin" => latin, "phrase" => phrase, "notes" => notes.empty? ? nil : notes,
            "entry" => line.entry, "citation" => line.entry && "VC #{line.entry}",
            "passage" => passage_urn(sequence)
          }.compact
        )
      end

      def split_notes(text)
        [text.gsub(NOTE, "").strip, text.scan(NOTE).flatten]
      end

      def body_lines(headword, phrase, latin, notes, entry, sequence)
        [
          "#{headword} — Latin #{latin || '(none printed)'}",
          phrase && "in the phrase: #{phrase}",
          notes.empty? ? nil : "edition's note: #{notes.join(' ')}",
          entry ? "Vocabularium Cornicum #{entry} (Campanile's numbering)" : "no entry number printed",
          "passage: #{passage_urn(sequence)}"
        ].compact
      end

      def passage_urn(sequence) = "#{KwWikisource::URN_PREFIX}#{PAGEID}:#{sequence}"
    end
  end
end
