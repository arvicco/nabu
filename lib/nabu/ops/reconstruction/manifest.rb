# frozen_string_literal: true

require "digest"
require "find"
require_relative "../../byte_progress"
require "fileutils"
require "json"
require "pathname"
require "yaml"
require_relative "verify"
require_relative "pins"
require_relative "scope"
require_relative "../site_data"
require_relative "../../store/source_stats"

module Nabu
  module Ops
    module Reconstruction
      # `nabu reconstruct manifest` / `reconstruct check`: the PORTABLE
      # REFERENCE MANIFEST — what a box held at one commit, written so a
      # second box can prove it arrived at the same library:
      #
      #   schema: 1
      #   reference: {commit: "<git HEAD sha>", as_of: "YYYY-MM-DD"}
      #   whole: true | false              # an export's record only: --whole or not
      #   scope: "<scope>"                 # a scoped export's record only: the scope
      #                                    # of the export that last wrote it
      #   census: {documents: N, passages: N, language_codes: N, live_sources: N}
      #   capability_homes: {absent: ["<layer>", ...]}   # the reference's own gaps
      #   db: {bytes: N}                   # an export's record only: the
      #                                    # catalog + fulltext family it held
      #   sources:
      #     <slug>:
      #       transport: carried | resynced
      #       kind: module                 # only on a module row
      #       tree: false                  # only on a module row whose tree
      #                                    # the reference itself lacks
      #       documents: N
      #       passages: N
      #       held: N                      # only on a crawl source's row
      #       pins: {"<state file>": "<sha256>"}  # only on a pinned download's row
      #       canary: {urn: "...", phrase: "\"w1 w2 w3 w4\""}
      #   crawls:                          # an export's record only
      #     <slug>: {held: N, settled: N, at: "<last slice>", box: "<host>"}
      #   grants:                          # an export's record only
      #     <slug>:
      #       grant: {source: "<slug>", how: "...", at: "...", terms: "..."}
      #       provenance: {grantor: "...", date: "...", thread: "..."}  # when held
      #   trees:
      #     - {path: "local", bytes: N, files: N, sha256: "<hex>"}
      #
      # The format is frozen at schema 1; kind, tree, held, pins, whole,
      # scope, db and grants are optional keys a schema-1 reader that predates them
      # simply ignores. The parsed YAML
      # hash IS the interface: consumers read it with Manifest.load (a plain
      # YAML.safe_load_file) and index the string keys above — there is no
      # wrapper object to keep in step. Census and per-source counts read
      # the precompiled source_stats (as Verify does); the census keeps the
      # published live-public rule, but sources[] covers the whole holding —
      # every wired source whatever its availability, plus every wired
      # module (Verify.reference_slugs; the manifest is private); a source
      # is "carried" when its whole canonical tree is in the backup set,
      # else "resynced"; a crawl source records its HELD count beside its
      # loaded ones (a crawl loads only after it ends, so loaded is not what
      # the tree holds — the receiver compares held); the canary is Verify's
      # own deterministic sample and phrase, so the receiving box's
      # `reconstruct verify` probes exactly what the manifest names.
      #
      # trees[] digests the backup set's entries (repo-relative) as found
      # under digest_root — the export's own copy, so the manifest describes
      # the bytes that travel, not a live tree that moved after its copy
      # (default: root, the live tree, for a stand-alone manifest): a file is
      # the sha256 of its contents; a directory is the sha256 over the
      # bytewise-sorted lines "relpath\tsha256(file)\n" for every file under
      # it, a symlink hashing its target string (never followed); bytes and
      # files sum what was hashed. Digesting the full set reads every carried
      # byte — an owner-fired cost, so it is skippable (trees: []).
      #
      # The manifest is PRIVATE: it names access-gated holdings. Nothing
      # here writes it into the repo tree; the CLI prints to stdout unless
      # given --out.
      class Manifest
        SCHEMA = 1

        # One line of the arrival check: :ok, :mismatch, :absent, or
        # :undigested (the record names the path but carries no digest of
        # it — no export digested it yet).
        CheckRow = Data.define(:path, :status, :expected, :actual)

        # A backup-set path as the record tags it (kind: a Scope path
        # class; slug: its source) — BackupSet::Entry answers the same.
        TreeEntry = Data.define(:path, :kind, :slug)

        # entries: the backup set's entries (BackupSet::Entry — path, kind,
        # slug); entry_paths: bare paths instead (no kind/source tags).
        # held_count: slug → held count of a crawl source's tree, nil for
        # anything else (default Verify.held_count over canonical_dir).
        # pins: slug → a pinned download's fetch-state digests, nil for
        # anything else (default Pins.for over canonical_dir).
        # digest_scope: digest only the trees this Scope takes (a scoped
        # export); every other tree keeps its row from previous_trees (the
        # earlier record at the export's destination) or is recorded
        # undigested — the record stays the one full truth. digests: rel
        # path → a digest already taken of the copy (reused, not re-read).
        # positions: slug → the crawl position (Ops::CrawlPositions::
        # Position) of a crawl tree as copied — given, the record carries a
        # crawls: section, the "which copy is newest" a receiving box reads
        # (`reconstruct positions --against`).
        # progress: a ByteProgress told each tree as it is digested and the
        # bytes as they are read (the caller opens and closes the pass).
        # whole: an export's record says whether it is a --whole export's
        # (true: a whole receive takes it in one command) or not (false);
        # nil (a stand-alone manifest) says nothing. db_bytes: the reference box's catalog + fulltext
        # family (a receiving box with no database sizes its rebuild by
        # it). grants: slug → {"grant" => its grants.yml row, "provenance"
        # => its grants-provenance.yml row} for the carried sources fetched
        # under a recorded grant (a receive records them there). scope: a
        # scoped export's scope text (how a receiving box finds the export
        # of the scope it asks for on its mounted drives).
        def initialize(registry:, catalog:, root:, canonical_dir:, commit:, as_of:, entry_paths: nil, entries: nil,
                       trees: true, absent_layers: [], digest_root: nil, held_count: nil, pins: nil,
                       digest_scope: nil, previous_trees: [], digests: {}, positions: nil, progress: nil,
                       whole: nil, db_bytes: nil, grants: nil, scope: nil)
          @whole = whole
          @scope = scope
          @db_bytes = db_bytes
          @grants = grants
          @positions = positions
          @progress = progress || ByteProgress::Null.new
          @registry = registry
          @catalog = catalog
          @entries = entries || Array(entry_paths).map { |path| TreeEntry.new(path: path, kind: nil, slug: nil) }
          @entry_paths = @entries.map { |entry| File.expand_path(entry.path) }
          @digest_scope = digest_scope
          @previous_trees = Array(previous_trees).to_h { |row| [row["path"], row] }
          @digests = digests
          @root = File.expand_path(root)
          @digest_root = File.expand_path(digest_root || root)
          @canonical_dir = File.expand_path(canonical_dir)
          @commit = commit
          @as_of = as_of
          @trees = trees
          @absent_layers = absent_layers
          @held_count = held_count || ->(slug) { Verify.held_count(@registry[slug], canonical_dir: @canonical_dir) }
          @pins = pins || ->(slug) { Pins.for(@registry[slug], canonical_dir: @canonical_dir) }
        end

        def build
          record = { "schema" => SCHEMA, "reference" => { "commit" => @commit, "as_of" => @as_of } }
          record["whole"] = @whole unless @whole.nil?
          record["scope"] = @scope if @scope
          record["census"] = census
          # The reference's own gaps, so the receiving verify can tell a
          # shared gap (parity) from one the reconstruction introduced.
          record["capability_homes"] = { "absent" => @absent_layers.sort }
          record["db"] = { "bytes" => @db_bytes } if @db_bytes
          record["sources"] = Verify.reference_slugs(@registry).to_h { |slug| [slug, source_row(slug)] }
          record["crawls"] = crawls if @positions
          record["grants"] = @grants.sort.to_h if @grants && !@grants.empty?
          record.merge("trees" => @trees ? trees : [])
        end

        # The frozen YAML text (flow-style leaves, as the format above).
        def self.render(manifest)
          lines = ["schema: #{manifest['schema']}",
                   "reference: #{flow(manifest['reference'])}"]
          lines << "whole: #{manifest['whole']}" if manifest.key?("whole")
          lines << "scope: #{JSON.generate(manifest['scope'])}" if manifest.key?("scope")
          lines << "census: #{flow(manifest['census'])}"
          absent = manifest.dig("capability_homes", "absent")
          lines << "capability_homes: {absent: [#{Array(absent).map { |layer| JSON.generate(layer) }.join(', ')}]}"
          lines << "db: #{flow(manifest['db'])}" if manifest.key?("db")
          sources = manifest["sources"] || {}
          lines << (sources.empty? ? "sources: {}" : "sources:")
          sources.each do |slug, row|
            lines << "  #{key(slug)}:"
            lines << "    transport: #{row['transport']}"
            lines << "    kind: #{row['kind']}" if row.key?("kind")
            lines << "    tree: #{row['tree']}" if row.key?("tree")
            lines << "    documents: #{scalar(row['documents'])}"
            lines << "    passages: #{scalar(row['passages'])}"
            lines << "    held: #{scalar(row['held'])}" if row.key?("held")
            lines << "    pins: #{quoted_flow(row['pins'])}" if row.key?("pins")
            lines << "    canary: #{row['canary'] ? flow(row['canary']) : 'null'}"
          end
          if manifest.key?("crawls")
            crawls = manifest["crawls"] || {}
            lines << (crawls.empty? ? "crawls: {}" : "crawls:")
            crawls.each { |slug, position| lines << "  #{key(slug)}: #{flow(position)}" }
          end
          lines.concat(grant_lines(manifest["grants"])) if manifest.key?("grants")
          trees = manifest["trees"] || []
          lines << (trees.empty? ? "trees: []" : "trees:")
          trees.each do |tree|
            lines << "  - #{flow(tree.slice('path', 'kind', 'source', 'bytes', 'files', 'sha256'))}"
          end
          "#{lines.join("\n")}\n"
        end

        # The grants: section — each carried source's grant row and, when
        # the box holds it, its provenance row (every value quoted: terms
        # are free text).
        def self.grant_lines(grants)
          grants ||= {}
          lines = [grants.empty? ? "grants: {}" : "grants:"]
          grants.each do |slug, rows|
            lines << "  #{key(slug)}:"
            %w[grant provenance].each do |part|
              lines << "    #{part}: #{flow(rows[part])}" if rows[part]
            end
          end
          lines
        end
        private_class_method :grant_lines

        def self.write(manifest, path)
          FileUtils.mkdir_p(File.dirname(path))
          File.write(path, render(manifest))
        end

        def self.load(path) = YAML.safe_load_file(path)

        # { "bytes", "files", "sha256" } for a path, or nil when absent.
        # on_bytes: called with each chunk's size as it is read. skip: file
        # paths relative to a directory, left out of its digest.
        def self.digest(path, on_bytes: nil, skip: [])
          stat = File.lstat(path)
          if stat.symlink?
            target = File.readlink(path)
            { "bytes" => target.bytesize, "files" => 1, "sha256" => Digest::SHA256.hexdigest(target) }
          elsif stat.directory?
            directory_digest(path, on_bytes, skip)
          else
            { "bytes" => stat.size, "files" => 1, "sha256" => file_sha(path, on_bytes) }
          end
        rescue Errno::ENOENT
          nil
        end

        CHUNK = 8 * 1024 * 1024

        # A file's sha256, read in chunks so a multi-gigabyte file reports
        # its progress (the digest equals Digest::SHA256.file's).
        def self.file_sha(path, on_bytes)
          return Digest::SHA256.file(path).hexdigest if on_bytes.nil?

          sha = Digest::SHA256.new
          File.open(path, "rb") do |file|
            while (chunk = file.read(CHUNK))
              sha.update(chunk)
              on_bytes.call(chunk.bytesize)
            end
          end
          sha.hexdigest
        end
        private_class_method :file_sha

        # Re-digest every trees[] path under root and compare — only the
        # trees +scope+ takes, when given (a partial receiver is checked on
        # what it took, never failed for what it did not).
        # progress: a ByteProgress — the pass is opened here over the
        # record's own byte counts and closed with its summary.
        def self.check(manifest, root:, scope: nil, progress: ByteProgress::Null.new)
          trees = Array(manifest["trees"])
          trees = trees.select { |tree| scope.tree?(**tag(tree)) } if scope
          progress.phase("check", total: trees.sum { |tree| tree["bytes"].to_i }, count: trees.size)
          rows = check_rows(trees, root, progress, legacy_vectors: legacy_vectors?(manifest))
          progress.finish
          rows
        end

        # Does the record carry the semantic vectors as a tree of their own
        # (an export written before they moved into local/)?
        def self.legacy_vectors?(manifest)
          Array(manifest["trees"]).any? { |tree| tree["path"] == Scope::LEGACY_VECTORS }
        end

        # Beside such a record's own vectors tree, local/ was recorded
        # without them; on a checkout that received them they live inside
        # local/ — compared as their own tree, left out of local/'s.
        VECTOR_FILES = %w[vectors.sqlite3 vectors.sqlite3-wal vectors.sqlite3-shm].freeze

        def self.check_rows(trees, root, progress, legacy_vectors: false)
          trees.map do |tree|
            progress.entry(tree["path"], bytes: tree["bytes"])
            if tree["sha256"].nil?
              next CheckRow.new(path: tree["path"], status: :undigested, expected: tree, actual: nil)
            end

            skip = legacy_vectors && tree["path"] == "local" ? VECTOR_FILES : []
            path = File.expand_path(located(tree["path"], root), root)
            actual = digest(path, on_bytes: progress.method(:add), skip: skip)
            status = if actual.nil? then :absent
                     elsif actual["sha256"] == tree["sha256"] && actual["bytes"] == tree["bytes"] then :ok
                     else :mismatch
                     end
            CheckRow.new(path: tree["path"], status: status, expected: tree, actual: actual)
          end
        end
        private_class_method :check_rows

        def self.tag(tree) = Scope.tree_tag(tree)

        # The semantic vectors' home on a checkout (inside local/).
        VECTORS_HOME = "local/vectors.sqlite3"

        # Where a recorded path lands on a receiving checkout: as recorded,
        # except an older record's separate vectors tree, which lands at
        # its local/ home.
        def self.landing(rel) = rel == Scope::LEGACY_VECTORS ? VECTORS_HOME : rel

        # Where a recorded path is found under +root+: as recorded (a drive
        # written before the move holds the vectors there), else where it
        # lands (a checkout that received them).
        def self.located(rel, root)
          return rel if rel != Scope::LEGACY_VECTORS || File.exist?(File.join(root, rel))

          landing(rel)
        end

        # total: the record's whole tree count (a scoped check says how
        # many it left uncompared).
        def self.render_check(rows, reference: nil, scope: nil, total: nil)
          ref = reference ? " (reference #{reference['commit']}, #{reference['as_of']})" : ""
          head = "reconstruct check — #{rows.size} carried tree(s) against the manifest#{ref}"
          head += "; scope #{scope}: #{rows.size} of #{total || rows.size} tree(s)" if scope
          lines = [head]
          rows.each do |row|
            line = format("  %-10<status>s %<path>s", status: row.status == :ok ? "ok" : row.status.to_s.upcase,
                                                      path: row.path)
            line += "  — #{mismatch_words(row)}" if row.status == :mismatch
            line += "  — the record carries no digest of it (re-export it to digest it)" if row.status == :undigested
            lines << line
          end
          bad = rows.count { |row| row.status != :ok }
          summary = "summary: #{rows.size - bad} ok, #{bad} mismatched or absent"
          summary += "; #{total - rows.size} outside the scope not compared" if scope && total
          lines << summary
          "#{lines.join("\n")}\n"
        end

        # What differs, in plain words: files and bytes against the record.
        def self.mismatch_words(row)
          expected = row.expected
          actual = row.actual
          files = actual["files"].to_i - expected["files"].to_i
          bytes = actual["bytes"].to_i - expected["bytes"].to_i
          diff = [count_delta(files, "file"), count_delta(bytes, "B")].compact
          diff = ["same size, different content"] if diff.empty?
          "expected #{expected['files']} files / #{expected['bytes']} B / #{expected['sha256'].to_s[0, 12]}, " \
            "found #{actual['files']} files / #{actual['bytes']} B / #{actual['sha256'].to_s[0, 12]}: " \
            "#{diff.join(', ')}"
        end
        private_class_method :mismatch_words

        def self.count_delta(delta, unit)
          return nil if delta.zero?

          noun = unit == "file" && delta.abs != 1 ? "files" : unit
          "#{delta.abs} #{noun} #{delta.negative? ? 'fewer' : 'more'}"
        end
        private_class_method :count_delta

        def self.directory_digest(dir, on_bytes = nil, skip = [])
          lines = []
          bytes = 0
          prefix = "#{dir.chomp('/')}/"
          Find.find(dir) do |path|
            stat = File.lstat(path)
            next if stat.directory?

            relpath = path.delete_prefix(prefix)
            next if skip.include?(relpath)

            if stat.symlink?
              target = File.readlink(path)
              bytes += target.bytesize
              sha = Digest::SHA256.hexdigest(target)
            else
              bytes += stat.size
              sha = file_sha(path, on_bytes)
            end
            lines << "#{relpath}\t#{sha}\n".b
          end
          { "bytes" => bytes, "files" => lines.size, "sha256" => Digest::SHA256.hexdigest(lines.sort.join) }
        end
        private_class_method :directory_digest

        def self.flow(hash)
          "{#{hash.map { |name, value| "#{name}: #{scalar(value)}" }.join(', ')}}"
        end
        private_class_method :flow

        # A flow map whose keys are quoted too (file names such as
        # ".zip-fetch.json" are not bare-safe YAML keys).
        def self.quoted_flow(hash)
          "{#{hash.map { |name, value| "#{JSON.generate(name.to_s)}: #{scalar(value)}" }.join(', ')}}"
        end
        private_class_method :quoted_flow

        def self.scalar(value)
          case value
          when nil then "null"
          when Integer then value.to_s
          else JSON.generate(value.to_s)
          end
        end
        private_class_method :scalar

        # A slug renders bare unless YAML would read it as something else
        # ("yes", "on", "1e3" …): then it is double-quoted.
        def self.key(slug)
          bare = slug.match?(/\A[a-z0-9][a-z0-9._-]*\z/) && YAML.safe_load("#{slug}: 0").keys == [slug]
          bare ? slug : JSON.generate(slug)
        end
        private_class_method :key

        private

        def live_slugs = @live_slugs ||= SiteData.live_public_slugs(@registry)

        def source_ids = @source_ids ||= @catalog[:sources].select_hash(:slug, :id)

        def stats? = @stats ||= Store::SourceStats.available?(@catalog)

        def census
          rollup = stats? ? Store::SourceStats.rollup(@catalog) : nil
          { "documents" => rollup&.fetch(:live_documents), "passages" => rollup&.fetch(:live_passages),
            "language_codes" => stats? ? Store::SourceStats.language_codes(@catalog) : nil,
            "live_sources" => live_slugs.size }
        end

        def module_tree_held?(slug)
          tree = File.join(@canonical_dir, slug)
          Dir.exist?(tree) && !Dir.empty?(tree)
        end

        def source_row(slug)
          id = source_ids[slug]
          counts = if id.nil? then { live_documents: 0, live_passages: 0 }
                   elsif stats? then Store::SourceStats.fetch(@catalog, id)
                   else { live_documents: nil, live_passages: nil }
                   end
          row = { "transport" => carried?(slug) ? "carried" : "resynced" }
          if @registry[slug]&.feature_module?
            row["kind"] = "module"
            # A module is held as its tree: say so when the reference
            # itself has none (a receiver then reads its absence as
            # faithful, never a miss).
            row["tree"] = false unless module_tree_held?(slug)
          end
          row["documents"] = counts[:live_documents]
          row["passages"] = counts[:live_passages]
          held = @held_count.call(slug)
          row["held"] = held unless held.nil?
          pins = @pins.call(slug)
          row["pins"] = pins.sort.to_h if pins && !pins.empty?
          row.merge("canary" => canary(id))
        end

        def carried?(slug) = @entry_paths.include?(File.join(@canonical_dir, slug))

        # { slug => {held, settled, at, box} } for every crawl tree of the
        # set whose position can be read (the copy's, under digest_root).
        def crawls
          slugs = @entries.select { |entry| entry.kind == "crawls" }.filter_map(&:slug).uniq.sort
          slugs.filter_map do |slug|
            position = @positions.call(slug)
            [slug, position.to_h.except("slug")] if position
          end.to_h
        end

        def canary(source_id)
          sample = source_id && Verify.sample_passage(@catalog, source_id)
          return nil if sample.nil?

          { "urn" => sample[:urn], "phrase" => Verify.phrase(sample[:text_search]) }
        end

        def trees
          undigested = { "bytes" => nil, "files" => nil, "sha256" => nil }
          @entries.filter_map do |entry|
            rel = Pathname(File.expand_path(entry.path)).relative_path_from(Pathname(@root)).to_s
            row = { "path" => rel }.merge({ "kind" => entry.kind, "source" => entry.slug }.compact)
            unless @digest_scope.nil? || @digest_scope.tree?(kind: entry.kind, source: entry.slug)
              prior = @previous_trees[rel]
              next row.merge(prior&.dig("sha256") ? prior.slice(*undigested.keys) : undigested)
            end

            @progress.entry(rel, bytes: entry.respond_to?(:bytes) ? entry.bytes : nil)
            digest = @digests[rel] || self.class.digest(File.join(@digest_root, rel), on_bytes: @progress.method(:add))
            @progress.entry_done
            next if digest.nil?

            row.merge(digest)
          end
        end
      end
    end
  end
end
