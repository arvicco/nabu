# frozen_string_literal: true

require_relative "parallels"
require_relative "parallels_explain"
require_relative "parallels_contemporaries"

module Nabu
  module Query
    # The bounds of the INTERACTIVE parallels engine (`nabu parallels`, the
    # parallels tool, the read page's panel): Query::Parallels looks up
    # every four-word run of the passage and ranks every lemma-echo
    # candidate, so its time grows with the passage — measured on the full
    # library, a 21-word sentence of Caesar about 15–30 s, a 180-word
    # paragraph of Cicero about a minute, while the local web server, whose
    # tool calls run one at a time, answered nothing else.
    #
    # == Where the time went (measured)
    #
    # - The lemma echoes, not the run lookups: the "rare" lemma cutoff is
    #   corpus-relative (tens of thousands of passages), so a Latin sentence's
    #   rare lemmas reach 70,000–260,000 candidate passages, and every one
    #   was joined to the catalogue before the page was cut (10–45 s). The
    #   candidates are now ranked first and joined in batches, best first,
    #   stopping once the page is settled: the same answer, a few batches.
    #   Reading the lemma rows themselves costs about 5 µs a row, so past
    #   Limits#echo_rows only the rarest words are compared, and said.
    # - The run lookups: 10–35 ms each (cold), linear in the passage. A
    #   passage of more than Limits#full_compare_runs distinct runs has its
    #   runs ranked by rarity (each word's frequency counted up to
    #   Limits#token_df_cap — cheap, the count stops there) and the rarest
    #   looked up first — they are the selective ones — at most
    #   Limits#max_runs, stopping once Limits#strong_runs-sharing passages
    #   fill the page, or when Limits#run_budget seconds have passed.
    #
    # A passage of up to Limits#full_compare_runs runs is compared in full,
    # in the unbounded engine's own order and arithmetic: its answer is the
    # unbounded engine's, byte for byte — unless the time allowed runs out,
    # which the answer then says.
    #
    # == Why a module beside the engine, not edits inside it
    #
    # The batch miner's links stamp digests the require closure of
    # batch_parallels.rb, query/parallels.rb included (see ParallelsExplain):
    # the miner keeps the unbounded engine, so this file stays outside that
    # closure and overrides the engine's private seams.
    module ParallelsBounds
      # The passage's contemporaries below the page's cut
      # (ParallelsContemporaries): the one place the bounded engine's page
      # holds more than the unbounded engine's.
      include ParallelsContemporaries

      # const: the interactive engine's bounds, set from the timings above
      # (full library, December 2026) — not a corpus census.
      Limits = Data.define(:full_compare_runs, :max_runs, :strong_runs, :run_budget, :deadline,
                           :echo_rows, :echo_batch, :token_df_cap)
      LIMITS = Limits.new(full_compare_runs: 64, max_runs: 320, strong_runs: 8, run_budget: 4.0, deadline: 6.0,
                          echo_rows: 800_000, echo_batch: 1_000, token_df_cap: 20_000)

      STOPS = { cap: nil, budget: "the time allowed ran out", enough: "enough close parallels were found" }.freeze

      # What a run compared: the distinct four-word runs and the rare
      # lemmas, each total and compared, and why the runs stopped
      # (nil = all compared; :cap, :budget, :enough) and the lemmas
      # (nil, :rows, :budget).
      Coverage = Data.define(:runs_total, :runs_compared, :runs_stopped, :ranked,
                             :lemmas_total, :lemmas_compared, :lemmas_stopped) do
        def partial? = !runs_stopped.nil? || !lemmas_stopped.nil?

        # The answer's partiality in a reader's words, or nil when nothing
        # was left out.
        def sentence
          parts = []
          parts << runs_sentence if runs_stopped
          parts << lemmas_sentence if lemmas_stopped
          parts.empty? ? nil : parts.join("; ")
        end

        private

        def runs_sentence
          which = ranked ? "the #{runs_compared} rarest" : runs_compared.to_s
          reason = STOPS.fetch(runs_stopped)
          "compared #{which} of #{runs_total} four-word runs#{": #{reason}" if reason}"
        end

        def lemmas_sentence
          if lemmas_stopped == :rows
            "shared rare words: compared the #{lemmas_compared} rarest of #{lemmas_total}"
          elsif lemmas_compared.zero?
            "shared rare words: not compared, the time allowed ran out"
          else
            "shared rare words: compared #{lemmas_compared}, the time allowed ran out"
          end
        end
      end

      # Another matching passage of a hit's document: its +urn+, its +runs+
      # (distinct shared four-word runs), the longest +words+ it shares and
      # its +score+.
      Locus = Data.define(:urn, :runs, :words, :score)

      # const: the other matching passages kept per document, best first —
      # a render bound, not a corpus census.
      ALSO_KEPT = 20

      # The engine's Result with its Coverage, and +also+: hit urn => the
      # other matching passages of its document (Locus, best first; absent
      # for a document matching once); +admitted+, the hits of the
      # passage's own date admitted below the page's cut
      # (ParallelsContemporaries), last in +hits+.
      Result = Data.define(*Parallels::Result.members, :coverage, :also, :admitted) do
        def initialize(also: {}, admitted: [], **fields)
          super
        end

        # The admission rule in a reader's words, or nil when none entered.
        def contemporaries_note = admitted.empty? ? nil : ParallelsContemporaries::NOTE
      end

      # The other matching passages a page group names: those of its hit's
      # document and of its copies' documents, best first, copies of one
      # passage standing once (+copies+, a PassageCopies). [loci, total].
      def self.group_also(result, group, copies:)
        loci = [group.hit, *group.others].flat_map { |hit| result.also.fetch(hit.urn, []) }
                                         .sort_by { |locus| [-locus.score, locus.urn] }
        return [[], 0] if loci.empty?

        roots = copies.components(loci.map(&:urn))
        held = [group.hit, *group.others].to_set(&:urn)
        distinct = loci.uniq { |locus| roots.fetch(locus.urn) }.reject { |locus| held.include?(locus.urn) }
        [distinct, distinct.size]
      end

      def initialize(catalog:, fulltext:, lects: :auto, limits: LIMITS, clock: nil)
        super(catalog: catalog, fulltext: fulltext, lects: lects)
        @limits = limits
        @clock = clock || -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
      end

      def run(urn, limit: 15, **)
        @started = @clock.call
        @page = limit
        @also = {}
        @coverage = { runs_total: 0, runs_compared: 0, runs_stopped: nil, ranked: false,
                      lemmas_total: 0, lemmas_compared: 0, lemmas_stopped: nil }
        result = super
        result && Result.new(**result.to_h, coverage: Coverage.new(**@coverage), also: @also,
                                            admitted: admitted_urns)
      end

      private

      def elapsed = @clock.call - @started

      # Parallels#document_hit, and the document's other matching passages
      # kept under the hit's urn (Result#also).
      def document_hit(doc_rows, scores, matched, tokens, gram_size)
        hit = super
        others = doc_rows.reject { |row| row.fetch(:urn) == hit.urn }
                         .sort_by { |row| [-scores[row.fetch(:passage_id)], row.fetch(:urn)] }
        return hit if others.empty?

        @also[hit.urn] = others.first(ALSO_KEPT).map do |row|
          indices = matched[row.fetch(:passage_id)].uniq.sort
          spans = evidence_spans(indices, tokens, gram_size)
          Locus.new(urn: row.fetch(:urn), runs: indices.size, words: spans.max_by(&:size),
                    score: scores[row.fetch(:passage_id)].round(4))
        end
        hit
      end

      # Parallels#probe_grams with the bounds (module note): the same
      # scoring, line for line, over the runs in the order chosen.
      def probe_grams(gram_index, anchor_passage_id:)
        scores = Hash.new(0.0)
        matched = Hash.new { |hash, key| hash[key] = [] }
        ranked = gram_index.size > @limits.full_compare_runs
        order = ranked ? rarest_first(gram_index) : gram_index.to_a
        cap = ranked ? @limits.max_runs : order.size
        @coverage.merge!(runs_total: gram_index.size, ranked: ranked)
        strong = 0

        order.each_with_index do |(gram, indices), done|
          stop = if done >= cap then :cap
                 elsif done.positive? && elapsed > @limits.run_budget then :budget
                 elsif ranked && done.positive? && strong >= @page then :enough
                 end
          if stop
            @coverage[:runs_stopped] = stop
            break
          end

          rows = fts_probe(gram)
          @coverage[:runs_compared] += 1
          df = rows.size
          next if df.zero? || df >= @common_gram_df

          weight = 1.0 / df
          rows.each do |row|
            pid = row.fetch(:passage_id)
            next if pid == anchor_passage_id

            scores[pid] += weight * indices.size
            before = matched[pid].size
            matched[pid].concat(indices)
            strong += 1 if before < @limits.strong_runs && matched[pid].size >= @limits.strong_runs
          end
        end
        [scores, matched]
      end

      # The distinct runs, rarest first: by the commonest-word-excluded
      # measure a run's matches lie under — its rarest word's frequency —
      # then the sum over its words, then its first place in the passage.
      def rarest_first(gram_index)
        frequencies = token_frequencies(gram_index.keys.flatten.uniq)
        gram_index.each_with_index.sort_by do |(gram, _indices), position|
          counts = gram.map { |token| frequencies.fetch(token) }
          [counts.min, counts.sum, position]
        end.map(&:first)
      end

      # {token => passages holding it, counted up to Limits#token_df_cap}.
      # Past half the run budget the words not yet counted are taken as
      # common (the cap), so the count never eats the lookups' time.
      def token_frequencies(tokens)
        cap = @limits.token_df_cap
        tokens.to_h do |token|
          next [token, cap] if elapsed > @limits.run_budget / 2

          inner = @fulltext[Store::Indexer::TABLE]
                  .where(Sequel.lit("passages_fts MATCH ?", phrase([token])))
                  .select(Store::Indexer.fts_passage_id_expression(@fulltext))
                  .limit(cap)
          [token, @fulltext.from(inner).count]
        end
      end

      # Parallels#lemma_echoes with the bounds: the rarest lemmas while
      # their rows stay under Limits#echo_rows (two at least), none once
      # the deadline has passed.
      def lemma_echoes(anchor, lang:, license:, limit:, scope: {})
        if elapsed > @limits.deadline
          @coverage[:lemmas_stopped] = :budget
          return []
        end

        rare = rare_anchor_lemmas(anchor)
        @coverage[:lemmas_total] = rare.size
        @coverage[:lemmas_compared] = rare.size
        return [] if rare.size < 2

        kept = echo_lemmas(rare)
        if kept.size < rare.size
          @coverage[:lemmas_compared] = kept.size
          @coverage[:lemmas_stopped] = :rows
        end
        weights = rare.transform_values { |df| 1.0 / df }
        @echo_rows = LemmaLayers.new(catalog: @catalog, fulltext: @fulltext)
                                .screen(@fulltext[Store::Indexer::LEMMA_TABLE], license: license)
                                .where(lemma_folded: kept)
        # The passage and the folded lemma only — both in the postings
        # index, so no table row is read (a quarter of the time); the
        # lemmas as written are read for the page's echoes alone
        # (#with_written_lemmas). Same rows, same order as the engine's.
        pairs = @echo_rows.exclude(passage_id: anchor.fetch(:passage_id)).select_map(%i[passage_id lemma_folded])
        shared = Hash.new { |hash, key| hash[key] = {} }
        pairs.each { |pid, folded| shared[pid][folded] = folded }
        candidates = shared.select { |_pid, lemmas| lemmas.size >= 2 }
        return [] if candidates.empty?

        rank_echoes(candidates, weights, anchor: anchor, lang: lang, license: license, limit: limit, scope: scope)
      end

      # Parallels#rare_anchor_lemmas, each count stopped one past the
      # cutoff (a lemma past it is left out either way — the same set, far
      # fewer index entries read for the commonest), and none counted once
      # the deadline has passed.
      def rare_anchor_lemmas(anchor)
        folded = Store::Indexer.lemma_rows_of_passages(@fulltext, ids: [anchor.fetch(:passage_id)])
                               .distinct.select_map(:lemma_folded)
        folded.each_with_object({}) do |lemma, acc|
          if elapsed > @limits.deadline
            @coverage[:lemmas_stopped] = :budget
            break acc
          end

          inner = @fulltext[Store::Indexer::LEMMA_TABLE].where(lemma_folded: lemma).select(:passage_id)
                                                        .limit(@rare_lemma_df + 1)
          df = @fulltext.from(inner).count
          acc[lemma] = df if df.between?(2, @rare_lemma_df)
        end
      end

      # The rare lemmas kept, in the engine's own order.
      def echo_lemmas(rare)
        taken = 0
        chosen = rare.sort_by { |lemma, df| [df, lemma] }.take_while.with_index do |(_lemma, df), index|
          taken += df
          index < 2 || taken <= @limits.echo_rows
        end
        keep = chosen.to_h { |lemma, _df| [lemma, true] }
        rare.keys.select { |lemma| keep.key?(lemma) }
      end

      # Parallels#rank_echoes, the candidates joined best first in batches
      # (Limits#echo_batch, never splitting a run of equal scores) until no
      # candidate left can enter the page: the whole list's answer.
      def rank_echoes(candidates, weights, anchor:, lang:, license:, limit:, scope: {})
        scored = candidates.map { |pid, lemmas| [pid, lemmas.sum { |folded, _| weights[folded] }] }
                           .sort_by { |pid, score| [-score, pid] }
        rows = []
        start = 0
        while start < scored.size
          stop = [start + @limits.echo_batch, scored.size].min
          stop += 1 while stop < scored.size && scored[stop].last == scored[stop - 1].last
          rows.concat(candidate_rows(scored[start...stop].map(&:first), lang: lang, license: license, scope: scope)
                        .reject { |row| row.fetch(:document_id) == anchor.fetch(:document_id) })
          start = stop
          break if start < scored.size && echo_page_settled?(rows, candidates, weights, limit, scored[start].last)
        end
        by_document = rows.group_by { |row| row.fetch(:document_id) }
        page = by_document.map { |_doc, doc_rows| echo_hit(doc_rows, candidates, weights) }
                          .sort_by { |echo| [-echo.score, echo.urn] }
                          .first(limit)
        with_written_lemmas(page, by_document.values.flatten, candidates, weights)
      end

      # The page's echoes with each shared lemma as written (lemma_raw),
      # read for their passages only — the engine's rule, the last row of
      # a lemma in postings order standing.
      def with_written_lemmas(page, rows, candidates, weights)
        return page if page.empty?

        pids = rows.to_h { |row| [row.fetch(:urn), row.fetch(:passage_id)] }.values_at(*page.map(&:urn))
        @echo_rows.where(passage_id: pids)
                  .order(:lemma_folded, :tier, :passage_id, :language, Sequel.lit("rowid"))
                  .select_map(%i[passage_id lemma_folded lemma_raw]).each do |pid, folded, raw|
          candidates[pid][folded] = raw if candidates[pid].key?(folded)
        end
        siblings = {}
        rows.group_by { |row| row.fetch(:document_id) }.each_value do |members|
          members.each { |row| siblings[row.fetch(:urn)] = members }
        end
        page.map { |echo| echo_hit(siblings.fetch(echo.urn), candidates, weights) }
      end

      # True when +limit+ documents already score above +next_score+, the
      # best any candidate not yet joined can reach.
      def echo_page_settled?(rows, candidates, weights, limit, next_score)
        best = Hash.new(-Float::INFINITY)
        rows.each do |row|
          score = candidates[row.fetch(:passage_id)].sum { |folded, _| weights[folded] }
          best[row.fetch(:document_id)] = score if score > best[row.fetch(:document_id)]
        end
        return false if best.size < limit

        best.values.max(limit).last > next_score
      end
    end

    # The bounded interactive engine (ParallelsBounds).
    class ParallelsBounded < Parallels
      include ParallelsBounds

      LIMITS = ParallelsBounds::LIMITS
    end

    # The explain surface, bounded the same way: a run not looked up is a
    # zero row of status not_compared.
    class ParallelsBoundedExplain < ParallelsExplain
      include ParallelsBounds

      LIMITS = ParallelsBounds::LIMITS

      private

      # The contemporaries admitted below the cut, decomposed like the page.
      def contemporary_hits(rows, scores, matched, tokens, gram_size)
        explainer = explain_grams
        super.map do |hit|
          ExplainedHit.new(**hit.to_h,
                           contributions: contributions(explainer, matched[@pids.fetch(hit.urn)], hit.score))
        end
      end
    end
  end
end
