# frozen_string_literal: true

require "test_helper"
require "stringio"
require "nabu/byte_progress"

# Nabu::ByteProgress: the one live line of a pass over bytes (the box
# transfer's copy, digest and check) — where it is, how much is done, how
# fast, how long is left. A stepped clock; no sleeping, no terminal.
class ByteProgressTest < Minitest::Test
  GIB = 1024**3
  MIB = 1024**2

  class FakeTty < StringIO
    def tty? = true
  end

  def setup
    @now = 0.0
    @clock = -> { @now }
  end

  def progress(io, width: 200)
    Nabu::ByteProgress.new(io: io, clock: @clock, width: -> { width })
  end

  def test_the_line_names_path_position_bytes_percent_rate_time_left_and_elapsed
    bar = progress(FakeTty.new)
    bar.phase("copy", total: 10 * GIB, count: 4)
    bar.entry("canonical/openiti", bytes: 4 * GIB)
    @now = 10.0
    bar.add(2 * GIB)

    assert_equal "copy 1/4 canonical/openiti · 2.0 GiB of 10.0 GiB · 20% · 204.8 MiB/s · ~40s left · 10s", bar.line
  end

  def test_no_rate_or_time_left_is_claimed_in_the_first_seconds
    bar = progress(FakeTty.new)
    bar.phase("copy", total: GIB, count: 1)
    bar.entry("local", bytes: GIB)
    @now = 2.0
    bar.add(100 * MIB)

    assert_equal "copy 1/1 local · 100.0 MiB of 1.0 GiB · 9% · 2s", bar.line
  end

  def test_an_entry_settles_at_its_full_size_and_never_counts_for_more
    bar = progress(FakeTty.new)
    bar.phase("copy", total: 3 * GIB, count: 2)
    bar.entry("a", bytes: GIB)
    bar.add(5 * GIB)

    assert_includes bar.line, "1.0 GiB of 3.0 GiB", "an entry counts for no more than its size"

    bar.entry("b", bytes: 2 * GIB)

    assert_includes bar.line, "copy 2/2 b · 1.0 GiB of 3.0 GiB"

    bar.entry_done

    assert_includes bar.line, "3.0 GiB of 3.0 GiB · 100%", "files already there count as done"
  end

  def test_without_a_total_the_line_drops_percent_and_time_left_only
    bar = progress(FakeTty.new)
    bar.phase("receive", total: nil, count: 3)
    bar.entry("canonical/niupepa")
    @now = 10.0
    bar.add(50 * MIB)

    assert_equal "receive 1/3 canonical/niupepa · 50.0 MiB · 5.0 MiB/s · 10s", bar.line
  end

  def test_a_terminal_line_is_rewritten_in_place_and_fits_one_row
    io = FakeTty.new
    bar = progress(io, width: 60)
    bar.phase("copy", total: GIB, count: 1)
    bar.entry("canonical/a-very-long-source-name/with/a/deep/path/inside", bytes: GIB)

    last = io.string.split("\r\e[K").last

    assert_operator last.length, :<=, 59
    assert_includes last, "path/inside", "the tail of the path is what stays"
    assert_includes last, "0 B of 1.0 GiB", "the counters stay whole"
    refute_includes io.string, "\n", "nothing scrolls while the pass runs"
  end

  def test_rewrites_are_throttled_on_a_terminal
    io = FakeTty.new
    bar = progress(io)
    bar.phase("copy", total: GIB, count: 1)
    bar.entry("local", bytes: GIB)
    before = io.string.count("\r")
    50.times { bar.add(1024) }

    assert_equal before, io.string.count("\r"), "no rewrite inside the interval"

    @now = 1.0
    bar.add(1024)

    assert_equal before + 1, io.string.count("\r")
  end

  def test_off_a_terminal_one_plain_line_per_interval
    io = StringIO.new
    bar = progress(io)
    bar.phase("digest", total: GIB, count: 2)
    bar.entry("local", bytes: GIB / 2)
    bar.add(MIB)
    @now = 31.0
    bar.add(MIB)
    @now = 40.0
    bar.add(MIB)
    @now = 62.0
    bar.add(MIB)

    lines = io.string.lines

    assert_equal 3, lines.size, "the opening line, then one per 30 seconds"
    assert(lines.all? { |line| line.start_with?("  digest ") })
    refute_includes io.string, "\r"
  end

  def test_finish_leaves_a_durable_summary_with_the_measured_rate
    io = StringIO.new
    bar = progress(io)
    bar.phase("copy", total: 2 * GIB, count: 2)
    bar.entry("a", bytes: GIB)
    bar.entry("b", bytes: GIB)
    @now = 64.0
    bar.finish

    assert_equal "  copy: 2 path(s), 2.0 GiB in 1m04s (32.0 MiB/s)\n", io.string.lines.last
  end

  def test_a_new_phase_closes_the_open_one
    io = StringIO.new
    bar = progress(io)
    bar.phase("copy", total: GIB, count: 1)
    bar.entry("a", bytes: GIB)
    @now = 4.0
    bar.phase("digest", total: GIB, count: 1)

    assert_includes io.string, "  copy: 1 path(s), 1.0 GiB in 4s"
    assert_includes io.string.lines.last, "digest 0/1"
  end

  def test_a_callers_own_line_never_shares_the_row_with_the_live_line
    io = FakeTty.new
    bar = progress(io)
    bar.phase("copy", total: GIB, count: 1)
    bar.entry("local", bytes: GIB)
    bar.interrupt { io.puts("runner state stripped") }

    assert_match(%r{\r\e\[Krunner state stripped\n\r\e\[K  copy 1/1 local}, io.string)
  end

  def test_the_heartbeat_stops_with_its_block
    bar = progress(StringIO.new)
    threads = Thread.list.size

    assert_equal(7, bar.watch { 7 })
    assert_equal threads, Thread.list.size
  end

  def test_the_null_progress_answers_everything_and_shows_nothing
    null = Nabu::ByteProgress::Null.new
    null.phase("copy", total: 1, count: 1)
    null.entry("a", bytes: 1)
    null.add(1)
    null.entry_done
    null.interrupt { nil }
    null.finish

    assert_equal(3, null.watch { 3 })
  end
end
