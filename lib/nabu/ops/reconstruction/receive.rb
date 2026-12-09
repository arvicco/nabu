# frozen_string_literal: true

require "fileutils"
require "find"
require "pathname"
require_relative "../../errors"
require_relative "../../shell"
require_relative "../crawl_positions"
require_relative "carry"
require_relative "manifest"
require_relative "transfer"

module Nabu
  module Ops
    module Reconstruction
      # The receiving half of a partial box transfer, behind `nabu
      # reconstruct receive DEST --scope S`: what `backupset --scope S
      # --export DEST` wrote onto the drive comes into this checkout as one
      # command. In order, stopping at the first failure:
      #
      #   1. #check_drive! — the drive's copy against its own record, for
      #      the scope (Manifest.check over DEST);
      #   2. #plan / #refuse! / #copy! — the scope's trees from the record
      #      (canonical/<slug>, or an attic) and, beside each crawl tree,
      #      the crawl state the export carried (the source's approvals and
      #      run cards, Carry.state_files read over DEST/local); nothing
      #      here that the drive lacks is ever deleted, and a crawl tree
      #      here NEWER than the drive's position (or older than one this
      #      box has already seen past) is refused before anything copies;
      #   3. #check_here! — this checkout against the same record.
      #
      # The CLI adds the positions card, the enable and the next commands.
      #
      # Files travel by rsync (Nabu::Shell.run, the export's own tool):
      # `-a` keeps the mtimes, permissions and symlinks the record's digests
      # were taken over, and a re-run copies only what changed — a no-op on
      # a second receive, a resume on an interrupted one (a months-class
      # crawl tree is never re-copied whole). No --delete: files here the
      # drive does not carry stay, and the after-copy check names them.
      #
      # The instance (local/ whole) and the vectors are not received here:
      # restoring them over a running box's own instance is the combined
      # path's restore (the Book's section 7), never a merge.
      class Receive
        class Refused < Nabu::Error; end

        NOT_RECEIVED = %w[instance vectors].freeze

        # One path to copy: rel (repo-relative, the same under DEST and
        # here), its path class (a Scope class, or "crawl_state"), its
        # source, and how many files under it differ here (rsync's quick
        # check: absent, or another size or mtime).
        Item = Data.define(:rel, :kind, :slug, :pending)

        # manifest: the record at DEST (Manifest.load). drive: DEST. root:
        # the receiving checkout. scope: a Scope. marks: this box's
        # CrawlPositions. position: (slug, dir) → the crawl Position of a
        # tree, nil when none. running: slug → a live crawl pid here, nil.
        # progress: a ByteProgress for the two checks and the copy.
        def initialize(manifest:, drive:, root:, scope:, marks:, position:, running:, out: $stdout, progress: nil)
          @progress = progress
          @manifest = manifest
          @drive = File.expand_path(drive)
          @root = File.expand_path(root)
          @scope = scope
          @marks = marks
          @position = position
          @running = running
          @out = out
        end

        # The record's trees the scope takes.
        def trees
          @trees ||= Array(@manifest["trees"]).select { |tree| @scope.tree?(**Manifest.tag(tree)) }
        end

        # Sources the scope names whose tree the record does not carry:
        # they re-sync from upstream here.
        def uncarried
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
        # scope that takes the instance or the vectors.
        def plan
          kinds = @scope.classes & NOT_RECEIVED
          unless kinds.empty?
            raise Refused, "the scope takes #{kinds.sort.join(' and ')} — receive moves sources; the instance " \
                           "(local/) and the vectors are restored by the combined path (the Book's section 7)"
          end

          items = trees.map do |tree|
            tag = Manifest.tag(tree)
            Item.new(rel: tree["path"], kind: tag[:kind], slug: tag[:source], pending: pending(tree["path"]))
          end
          items + state_items
        end

        # Refuse before anything copies: a crawl running here, a crawl tree
        # here newer than the drive's, a position this box has seen past
        # the drive's, an attic whose source has no tree here yet.
        def refuse!(items)
          crawl_slugs.each { |slug| refuse_crawl!(slug) }
          items.select { |item| item.kind == "attics" }.each do |item|
            tree = File.join(@root, "canonical", item.slug)
            next if Dir.exist?(tree) && (Dir.children(tree).sort - [".attic"]).any?

            raise Refused, "#{item.rel}: #{item.slug} has no tree here yet — sync it first (bin/nabu enable " \
                           "#{item.slug} && bin/nabu sync #{item.slug}: a first fetch wants an empty directory), " \
                           "then receive again"
          end
        end

        # Copy every item (rsync -a, never --delete); returns the files copied.
        def copy!(items)
          progress = @progress || ByteProgress::Null.new
          progress.phase("receive", total: nil, count: items.size)
          copied = items.sum do |item|
            progress.entry(item.rel)
            copy_item(item, progress)
            progress.interrupt { @out.puts("  received #{item.rel} (#{plural(item.pending)})") }
            item.pending
          end
          progress.finish
          copied
        end

        def self.render_plan(items, dry_run:)
          verb = dry_run ? "would copy" : "copying"
          lines = ["#{verb} #{items.size} path(s) from the drive — nothing here is deleted:"]
          items.each { |item| lines << "  #{item.rel}  — #{item.pending} file(s) new or changed here" }
          lines << "  (nothing — the scope takes no carried path)" if items.empty?
          "#{lines.join("\n")}\n"
        end

        private

        def copy_item(item, progress)
          source = File.join(@drive, item.rel)
          target = File.join(@root, item.rel)
          if File.directory?(source)
            FileUtils.mkdir_p(target)
            BackupSet.rsync(["rsync", "-a", BackupSet::OUT_FORMAT, "#{source}/", "#{target}/"], progress)
          else
            FileUtils.mkdir_p(File.dirname(target))
            BackupSet.rsync(["rsync", "-a", BackupSet::OUT_FORMAT, source, "#{File.dirname(target)}/"], progress)
          end
        end

        def check!(root, failure)
          rows = Manifest.check(@manifest, root: root, scope: @scope, progress: @progress || ByteProgress::Null.new)
          @out.print(Manifest.render_check(rows, reference: @manifest["reference"], scope: @scope,
                                                 total: Array(@manifest["trees"]).size))
          bad = rows.count { |row| row.status != :ok }
          raise Refused, "#{failure}: #{bad} tree(s) mismatched, absent or undigested (above)" if bad.positive?

          rows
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
