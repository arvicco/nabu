# frozen_string_literal: true

require_relative "../errors"

module Nabu
  module Query
    # A time budget a reader command answers within: the moment the answer
    # is returned as it stands and says it is partial.
    #
    # Work done in steps (a sample drawn round by round, passages read slice
    # by slice) asks #expired? between steps and stops. Work that may run
    # long in one go (an exact count of a common word reads its every
    # occurrence) runs inside #guard: each statement on the given
    # connections carries SQLite's own timeout of the time left, a watchdog
    # interrupts them past the deadline every POLL seconds, and Ruby work
    # between the statements is stopped GRACE seconds later — #guard then
    # raises Expired.
    class Deadline
      # Raised by #guard when the budget ran out inside its block.
      class Expired < Nabu::Error; end

      # const: seconds between a watchdog's interrupts — a speed choice
      POLL = 0.05
      # const: seconds Ruby work between statements runs past the deadline before it is stopped — a speed choice
      GRACE = 0.3

      attr_reader :seconds

      # +seconds+ from now; nil never expires.
      def initialize(seconds, clock: method(:monotonic))
        @clock = clock
        @seconds = seconds
        @at = seconds && (clock.call + seconds)
      end

      def expired? = !@at.nil? && @clock.call >= @at

      # Seconds left (nil: no deadline).
      def remaining = @at && [@at - @clock.call, 0.0].max

      # Runs the block; past the deadline its statements on +databases+
      # (Sequel databases) are interrupted and Expired raised.
      def guard(*databases, &)
        raise Expired, "out of time" if expired?
        return yield if @at.nil?

        hold(databases.compact.uniq, [], &)
      rescue Sequel::DatabaseError => e
        raise Expired, "out of time" if e.message.match?(/interrupt/i)

        raise
      end

      private

      def monotonic = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      def hold(databases, held, &)
        return watch(held, &) if databases.empty?

        head, *rest = databases
        head.synchronize { |connection| hold(rest, held + [connection], &) }
      end

      # SQLite's own clock on each statement (the driver's progress
      # handler): a statement holds the interpreter while it steps, so the
      # watchdog cannot run until it ends — the statement stops itself.
      # 0 lifts it.
      def timeouts(held, milliseconds)
        held.each do |connection|
          connection.statement_timeout = milliseconds if connection.respond_to?(:statement_timeout=)
        end
      end

      def watch(held)
        finished = false
        working = Thread.current
        watchdog = Thread.new do
          sleep(remaining.to_f)
          stop_at = @clock.call + GRACE
          until finished
            held.each { |connection| connection.interrupt if connection.respond_to?(:interrupt) }
            if @clock.call > stop_at
              working.raise(Expired, "out of time")
              break
            end
            sleep POLL
          end
        end
        begin
          timeouts(held, [(remaining.to_f * 1000).ceil, 1].max)
          yield
        ensure
          timeouts(held, 0)
          finished = true
          watchdog.kill
          watchdog.join
        end
      end
    end
  end
end
