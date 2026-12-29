# frozen_string_literal: true

require "fileutils"
require "find"
require "pathname"
require_relative "../../errors"
require_relative "../../shell"
require_relative "../../grant_gate"
require_relative "../crawl_positions"
require_relative "../rebuild_preflight"
require_relative "carry"
require_relative "manifest"
require_relative "transfer"

module Nabu
  module Ops
    module Reconstruction
      # The receiving half of a box transfer, behind `nabu reconstruct
      # receive DEST [--scope S]`: what `backupset --export DEST` wrote onto
      # the drive comes into this checkout as one command. In order,
      # stopping at the first failure:
      #
      #   1. #check_drive! — the drive's copy against its own record (for
      #      the scope, or every tree of a whole copy);
      #   2. #plan / #refuse! / #copy! — the trees from the record
      #      (canonical/<slug>, or an attic) and, beside each crawl tree of
      #      a scoped copy, the crawl state the export carried (the
      #      source's approvals and run cards, Carry.state_files read over
      #      DEST/local); nothing here that the drive lacks is ever
      #      deleted, and a crawl tree here NEWER than the drive's position
      #      (or older than one this box has already seen past) is refused
      #      before anything copies;
      #   3. #check_here! — this checkout against the same record.
      #
      # The CLI adds the positions card, the grants (#carry_grants!), the
      # enable and the next commands.
      #
      # A WHOLE copy (no scope: the record of `backupset --whole --export`)
      # takes every tree the record lists — the instance (local/), the
      # vectors, every source tree with its attic inside, the checkout's
      # working notes — into a FRESH clone, then the record itself beside
      # db/ (where `reconstruct verify --against` and the rebuild's disk
      # estimate read it). It refuses a checkout that already holds a
      # library (a catalog) or an instance of its own (files under local/
      # the drive does not carry): the instance is restored, never merged.
      # It also refuses a volume without room for what the copy still
      # lacks AND the rebuild after it (RebuildPreflight.fresh_estimate).
      #
      # Files travel by rsync (the export's own tool): `-a` keeps the
      # mtimes, permissions and symlinks the record's digests were taken
      # over, and a re-run copies only what changed — a no-op on a second
      # receive, a resume on an interrupted one (a months-class crawl tree
      # is never re-copied whole). No --delete: files here the drive does
      # not carry stay, and the after-copy check names them.
      #
      # A scoped receive never takes the instance, the vectors or the
      # working notes: restoring them over a running box's own is the whole
      # receive's job (into a fresh clone), never a merge.
      #
      # The COMBINED set (no scope, a record that is not a whole copy's:
      # the set `backupset --export` computes — the instance, the trees
      # dear to re-fetch, the attics of trees it does not carry) comes in
      # two passes of the same command (+combined+): :set takes every tree
      # but the attic-only entries into a fresh clone, as a whole copy
      # does (the same refusals, the record beside db/); :attics, run after
      # each such source's first sync, takes the attic-only entries alone
      # — a restored attic alone would leave canonical/SLUG non-empty, and
      # a first fetch wants an empty directory.
      class Receive
        class Refused < Nabu::Error; end

        # The semantic vectors are part of the instance (local/); an export
        # written before they moved there carries them as a tree of their
        # own (db/vectors.sqlite3), read as the instance's (Scope.tree_tag)
        # and landed at their local/ home (Manifest.landing).
        NOT_RECEIVED = %w[instance notes].freeze

        # rsync's temp file beside the file it is writing: "." + the name +
        # "." + random letters and digits (6 in rsync, 10 in openrsync). A
        # hard kill mid-copy leaves one behind.
        RSYNC_TEMP = /\A\.(.+)\.[A-Za-z0-9]{6,10}\z/

        # One path to copy: rel (repo-relative, the same under DEST and
        # here), its path class (a Scope class, or "crawl_state"), its
        # source, how many files under it differ here (rsync's quick check:
        # absent, or another size or mtime — nil for a whole copy, which
        # does not walk every file before it copies), and its recorded
        # bytes (nil when unrecorded). here: where it lands in this
        # checkout (rel, except an older record's vectors tree).
        Item = Data.define(:rel, :kind, :slug, :pending, :bytes, :here) do
          def initialize(rel:, kind:, slug:, pending:, bytes: nil, here: Manifest.landing(rel)) = super
        end

        # manifest: the record at DEST (Manifest.load). drive: DEST. root:
        # the receiving checkout. scope: a Scope, nil for a whole copy.
        # marks: this box's CrawlPositions. position: (slug, dir) → the
        # crawl Position of a tree, nil when none. running: slug → a live
        # crawl pid here, nil. progress: a ByteProgress for the checks and
        # the copy. free: path → bytes available on its volume (a whole
        # copy's room check; nil skips it). grants_path / provenance_path:
        # this box's grants.yml and grants-provenance.yml (#carry_grants!).
        def initialize(manifest:, drive:, root:, scope:, marks:, position:, running:, out: $stdout, progress: nil,
                       free: nil, grants_path: nil, provenance_path: nil, combined: nil)
          raise ArgumentError, "combined: #{combined.inspect}" unless [nil, :set, :attics].include?(combined)

          @combined = combined
          @progress = progress
          @manifest = manifest
          @drive = File.expand_path(drive)
          @root = File.expand_path(root)
          @scope = scope
          @marks = marks
          @position = position
          @running = running
          @out = out
          @free = free
          @grants_path = grants_path
          @provenance_path = provenance_path
        end

        def whole? = @scope.nil? && @combined.nil?

        # A pass of the combined set (+combined+: :set or :attics).
        def combined? = !@combined.nil?

        # Does this pass land a library from nothing (the instance, the
        # record): a whole copy, or the combined set's first pass.
        def landing? = whole? || @combined == :set

        # Is the record a whole copy's? Its own word (`whole: true`); a
        # record written before exports said so (no `whole` key at all)
        # counts when it carries the instance and no attic-only entry —
        # the shape every whole export had.
        def self.whole_record?(manifest)
          return manifest["whole"] == true if manifest.key?("whole")

          tags = Array(manifest["trees"]).map { |tree| Manifest.tag(tree)[:kind] }
          tags.include?("instance") && !tags.include?("attics")
        end

        # The record's trees the scope takes (every tree, for a whole copy).
        def trees
          all = Array(@manifest["trees"])
          @trees ||= if whole? then all
                     elsif combined? then all.select { |tree| attic_only?(tree) == (@combined == :attics) }
                     else all.select { |tree| @scope.tree?(**Manifest.tag(tree)) }
                     end
        end

        # Sources the scope names whose tree the record does not carry:
        # they re-sync from upstream here.
        def uncarried
          return [] if whole? || combined?

          carried = Array(@manifest["trees"]).filter_map { |tree| Manifest.tag(tree)[:source] }
          (@scope.slugs.to_a - carried).sort
        end

        # The received sources (their trees, or attics, arrived).
        def slugs = trees.filter_map { |tree| Manifest.tag(tree)[:source] }.uniq.sort

        # The crawl sources among them.
        def crawl_slugs
          crawls = trees.map { |tree| Manifest.tag(tree) }.select { |tag| tag[:kind] == "crawls" }
          crawls.filter_map { |tag| tag[:source] }.uniq.sort
        end

        # The drive's position of +slug+'s crawl, from the record's
        # crawls: section (the position as copied), nil when not recorded.
        def drive_position(slug)
          row = (@manifest["crawls"] || {})[slug]
          row && CrawlPositions::Position.from_h(row.merge("slug" => slug))
        end

        def check_drive! = check!(@drive, "the drive's copy at #{@drive} does not match its own record")

        def check_here!
          check!(@root, "this checkout does not match the record after the copy (files here the drive does not " \
                        "carry are kept, never deleted)")
        end

        # Every path to copy, with its pending count. Raises Refused for a
        # scope that takes the instance, the vectors or the working notes,
        # and for a whole receive of a record that is not a whole copy's.
        def plan
          return combined_plan if combined?

          whole? ? whole_plan : scoped_plan
        end

        # Refuse before anything copies: a crawl running here, a crawl tree
        # here newer than the drive's, a position this box has seen past
        # the drive's, an attic whose source has no tree here yet — and,
        # for a whole copy, a checkout that is not a fresh clone or a
        # volume without room for the copy and the rebuild.
        def refuse!(items)
          refuse_fresh! if landing?
          crawl_slugs.each { |slug| refuse_crawl!(slug) }
          items.select { |item| item.kind == "attics" }.each do |item|
            tree = File.join(@root, "canonical", item.slug)
            next if Dir.exist?(tree) && (Dir.children(tree).sort - [".attic"]).any?

            raise Refused, "#{item.rel}: #{item.slug} has no tree here yet — sync it first (bin/nabu enable " \
                           "#{item.slug} && bin/nabu sync #{item.slug}: a first fetch wants an empty directory), " \
                           "then receive again"
          end
          refuse_space!(items) if landing?
        end

        # Copy every item (rsync -a, never --delete); returns the files
        # copied (as rsync reports them). The temp files a killed earlier
        # copy left are then swept (#sweep_temp_files!), and a whole copy
        # puts the record beside db/.
        def copy!(items)
          progress = @progress || ByteProgress::Null.new
          sized = items.map(&:bytes)
          progress.phase("receive", total: sized.all? ? sized.sum : nil, count: items.size)
          copied = items.sum do |item|
            progress.entry(item.rel, bytes: item.bytes)
            count = copy_item(item, progress)
            progress.entry_done
            progress.interrupt { @out.puts("  received #{item.rel} (#{plural(count)})") }
            count
          end
          progress.finish
          sweep_temp_files!(items)
          place_record! if landing?
          copied
        end

        # Remove what a hard-killed earlier copy left under the received
        # paths: rsync temp files (RSYNC_TEMP) the drive does not carry —
        # the after-copy check would read their tree as mismatched. Returns
        # the paths removed.
        def sweep_temp_files!(items)
          removed = items.flat_map { |item| temp_files(item) }.uniq
          removed.each { |path| File.delete(path) }
          unless removed.empty?
            example = Pathname(removed.first).relative_path_from(Pathname(@root))
            @out.puts("  removed #{removed.size} leftover temp file(s) of an interrupted copy (e.g. #{example})")
          end
          removed
        end

        # Record each received source's licence grant here (and its
        # provenance row), through the grants gateway — the rows the
        # export carried in the record. Returns the slugs recorded now;
        # dry: names them, writes nothing.
        def carry_grants!(dry: false)
          rows = @manifest["grants"] || {}
          gate = GrantGate.new(ledger: nil, grants_path: @grants_path, provenance_path: @provenance_path)
          slugs.select { |slug| rows[slug]&.dig("grant") }.select do |slug|
            next !gate.acknowledged?(slug) if dry

            gate.carry!(slug: slug, grant: rows[slug]["grant"], provenance: rows[slug]["provenance"])
          end
        end

        def self.render_plan(items, dry_run:)
          verb = dry_run ? "would copy" : "copying"
          lines = ["#{verb} #{items.size} path(s) from the drive — nothing here is deleted:"]
          items.each do |item|
            sized = item.bytes && "  — #{ByteProgress.human(item.bytes)}"
            name = item.here == item.rel ? item.rel : "#{item.rel} -> #{item.here}"
            lines << if item.pending.nil?
                       "  #{name}#{sized}"
                     else
                       "  #{name}  — #{item.pending} file(s) new or changed here"
                     end
          end
          lines << "  (nothing — the scope takes no carried path)" if items.empty?
          "#{lines.join("\n")}\n"
        end

        private

        def scoped_plan
          kinds = @scope.classes & NOT_RECEIVED
          unless kinds.empty?
            raise Refused, "the scope takes #{kinds.sort.join(' and ')} — receive --scope moves sources; the " \
                           "instance (local/), the vectors and the working notes come with the whole copy " \
                           "(`reconstruct receive DEST` into a fresh clone, from a `backupset --whole` export)"
          end

          items = trees.map do |tree|
            tag = Manifest.tag(tree)
            Item.new(rel: tree["path"], kind: tag[:kind], slug: tag[:source], pending: pending(tree["path"]))
          end
          items + state_items
        end

        # The combined set's pass: its trees as recorded, sized; never a
        # whole copy's record (that comes in by the whole receive).
        def combined_plan
          if self.class.whole_record?(@manifest)
            raise Refused, "the record at #{@drive} is the whole library — --attics takes the attic-only entries " \
                           "of a combined set; receive this one without it"
          end

          trees.map do |tree|
            tag = Manifest.tag(tree)
            Item.new(rel: tree["path"], kind: tag[:kind], slug: tag[:source], pending: nil, bytes: tree["bytes"])
          end
        end

        def attic_only?(tree) = Manifest.tag(tree)[:kind] == "attics"

        def whole_plan
          unless self.class.whole_record?(@manifest)
            raise Refused, "the record at #{@drive} is the combined set, not the whole library — receive part " \
                           "of it with --scope, or restore it by the Book's section 7"
          end

          trees.map do |tree|
            tag = Manifest.tag(tree)
            Item.new(rel: tree["path"], kind: tag[:kind], slug: tag[:source], pending: nil, bytes: tree["bytes"])
          end
        end

        # A whole copy lands only in a fresh clone (or the same copy
        # interrupted): no catalog here, and no file under local/ the
        # drive does not carry.
        def refuse_fresh!
          catalog = File.join(@root, "db", "catalog.sqlite3")
          if File.exist?(catalog)
            raise Refused, "this checkout already holds a library (#{catalog}) — a whole copy is received into a " \
                           "fresh clone, never over a library; receive part of it with --scope instead"
          end

          own = own_instance_files
          return if own.empty?

          raise Refused, "this checkout holds an instance of its own: #{own.size} file(s) under local/ the drive " \
                         "does not carry (e.g. #{own.first}) — a whole copy is received into a fresh clone, never " \
                         "merged over another instance"
        end

        # Files under local/ here that the copy did not bring: neither on
        # the drive's local/, nor landed from elsewhere on it (an older
        # record's vectors tree), nor the temp file of a copy a hard kill
        # interrupted (swept after the copy).
        def own_instance_files
          here = File.join(@root, "local")
          return [] unless Dir.exist?(here)

          landed = trees.filter_map do |tree|
            rel = Manifest.landing(tree["path"])
            rel.delete_prefix("local/") if rel != tree["path"] && rel.start_with?("local/")
          end
          own = files(here).reject do |rel|
            rel.empty? || File.exist?(File.join(@drive, "local", rel)) || landed.include?(rel) ||
              interrupted_copy?(rel, landed)
          end
          own.map { |rel| "local/#{rel}" }.sort
        end

        # An rsync temp file ("." + name + "." + letters) of a file the copy
        # brings into local/.
        def interrupted_copy?(rel, landed)
          name = File.basename(rel).match(RSYNC_TEMP)&.[](1)
          return false if name.nil?

          sibling = File.join(File.dirname(rel), name).delete_prefix("./")
          File.exist?(File.join(@drive, "local", sibling)) || landed.include?(sibling)
        end

        # Room for what the copy still lacks plus the rebuild that follows
        # (the rebuild's own fresh-box estimate, with its headroom).
        def refuse_space!(items)
          return if @free.nil?

          available = @free.call(@root)
          return if available.nil?

          total = items.sum { |item| item.bytes.to_i }
          lacking = [total - held_bytes(items), 0].max
          estimate = RebuildPreflight.fresh_estimate(record: @manifest, canonical_dir: File.join(@root, "canonical"))
          rebuild = (estimate.bytes * RebuildPreflight::DISK_HEADROOM).round
          return if lacking + rebuild <= available

          raise Refused, "#{@root} has #{human(available)} free; the copy still needs #{human(lacking)} (of " \
                         "#{human(total)}) and the rebuild after it ≈ #{human(rebuild)} " \
                         "(#{RebuildPreflight::DISK_HEADROOM}× #{estimate.basis}) — " \
                         "#{human(lacking + rebuild - available)} short"
        end

        # What an interrupted earlier receive already put here (one du per
        # path that exists — none on a fresh clone), shown on the live line.
        def held_bytes(items)
          present = items.select { |item| File.exist?(File.join(@root, item.here)) }
          return 0 if present.empty?

          progress = @progress || ByteProgress::Null.new
          progress.phase("size here", total: nil, count: present.size)
          held = present.sum do |item|
            progress.entry(item.rel)
            bytes = du(File.join(@root, item.here))
            progress.add(bytes)
            progress.entry_done
            bytes
          end
          progress.finish
          held
        end

        def du(path)
          Nabu::Shell.run("du", "-sk", path).to_i * 1024
        rescue Nabu::Error
          0
        end

        def human(bytes) = ByteProgress.human(bytes)

        def place_record!
          # By rsync like every other carried file (mtime kept).
          Nabu::Shell.run("rsync", "-a", File.join(@drive, Transfer::MANIFEST_FILE), "#{@root}/")
          @out.puts("  the record placed beside db/: #{Transfer::MANIFEST_FILE}")
        end

        # The rsync temp files under (or, for a file, beside) one received
        # path that the drive does not carry. A directory is walked by
        # find(1) for dot-files only (a whole tree's walk in C, not Ruby).
        def temp_files(item)
          target = File.join(@root, item.here)
          if File.directory?(target) && !File.symlink?(target)
            found = Nabu::Shell.run("find", target, "-type", "f", "-name", ".*").lines.map(&:chomp)
            found.select { |path| temp_here?(path) }
          else
            dir = File.dirname(target)
            name = File.basename(target)
            return [] unless File.directory?(dir)

            Dir.children(dir).sort.filter_map do |child|
              path = File.join(dir, child)
              path if child.match(RSYNC_TEMP)&.[](1) == name && temp_here?(path)
            end
          end
        end

        def temp_here?(path)
          return false unless File.basename(path).match?(RSYNC_TEMP)

          rel = Pathname(path).relative_path_from(Pathname(@root)).to_s
          !(File.exist?(File.join(@drive, rel)) || File.symlink?(File.join(@drive, rel)))
        end

        def copy_item(item, progress)
          source = File.join(@drive, item.rel)
          target = File.join(@root, item.here)
          if File.directory?(source)
            FileUtils.mkdir_p(target)
            counted_rsync(["rsync", "-a", BackupSet::OUT_FORMAT, "#{source}/", "#{target}/"], progress)
          else
            FileUtils.mkdir_p(File.dirname(target))
            counted_rsync(["rsync", "-a", BackupSet::OUT_FORMAT, source, "#{File.dirname(target)}/"], progress)
          end
        end

        # One rsync, its copied files counted (a directory's own line,
        # ending "/", is no file).
        def counted_rsync(argv, progress)
          files = 0
          counter = Object.new
          counter.define_singleton_method(:add) do |bytes|
            files += 1
            progress.add(bytes)
          end
          BackupSet.rsync(argv, counter)
          files
        end

        def check!(root, failure)
          record = combined? ? @manifest.merge("trees" => trees) : @manifest
          rows = Manifest.check(record, root: root, scope: @scope, progress: @progress || ByteProgress::Null.new)
          @out.print(Manifest.render_check(rows, reference: @manifest["reference"], scope: @scope || pass_label,
                                                 total: Array(@manifest["trees"]).size))
          bad = rows.count { |row| row.status != :ok }
          raise Refused, "#{failure}: #{bad} tree(s) mismatched, absent or undigested (above)" if bad.positive?

          rows
        end

        # The check's label for a combined pass (nil otherwise).
        def pass_label
          return nil unless combined?

          @combined == :attics ? "the attic-only entries" : "the combined set, its attic-only entries aside"
        end

        # The crawl state the export carried beside each crawl tree (its
        # approvals and run cards), as found on the drive.
        def state_items
          local = File.join(@drive, "local")
          crawl_slugs.flat_map do |slug|
            Carry.state_files(local_dir: local, slug: slug).map do |path|
              rel = Pathname(File.expand_path(path)).relative_path_from(Pathname(@drive)).to_s
              Item.new(rel: rel, kind: "crawl_state", slug: slug, pending: pending(rel))
            end
          end
        end

        def refuse_crawl!(slug)
          pid = @running.call(slug)
          raise Refused, "#{slug}: a crawl of it is running here (pid #{pid}) — stop it before receiving" if pid

          drive = drive_position(slug)
          return if drive.nil?

          here = @position.call(slug, File.join(@root, "canonical", slug))
          if here && drive.older_than?(here)
            raise Refused, "#{slug}: the crawl tree here (#{here.render}) is NEWER than the drive's copy " \
                           "(#{drive.render}) — not overwritten; this box is ahead, keep crawling here"
          end
          seen = @marks.seen(slug)
          return unless seen && drive.older_than?(seen)

          raise Refused, "#{slug}: this box has already seen a newer position (#{seen.render}) than the drive's " \
                         "copy (#{drive.render}) — a crawl start here would refuse it; to go back to the " \
                         "drive's copy deliberately: bin/nabu reconstruct positions --forget #{slug}, then " \
                         "receive again"
        end

        # Files under the drive's +rel+ that are absent here or differ in
        # size or mtime (rsync -a's quick check).
        def pending(rel)
          source = File.join(@drive, rel)
          return 0 unless File.exist?(source) || File.symlink?(source)

          files(source).count do |relpath|
            mine = File.join(@root, rel, relpath)
            theirs = relpath.empty? ? source : File.join(source, relpath)
            differs?(theirs, relpath.empty? ? File.join(@root, rel) : mine)
          end
        end

        def files(source)
          return [""] unless File.directory?(source) && !File.symlink?(source)

          prefix = "#{source.chomp('/')}/"
          found = []
          Find.find(source) do |path|
            found << path.delete_prefix(prefix) unless File.lstat(path).directory?
          end
          found
        end

        def differs?(theirs, mine)
          a = File.lstat(theirs)
          b = File.lstat(mine)
          return File.readlink(theirs) != File.readlink(mine) if a.symlink? && b.symlink?

          a.symlink? != b.symlink? || a.size != b.size || a.mtime.to_i != b.mtime.to_i
        rescue Errno::ENOENT
          true
        end

        def plural(count) = count == 1 ? "1 file" : "#{count} files"
      end
    end
  end
end
