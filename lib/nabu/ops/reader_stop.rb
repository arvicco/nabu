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

      # A stopped reader as it must be started again: +argv+ (its command
      # line, word by word, with the port it listened on pinned and the
      # browser left closed), +cwd+ (its working directory), +kind+
      # (:server — `nabu server`, `nabu mcp --http` — restarted by the
      # rebuild; :client_mcp — a stdio `nabu mcp` its client spawned,
      # which comes back at the client's next call), +address+ (what it
      # served, nil when unknown). The restart inherits the rebuild's own
      # environment: the same user, checkout and settings file.
      Reader = Data.define(:pid, :argv, :cwd, :kind, :address)

      SERVER = %r{(?:\A|[\s/])nabu\s+server\b}
      HTTP_MCP = %r{(?:\A|[\s/])nabu\s+mcp\b.*--http\b}

      module_function

      # Read each reader's command line, working directory and listening
      # port BEFORE it is stopped. The probes are seams (the real ones
      # read `ps` and `lsof`); a reader whose command line cannot be read
      # is left out (it is stopped, and reported not restartable).
      def capture(pids, args: method(:ps_args), cwd: method(:lsof_cwd), port: method(:lsof_port))
        pids.filter_map do |pid|
          line = args.call(pid).to_s.strip
          next if line.empty?

          kind = line.match?(SERVER) || line.match?(HTTP_MCP) ? :server : :client_mcp
          listening = port.call(pid)
          argv = restart_argv(line.split(/\s+/), listening, server: line.match?(SERVER))
          host = line[/--bind[= ](\S+)/, 1] || "127.0.0.1"
          Reader.new(pid: pid, argv: argv, cwd: cwd.call(pid), kind: kind,
                     address: listening && "http://#{host}:#{listening}/")
        end
      end

      # The words to start it again: the port it had pinned (a server that
      # picked a free one gets the same back), and `nabu server` without
      # opening a browser.
      def restart_argv(words, port, server:)
        argv = words.dup
        argv += ["--port", port.to_s] if port && argv.none? { |word| word.start_with?("--port") }
        argv << "--no-browser" if server && !argv.include?("--no-browser")
        argv
      end

      # Start every stopped :server reader again, detached (its own
      # process group, its output to +log+), and say one line each; a
      # client-spawned `nabu mcp` is named as coming back by itself. Never
      # raises: a reader that cannot be started is one plain line.
      def restart!(readers, log:, spawn: method(:spawn_detached))
        readers.map do |reader|
          if reader.kind == :client_mcp
            next "pid #{reader.pid} (`nabu mcp`, started by its client) — not restarted: it comes back at " \
                 "the client's next call"
          end

          pid = spawn.call(reader.argv, reader.cwd, log)
          "restarted `#{reader.argv.drop_while { |word| !word.end_with?('nabu') }.first(2).join(' ')}` " \
            "(was pid #{reader.pid}, now pid #{pid})#{" — #{reader.address}" if reader.address}"
        rescue SystemCallError, ArgumentError => e
          "could not restart pid #{reader.pid} (`#{reader.argv.join(' ')}`): #{e.message} — start it by hand"
        end
      end

      def spawn_detached(argv, cwd, log)
        pid = Process.spawn(*argv, chdir: cwd || Dir.pwd, pgroup: true, in: File::NULL,
                                   out: [log, "a"], err: [log, "a"])
        Process.detach(pid)
        pid
      end

      def ps_args(pid)
        Shell.run("ps", "-o", "args=", "-p", pid.to_s).strip
      rescue Shell::Error
        nil
      end

      def lsof_cwd(pid)
        Shell.run("lsof", "-a", "-p", pid.to_s, "-d", "cwd", "-Fn").lines.find { |l| l.start_with?("n") }&.then do |l|
          l[1..].strip
        end
      rescue Shell::Error
        nil
      end

      def lsof_port(pid)
        line = Shell.run("lsof", "-a", "-p", pid.to_s, "-iTCP", "-sTCP:LISTEN", "-P", "-n", "-Fn")
                    .lines.find { |l| l.start_with?("n") }
        line && line[/:(\d+)\s*\z/, 1]&.to_i
      rescue Shell::Error
        nil
      end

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
