# frozen_string_literal: true

module Nabu
  module Query
    # The order of a lemma's spellings on its page (the lemma page's
    # `forms`, MCP::Tools#lemma_page_forms): the paradigm before the long
    # tail of one stem's endings.
    #
    # Ranked by their passages alone, a lemma's spellings are one stem's
    # endings: fero's forty commonest on the live library (2026-12-30) are
    # thirty-nine forms of fer- and lata, the suppletive tul- and lat-
    # stems (tuli, latum) below the cut — and, counted with the
    # lemmatizer's passages, its errors (ferveo's feruet, ferio's ferit)
    # above them. So the order is:
    #
    # 1. the stems: each stem the verified (gold) passages attest leads
    #    with its commonest verified spelling, the stems by their verified
    #    passages. A stem is the spelling's first STEM letters as the index
    #    folds it — a rough cut that parts fer-, tul- and lat-, es-, su- and
    #    fu-, λεγ- and ειπ-, never a morphological analysis. A stem leads
    #    only with at least LEAD_SHARE of the verified passages read and
    #    LEAD_MIN of them, so a stray misspelling does not;
    # 2. every other verified spelling, by its verified passages;
    # 3. the spellings only a lemmatizer proposed, by their passages.
    #
    # Ties go to the spelling (then the stem) in letter order. Without
    # verified passages the list is the table's own (passages, then
    # spelling).
    module LemmaSpellings
      # const: letters of a folded spelling taken as its stem — a rough cut, stated on the page
      STEM = 3
      # const: the share of the verified passages read a stem needs to lead — keeps a stray spelling back
      LEAD_SHARE = 0.01
      # const: the fewest verified passages a stem needs to lead
      LEAD_MIN = 2

      # One spelling in its place: +gold+ its verified passages (nil when
      # none verified it), +lead+ whether it leads its stem.
      Spelling = Data.define(:form, :passages, :gold, :lead)

      module_function

      # +forms+: [[spelling, passages]] in the table's order; +gold+: {
      # spelling => verified passages } over +read+ verified passages.
      def order(forms, gold, read:)
        verified, others = forms.partition { |form, _| gold.key?(form) }
        leads = leads(verified, gold, read)
        rest = (verified - leads).sort_by { |form, _| [-gold.fetch(form), form] }
        spellings(leads, gold, lead: true) + spellings(rest, gold, lead: false) +
          spellings(others, {}, lead: false)
      end

      def spellings(pairs, gold, lead:)
        pairs.map { |form, passages| Spelling.new(form: form, passages: passages, gold: gold[form], lead: lead) }
      end

      def stem(form) = form[0, STEM]

      # Each leading stem's commonest verified spelling, the stems by
      # their verified passages.
      def leads(verified, gold, read)
        floor = [LEAD_MIN, LEAD_SHARE * read].max
        stems = verified.group_by { |form, _| stem(form) }.filter_map do |stem, group|
          total = group.sum { |form, _| gold.fetch(form) }
          next if total < floor

          top = group.min_by { |form, _| [-gold.fetch(form), form] }
          [total, gold.fetch(top.first), stem, top]
        end
        stems.sort_by { |total, count, stem, _| [-total, -count, stem] }.map(&:last)
      end
    end
  end
end
