# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Store.assert_writable! (P62 rider — the owner's sync-vs-apply collision):
# a fast BEGIN IMMEDIATE probe on its own throwaway connection, so a write
# command fails in a quarter second with ONE human sentence instead of
# loading for minutes and dying in a BusyException stack when another
# process (a sync, a rebuild, an apply chain) holds the write lock.
class WritableProbeTest < Minitest::Test
  def with_db_path
    Dir.mktmpdir do |dir|
      path = File.join(dir, "catalog.sqlite3")
      db = Nabu::Store.connect(path)
      Nabu::Store.migrate!(db)
      begin
        yield path, db
      ensure
        db.disconnect
      end
    end
  end

  def test_a_free_catalog_probes_clean
    with_db_path do |path, _db|
      assert_nil Nabu::Store.assert_writable!(path), "no writer — the probe passes silently"
    end
  end

  def test_a_write_locked_catalog_raises_one_clean_nabu_error
    with_db_path do |path, db|
      db.run("BEGIN IMMEDIATE")
      begin
        error = assert_raises(Nabu::CatalogBusyError) { Nabu::Store.assert_writable!(path) }
        assert_match(/locked by another process/, error.message)
        assert_match(/wait for it/i, error.message, "the message says what to DO, not just what broke")
        assert_kind_of Nabu::Error, error, "CLI rescues Nabu::Error into a clean one-line exit"
      ensure
        db.run("ROLLBACK")
      end
    end
  end

  def test_the_probe_neither_blocks_nor_holds_the_lock
    with_db_path do |path, db|
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      Nabu::Store.assert_writable!(path)
      assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 2,
                      "the probe uses its own short timeout, never the 10 s write timeout"
      db.run("BEGIN IMMEDIATE") # the probe released its lock — this must not raise
      db.run("ROLLBACK")
    end
  end

  # The late-launch collision (2026-11-13): a write command launched while a
  # cooperative peer is mid-write INSIDE the catalog write window queues on
  # the window (announcing it the window's way) and passes once the peer
  # releases — it never dies at the pre-flight.
  def test_a_cooperative_window_holder_is_queued_behind_not_failed
    with_db_path do |path, _db|
      held = Queue.new
      release = Queue.new
      peer = Thread.new do
        Nabu::CatalogWriteLock.hold(db_dir: File.dirname(path), slug: "alpha") do
          writer = Sequel.connect(Nabu::Store.sqlite_url(path))
          writer.run("BEGIN IMMEDIATE")
          held << true
          release.pop(timeout: 10)
          writer.run("ROLLBACK")
          writer.disconnect
        end
      end
      held.pop(timeout: 5)
      lines = Queue.new
      late = Thread.new do
        Nabu::Store.assert_writable!(path, waiter: "beta", announce: ->(line) { lines << line })
        :passed
      end

      assert_match(/catalog write window: beta waiting on alpha's writer \(pid #{Process.pid}/,
                   lines.pop(timeout: 5).to_s)
      sleep 0.3
      assert late.alive?, "the late writer waits while the peer holds the window"
      release << true
      assert late.join(5), "the late writer finished after the release"
      assert_equal :passed, late.value, "the late writer proceeds once the peer releases — never CatalogBusyError"
      peer.join
      assert_match(/catalog write window: beta acquired after/, lines.pop(timeout: 5).to_s)
    end
  end

  # A NON-cooperating holder (busy catalog, window FREE — a rebuild, a stray
  # process) still fails fast with the unchanged sentence.
  def test_a_busy_catalog_with_a_free_window_still_fails_fast
    with_db_path do |path, db|
      db.run("BEGIN IMMEDIATE")
      begin
        lines = []
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        error = assert_raises(Nabu::CatalogBusyError) do
          Nabu::Store.assert_writable!(path, announce: ->(line) { lines << line })
        end
        assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 2
        assert_equal Nabu::CatalogBusyError.new(path).message, error.message
        assert_empty lines, "a free window is taken at once — no waiting line"
        handle = Nabu::CatalogWriteLock.acquire(db_dir: File.dirname(path), slug: "probe", timeout: 0,
                                                announce: ->(_) {})
        handle.release # the failed pre-flight left the window free
      ensure
        db.run("ROLLBACK")
      end
    end
  end

  # The bounded wait (unattended chains, 2026-12-13): a queued command that
  # finds the catalog held by a non-cooperating writer waits up to its
  # bound instead of failing at once — one line when the wait starts
  # (naming the holder), one when it ends — and proceeds once the writer
  # lets go.
  def test_a_bounded_wait_outlasts_a_writer_that_lets_go
    with_db_path do |path, _db|
      held = Queue.new
      holder = Thread.new do
        writer = Sequel.connect(Nabu::Store.sqlite_url(path))
        writer.run("BEGIN IMMEDIATE")
        held << true
        sleep 0.6
        writer.run("ROLLBACK")
        writer.disconnect
      end
      held.pop(timeout: 5)
      lines = []
      Nabu::Store.assert_writable!(path, wait: 900, poll: 0.05, announce: ->(line) { lines << line },
                                         holders: ->(_paths) { [[4242, "ruby", path]] })
      holder.join
      assert_equal 2, lines.size, lines.inspect
      assert_equal "waiting for the catalog lock held by pid 4242 (ruby) — up to 15 min", lines.first
      assert_match(/\Acatalog lock free after \d+s — continuing\z/, lines.last)
    end
  end

  def test_a_bounded_wait_that_runs_out_fails_with_the_lock_sentence
    with_db_path do |path, db|
      db.run("BEGIN IMMEDIATE")
      begin
        lines = []
        error = assert_raises(Nabu::CatalogBusyError) do
          Nabu::Store.assert_writable!(path, wait: 0.3, poll: 0.05, announce: ->(line) { lines << line },
                                             holders: ->(_paths) { [] })
        end
        assert_match(/locked by another process/, error.message)
        assert_match(/after waiting 0\.3s/, error.message)
        assert_match(/held by another process — up to 0\.3s\z/, lines.first)
      ensure
        db.run("ROLLBACK")
      end
    end
  end

  def test_the_holder_line_names_several_holders_and_skips_this_process
    phrase = Nabu::Store.lock_holder_phrase([[Process.pid, "ruby", "x"], [11, "nabu", "x"], [12, "mcp", "x"],
                                             [12, "mcp", "x-wal"]])
    assert_equal "one of pid 11 (nabu), pid 12 (mcp)", phrase
    assert_equal "pid 11 (nabu)", Nabu::Store.lock_holder_phrase([[11, "nabu", "x"]])
    assert_equal "another process", Nabu::Store.lock_holder_phrase([])
  end

  # The wait bound: attended runs fail fast (a person is there to re-run);
  # unattended ones wait 15 minutes by default; the env and the flag
  # change it, 0 failing at once; an explicit flag applies to attended
  # runs too.
  def test_the_lock_wait_bound
    wait = ->(flag: nil, env: {}, attended: false) { Nabu::Store.lock_wait_seconds(flag:, env:, attended:) }
    assert_equal 900, wait.call
    assert_equal 0, wait.call(attended: true)
    assert_equal 120, wait.call(env: { "NABU_CATALOG_LOCK_WAIT" => "2" })
    assert_equal 0, wait.call(env: { "NABU_CATALOG_LOCK_WAIT" => "0" })
    assert_equal 30, wait.call(flag: 0.5, env: { "NABU_CATALOG_LOCK_WAIT" => "2" })
    assert_equal 60, wait.call(flag: 1, attended: true)
    assert_raises(Nabu::ValidationError) { wait.call(env: { "NABU_CATALOG_LOCK_WAIT" => "soon" }) }
    assert_raises(Nabu::ValidationError) { wait.call(flag: -1) }
  end

  def test_a_missing_file_is_not_a_busy_error
    assert_nil Nabu::Store.assert_writable!("/nonexistent/dir/catalog.sqlite3"),
               "absence is the caller's concern (open_or_create handles it) — never a busy lie"
  end
end
