# frozen_string_literal: true

require "open3"

module Nabu
  # Runs external commands (git, mutool, ...) with argv semantics — the program
  # and each argument are passed as separate strings and never interpreted by a
  # shell, so arguments containing spaces, $VAR, globs, etc. are passed
  # literally. Captures stdout and stderr; returns stdout on success and raises
  # Nabu::Shell::Error (carrying exit status and stderr) on nonzero exit.
  #
  #   Nabu::Shell.run("git", "-C", repo, "rev-parse", "HEAD") # => "<sha>\n"
  #
  # Never use backticks or Kernel#system for command execution — always route
  # through here.
  module Shell
    # Raised when a command exits nonzero (or cannot be spawned). Carries the
    # exit status and the captured stderr for diagnostics.
    class Error < Nabu::Error
      attr_reader :status, :stderr

      def initialize(message, status:, stderr:)
        super(message)
        @status = status
        @stderr = stderr
      end
    end

    # Nabu runs unattended by design — no subprocess may ever sit on an
    # interactive prompt (a batch sync hangs forever on one). git is the
    # known offender: cloning a NON-EXISTENT github repo over https
    # prompts for username/password on a credential-less machine instead
    # of failing (the Kanripo phantom-id report, github.com issue #147 —
    # KR1e0005 halted an Ubuntu user's whole wave). With the prompt
    # suppressed, git fails fast with "could not read Username …", which
    # the recorded-absent signatures already match.
    NON_INTERACTIVE_ENV = {
      "git" => { "GIT_TERMINAL_PROMPT" => "0" }.freeze
    }.freeze

    # The forced environment for +argv+'s program (empty for programs
    # with no interactivity to suppress).
    def self.forced_env(argv)
      NON_INTERACTIVE_ENV.fetch(File.basename(argv.first.to_s), {})
    end

    # Run +argv+ (program followed by its arguments). Returns captured stdout on
    # success; raises Nabu::Shell::Error on nonzero exit or spawn failure.
    def self.run(*argv)
      raise ArgumentError, "Shell.run requires a command" if argv.empty?

      stdout, stderr, status = Open3.capture3(forced_env(argv), *argv)
      return stdout if status.success?

      raise failure(argv, status.exitstatus, stderr)
    rescue Errno::ENOENT => e
      raise Error.new("command not found: #{argv.first} (#{e.message})", status: nil, stderr: "")
    end

    # Like run, with +input+ fed to the command's stdin and stdout returned
    # as raw bytes (binary) — for batch readers such as `git cat-file
    # --batch`, whose output carries file bodies of any encoding.
    def self.run_with_input(*argv, input:)
      raise ArgumentError, "Shell.run_with_input requires a command" if argv.empty?

      stdout, stderr, status = Open3.capture3(forced_env(argv), *argv, stdin_data: input, binmode: true)
      return stdout if status.success?

      raise failure(argv, status.exitstatus, stderr)
    rescue Errno::ENOENT => e
      raise Error.new("command not found: #{argv.first} (#{e.message})", status: nil, stderr: "")
    end

    # Like run, but streams: stdout and stderr are merged and forwarded to the
    # block line by line AS THEY ARRIVE, so long operations (a git clone) can
    # show live progress instead of several minutes of silence. Lines are split
    # on \n OR \r, so git's `--progress` updates — which overwrite the current
    # line with \r and never emit a newline until the end — forward live rather
    # than buffering until the command finishes. Everything forwarded is also
    # captured, so a nonzero exit raises the SAME Nabu::Shell::Error (with the
    # captured output as stderr) as run() would. Returns nil on success.
    #
    #   Nabu::Shell.stream("git", "clone", "--progress", url, dir) { |l| warn l }
    def self.stream(*argv, &on_line)
      raise ArgumentError, "Shell.stream requires a command" if argv.empty?

      captured = +""
      status = Open3.popen2e(forced_env(argv), *argv) do |stdin, out, wait_thread|
        stdin.close
        forward_lines(out, captured, &on_line)
        wait_thread.value
      end
      return if status.success?

      raise failure(argv, status.exitstatus, captured)
    rescue Errno::ENOENT => e
      raise Error.new("command not found: #{argv.first} (#{e.message})", status: nil, stderr: "")
    end

    # The outcome of #capture: merged stdout+stderr and the exit status.
    Capture = Data.define(:output, :status) do
      def success? = status.zero?
    end

    # Like run, but a nonzero exit is an OUTCOME to judge rather than an
    # error (the docs:verify executor expects refusal paths to fail): returns
    # a Capture with stdout and stderr merged in arrival order. +env+ merges
    # over the inherited environment (a nil value unsets the variable),
    # +chdir+ sets the working directory, +stdin_data+ is fed then closed.
    # Only a program that cannot be spawned raises.
    def self.capture(*argv, env: {}, chdir: nil, stdin_data: nil)
      raise ArgumentError, "Shell.capture requires a command" if argv.empty?

      opts = { stdin_data: stdin_data.to_s }
      opts[:chdir] = chdir if chdir
      output, status = Open3.capture2e(forced_env(argv).merge(env), *argv, **opts)
      Capture.new(output: output, status: status.exitstatus || 1)
    rescue Errno::ENOENT => e
      raise Error.new("command not found: #{argv.first} (#{e.message})", status: nil, stderr: "")
    end

    # The outcome of #capture_within: merged output, exit status, and
    # whether the ceiling was reached (the command was killed).
    Timed = Data.define(:output, :status, :timed_out) do
      def success? = !timed_out && status.zero?
    end

    # Grace between the TERM and the KILL of a timed-out process group.
    KILL_GRACE_S = 2

    # Like capture, but with a ceiling of +seconds+: the command runs in
    # its own process group, and a command still running at the ceiling
    # is sent TERM and then KILL as a group, so a child it spawned dies
    # with it (a reader command left running past the ceiling once held
    # its process for minutes). Returns a Timed with whatever was printed.
    def self.capture_within(*argv, seconds:, env: {}, chdir: nil)
      raise ArgumentError, "Shell.capture_within requires a command" if argv.empty?

      opts = { pgroup: true }
      opts[:chdir] = chdir if chdir
      Open3.popen2e(forced_env(argv).merge(env), *argv, **opts) do |stdin, out, waiter|
        stdin.close
        captured = +""
        reader = Thread.new do
          forward_lines(out, captured)
        rescue IOError
          nil # closed under us after the grace: what arrived is kept
        end
        timed_out = waiter.join(seconds).nil?
        kill_group(waiter) if timed_out
        reader.join(KILL_GRACE_S) || out.close
        Timed.new(output: captured.dup.force_encoding(Encoding::UTF_8).scrub("�"), status: waiter.value.exitstatus || 1,
                  timed_out: timed_out)
      end
    rescue Errno::ENOENT => e
      raise Error.new("command not found: #{argv.first} (#{e.message})", status: nil, stderr: "")
    end

    # A long-lived child for the length of the block (the scenario runner's
    # front-end server): +argv+ runs in its own process group with stdout
    # and stderr merged; the block receives a Background session to read
    # its lines with a wait, and when the block ends — normally or by an
    # exception — the group is sent TERM and then KILL. Returns the block's
    # value; only a program that cannot be spawned raises.
    def self.background(*argv, env: {}, chdir: nil)
      raise ArgumentError, "Shell.background requires a command" if argv.empty?
      raise ArgumentError, "Shell.background requires a block" unless block_given?

      opts = { pgroup: true }
      opts[:chdir] = chdir if chdir
      Open3.popen2e(forced_env(argv).merge(env), *argv, **opts) do |stdin, out, waiter|
        stdin.close
        session = Background.new(out: out, pid: waiter.pid)
        begin
          yield session
        ensure
          kill_group(waiter) if waiter.alive?
          session.close
        end
      end
    rescue Errno::ENOENT => e
      raise Error.new("command not found: #{argv.first} (#{e.message})", status: nil, stderr: "")
    end

    # The reading end of a background child: its merged output, drained
    # line by line on a thread (so the child never blocks on a full pipe).
    class Background
      attr_reader :pid

      def initialize(out:, pid:)
        @pid = pid
        @out = out
        @lines = Queue.new
        @reader = Thread.new do
          out.each_line { |line| @lines << line.dup.force_encoding(Encoding::UTF_8).scrub("�").chomp }
        rescue IOError
          nil # closed under us at the stop
        ensure
          @lines.close
        end
      end

      # The next line, or nil when none arrives within +within+ seconds or
      # the child has ended.
      def read_line(within:)
        @lines.pop(timeout: within)
      end

      def close
        @reader.join(KILL_GRACE_S) || @out.close
      end
    end

    def self.kill_group(waiter)
      %w[TERM KILL].each do |signal|
        Process.kill(signal, -waiter.pid)
        break if waiter.join(KILL_GRACE_S)
      rescue Errno::ESRCH, Errno::EPERM
        # the group is gone already (macOS answers EPERM for a group whose
        # only member has exited and is not yet reaped)
        break
      end
    end
    private_class_method :kill_group

    # A line-oriented REQUEST/RESPONSE session with one long-lived
    # subprocess (P84-1: the stanza lemma worker — model load costs ~10s,
    # so the enricher keeps ONE worker alive and feeds it batches). The
    # block receives a Duplex session (#write_line / #read_line); stderr is
    # drained concurrently and carried onto the Error whether the worker
    # exits nonzero, dies mid-protocol, or ends before answering. Returns
    # the block's value on clean exit.
    #
    #   Shell.duplex(python, "worker.py") do |w|
    #     w.write_line(request_json)
    #     JSON.parse(w.read_line)
    #   end
    def self.duplex(*argv)
      raise ArgumentError, "Shell.duplex requires a command" if argv.empty?
      raise ArgumentError, "Shell.duplex requires a block" unless block_given?

      captured = +""
      Open3.popen3(*argv) do |stdin, stdout, stderr, wait_thread|
        drain = Thread.new do
          stderr.each_line { |line| captured << line }
        rescue IOError
          # A block-raised exception unwinds popen3, which closes stderr
          # under us — the drain has captured everything it could.
          nil
        end
        on_death = lambda do |reason|
          stdin.close unless stdin.closed?
          status = wait_thread.value
          drain.join
          raise failure(argv, status.exitstatus, captured, prefix: reason)
        end
        result = yield Duplex.new(stdin: stdin, stdout: stdout, on_death: on_death)
        stdin.close unless stdin.closed?
        status = wait_thread.value
        drain.join
        raise failure(argv, status.exitstatus, captured) unless status.success?

        result
      end
    rescue Errno::ENOENT => e
      raise Error.new("command not found: #{argv.first} (#{e.message})", status: nil, stderr: "")
    end

    # The two ends of a duplex session. Any sign the worker is gone (EPIPE
    # on write, EOF on read) routes to +on_death+, which raises a
    # Shell::Error carrying the worker's stderr — the protocol never
    # returns a half-truth.
    class Duplex
      def initialize(stdin:, stdout:, on_death:)
        @stdin = stdin
        @stdout = stdout
        @on_death = on_death
      end

      def write_line(line)
        @stdin.puts(line)
        @stdin.flush
      rescue Errno::EPIPE
        @on_death.call("worker closed its input pipe")
      end

      def read_line
        line = @stdout.gets
        @on_death.call("worker ended before answering") if line.nil?
        line.chomp
      end
    end

    # The message names the command AND (bounded, one line) what it said —
    # P77-r12: a bare "command failed (exit 1): rsync" hid an out-of-disk
    # condition; the stderr was captured, carried, and shown nowhere. The
    # full untruncated stderr still rides on the error object.
    DETAIL_CHARS = 300

    def self.failure(argv, exitstatus, stderr, prefix: "command failed")
      message = "#{prefix} (exit #{exitstatus}): #{argv.first}"
      # P78-r4: stderr is UNTRUSTED BYTES (unzip echoes junk-named zip
      # members raw — the goryeosa-jeoryo CP949 crash); scrub before any
      # string surgery or the message builder masks the real failure.
      # The 2026-11-17 twin: stream's captured buffer can arrive tagged
      # ASCII-8BIT (one binary chunk re-tags it), and scrub on BINARY is
      # a NO-OP — force UTF-8 first so the scrub actually fires.
      detail = stderr.to_s.dup.force_encoding(Encoding::UTF_8).scrub("�").strip.gsub(/\s+/, " ")
      message << " — #{detail[0, DETAIL_CHARS]}" unless detail.empty?
      Error.new(message, status: exitstatus, stderr: stderr)
    end
    private_class_method :failure

    # Drain +io+ to EOF, appending every byte to +captured+ and (if a block was
    # given) yielding each \n- or \r-terminated line as it arrives, plus any
    # unterminated trailing fragment at EOF.
    def self.forward_lines(io, captured, &on_line)
      buffer = +""
      begin
        loop do
          chunk = io.readpartial(4096)
          captured << chunk
          next unless on_line

          buffer << chunk
          while (index = buffer.index(/[\r\n]/))
            on_line.call(buffer.slice!(0..index))
          end
        end
      rescue EOFError
        nil
      end
      on_line.call(buffer) if on_line && !buffer.empty?
    end
    private_class_method :forward_lines
  end
end
