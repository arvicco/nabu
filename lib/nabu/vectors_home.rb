# frozen_string_literal: true

require "fileutils"
require_relative "errors"

module Nabu
  # The semantic-vector store's home and its one-time move (the cost law,
  # architecture §1): vectors.sqlite3 is time-heavy enrichment — only
  # `nabu embed` writes it, half a day to regenerate — so it is INSTANCE
  # data under local/, beside the mined layers and the ledger, where the
  # backup's local/ section and the whole-library export carry it with
  # everything else. It lived in db/ until then.
  #
  # A box still holding db/vectors.sqlite3 is moved on the first use of
  # the store (Config#vectors_path calls #settle): the main file and its
  # -wal / -shm sidecars are RENAMED into local/ — a same-volume rename,
  # never a copy and never a re-embed. Sidecars go first and the main file
  # last, so an interrupted move leaves the old main file in place and the
  # next use finishes it. The move is refused, and the old file keeps
  # serving (loudly — never a silent "no vectors"), while any process holds
  # it open, and when local/ sits on another volume. Both copies present is
  # a refusal: the store never picks one silently.
  module VectorsHome
    FILENAME = "vectors.sqlite3"
    SIDECARS = %w[-wal -shm].freeze

    # status: :home (nothing at the old place), :moved, :held (a process
    # has the old file open), :cross_volume (local/ is on another volume),
    # :conflict (both copies, or a stray sidecar at the new home).
    # path: where the store is to be opened now. moved: the file names
    # renamed. holders: [[pid, command, path]] when held. detail: the
    # conflict's or the cross-volume refusal's words.
    Outcome = Data.define(:status, :path, :legacy, :home, :moved, :holders, :detail) do
      def initialize(status:, path:, legacy:, home:, moved: [], holders: [], detail: nil) = super
    end

    # Raised by #settle! on a conflict: both copies exist.
    class Conflict < Nabu::Error; end

    class << self
      # [[pid, command, path]] of processes holding any of the paths open
      # (the rebuild preflight's lsof probe). A seam for tests.
      attr_writer :holders

      def holders
        @holders || lambda do |paths|
          require_relative "ops/rebuild_preflight"
          Ops::RebuildPreflight.lsof_holders(paths)
        end
      end
    end

    module_function

    def home_path(local_dir) = File.join(local_dir, FILENAME)

    def legacy_path(db_dir) = File.join(db_dir, FILENAME)

    # Where the store is right now, without moving anything: the old file
    # while it is still there, else the home. Resolved at every use by
    # long-lived readers, so a move made by another process is followed.
    def current_path(db_dir:, local_dir:)
      legacy = legacy_path(db_dir)
      File.exist?(legacy) ? legacy : home_path(local_dir)
    end

    # The long-lived read-only handle on the store (the `nabu mcp` server's
    # vectors slot): a Nabu::ReadonlyOpener over #current_path, so a store
    # moved home underneath a running server is re-opened at its new place
    # on the next use, and the watchdog's sweep releases the old handle.
    def opener(db_dir:, local_dir:)
      require_relative "readonly_opener"
      require_relative "store"
      ReadonlyOpener.new(-> { current_path(db_dir: db_dir, local_dir: local_dir) }) do |path|
        Store.connect(path, readonly: true)
      end
    end

    # Move the old store home if it can; never raises for a conflict (the
    # migrate-local report names it instead). Returns an Outcome.
    def relocate(db_dir:, local_dir:, holders: self.holders)
      legacy = legacy_path(db_dir)
      home = home_path(local_dir)
      base = { legacy: legacy, home: home }
      return Outcome.new(status: :home, path: home, **base) unless File.exist?(legacy)

      stray = ["", *SIDECARS].map { |suffix| "#{home}#{suffix}" }.select { |path| File.exist?(path) }
      unless stray.empty?
        return Outcome.new(status: :conflict, path: legacy, detail: conflict_words(legacy, stray), **base)
      end

      held = holders.call(files_of(legacy))
      return Outcome.new(status: :held, path: legacy, holders: held, **base) unless held.empty?

      rename_all(legacy, home, base)
    end

    # The store's path for this use: home, or the old file while it cannot
    # move (one line on +out+ naming why and what finishes the move). A
    # move prints its one line too. A conflict raises.
    def settle!(db_dir:, local_dir:, out: $stderr, holders: self.holders)
      outcome = relocate(db_dir: db_dir, local_dir: local_dir, holders: holders)
      case outcome.status
      when :conflict then raise Conflict, outcome.detail
      when :moved then out.puts(moved_line(outcome))
      when :held, :cross_volume then out.puts(waiting_line(outcome))
      end
      outcome.path
    end

    def moved_line(outcome)
      sidecars = outcome.moved - [FILENAME]
      with = sidecars.empty? ? "" : " with #{sidecars.join(', ')}"
      "nabu: moved the semantic vectors store to its local/ home — #{outcome.legacy} -> " \
        "#{outcome.home}#{with} (a one-time rename; nothing re-embedded)"
    end

    def waiting_line(outcome)
      head = "nabu: the semantic vectors store still lives at #{outcome.legacy} (its home is #{outcome.home}) " \
             "and is used from there for now"
      return "#{head}: #{outcome.detail}" unless outcome.status == :held

      named = outcome.holders.map { |pid, command, _| "pid #{pid} (#{command})" }.uniq.join(", ")
      "#{head}: it is open in #{named} — the next nabu command after that ends moves it " \
        "(or `bin/nabu migrate-local`)"
    end

    def files_of(path) = ["", *SIDECARS].map { |suffix| "#{path}#{suffix}" }.select { |p| File.exist?(p) }

    def conflict_words(legacy, stray)
      "the semantic vectors store exists at BOTH #{legacy} and #{stray.join(', ')} — refusing to pick one: " \
        "keep the right copy (bin/nabu embed --status reads the store it opens) and remove the other by hand"
    end

    def rename_all(legacy, home, base)
      FileUtils.mkdir_p(File.dirname(home))
      moved = []
      [*SIDECARS, ""].each do |suffix|
        next unless File.exist?("#{legacy}#{suffix}")

        File.rename("#{legacy}#{suffix}", "#{home}#{suffix}")
        moved << "#{FILENAME}#{suffix}"
      end
      Outcome.new(status: :moved, path: home, moved: moved.rotate(-1), **base)
    rescue Errno::EXDEV
      Outcome.new(status: :cross_volume, path: legacy, moved: moved,
                  detail: "#{File.dirname(home)} is on another volume than #{File.dirname(legacy)} (a rename " \
                          "cannot cross volumes) — move the file and its -wal/-shm by hand", **base)
    end
  end
end
