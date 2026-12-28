# frozen_string_literal: true

require "fileutils"
require "pathname"
require_relative "source_class"
require_relative "../../eta"
require_relative "../../byte_progress"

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
      #     ledger, the mined layers, the semantic vectors): non-derivable
      #     or time-heavy, no upstream;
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
      #     upstream-deleted bytes no re-fetch restores;
      #   * the checkout's working notes (.docs/), when present — gitignored,
      #     so no clone brings them back.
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
        # instance.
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
        # whole: the set carries every source tree (--whole) — nothing is
        # left to re-fetch but what no tree holds.
        Result = Data.define(:entries, :threshold, :resync_count, :resync_seconds, :resync_unmeasured,
                             :all_entries, :scope, :uncarried, :whole) do
          def initialize(entries:, threshold:, resync_count:, resync_seconds:, resync_unmeasured:,
                         all_entries: nil, scope: nil, uncarried: [], whole: false)
            super(entries: entries, threshold: threshold, resync_count: resync_count,
                  resync_seconds: resync_seconds, resync_unmeasured: resync_unmeasured,
                  all_entries: all_entries || entries, scope: scope, uncarried: uncarried, whole: whole)
          end

          def total_bytes = entries.sum { |entry| entry.bytes.to_i }

          # The part of the set +scope+ takes (a Reconstruction::Scope).
          def within(scope)
            taken = all_entries.select { |entry| scope.tree?(kind: entry.kind, source: entry.slug) }
            carried = all_entries.filter_map(&:slug)
            with(entries: taken, scope: scope, uncarried: scope.slugs.to_a.sort - carried)
          end
        end

        # whole: carry every wired source's tree, measured or not — the
        # whole library, nothing re-fetched. on_size: called with each
        # path before its `du` (the sizing pass is minutes on a full
        # library; the caller shows it). scope: a Scope — only the paths
        # it takes are sized (the card and the export narrow to it with
        # Result#within; the rest stays listed, unsized). notes_dir: the
        # checkout's working notes (.docs/), carried when it exists.
        # vectors_path: where the semantic vectors are in use — inside
        # local_dir (carried with it), or, on a box whose store could not
        # yet move home (Nabu::VectorsHome), the old db/ file, carried as
        # an instance path of its own so the export never misses it.
        def initialize(registry:, verdicts:, ledger:, canonical_dir:, local_dir:, vectors_path:,
                       threshold: HUGE_SYNC_SECONDS, sizes: true, whole: false, on_size: nil, scope: nil,
                       notes_dir: nil)
          @scope = scope
          @notes_dir = notes_dir
          @whole = whole
          @on_size = on_size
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
          entries = instance_entries + rail_entries + manual_entries + huge_entries + attic_entries + notes_entries
          count, seconds, unmeasured = resync_remainder(entries)
          Result.new(entries: entries, threshold: @threshold, resync_count: count,
                     resync_seconds: seconds, resync_unmeasured: unmeasured, whole: @whole)
        end

        CLASS_WORDS = {
          "instance" => "the instance (local/) — nothing regenerates it",
          "crawls" => "paced-crawl trees",
          "manual" => "manual-drop trees",
          "huge" => "source trees",
          "attics" => "attics of trees not carried",
          "notes" => "the checkout's working notes (.docs/)",
          "crawl_state" => "crawl state files"
        }.freeze

        # compact: one line per path class instead of one per path — the
        # card an export prints before it copies (a whole library is
        # hundreds of paths; the full list is the card on its own).
        def self.render(result, compact: false)
          title = "the combined path: back up these, re-sync the rest"
          title = "the whole library: every source tree carried" if result.whole
          lines = ["reconstruct backupset — #{title}", ""]
          if result.scope
            lines[0] += " (scope: #{result.scope} — #{result.entries.size} of #{result.all_entries.size} paths)"
            unless result.uncarried.empty?
              lines << "  not in the set (re-synced from upstream on the receiver): #{result.uncarried.join(', ')}"
              lines << ""
            end
          end
          lines.concat(compact ? class_lines(result) : entry_lines(result))
          lines << ""
          total = result.total_bytes
          sized = total.positive? ? " · #{human(total)}" : nil
          lines << "backup set: #{result.entries.size} paths#{sized}"
          # A whole copy re-syncs nothing: no remainder, no threshold.
          unless result.whole
            remainder = "re-sync remainder: #{result.resync_count} wired sources · " \
                        "#{Eta.format_seconds(result.resync_seconds)} summed measured compute"
            remainder += " · #{result.resync_unmeasured} unmeasured" if result.resync_unmeasured.positive?
            lines << remainder
            lines << "threshold: a last sync at/past #{result.threshold / 60} min puts a tree in the set"
          end
          lines << ""
          lines << restore_order(result)
          "#{lines.join("\n")}\n"
        end

        def self.entry_lines(result)
          result.entries.map do |entry|
            size = (entry.bytes ? human(entry.bytes) : "-").rjust(8)
            "  #{size}  #{entry.path}  — #{entry.reason}"
          end
        end
        private_class_method :entry_lines

        def self.class_lines(result)
          result.entries.group_by(&:kind).map do |kind, entries|
            bytes = entries.sum { |entry| entry.bytes.to_i }
            size = (bytes.positive? ? human(bytes) : "-").rjust(10)
            count = entries.size == 1 ? "" : "#{entries.size} "
            "  #{size}  #{count}#{CLASS_WORDS.fetch(kind.to_s, kind.to_s)}"
          end
        end
        private_class_method :class_lines

        # An attic-only entry (canonical/SLUG/.attic of a tree the set does
        # not carry) is restored after its source's first sync — a git
        # source's first fetch clones into an empty directory. An attic
        # INSIDE a carried tree travels with the tree. The receiving box
        # finds the export on its mounted drive (receive and check with no
        # argument); the combined set comes in by `reconstruct receive`, its
        # attic-only entries by `reconstruct receive --attics` after.
        def self.restore_order(result)
          if result.whole && result.scope.nil?
            return "restore order: 1. clone + bundle install  2. in the clone, the drive plugged in: reconstruct " \
                   "receive (it finds the export on the mounted drive; checks the drive, copies the set in, checks " \
                   "the checkout)  3. rake tools:embed tools:hooks  " \
                   "4. the rebuild  5. reconstruct verify --against reconstruction-manifest.yml --strict"
          end
          if result.scope.nil?
            attics = result.entries.any? { |entry| entry.kind == "attics" }
            aside = ", its attic-only entries aside (an attic inside a carried tree travels with it)" if attics
            receive = "2. in the clone, the drive plugged in: reconstruct receive (it checks the drive, copies the " \
                      "set in#{aside}, checks the checkout)  "
            steps = [receive]
            steps << "enable + sync the remainder desk by desk (the Book's command path)  " if
              result.resync_count.positive?
            steps << "reconstruct receive --attics (after each such source's first sync)  " if attics
            numbered = steps.drop(1).each_with_index.map { |step, index| "#{index + 3}. #{step}" }
            last = steps.size + 2
            return "restore order: 1. clone + bundle install + rake tools:*  #{steps.first}#{numbered.join}" \
                   "#{last}. the rebuild  #{last + 1}. reconstruct verify --against"
          end

          check = "1. reconstruct check (it finds the export on the mounted drive and checks its copy)  "

          "restore order: #{check}2. clone + bundle install + rake tools:*  " \
            "3. restore the set, its attic-only entries aside (an attic inside a carried tree travels with it)  " \
            "4. enable + sync the remainder desk by desk (the Book's command path)  5. restore the attic-only " \
            "entries (after each source's first sync)  6. the rebuild  7. reconstruct verify --against"
        end
        private_class_method :restore_order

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
        #
        # progress: a ByteProgress — one entry per path, the bytes of each
        # file as rsync reports it copied (--out-format; files already at
        # dest are reported by no line and settle with their entry).
        def self.export(result, root:, dest:, around: nil, progress: ByteProgress::Null.new)
          root = File.expand_path(root)
          result.entries.each do |entry|
            rel = Pathname(File.expand_path(entry.path)).relative_path_from(Pathname(root)).to_s
            yield rel, entry.bytes if block_given?
            progress.entry(rel, bytes: entry.bytes)
            # Per entry, into its own parent under dest: portable where
            # rsync --relative's /./ anchor is not (macOS openrsync).
            target = File.join(dest, File.dirname(rel))
            copy = lambda do
              FileUtils.mkdir_p(target)
              rsync(rsync_argv(entry, File.join(root, rel), "#{target}/"), progress)
            end
            around ? around.call(entry, rel, copy) : copy.call
            progress.entry_done
          end
        end

        # One line per transferred item: "<bytes> <name>". A directory's
        # own line (name ending "/") carries no file bytes.
        OUT_FORMAT = "--out-format=%l %n"

        # Run one rsync, reporting each copied file's bytes as it lands.
        def self.rsync(argv, progress)
          Nabu::Shell.stream(*argv) do |line|
            bytes, name = line.split(" ", 2)
            progress.add(bytes.to_i) if bytes&.match?(/\A\d+\z/) && name && !name.chomp.end_with?("/")
          end
        end

        def self.rsync_argv(entry, source, target)
          argv = ["rsync", "-a", "--delete", OUT_FORMAT]
          unless entry.excludes.empty?
            # Anchored at the transfer root, which holds the entry's own
            # basename: "/local/trickle/*.pid".
            argv << "--delete-excluded"
            entry.excludes.each { |pattern| argv.push("--exclude", "/#{File.basename(source)}/#{pattern}") }
          end
          argv.push(source, target)
        end
        private_class_method :rsync_argv

        def self.human(bytes) = ByteProgress.human(bytes)

        private

        def instance_entries
          entries = []
          if Dir.exist?(@local_dir)
            entries << entry(@local_dir, "the instance: rulings, grants, shelves, ledger, mined layers, " \
                                         "semantic vectors (crawl pid files and stop flags stay behind)",
                             excludes: RUNNER_STATE_EXCLUDES, kind: "instance")
          end
          if File.exist?(@vectors_path) && !inside?(@vectors_path, @local_dir)
            entries << entry(@vectors_path, "semantic vectors still at their old db/ place (they move into " \
                                            "local/ when no process holds them)", kind: "instance")
          end
          entries
        end

        def inside?(path, dir)
          File.expand_path(path).start_with?("#{File.expand_path(dir)}/")
        end

        def notes_entries
          return [] unless @notes_dir && Dir.exist?(@notes_dir)

          [entry(@notes_dir, "the checkout's working notes — gitignored, no clone brings them back", kind: "notes")]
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
          @manual_entries ||= (drop_slugs - crawl_slugs).filter_map do |slug|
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

        # Memoized with manual_entries: the attic pass asks both again, and
        # each entry is one `du` of its tree.
        # --whole takes every registered tree on disk — modules (wired:
        # false by construction) and unwired sources included: the whole
        # library is what canonical/ holds, and nothing is fetched there.
        def huge_entries
          candidates = @registry.each_source.select { |entry| @whole || entry.wired }.map(&:slug)
          @huge_entries ||= (candidates - crawl_slugs - drop_slugs).sort.filter_map do |slug|
            tree = File.join(@canonical_dir, slug)
            next unless Dir.exist?(tree)
            next entry(tree, "the whole library — carried, not re-fetched", kind: "huge", slug: slug) if @whole

            seconds = Eta.last_sync(@ledger, slug: slug)&.seconds
            next unless seconds && seconds >= @threshold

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
          sized = @sizes && (@scope.nil? || @scope.tree?(kind: kind, source: slug))
          @on_size&.call(path) if sized
          Entry.new(path: path, reason: reason, bytes: sized ? size_of(path) : nil, excludes: excludes, kind: kind,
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
