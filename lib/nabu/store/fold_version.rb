# frozen_string_literal: true

require_relative "../normalize"

module Nabu
  module Store
    # The fold version a library database was built with
    # (Normalize::FOLD_VERSION — why the fold is versioned is told there).
    #
    # The record is the database file's own `PRAGMA user_version`, a free
    # integer in the SQLite header no other code uses: no table, no
    # migration, and it travels with the file (a backup, a box transfer).
    # A file is stamped when it is CREATED (.stamp_fresh!, from
    # Store.connect and Store.connect_fulltext, before anything is
    # written): a full rebuild deletes the catalog and the index and
    # creates both afresh, so the rebuild writes the current version, and
    # a first sync on a bare clone does too. A file with tables and no
    # record (user_version 0) was built before the fold was versioned:
    # version 1. A sync into such a library folds what it writes by the
    # library's version (the openers adopt it), so the rows it adds match
    # the rows it sits beside until the rebuild rewrites them all.
    module FoldVersion
      module_function

      # Stamp +db+ with the current fold version when it is a new, empty
      # file (no page written yet). A read-only handle is never stamped.
      def stamp_fresh!(db)
        return unless db.database_type == :sqlite
        return unless db.fetch("PRAGMA page_count").single_value.to_i.zero?

        db.run("PRAGMA user_version = #{Integer(Normalize::FOLD_VERSION)}")
      end

      # The fold version +db+ was built with.
      def of(db)
        recorded = db.fetch("PRAGMA user_version").single_value.to_i
        recorded.zero? ? Normalize::LEGACY_FOLD_VERSION : recorded
      end

      # Make +db+'s fold version the process's (the library openers) and
      # return +db+.
      def adopt!(db)
        Normalize.fold_version = of(db) if db
        db
      end

      # The library's own tables: a catalog holds passages, an index
      # passages_fts. Every other store opened through Store (the ledger,
      # the journals, the shelves' stores) holds neither and folds nothing.
      LIBRARY_TABLES = %w[passages passages_fts].freeze

      # Called by Store.connect and Store.connect_fulltext on every open —
      # the one place every process opens a store, so no caller can forget:
      # when +db+ is a library catalog or index (it holds one of
      # LIBRARY_TABLES), its fold version becomes the process's. A new,
      # empty file adopts nothing here (its creator adopts it once it is
      # built — Rebuild#fresh_db, the sync's opener). Returns +db+.
      def adopt_library!(db)
        return db unless db.database_type == :sqlite
        return db unless db[:sqlite_master].where(type: "table", name: LIBRARY_TABLES).any?

        adopt!(db)
      end

      # Run the block under +db+'s fold version (a reader's scope).
      def with(db, &)
        return yield unless db

        Normalize.with_fold_version(of(db), &)
      end

      # Record +version+ on +db+ (tests, and a store's explicit restamp).
      def record!(db, version)
        db.run("PRAGMA user_version = #{Integer(version)}")
      end

      # A module a reader class prepends AFTER its methods are defined
      # (`prepend Store::FoldVersion.scope(:@fulltext)`): each of its
      # public methods runs under the fold version of the store in +ivar+
      # — a reader used as a library (the server, the assistant, tests)
      # folds its query as the store it reads was built, whatever the
      # process adopted. The version is read once per instance; a store
      # given as a callable, or none, leaves the process's version.
      def scope(ivar)
        Module.new do
          define_singleton_method(:prepended) do |klass|
            klass.public_instance_methods(false).each do |name|
              define_method(name) do |*args, **kwargs, &block|
                version = (@fold_scope ||= [FoldVersion.store_version(instance_variable_get(ivar))]).first
                return super(*args, **kwargs, &block) unless version

                Normalize.with_fold_version(version) { super(*args, **kwargs, &block) }
              end
            end
          end
        end
      end

      # +store+'s fold version, or nil when it is not an open database.
      def store_version(store)
        store.respond_to?(:fetch) && store.respond_to?(:database_type) ? of(store) : nil
      end
    end
  end
end
