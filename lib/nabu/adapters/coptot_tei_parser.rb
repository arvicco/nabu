# frozen_string_literal: true

require_relative "ntvmr_tei_parser"

module Nabu
  module Adapters
    # The coptot-tei parser: one manuscript transcription as the Göttingen
    # Coptic Old Testament room serves it (coptot.manuscriptroom.com,
    # transcript/get, format=teiraw). The room runs the same Virtual
    # Manuscript Room software as the Münster NT room, so the encoding IS the
    # ntvmr-tei encoding (NtvmrTeiParser's header: the text policy, the
    # page-split verse merge, corrections, margins, tokens) — only the verse
    # keys differ, and this subclass overrides exactly the key reading.
    #
    # == The verse keys (censused on the fixture answers, 2027-01-01)
    #
    # Two spellings, freely mixed inside one manuscript:
    # - the room's numbering, ab n="B25K1V1": book, chapter, verse. The book
    #   numbers are the room's default versification LXXNU, collection 1 (the
    #   Old Testament in Septuagint order, read from metadata/v11n/get/
    #   ?v11nid=LXXNU&detail=book): B01 Genesis … B25 Psalms … B57 Odes …
    #   B59 the prologue of Sirach. An NT book is never keyed this way in the
    #   room: the B numbers of its transcriptions run past B27 (B34, B46, B51,
    #   B57 on the Sahidic reading text), which no NT numbering reaches.
    # - OSIS, ab n="Hos.1.1" / "Gen.1.24" (pbo 2 starts Genesis 1:24 under
    #   B01K1V24 part="I" and closes it under Gen.1.24 part="F" — one verse,
    #   so both spellings read to the same key and the halves merge). OSIS
    #   keys may also name New Testament books (the lectionaries).
    #
    # The OT book names carry inner capitals (EpJer, PssSol, PrAzar, 1Macc),
    # which the NT parser's key patterns do not read; hence the overrides.
    # Urn stems are the OSIS names downcased (gen, ps, epjer); the citation
    # token is the ot hub's work vocabulary (GEN, PSA, LJE …), Paratext codes
    # for the books the hub does not carry (EZR, NEH, MAN, ECC, S3Y, ENO).
    class CoptotTeiParser < NtvmrTeiParser
      # LXXNU collection 1: room book number → [OSIS, urn stem, hub token].
      OT_BOOKS = {
        1 => %w[Gen GEN], 2 => %w[Exod EXO], 3 => %w[Lev LEV], 4 => %w[Num NUM], 5 => %w[Deut DEU],
        6 => %w[Josh JOS], 7 => %w[Judg JDG], 8 => %w[Ruth RUT], 9 => %w[1Sam 1SA], 10 => %w[2Sam 2SA],
        11 => %w[1Kgs 1KI], 12 => %w[2Kgs 2KI], 13 => %w[1Chr 1CH], 14 => %w[2Chr 2CH], 15 => %w[1Esd 1ES],
        16 => %w[Ezra EZR], 17 => %w[Neh NEH], 18 => %w[Esth EST], 19 => %w[Jdt JDT], 20 => %w[Tob TOB],
        21 => %w[1Macc 1MA], 22 => %w[2Macc 2MA], 23 => %w[3Macc 3MA], 24 => %w[4Macc 4MA], 25 => %w[Ps PSA],
        26 => %w[PrMan MAN], 27 => %w[Prov PRO], 28 => %w[Eccl ECC], 29 => %w[Song SNG], 30 => %w[Job JOB],
        31 => %w[Wis WIS], 32 => %w[Sir SIR], 33 => %w[PssSol PSS], 34 => %w[Hos HOS], 35 => %w[Amos AMO],
        36 => %w[Mic MIC], 37 => %w[Joel JOL], 38 => %w[Obad OBA], 39 => %w[Jonah JON], 40 => %w[Nah NAM],
        41 => %w[Hab HAB], 42 => %w[Zeph ZEP], 43 => %w[Hag HAG], 44 => %w[Zech ZEC], 45 => %w[Mal MAL],
        46 => %w[Isa ISA], 47 => %w[Jer JER], 48 => %w[Bar BAR], 49 => %w[Lam LAM], 50 => %w[EpJer LJE],
        51 => %w[Ezek EZK], 52 => %w[PrAzar S3Y], 53 => %w[Sus SUS], 54 => %w[Dan DAN], 55 => %w[Bel BEL],
        56 => %w[1En ENO], 57 => %w[Odes ODA], 58 => %w[FVD FVD], 59 => %w[SirProl SIRPROL]
      }.to_h { |number, (osis, token)| [number, [osis, osis.downcase, token]] }.freeze
      # The NT books, reachable by OSIS name only, numbered past the OT.
      NT_OFFSET = 100
      ALL_BOOKS = OT_BOOKS.merge(NtvmrTeiParser::BOOKS.transform_keys { |number| NT_OFFSET + number }).freeze
      OSIS_BOOKS = ALL_BOOKS.to_h { |number, (osis, _, _)| [osis, number] }.freeze

      ROOM_KEY = /\AB(\d{2})K(\d+)V(\d+)\z/
      ROOM_PARATEXT_KEY = /\AB(\d{2})(inscriptio|subscriptio|incipit|explicit)\z/
      OSIS_VERSE_KEY = /\A([1-4]?[A-Z][A-Za-z]+)\.(\d+)\.(\d+)\z/
      OSIS_PARATEXT_KEY = /\A([1-4]?[A-Z][A-Za-z]+)\.(inscriptio|subscriptio|incipit|explicit)\z/

      private

      def paratext_div(node)
        label = node.attribute("n").to_s
        @paratext = [node.depth, label] if label.match?(OSIS_PARATEXT_KEY) || label.match?(ROOM_PARATEXT_KEY)
      end

      def verse_key(label)
        label = label.to_s
        if (match = ROOM_KEY.match(label) || ROOM_PARATEXT_KEY.match(label))
          book = Integer(match[1], 10)
          book = nil unless OT_BOOKS.key?(book)
        elsif (match = OSIS_VERSE_KEY.match(label) || OSIS_PARATEXT_KEY.match(label))
          book = OSIS_BOOKS[match[1]]
        end
        return nil unless match && book
        return [book, match[2]] if [ROOM_PARATEXT_KEY, OSIS_PARATEXT_KEY].include?(match.regexp)

        [book, Integer(match[2], 10), Integer(match[3], 10)]
      end

      def verse_for(group, text)
        if group[:key]
          book, chapter, verse = group[:key]
          _, stem, token = ALL_BOOKS.fetch(book)
          ref = verse ? "#{chapter}.#{verse}" : chapter
          suffix = occurrence_suffix(group[:occurrence])
          tail = [stem, ref, suffix].compact.join(".")
          citation = verse ? ["#{token} #{ref}", suffix&.upcase].compact.join(".") : nil
        else
          tail = "p#{page_slug(group[:page])}"
        end
        Verse.new(key: group[:key], urn_tail: tail, citation: citation, text: text,
                  annotations: annotations(group, text, citation))
      end
    end
  end
end
