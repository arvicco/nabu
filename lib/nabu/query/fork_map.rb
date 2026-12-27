# frozen_string_literal: true

require "json"
require_relative "../errors"

module Nabu
  module Query
    # A reader's CPU-bound work cut into tasks and run in forked processes
    # at once, the results gathered back in task order — for the few
    # reader answers that must touch millions of index entries or
    # megabytes of text (Query::CenturyCounts, Query::NameForms' snippets).
    #
    #   pending = ForkMap.start(tasks) { |task| result }
    #   ... the caller's own work meanwhile ...
    #   results = pending.finish        # in task order
    #
    # A child gets the parent's memory as it stood at the fork (so a task
    # may read anything already loaded) and must not touch the parent's
    # database connections: it opens its own when it needs one. Results
    # cross back as one JSON document each — arrays, strings, numbers,
    # true/false/nil (a hash comes back with string keys, so tasks return
    # pairs instead). A task that raises fails #finish with its message; a
    # caller that fails meanwhile calls #abandon, which stops and reaps
    # every child. Children leave by exit!, never running the parent's
    # exit handlers.
    class ForkMap
      class WorkerError < Nabu::Error; end

      def self.available? = Process.respond_to?(:fork)

      def self.start(tasks, &work)
        new(tasks, work)
      end

      # Forked one by one, so a fork failing partway (EAGAIN on a loaded
      # box) leaves every child already started for #abandon to reap.
      def initialize(tasks, work)
        @children = []
        quiet_sqlite_fork_warning { tasks.each { |task| @children << spawn(task, work) } }
      rescue SystemCallError
        abandon
        raise
      end

      def finish
        failures = []
        results = @children.map do |pid, reader|
          frame = reader.read
          reader.close
          Process.wait(pid)
          status, value = frame.empty? ? ["error", "worker #{pid} gave no answer"] : JSON.parse(frame)
          failures << value unless status == "ok"
          value
        end
        raise WorkerError, "a forked worker failed: #{failures.first}" unless failures.empty?

        results
      end

      def abandon
        @children.each do |pid, reader|
          reader.close
          Process.kill(:TERM, pid)
          Process.wait(pid)
        rescue SystemCallError
          nil # already gone
        end
      end

      private

      def spawn(task, work)
        reader, writer = IO.pipe
        pid = fork do
          reader.close
          writer.write(JSON.generate(outcome(task, work)))
          writer.close
        ensure
          exit!(0)
        end
        writer.close
        [pid, reader]
      end

      def outcome(task, work)
        ["ok", work.call(task)]
      rescue StandardError => e
        ["error", "#{e.class}: #{e.message}"]
      end

      # The sqlite3 gem warns when a process forks with connections open;
      # the children here never use the parent's connections.
      def quiet_sqlite_fork_warning
        return yield unless defined?(SQLite3::ForkSafety)

        previous = SQLite3::ForkSafety.instance_variable_get(:@suppress)
        SQLite3::ForkSafety.suppress_warnings!
        begin
          yield
        ensure
          SQLite3::ForkSafety.instance_variable_set(:@suppress, previous)
        end
      end
    end
  end
end
