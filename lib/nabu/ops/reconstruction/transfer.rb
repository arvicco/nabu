# frozen_string_literal: true

require "fileutils"
require_relative "backup_set"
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
        def initialize(result:, root:, dest:, manifest:, out: $stdout)
          @result = result
          @root = root
          @dest = dest
          @manifest = manifest
          @out = out
          @digests = {}
        end

        def manifest_path = File.join(@dest, MANIFEST_FILE)

        # Copy, then record; returns the written record's hash.
        def run!
          previous = previous_trees
          BackupSet.export(@result, root: @root, dest: @dest, around: method(:copy_entry)) do |rel, bytes|
            sized = bytes ? " (#{BackupSet.human(bytes)})" : ""
            @out.puts("  exporting #{rel}#{sized}")
          end
          @out.puts("exported #{@result.entries.size} path(s) to #{@dest}; digesting into the record " \
                    "(reads every carried byte)…")
          record = @manifest.call(digest_root: @dest, digest_scope: @result.scope, previous_trees: previous,
                                  digests: @digests)
          Manifest.write(record, manifest_path)
          record
        end

        private

        def copy_entry(_entry, _rel, copy) = copy.call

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
