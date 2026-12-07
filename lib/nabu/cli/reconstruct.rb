# frozen_string_literal: true

require "date"
require "yaml"
require_relative "../ops/reconstruction/plan"
require_relative "../ops/reconstruction/verify"
require_relative "../ops/reconstruction/backup_set"
require_relative "../ops/reconstruction/manifest"
require_relative "../ops/reconstruction/scope"
require_relative "../ops/reconstruction/transfer"
require_relative "../ops/reconstruction/positions"
require_relative "../ops/crawl_positions"
require_relative "../ops/long_runs"

# Nabu::CLI — the `nabu reconstruct` subcommand family (ReconstructCLI).
# Carved out of lib/nabu/cli.rb, the registry that loads it.
module Nabu
  # `nabu reconstruct`: the bare-clone story as two read-only desk cards —
  # the ordered bootstrap plan with this box's measured ETAs, and the probe
  # battery a (re)constructed box answers against the published census.
  # Both touch only precompiled data (ledger rows, source_stats, one bounded
  # probe per source); an absent store is an honest "unmeasured", never a scan.
  class ReconstructCLI < Thor
    namespace "reconstruct"

    CAPABILITIES_PATH = File.join(Config::PROJECT_ROOT, "config", "capabilities.yml")
    CENSUS_PATH = File.join(Config::PROJECT_ROOT, "site", "_data", "census.yml")

    desc "plan", "The ordered bootstrap plan from a bare clone, with this box's measured estimates"
    long_desc <<~HELP, wrap: false
      Prints, in order: the tool bootstraps (rake tools:*), the sister/module
      sources (fetched first), every wired source by reconstruction class
      (summed last-sync compute + the unmeasured count; the rail sources'
      cone math at their observed cadence), the owner-fired rebuild (summed
      stage timings) and the enrichment layers (config/capabilities.yml),
      then a headline — and the backup-critical set no step reconstructs:
      local/ (rulings, grants, shelves, the ledger) and atticked bytes.
      Read-only; estimates are approximate and labeled.
    HELP
    def plan
      config = Nabu::Config.load
      ledger = open_readonly(config.history_path)
      classes = Nabu::Ops::Reconstruction::SourceClass.from_config(config)
      report = Nabu::Ops::Reconstruction::Plan.new(
        registry: Nabu::SourceRegistry.load(config.sources_path), verdicts: classes.verdicts, ledger: ledger,
        capabilities: YAML.safe_load_file(CAPABILITIES_PATH), canonical_dir: config.canonical_dir,
        local_dir: config.local_dir, mined_layers: Nabu::Store::MinedLinks.layers_at(config.mined_links_path)
      ).build
      say Nabu::Ops::Reconstruction::Plan.render(report)
    ensure
      ledger&.disconnect
    end

    desc "backupset", "The combined path: the computed set to back up, with the re-sync remainder summed"
    long_desc <<~HELP, wrap: false
      Between a full backup and the bare-clone rebuild sits the practical
      strategy: back up only what is expensive or impossible to re-acquire —
      local/ (the instance), the vectors enrichment, every paced-crawl tree
      and every manual-drop tree (whatever the source's class), every tree
      whose last re-sync measured at/past the threshold, and the attic
      subtrees of everything else — and re-sync the rest from upstream.
      Prints the set with reasons and sizes, the remainder's summed
      measured compute, and the restore order. Read-only — except
      --export DEST, which materializes the set under DEST at its
      repo-relative paths (rsync -a --delete per entry: re-runnable,
      resumes, prunes what the live tree dropped; crawl pid files and stop
      flags stay behind) and writes DEST/reconstruction-manifest.yml,
      digesting every byte of the COPY. The restore on the receiving box is
      one rsync back, proven by `reconstruct check` there.

      --scope SCOPE takes part of the set: source slugs, desks, or the
      path classes instance, vectors, crawls, manual, huge, attics,
      comma-separated (e.g. --scope e-rara,instance). The card lists that
      part; --export copies only it, and the record beside it stays the ONE
      full reference record: the part is digested from the copy, every
      other path keeps the digest an earlier export to the same DEST made
      (or is recorded undigested). A slug whose tree is not in the set is
      named as re-synced on the receiver.

      A crawl running on this box is PAUSED for the length of its own
      source's copy (its own stop, then its own start again — under the
      approval its run had), and that copy is checked exactly against the
      paused tree before the crawl resumes; a tree that moved is not
      recorded, and a failed copy still resumes the crawl. The copy's
      local/ carries no live process: run cards marked running arrive
      stopped (each naming the command that resumes it there), open
      approval runs arrive closed, and pid files, stop flags and this
      box's seen-position marks stay behind. A scoped copy that leaves the
      instance behind still carries each copied crawl's approvals and run
      cards, and the record names each crawl's position as copied
      (`reconstruct positions --against` reads it).
    HELP
    option :threshold, type: :numeric, default: 30,
                       desc: "minutes of last-sync time that put a tree in the set"
    option :sizes, type: :boolean, default: true, desc: "size each entry with du (skip for an instant card)"
    option :export, type: :string, desc: "materialize the set here, with the reference manifest beside it"
    option :scope, type: :string, desc: "take part of the set: slugs, desks, instance/vectors/crawls/manual/huge/attics"
    def backupset
      config = Nabu::Config.load
      ledger = open_readonly(config.history_path)
      registry = Nabu::SourceRegistry.load(config.sources_path)
      classes = Nabu::Ops::Reconstruction::SourceClass.from_config(config)
      result = Nabu::Ops::Reconstruction::BackupSet.new(
        registry: registry, verdicts: classes.verdicts, ledger: ledger,
        canonical_dir: config.canonical_dir, local_dir: config.local_dir, vectors_path: config.vectors_path,
        threshold: (options[:threshold] * 60).to_i, sizes: options[:sizes]
      ).build
      result = result.within(parse_scope(options[:scope], registry)) if options[:scope]
      say Nabu::Ops::Reconstruction::BackupSet.render(result)
      export(config, registry, result, options[:export]) if options[:export]
    ensure
      ledger&.disconnect
    end

    desc "verify", "Probe the live library against the published census: counts, presence, FTS canaries, homes"
    long_desc <<~HELP, wrap: false
      Four read-only probes: the census diff (live documents, passages,
      language codes and live sources vs site/_data/census.yml — drift is
      expected when the library moved since the stamp), per-source presence,
      one FTS canary per live source (a deterministic sample passage probed
      in the index by its own rowid — loaded-but-unsearchable is the
      failure it catches), and every MCP tool's data homes on disk.
      Exits 0; --strict exits 1 on any drift, empty source, canary miss
      or missing home.

      --against MANIFEST verifies against a reference box's manifest
      (schema 1) instead of the census: per-source counts (carried trees
      and pinned downloads must match exactly; resynced trees may drift; a
      crawl source compares its held count, a module its canonical tree),
      the manifest's own canaries resolved by urn, and the reference
      census. A resynced source still FAILS when it is loaded but not
      searchable (its canary, re-probed with this box's own text, is not
      found), when a pinned download differs at all (a recorded sha256
      changed or missing), or when it comes back more than 2% short of the
      reference's documents, passages or held count (1.9% short passes,
      with a note). Each failure prints as one FAIL line naming the source
      and its numbers. With --strict, only failure-class findings exit 1 —
      never resynced drift.

      --scope SCOPE (with --against) compares only the part of the
      reference a partial receiver took: the named slugs and desks, and
      every source carried as a named path class (crawls, manual, huge,
      attics). The library-wide census, the capability homes and the
      new-source list are then not compared.
    HELP
    option :strict, type: :boolean, default: false, desc: "exit 1 on any drift, miss or gap"
    option :against, type: :string, banner: "MANIFEST", desc: "verify against a reference box's manifest"
    option :scope, type: :string, desc: "with --against: compare only this part (slugs, desks, path classes)"
    def verify
      raise Thor::Error, "reconstruct verify --scope compares part of a reference — give --against MANIFEST" if
        options[:scope] && !options[:against]

      manifest = load_against_manifest(options[:against])
      config = Nabu::Config.load
      unless File.exist?(config.catalog_path)
        say "reconstruct verify: no catalog at #{config.catalog_path} — a bare clone; sync, then rebuild, then verify"
        return
      end

      catalog = Nabu::Store.connect(config.catalog_path, readonly: true)
      fulltext = File.exist?(config.fulltext_path) ? Nabu::Store.connect(config.fulltext_path, readonly: true) : nil
      registry = Nabu::SourceRegistry.load(config.sources_path)
      result = Nabu::Ops::Reconstruction::Verify.new(
        registry: registry, catalog: catalog, fulltext: fulltext,
        census_path: CENSUS_PATH, capabilities: YAML.safe_load_file(CAPABILITIES_PATH),
        homes: Nabu::Ops::Reconstruction::Verify::Homes.from_config(config), against: manifest,
        scope: options[:scope] && parse_scope(options[:scope], registry)
      ).run
      say Nabu::Ops::Reconstruction::Verify.render(result)
      strict = options[:strict]
      raise Thor::Error, "reconstruct verify --strict: drift, misses or gaps (above)" if result.failed?(strict: strict)
    ensure
      catalog&.disconnect
      fulltext&.disconnect
    end

    desc "manifest", "The portable reference manifest: census, per-source canaries, carried-tree digests"
    long_desc <<~HELP, wrap: false
      Prints (or writes with --out) the schema-1 reference manifest a second
      box proves its arrival against: the git commit and date, the census,
      every wired source's (non-public ones and modules included) transport
      (carried in the backup set, or resynced), counts, held count for a
      crawl source, and its verify canary, and a content digest of every
      backup-set path. The manifest is PRIVATE (it names access-gated
      holdings) — write it outside the repo tree. Digesting reads every
      carried byte; --no-trees skips it for an instant manifest.
    HELP
    option :out, type: :string, desc: "write the manifest here instead of stdout"
    option :trees, type: :boolean, default: true, desc: "digest the backup-set trees (reads every carried byte)"
    def manifest
      config = Nabu::Config.load
      unless File.exist?(config.catalog_path)
        raise Thor::Error, "reconstruct manifest: no catalog at #{config.catalog_path} — nothing to describe"
      end

      catalog = Nabu::Store.connect(config.catalog_path, readonly: true)
      ledger = open_readonly(config.history_path)
      registry = Nabu::SourceRegistry.load(config.sources_path)
      set = Nabu::Ops::Reconstruction::BackupSet.new(
        registry: registry, verdicts: Nabu::Ops::Reconstruction::SourceClass.from_config(config).verdicts,
        ledger: ledger, canonical_dir: config.canonical_dir, local_dir: config.local_dir,
        vectors_path: config.vectors_path, sizes: false
      ).build
      manifest = build_manifest(config, registry, catalog, set, trees: options[:trees])
      if options[:out]
        Nabu::Ops::Reconstruction::Manifest.write(manifest, options[:out])
        say "reconstruct manifest: wrote #{options[:out]} (private — keep it out of the repo tree)"
      else
        say Nabu::Ops::Reconstruction::Manifest.render(manifest)
      end
    ensure
      catalog&.disconnect
      ledger&.disconnect
    end

    desc "check MANIFEST", "Re-digest a manifest's carried trees here: did the transported bytes arrive intact?"
    long_desc <<~HELP, wrap: false
      Loads a reference manifest (reconstruct manifest --out) and re-digests
      each trees[] path under --root (default: the project root), comparing
      bytes and sha256. One line per tree — ok / MISMATCH / ABSENT /
      UNDIGESTED — and a nonzero exit on any of the last three. Read-only.

      --scope SCOPE re-digests only the trees that part of the record
      names (slugs, desks, or the path classes instance, vectors, crawls,
      manual, huge, attics): a correct partial copy reads correct, and the
      trees outside the scope are counted as not compared, never absent.
    HELP
    option :root, type: :string, desc: "the tree the manifest's paths resolve against (default: the project root)"
    option :scope, type: :string, desc: "check only this part of the record (slugs, desks, path classes)"
    def check(path)
      manifest = Nabu::Ops::Reconstruction::Manifest.load(path)
      scope = options[:scope] && parse_scope(options[:scope], Nabu::SourceRegistry.load(Nabu::Config.load.sources_path))
      rows = Nabu::Ops::Reconstruction::Manifest.check(manifest, root: options[:root] || Config::PROJECT_ROOT,
                                                                 scope: scope)
      say Nabu::Ops::Reconstruction::Manifest.render_check(rows, reference: manifest["reference"], scope: scope,
                                                                 total: Array(manifest["trees"]).size)
      bad = rows.count { |row| row.status != :ok }
      raise Thor::Error, "reconstruct check: #{bad} tree(s) mismatched, absent or undigested (above)" if bad.positive?
    end

    desc "positions", "Which copy of each crawl is newest: the tree here, the newest seen here, a copy's record"
    long_desc <<~HELP, wrap: false
      Per paced-crawl source: the crawl position of the tree on THIS box
      (held payloads and settled ids — held plus every ledgered refusal —
      read offline from its ledgers), the newest position this box has
      seen (a crawl start refuses anything older), and, with --against
      MANIFEST, the position a copy's record carries — so either box can
      tell whether to restore the other's copy before continuing a crawl.
      Read-only, except --forget SLUG: drop this box's mark for SLUG, the
      deliberate step back to an older copy.

      Two boxes never crawl the same source at the same moment: stop it on
      one box before starting it on the other (the tooling cannot see the
      other box).
    HELP
    option :against, type: :string, banner: "MANIFEST", desc: "compare with a copy's reference record"
    option :forget, type: :string, banner: "SLUG", desc: "drop this box's newest-seen mark for SLUG"
    def positions
      config = Nabu::Config.load
      registry = Nabu::SourceRegistry.load(config.sources_path)
      marks = Nabu::Ops::CrawlPositions.new(dir: File.join(config.local_dir, Nabu::Ops::Trickle::DIRNAME))
      if options[:forget]
        raise Thor::Error, "unknown source: #{options[:forget]}" unless registry[options[:forget]]

        marks.forget!(options[:forget])
        say "reconstruct positions: dropped this box's mark for #{options[:forget]}"
        return
      end

      record = options[:against] && load_against_manifest(options[:against])
      slugs = Nabu::Ops::Reconstruction::SourceClass.from_config(config).verdicts.select(&:crawl).map(&:slug)
      here = ->(slug) { crawl_position(registry, slug, File.join(config.canonical_dir, slug)) }
      rows = Nabu::Ops::Reconstruction::Positions.rows(slugs: slugs, here: here, seen: marks.method(:seen),
                                                       record: record)
      say Nabu::Ops::Reconstruction::Positions.render(rows, record: record)
    end

    no_commands do
      # A crawl tree's position (offline, its lanes' ledgers), nil when
      # the source has no lanes or no tree at +dir+.
      def crawl_position(registry, slug, dir)
        entry = registry[slug]
        return nil unless entry && Dir.exist?(dir) && entry.adapter_class.method_defined?(:paced_crawls)

        Nabu::Ops::CrawlPositions.read(slug, entry.build_adapter.paced_crawls(dir))
      rescue Nabu::Error
        nil
      end

      def open_readonly(path)
        File.exist?(path) ? Nabu::Store.connect(path, readonly: true) : nil
      end

      # digest_root: where the trees are digested (the export's copy);
      # nil digests the live tree in place. The record always describes
      # the WHOLE set (all_entries); a scoped export passes digest_scope,
      # the earlier record's trees and the digests the copy already took.
      def build_manifest(config, registry, catalog, set, trees:, digest_root: nil, digest_scope: nil,
                         previous_trees: [], digests: {}, positions: nil)
        absent = Nabu::Ops::Reconstruction::Verify.absent_layers(
          capabilities: YAML.safe_load_file(CAPABILITIES_PATH),
          homes: Nabu::Ops::Reconstruction::Verify::Homes.from_config(config)
        )
        Nabu::Ops::Reconstruction::Manifest.new(
          registry: registry, catalog: catalog, entries: set.all_entries,
          root: Config::PROJECT_ROOT, canonical_dir: config.canonical_dir, trees: trees, digest_root: digest_root,
          as_of: Date.today.iso8601, absent_layers: absent, digest_scope: digest_scope,
          previous_trees: previous_trees, digests: digests, positions: positions,
          commit: Nabu::Shell.run("git", "-C", Config::PROJECT_ROOT, "rev-parse", "HEAD").strip
        ).build
      end

      # The owner-fired transport step (Reconstruction::Transfer):
      # materialize the set (or its scoped part), then digest THE COPY into
      # the one full record riding beside it. Digesting the copy, not the
      # live tree, keeps a writer that moved the live tree after its rsync
      # from reading as a transport fault on the receiver.
      def export(config, registry, result, dest)
        unless File.exist?(config.catalog_path)
          raise Thor::Error, "reconstruct backupset --export: no catalog at #{config.catalog_path}"
        end

        catalog = Nabu::Store.connect(config.catalog_path, readonly: true)
        # The record's crawls: section — each crawl tree's position AS
        # COPIED (its lanes read over DEST), the "which copy is newest" the
        # other box reads with `reconstruct positions --against`.
        positions = ->(slug) { crawl_position(registry, slug, File.join(dest, "canonical", slug)) }
        builder = lambda do |digest_root:, digest_scope:, previous_trees:, digests:|
          build_manifest(config, registry, catalog, result, trees: true, digest_root: digest_root,
                                                            digest_scope: digest_scope, previous_trees: previous_trees,
                                                            digests: digests, positions: positions)
        end
        crawl_state = ->(slug) { Nabu::Ops::Reconstruction::Carry.state_files(local_dir: config.local_dir, slug: slug) }
        transfer = Nabu::Ops::Reconstruction::Transfer.new(result: result, root: Config::PROJECT_ROOT, dest: dest,
                                                           manifest: builder, out: $stdout, crawl_state: crawl_state,
                                                           pause: crawl_pause(config, registry))
        transfer.run!
        check = "nabu reconstruct check #{Nabu::Ops::Reconstruction::Transfer::MANIFEST_FILE}"
        check += " --scope #{result.scope}" if result.scope
        say "reconstruct backupset: wrote #{transfer.manifest_path} — on the receiving box: restore with one " \
            "rsync back, then `#{check}`"
      ensure
        catalog&.disconnect
      end

      # A live crawl is paused for the length of its own tree's copy,
      # through the long-run control surface's own crawl stop and start
      # (its flag and clean end; restarted under the approval its live card
      # names, if any). Live = its runner's pid file names a live process.
      def crawl_pause(config, registry)
        cards = Nabu::Ops::LongRuns.cards(config.local_dir)
        control = Nabu::Ops::LongRuns::Control.new(config: config, registry: registry, cards: cards)
        live = lambda do |slug|
          paths = Nabu::Ops::Trickle::Paths.for(local_dir: config.local_dir, slug: slug)
          next nil unless Nabu::Ops::Trickle::Control.new(paths: paths, canonical_dir: config.canonical_dir).running_pid

          { approval: cards.live.find { |card| card.kind == "crawl" && card.scope == slug }&.approval }
        end
        start = lambda do |slug, approval_id|
          control.start_crawl(registry[slug], approval: approval_id && control.approvals.find(approval_id))
        end
        Nabu::Ops::Reconstruction::CrawlPause.new(
          live: live, stop: ->(slug) { control.stop_crawl(slug) }, start: start, out: $stdout
        )
      end

      def parse_scope(text, registry)
        Nabu::Ops::Reconstruction::Scope.parse(text, registry: registry)
      rescue Nabu::ValidationError => e
        raise Thor::Error, "reconstruct: #{e.message}"
      end

      def load_against_manifest(path)
        return nil if path.nil?

        Nabu::Ops::Reconstruction::Verify.load_manifest(path)
      rescue Nabu::Ops::Reconstruction::Verify::ManifestError => e
        raise Thor::Error, "reconstruct verify --against: #{e.message}"
      end
    end
  end
end
