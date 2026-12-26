# frozen_string_literal: true

require_relative "../shell"
require_relative "../byte_progress"
require_relative "../duration_format"
require_relative "rebuild_preflight"

module Nabu
  module Ops
    # The space forecast: free disk against the largest whole-library pass
    # this box runs.
    #
    # Two passes write a second copy of something large before the first
    # copy goes, and both have filled the disk in the past:
    #
    #   * the WHOLE-INDEX SHADOW (Store::Indexer's above-budget rewrite, an
    #     `index refresh` or an attended sync): it writes the whole
    #     passages index again into a fresh table of the fulltext file
    #     before the swap drops the old one. Its need is priced at the
    #     fulltext file's own size — the index is the bulk of that file,
    #     so the figure is a ceiling, never an under-estimate.
    #   * the FULL REBUILD: drop-first (RebuildPreflight's disk note) — the
    #     catalog and fulltext family are deleted, then rebuilt at up to
    #     RebuildPreflight::DISK_HEADROOM × their old size; the space it
    #     needs beyond what the drop frees is the headroom share. A box
    #     with no databases prices the fresh build instead.
    #
    # The stage ledger supplies each pass's last wall time (the latest
    # fts_shadow row; the last completed full rebuild) so the line says
    # how long the pass it guards runs; the byte need comes from the files
    # themselves, which the ledger does not hold.
    #
    # Read by the shadow's preflight (IndexPreflight.gate! and the sync's
    # shadow gate: refused or held when short), `nabu health` (loud when
    # free space is below the largest pass) and `nabu status`.
    module SpaceForecast
      extend DurationFormat

      # A pass this box can run and the bytes it needs beyond what is free
      # now (+need+), with the one clause saying how it was priced.
      Pass = Data.define(:name, :need, :basis)

      # +free+: bytes available on the volume holding db/ (nil: unreadable).
      Verdict = Data.define(:free, :passes) do
        def largest = passes.max_by(&:need)
        def short? = !free.nil? && !largest.nil? && largest.need > free

        def line
          return nil if largest.nil? || free.nil?

          head = "disk: #{ByteProgress.human(free)} free; the largest pass, #{largest.name}, needs " \
                 "≈ #{ByteProgress.human(largest.need)} (#{largest.basis})"
          short? ? "⚠ #{head} — #{ByteProgress.human(largest.need - free)} short" : head
        end
      end

      # Raised by a whole-index pass that would run out of disk.
      class Short < Nabu::Error; end

      module_function

      # Bytes available on the volume holding +path+ (its nearest existing
      # ancestor), nil when df cannot say.
      def free_bytes(path)
        dir = File.expand_path(path.to_s)
        dir = File.dirname(dir) until File.exist?(dir) || File.dirname(dir) == dir
        row = Shell.run("df", "-kP", dir).lines.last.to_s.split
        row[3] && (Integer(row[3]) * 1024)
      rescue Shell::Error, ArgumentError
        nil
      end

      # The whole-index shadow's need: the fulltext file's size (nil when
      # there is no index — no shadow can run).
      def shadow_pass(fulltext_path:, ledger: nil)
        return nil unless File.file?(fulltext_path)

        bytes = File.size(fulltext_path)
        last = last_shadow(ledger)
        Pass.new(name: "the whole-index shadow", need: bytes,
                 basis: "the fulltext file's size#{last}")
      end

      # The full rebuild's need beyond what its drop frees.
      def rebuild_pass(catalog_path:, fulltext_path:, canonical_dir:, ledger: nil)
        headroom = RebuildPreflight::DISK_HEADROOM
        dropped = RebuildPreflight.database_bytes(catalog_path: catalog_path, fulltext_path: fulltext_path)
        if dropped.positive?
          need = (dropped * (headroom - 1)).round
          basis = "#{headroom}× the #{ByteProgress.human(dropped)} it drops, less the drop#{last_rebuild(ledger)}"
        else
          fresh = RebuildPreflight.fresh_estimate(record: nil, canonical_dir: canonical_dir)
          need = (fresh.bytes * headroom).round
          basis = "a fresh build: #{fresh.basis}"
        end
        Pass.new(name: "a full rebuild", need: need, basis: basis)
      end

      # Free space against every pass this box can run, from +config+.
      def verdict(config:, ledger: nil, free: method(:free_bytes))
        passes = [
          shadow_pass(fulltext_path: config.fulltext_path, ledger: ledger),
          rebuild_pass(catalog_path: config.catalog_path, fulltext_path: config.fulltext_path,
                       canonical_dir: config.canonical_dir, ledger: ledger)
        ].compact
        Verdict.new(free: free.call(config.db_dir), passes: passes)
      end

      # The shadow's own preflight: refuse (Short) when the volume holding
      # +fulltext_path+ has less free than the shadow's need. Unreadable
      # free space or no index checks nothing.
      def check_shadow!(fulltext_path:, free: method(:free_bytes))
        pass = shadow_pass(fulltext_path: fulltext_path)
        available = free.call(File.dirname(fulltext_path))
        return if pass.nil? || available.nil? || available >= pass.need

        raise Short, "disk: the whole-index shadow needs ≈ #{ByteProgress.human(pass.need)} " \
                     "(#{pass.basis}) and #{ByteProgress.human(available)} is free — " \
                     "#{ByteProgress.human(pass.need - available)} short; free space first"
      end

      def last_shadow(ledger)
        return "" unless ledger&.table_exists?(:stage_timings)

        # A measured pass, never the forecast ledgered beside it (StageTimings::FORECAST_KIND).
        row = ledger[:stage_timings].where(stage: "fts_shadow").exclude(kind: "forecast")
                                    .order(Sequel.desc(:finished_at), Sequel.desc(:id)).first
        row ? "; last ran #{format_duration(row[:seconds].to_f)}" : ""
      end
      private_class_method :last_shadow

      def last_rebuild(ledger)
        return "" unless ledger&.table_exists?(:rebuild_runs)

        row = ledger[:rebuild_runs].where(mode: "full").exclude(completed_at: nil).order(Sequel.desc(:id)).first
        return "" if row.nil?

        seconds = Time.iso8601(row[:completed_at].to_s) - Time.iso8601(row[:started_at].to_s)
        "; last ran #{format_duration(seconds)}"
      rescue ArgumentError
        ""
      end
      private_class_method :last_rebuild
    end
  end
end
