# frozen_string_literal: true

module Nabu
  module Adapters
    # The hsms family's rule for a numbered section that runs over a whole
    # book: it is cited folio by folio. Most OSTA transcriptions number a
    # single HSMS section for the entire codex or incunable (523 of the
    # 663 files), so the section grain filed whole books as one passage —
    # the Gran conquista de Ultramar of 1503 (VLT) as 4.46 million
    # characters over 915 folios; 415 sections of 100,000 characters or
    # more on the live census of 2026-12-28. The edition's own finer
    # division is the folio milestone ([fol. 23v], <folio>23v), which the
    # section grain kept only as an annotation.
    #
    # A section whose lines run over more than +limit+ folios (counted as
    # runs of consecutive lines on one folio) becomes one passage per run,
    # cited <section>.<folio> (urn:nabu:osta:vlt:1.23v — the folio as the
    # transcriber writes it, a trailing full stop and anything but letters,
    # digits and hyphens dropped); a folio met again later in the section
    # takes the family's :b2 belt. Text before the section's first folio
    # milestone is cited <section>.0. A section within the limit keeps its
    # citation. The rule reads folios, never a character count, so the
    # transcription and its verticalized sibling — the same codex, the same
    # milestones — split at the same places and stay suffix-equal.
    module HsmsFolioSplit
      # const: folios a section may run over before it is cited folio by
      # folio — every OSTA section of 100,000 characters or more runs over
      # 21 folios or more (census of 2026-12-28; 594 sections exceed it)
      SPLIT_FOLIOS = 20

      module_function

      # [[folio, [line index, …]], …] — the runs of consecutive lines on
      # one folio — when +line_folios+ (each line's folio, nil before the
      # first milestone) runs over more than +limit+ folios; nil otherwise.
      def runs(line_folios, limit:)
        runs = []
        line_folios.each_with_index do |folio, index|
          if runs.empty? || runs.last.first != folio
            runs << [folio, [index]]
          else
            runs.last.last << index
          end
        end
        runs.size > limit ? runs : nil
      end

      # The citation of one folio's run of section +citation+.
      def citation(citation, folio)
        label = folio.to_s.sub(/\.\z/, "").gsub(/[^0-9A-Za-z-]+/, "")
        "#{citation}.#{label.empty? ? '0' : label}"
      end
    end
  end
end
