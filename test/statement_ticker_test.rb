# frozen_string_literal: true

require "test_helper"
require "tempfile"
require "nabu/statement_ticker"

# Progress ticks across work that holds Ruby's lock for minutes (one
# SQLite statement): the ticker is a forked child, so it ticks while the
# parent cannot run a thread.
class StatementTickerTest < Minitest::Test
  def output
    file = Tempfile.new("ticker")
    file.sync = true
    yield file
    File.read(file.path)
  ensure
    file&.close!
  end

  # A busy loop holds the lock the way a long statement does: no thread
  # of this process could tick through it.
  def busy(seconds)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
    nil until Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline
  end

  def test_it_names_each_stage_and_ticks_while_one_runs_long
    text = output do |io|
      Nabu::StatementTicker.watch(io: io, every: 0.05) do |ticker|
        ticker.stage("lemma rollup")
        busy(0.4)
        ticker.stage("date curve")
      end
    end
    lines = text.lines(chomp: true)

    assert_equal "  lemma rollup …", lines.first
    ticks = lines.grep(/\A  … lemma rollup: still running, \S+ in this stage, \S+ in all\z/)
    assert_operator ticks.size, :>=, 2, text
    assert_includes lines, "  date curve …"
  end

  # A caller that already printed the stage line (the sync's progress
  # reporter) asks for the ticks alone; +lead+ prefixes each tick (the
  # terminal's line erase, so a tick replaces an open \r stage line).
  def test_ticks_alone_without_the_stage_line_and_with_a_lead
    text = output do |io|
      Nabu::StatementTicker.watch(io: io, every: 0.05, announce: false, lead: ">") do |ticker|
        ticker.stage("analyze: x")
        busy(0.3)
      end
    end
    lines = text.lines(chomp: true)

    refute_includes lines, "  analyze: x …"
    refute_empty lines
    assert lines.all? { |line| line.match?(/\A>  … analyze: x: still running, \S+ in this stage, \S+ in all\z/) }, text
  end

  def test_no_tick_before_the_first_stage_and_nothing_after_the_block
    text = output do |io|
      Nabu::StatementTicker.watch(io: io, every: 0.05) { busy(0.2) }
      sleep 0.15
    end
    assert_equal "", text
  end

  def test_the_block_value_and_its_exception_pass_through
    output do |io|
      assert_equal 42, Nabu::StatementTicker.watch(io: io, every: 1) { 42 }
      assert_raises(ArgumentError) { Nabu::StatementTicker.watch(io: io, every: 1) { raise ArgumentError, "x" } }
    end
  end

  # The ticker forks while the caller holds a writable connection (the
  # analyze stage of every sync); the sqlite3 gem warns about it in the
  # child. The child only reads a pipe and prints, so the warning is noise.
  def test_the_fork_stays_silent_about_an_inherited_writable_connection
    skip "sqlite3 gem without fork safety" unless defined?(SQLite3::ForkSafety)

    dir = Dir.mktmpdir
    held = SQLite3::Database.new(File.join(dir, "held-writable.sqlite3"))
    _out, err = capture_subprocess_io do
      output { |io| Nabu::StatementTicker.watch(io: io, every: 1) { 42 } }
    end
    refute_match(/inherited from a forked process/, err)
  ensure
    held&.close
    FileUtils.rm_rf(dir) if dir
  end
end
