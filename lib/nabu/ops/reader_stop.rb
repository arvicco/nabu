# frozen_string_literal: true

require_relative "../process_probe"

module Nabu
  module Ops
    # Stopping the library's own reader servers before a full rebuild.
    #
    # The rebuild drops the catalog and the fulltext family first, then
    # builds fresh ones. A `nabu server` or `nabu mcp` process holding a
    # dropped file open keeps its blocks on the disk until it exits, so a
    # rebuild that needs those bytes is refused for disk while the cause
    # is a reader (RebuildPreflight names them, Report#readers_to_stop).
    # This module stops them: one TERM each, then a wait until each has
    # exited, polled through Nabu::ProcessProbe. A reader still running
    # after the wait is reported, never killed harder; a pid owned by
    # another user is refused by the system and reported as such. Only the
    # rebuild calls it, and only with the pids RebuildPreflight identified
    # by their command line as this library's readers; a foreign holder is
    # never passed here.
    module ReaderStop
      # How long to wait for the readers to exit, in seconds.
      WAIT = 20
      # The pause between two looks at the process table.
      POLL = 0.25

      # +stopped+: pids that exited (or were already gone); +survivors+:
      # pids still running after the wait; +refused+: pids the system did
      # not let this user signal.
      Result = Data.define(:stopped, :survivors, :refused) do
        def all_stopped? = survivors.empty? && refused.empty?
      end

      module_function

      def stop!(pids, kill: Process.method(:kill), alive: ProcessProbe.method(:alive?),
                sleeper: ->(seconds) { Kernel.sleep(seconds) }, wait: WAIT)
        signalled = []
        stopped = []
        refused = []
        pids.each do |pid|
          kill.call("TERM", pid)
          signalled << pid
        rescue Errno::ESRCH
          stopped << pid
        rescue Errno::EPERM
          refused << pid
        end
        running = signalled
        (wait / POLL).ceil.times do
          running = running.select { |pid| alive.call(pid) }
          break if running.empty?

          sleeper.call(POLL)
        end
        running = running.select { |pid| alive.call(pid) }
        Result.new(stopped: pids.select { |pid| stopped.include?(pid) || (signalled - running).include?(pid) },
                   survivors: running, refused: refused)
      end

      # One question answered by one key ("y" stops them; anything else,
      # or no terminal at all, is no). Nothing is read when input or
      # output is not a terminal, so a piped or scheduled rebuild never
      # waits on a prompt.
      def ask_one_key(question, input: $stdin, output: $stdout)
        return false unless input.tty? && output.tty?

        require "io/console"
        output.print("#{question} [y/N] ")
        key = input.getch.to_s
        output.puts(key)
        key.casecmp?("y")
      rescue IOError, SystemCallError
        false
      end
    end
  end
end
