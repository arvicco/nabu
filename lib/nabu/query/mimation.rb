# frozen_string_literal: true

module Nabu
  module Query
    # Akkadian mimation: the final -m after a case vowel that Old Akkadian
    # and Old Babylonian write (kalbum, šarrim) and later Akkadian drops
    # (kalbu). Dictionaries and lemma layers cite the word either way —
    # Wiktionary's descendants lists keep the mimated form, ORACC's lemmas
    # do not — so a join on a folded citation form asks both spellings,
    # and a key that must be one per word takes the form without the -m.
    # Applied to Akkadian codes only (akk and its akk-x-* varieties), on
    # folded forms (lower case, marks kept as the fold leaves them).
    module Mimation
      MIMATED = /(?<=[aiuāīūâîû])m\z/
      CASE_VOWEL_END = /[aiuāīūâîû]\z/

      module_function

      def akkadian?(language)
        code = language.to_s
        code == "akk" || code.start_with?("akk-")
      end

      # +folded+ and its other spelling, in that order; [+folded+] for any
      # other language or ending.
      def variants(folded, language:)
        return [folded] unless akkadian?(language)

        if folded.match?(MIMATED) then [folded, folded.sub(MIMATED, "")]
        elsif folded.match?(CASE_VOWEL_END) then [folded, "#{folded}m"]
        else [folded]
        end
      end

      # The form without mimation (the one key per word); +folded+ as it is
      # for any other language.
      def citation(folded, language:)
        akkadian?(language) ? folded.sub(MIMATED, "") : folded
      end
    end
  end
end
