# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::ForkMap — reader work run in forked processes, gathered
  # back in task order; a failing task fails the answer; an abandoned
  # map leaves no process behind.
  class ForkMapTest < Minitest::Test
    def setup
      skip "no fork on this platform" unless Nabu::Query::ForkMap.available?
    end

    def test_results_come_back_in_task_order
      loaded = { "a" => "alpha", "b" => "beta", "c" => "gamma" } # read from the parent's memory
      pending = Nabu::Query::ForkMap.start(%w[c a b]) { |key| [key, loaded.fetch(key), Process.pid] }
      results = pending.finish

      assert_equal([%w[c gamma], %w[a alpha], %w[b beta]], results.map { |key, value, _| [key, value] })
      refute_includes results.map(&:last), Process.pid, "the tasks ran in other processes"
      assert_raises(Errno::ECHILD) { Process.wait }
    end

    def test_a_failing_task_fails_the_answer_with_its_message
      pending = Nabu::Query::ForkMap.start([1, 2]) { |n| n == 2 ? raise(ArgumentError, "bad task") : n }
      error = assert_raises(Nabu::Query::ForkMap::WorkerError) { pending.finish }
      assert_match(/ArgumentError: bad task/, error.message)
      assert_raises(Errno::ECHILD) { Process.wait }
    end

    def test_an_abandoned_map_leaves_no_process_behind
      pending = Nabu::Query::ForkMap.start([1, 2, 3]) { |n| sleep(30) && n }
      pending.abandon
      assert_raises(Errno::ECHILD) { Process.wait }
    end
  end
end
