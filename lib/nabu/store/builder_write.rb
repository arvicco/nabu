# frozen_string_literal: true

require_relative "../errors"
require_relative "../catalog_write_lock"

module Nabu
  module Store
    # The one write step every builder of a derived table goes through: its
    # old rows are replaced by its new ones in ONE transaction, inside the
    # catalogue's write window, and a build that comes out empty where the
    # last build held rows is an error that leaves the old rows in place.
    #
    # == Why (a builder emptied its live table and reported success)
    #
    # A builder used to empty its live table, then check a condition, then
    # write: a build that met its condition after the clear wrote nothing
    # and ended with exit 0, and a reader found an empty table for as long
    # as nobody noticed. A second builder, reaching its first write while a
    # sync's load held the catalogue, died with "database is locked" after
    # fifteen minutes of reading. So every builder now builds (or at least
    # knows it has something to write) first, and hands its clear-and-write
    # to .replace!, which:
    #
    # - queues in the catalogue's write window (Nabu::CatalogWriteLock — a
    #   sync's load holds it while it writes) when the database has a file,
    #   announcing the wait, never timing out unless the window's own
    #   NABU_CATALOG_LOCK_TIMEOUT_S bounds it;
    # - opens the transaction IMMEDIATE, so the write lock is taken before
    #   any work, and a writer outside the window (a stray process, a
    #   rebuild) is waited out: a busy catalogue is retried every
    #   .retry_seconds for up to +wait+ seconds (WAIT_S by default) before
    #   Locked is raised — every attempt is one transaction, so a retry
    #   never finds half of one;
    # - compares the builder's +rows+ (a dataset of the rows it owns) before
    #   and after: none after, some before, raises EmptyBuild inside the
    #   transaction, which rolls the clear back. A builder for which an
    #   empty result is legitimate says why at its call (allow_empty: true).
    #
    # Inside a transaction the caller already holds (a sync's load, a test)
    # the step joins it: no window of its own beyond the re-entrant one, no
    # retry (the caller's transaction would be lost), the same empty check.
    module BuilderWrite
      # The build came out empty where the last build held rows.
      class EmptyBuild < Nabu::Error; end

      # The catalogue stayed locked by a writer outside the window past the wait.
      class Locked < Nabu::Error; end

      # const: how long a write waits out a writer outside the catalogue's window (seconds) — an operator bound
      WAIT_S = 3_600
      # const: pause between retries of a write that met a busy catalogue (seconds)
      RETRY_S = 2

      class << self
        # The pause between retries (tests shorten it).
        attr_writer :retry_seconds

        def retry_seconds = @retry_seconds || RETRY_S
      end

      module_function

      # Replace +builder+'s rows: the block clears and writes them, inside
      # one transaction in the write window. +rows+ is a callable returning
      # the dataset of the rows the builder owns (read before and after the
      # block). Returns the block's value.
      def replace!(db, builder:, rows:, allow_empty: false, wait: WAIT_S, announce: nil, &)
        return guarded(db, builder, rows, allow_empty, &) if db.in_transaction?

        in_window(db, builder, announce) do
          with_retry(builder, wait) { guarded(db, builder, rows, allow_empty, &) }
        end
      end

      # Run +block+ in the write window and retried on a busy catalogue,
      # with no empty check: for a write that adds to or updates rows
      # rather than replacing a builder's table (a lane's fill, a stamp).
      # +window_wait+ (seconds) bounds the queue in the window
      # (CatalogWriteLock::Timeout past it); nil queues as the window does.
      def write!(db, builder:, wait: WAIT_S, window_wait: nil, announce: nil, &block)
        return db.transaction(&block) if db.in_transaction?

        in_window(db, builder, announce, window_wait) do
          with_retry(builder, wait) { db.transaction(mode: :immediate, &block) }
        end
      end

      # The dataset of +table+, or an always-empty one while the table does
      # not exist (a +rows+ callable for a builder that drops and re-creates
      # its table inside the replace).
      def rows_of(db, table)
        db.table_exists?(table) ? db[table] : db.from(Sequel.as(Sequel.lit("(SELECT 1)"), :none)).where(false)
      end

      # Raise the empty-build error for +builder+ (+reason+ names why the
      # build found nothing): for a builder that knows before any write
      # that it has nothing to write where its table holds rows.
      def empty_build!(builder, reason: nil)
        raise EmptyBuild, "#{builder}: the build found nothing to write where the last build held rows; " \
                          "the old rows are kept#{" — #{reason}" if reason}"
      end

      # The window for a database that lives in a file (the lock file sits
      # beside it); an in-memory database has no other writer to wait for.
      def in_window(db, builder, announce, window_wait = nil, &)
        file = database_file(db)
        return yield unless file

        bound = window_wait ? { timeout: window_wait } : {}
        # The window's holder stamp is "slug pid epoch": one word for the slug.
        CatalogWriteLock.hold(db_dir: File.dirname(file), slug: builder.tr(" ", "-"), announce: announce, **bound, &)
      end

      def with_retry(builder, wait)
        deadline = clock + wait
        begin
          yield
        rescue Sequel::DatabaseError => e
          raise unless busy?(e)
          if clock >= deadline
            raise Locked, "#{builder}: the catalogue stayed locked by another writer for #{wait.round}s; " \
                          "the old rows are kept"
          end

          sleep(BuilderWrite.retry_seconds)
          retry
        end
      end

      def guarded(db, builder, rows, allow_empty)
        db.transaction(mode: :immediate) do
          held = !rows.call.empty?
          result = yield
          empty_build!(builder) if held && !allow_empty && rows.call.empty?
          result
        end
      end

      def database_file(db)
        file = db.opts[:database].to_s
        file.empty? || file.include?(":memory:") || !File.file?(file) ? nil : file
      end

      def busy?(error) = error.message.match?(/database is locked|BusyException/i)

      def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      private_class_method :in_window, :with_retry, :guarded, :database_file, :busy?, :clock
    end
  end
end
