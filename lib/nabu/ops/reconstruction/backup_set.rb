# frozen_string_literal: true

require "fileutils"
require "pathname"
require_relative "source_class"
require_relative "../../eta"

module Nabu
  module Ops
    module Reconstruction
      # `nabu reconstruct backupset`: the COMBINED restore path (owner
      # ruling 2026-11-17) — between carrying a full backup across and the
      # bare-clone rebuild sits the practical strategy: back up only what
      # is expensive or impossible to re-acquire, and re-sync the rest from
      # upstream. This card computes that backup set from the box's own
      # records, never a hand list:
      #
      #   * local/ whole — the instance (rulings, grants, shelves, the
      #     ledger, the mined layers): non-derivable, no upstream;
      #   * db/vectors.sqlite3 — the one time-heavy enrichment living in
      #     db/ (the cost law's documented exception);
      #   * every paced-crawl source's canonical tree (the rail_paced class,
      #     or the crawl flag beside any other class) — months-class to
      #     re-crawl politely;
      #   * every manual-drop source's canonical tree (the manual class, or
      #     the manual_drop flag beside any other class — a granted source
      #     whose asset arrived as a drop has no re-fetch route either) —
      #     upstream serves it only to a human, so re-acquisition costs
      #     human hours whatever the tree's size;
      #   * every EXTRA-HUGE source's canonical tree — wired, re-syncable,
      #     but measured at or past the threshold on its last sync
      #     (HUGE_SYNC_SECONDS; --threshold overrides): re-syncing is
      #     possible, planning around it is better;
      #   * every other attic-flagged source's canonical/<slug>/.attic/ —
      #     upstream-deleted bytes no re-fetch restores.
      #
      # Everything else re-syncs from upstream (the Book's three-grain
      # command path), and the card prints that remainder's summed measured
      # compute so the trade is visible. Read-only; sizes come from one
      # `du` per entry and can be skipped.
      class BackupSet
        # The line between "re-sync casually" and "plan around it": a last
        # sync at/past 30 minutes puts the tree in the backup set.
        HUGE_SYNC_SECONDS = 30 * 60

        # Runner state that must never travel (paths relative to the
        # local/ entry): a carried crawl pid file makes the receiver's
        # `trickle start` refuse, a carried stop flag halts its first crawl,
        # and a seen-position mark (Ops::CrawlPositions) is THIS box's own
        # memory — carried, it would overwrite the receiver's. The export
        # leaves them out AND prunes them from an earlier copy.
        RUNNER_STATE_EXCLUDES = %w[trickle/*.pid trickle/*.stop trickle/*.seen.json].freeze

        # excludes: rsync patterns relative to the entry's own directory.
        # kind: the path class a Scope names it by (Scope::CLASSES);
        # slug: the source whose tree (or attic) it is, nil for the
        # instance and the vectors.
        Entry = Data.define(:path, :reason, :bytes, :excludes, :kind, :slug) do
          def initialize(path:, reason:, bytes:, excludes: [], kind: nil, slug: nil)
            super
          end
        end

        # entries: what this card (and an export) carries — the whole set,
        # or its part a scope takes (#within); all_entries: always the
        # whole set (the one full reference record describes all of it);
        # uncarried: scope slugs whose tree is not in the set at all (they
        # re-sync from upstream on the receiver).
        Result = Data.define(:entries, :threshold, :resync_count, :resync_seconds, :resync_unmeasured,
                             :all_entries, :scope, :uncarried) do
          def initialize(entries:, threshold:, resync_count:, resync_seconds:, resync_unmeasured:,
                         all_entries: nil, scope: nil, uncarried: [])
            super(entries: entries, threshold: threshold, resync_count: resync_count,
                  resync_seconds: resync_seconds, resync_unmeasured: resync_unmeasured,
                  all_entries: all_entries || entries, scope: scope, uncarried: uncarried)
          end

          def total_bytes = entries.sum { |entry| entry.bytes.to_i }

          # The part of the set +scope+ takes (a Reconstruction::Scope).
          def within(scope)
            taken = all_entries.select { |entry| scope.tree?(kind: entry.kind, source: entry.slug) }
            carried = all_entries.filter_map(&:slug)
            with(entries: taken, scope: scope, uncarried: scope.slugs.to_a.sort - carried)
          end
        end

        def initialize(registry:, verdicts:, ledger:, canonical_dir:, local_dir:, vectors_path:,
                       threshold: HUGE_SYNC_SECONDS, sizes: true)
          @registry = registry
          @verdicts = verdicts
          @ledger = ledger
          @canonical_dir = canonical_dir
          @local_dir = local_dir
          @vectors_path = vectors_path
          @threshold = threshold
          @sizes = sizes
        end

        def build
          entries = instance_entries + rail_entries + manual_entries + huge_entries + attic_entries
          count, seconds, unmeasured = resync_remainder(entries)
          Result.new(entries: entries, threshold: @threshold, resync_count: count,
                     resync_seconds: seconds, resync_unmeasured: unmeasured)
        end

        def self.render(result)
          lines = ["reconstruct backupset — the combined path: back up these, re-sync the rest", ""]
          if result.scope
            lines[0] += " (scope: #{result.scope} — #{result.entries.size} of #{result.all_entries.size} paths)"
            unless result.uncarried.empty?
              lines << "  not in the set (re-synced from upstream on the receiver): #{result.uncarried.join(', ')}"
              lines << ""
            end
          end
          result.entries.each do |entry|
            size = (entry.bytes ? human(entry.bytes) : "-").rjust(8)
            lines << "  #{size}  #{entry.path}  — #{entry.reason}"
          end
          lines << ""
          total = result.total_bytes
          sized = total.positive? ? " · #{human(total)}" : nil
          lines << "backup set: #{result.entries.size} paths#{sized}"
          remainder = "re-sync remainder: #{result.resync_count} wired sources · " \
                      "#{Eta.format_seconds(result.resync_seconds)} summed measured compute"
          remainder += " · #{result.resync_unmeasured} unmeasured" if result.resync_unmeasured.positive?
          lines << remainder
          lines << "threshold: a last sync at/past #{result.threshold / 60} min puts a tree in the set"
          lines << ""
          lines << "restore order: 1. reconstruct check --root DEST  2. clone + bundle install + rake tools:*  " \
                   "3. restore the set, .attic/ subtrees aside  4. enable + sync the remainder desk by desk " \
                   "(the Book's command path)  5. restore the .attic/ subtrees (after each source's first " \
                   "sync)  6. the rebuild  7. reconstruct verify --against"
          "#{lines.join("\n")}\n"
        end

        # Materialize the computed set under dest at its repo-relative
        # paths (rsync per entry, so a re-run refreshes in place and an
        # interrupted copy resumes): the restore on the receiving box is
        # one rsync back. Yields each entry's relative path before copying.
        #
        # `-a --delete` like the regular backup (Nabu::Backup): a re-export
        # prunes files the live tree no longer holds — a stale database
        # side-file left in the copy would be replayed over a newer main
        # file on the receiver. The source names the entry itself (no
        # trailing slash), so --delete is scoped to that entry's own copy
        # and never touches a sibling under dest. --delete-excluded prunes
        # the runner state an earlier copy may still carry.
        #
        # around: (entry, rel, copy) → wraps one entry's copy (copy.call
        # runs the rsync) — the transfer's hook for pausing a live crawl
        # around its own tree (Reconstruction::Transfer).
        def self.export(result, root:, dest:, around: nil)
          root = File.expand_path(root)
          result.entries.each do |entry|
            rel = Pathname(File.expand_path(entry.path)).relative_path_from(Pathname(root)).to_s
            yield rel, entry.bytes if block_given?
            # Per entry, into its own parent under dest: portable where
            # rsync --relative's /./ anchor is not (macOS openrsync).
            target = File.join(dest, File.dirname(rel))
            copy = lambda do
              FileUtils.mkdir_p(target)
              Nabu::Shell.run(*rsync_argv(entry, File.join(root, rel), "#{target}/"))
            end
            around ? around.call(entry, rel, copy) : copy.call
          end
        end

        def self.rsync_argv(entry, source, target)
          argv = ["rsync", "-a", "--delete"]
          unless entry.excludes.empty?
            # Anchored at the transfer root, which holds the entry's own
            # basename: "/local/trickle/*.pid".
            argv << "--delete-excluded"
            entry.excludes.each { |pattern| argv.push("--exclude", "/#{File.basename(source)}/#{pattern}") }
          end
          argv.push(source, target)
        end
        private_class_method :rsync_argv

        def self.human(bytes)
          return "#{bytes} B" if bytes < 1024

          units = %w[KiB MiB GiB TiB]
          value = bytes.to_f
          unit = units[0]
          units.each do |u|
            value /= 1024
            unit = u
            break if value < 1024
          end
          format("%<value>.1f %<unit>s", value: value, unit: unit)
        end

        private

        def instance_entries
          entries = []
          if Dir.exist?(@local_dir)
            entries << entry(@local_dir, "the instance: rulings, grants, shelves, ledger, mined layers " \
                                         "(non-derivable; crawl pid files and stop flags stay behind)",
                             excludes: RUNNER_STATE_EXCLUDES, kind: "instance")
          end
          if File.exist?(@vectors_path)
            entries << entry(@vectors_path, "semantic vectors — time-heavy enrichment (the cost-law " \
                                            "exception in db/)", kind: "vectors")
          end
          entries
        end

        def rail_entries
          crawl_slugs.filter_map do |slug|
            tree = File.join(@canonical_dir, slug)
            next unless Dir.exist?(tree)

            entry(tree, "paced rail — months-class to re-crawl politely", kind: "crawls", slug: slug)
          end
        end

        # Manual-drop trees ride the set whatever their size (owner ruling
        # 2026-11-17): "the rest re-synced from source" cannot cover a
        # source upstream serves only to a human — re-acquisition costs
        # human hours, not compute, so the tree is carried by class or by
        # the manual_drop flag beside another class (a granted drop).
        def manual_entries
          (drop_slugs - crawl_slugs).filter_map do |slug|
            tree = File.join(@canonical_dir, slug)
            next unless Dir.exist?(tree)

            entry(tree, "manual acquisition — human-hours to re-acquire, no unattended route",
                  kind: "manual", slug: slug)
          end
        end

        # Paced-crawl sources: the rail_paced class, or the crawl flag.
        def crawl_slugs
          @crawl_slugs ||= @verdicts.select { |v| v.klass == :rail_paced || v.crawl }.map(&:slug)
        end

        # Manual-drop sources: the manual class, or the manual_drop flag.
        def drop_slugs
          @drop_slugs ||= @verdicts.select { |v| v.klass == :manual || v.manual_drop }.map(&:slug)
        end

        def huge_entries
          wired_slugs = @registry.each_source.select(&:wired).map(&:slug)
          (wired_slugs - crawl_slugs - drop_slugs).sort.filter_map do |slug|
            seconds = Eta.last_sync(@ledger, slug: slug)&.seconds
            next unless seconds && seconds >= @threshold

            tree = File.join(@canonical_dir, slug)
            next unless Dir.exist?(tree)

            entry(tree, "extra-huge: last re-sync measured #{Eta.format_seconds(seconds)}", kind: "huge", slug: slug)
          end
        end

        # Attic subtrees of sources whose whole tree is not already in the
        # set: the only strictly backup-only bytes a re-syncable source has.
        def attic_entries
          covered = crawl_slugs + manual_entries.map { |e| File.basename(e.path) } + huge_slugs
          @verdicts.select(&:attic).map(&:slug).sort.filter_map do |slug|
            next if covered.include?(slug)

            attic = File.join(@canonical_dir, slug, ".attic")
            next unless Dir.exist?(attic)

            entry(attic, "upstream-deleted bytes — no re-fetch restores these", kind: "attics", slug: slug)
          end
        end

        def resync_remainder(entries)
          backed = entries.map(&:path)
          slugs = @registry.each_source.select(&:wired).map(&:slug)
                           .reject { |slug| backed.include?(File.join(@canonical_dir, slug)) }
          seconds = 0
          unmeasured = 0
          slugs.each do |slug|
            measured = Eta.last_sync(@ledger, slug: slug)&.seconds
            measured ? seconds += measured : unmeasured += 1
          end
          [slugs.size, seconds, unmeasured]
        end

        def huge_slugs
          @huge_slugs ||= huge_entries.map { |e| File.basename(e.path) }
        end

        def entry(path, reason, excludes: [], kind: nil, slug: nil)
          Entry.new(path: path, reason: reason, bytes: @sizes ? size_of(path) : nil, excludes: excludes, kind: kind,
                    slug: slug)
        end

        def size_of(path)
          Nabu::Shell.run("du", "-sk", path).to_i * 1024
        rescue Nabu::Error
          nil
        end
      end
    end
  end
end
