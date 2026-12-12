# frozen_string_literal: true

require "fileutils"
require_relative "backup_set"
require_relative "carry"
require_relative "crawl_pause"
require_relative "manifest"

module Nabu
  module Ops
    module Reconstruction
      # The owner-fired copy behind `reconstruct backupset --export DEST`:
      # the backup set (whole, or the part a scope takes) materialized under
      # DEST, then THE ONE full reference record written beside it —
      # digesting the copy, never the live tree.
      #
      # A scoped copy digests only what it carried; every other tree keeps
      # the digest an earlier export to the same DEST recorded (or is
      # recorded undigested), so the record at DEST stays the one full
      # truth while the copy grows part by part, and `reconstruct check
      # --scope` proves each part on its own. Re-running a copy changes
      # nothing that has not changed (rsync -a --delete; the same digests).
      class Transfer
        MANIFEST_FILE = "reconstruction-manifest.yml"

        # result: a BackupSet::Result (its #within for a scope). manifest:
        # (digest_root:, digest_scope:, previous_trees:, digests:) → the
        # record's hash — the caller's Manifest.new(...).build, so the
        # census, sources and canaries come from the live catalog.
        # crawl_state: slug → the files of that crawl source's state under
        # local/ (Carry.state_files) — copied beside its tree when the
        # scope does not take the whole instance, so the crawl position
        # (ledger in the tree, approval terms in local/) travels with
        # EVERY copy. scrub: strips runner state from the copy of local/
        # (Carry.scrub!).
        # pause: a CrawlPause — a live crawl's tree is copied with its crawl
        # paused, and the copy checked exactly against the paused tree
        # before the crawl resumes (nil = no crawl is live, or none is
        # looked for).
        # digest: path → its digest (Manifest.digest; a seam for tests).
        # progress: a ByteProgress — the copy and the digest are each one
        # pass on it (the manifest callable reports its trees to the same
        # object); without one, each path is announced as one plain line.
        def initialize(result:, root:, dest:, manifest:, out: $stdout, crawl_state: nil,
                       scrub: Carry.method(:scrub!), pause: nil, digest: Manifest.method(:digest), progress: nil)
          @progress = progress
          @pause = pause
          @digest = digest
          @result = result
          @root = root
          @dest = dest
          @manifest = manifest
          @out = out
          @crawl_state = crawl_state
          @scrub = scrub
          @digests = {}
        end

        def manifest_path = File.join(@dest, MANIFEST_FILE)

        # Copy, scrub the copy's runner state, then record; returns the
        # written record's hash.
        def run!
          previous = previous_trees
          set = with_crawl_state(@result)
          copy(set)
          scrub_copy
          prune_old_vectors(set)
          say("exported #{set.entries.size} path(s) to #{@dest}; digesting into the record " \
              "(reads every carried byte)…")
          @progress&.phase("digest", total: bytes_of(@result), count: @result.entries.size)
          record = @manifest.call(digest_root: @dest, digest_scope: @result.scope, previous_trees: previous,
                                  digests: @digests)
          @progress&.finish
          Manifest.write(record, manifest_path)
          record
        end

        private

        def copy(set)
          @progress&.phase("copy", total: bytes_of(set), count: set.entries.size)
          BackupSet.export(set, root: @root, dest: @dest, around: method(:copy_entry),
                                progress: @progress || ByteProgress::Null.new) do |rel, bytes|
            next if @progress

            sized = bytes ? " (#{BackupSet.human(bytes)})" : ""
            @out.puts("  exporting #{rel}#{sized}")
          end
          @progress&.finish
        end

        # A sized set's bytes; nil when its sizes were skipped.
        def bytes_of(set)
          total = set.entries.sum { |entry| entry.bytes.to_i }
          total.positive? ? total : nil
        end

        # A durable line: the live progress line (when one is shown)
        # steps aside for it.
        def say(line)
          @progress ? @progress.interrupt { @out.puts(line) } : @out.puts(line)
        end

        # A scoped copy that leaves the instance behind still carries each
        # copied crawl source's own state files (crawl_state entries: copied,
        # never part of the record's trees — local/ as a whole is).
        def with_crawl_state(result)
          return result if @crawl_state.nil? || result.scope.nil? || result.scope.classes.include?("instance")

          slugs = result.entries.select { |entry| entry.kind == "crawls" }.map(&:slug).uniq
          extra = slugs.flat_map do |slug|
            @crawl_state.call(slug).map do |path|
              BackupSet::Entry.new(path: path, reason: "the crawl state of #{slug}", bytes: nil,
                                   kind: "crawl_state", slug: slug)
            end
          end
          result.with(entries: result.entries + extra)
        end

        def scrub_copy
          local = File.join(@dest, "local")
          return unless Dir.exist?(local)

          done = @scrub.call(local_dir: local)
          return if done.values.all?(&:empty?)

          say("runner state stripped from the copy: #{done[:cards].size} run card(s) carried as " \
              "stopped-resumable, #{done[:approvals].size} approval(s) with open runs closed, " \
              "#{done[:removed].size} pid/stop/seen file(s) removed")
        end

        # An export written before the vectors moved into local/ left them
        # at DEST/db/vectors.sqlite3. Once this copy carries local/ — the
        # vectors inside it — and no old-place entry of its own (a box
        # whose store has not moved yet), that copy is stale: removed, so
        # a hand rsync of DEST back never plants two stores.
        def prune_old_vectors(set)
          return unless set.entries.any? { |entry| entry.kind == "instance" && entry.slug.nil? }

          old = File.join(@dest, Scope::LEGACY_VECTORS)
          here = File.join(File.expand_path(@root), Scope::LEGACY_VECTORS)
          return if set.entries.any? { |entry| File.expand_path(entry.path) == here } || !File.exist?(old)

          ["", "-wal", "-shm"].each { |suffix| FileUtils.rm_f("#{old}#{suffix}") }
          say("removed the vectors an earlier export left at #{Scope::LEGACY_VECTORS} — they ride inside local/ now")
        end

        # A crawl tree is copied with its live crawl paused and checked
        # exactly while still paused: the copy's digest must equal the
        # paused tree's, byte for byte (no tolerance for a moving target);
        # that digest is the one the record carries.
        def copy_entry(entry, rel, copy)
          return copy.call unless @pause && entry.kind == "crawls"

          @pause.around(entry.slug) do
            copy.call
            exact!(rel)
          end
        end

        def exact!(rel)
          say("  #{rel}: checking the copy against the tree (reads both in full)…")
          paused = @digest.call(File.join(@root, rel))
          copied = @digest.call(File.join(@dest, rel))
          unless paused == copied
            raise CrawlPause::Error,
                  "#{rel}: the copy differs from the paused tree (#{words(paused)} paused, #{words(copied)} " \
                  "copied) — not recorded; copy it again"
          end

          @digests[rel] = copied
          say("  #{rel}: the copy matches the paused tree exactly (#{words(copied)})")
        end

        def words(digest)
          return "absent" if digest.nil?

          "#{digest['files']} files / #{digest['bytes']} B / #{digest['sha256'][0, 12]}"
        end

        # The record an earlier export left at DEST — its digests stand for
        # the trees this copy does not carry. A scoped copy only; a whole
        # copy digests everything afresh.
        def previous_trees
          return [] if @result.scope.nil? || !File.file?(manifest_path)

          Array(Manifest.load(manifest_path)["trees"])
        rescue Psych::Exception
          []
        end
      end
    end
  end
end
