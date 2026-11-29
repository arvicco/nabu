# frozen_string_literal: true

require "rbconfig"

module Nabu
  module Ops
    # The ONE way a long run leaves its starter (architecture §19/§20): the
    # trickle's crawl child and the long-run control surface's load child
    # both start here.
    #
    # A FRESH ruby (spawn), not a fork of the starting process — a forked
    # macOS process inherits whatever the parent initialized (rake, bundler,
    # any native extension's runtime) and fork-safety there is not ours to
    # vouch for; spawn starts clean, returns the pid at once and lets the
    # parent report and exit. The child's entry calls setsid itself, so it
    # survives the starting terminal or agent session (and its pid is its
    # process group: a stop can signal the run with everything it spawned);
    # Process.detach reaps it should the parent outlive it. stdout/stderr
    # append to the run's log, so a crash's backtrace lands there.
    # (Nabu::Shell captures and waits — the one thing a detach must not do.)
    module DetachedSpawn
      LIB = File.expand_path("../..", __dir__)
      ROOT = File.expand_path("..", LIB)
      # const: seconds a starter watches a fresh child before reporting it started
      SETTLE = 3
      POLL = 0.5

      module_function

      # Spawn `ruby -I lib -e SCRIPT ARGS…` detached from this process,
      # its output appended to +log+; returns the pid.
      def spawn(script:, args:, log:)
        pid = Process.spawn(RbConfig.ruby, "-I", LIB, "-e", script, *args.map(&:to_s),
                            chdir: ROOT, in: File::NULL, out: [log, "a"], err: [log, "a"])
        Process.detach(pid)
        pid
      end

      # Did +pid+ survive its first +seconds+? (A child that dies at birth
      # is reported with its log tail instead of a false "started".)
      def settled?(pid, alive:, sleeper:, seconds: SETTLE)
        (seconds / POLL).ceil.times do
          return false unless alive.call(pid)

          sleeper.call(POLL)
        end
        alive.call(pid)
      end

      # Did +pid+ exit within +seconds+?
      def exited_within?(pid, seconds, alive:, sleeper:)
        (seconds / POLL).ceil.times do
          return true unless alive.call(pid)

          sleeper.call(POLL)
        end
        !alive.call(pid)
      end
    end
  end
end
