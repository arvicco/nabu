# frozen_string_literal: true

require "date"
require "yaml"
require_relative "../ops/reconstruction/plan"
require_relative "../ops/reconstruction/verify"
require_relative "../ops/reconstruction/backup_set"
require_relative "../ops/reconstruction/destination"
require_relative "../ops/reconstruction/discovery"
require_relative "../ops/reconstruction/manifest"
require_relative "../ops/reconstruction/scope"
require_relative "../ops/reconstruction/transfer"
require_relative "../ops/reconstruction/positions"
require_relative "../ops/reconstruction/receive"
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

    # The checkout the backup set's repo-relative paths resolve against
    # (an export's source, a receive's default target). A seam for the
    # CLI tests, which run whole transfers between temporary libraries.
    def self.library_root = Config::PROJECT_ROOT

    # Bytes free on the volume holding +path+ (the whole receive's room
    # check) — a seam for the CLI tests.
    def self.free_bytes(path) = Nabu::Ops::Reconstruction::Destination.available(path)

    # The directories whose entries are the mounted volumes an export is
    # looked for on (/Volumes; NABU_TRANSFER_VOLUMES stands in for it — a
    # drill aid, read at each call).
    def self.volume_dirs = Nabu::Ops::Reconstruction::Discovery.volume_dirs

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
      local/ (the instance, the semantic vectors inside it), every paced-crawl tree
      and every manual-drop tree (whatever the source's class), every tree
      whose last re-sync measured at/past the threshold, and the attic
      subtrees of everything else — and re-sync the rest from upstream.
      Prints the set with reasons and sizes, the remainder's summed
      measured compute, and the restore order. The checkout's working
      notes (.docs/), when present, ride the set as their own path class.
      Read-only — except
      --export DIR (a folder on the transport drive, e.g.
      /Volumes/Drive/nabu), which materializes the set under DIR at its
      repo-relative paths (rsync -a --delete per entry: re-runnable,
      resumes, prunes what the live tree dropped; crawl pid files and stop
      flags stay behind) and writes DIR/reconstruction-manifest.yml,
      digesting every byte of the COPY. Its closing lines name the folder
      and the receiving command, which needs no path: on the receiving box,
      with the drive plugged in, `reconstruct receive` and `reconstruct
      check` with no argument find the export on the mounted drive. The
      combined set comes in there by `reconstruct receive` (its attic-only
      entries by `reconstruct receive --attics`, after their sources'
      first syncs); a scoped copy of sources by `reconstruct receive
      --scope SCOPE`; a scoped copy taking the instance by one rsync back,
      proven by `reconstruct check`.

      --whole is the WHOLE-LIBRARY export: every registered tree in
      canonical/ (modules included) whatever its last sync measured, each
      attic inside its tree, beside the instance (the vectors inside it) and the
      working notes. Nothing is re-fetched on the receiving box: in a fresh
      clone there, `reconstruct receive` (no argument) takes it in one
      command.

      --export checks its folder before anything else: it must be a directory
      or creatable, on a mounted volume when it lies under /Volumes (the
      refusal lists the mounted ones), and — once the set is sized — with
      room for what the copy still lacks. The sizing, the copy and the
      digest each show a live line on the terminal (path n of N, bytes
      done of the total, rate, time left); in a log, one line per 30
      seconds.

      --scope SCOPE takes part of the set: source slugs, desks, or the
      path classes instance, crawls, manual, huge, attics, notes,
      comma-separated (e.g. --scope e-rara,instance). The card lists (and
      sizes) only that part; --export copies only it, and the record
      beside it stays the ONE
      full reference record: the part is digested from the copy, every
      other path keeps the digest an earlier export to the same folder made
      (or is recorded undigested); the record names the scope, so the
      receiving box finds the export of the scope it asks for. A slug whose tree is not in the set is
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
      (`reconstruct positions --against` reads it). The record also
      carries the licence grant (and its provenance) of each carried
      source fetched under one, which `reconstruct receive` records there,
      and the size of this box's databases (the receiving box's rebuild
      sizes its disk need by it).
    HELP
    option :threshold, type: :numeric, default: 30,
                       desc: "minutes of last-sync time that put a tree in the set"
    option :sizes, type: :boolean, default: true, desc: "size each entry with du (skip for an instant card)"
    option :export, type: :string, desc: "materialize the set here, with the reference manifest beside it"
    option :scope, type: :string,
                   desc: "take part of the set: slugs, desks, instance/crawls/manual/huge/attics/notes"
    option :whole, type: :boolean, default: false,
                   desc: "the whole-library export: every source tree, re-fetch nothing"
    def backupset
      config = Nabu::Config.load
      destination = options[:export] && Nabu::Ops::Reconstruction::Destination.new(options[:export])
      destination&.check_path!
      ledger = open_readonly(config.history_path)
      registry = Nabu::SourceRegistry.load(config.sources_path)
      scope = options[:scope] && parse_scope(options[:scope], registry)
      classes = Nabu::Ops::Reconstruction::SourceClass.from_config(config)
      result = Nabu::Ops::Reconstruction::BackupSet.new(
        registry: registry, verdicts: classes.verdicts, ledger: ledger,
        canonical_dir: config.canonical_dir, local_dir: config.local_dir, vectors_path: config.vectors_path,
        threshold: (options[:threshold] * 60).to_i, sizes: options[:sizes], whole: options[:whole],
        on_size: sizing_line, scope: scope, notes_dir: notes_dir
      ).build
      close_sizing_line
      result = result.within(scope) if scope
      say Nabu::Ops::Reconstruction::BackupSet.render(result, compact: !destination.nil?)
      return unless destination

      destination.check_space!(options[:sizes] ? result.total_bytes : nil)
      export(config, registry, result, destination.path)
    rescue Nabu::Ops::Reconstruction::Destination::Refused, Nabu::Ops::Reconstruction::CrawlPause::Error,
           Nabu::Shell::Error, SystemCallError => e
      close_sizing_line
      raise Thor::Error, "reconstruct backupset#{' --export' if options[:export]}: #{e.message}"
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
      with a note). A source the reference recorded holding nothing and
      absent here is counted as empty in the reference — not a miss. Each failure prints as one FAIL line naming the source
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
        vectors_path: config.vectors_path, sizes: false, notes_dir: notes_dir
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

    desc "check [MANIFEST]", "Re-digest a manifest's carried trees here: did the transported bytes arrive intact?"
    long_desc <<~HELP, wrap: false
      With no argument (the usual form, the drive plugged in): finds the
      export on the mounted drives — its reconstruction-manifest.yml at the
      top of a volume or one or two folders down — names it in one line,
      and checks the drive's copy against it (--root DIR checks DIR
      instead). Several exports found are listed, and the command stops
      asking for one as the argument; none found names the volumes looked
      at. With --scope, only an export of that scope is looked for.

      Given MANIFEST (a record, or the export folder holding one): loads
      it and re-digests
      each trees[] path under --root (default: the project root), comparing
      bytes and sha256. One line per tree — ok / MISMATCH / ABSENT /
      UNDIGESTED — and a nonzero exit on any of the last three. Read-only.

      --scope SCOPE re-digests only the trees that part of the record
      names (slugs, desks, or the path classes instance, crawls,
      manual, huge, attics, notes): a correct partial copy reads correct,
      and the trees outside the scope are counted as not compared, never
      absent.

      The checkout's working notes (.docs/, the notes class) are checked
      like any carried tree: right after a copy they must match. Notes
      edited here since then read MISMATCH — the notes moved, the copy
      did not fail; --scope without notes leaves them out.
    HELP
    option :root, type: :string, desc: "the tree the manifest's paths resolve against (default: the project root)"
    option :scope, type: :string, desc: "check only this part of the record (slugs, desks, path classes)"
    def check(path = nil)
      scope = options[:scope] && parse_scope(options[:scope], Nabu::SourceRegistry.load(Nabu::Config.load.sources_path))
      root = options[:root] || Config::PROJECT_ROOT
      if path.nil?
        dest = find_export(scope, command: "check")
        root = options[:root] || dest
        say "  checking #{options[:root] ? File.expand_path(root) : "the drive's copy"} against its record"
        path = File.join(dest, Nabu::Ops::Reconstruction::Transfer::MANIFEST_FILE)
      else
        path = given_record(path, command: "check")
      end
      manifest = load_check_record(path)
      progress = byte_progress
      rows = progress.watch do
        Nabu::Ops::Reconstruction::Manifest.check(manifest, root: root, scope: scope, progress: progress)
      end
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

    desc "receive [DEST] [--scope SCOPE]", "Take a copy from the transport drive into this checkout, in one command"
    long_desc <<~HELP, wrap: false
      No path is needed: with the drive plugged in, `reconstruct receive`
      finds the export on the mounted drives — its
      reconstruction-manifest.yml at the top of a volume or one or two
      folders down (never deeper; the system volume and unreadable entries
      are skipped) — and names it in one line before anything else.
      Several found: each is listed (folder, the record's date, size, the
      whole library or its scope) and the command stops, asking for one as
      the argument DEST. None found: it says so and names the volumes
      looked at. With --scope, only an export of that scope is looked for.
      A DEST that does not exist, or that holds an unexpanded shell
      variable ($…), is named in one line followed by what the mounted
      drives do hold. NABU_TRANSFER_VOLUMES (folders separated by ":")
      stands in for /Volumes — a drill aid for a one-machine rehearsal.

      THE WHOLE LIBRARY — `reconstruct receive` (no --scope), in a
      fresh clone's checkout, from a `backupset --whole --export` copy. In
      order, stopping with one line at the first failure:

        1. check the drive's copy against its record (every tree);
        2. copy it into this checkout — local/ (the vectors inside it), every
           source tree with the attic inside it, the working notes (.docs/)
           — rsync -a, never --delete (temp files a killed earlier copy
           left are swept), then the record itself beside db/. An export
           written before the vectors moved into local/ carries them as
           db/vectors.sqlite3: they land at local/vectors.sqlite3.
           Before anything copies it REFUSES a checkout that already
           holds a library (db/catalog.sqlite3) or an instance of its own
           (files under local/ the drive does not carry), and a volume
           without room for what the copy still lacks AND the rebuild
           after it (the record's figure of the databases, 1.25x);
        3. check this checkout against the same record;
        4. print, never run, what remains: the tools install (bundle exec
           rake tools:embed tools:hooks), the rebuild (bin/nabu rebuild)
           and the verify (bin/nabu reconstruct verify --against
           reconstruction-manifest.yml --strict).

      Interrupted (Ctrl-C, or a hard kill), it is run again as it was: the
      drive is checked again, and the copy continues — what already
      arrived is not copied twice.

      THE COMBINED SET — the same `reconstruct receive` (no --scope) of a
      `backupset --export` copy that is not whole: the same steps and
      refusals as the whole library, for every tree of the set but its
      attic-only entries (the .attic/ of a tree the set does not carry),
      and what remains printed: the tools, the re-syncs desk by desk
      (`bin/nabu reconstruct plan`), then `reconstruct receive --attics`,
      which takes the attic-only entries alone once each such source has
      had its first sync (it refuses an attic whose source has no tree
      here yet: a first fetch wants an empty directory), the rebuild and
      the verify.

      PART OF IT — `reconstruct receive --scope SCOPE`, the receiving
      half of `reconstruct backupset --scope SCOPE --export DIR`. In
      order, stopping with a message at the first failure:

        1. check the drive's copy against its own record for the scope
           (what `reconstruct check --scope SCOPE` does);
        2. copy the scope's files into this checkout — each carried source
           tree (canonical/SLUG, or its .attic/) and, beside a crawl tree,
           the approvals and run cards the export carried (processes
           stripped). rsync -a, never --delete: nothing here the drive
           lacks is removed. Before anything copies it REFUSES a crawl
           running here, a crawl tree here newer than the drive's position,
           a position this box has already seen past the drive's (the
           deliberate step back: reconstruct positions --forget SLUG), an
           attic whose source has no tree here yet, and a scope taking the
           instance or the working notes (they come with the
           whole copy);
        3. check this checkout against the same record for the scope;
        4. print the positions card against the record;
        5. record each received source's licence grant the export carried
           (and its provenance) through the grants gateway, then enable the
           received sources in this box's profile (nabu enable);
        6. print each received source's next command — `bin/nabu runs
           start load SLUG`, and `bin/nabu runs start crawl SLUG` where a
           crawl position arrived — and the verify against the drive's
           record after the load. Nothing is started.

      A second receive of the same copy copies nothing. --dry-run checks
      the drive, lists what would be copied (files new or changed here per
      path), states any refusal and the positions, and writes nothing.
      --root DIR receives into another checkout's tree (its canonical/,
      db/ and local/) instead of this one — a scratch tree for a one-box
      drill.
    HELP
    option :scope, type: :string,
                   desc: "the part the export took (slugs, desks, crawls/manual/…); none: the whole copy"
    option :dry_run, type: :boolean, default: false, desc: "check and list what would be copied; write nothing"
    option :root, type: :string, desc: "receive into this tree instead of this checkout (a drill's scratch tree)"
    option :attics, type: :boolean, default: false,
                    desc: "the combined set's attic-only entries (after each such source's first sync)"
    def receive(dest = nil)
      config = Nabu::Config.load
      registry = Nabu::SourceRegistry.load(config.sources_path)
      scope = options[:scope] && parse_scope(options[:scope], registry)
      manifest_path = if dest.nil?
                        File.join(find_export(scope, command: "receive"),
                                  Nabu::Ops::Reconstruction::Transfer::MANIFEST_FILE)
                      else
                        given_record(dest, command: "receive", folder: true)
                      end
      dest = File.dirname(manifest_path)

      root = File.expand_path(options[:root] || self.class.library_root)
      here = options[:root] ? receiving_config(config, root) : config
      manifest = load_check_record(manifest_path, command: "receive")
      if options[:attics] && scope
        raise Thor::Error, "reconstruct receive: --attics takes the attic-only entries of a combined set, " \
                           "never with --scope"
      end
      if scope.nil? && (options[:attics] || !Nabu::Ops::Reconstruction::Receive.whole_record?(manifest))
        return run_combined_receive(manifest, dest, root)
      end
      return run_whole_receive(manifest, dest, root) if scope.nil?

      run_receive(here, registry, manifest, dest, root, scope)
    rescue Nabu::Ops::Reconstruction::Receive::Refused, Nabu::Shell::Error, SystemCallError => e
      raise Thor::Error, "reconstruct receive: #{e.message}"
    end

    no_commands do
      # The whole-library receive: the drive checked, copied in, the
      # checkout checked; then what remains is printed, never run.
      def run_whole_receive(manifest, dest, root)
        dry = options[:dry_run]
        config = receiving_config(Nabu::Config.load, root)
        progress = byte_progress
        receive = Nabu::Ops::Reconstruction::Receive.new(
          manifest: manifest, drive: dest, root: root, scope: nil, progress: progress,
          marks: Nabu::Ops::CrawlPositions.new(dir: File.join(config.local_dir, Nabu::Ops::Trickle::DIRNAME)),
          position: ->(_slug, _dir) {}, running: ->(_slug) {},
          free: ->(path) { self.class.free_bytes(path) }
        )
        say "reconstruct receive#{' (dry run — nothing is written)' if dry}: the whole library from #{dest} " \
            "into #{root}"
        say "1. the drive's copy against its record"
        progress.watch { receive.check_drive! }
        items = receive.plan
        say "2. the copy"
        say Nabu::Ops::Reconstruction::Receive.render_plan(items, dry_run: dry)
        progress.watch { receive.refuse!(items) }
        return say("dry run: nothing was copied; run it again without --dry-run") if dry

        copied = progress.watch { receive.copy!(items) }
        say "copied #{copied} file(s)#{' — already here, nothing to copy' if copied.zero?}"
        say "3. this checkout against the record"
        progress.watch { receive.check_here! }
        whole_next_steps(root)
      end

      # The combined set: its trees but the attic-only entries into a
      # fresh clone (the whole receive's refusals), or — --attics, after
      # the re-synced sources' first syncs — those entries alone. Then
      # what remains is printed, never run.
      def run_combined_receive(manifest, dest, root)
        dry = options[:dry_run]
        attics = options[:attics]
        config = receiving_config(Nabu::Config.load, root)
        progress = byte_progress
        receive = Nabu::Ops::Reconstruction::Receive.new(
          manifest: manifest, drive: dest, root: root, scope: nil, progress: progress,
          marks: Nabu::Ops::CrawlPositions.new(dir: File.join(config.local_dir, Nabu::Ops::Trickle::DIRNAME)),
          position: ->(_slug, _dir) {}, running: ->(_slug) {},
          free: ->(path) { self.class.free_bytes(path) }, combined: attics ? :attics : :set
        )
        what = attics ? "the combined set's attic-only entries" : "the combined set, its attic-only entries aside,"
        say "reconstruct receive#{' (dry run — nothing is written)' if dry}: #{what} from #{dest} into #{root}"
        say "1. the drive's copy against its record"
        progress.watch { receive.check_drive! }
        items = receive.plan
        say "2. the copy"
        say Nabu::Ops::Reconstruction::Receive.render_plan(items, dry_run: dry)
        progress.watch { receive.refuse!(items) }
        return say("dry run: nothing was copied; run it again without --dry-run") if dry

        copied = progress.watch { receive.copy!(items) }
        say "copied #{copied} file(s)#{' — already here, nothing to copy' if copied.zero?}"
        say "3. this checkout against the record"
        progress.watch { receive.check_here! }
        combined_next_steps(manifest, dest, root, attics: attics)
      end

      def combined_next_steps(manifest, dest, root, attics:)
        record = Nabu::Ops::Reconstruction::Transfer::MANIFEST_FILE
        where = options[:root] ? "in the checkout at #{root}" : "in this checkout"
        say "4. next — nothing was started; run these #{where}, in order:"
        unless attics
          say "  bundle exec rake tools:embed tools:hooks"
          say "  bin/nabu reconstruct plan     # the ordered card: what re-syncs here, desk by desk (sync each desk)"
          if Array(manifest["trees"]).any? { |tree| Nabu::Ops::Reconstruction::Manifest.tag(tree)[:kind] == "attics" }
            say "  bin/nabu reconstruct receive #{dest} --attics   # once each re-synced source has had its first sync"
          end
        end
        say "  bin/nabu rebuild          # hours-class; --dry-run first prints its price and disk need"
        say "  bin/nabu reconstruct verify --against #{record} --strict"
      end

      def whole_next_steps(root)
        record = Nabu::Ops::Reconstruction::Transfer::MANIFEST_FILE
        where = options[:root] ? "in the checkout at #{root}" : "in this checkout"
        say "4. next — nothing was started; run these #{where}, in order:"
        say "  bundle exec rake tools:embed tools:hooks"
        say "  bin/nabu rebuild          # hours-class; --dry-run first prints its price and disk need"
        say "  bin/nabu reconstruct verify --against #{record} --strict"
      end

      def run_receive(here, registry, manifest, dest, root, scope)
        dry = options[:dry_run]
        marks = Nabu::Ops::CrawlPositions.new(dir: File.join(here.local_dir, Nabu::Ops::Trickle::DIRNAME))
        progress = byte_progress
        receive = Nabu::Ops::Reconstruction::Receive.new(
          manifest: manifest, drive: dest, root: root, scope: scope, marks: marks, progress: progress,
          position: ->(slug, dir) { crawl_position(registry, slug, dir) },
          running: lambda { |slug|
            paths = Nabu::Ops::Trickle::Paths.for(local_dir: here.local_dir, slug: slug)
            Nabu::Ops::Trickle::Control.new(paths: paths, canonical_dir: here.canonical_dir).running_pid
          },
          grants_path: here.grants_path, provenance_path: provenance_path(here)
        )
        say "reconstruct receive#{' (dry run — nothing is written)' if dry}: scope #{scope} from #{dest} into #{root}"
        say "1. the drive's copy against its record"
        progress.watch { receive.check_drive! }
        items = receive.plan
        say "2. the copy"
        say Nabu::Ops::Reconstruction::Receive.render_plan(items, dry_run: dry)
        receive.refuse!(items)
        unless dry
          copied = progress.watch { receive.copy!(items) }
          say "copied #{copied} file(s)#{' — already here, nothing to copy' if copied.zero?}"
          say "3. this checkout against the record"
          progress.watch { receive.check_here! }
        end
        say "4. positions"
        # The card for the received crawls only (the record names every
        # crawl the drive ever carried).
        record = manifest.merge("crawls" => (manifest["crawls"] || {}).slice(*receive.crawl_slugs))
        here_position = ->(slug) { crawl_position(registry, slug, File.join(root, "canonical", slug)) }
        rows = Nabu::Ops::Reconstruction::Positions.rows(slugs: receive.crawl_slugs, here: here_position,
                                                         seen: marks.method(:seen), record: record)
        say Nabu::Ops::Reconstruction::Positions.render(rows, record: record)
        say "5. enable"
        receive.carry_grants!(dry: dry).each do |slug|
          say "  #{dry ? 'would record' : 'recorded'} the licence grant of #{slug} (carried by the copy)"
        end
        receive_enable(here, registry, receive.slugs, dry: dry)
        say "6. next — nothing was started#{"; run these in the checkout at #{root}" if options[:root]}:"
        receive_next_steps(receive)
        return if receive.slugs.empty?

        record = File.join(dest, Nabu::Ops::Reconstruction::Transfer::MANIFEST_FILE)
        say "  after the load: bin/nabu reconstruct verify --against #{record} --scope #{scope} --strict"
      end

      def receive_enable(here, registry, slugs, dry:)
        return say("  nothing received to enable") if slugs.empty?
        return say("  would enable: #{slugs.join(', ')}") if dry

        cli = Nabu::CLI.new([], {}, {})
        ledger = cli.open_or_create_ledger(here)
        catalog = cli.open_catalog(here)
        cli.run_enable(here, registry, slugs, ledger: ledger, catalog: catalog)
      ensure
        catalog&.disconnect
        ledger&.disconnect
      end

      def receive_next_steps(receive)
        receive.slugs.each do |slug|
          say "  bin/nabu runs start load #{slug}"
          say "  bin/nabu runs start crawl #{slug}" if receive.drive_position(slug)
        end
        receive.uncarried.each do |slug|
          say "  #{slug}: not carried by the copy — re-sync it here: bin/nabu enable #{slug} && bin/nabu sync #{slug}"
        end
        say "  (nothing received)" if receive.slugs.empty? && receive.uncarried.empty?
      end

      # The export on the mounted drives (no path given): exactly one
      # found is named in one line and its folder returned; several are
      # listed, none names the volumes looked at — each a stop.
      def find_export(scope, command:)
        discovery = Nabu::Ops::Reconstruction::Discovery.new(volume_dirs: self.class.volume_dirs)
        found = discovery.records(scope: scope)
        of_scope = scope ? " of scope #{scope}" : ""
        if found.size == 1
          say "reconstruct #{command}: the export on the mounted drive: #{found.first.describe}"
          return found.first.dest
        end
        if found.empty?
          lines = ["reconstruct #{command}: no export#{of_scope} is on a mounted drive — #{discovery.looked_at}; " \
                   "plug the drive in, or name the export's folder as the argument"]
          lines.concat(discovery.listing) if scope && discovery.records.any?
          raise Thor::Error, lines.join("\n")
        end

        lines = ["reconstruct #{command}: #{found.size} exports#{of_scope} are on the mounted drives — name the " \
                 "one to take:"]
        lines.concat(found.map { |row| "    #{row.describe}" })
        lines << "  e.g. bin/nabu reconstruct #{command} #{found.first.dest}#{" --scope #{scope}" if scope}"
        raise Thor::Error, lines.join("\n")
      end

      # The record a given path names (folder: a receive's DEST, the
      # folder holding the record; else a record, or a folder holding
      # one). A path holding an unexpanded shell variable, a folder that
      # does not exist or one with no record is one line followed by what
      # the mounted drives do hold — never a bare "no record".
      def given_record(path, command:, folder: false)
        full = File.expand_path(path)
        record = File.directory?(full) ? File.join(full, Nabu::Ops::Reconstruction::Transfer::MANIFEST_FILE) : full
        problem = if path.include?("$")
                    "#{path.inspect} was not expanded by the shell (single quotes keep a $ as typed) — and no " \
                      "folder needs naming: with no argument, #{command} finds the export on the mounted drive"
                  elsif folder && !File.directory?(full)
                    "there is no folder #{full}"
                  elsif !File.file?(record)
                    "no record at #{record} — #{folder ? 'that folder is not an export' : 'not an export record'}"
                  end
        return record unless problem

        listing = Nabu::Ops::Reconstruction::Discovery.new(volume_dirs: self.class.volume_dirs).listing
        raise Thor::Error, (["reconstruct #{command}: #{problem}"] + listing).join("\n")
      end

      # The instance's grant-provenance file (SourceRegistry's default
      # wiring, under this config's local/).
      def provenance_path(config)
        File.join(config.local_config_dir, File.basename(Nabu::SourceRegistry::GRANTS_PROVENANCE))
      end

      # The checkout's working notes (.docs/, gitignored), carried when
      # present.
      def notes_dir = File.join(self.class.library_root, ".docs")

      # The receiving tree's own config: its canonical/, db/ and local/
      # under +root+, this checkout's registry.
      def receiving_config(config, root)
        Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                         local_dir: File.join(root, "local"), sources_path: config.sources_path,
                         config_path: config.config_path,
                         profile_path: File.join(root, "local", "config", "profile.yml"))
      end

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

      # The live line of a pass over bytes (copy, digest, check), on
      # stderr beside every other progress line; the terminal's width is
      # the one-physical-row clamp's.
      def byte_progress
        Nabu::ByteProgress.new(io: $stderr, width: -> { Nabu::CLI::ProgressLine.width })
      end

      # The sizing pass (one `du` per path — minutes on a full library)
      # names the path it is on: rewritten in place on a terminal, one
      # opening line in a log.
      def sizing_line
        return nil unless options[:sizes]

        @sized = 0
        lambda do |path|
          @sized += 1
          if $stderr.tty?
            label = path.delete_prefix("#{self.class.library_root}/")
            $stderr.print(Nabu::CLI::ProgressLine.render(lead: "  sizing the set: path #{@sized} ", label: label,
                                                         tail: ""))
          elsif @sized == 1
            warn "  sizing the set (one du per path)…"
          end
        end
      end

      def close_sizing_line
        $stderr.print("\r\e[K") if @sized&.positive? && $stderr.tty?
        @sized = nil
      end

      # digest_root: where the trees are digested (the export's copy);
      # nil digests the live tree in place. The record always describes
      # the WHOLE set (all_entries); a scoped export passes digest_scope,
      # the earlier record's trees and the digests the copy already took.
      def build_manifest(config, registry, catalog, set, trees:, digest_root: nil, digest_scope: nil,
                         previous_trees: [], digests: {}, positions: nil, progress: nil, export: false)
        absent = Nabu::Ops::Reconstruction::Verify.absent_layers(
          capabilities: YAML.safe_load_file(CAPABILITIES_PATH),
          homes: Nabu::Ops::Reconstruction::Verify::Homes.from_config(config)
        )
        Nabu::Ops::Reconstruction::Manifest.new(
          registry: registry, catalog: catalog, entries: set.all_entries,
          root: self.class.library_root, canonical_dir: config.canonical_dir, trees: trees, digest_root: digest_root,
          as_of: Date.today.iso8601, absent_layers: absent, digest_scope: digest_scope,
          previous_trees: previous_trees, digests: digests, positions: positions, progress: progress,
          commit: Nabu::Shell.run("git", "-C", Config::PROJECT_ROOT, "rev-parse", "HEAD").strip,
          **(export ? export_record_parts(config, set) : {})
        ).build
      end

      # What only an export's record carries: whether it is the whole
      # library, the scope a scoped export took, this box's database size
      # (the receiver's rebuild disk figure), and the licence grants of the
      # sources the set carries.
      def export_record_parts(config, set)
        { whole: set.whole, scope: set.scope&.to_s,
          db_bytes: Nabu::Ops::RebuildPreflight.database_bytes(catalog_path: config.catalog_path,
                                                               fulltext_path: config.fulltext_path),
          grants: carried_grants(config, set) }
      end

      # slug → {"grant" => its grants.yml row, "provenance" => its
      # grants-provenance.yml row (when held)} for every source of the set
      # recorded as granted here.
      def carried_grants(config, set)
        rows = Nabu::GrantGate.new(ledger: nil, grants_path: config.grants_path).config_grants
                              .to_h { |row| [row["source"], row.transform_values(&:to_s)] }
        provenance = read_provenance(provenance_path(config))
        set.all_entries.filter_map(&:slug).uniq.sort.filter_map do |slug|
          next unless rows[slug]

          held = provenance[slug].is_a?(Hash) ? provenance[slug].transform_values(&:to_s) : nil
          [slug, { "grant" => rows[slug], "provenance" => held }.compact]
        end.to_h
      end

      def read_provenance(path)
        return {} unless File.file?(path)

        rows = YAML.safe_load_file(path, permitted_classes: [Date])
        rows.is_a?(Hash) ? rows : {}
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
        progress = byte_progress
        builder = lambda do |digest_root:, digest_scope:, previous_trees:, digests:|
          build_manifest(config, registry, catalog, result, trees: true, digest_root: digest_root,
                                                            digest_scope: digest_scope, previous_trees: previous_trees,
                                                            digests: digests, positions: positions, progress: progress,
                                                            export: true)
        end
        crawl_state = ->(slug) { Nabu::Ops::Reconstruction::Carry.state_files(local_dir: config.local_dir, slug: slug) }
        transfer = Nabu::Ops::Reconstruction::Transfer.new(result: result, root: self.class.library_root, dest: dest,
                                                           manifest: builder, out: $stdout, crawl_state: crawl_state,
                                                           pause: crawl_pause(config, registry), progress: progress)
        # A whole export is the second backup copy (Backup::ExportRecord):
        # recorded in the backup ledger and checked against the live tree.
        record = export_record(config, result, dest, progress)
        started = Time.now
        verdict = progress.watch do
          transfer.run!
          record&.close!(copy_started: started)
        end
        say "reconstruct backupset: wrote #{transfer.manifest_path}"
        say verdict.line if verdict
        say export_next_step(result, dest)
        return unless verdict && !verdict.verified?

        raise Thor::Error, "reconstruct backupset --export: the copy differs from the live tree"
      rescue Nabu::Error, SystemCallError => e
        record&.fail!(e)
        raise
      ensure
        catalog&.disconnect
        @record_ledger&.disconnect
      end

      # The second-copy record of a whole export (nil for a scoped one).
      def export_record(config, result, dest, progress)
        return nil unless result.whole && result.scope.nil?

        @record_ledger = Nabu::Store::Ledger.open!(config.history_path)
        record = Nabu::Backup::ExportRecord.new(ledger: @record_ledger, result: result,
                                                root: self.class.library_root, dest: dest, progress: progress)
        record.open!
        record
      end

      # The record `check` reads. A record that is not there is the usual
      # state of a box before the copy is restored: one line naming the
      # path as resolved and the step that puts it there, never a trace.
      def load_check_record(path, command: "check")
        full = File.expand_path(path)
        unless File.file?(full)
          raise Thor::Error, "reconstruct #{command}: no record at #{full} — restore the copy first " \
                             "(the record travels at the top of an export's DEST), or name the record by its full path"
        end

        record = begin
          Nabu::Ops::Reconstruction::Manifest.load(full)
        rescue Psych::Exception
          nil
        end
        return record if record.is_a?(Hash) && record["trees"].is_a?(Array)

        raise Thor::Error, "reconstruct #{command}: #{full} is not a transfer record (no list of trees in it)"
      end

      # What the receiving box runs, naming the real folder: the whole
      # library is one `receive` (no path: it finds the export on the
      # mounted drive) in a fresh clone; a scope of sources one `receive
      # --scope`; a copy taking the instance or the notes
      # without the whole library is restored by one rsync back, proven by
      # check.
      def export_next_step(result, dest)
        scope = result.scope
        found = "it finds the export on the mounted drive (here: #{dest})"
        if result.whole && scope.nil?
          return "on the receiving box, in a fresh clone's checkout, with this drive plugged in: " \
                 "`bin/nabu reconstruct receive` — #{found}"
        end
        if scope && !scope.classes.to_a.intersect?(Nabu::Ops::Reconstruction::Receive::NOT_RECEIVED)
          return "on the receiving box, in its checkout, with this drive plugged in: " \
                 "`bin/nabu reconstruct receive --scope #{scope}` — #{found}"
        end

        if scope.nil?
          return "on the receiving box, in a fresh clone's checkout, with this drive plugged in: " \
                 "`bin/nabu reconstruct receive` — #{found}; it takes the set, its attic-only entries aside, and " \
                 "names what follows — the re-syncs, then `bin/nabu reconstruct receive --attics` once each " \
                 "re-synced source has had its first sync"
        end

        record = Nabu::Ops::Reconstruction::Transfer::MANIFEST_FILE
        scoped = " --scope #{scope}"
        "on the receiving box, with this drive plugged in: `bin/nabu reconstruct check#{scoped}` (#{found} and " \
          "checks its copy), then in its checkout `rsync -a #{dest}/ ./` and " \
          "`bin/nabu reconstruct check #{record}#{scoped}`"
      end

      # A live crawl is paused for the length of its own tree's copy,
      # through the long-run control surface's own crawl stop and start
      # (its flag and clean end; restarted under the approval its live card
      # names, if any, and with that card's own starter — the restart is
      # the same crawl, whoever runs the transfer). Live = its runner's pid
      # file names a live process.
      def crawl_pause(config, registry)
        cards = Nabu::Ops::LongRuns.cards(config.local_dir)
        control = Nabu::Ops::LongRuns::Control.new(config: config, registry: registry, cards: cards)
        starters = {}
        live = lambda do |slug|
          paths = Nabu::Ops::Trickle::Paths.for(local_dir: config.local_dir, slug: slug)
          next nil unless Nabu::Ops::Trickle::Control.new(paths: paths, canonical_dir: config.canonical_dir).running_pid

          card = cards.live.find { |each| each.kind == "crawl" && each.scope == slug }
          starters[slug] = card&.started_by
          { approval: card&.approval }
        end
        start = lambda do |slug, approval_id|
          control.start_crawl(registry[slug], approval: approval_id && control.approvals.find(approval_id),
                                              started_by: starters[slug])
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
