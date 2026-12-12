# frozen_string_literal: true

module Nabu
  # The lazy, memoizing, read-only connection opener (P8-2 origin, P94
  # extraction): resolves one database slot per call for long-lived
  # servers (`nabu mcp`). On every call: absent file → nil (the caller
  # renders its "no corpus" state); present file → an open handle,
  # cached across calls so a long session does not churn descriptors;
  # identity change (a rebuild deletes + recreates the file → new
  # inode) → the stale handle is disconnected and a fresh one opened.
  #
  # == The idle gap (the P93 first-rebuild disk incident)
  #
  # Per-call re-stat is enough for DATA freshness, but an IDLE session
  # makes no calls — its cached handle held the deleted pre-rebuild
  # catalog's 118 GB on disk for days (`lsof +L1`, link-count 0).
  # vacate_stale! is the other half: disconnect a handle whose file
  # identity changed WITHOUT reopening (reopen stays lazy, on the next
  # real call), and ::watch runs that sweep on a timer so the disk
  # frees within the interval of a rebuild, tool calls or none.
  #
  # == A store that moves
  #
  # A path may be given as a callable, resolved at every use (the
  # semantic vectors store moved from db/ to local/ — Nabu::VectorsHome —
  # and a server started before the move must follow it). The identity
  # carries the resolved path beside (device, inode), because a rename
  # keeps the inode: a store renamed to its new place still reads as
  # changed, the old handle is dropped and the next call opens the new
  # path, which the open block receives as its argument.
  class ReadonlyOpener
    # Seconds between watchdog sweeps — frees a rebuilt file's disk
    # within about a minute on an idle server.
    # const: sweep cadence, not a corpus claim
    WATCH_INTERVAL = 60

    # +also+: further files the handle reads through (the links union
    # attaches the mined-layers store) — the identity covers every one, so
    # a store appearing, vanishing or being replaced reopens the handle.
    # Any path may be a callable (resolved per use, see the class doc);
    # the open block is passed the resolved first path.
    def initialize(path, *also, &open)
      @paths = [path, *also]
      @open = open
      @handle = nil
      @identity = nil
      @mutex = Mutex.new
    end

    # The per-call resolve (the MCP::Tools slot contract via #to_proc).
    def call
      @mutex.synchronize do
        current = file_identity
        if current.nil?
          drop
        elsif current != @identity
          drop
          @handle = @open.call(current.first.first)
          @identity = current
        end
        @handle
      end
    end

    # Disconnect a stale handle without reopening — the idle server's
    # disk release. A healthy handle (identity unchanged) is untouched.
    def vacate_stale!
      @mutex.synchronize do
        drop if file_identity != @identity
      end
    end

    # MCP::Tools resolves Proc slots per tool call (an explicit Proc
    # check there — Sequel::Database has its own #call).
    def to_proc
      -> { call }
    end

    # The watchdog: one daemon thread sweeping every opener each
    # +interval+ seconds. Returns the thread (callers own its lifetime;
    # the mcp entrypoint lets it die with the process).
    def self.watch(openers, interval: WATCH_INTERVAL)
      thread = Thread.new do
        loop do
          sleep interval
          openers.each(&:vacate_stale!)
        end
      end
      thread.abort_on_exception = false
      thread
    end

    private

    def drop
      @handle&.disconnect
      @handle = nil
      @identity = nil
    end

    # (path, device, inode) — a file replaced in place (delete +
    # recreate) changes inode, which is how a rebuild is noticed; a
    # callable path that resolves elsewhere changes the path, which is how
    # a moved store is noticed — per file; nil when every file is absent.
    # The first entry always carries the resolved first path.
    def file_identity
      identities = @paths.map do |spec|
        path = spec.respond_to?(:call) ? spec.call : spec
        next [path] unless File.exist?(path)

        stat = File.stat(path)
        [path, stat.dev, stat.ino]
      end
      identities.all? { |identity| identity.size == 1 } ? nil : identities
    end
  end
end
