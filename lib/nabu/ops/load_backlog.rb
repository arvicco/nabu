# frozen_string_literal: true

require "time"

require_relative "../errors"

module Nabu
  module Ops
    # The UNLOADED BACKLOG of a paced-crawl source (architecture §19): what
    # its crawls fetched that no load has read yet, so the crawl runner
    # loads whenever it is owed (at every crawl end, and between slices
    # past the declared threshold) and the run roster shows it.
    #
    # UNIT-SAFE by construction: held payloads NOW minus held payloads when
    # the last load BEGAN — held against held, never against the catalog's
    # document count, which counts another unit for a source whose payload
    # is a page, a zip or a shard rather than one document.
    #
    #   held now      the caller's count (the runner's own state; the
    #                 roster's ledger/log numbers) — nothing here scans
    #   held history  MARKS: [time, held] read from the trickle log's
    #                 stamped START / BEAT / SLICE lines (per lane, summed
    #                 over the lanes seen so far) and SUMMARY lines (the
    #                 run's total), plus the crawl ledger's last slices; the
    #                 runner adds its own as it goes
    #   last load     the newest run-ledger row of the source whose load
    #                 landed (loaded_at set, not failed/aborted — a sync, a
    #                 rebuild replay, a crawl's own load), by its START: a
    #                 payload fetched while that load ran may be missing
    #                 from it, so it is counted as unloaded
    #
    # The baseline is the newest mark at or before the last load's start.
    # When there is none (the load predates every mark this box kept) the
    # measure is an UPPER BOUND — everything held, less the documents the
    # catalog holds for the source when the caller read that count — and
    # says so: it errs
    # toward one load too many (a load re-reads idempotently), never toward
    # fetched text left unloaded. A source never loaded owes all it holds.
    #
    # Limits: a fetch-only sync stamps loaded_at too (its row cannot be told
    # from a no-change load) and so reads as a load; marks under-count a
    # multi-lane source until every lane has logged a count (a lower
    # baseline: the error again errs toward loading).
    module LoadBacklog
      Mark = Data.define(:at, :held)

      # +exact+ false: no mark precedes the last load — +unloaded+ is an
      # upper bound (baseline 0, or the catalog's document count).
      Measure = Data.define(:held, :baseline, :unloaded, :exact, :last_load_at) do
        def positive? = unloaded.positive?

        def render
          return "all loaded" unless positive?

          "unloaded #{'≤' unless exact}#{unloaded.to_s.reverse.scan(/\d{1,3}/).join(',').reverse}"
        end

        # The render with what it is measured against.
        def describe
          return render unless positive?

          since = last_load_at&.utc&.iso8601
          return "#{render} (never loaded)" if since.nil?
          return "#{render} since the last load (begun #{since})" if exact

          bounded = "; held less the #{baseline} document(s) loaded" if baseline.positive?
          "#{render} (an upper bound: no held count is recorded from before the last load, begun #{since}#{bounded})"
        end
      end

      STAMP = '(\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ)'
      LANE_RE = %r{\A#{STAMP} (?:START|BEAT|SLICE) [^\s/]+/(\S+?)[\s:].*?\bheld (\d+), remaining }
      TOTAL_RE = /\A#{STAMP} SUMMARY \S+: .*?\bheld (\d+), remaining /

      # The held history a trickle log records, in log order.
      def self.marks_from_log(path)
        return [] unless File.file?(path)

        lanes = {}
        marks = []
        File.foreach(path, mode: "rb") do |raw|
          text = raw.dup.force_encoding(Encoding::UTF_8).scrub("�")
          if (lane = LANE_RE.match(text))
            lanes[lane[2]] = Integer(lane[3], 10)
            marks << Mark.new(at: Time.iso8601(lane[1]), held: lanes.values.sum)
          elsif (total = TOTAL_RE.match(text))
            marks << Mark.new(at: Time.iso8601(total[1]), held: Integer(total[2], 10))
          end
        end
        marks
      end

      # The crawl ledger's last slices (one persisted report per lane, JSON
      # shape — PacedCrawl::Engine#last_slice) as one mark: the lanes' held
      # counts summed at the newest slice's time; none unless every lane
      # has one.
      def self.marks_from_slices(slices)
        complete = slices.all? { |slice| slice.is_a?(Hash) && slice["at"] && slice.dig("held", "after") }
        return [] if slices.empty? || !complete

        [Mark.new(at: slices.map { |slice| Time.iso8601(slice["at"].to_s) }.max,
                  held: slices.sum { |slice| slice.dig("held", "after").to_i })]
      rescue ArgumentError
        []
      end

      # The newest landed load's start time for +slug+ in the run ledger
      # (+ledger+ a Sequel handle), nil when none.
      def self.last_load_start(ledger, slug)
        runs = ledger[:runs].where(source_slug: slug).exclude(loaded_at: nil).exclude(status: %w[failed aborted])
        runs.select_map(:started_at).compact.max
      end

      # The backlog, nil when +held+ is unknown. +last_load_at+ nil = the
      # source was never loaded. +loaded+: the catalog's live document
      # count for the source (nil = not read) — used ONLY when no mark
      # precedes the last load, as the baseline of the upper bound: a
      # source loaded before this box kept held counts (every source last
      # loaded before the measure shipped) would otherwise read everything
      # it holds as unloaded. Still marked inexact; a source whose payload
      # yields several documents can read low through it, so a mark, when
      # there is one, always wins.
      def self.measure(marks:, held:, last_load_at:, loaded: nil)
        return nil if held.nil?
        return Measure.new(held: held, baseline: 0, unloaded: held, exact: true, last_load_at: nil) if
          last_load_at.nil?

        base = marks.each_with_index.select { |each, _| each.at <= last_load_at }.max_by { |each, i| [each.at, i] }
        baseline = base ? base.first.held : loaded.to_i
        Measure.new(held: held, baseline: baseline, unloaded: [held - baseline, 0].max, exact: !base.nil?,
                    last_load_at: last_load_at)
      end

      # The run ledger at +history_path+ as a callable returning a
      # read-only handle — nil on a box that has none (nothing ever loaded).
      def self.ledger(history_path)
        -> { File.file?(history_path) ? Nabu::Store.connect(history_path, readonly: true) : nil }
      end

      # The ledger reader the runner and the roster share: slug → the last
      # load's start, nil when never loaded, :unknown without a readable
      # ledger. +ledger+: a callable returning a read-only handle (or nil
      # when the box has no ledger — nothing ever loaded); the handle is
      # disconnected here.
      def self.last_load_reader(ledger)
        lambda do |slug|
          handle = ledger.call
          handle.nil? ? nil : last_load_start(handle, slug)
        rescue Sequel::Error
          :unknown
        ensure
          handle&.disconnect
        end
      end

      # The runner's running measure: the marks it started from (the log's)
      # plus its own, against the last load asked fresh every time
      # (+last_load+: a callable → Time, nil = never, :unknown).
      class Tracker
        def initialize(marks:, last_load:)
          @marks = marks.dup
          @last_load = last_load
        end

        def mark!(at:, held:) = @marks << Mark.new(at: at, held: held)

        # nil when the last load cannot be read.
        def measure(held)
          last = @last_load.call
          return nil if last == :unknown

          LoadBacklog.measure(marks: @marks, held: held, last_load_at: last)
        end
      end
    end
  end
end
