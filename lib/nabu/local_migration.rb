# frozen_string_literal: true

require "fileutils"

module Nabu
  # The one-shot pre-P71 → P71 layout move (`nabu migrate-local`): instance
  # files that lived under config/ before the local/ elevation (owner-ruled
  # 2026-08-11) move to their local/config/ home. Idempotent; a file already
  # at home is NEVER clobbered — a lingering legacy copy beside a home copy
  # is reported as a conflict for the owner to reconcile by hand (the
  # legacy fallback in Config already prefers the home once it exists).
  module LocalMigration
    # The instance files (Config#instance_path's clientele).
    INSTANCE_FILES = %w[
      grants.yml creep_acceptances.yml link_scopes.yml lect_rulings.yml profile.yml
    ].freeze

    # The owner shelves (P71-2): elevated canonical/<slug> ->
    # local/shelves/<slug> (slug identity and URNs untouched).
    SHELF_SLUGS = %w[
      local-language local-library local-notes local-place local-source
    ].freeze

    # waiting: one line per store that could not move now (held open,
    # or on another volume) — it keeps serving from the old place.
    Result = Data.define(:moved, :conflicts, :waiting) do
      def initialize(moved:, conflicts:, waiting: []) = super
    end

    module_function

    # vectors_holders: the open-file probe for the vectors move
    # (VectorsHome.holders by default; a seam for tests).
    def run(config:, vectors_holders: VectorsHome.holders)
      moved = []
      conflicts = []
      INSTANCE_FILES.each do |name|
        legacy = File.join(config.config_dir, name)
        home = File.join(config.local_config_dir, name)
        next unless File.exist?(legacy)

        if File.exist?(home)
          conflicts << name
          next
        end

        FileUtils.mkdir_p(File.dirname(home))
        FileUtils.mv(legacy, home)
        moved << name
      end
      migrate_ledger(config, moved, conflicts)
      migrate_shelves(config, moved, conflicts)
      waiting = migrate_vectors(config, moved, conflicts, vectors_holders)
      Result.new(moved: moved, conflicts: conflicts, waiting: waiting)
    end

    # The cost law: the semantic vectors (time-heavy, embed-only) move
    # db/ -> local/ with their sidecars — the very rename the store's
    # first use makes on its own (Nabu::VectorsHome), here for a box that
    # wants it done now. Returns the waiting lines.
    def migrate_vectors(config, moved, conflicts, holders)
      outcome = VectorsHome.relocate(db_dir: config.db_dir, local_dir: config.local_dir, holders: holders)
      case outcome.status
      when :moved then moved << VectorsHome::FILENAME
      when :conflict then conflicts << VectorsHome::FILENAME
      when :held, :cross_volume then return [VectorsHome.waiting_line(outcome)]
      end
      []
    end

    # P71-2: the owner shelves move canonical/ -> local/shelves/ whole
    # (same-filesystem rename); a home shelf is never clobbered.
    def migrate_shelves(config, moved, conflicts)
      SHELF_SLUGS.each do |slug|
        legacy = File.join(config.canonical_dir, slug)
        home = File.join(config.shelves_dir, slug)
        next unless Dir.exist?(legacy)

        if Dir.exist?(home)
          conflicts << slug
          next
        end

        FileUtils.mkdir_p(File.dirname(home))
        FileUtils.mv(legacy, home)
        moved << slug
      end
    end

    # P71-1: the ledger (db/history.sqlite3) moves to local/ WITH its live
    # WAL sidecars — the main file alone would be a stale (or, mid-write,
    # torn) snapshot; a home copy is never clobbered. Run this with no
    # nabu process holding the ledger open (the CLI command is standalone).
    def migrate_ledger(config, moved, conflicts)
      name = Config::HISTORY_DB_FILENAME
      legacy = File.join(config.db_dir, name)
      home = File.join(config.local_dir, name)
      return unless File.exist?(legacy)

      if File.exist?(home)
        conflicts << name
        return
      end

      FileUtils.mkdir_p(File.dirname(home))
      ["", "-wal", "-shm"].each do |suffix|
        next unless File.exist?("#{legacy}#{suffix}")

        FileUtils.mv("#{legacy}#{suffix}", "#{home}#{suffix}")
      end
      moved << name
    end
  end
end
