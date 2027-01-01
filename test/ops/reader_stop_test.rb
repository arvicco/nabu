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
end
