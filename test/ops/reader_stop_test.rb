# frozen_string_literal: true

require "test_helper"
require "nabu/ops/reader_stop"

# Nabu::Ops::ReaderStop — the rebuild's stop of the library's own reader
# servers (`nabu server`, `nabu mcp`) that pin the files it drops. The
# process probe and the signal are faked: no real process is touched.
class ReaderStopTest < Minitest::Test
  R = Nabu::Ops::ReaderStop

  def setup
    @signals = []
    @alive = {}
  end

  def kill = ->(signal, pid) { @signals << [signal, pid] }
  def alive = ->(pid) { @alive.fetch(pid, false) }
  def sleeper = ->(_seconds) {}

  def test_each_reader_gets_a_term_and_is_waited_for_until_it_exits
    polls = 0
    probe = lambda do |pid|
      polls += 1
      pid == 7 && polls < 4 # pid 7 exits after a few polls; pid 8 at once
    end

    result = R.stop!([7, 8], kill: kill, alive: probe, sleeper: sleeper)

    assert_equal [["TERM", 7], ["TERM", 8]], @signals
    assert_equal [7, 8], result.stopped
    assert_empty result.survivors
    assert result.all_stopped?
  end

  def test_a_reader_that_outlives_the_wait_is_reported_never_killed_harder
    @alive[9] = true

    result = R.stop!([9], kill: kill, alive: alive, sleeper: sleeper, wait: 1)

    assert_equal [["TERM", 9]], @signals, "one TERM; never a KILL"
    assert_equal [9], result.survivors
    refute result.all_stopped?
  end

  def test_a_reader_already_gone_counts_as_stopped_and_one_not_ours_is_refused
    signal = lambda do |_signal, pid|
      raise Errno::ESRCH if pid == 1
      raise Errno::EPERM if pid == 2
    end

    result = R.stop!([1, 2], kill: signal, alive: alive, sleeper: sleeper)

    assert_equal [1], result.stopped
    assert_equal [2], result.refused
    refute result.all_stopped?
  end

  def test_the_question_is_asked_only_at_a_terminal
    refute R.ask_one_key("Stop them?", input: StringIO.new("y"), output: StringIO.new),
           "no terminal: nothing is asked, the answer is no"
  end

  # What a stopped reader needs to start again: its words, its port
  # pinned, no browser; a stdio `nabu mcp` is its client's to start.
  def test_capture_reads_each_readers_command_line_directory_and_port
    lines = { 1 => "ruby bin/nabu server --bind 0.0.0.0", 2 => "ruby bin/nabu mcp",
              3 => "ruby bin/nabu mcp --http", 4 => "" }
    readers = R.capture([1, 2, 3, 4], args: lines.method(:fetch), cwd: ->(_pid) { "/lib" },
                                      port: ->(pid) { { 1 => 8790, 3 => 8799 }[pid] })
    assert_equal [1, 2, 3], readers.map(&:pid), "an unreadable command line is left out"
    server, stdio, http = readers
    assert_equal %w[ruby bin/nabu server --bind 0.0.0.0 --port 8790 --no-browser], server.argv
    assert_equal "http://0.0.0.0:8790/", server.address
    assert_equal :server, server.kind
    assert_equal :client_mcp, stdio.kind
    assert_equal :server, http.kind, "an HTTP mcp server is started by a person: the rebuild restarts it"
    assert_equal %w[ruby bin/nabu mcp --http --port 8799], http.argv
  end

  def test_restart_starts_servers_names_client_readers_and_never_raises
    server = R::Reader.new(pid: 1, argv: %w[ruby bin/nabu server --no-browser], cwd: "/lib", kind: :server,
                           address: "http://127.0.0.1:8790/")
    stdio = R::Reader.new(pid: 2, argv: %w[ruby bin/nabu mcp], cwd: "/lib", kind: :client_mcp, address: nil)
    lines = R.restart!([server, stdio], log: File::NULL, spawn: ->(_argv, _cwd, _log) { 77 })
    assert_equal "restarted `bin/nabu server` (was pid 1, now pid 77) — http://127.0.0.1:8790/", lines.first
    assert_match(/not restarted: it comes back at the client's next call/, lines.last)
    failed = R.restart!([server], log: File::NULL, spawn: ->(*) { raise Errno::EACCES, "ruby" })
    assert_match(/could not restart pid 1 .* — start it by hand/, failed.first)
  end
end
