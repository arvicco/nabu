# frozen_string_literal: true

require "securerandom"

require_relative "builder_write"

module Nabu
  module Store
    # Where each source's passages sit in the passage-id space (migration
    # 077) — the rowid of the full-text index — so the search lanes keep a
    # question inside one index tier by rowid ranges (architecture §5,
    # "Index tiers"; Query::TierScope).
    #
    # == Why runs, and why they stay true
    #
    # A source's passages are loaded together, so they occupy a few long
    # stretches of ids: on the live library (2026-12-28) about 480 runs over
    # 167 million ids, and when consecutive runs of one tier are joined the
    # library is 35 stretches, 17 printed-book and 18 core — every one of
    # the 21 print sources in exactly one. A lane reads one tier by bounding
    # its index reads to that tier's stretches (FTS5 seeks a rowid range
    # without reading the postings outside it).
    #
    # Passage ids are AUTOINCREMENT: an id is never reused, and a passage
    # never changes document, nor a document its source. So a run built
    # over the ids up to the HIGH-WATER MARK stays true for as long as the
    # catalogue lives — a later sync only adds ids above the mark (a
    # revision of an old document included: its new passages land at the
    # tail). Readers therefore treat everything up to the mark as known and
    # everything above it as "read live": filtered through the catalogue,
    # source by source, until the next build (refresh!) files it. A source
    # changed since the build is thus filtered live for its new passages
    # only, and every other source keeps its ranges.
    #
    # == How the runs are found
    #
    # One grouped read of the passages by document (the covering
    # (document_id, sequence) index, ids up to the mark): each document's
    # lowest and highest id and its passage count, with its source — about
    # a minute over the live library. Sorted by the lowest id, documents of
    # one source in a row join into a run. A document whose span holds
    # another document's ids (a revision appended passages at the tail
    # years later: one document can span the whole id space) is read
    # passage by passage and cut wherever its ids jump; the cutting repeats
    # until no span holds a foreign id, so the runs are exact.
    #
    # == Staleness
    #
    # snapshot checks, at question time and in a few milliseconds, that
    # the table's rows mean what this code reads (its FORMAT) and that each
    # run's first passage still belongs to its source (a catalogue rebuilt
    # or restored under the table reads as not built). Passages above the mark are the live
    # tail. refresh! files the tail (or builds wholesale when there is no
    # usable build); rebuild! always builds wholesale.
    module TierRuns
      TABLE = :tier_runs
      STAMPS = :tier_runs_stamps

      # What a row means: one source's passages, every id from lo to hi
      # that the catalogue holds, no other source's id among them, up to
      # the stamped high-water mark. The table depends on the catalogue
      # (checked by the owners test) and on this meaning — not on the
      # bytes of the code that found it, so an edit to this file leaves a
      # build usable. Raise FORMAT only when the meaning of a row changes;
      # every earlier build then reads as built by other code.
      FORMAT = "1"

      # The builds stamped before FORMAT, by the code digest of their
      # builder, whose rows already mean FORMAT 1 (the code on the live
      # library at the change).
      FORMAT_ONE_CODES = %w[3d15404366c1baaf].freeze

      SORT_INDEX = :passages_document_id_sequence_index

      # const: rows per insert batch
      INSERT_BATCH = 5_000

      Summary = Data.define(:runs, :sources, :passages, :high_water, :mode, :seconds)

      # What a reader sees: +runs+ ([lo, hi, slug] ascending by lo, ids up
      # to +high_water+), or +reason+ (why the table cannot be read) with
      # empty runs.
      Snapshot = Data.define(:runs, :high_water, :reason) do
        def usable? = reason.nil?
      end

      NOT_BUILT = "the tier table is not built"

      module_function

      def available?(catalog)
        catalog.table_exists?(TABLE) && catalog.table_exists?(STAMPS)
      end

      # Wholesale: every passage id up to the current high-water mark.
      def rebuild!(catalog:)
        started = clock
        return nil unless available?(catalog)

        high = catalog[:passages].max(:id).to_i
        runs = join_runs(intervals(catalog, after: 0, upto: high))
        write!(catalog, runs, high)
        summary(runs, high, :whole, started)
      end

      # The tail filed onto a usable build (ids above its mark), or a
      # wholesale build when there is none — the incremental rebuild's and
      # the builder refresh's call.
      def refresh!(catalog:)
        return nil unless available?(catalog)

        held = snapshot(catalog)
        return rebuild!(catalog: catalog) unless held.usable?

        started = clock
        high = catalog[:passages].max(:id).to_i
        stored = catalog[TABLE].order(:lo).select_map(%i[lo hi source_id slug passages])
        return summary(stored, held.high_water, :current, started) if high <= held.high_water

        tail = join_runs(intervals(catalog, after: held.high_water, upto: high))
        runs = join_runs(stored + tail)
        write!(catalog, runs, high)
        summary(runs, high, :tail, started)
      end

      # The runs as a reader takes them (class note, "Staleness"). +held+
      # is the database holding the table — the catalogue itself, but for
      # a measurement that reads a table built elsewhere against it.
      #
      # Read once per database (its file, or the handle of one in memory):
      # a usable snapshot is kept with the stamps it was read under (each build writes a
      # fresh `build` token), and a later question reads only the stamps
      # — one small read — and reuses it while they are unchanged. The
      # runs, and the check that each run's first passage is still its
      # source's, cost about 5 ms on the live library; the stamps read
      # costs well under one.
      def snapshot(catalog, held: catalog)
        return Snapshot.new(runs: [], high_water: 0, reason: NOT_BUILT) unless available?(held)

        stamps = held[STAMPS].to_hash(:key, :value)
        kept = memo_of(held)[memo_key(held)]
        return kept.last if kept && kept.first == stamps

        fresh = read_snapshot(catalog, held, stamps)
        memo_of(held)[memo_key(held)] = [stamps, fresh] if fresh.usable?
        fresh
      end

      # Forget the snapshot kept for +held+ (a caller that changed the
      # table's rows without a build: tests).
      def forget!(held) = memo_of(held).delete(memo_key(held))

      # A database in a file is known by its path (every handle on it
      # shares the snapshot); one in memory by its handle.
      def memo_key(held)
        file = held.opts[:database].to_s
        file.empty? || file.include?(":memory:") ? held : File.expand_path(file)
      end

      def memo_of(held) = memo_key(held).is_a?(String) ? file_memo : handle_memo

      def file_memo = (@file_memo ||= {})

      def handle_memo = (@handle_memo ||= ObjectSpace::WeakMap.new)

      def read_snapshot(catalog, held, stamps)
        high = stamps["high_water"].to_i
        rows = held[TABLE].order(:lo).select_map(%i[lo hi source_id slug])
        return Snapshot.new(runs: [], high_water: 0, reason: NOT_BUILT) if rows.empty? || high.zero?
        return Snapshot.new(runs: [], high_water: 0, reason: "the tier table was built by other code") unless
          current_format?(stamps)
        return Snapshot.new(runs: [], high_water: 0, reason: "the tier table no longer matches the catalogue") unless
          owners_hold?(catalog, rows)

        Snapshot.new(runs: rows.map { |lo, hi, _source, slug| [lo, hi, slug] }, high_water: high, reason: nil)
      end

      # Do the stamps name a build whose rows mean what FORMAT says?
      def current_format?(stamps)
        return stamps["format"] == FORMAT if stamps.key?("format")

        FORMAT == "1" && FORMAT_ONE_CODES.include?(stamps["code"])
      end

      # Does each run's first passage still belong to the run's source?
      def owners_hold?(catalog, rows)
        owners = catalog[:passages].join(:documents, id: Sequel[:passages][:document_id])
                                   .where(Sequel[:passages][:id] => rows.map(&:first))
                                   .select_hash(Sequel[:passages][:id], Sequel[:documents][:source_id])
        rows.all? { |lo, _hi, source, _slug| owners[lo] == source }
      end

      def report_line(summary)
        return "tier runs NOT BUILT — the catalogue has no tier table (migrate first)" if summary.nil?

        what = { whole: "built", tail: "tail filed", current: "already current" }.fetch(summary.mode)
        "tier runs #{what}: #{summary.runs} runs over #{summary.sources} sources, passage ids up to " \
          "#{summary.high_water} (#{summary.seconds.round(1)}s)"
      end

      # [lo, hi, source_id, slug, passages] spans of ids in (after, upto],
      # each holding one source's passages and no other's, ascending.
      def intervals(catalog, after:, upto:)
        spans = document_spans(catalog, after: after, upto: upto)
        loop do
          wide = overlapping(spans)
          break if wide.empty?

          spans = spans.reject { |span| wide.include?(span[5]) } +
                  wide.flat_map { |document| cut(catalog, document, after: after, upto: upto) }
        end
        spans.sort_by!(&:first)
        spans.map { |lo, hi, source, slug, passages, _document| [lo, hi, source, slug, passages] }
      end

      # One grouped read: [lo, hi, source_id, slug, passages, document_id]
      # per document with ids in (after, upto].
      def document_spans(catalog, after:, upto:)
        passages = if after.zero? && catalog.indexes(:passages).key?(SORT_INDEX)
                     catalog.from(Sequel.lit("passages INDEXED BY #{SORT_INDEX}"))
                   else
                     catalog[:passages]
                   end
        id = Sequel[:passages][:id]
        passages.join(:documents, id: Sequel[:passages][:document_id])
                .join(:sources, id: Sequel[:documents][:source_id])
                .where(id > after).where(id <= upto)
                .group(Sequel[:passages][:document_id])
                .select(Sequel.function(:min, id).as(:lo), Sequel.function(:max, id).as(:hi),
                        Sequel[:documents][:source_id], Sequel[:sources][:slug], Sequel.function(:count).*.as(:n),
                        Sequel[:passages][:document_id])
                .map { |row| row.values_at(:lo, :hi, :source_id, :slug, :n, :document_id) }
      end

      # The documents whose span holds another span's ids (a piece cut
      # from a document holds consecutive ids and is never wide itself).
      def overlapping(spans)
        wide = Set.new
        reach = nil
        spans.sort_by(&:first).each do |span|
          if reach && span[0] <= reach[1]
            # The span reaching furthest is cut; a span inside it may hold
            # consecutive ids, and if it does not, the next pass finds it.
            wide << reach[5] if reach[5].is_a?(Integer)
            reach = span if span[1] > reach[1]
          else
            reach = span
          end
        end
        wide
      end

      # One wide document read passage by passage and cut wherever its ids
      # jump: each piece holds consecutive ids, so no foreign id inside.
      def cut(catalog, document, after:, upto:)
        source, slug = catalog[:documents].join(:sources, id: Sequel[:documents][:source_id])
                                          .where(Sequel[:documents][:id] => document)
                                          .get([Sequel[:documents][:source_id], Sequel[:sources][:slug]])
        pieces = []
        ids = catalog[:passages].where(document_id: document).where(Sequel[:id] > after)
                                .where(Sequel[:id] <= upto).select_map(:id).sort
        ids.each do |id|
          piece = pieces.last
          if piece && id == piece[1] + 1
            piece[1] = id
            piece[4] += 1
          else
            pieces << [id, id, source, slug, 1, [document, id]]
          end
        end
        pieces
      end

      # Consecutive spans of one source joined into runs.
      def join_runs(spans)
        spans.each_with_object([]) do |(lo, hi, source, slug, passages), runs|
          run = runs.last
          if run && run[2] == source
            run[1] = [run[1], hi].max
            run[4] += passages
          else
            runs << [lo, hi, source, slug, passages]
          end
        end
      end

      def write!(catalog, runs, high)
        stamps = { "high_water" => high.to_s, "format" => FORMAT, "built_at" => Time.now.utc.strftime("%Y-%m-%d"),
                   "build" => SecureRandom.hex(8) }
        BuilderWrite.replace!(catalog, builder: "tier runs", rows: -> { catalog[TABLE] }) do
          catalog[TABLE].delete
          runs.each_slice(INSERT_BATCH) do |slice|
            catalog[TABLE].import(%i[lo hi source_id slug passages], slice)
          end
          catalog[STAMPS].delete
          catalog[STAMPS].import(%i[key value], stamps.to_a)
        end
      end

      def summary(runs, high, mode, started)
        Summary.new(runs: runs.size, sources: runs.map { |run| run[3] }.uniq.size,
                    passages: runs.sum { |run| run[4].to_i }, high_water: high, mode: mode,
                    seconds: clock - started)
      end

      def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      private_class_method :read_snapshot, :current_format?, :memo_key, :memo_of, :file_memo, :handle_memo,
                           :document_spans, :overlapping, :cut, :join_runs, :write!, :summary, :clock
    end
  end
end
