# frozen_string_literal: true

require "test_helper"

class ShellTest < Minitest::Test
  def test_success_returns_stdout
    assert_equal "hello\n", Nabu::Shell.run("/bin/echo", "hello")
  end

  # Nabu runs unattended: git must never sit on an interactive
  # credential prompt (the Kanripo phantom-repo report — a clone of a
  # non-existent github repo prompts on a credential-less machine and
  # halts the whole wave). The forced env suppresses the prompt so the
  # clone fails fast into the recorded-absent path.
  def test_git_runs_with_terminal_prompts_forced_off
    assert_equal({ "GIT_TERMINAL_PROMPT" => "0" }, Nabu::Shell.forced_env(%w[git clone x]))
    assert_equal({ "GIT_TERMINAL_PROMPT" => "0" }, Nabu::Shell.forced_env(["/usr/bin/git", "fetch"]))
    assert_empty Nabu::Shell.forced_env(["/bin/echo", "hello"])
    # The env must not break normal git invocations.
    assert_match(/\Agit version /, Nabu::Shell.run("git", "--version"))
  end

  def test_nonzero_exit_raises_with_status_and_stderr
    error = assert_raises(Nabu::Shell::Error) do
      Nabu::Shell.run("/usr/bin/false")
    end
    refute_equal 0, error.status
    assert_respond_to error, :stderr
  end

  def test_stderr_is_captured_in_error
    # Emit to stderr and exit nonzero via a shell we invoke *as an argv program*,
    # not by letting Shell.run interpret a string.
    error = assert_raises(Nabu::Shell::Error) do
      Nabu::Shell.run("/bin/sh", "-c", "printf 'kaboom' >&2; exit 3")
    end
    assert_equal 3, error.status
    assert_equal "kaboom", error.stderr
  end

  # P77-r12: a bare "command failed (exit 1): rsync" hid an out-of-disk
  # condition for a whole night — the stderr was captured, carried on the
  # error object, and shown nowhere. The MESSAGE now speaks it too.
  def test_the_error_message_carries_the_stderr_detail
    error = assert_raises(Nabu::Shell::Error) do
      Nabu::Shell.run("/bin/sh", "-c", "printf 'rsync: No space left on device (28)' >&2; exit 1")
    end
    assert_includes error.message, "command failed (exit 1)"
    assert_includes error.message, "No space left on device"
  end

  def test_the_stream_error_message_carries_the_captured_detail
    error = assert_raises(Nabu::Shell::Error) do
      Nabu::Shell.stream("/bin/sh", "-c", "printf 'fatal: repository vanished\\n'; exit 128")
    end
    assert_includes error.message, "repository vanished"
  end

  # P78-r4 (the goryeosa-jeoryo live crash): unzip's stderr carried a
  # CP949-mojibake member name — raw bytes invalid in UTF-8 — and the
  # message builder's String#strip raised Encoding::CompatibilityError,
  # MASKING the real failure. The detail lane scrubs; the stderr attr
  # keeps the raw bytes.
  def test_invalid_utf8_stderr_never_crashes_the_message_builder
    # Emit REAL invalid bytes via ruby — /bin/sh printf does not interpret
    # \xHH escapes on every platform (dash doesn't; the CI Linux lesson).
    error = assert_raises(Nabu::Shell::Error) do
      Nabu::Shell.run(RbConfig.ruby, "-e",
                      'STDERR.write("bad name: \xB0\xED\xB7\xC1.jpg".b); exit 50')
    end
    assert_includes error.message, "command failed (exit 50)"
    assert_includes error.message, "bad name:", "the readable part of the detail survives"
    assert error.message.valid_encoding?, "the MESSAGE is always valid UTF-8"
    refute error.stderr.valid_encoding?, "the raw stderr bytes still ride the error object untouched"
  end

  # The STREAM path's twin (the wellcome rail live crash, 2026-11-17):
  # stream's captured buffer takes IO chunks, and one binary chunk
  # re-tags the whole buffer ASCII-8BIT — on which String#scrub is a
  # NO-OP (every byte is "valid" in BINARY), so the message builder
  # crashed with Encoding::CompatibilityError while REPORTING a lock
  # refusal, masking it. The detail lane must force UTF-8 before the
  # scrub, whatever encoding the captured bytes arrived under.
  def test_stream_with_invalid_utf8_output_never_crashes_the_message_builder
    error = assert_raises(Nabu::Shell::Error) do
      lines = []
      Nabu::Shell.stream(RbConfig.ruby, "-e",
                         'STDOUT.write("locked: \xB0\xED\xB7\xC1\n".b); exit 7') { |line| lines << line }
    end
    assert_includes error.message, "command failed (exit 7)"
    assert_includes error.message, "locked:", "the readable part of the detail survives"
    assert error.message.valid_encoding?, "the MESSAGE is always valid UTF-8"
  end

  def test_multiline_stderr_flattens_to_one_bounded_message_line
    script = "i=0; while [ $i -lt 99 ]; do printf 'line %s of noise\\n' $i >&2; i=$((i+1)); done; exit 2"
    error = assert_raises(Nabu::Shell::Error) do
      Nabu::Shell.run("/bin/sh", "-c", script)
    end
    refute_includes error.message, "\n", "the message stays a single line"
    assert_operator error.message.length, :<=, 400, "the detail is bounded, never a dump"
    assert_equal 99, error.stderr.lines.size, "the FULL stderr still rides on the error object"
  end

  def test_arguments_are_passed_literally_not_shell_expanded
    # A shell would expand $HOME and split on the space; argv semantics must not.
    literal = "a b $HOME"
    assert_equal "#{literal}\n", Nabu::Shell.run("/bin/echo", literal)
  end

  def test_unknown_command_raises_nabu_error
    assert_raises(Nabu::Error) do
      Nabu::Shell.run("/nonexistent/nabu-definitely-not-here")
    end
  end

  # --- stream -------------------------------------------------------------

  def test_stream_forwards_each_line_as_it_arrives
    lines = []
    result = Nabu::Shell.stream("/bin/sh", "-c", "printf 'one\\ntwo\\nthree\\n'") { |line| lines << line }
    assert_nil result, "stream returns nil on success"
    assert_equal "one\ntwo\nthree\n".lines, lines
  end

  def test_stream_merges_stderr_into_the_forwarded_stream
    # git writes progress to stderr; popen2e must merge it into the block.
    lines = []
    Nabu::Shell.stream("/bin/sh", "-c", "printf 'out\\n'; printf 'err\\n' >&2") { |line| lines << line }
    assert_includes lines, "out\n"
    assert_includes lines, "err\n"
  end

  def test_stream_splits_on_carriage_return_so_progress_forwards_live
    # git --progress overwrites with \r and no trailing newline until the end.
    lines = []
    Nabu::Shell.stream("/bin/sh", "-c", "printf '10%%\\r50%%\\r100%%\\n'") { |line| lines << line }
    assert_equal ["10%\r", "50%\r", "100%\n"], lines
  end

  def test_stream_yields_unterminated_trailing_fragment
    lines = []
    Nabu::Shell.stream("/bin/sh", "-c", "printf 'no-newline'") { |line| lines << line }
    assert_equal ["no-newline"], lines
  end

  def test_stream_raises_shell_error_with_captured_output_on_failure
    lines = []
    error = assert_raises(Nabu::Shell::Error) do
      Nabu::Shell.stream("/bin/sh", "-c", "printf 'partial\\nkaboom\\n'; exit 4") { |line| lines << line }
    end
    assert_equal 4, error.status
    # Everything forwarded is also captured for the error diagnostic.
    assert_equal "partial\nkaboom\n", error.stderr
    assert_equal "partial\nkaboom\n".lines, lines
  end

  def test_stream_without_a_block_still_runs_and_checks_exit_status
    assert_nil Nabu::Shell.stream("/bin/sh", "-c", "printf 'ignored\\n'")
    assert_raises(Nabu::Shell::Error) { Nabu::Shell.stream("/usr/bin/false") }
  end

  def test_stream_unknown_command_raises_nabu_error
    assert_raises(Nabu::Error) do
      Nabu::Shell.stream("/nonexistent/nabu-definitely-not-here") { |line| line }
    end
  end

  # -- duplex (P84-1): a long-lived request/response subprocess session --

  UPCASE_WORKER = "STDOUT.sync = true; while (l = STDIN.gets); puts l.upcase; end"

  def test_duplex_exchanges_lines_with_a_long_lived_subprocess
    result = Nabu::Shell.duplex(RbConfig.ruby, "-e", UPCASE_WORKER) do |session|
      session.write_line("ping")
      first = session.read_line
      session.write_line("pong")
      [first, session.read_line]
    end
    assert_equal %w[PING PONG], result
  end

  def test_duplex_raises_on_nonzero_exit_carrying_stderr
    error = assert_raises(Nabu::Shell::Error) do
      Nabu::Shell.duplex(RbConfig.ruby, "-e", 'warn "boom detail"; exit 3', &:read_line)
    end
    assert_equal 3, error.status
    assert_match(/boom detail/, error.stderr)
  end

  def test_duplex_read_after_worker_death_names_the_stderr
    error = assert_raises(Nabu::Shell::Error) do
      Nabu::Shell.duplex(RbConfig.ruby, "-e", 'warn "died at startup"; exit 0', &:read_line)
    end
    assert_match(/died at startup/, error.message)
  end

  def test_duplex_unknown_command_raises_nabu_error
    assert_raises(Nabu::Error) do
      Nabu::Shell.duplex("/nonexistent/nabu-definitely-not-here", &:read_line)
    end
  end

  # capture: the verdict-taking form (docs:verify) — a nonzero exit is an
  # outcome to judge, not an error; output is stdout+stderr merged; stdin,
  # cwd and env overrides (nil unsets) are honored.
  def test_capture_returns_merged_output_and_status_without_raising
    Dir.mktmpdir do |dir|
      result = Nabu::Shell.capture("/bin/sh", "-c", 'pwd; echo "$NABU_X|$HOME_X"; cat; echo err >&2; exit 3',
                                   chdir: dir, stdin_data: "piped\n",
                                   env: { "NABU_X" => "set", "HOME_X" => nil })

      assert_equal 3, result.status
      lines = result.output.lines.map(&:chomp)
      assert_equal File.realpath(dir), File.realpath(lines[0])
      assert_equal ["set|", "piped", "err"], lines[1..]
    end
  end

  def test_capture_of_a_missing_program_raises
    assert_raises(Nabu::Shell::Error) { Nabu::Shell.capture("/nonexistent/nabu-not-here") }
  end

  # capture_within: capture with a ceiling — a command still running at
  # the ceiling is killed with its whole process group (a child it
  # spawned too) and the outcome says so, keeping what it printed.
  def test_capture_within_returns_output_and_status_under_the_ceiling
    result = Nabu::Shell.capture_within("/bin/sh", "-c", "echo out; echo err >&2; exit 2", seconds: 5)

    assert_equal 2, result.status
    refute result.timed_out
    assert_equal %w[out err], result.output.lines.map(&:chomp)
  end

  def test_capture_within_kills_the_process_group_at_the_ceiling
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    result = Nabu::Shell.capture_within("/bin/sh", "-c", "echo early; sleep 30 & sleep 30", seconds: 0.5)
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

    assert result.timed_out
    refute_predicate result, :success?
    assert_equal "early\n", result.output
    assert_operator elapsed, :<, 10
  end

  def test_capture_within_of_a_missing_program_raises
    assert_raises(Nabu::Shell::Error) { Nabu::Shell.capture_within("/nonexistent/nabu-not-here", seconds: 1) }
  end

  def test_background_reads_lines_and_stops_the_group_when_the_block_ends
    pid = nil
    value = Nabu::Shell.background("/bin/sh", "-c", "echo first; echo second; sleep 30 & sleep 30") do |session|
      pid = session.pid
      assert_equal "first", session.read_line(within: 5)
      assert_equal "second", session.read_line(within: 5)
      assert_nil session.read_line(within: 0.2), "nothing more within the wait"
      :done
    end
    assert_equal :done, value
    assert_raises(Errno::ESRCH) { Process.kill(0, pid) }
  end

  def test_background_stops_the_child_even_when_the_block_raises
    pid = nil
    assert_raises(RuntimeError) do
      Nabu::Shell.background("/bin/sh", "-c", "sleep 30") do |session|
        pid = session.pid
        raise "boom"
      end
    end
    assert_raises(Errno::ESRCH) { Process.kill(0, pid) }
  end

  def test_background_read_line_is_nil_after_the_child_ends
    Nabu::Shell.background("/bin/sh", "-c", "exit 3") do |session|
      assert_nil session.read_line(within: 5)
    end
  end

  def test_background_of_a_missing_program_raises
    assert_raises(Nabu::Shell::Error) { Nabu::Shell.background("/nonexistent/nabu-not-here") { flunk } }
  end
end
