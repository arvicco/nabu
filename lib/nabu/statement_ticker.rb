# frozen_string_literal: true

require "io/wait"

require_relative "duration_format"

module Nabu
  # Progress ticks across work that sits inside ONE long SQLite statement
  # (a builder's INSERT … SELECT over tens of millions of rows). The
  # sqlite3 gem holds Ruby's GVL for the whole statement (the IndexWatcher
  # note), so no thread of the working process can print anything until
  # it returns — a rollup stage ran 25 minutes in silence. The ticker is
  # therefore a forked CHILD: the parent names each stage down a pipe as
  # it begins; the child prints the stage line, then a tick every +every+
  # seconds while that stage lasts, and exits when the pipe closes.
  #
  # The child touches none of the parent's connections or memory — it
  # reads the pipe and writes +io+, and leaves through exit!. Nothing
  # before the first stage is ticked.
  class StatementTicker
    include DurationFormat

    DEFAULT_EVERY = 60

    # Run the block with a ticker; yields it (#stage). Returns the
    # block's value; the block's exception passes through after the
    # child is reaped. +announce+ false prints the ticks alone (a caller
    # whose own progress line already named the stage — the sync's
    # reporter); +lead+ prefixes each tick (the terminal's line erase, so
    # a tick replaces an open \r stage line instead of running into it).
    def self.watch(io: $stdout, every: DEFAULT_EVERY, announce: true, lead: "")
      reader, writer = IO.pipe
      pid = quiet_sqlite_fork_warning do
        fork do
          writer.close
          new(writer: nil).tick(reader, io, every, announce: announce, lead: lead)
          exit!(0)
        end
      end
      reader.close
      yield new(writer: writer)
    ensure
      writer&.close unless writer&.closed?
      reader&.close unless reader&.closed?
      Process.wait(pid) if pid
    end

    # The sqlite3 gem (2.10.x) warns in the child about every writable
    # handle the fork inherited (a sync's analyze stage holds one), then
    # discards it. The child only reads the pipe and prints — it touches
    # no inherited connection — so the warning is silenced for this fork
    # alone; any other fork in the process still warns. The index-watcher
    # and parse-pool precedent.
    def self.quiet_sqlite_fork_warning
      return yield unless defined?(SQLite3::ForkSafety)

      previous = SQLite3::ForkSafety.instance_variable_get(:@suppress)
      SQLite3::ForkSafety.suppress_warnings!
      begin
        yield
      ensure
        SQLite3::ForkSafety.instance_variable_set(:@suppress, previous)
      end
    end

    def initialize(writer:)
      @writer = writer
    end

    # The parent's side: a stage begins.
    def stage(label)
      @writer.puts(label.to_s.tr("\n", " "))
      @writer.flush
    end

    # The child's side: a stage line at each new label, a tick at each
    # quiet interval, until the pipe closes.
    def tick(reader, io, every, announce: true, lead: "")
      io.sync = true
      started = clock
      stage = nil
      stage_at = nil
      loop do
        if reader.wait_readable(every)
          line = reader.gets or break
          stage = line.chomp
          stage_at = clock
          io.puts("  #{stage} …") if announce
        elsif stage
          io.puts("#{lead}  … #{stage}: still running, #{format_duration(clock - stage_at)} in this stage, " \
                  "#{format_duration(clock - started)} in all")
        end
      end
    end

    private

    def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
