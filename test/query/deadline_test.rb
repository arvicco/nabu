# frozen_string_literal: true

require "test_helper"

module Query
  # Query::Deadline: a reader command's time budget — asked between
  # steps, and enforced on a statement that runs past it.
  class DeadlineTest < Minitest::Test
    def test_expiry_and_remaining_on_a_given_clock
      now = 10.0
      deadline = Nabu::Query::Deadline.new(2, clock: -> { now })
      refute_predicate deadline, :expired?
      assert_in_delta 2.0, deadline.remaining
      now = 12.5
      assert_predicate deadline, :expired?
      assert_in_delta 0.0, deadline.remaining
    end

    def test_no_budget_never_expires
      deadline = Nabu::Query::Deadline.new(nil)
      refute_predicate deadline, :expired?
      assert_nil deadline.remaining
      assert_equal(3, deadline.guard { 3 })
    end

    # A statement that would count to ten billion is interrupted at the
    # deadline and the guard says so.
    def test_guard_interrupts_a_long_statement
      db = Sequel.sqlite
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      assert_raises(Nabu::Query::Deadline::Expired) do
        Nabu::Query::Deadline.new(0.2).guard(db) do
          db.fetch("WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 10000000000) " \
                   "SELECT count(*) AS c FROM n").first
        end
      end
      assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 3
    ensure
      db&.disconnect
    end

    def test_guard_stops_ruby_work_between_statements
      assert_raises(Nabu::Query::Deadline::Expired) do
        Nabu::Query::Deadline.new(0.1).guard { loop { Math.sqrt(2) } }
      end
    end

    def test_guard_refuses_once_expired
      assert_raises(Nabu::Query::Deadline::Expired) { Nabu::Query::Deadline.new(0).guard { :never } }
    end
  end
end
