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
end
