# frozen_string_literal: true

require_relative "precedence"

module Nabu
  module Query
    # The passage's contemporaries below the interactive engine's cut.
    #
    # The page is cut by score (the documents of the best-scored passages)
    # before the fold orders it by date (PassageCopies#fold_parallels: the
    # texts composed before the passage, then those of its own date, then
    # the rest), so a text of the passage's own date that scores below the
    # cut never reached the "same date" tier. Matthew 19:28 and Luke 22:30
    # (the twelve thrones, a synoptic pair) share one six-word run whose
    # words are common in the Septuagint; the Luke documents stood at
    # document rank 58 of a 33-document fetch, behind the patristic
    # quotations of Matthew.
    #
    # == The rule
    #
    # After the page is cut, the scored passages below it are looked at
    # once: a passage whose document is dated inside the anchor's own date
    # (Precedence.point_details — the dating the fold's tiers use — from the
    # anchor's point to the end of its era: Matthew's 1–100) enters when it
    # shares a run of at least six words with the anchor (three consecutive
    # four-word runs) or scores at least half the page's weakest hit. At
    # most a page's worth of such documents enter, best first. The fold
    # then ranks them: one dated at the anchor's point, or a copy of a
    # passage so dated, joins the "same date" tier (the Byzantine-text Luke,
    # dated 75, is a copy of the Luke dated with Matthew); a later one in
    # the span keeps its score's place among the rest. Nothing dated before
    # the anchor enters — it would lead the page as a possible source — and
    # no later text: admitting every document of the pool let one shared
    # common run lead John 1:1's page with Plato and Septuagint verses. An
    # undated anchor admits nothing.
    #
    # The cost: the strength test runs in memory over the scored passages;
    # only the strong ones (at most CHECKED, best first) are read from the
    # catalogue and dated — a few hundred passages for a gospel verse.
    module ParallelsContemporaries
      # const: three consecutive four-word runs = six shared words, the
      # shortest run admitted below the cut — an evidence rule, not a census.
      RUN = 3
      # const: a score at least this fraction of the page's weakest hit
      # also admits — an evidence rule, not a census.
      FLOOR = Rational(1, 2)
      # const: strong passages below the cut read and dated, best first — a
      # read bound (a gospel verse has about 150), not a corpus census.
      CHECKED = 2000

      NOTE = "texts of the passage's own date ranked below the page enter it when they share " \
             "a run of at least six words with it or score at least half the page's weakest hit"

      # True when a passage matching the anchor's four-word runs at
      # +indices+ (positions, repeats allowed) with +score+ is strong
      # enough to enter below the cut, against the page's +weakest+ score
      # (nil: an empty page, the run rule alone).
      def self.strong?(indices, score, weakest:)
        return true if weakest && score >= weakest * FLOOR

        indices.size >= RUN && longest_run(indices) >= RUN
      end

      def self.longest_run(indices)
        best = run = 0
        previous = nil
        indices.uniq.sort.each do |index|
          run = previous && index == previous + 1 ? run + 1 : 1
          best = run if run > best
          previous = index
        end
        best
      end

      # -- the engine seam (included into ParallelsBounds) ---------------------

      private

      # The urns admitted below the cut (Result#admitted).
      def admitted_urns = @admitted || []

      # Parallels#assemble, then the passage's contemporaries below the cut.
      def assemble(scores, matched, tokens:, anchor_document_id:, lang:, license:, limit:, scope: {},
                   gram_size: Parallels::GRAM_SIZE, pool: nil)
        @admitted = []
        page = super
        # Read even for an empty answer: the same statements whatever the
        # library's size (two indexed reads).
        below = contemporaries_below(page, scores, matched, anchor_document_id: anchor_document_id,
                                                            lang: lang, license: license, limit: limit, scope: scope)
        return page if below.empty?

        extra = contemporary_hits(below, scores, matched, tokens, gram_size)
        @admitted = extra.map(&:urn)
        page + extra
      end

      # The rows (candidate_rows) of the strong passages below the cut whose
      # document is dated inside the anchor's own date, at most +limit+
      # documents. The anchor and the candidates are dated in one read.
      def contemporaries_below(page, scores, matched, anchor_document_id:, lang:, license:, limit:, scope:)
        weakest = page.map(&:score).min
        strong = scores.select { |pid, score| ParallelsContemporaries.strong?(matched[pid], score, weakest: weakest) }
                       .keys.sort_by { |pid| [-scores[pid], pid] }.first(CHECKED)
        documents = passage_documents(strong)
        held = passage_documents_by_urn(page.map(&:urn)).values.to_set << anchor_document_id
        documents.reject! { |_pid, document_id| held.include?(document_id) }
        dates = Precedence.point_details(@catalog, [anchor_document_id, *documents.values].uniq)
        span = era(dates[anchor_document_id]) or return []

        same = documents.select { |_pid, document_id| (point = dates[document_id]) && span.cover?(point.year) }.keys
        return [] if same.empty?

        rows = candidate_rows(same, lang: lang, license: license, scope: scope)
        rows.group_by { |row| row.fetch(:document_id) }
            .max_by(limit) { |_doc, doc_rows| doc_rows.map { |row| scores[row.fetch(:passage_id)] }.max }
            .flat_map(&:last)
      end

      # A Precedence::Point as a range of years: from the point that dates
      # the text to the latest bound of that tier's rows (an era's end), or
      # nil when nothing dates it.
      def era(point)
        point && (point.year..[point.last || point.year, point.year].max)
      end

      # One hit per document of +rows+, best first (Parallels#document_hit).
      def contemporary_hits(rows, scores, matched, tokens, gram_size)
        rows.group_by { |row| row.fetch(:document_id) }
            .map { |_doc, doc_rows| document_hit(doc_rows, scores, matched, tokens, gram_size) }
            .sort_by { |hit| [-hit.score, hit.urn] }
      end

      # passage id => document id: one read (at most CHECKED ids), made
      # whether or not any passage is strong, so an answer reads the same
      # statements whatever the library's size.
      def passage_documents(ids) = @catalog[:passages].where(id: ids).select_hash(:id, :document_id)

      def passage_documents_by_urn(urns) = @catalog[:passages].where(urn: urns).select_hash(:urn, :document_id)
    end
  end
end
