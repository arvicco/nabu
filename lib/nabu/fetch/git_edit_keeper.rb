# frozen_string_literal: true

require "fileutils"
require "json"
require "tmpdir"
require_relative "../shell"

module Nabu
  class GitFetch
    # A document that vanishes INSIDE an edited file (architecture §8, the
    # attic). The attic keeps files upstream DELETES; an edit that drops a
    # document from a file that stays (a re-edition that loses its wrapper,
    # a file that loses one of its texts) is no deletion to git, so the old
    # version was nowhere and the next rebuild lost the text. With a keeper
    # the fetch compares, for each file the merge modifies in place, the
    # document ids its old and its new version yield (the ADAPTER supplies
    # that identity check), and keeps the OLD version in the attic, at the
    # same relative path, when the edit drops an id and mints none: the
    # attic rediscovery then replays the dropped document as a retained one
    # (live wins for every id the new version still yields). An edit that
    # mints a new id beside the one it drops is a re-identification — the
    # text lives on under the new id — and keeps nothing. First copy wins,
    # and the manifest records the sha the document vanished at, as for a
    # deleted file.
    #
    # +watch+ (rel path → boolean) names the files worth reading — every
    # other modified file costs nothing; +ids+ (rel path, absolute path of a
    # file holding one version → Array of document ids) is the adapter's
    # check, run on each version written to a private temp file.
    EditKeeper = Data.define(:watch, :ids) do
      # Blobs read per `git cat-file --batch` call.
      def self.batch = 500

      # [rel, old bytes] for every watched file modified in place between
      # +from+ and +to+ whose edit drops a document and mints none.
      # +pathspec+ scopes the diff (a sparse cone).
      def vanished(dir:, from:, to:, pathspec: [])
        rels = modified(dir, from, to, pathspec)
        return [] if rels.empty?

        Dir.mktmpdir("nabu-edit-keeper") do |tmp|
          rels.each_slice(self.class.batch).flat_map do |slice|
            old = GitFetch::EditKeeper.blobs(dir, from, slice)
            new = GitFetch::EditKeeper.blobs(dir, to, slice)
            slice.filter_map { |rel| [rel, old[rel]] if old[rel] && dropped?(rel, old[rel], new[rel], tmp) }
          end
        end
      end

      # rel path → bytes of each of +rels+ at +rev+ (one `git cat-file
      # --batch` run; a path missing at +rev+ is absent from the map).
      def self.blobs(dir, rev, rels)
        input = rels.map { |rel| "#{rev}:#{rel}\n" }.join
        output = Shell.run_with_input("git", "-C", dir, "cat-file", "--batch", input: input)
        parse_batch(output, rels)
      end

      # The --batch answer: per object "<sha> <type> <size>\n<bytes>\n", or
      # "<name> missing\n".
      def self.parse_batch(output, rels)
        offset = 0
        rels.each_with_object({}) do |rel, map|
          newline = output.index("\n", offset)
          header = output.byteslice(offset, newline - offset)
          offset = newline + 1
          next if header.end_with?(" missing")

          size = Integer(header.split.last, 10)
          map[rel] = output.byteslice(offset, size)
          offset += size + 1
        end
      end

      private

      # Files modified in place (renames are found and left out: content
      # that moved is no vanishing). A path carrying a newline cannot be
      # named to --batch, and is left out too.
      def modified(dir, from, to, pathspec)
        Shell.run("git", "-C", dir, "diff", "--name-only", "--diff-filter=M", "--find-renames", "-z",
                  from, to, *pathspec).split("\0").select { |rel| !rel.include?("\n") && watch.call(rel) }
      end

      def dropped?(rel, old_bytes, new_bytes, tmp)
        before = ids_of(rel, old_bytes, File.join(tmp, "old"))
        after = new_bytes ? ids_of(rel, new_bytes, File.join(tmp, "new")) : []
        (before - after).any? && (after - before).empty?
      end

      def ids_of(rel, bytes, root)
        path = File.join(root, rel)
        FileUtils.mkdir_p(File.dirname(path))
        File.binwrite(path, bytes)
        Array(ids.call(rel, path))
      ensure
        FileUtils.rm_f(path) if path
      end
    end

    # Keep each [rel, bytes] pair in +attic_dir+ (first copy wins) and
    # record +vanished_at+ in its manifest. Returns the rels newly kept.
    def self.keep_in_attic(attic_dir, pairs, vanished_at)
      kept = pairs.filter_map do |rel, bytes|
        destination = File.join(attic_dir, rel)
        next if File.exist?(destination)

        FileUtils.mkdir_p(File.dirname(destination))
        File.binwrite(destination, bytes)
        rel
      end
      record_in_manifest(attic_dir, kept, vanished_at) unless kept.empty?
      kept
    end

    # First record wins, as for deleted files.
    def self.record_in_manifest(attic_dir, rels, vanished_at)
      path = File.join(attic_dir, ATTIC_MANIFEST)
      manifest = File.exist?(path) ? JSON.parse(File.read(path)) : {}
      rels.each { |rel| manifest[rel] ||= vanished_at }
      File.write(path, JSON.pretty_generate(manifest))
    end

    # The one-time backfill for a range already merged (a document dropped
    # inside an edited file before the keeper existed): the keeper's rule
    # over +from+..+to+ of the clone at +dir+, the old versions kept with
    # +to+'s sha. Returns the rels newly kept; a second run keeps nothing.
    def self.keep_vanished_edits!(dir:, attic_dir:, from:, keeper:, to: "HEAD")
      pairs = keeper.vanished(dir: dir, from: from, to: to)
      vanished_at = Shell.run("git", "-C", dir, "rev-parse", to).strip
      keep_in_attic(attic_dir, pairs, vanished_at)
    end

    # The clone's last commit before +date+ (any git date) — where a
    # backfill's range starts. Raises Nabu::FetchError when the clone holds
    # no commit that old (a shallow clone's history begins at its clone).
    def self.commit_before(dir:, date:)
      sha = Shell.run("git", "-C", dir, "rev-list", "-1", "--before=#{date}", "HEAD").strip
      return sha unless sha.empty?

      raise Nabu::FetchError, "#{dir}: no commit before #{date} in the clone's history"
    end
  end
end
