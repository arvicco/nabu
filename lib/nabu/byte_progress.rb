# frozen_string_literal: true

require_relative "eta"

module Nabu
  # Live progress for a pass that moves or reads BYTES over many paths —
  # the box transfer's copy, digest and check (Ops::Reconstruction). One
  # line says where the pass is and when it ends:
  #
  #   copy 12/458 canonical/openiti · 37.2 of 207.1 GiB · 18% · 152.0 MiB/s · ~19m left · 4m02s
  #
  # On a terminal the line is rewritten in place (\r, clamped to one
  # physical row — the path gives way, the counters stay whole). Off a
  # terminal (a log, a pipe) it prints one plain line per LOG_INTERVAL, so
  # a log names what is running before it finishes. A heartbeat thread
  # (#watch) re-renders on a timer, so the line moves — its elapsed time
  # at least — while one statement holds a single big file.
  #
  # Counting: #phase opens a pass with its byte total and path count;
  # #entry names the path now being worked (with its size, when known);
  # #add reports bytes as they pass; #entry_done settles the entry at its
  # full size — files the pass skipped (already copied) count as done, and
  # an entry never counts for more than its own size. A nil total (sizes
  # skipped) drops percent and time left, never the line.
  class ByteProgress
    TTY_INTERVAL = 0.2    # seconds between in-place rewrites
    LOG_INTERVAL = 30     # seconds between plain lines off a terminal
    HEARTBEAT = 1         # seconds between heartbeat re-renders (terminal)
    RATE_FLOOR = 5        # seconds of a phase before a rate is trusted
    MIN_LABEL = 10
    DEFAULT_WIDTH = 80
    UNITS = %w[KiB MiB GiB TiB].freeze

    MONOTONIC = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }

    # The no-op stand-in: every pass takes a progress object, and a caller
    # with nothing to show passes none.
    class Null
      def phase(*, **) = nil
      def entry(*, **) = nil
      def add(*) = nil
      def entry_done = nil
      def finish = nil
      def interrupt = yield
      def watch = yield
    end

    def self.human(bytes)
      return "#{bytes} B" if bytes < 1024

      value = bytes.to_f
      unit = UNITS.first
      UNITS.each do |u|
        value /= 1024
        unit = u
        break if value < 1024
      end
      format("%<value>.1f %<unit>s", value: value, unit: unit)
    end

    # width: → the terminal's columns (a callable; the CLI passes its own).
    def initialize(io: $stderr, tty: io.tty?, clock: MONOTONIC, width: -> { DEFAULT_WIDTH })
      @io = io
      @tty = tty
      @clock = clock
      @width = width
      @lock = Mutex.new
      @phase = nil
    end

    # Open a pass. total: its bytes (nil when unsized); count: its paths.
    def phase(name, total:, count:)
      @lock.synchronize do
        close_phase
        @phase = name
        @total = total&.positive? ? total : nil
        @count = count
        @index = 0
        @done = 0
        @label = nil
        @entry_base = 0
        @entry_bytes = nil
        @started = @clock.call
        @last = nil
        render(force: true)
      end
    end

    # The path now being worked; bytes: its size, when known.
    def entry(label, bytes: nil)
      @lock.synchronize do
        next if @phase.nil?

        settle_entry
        @index += 1
        @label = label
        @entry_base = @done
        @entry_bytes = bytes
        render(force: @tty)
      end
    end

    def add(bytes)
      @lock.synchronize do
        next if @phase.nil?

        @done += bytes
        @done = [@done, @entry_base + @entry_bytes].min if @entry_bytes
        render
      end
    end

    def entry_done
      @lock.synchronize do
        next if @phase.nil?

        settle_entry
        render
      end
    end

    # Close the open pass with its durable summary line.
    def finish
      @lock.synchronize { close_phase }
    end

    # Let the caller print a durable line of its own: the live line is
    # cleared first and redrawn after, so the two never share a row.
    def interrupt
      @lock.synchronize do
        @io.print("\r\e[K") if @tty && @phase
        result = yield
        render(force: true) if @tty && @phase
        result
      end
    end

    # Run the block with the heartbeat on: the line is re-rendered on a
    # timer whatever the pass reports.
    def watch
      beat = Thread.new do
        loop do
          sleep(@tty ? HEARTBEAT : LOG_INTERVAL)
          @lock.synchronize { render(force: @tty) if @phase }
        end
      end
      yield
    ensure
      beat&.kill
      beat&.join
    end

    # The line as it stands (no control characters) — the seam tests read.
    def line
      lead = "#{@phase} #{@index}/#{@count} "
      tail = " · #{counters.join(' · ')}"
      fit(lead, @label.to_s, tail)
    end

    private

    def settle_entry
      @done = @entry_base + @entry_bytes if @entry_bytes
      @entry_bytes = nil
    end

    def close_phase
      return if @phase.nil?

      settle_entry
      elapsed = @clock.call - @started
      words = "#{@phase}: #{@count} path(s), #{self.class.human(@done)} in #{Eta.format_seconds(elapsed)}"
      words += " (#{self.class.human((@done / elapsed).round)}/s)" if elapsed >= 1 && @done.positive?
      @io.print("\r\e[K") if @tty
      @io.puts("  #{words}")
      @phase = nil
    end

    def render(force: false)
      now = @clock.call
      interval = @tty ? TTY_INTERVAL : LOG_INTERVAL
      return if !force && @last && now - @last < interval
      return if !@tty && @last.nil? && !force

      @last = now
      @tty ? @io.print("\r\e[K  #{line}") : @io.puts("  #{line}")
    end

    def counters
      elapsed = @clock.call - @started
      parts = [@total ? "#{self.class.human(@done)} of #{self.class.human(@total)}" : self.class.human(@done)]
      parts << "#{(100.0 * @done / @total).floor}%" if @total
      if elapsed >= RATE_FLOOR && @done.positive?
        rate = @done / elapsed
        parts << "#{self.class.human(rate.round)}/s"
        parts << "~#{Eta.format_seconds((@total - @done) / rate)} left" if @total && @done < @total
      end
      parts << Eta.format_seconds(elapsed)
    end

    # lead + label + tail on one physical row: only the label gives way.
    def fit(lead, label, tail)
      max = @tty ? @width.call - 3 : nil
      text = "#{lead}#{label}#{tail}"
      return text if max.nil? || text.length <= max

      keep = [max - lead.length - tail.length - 1, MIN_LABEL].max
      text = "#{lead}…#{label[-keep, keep] || label}#{tail}" if keep < label.length
      text.length <= max ? text : text[0, max]
    end
  end
end
