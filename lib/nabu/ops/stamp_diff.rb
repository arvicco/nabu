# frozen_string_literal: true

require "fileutils"
require "json"
require "rbconfig"
require "tmpdir"

module Nabu
  module Ops
    # `rake stamps:rebless_by_diff` — the EXACT sibling of `rake
    # stamps:rebless` (Ops::StampRebless) and `rake stamps:rebless_by_proof`
    # (Ops::StampProof); read their danger doctrine first. The situation it
    # serves: a full rebuild ran at a known commit (the BASE), then code
    # landed that changed the fingerprint's own bookkeeping — a file carved
    # out of the shared core, a list moved — and every stamp reads dirty
    # although nothing a source's rows depend on moved. Plain rebless would
    # bless everything on the owner's word; by-proof samples parses. This
    # one compares CODE, exactly, source by source, and parses nothing.
    #
    # Per stamped, replayable source, a stamp is rewritten ONLY when:
    #
    # (a) the stored stamp IS the base's: the base commit's own
    #     DerivationFingerprint, run over the base commit's own tree (lib/,
    #     db/migrate/, config/ — extracted from git objects with `git
    #     archive`, never the working tree) and the library's canonical
    #     identity as it stands now, reproduces the stored fingerprint
    #     exactly. That proves the stamp was minted by the base code over
    #     the same canonical bytes, registry flags, config data, fold
    #     tables and schema — and the canonical/migration components are
    #     also compared directly, before any probe.
    # (b) only the formula moved: the RUNNING code's DerivationFingerprint,
    #     run over the base tree, gives the same fingerprint as over the
    #     working tree (the one the running code computes in-process —
    #     the stamp an incremental would mint). Equal means every file the
    #     current formula says shapes this source's rows is byte-identical
    #     at the base and now.
    # (c) the index gate: the running formula's fulltext-index digest is
    #     the same over the base tree and the working tree. Index code is
    #     covered by its own sentinel and changed index code re-derives the
    #     index whole anyway; the gate is the conservative reading — while
    #     index code moved since the base, no source is reblessed.
    #
    # Everything else stays dirty and is NAMED with its blame. A stamp
    # already clean is left alone. The written stamp is exactly what the
    # running code computes for the source (Store::DerivationStamp.stamp!).
    #
    # The base: an argument, or the code revision the last COMPLETED full
    # rebuild recorded in the history ledger (Store::RebuildRuns git_sha) —
    # a run from an uncommitted checkout fails (a) honestly, source by
    # source. DRY RUN prints the full verdict table and writes nothing (the
    # identity memos are read, never written). The real run refuses while
    # any other library writer runs (the rebuild preflight's writer census,
    # plus an unfinished live rebuild row), holds the catalog write window
    # for the write, and records itself in the history ledger as a
    # rebuild_runs row of mode "stamp-diff" (opened first, completed last —
    # a run that dies reads as unfinished).
    #
    # Lives in ops/ deliberately: excluded from the fingerprint's shared
    # core, so shipping it dirties no stamp. Its probe
    # (stamp_diff_probe.rb) is a standalone script run in a process of its
    # own, so base code never loads into this one.
    class StampDiff
      PROBE = File.expand_path("stamp_diff_probe.rb", __dir__)
      # What a base tree needs: the code, the migrations (the migration
      # level) and config/ (the registry rows, the alignment table and the
      # config data files the parsers read).
      ARCHIVED = %w[lib db/migrate config].freeze
      MODE = "stamp-diff"

      # +state+ :rebless | :dirty | :clean | :unstamped.
      Verdict = Data.define(:slug, :state, :detail)

      # +written+: the slugs whose stamps were rewritten (none on a dry run).
      # +sentinels+: { :index / :builders => the digest to re-stamp } for the
      # sentinel rows proven the base's own whose code is byte-identical at
      # the base and now (a formula change that moved the digest's value).
      Result = Data.define(:base, :verdicts, :index_gate, :written, :dry_run, :sentinels) do
        def of(state) = verdicts.select { |verdict| verdict.state == state }
      end

      # The identity memos for a dry run: read, kept in memory, never written.
      class ReadOnlyTreeMemo < CanonicalIdentityCache
        private

        def store(name, key, identity)
          entries[name] = { "key" => key, "identity" => identity }
        end
      end

      class ReadOnlyRepoMemo < GitIdentityCache
        def flush = nil
      end

      # +catalog+/+ledger+: open handles (tests); nil opens the library's.
      # +writers+: a callable returning the blocking writers' lines.
      # +repo_dir+: the git repository the base commit lives in.
      def initialize(config:, registry:, catalog: nil, ledger: nil, writers: nil,
                     repo_dir: DerivationFingerprint::PROJECT_DIR)
        @config = config
        @registry = registry
        @catalog = catalog
        @ledger = ledger
        @writers = writers || method(:live_writers)
        @repo_dir = repo_dir
      end

      # +proven+: the stored stamp is the base's own; +detail+ says why not.
      Proof = Data.define(:slug, :proven, :detail)

      # READ-ONLY (`rake rebuild:verify`'s stamps check): for each of
      # +slugs+, whether its STORED stamp is +base+'s own — the base commit's
      # DerivationFingerprint, over the base tree, reproduces the stored
      # fingerprint over the canonical identity the STAMP records (so a
      # canonical move since stamping, a later sync's, hides nothing). A
      # proven stamp that reads dirty now was minted right and moved only
      # because code it depends on moved since the base. { slug => Proof };
      # nothing is written, no memo, no ledger row.
      def prove(base:, slugs:)
        with_handles(true) do |db, _ledger|
          sha = resolve_base(base, nil)
          stamps = slugs.to_h { |slug| [slug, Store::DerivationStamp.fetch(db, slug)] }
          input = { "sources" => stamps.compact.to_h do |slug, stamp|
            [slug, { "canonical_identity" => stamp[:canonical_identity],
                     "languages" => Store::DerivationStamp.derived_languages(db, slug)&.to_a }]
          end }
          probed = if input["sources"].empty? then {}
                   else Dir.mktmpdir("nabu-stamp-proof") { |tmp| probe(extract(sha, File.join(tmp, "base")), input) }
                           .fetch("sources")
                   end
          slugs.to_h { |slug| [slug, proof(slug, stamps[slug], probed[slug])] }
        end
      end

      # The two sentinel digests +base+'s own code mints: +builders+ (the
      # corpus builders' code and config data) and +index+ (the
      # fulltext-index core), each nil when the base code predates it.
      SentinelDigests = Data.define(:builders, :index)

      # READ-ONLY (`rake rebuild:verify`'s builders and index lines): the
      # sentinel digests the base commit's DerivationFingerprint computes
      # over the base tree — the same extract and probe #prove uses, with
      # no source. Equal to a stored sentinel, it proves the sentinel the
      # base's own. Nothing is written.
      def base_digests(base:)
        sha = resolve_base(base, nil)
        probed = Dir.mktmpdir("nabu-stamp-proof") do |tmp|
          probe(extract(sha, File.join(tmp, "base")), { "sources" => {} })
        end
        SentinelDigests.new(builders: probed["builders"], index: probed["index"])
      end

      # The commit the running checkout's HEAD names.
      def head = Shell.run("git", "-C", @repo_dir, "rev-parse", "HEAD").strip

      def run(base: nil, dry_run: false, out: $stdout)
        with_handles(dry_run) do |db, ledger|
          StampRebless.new(config: @config, registry: @registry).refuse_schema_drift!(db)
          sha = resolve_base(base, ledger)
          refuse_writers!(ledger) unless dry_run
          out.puts "by-diff: base #{sha[0, 12]} (#{base.to_s.strip.empty? ? 'the last full rebuild' : 'given'})" \
                   "#{' — DRY RUN, nothing is written' if dry_run}"
          result = verdicts(db, sha, dry_run, out)
          result = write(db, ledger, result) unless dry_run
          report(result, out)
          result
        end
      end

      private

      # -- the verdicts -----------------------------------------------------------

      def verdicts(db, sha, dry_run, out)
        fingerprints = fingerprint_computer(dry_run)
        swept = sweep(db, fingerprints, out)
        candidates = swept.select { |row| row[:verdict].nil? }
        Dir.mktmpdir("nabu-stamp-diff") do |tmp|
          old_tree = extract(sha, File.join(tmp, "base-formula"))
          new_tree = extract(sha, File.join(tmp, "running-formula"))
          FileUtils.cp(File.join(DerivationFingerprint::LIB_DIR, "derivation_fingerprint.rb"),
                       File.join(new_tree, "lib", "nabu", "derivation_fingerprint.rb"))
          input = { "sources" => candidates.to_h do |row|
            [row[:entry].slug, { "canonical_identity" => row[:now].canonical_identity, "languages" => row[:languages] }]
          end }
          old = probe(old_tree, input)
          new = probe(new_tree, input)
          index_gate = new.fetch("index") == DerivationFingerprint.index_core_digest
          list = swept.map do |row|
            row[:verdict] || judge(row, old["sources"][row[:entry].slug], new["sources"][row[:entry].slug], index_gate)
          end
          Result.new(base: sha, verdicts: list, index_gate: index_gate, written: [], dry_run: dry_run,
                     sentinels: sentinel_verdicts(db, old, new))
        end
      end

      # One row per replayable source: its current fingerprint, its stamp,
      # and a verdict when one is reached before any probe.
      def sweep(db, fingerprints, out)
        entries = @registry.each_source.select { |entry| replayable?(entry) }
        out.puts "  fingerprinting #{entries.size} canonical trees (the incremental's own sweep)…"
        entries.map do |entry|
          languages = Store::DerivationStamp.derived_languages(db, entry.slug)
          now = fingerprints.for_source(entry, languages: languages)
          stamp = Store::DerivationStamp.fetch(db, entry.slug)
          { entry: entry, now: now, stamp: stamp, languages: languages&.to_a,
            verdict: early_verdict(entry.slug, now, stamp) }
        end
      end

      def early_verdict(slug, now, stamp)
        return Verdict.new(slug: slug, state: :unstamped, detail: "no stamp — replays honestly") if stamp.nil?
        return Verdict.new(slug: slug, state: :dirty, detail: "weak canonical identity — never skipped") if now.weak?
        return Verdict.new(slug: slug, state: :clean, detail: nil) if stamp[:fingerprint] == now.combined
        # The migration level is not compared here: a formula change may
        # move the stamp's level (builder-table migrations left it) with
        # no migration landed. (a) proves the stored level the base's own,
        # and (b) compares the running formula's level over the base tree
        # and the working tree, so a row-shaping migration landed since
        # the base still holds the source back.
        if stamp[:canonical_identity] != now.canonical_identity
          return Verdict.new(slug: slug, state: :dirty, detail: "canonical bytes changed since stamping")
        end

        nil
      end

      # The sentinel rows (the fulltext index, the corpus builders) by the
      # same proof as a source: the stored digest is the base code's own
      # over the base tree, and the running formula gives the same digest
      # over the base tree as over the working tree (the code it covers is
      # byte-identical). Then only the formula moved the digest's value, and
      # the sentinel re-stamps instead of re-deriving the index (hours) or
      # re-running the builders. Already current, or unproven: left alone.
      def sentinel_verdicts(db, old, new)
        {
          index: [Store::DerivationStamp.index_digest(db), DerivationFingerprint.index_core_digest, "index"],
          builders: [Store::DerivationStamp.builders_digest(db), DerivationFingerprint.builders_digest, "builders"]
        }.each_with_object({}) do |(name, (stored, current, key)), proven|
          next if stored.nil? || stored == current
          next unless stored == old[key] && new[key] == current

          proven[name] = current
        end
      end

      def judge(row, old, new, index_gate)
        slug = row[:entry].slug
        dirty = ->(detail) { Verdict.new(slug: slug, state: :dirty, detail: detail) }
        return dirty.call("the base code cannot fingerprint it: #{old['error']}") if old.nil? || old["error"]
        unless old["combined"] == row[:stamp][:fingerprint]
          return dirty.call("the stored stamp is not the base's (minted by other code, flags or config data)")
        end
        return dirty.call("the running formula fails on the base tree: #{new['error']}") if new.nil? || new["error"]

        moved = moved_components(new, row[:now])
        return dirty.call("code it depends on moved since the base: #{moved.join(', ')}") unless moved.empty?
        return dirty.call("index code moved since the base (the index gate)") unless index_gate

        Verdict.new(slug: slug, state: :rebless, detail: nil)
      end

      def proof(slug, stamp, old)
        fail = ->(detail) { Proof.new(slug: slug, proven: false, detail: detail) }
        return fail.call("no stamp") if stamp.nil?
        return fail.call("the base code cannot fingerprint it: #{old['error']}") if old.nil? || old["error"]
        unless old["combined"] == stamp[:fingerprint]
          return fail.call("the stored stamp is not the base's (minted by other code, flags or config data)")
        end

        Proof.new(slug: slug, proven: true, detail: nil)
      end

      def moved_components(new, now)
        { "parser" => [new["parser_digest"], now.parser_digest], "fold" => [new["fold_digest"], now.fold_digest],
          "config" => [new["config_json"], now.config_json],
          "migration" => [new["migration_level"], now.migration_level] }
          .reject { |_, (base_side, running)| base_side == running }.keys
          .then { |moved| moved.empty? && new["combined"] != now.combined ? ["combined"] : moved }
      end

      # -- the write ----------------------------------------------------------------

      def write(db, ledger, result)
        run_id = Store::RebuildRuns.start!(ledger, mode: MODE, planned_stages: [MODE]) if ledger
        written = []
        CatalogWriteLock.hold(db_dir: @config.db_dir, slug: MODE, timeout: 0) do
          db.transaction do
            result.of(:rebless).each do |verdict|
              entry = @registry[verdict.slug]
              languages = Store::DerivationStamp.derived_languages(db, verdict.slug)
              StampRebless.restamp!(db, slug: verdict.slug,
                                        fingerprint: write_computer.for_source(entry, languages: languages))
              written << verdict.slug
            end
            restamp_sentinels(db, result.sentinels)
          end
        end
        Store::RebuildRuns.complete!(ledger, run_id) if ledger
        result.with(written: written)
      rescue CatalogWriteLock::Timeout => e
        Store::RebuildRuns.fail!(ledger, run_id, e) if ledger
        raise Nabu::Error, "stamps:rebless_by_diff REFUSED: #{e.message} — nothing written"
      rescue Nabu::Error, Sequel::Error => e
        Store::RebuildRuns.fail!(ledger, run_id, e) if ledger
        raise
      end

      # Each proven sentinel takes the running digest; its stamped_at (when
      # the index or the builders last ran) stays.
      def restamp_sentinels(db, sentinels)
        level = DerivationFingerprint.migration_level
        sentinels.each do |name, digest|
          slug = name == :index ? Store::DerivationStamp::INDEX_SLUG : Store::DerivationStamp::BUILDERS_SLUG
          kept = Store::DerivationStamp.fetch(db, slug)&.fetch(:stamped_at, nil) || Time.now
          if name == :index
            Store::DerivationStamp.stamp_index!(db, digest: digest, migration_level: level, now: kept)
          else
            Store::DerivationStamp.stamp_builders!(db, digest: digest, migration_level: level, now: kept)
          end
        end
      end

      # The verdicts' own computer would do; a fresh one keeps the write
      # honest against a file touched between the sweep and the write (the
      # same bytes, or a mismatch the next incremental names).
      def write_computer
        @write_computer ||= fingerprint_computer(false)
      end

      # -- the refusals ---------------------------------------------------------------

      def resolve_base(base, ledger)
        given = base.to_s.strip
        named = given.empty? ? recorded_base(ledger) : given
        if named.nil?
          raise Nabu::Error, "stamps:rebless_by_diff: no base — the ledger records no completed full rebuild " \
                             "with its code revision; name the commit the last full rebuild ran: " \
                             "rake \"stamps:rebless_by_diff[<commit>]\""
        end

        Shell.run("git", "-C", @repo_dir, "rev-parse", "--verify", "--quiet", "#{named}^{commit}").strip
      rescue Shell::Error
        raise Nabu::Error, "stamps:rebless_by_diff: base #{named} is not a commit in #{@repo_dir}"
      end

      def recorded_base(ledger)
        return nil unless Store::RebuildRuns.table?(ledger)

        ledger[Store::RebuildRuns::TABLE].where(mode: "full").exclude(completed_at: nil)
                                         .order(Sequel.desc(:id)).get(:git_sha)
      end

      def refuse_writers!(ledger)
        lines = Array(@writers.call)
        running = Store::RebuildRuns.attention(ledger) if ledger
        lines += [running] if running&.include?("RUNNING")
        return if lines.empty?

        raise Nabu::Error, "stamps:rebless_by_diff REFUSED while another library writer runs — nothing " \
                           "written:\n#{lines.map { |line| "  #{line}" }.join("\n")}"
      end

      # The rebuild preflight's writer census (the write window, the fetch
      # locks, the process table, live side-store run cards), judged by the
      # overlap table as for a rebuild: everything but fetch-only work blocks.
      def live_writers
        preflight = RebuildPreflight.new(
          db_dir: @config.db_dir, catalog_path: @config.catalog_path, fulltext_path: @config.fulltext_path,
          canonical_dir: @config.canonical_dir, slugs: [],
          trickle_dir: File.join(@config.local_dir, Trickle::DIRNAME),
          live_runs: -> { RunCards.new(dir: RunCards.dir(@config.local_dir)).live }
        )
        preflight.writers.select(&:blocking).map { |writer| "#{writer.kind}: #{writer.detail}" }
      end

      # -- the trees and the probe -------------------------------------------------------

      # +sha+'s ARCHIVED paths, from git objects, under +dir+.
      def extract(sha, dir)
        FileUtils.mkdir_p(dir)
        tar = "#{dir}.tar"
        Shell.run("git", "-C", @repo_dir, "archive", "--format=tar", "-o", tar, sha, *ARCHIVED)
        Shell.run("tar", "-xf", tar, "-C", dir)
        dir
      end

      def probe(tree, input)
        output = Shell.run_with_input(RbConfig.ruby, PROBE, tree, input: JSON.generate(input))
        JSON.parse(output.force_encoding(Encoding::UTF_8))
      rescue Shell::Error => e
        raise Nabu::Error, "stamps:rebless_by_diff: the probe failed on #{File.basename(tree)}: #{e.message}"
      end

      # -- handles, memos, output -------------------------------------------------------

      def fingerprint_computer(dry_run)
        tree, repo = if dry_run
                       [ReadOnlyTreeMemo, ReadOnlyRepoMemo].map do |memo|
                         memo.new(path: File.join(@config.db_dir, memo::FILENAME), root: @config.canonical_dir,
                                  mode: :use)
                       end
                     else
                       [CanonicalIdentityCache.for_config(@config, mode: :use),
                        GitIdentityCache.for_config(@config, mode: :use)]
                     end
        DerivationFingerprint.new(config: @config, identity_cache: tree, repo_cache: repo)
      end

      def with_handles(dry_run)
        db = @catalog || open_catalog
        ledger = @ledger || open_ledger(dry_run)
        yield db, ledger
      ensure
        db&.disconnect unless @catalog
        ledger&.disconnect unless @ledger
      end

      def open_catalog
        unless File.exist?(@config.catalog_path)
          raise Nabu::Error, "no catalog at #{@config.catalog_path} — nothing to rebless; full rebuild required"
        end

        Store.connect(@config.catalog_path)
      end

      def open_ledger(dry_run)
        path = @config.history_path
        return nil unless File.exist?(path)

        dry_run ? Store.connect(path, readonly: true) : Store::Ledger.open!(path)
      end

      def replayable?(entry)
        dir = @config.source_workdir(entry.slug)
        Dir.exist?(dir) && !Dir.empty?(dir)
      end

      def report(result, out)
        result.verdicts.sort_by(&:slug).each do |verdict|
          out.puts(case verdict.state
                   when :rebless then "  #{result.dry_run ? 'would  ' : 'rebless'} #{verdict.slug}"
                   when :clean then "  clean   #{verdict.slug}"
                   else "  dirty   #{verdict.slug} — #{verdict.detail}"
                   end)
        end
        gate = result.index_gate ? "index code unchanged since the base" : "index code MOVED — no source reblessed"
        out.puts "  index gate: #{gate}"
        result.sentinels.each_key do |name|
          out.puts "  #{result.dry_run ? 'would re-stamp' : 're-stamped'} the #{name} sentinel " \
                   "(the formula moved its digest; the code it covers is unchanged since the base)"
        end
        out.puts tally(result)
      end

      def tally(result)
        done = result.dry_run ? "#{result.of(:rebless).size} would be reblessed" : "#{result.written.size} reblessed"
        dirty = result.of(:dirty) + result.of(:unstamped)
        reasons = dirty.group_by { |verdict| verdict.detail.to_s.sub(/:.*\z/m, "") }
                       .map { |reason, rows| "#{rows.size} #{reason}" }
        "by-diff: #{done} · #{dirty.size} left dirty · #{result.of(:clean).size} already clean" \
          "#{" (dirty: #{reasons.join('; ')})" unless reasons.empty?}"
      end
    end
  end
end
