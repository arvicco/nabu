# frozen_string_literal: true

require_relative "token_glosses"

module Nabu
  module Query
    # The lexeme join behind the extrabiblical → bhsa crosswalked gloss
    # (TokenGlossCrosswalk): which BHSA lexeme, if any, an extrabiblical
    # word names.
    #
    # Both corpora are ETCBC encodings and share the transliteration, but
    # the extrabiblical lexicon is not BHSA's id space: it drops BHSA's
    # part-of-speech marks ("/" noun, "[" verb) and numbers homographs on a
    # scheme of its own — Mesha's verb מלך "reign" is MLK=, where BHSA's
    # MLK=[ is "counsel" and "reign" is MLK[. So the exact-id join the dss
    # row uses would mis-gloss, and the join is by rule instead, against
    # BHSA's Hebrew words (token "lang" hbo) of the same part of speech:
    #
    # 1. An UNMARKED lexeme (no "=") is BHSA's unmarked homograph of that
    #    part of speech: MLK (subs) → MLK/ "king", <FH (verb) → <FH[
    #    "make", >T (prep) → >T "<object marker>".
    # 2. Otherwise the gloss is taken only when every BHSA Hebrew lexeme
    #    with the same consonants (lex_utf8) and part of speech carries ONE
    #    gloss — Mesha's דוד (nmpr) → "David". Two glosses (MLK= verb:
    #    "be king" / "counsel"; >T= prep: "<object marker>" / "together
    #    with") or none is no gloss, never a guess.
    #
    # Measured on the full corpora (tf/0.2 against BHSA 2021, 2026-12-26):
    # of 2,410 lexeme/part-of-speech pairs that mint lemma rows (35,229
    # words), rule 1 glosses 1,523 (30,519 words), rule 2 310 (2,241
    # words), and 577 (2,469 words) stay unglossed. Rule 2 assumes the
    # word's sense is one BHSA attests; a post-biblical homograph BHSA
    # lacks would borrow the biblical gloss. So the two rabbinic works of
    # the corpus (POST_BIBLICAL: Pirqe Avot and the Mekhilta's tractate
    # Shirata, Mishnaic Hebrew) take rule 1 alone — the lexeme BHSA itself
    # files unmarked — and a word rule 2 alone would gloss stays unglossed.
    module EtcbcLexemeJoin
      # The target tokens' language: the inscriptions are Hebrew-frame
      # throughout (language.tf), so Aramaic lexemes never answer.
      LANGUAGE = "hbo"

      # BHSA's part-of-speech marks, in the order rule 1 tries them.
      MARKS = ["", "/", "["].freeze

      # const: BHSA passages read for one rule-2 answer (a read bound, not a census claim)
      PASSAGE_CAP = 5_000

      # const: the corpus's two rabbinic works (Mishnaic Hebrew), read off its document list
      POST_BIBLICAL = %w[urn:nabu:extrabiblical:pirqe urn:nabu:extrabiblical:shirata].freeze

      module_function

      # The BHSA lexeme ids rule 1 accepts for +lex+ ([] for a marked one).
      def unmarked_ids(lex)
        lex.include?("=") ? [] : MARKS.map { |mark| "#{lex}#{mark}" }
      end

      # Whether a word of the passage +urn+ may take rule 2 (class note):
      # every passage but those of the POST_BIBLICAL works.
      def homographs?(urn)
        urn.nil? || POST_BIBLICAL.none? { |document| urn == document || urn.start_with?("#{document}:") }
      end

      # The gloss for +token+ (its lex, lex_utf8 and sp), or nil.
      # +each_batch+ is called with a block, yields arrays of BHSA tokens
      # (the passages attesting the consonantal lexeme), and returns
      # whether it yielded every such passage. +homographs+ false: rule 1
      # alone.
      def gloss(token, each_batch, homographs: true)
        lex, consonantal, pos = token.values_at("lex", "lex_utf8", "sp")
        return nil unless [lex, consonantal, pos].all? { |value| value.is_a?(String) && !value.empty? }

        ids = unmarked_ids(lex)
        return nil if ids.empty? && !homographs

        seen = {}
        complete = each_batch.call do |tokens|
          tokens.each do |target|
            next unless target.is_a?(Hash) && target["lang"] == LANGUAGE && target["sp"] == pos

            found = TokenGlosses.gloss(target, source: "bhsa") or next
            return found if ids.include?(target["lex"])

            seen[target["lex"]] ||= found if homographs && target["lex_utf8"] == consonantal
          end
        end
        glosses = seen.values.uniq
        complete && glosses.size == 1 ? glosses.first : nil
      end
    end
  end
end
