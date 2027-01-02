# frozen_string_literal: true

require_relative "../normalize"

module Nabu
  module Query
    # Normalize.fold_with_map for the snippet builder, with each
    # character's fold looked up once per call instead of computed afresh.
    #
    # Normalize.fold_with_map folds one character at a time (downcase, the
    # diacritic strip through NFD and back, the language's own fold) and
    # writes every folded character's source index — a pure function of
    # the character, so a text of a million characters holding a few
    # hundred distinct ones does the same work a few hundred times. On the
    # live library a Byzantine chronicle filed as one passage of 999,511
    # characters took 4.5 s to fold for its snippet; read through the memo
    # it takes a tenth of that. The result is the same string and the same
    # map (test/query/fold_map_test.rb pins it to Normalize.fold_with_map
    # across the fold families).
    #
    # The languages with a script neutralization (Normalize::
    # SCRIPT_NEUTRALIZATIONS: digraph collapses and inherent vowels read
    # across characters) are not per-character and go to
    # Normalize.fold_with_map unchanged. The fold rules themselves stay in
    # normalize.rb, where the index's fingerprint reads them; this file
    # only memoizes their use at question time.
    module FoldMap
      module_function

      # [folded, map] exactly as Normalize.fold_with_map(text, language:).
      # +nfc+: the caller's word that +text+ is already NFC (the snippet's
      # display text), so it is not normalized a second time — Ruby's
      # normalization reads a million Greek characters in about 0.3 s.
      def fold_with_map(text, language:, nfc: false)
        subtag = Nabu::Normalize.primary_subtag(language)
        return Nabu::Normalize.fold_with_map(text, language: language) if
          Nabu::Normalize::SCRIPT_NEUTRALIZATIONS.key?(subtag)

        extra = Nabu::Normalize::LANGUAGE_FOLDS[subtag]
        source = nfc ? text : Nabu::Normalize.nfc(text)
        codes = source.unpack("U*")
        pieces = codes.uniq.to_h do |code|
          char = code.chr(Encoding::UTF_8)
          [char, fold_char(char, extra, subtag)]
        end
        folded, map = if pieces.each_value.all? { |piece| piece.length <= 1 }
                        translated(source, codes, pieces)
                      else
                        spelled(source, pieces)
                      end
        Nabu::Normalize.word_boundaries_with_map(folded, map, language: language)
      end

      # The common case — every character folds to one character or to
      # none: the fold is a deletion and a transliteration, both in C, and
      # the map the indices of the characters kept.
      def translated(source, codes, pieces)
        dropped = pieces.select { |_, piece| piece.empty? }.keys
        changed = pieces.reject { |char, piece| piece.empty? || piece == char }
        folded = dropped.empty? ? source.dup : source.delete(charset(dropped))
        folded = folded.tr(charset(changed.keys), charset(changed.values)) unless changed.empty?
        return [folded, (0...codes.size).to_a] if dropped.empty?

        gone = dropped.to_set(&:ord)
        map = []
        codes.each_with_index { |code, index| map << index unless gone.include?(code) }
        [folded, map]
      end

      # A character that folds to several (a downcase that spells two):
      # the fold written out character by character.
      def spelled(source, pieces)
        folded = +""
        map = []
        source.each_char.with_index do |char, index|
          piece = pieces.fetch(char)
          folded << piece
          piece.length.times { map << index }
        end
        [folded, map]
      end

      # +chars+ as a tr/delete set: each character literal (the set's
      # own syntax — ^ - \ — escaped).
      def charset(chars) = chars.map { |char| "^-\\".include?(char) ? "\\#{char}" : char }.join

      # One source character's contribution: each character its downcase
      # produces, diacritic-folded and language-folded, joined.
      def fold_char(char, extra, subtag)
        char.downcase.each_char.map do |produced|
          piece = Nabu::Normalize.mark_fold(produced, subtag)
          extra ? extra.call(piece) : piece
        end.join
      end
    end
  end
end
