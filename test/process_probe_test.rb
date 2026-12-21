# frozen_string_literal: true

require "test_helper"

# Nabu::ProcessProbe — "is this pid still running?": Process.kill(0) for
# existence, then the ps state to tell a zombie from a live process.
class ProcessProbeTest < Minitest::Test
  Probe = Nabu::ProcessProbe

  def test_the_running_process_is_alive
    assert Probe.alive?(Process.pid)
  end

  def test_no_pid_is_never_alive
    refute Probe.alive?(nil)
  end

  def test_a_reaped_child_is_dead
    pid = Process.spawn(RbConfig.ruby, "-e", "exit 0")
    Process.wait(pid)

    refute Probe.alive?(pid)
  end

  # A box without ps (Windows has none, and no zombies either): a pid that
  # Process.kill(0) finds is alive. Reading "ps missing" as "zombie" would
  # call every live writer dead — the dead-row sweep would then close a
  # running sync's own row as abandoned.
  def test_without_ps_an_existing_pid_reads_alive_not_zombie
    without_ps do
      assert Probe.alive?(Process.pid)
      assert_nil Probe.state(Process.pid), "no ps, no state to report"
    end
  end

  # ps present but knowing no such pid is still "no state" — the zombie
  # reading the sweep relies on (a pid that vanished between the two probes).
  def test_ps_that_knows_no_such_pid_reads_as_no_state
    failing = lambda do |*argv|
      raise Nabu::Shell::Error.new("ps exited 1", status: 1, stderr: "") if argv.first == "ps"
    end
    with_shell(failing) do
      assert_nil Probe.state(Process.pid)
      refute Probe.alive?(Process.pid)
    end
  end

  private

  def without_ps(&)
    missing = lambda do |*argv|
      raise Nabu::Shell::Error.new("command not found: #{argv.first}", status: nil, stderr: "")
    end
    with_shell(missing, &)
  end

  # Swap Shell.run for +impl+ (the singleton-swap house pattern), restoring after.
  def with_shell(impl)
    original = Nabu::Shell.method(:run)
    Nabu::Shell.define_singleton_method(:run, &impl)
    yield
  ensure
    Nabu::Shell.define_singleton_method(:run, original)
  end
end
