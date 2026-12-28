# frozen_string_literal: true

require_relative "association"
require_relative "deadline"
require_relative "word_scope"

module Nabu
  module Query
    # `nabu collocates WORD`: the words that stand near WORD more often
    # than chance — within a window of words either side of each of its
    # occurrences, counted in the full-text index's own tokens
    # (Query::WordScope: the same fold `search` matches with, so the node's
    # passages are the ones `search WORD --count` counts).
    #
    # == The counts
    #
    # - f_x: the node's occurrences in the scope, exact (the index's
    #   per-token record).
    # - f_xy: for each occurrence of the node, every token inside the
    #   window (+left+ words before, +right+ after; the node itself is
    #   never its own collocate) — read from the node's passages: all of
    #   them up to +cap+, past it a sample of +cap+ drawn with +seed+
    #   (Ruby's seeded generator over the passages in id order, so the
    #   same seed over the same library reads the same lines), the counts
    #   then scaled by the share read. The answer names the cap and seed.
    #   Beside f_xy each row keeps the node passages read that hold the
    #   collocate in the window — what `search WORD --near COLLOCATE
    #   --count` counts.
    # - f_y: each collocate's occurrences in the scope. Exact for a
    #   collocate that is not common in the scope; a common one (COMMON
    #   occurrences or more in a seeded sample of SCOPE_SAMPLE of the
    #   scope's passages) is estimated from that sample — its count there
    #   times the scope's passages over the sample's — because an exact
    #   count reads its every occurrence in the library (καί: 9.5 million,
    #   2.1 s). Each such row is marked, and their number said. A scope of
    #   SCOPE_SAMPLE passages or fewer is read whole: every count exact.
    # - n: the scope's running words (Query::WordScope#size).
    #
    # The measures are Query::Association's: logDice (the default), the
    # log-likelihood and mutual information.
    class WordCollocates
      # const: words either side of the node a collocate is counted in — the convention of the standard tools
      DEFAULT_WINDOW = 5
      # const: the default floor on co-occurrences in the lines read — a reading choice, not a corpus claim
      DEFAULT_MIN = 5
      DEFAULT_LIMIT = 20
      DEFAULT_MEASURE = "logdice"
      # const: node passages read before a seeded sample is drawn — sized to the reader budget (about 1 s of tokenizing)
      NODE_CAP = 2_000
      # const: characters of node passages tokenized before the sample stops — about 0.25 s of tokenizing
      CHAR_BUDGET = 1_000_000
      # const: the seed a sample uses when none is named — any fixed number, so a run repeats
      DEFAULT_SEED = 1
      # const: scope passages sampled to find the common words — a speed choice
      SCOPE_SAMPLE = 2_000
      # const: occurrences in the scope sample from which a total is estimated — a speed choice
      COMMON = 25
      # const: seconds of work before a default answer is returned as it stands — the reader budget (3 s, less startup)
      BUDGET = 1.8
      # const: seconds of work any answer may take — the 10 s reader ceiling, less startup and a loaded machine
      CEILING = 5.5
      # const: seconds left under the ceiling below which no further exact total is begun — a safety margin
      MIN_EXACT = 0.5
      # const: passages read per statement, so a deadline is seen between them — a speed choice
      READ_SLICE = 250
      # const: a node's occurrences in the scope sample from which its lines are the sample's own — a speed choice
      NODE_COMMON = 100

      # +word+ as written (WordScope#spellings), +token+ the index token.
      Row = Data.define(:word, :together, :passages, :total, :total_exact, :score, :token) do
        def initialize(token: nil, **) = super
      end

      # +partial+ names what the time budget cut short (empty: nothing):
      # :scope_sample (fewer scope passages drawn than asked), :node_lines
      # (fewer of the node's passages read than the cap allows), :exact
      # (some shown totals left estimated); +budget+ the seconds allowed.
      Result = Data.define(:status, :word, :term, :scope, :left, :right, :measure, :min, :node_passages,
                           :read_passages, :seed, :node_count, :size, :scope_passages, :rows, :candidates,
                           :estimated, :node_from_sample, :exact_cut, :sample_passages, :seconds, :partial,
                           :budget, :cap, :node_passages_exact, :copies) do
        def initialize(node_passages_exact: true, copies: nil, **) = super

        def sampled? = read_passages < node_passages

        def partial? = !partial.empty?
      end

      # +budget+ the seconds of the optional work of an answer (the scope
      # sample, the node's lines): past it the answer is built on what was
      # read and says so. +ceiling+ the seconds of any answer: exact totals
      # run until it, and counts that would overrun it are stopped
      # (Query::Deadline) — the answer then says it ran out of time.
      def initialize(scope:, cap: NODE_CAP, char_budget: CHAR_BUDGET, scope_sample: SCOPE_SAMPLE, common: COMMON,
                     budget: BUDGET, ceiling: CEILING, read_slice: READ_SLICE)
        @scope = scope
        @cap = cap
        @char_budget = char_budget
        @scope_sample = scope_sample
        @common = common
        @budget = budget
        @ceiling = ceiling
        @read_slice = read_slice
      end

      def run(word, left: DEFAULT_WINDOW, right: DEFAULT_WINDOW, min: DEFAULT_MIN, measure: DEFAULT_MEASURE,
              limit: DEFAULT_LIMIT, seed: DEFAULT_SEED, exact: false)
        started = clock
        measure = measure.to_s.downcase
        unless Association::COLLOCATION_MEASURES.include?(measure)
          raise Nabu::Error, "unknown measure #{measure.inspect} (choose " \
                             "#{Association::COLLOCATION_MEASURES.join(', ')})"
        end

        deadline = Deadline.new(@budget)
        ceiling = Deadline.new(@ceiling)
        head = { word: word, scope: @scope, left: left, right: right, measure: measure, min: min, seed: seed,
                 budget: exact ? @ceiling : @budget, cap: @cap }
        term = @scope.fold(word)
        return empty(:not_a_word, head, started) unless term

        @exact_run = exact
        result, score = begin
          ceiling.guard(*@scope.databases) { gather(term, seed, head, deadline: deadline, limit: limit) }
        rescue Deadline::Expired
          [empty(:out_of_time, head.merge(term: term), started), nil]
        end
        return result.with(seconds: clock - started) unless exact && result.status == :ok

        rows, counted = exact_rows(result.rows, score, ceiling)
        result.with(rows: rows, exact_cut: !counted, estimated: rows.count { |row| !row.total_exact },
                    partial: counted ? result.partial : result.partial + [:exact], seconds: clock - started)
      end

      private

      # [Result, scoring function] of the counts before any exact total.
      def gather(term, seed, head, deadline:, limit:)
        left = head[:left]
        right = head[:right]
        cut = []
        sample = @scope.sample_streams(@scope_sample, seed: seed, deadline: deadline)
        cut << :scope_sample unless sample.complete?
        frequency = sample.frequency
        whole = sample.complete? && sample.size == @scope.passage_count.value
        share = sample.empty? ? 0 : @scope.passage_count.value.fdiv(sample.size)
        common = !whole && frequency[term] >= NODE_COMMON && !@scope.dated?
        node_exact = true
        if common
          held = sample.ids.select { |id| sample.streams[id].include?(term) }
          lines_by_id = held.to_h { |id| [id, sample.streams[id]] }
          lines = lines_by_id.values
          # With copies left out the index cannot count the node's passages
          # in one statement: they are read off the sample (an estimate).
          node_exact = !@scope.copies?
          node_passages = node_exact ? @scope.term_passage_count(term) : (held.size * share).round
          node_count = WordScope::Count.new(value: (frequency[term] * share).round, exact: false)
        else
          ids = @scope.term_ids(term)
          node_passages = ids.size
          lines_by_id = node_read(ids, seed, deadline)
          lines = lines_by_id.values
          cut << :node_lines if @scope.cut?
          node_count = nil
        end
        return [empty(:unattested, head.merge(term: term), clock), nil] if node_passages.zero? || lines.empty?

        node_count ||= @exact_run ? @scope.term_count(term) : lines_count(lines, term, node_passages)
        together, passages = windows(lines, term, left, right)
        scale = node_passages.fdiv(lines.size)
        candidates = together.select { |_, count| count >= head[:min] }
        size = @scope.size(sample_ids: sample.ids)
        score = lambda do |count, f_y|
          f_xy = count * scale
          Association.collocation(head[:measure], f_xy: f_xy, f_x: node_count.value, f_y: [f_y, f_xy].max,
                                                  words: size.value)
        end
        rows = ranked(candidates, frequency, whole, share).map do |collocate, total|
          floor = total.exact ? total.value : [total.value, (candidates[collocate] * scale).ceil].max
          Row.new(word: collocate, together: candidates[collocate], passages: passages[collocate], total: floor,
                  total_exact: total.exact, score: score.call(candidates[collocate], total.value))
        end
        rows = rows.sort_by { |row| [-row.score, -row.together, row.word] }.first(limit)
        spelled = @scope.spellings(rows.map(&:word), lines_by_id)
        rows = rows.map { |row| row.with(word: spelled.fetch(row.word, row.word), token: row.word) }
        result = Result.new(exact_cut: false, sample_passages: sample.size, status: :ok, term: term,
                            node_passages: node_passages, read_passages: lines.size, node_count: node_count,
                            size: size, scope_passages: @scope.passage_count, rows: rows, candidates: candidates.size,
                            estimated: rows.count { |row| !row.total_exact }, node_from_sample: common, seconds: 0,
                            partial: cut, node_passages_exact: node_exact, copies: @scope.copies_note, **head)
        [result, score]
      end

      # The node's occurrences read off its lines: exact when every one of
      # its passages was read, else its passages times the mean in the
      # lines read (an estimate, said so) — the index's own count of a
      # common word reads its every occurrence in the library (3 s for
      # Latin deus on a loaded machine, 2026-12-28); --exact counts it.
      def lines_count(lines, term, node_passages)
        seen = lines.sum { |stream| stream.count(term) }
        return WordScope::Count.new(value: seen, exact: true) if lines.size == node_passages

        WordScope::Count.new(value: (seen * node_passages.fdiv(lines.size)).round, exact: false)
      end

      def empty(status, head, started)
        Result.new(status: status, term: head[:term], node_passages: 0, read_passages: 0, node_count: nil,
                   size: nil, scope_passages: nil, rows: [], candidates: 0, estimated: 0, node_from_sample: false,
                   exact_cut: false, sample_passages: 0, seconds: clock - started, partial: [],
                   **head.except(:term))
      end

      # The node passages read, as { passage id => token stream }: all of them when they
      # number at most the cap and hold at most the character budget; else,
      # in an order shuffled with the seed, the first ones up to the cap
      # and the budget — a uniform sample. Past the deadline the passages
      # read so far (WordScope#cut? says so).
      def node_read(ids, seed, deadline)
        chosen = ids.size <= @cap ? ids : ids.sample(@cap, random: ::Random.new(seed)).sort
        texts = @scope.texts(chosen, deadline: deadline, per: @read_slice)
        unless texts.size == chosen.size && texts.size == ids.size && texts.values.sum(&:size) <= @char_budget
          order = texts.keys.shuffle(random: ::Random.new(seed))
          kept = {}
          chars = 0
          order.each do |id|
            break if !kept.empty? && chars + texts[id].size > @char_budget

            kept[id] = texts[id]
            chars += texts[id].size
          end
          texts = kept.sort.to_h
        end
        texts.keys.zip(@scope.streams(texts.values)).to_h
      end

      # { collocate => tokens in the windows } and { collocate => node
      # passages holding it in a window } over the token +streams+.
      def windows(streams, term, left, right)
        together = Hash.new(0)
        passages = Hash.new(0)
        streams.each do |stream|
          seen = Set.new
          stream.each_with_index do |token, i|
            next unless token == term

            ((i - left)..(i + right)).each do |j|
              next if j.negative? || j == i || j >= stream.size || stream[j] == term

              together[stream[j]] += 1
              seen << stream[j]
            end
          end
          seen.each { |collocate| passages[collocate] += 1 }
        end
        [together, passages]
      end

      # [[collocate, WordScope::Count]] for every candidate: from the scope
      # sample (its count there times the scope's passages over the
      # sample's, flagged as an estimate), exact when the sample is the
      # whole scope.
      def ranked(candidates, frequency, whole, share)
        candidates.keys.map do |collocate|
          [collocate, WordScope::Count.new(value: whole ? frequency[collocate] : (frequency[collocate] * share).round,
                                           exact: whole)]
        end
      end

      # The shown rows with their totals counted exactly, until the
      # deadline ([rows, every row counted?]): a count still running at it
      # is interrupted (Query::Deadline#guard) and its row keeps its
      # estimate.
      def exact_rows(rows, score, deadline)
        done = true
        counted = rows.map do |row|
          next row if row.total_exact

          total = begin
            raise Deadline::Expired, "out of time" if deadline.remaining < MIN_EXACT

            # A count runs in several statements and each carries the time
            # given to the guard, so a row is given a third of what is left.
            Deadline.new(deadline.remaining / 3).guard(*@scope.databases) { @scope.term_count(row.token || row.word) }
          rescue Deadline::Expired
            done = false
            next row
          end
          row.with(total: total.value, total_exact: true, score: score.call(row.together, total.value))
        end
        [counted.sort_by { |row| [-row.score, -row.together, row.word] }, done]
      end

      def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
