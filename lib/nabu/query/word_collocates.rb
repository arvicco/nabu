# frozen_string_literal: true

require_relative "association"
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
      # const: seconds the exact totals of the shown rows may take before the rest stay estimated — the reader budget
      EXACT_BUDGET = 1.5
      # const: a node's occurrences in the scope sample from which its lines are the sample's own — a speed choice
      NODE_COMMON = 100

      Row = Data.define(:word, :together, :passages, :total, :total_exact, :score)

      Result = Data.define(:status, :word, :term, :scope, :left, :right, :measure, :min, :node_passages,
                           :read_passages, :seed, :node_count, :size, :scope_passages, :rows, :candidates,
                           :estimated, :node_from_sample, :exact_cut, :sample_passages, :seconds) do
        def sampled? = read_passages < node_passages
      end

      def initialize(scope:, cap: NODE_CAP, char_budget: CHAR_BUDGET, scope_sample: SCOPE_SAMPLE, common: COMMON,
                     exact_budget: EXACT_BUDGET)
        @exact_budget = exact_budget
        @scope = scope
        @cap = cap
        @char_budget = char_budget
        @scope_sample = scope_sample
        @common = common
      end

      def run(word, left: DEFAULT_WINDOW, right: DEFAULT_WINDOW, min: DEFAULT_MIN, measure: DEFAULT_MEASURE,
              limit: DEFAULT_LIMIT, seed: DEFAULT_SEED, exact: false)
        started = clock
        measure = measure.to_s.downcase
        unless Association::COLLOCATION_MEASURES.include?(measure)
          raise Nabu::Error, "unknown measure #{measure.inspect} (choose " \
                             "#{Association::COLLOCATION_MEASURES.join(', ')})"
        end

        head = { word: word, scope: @scope, left: left, right: right, measure: measure, min: min, seed: seed }
        term = @scope.fold(word)
        return empty(:not_a_word, head, started) unless term

        sample = @scope.sample(@scope_sample, seed: seed)
        sample_texts = @scope.texts(sample)
        frequency = Hash.new(0)
        streams = @scope.streams(sample_texts.values)
        streams.each { |stream| stream.each { |token| frequency[token] += 1 } }
        whole = sample.size == @scope.passage_count.value
        share = sample.empty? ? 0 : @scope.passage_count.value.fdiv(sample.size)
        common = !whole && frequency[term] >= NODE_COMMON && !@scope.dated?
        if common
          node_passages = @scope.term_passage_count(term)
          holding = sample_texts.keys.zip(streams).filter_map { |id, stream| id if stream.include?(term) }
          read = sample_texts.slice(*holding)
          node_count = WordScope::Count.new(value: (frequency[term] * share).round, exact: false)
        else
          ids = @scope.term_ids(term)
          node_passages = ids.size
          read = node_read(ids, seed)
          node_count = nil
        end
        return empty(:unattested, head.merge(term: term), started) if node_passages.zero? || read.empty?

        node_count ||= @scope.term_count(term)
        together, passages, = windows(read, term, left, right)
        scale = node_passages.fdiv(read.size)
        candidates = together.select { |_, count| count >= min }
        size = @scope.size(sample_ids: sample)
        score = lambda do |count, f_y|
          f_xy = count * scale
          Association.collocation(measure, f_xy: f_xy, f_x: node_count.value, f_y: [f_y, f_xy].max, words: size.value)
        end
        rows = ranked(candidates, frequency, whole, share).map do |collocate, total|
          floor = total.exact ? total.value : [total.value, (candidates[collocate] * scale).ceil].max
          Row.new(word: collocate, together: candidates[collocate], passages: passages[collocate], total: floor,
                  total_exact: total.exact, score: score.call(candidates[collocate], total.value))
        end
        rows = rows.sort_by { |row| [-row.score, -row.together, row.word] }.first(limit)
        rows, counted = exact_rows(rows, score, clock) if exact
        Result.new(exact_cut: exact && !counted, sample_passages: sample.size, status: :ok, term: term,
                   node_passages: node_passages, read_passages: read.size,
                   node_count: node_count, size: size, scope_passages: @scope.passage_count, rows: rows.first(limit),
                   candidates: candidates.size, estimated: rows.first(limit).count { |row| !row.total_exact },
                   node_from_sample: common, seconds: clock - started, **head)
      end

      private

      def empty(status, head, started)
        Result.new(status: status, term: head[:term], node_passages: 0, read_passages: 0, node_count: nil,
                   size: nil, scope_passages: nil, rows: [], candidates: 0, estimated: 0, node_from_sample: false,
                   exact_cut: false, sample_passages: 0,
                   seconds: clock - started,
                   **head.except(:term))
      end

      # { collocate => tokens in the windows } and { collocate => node
      # passages holding it in a window } over the passages +ids+.
      # The node passages read: all of them when they number at most the
      # cap and hold at most the character budget; else, in an order shuffled
      # with the seed, the first ones up to the cap and the budget — a
      # uniform sample, ascending. { id => text }.
      def node_read(ids, seed)
        texts = @scope.texts(ids.size <= @cap ? ids : ids.sample(@cap, random: ::Random.new(seed)))
        return texts if texts.size == ids.size && texts.values.sum(&:size) <= @char_budget

        order = texts.keys.shuffle(random: ::Random.new(seed))
        kept = {}
        chars = 0
        order.each do |id|
          break if !kept.empty? && chars + texts[id].size > @char_budget

          kept[id] = texts[id]
          chars += texts[id].size
        end
        kept.sort.to_h
      end

      def windows(texts, term, left, right)
        together = Hash.new(0)
        passages = Hash.new(0)
        @scope.streams(texts.values).each do |stream|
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

      # The shown rows with their totals counted exactly, while the time
      # budget lasts ([rows, every row counted?]).
      def exact_rows(rows, score, started_exact)
        done = true
        counted = rows.map do |row|
          next row if row.total_exact

          if clock - started_exact > @exact_budget
            done = false
            next row
          end

          total = @scope.term_count(row.word)
          row.with(total: total.value, total_exact: true, score: score.call(row.together, total.value))
        end
        [counted.sort_by { |row| [-row.score, -row.together, row.word] }, done]
      end

      def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
