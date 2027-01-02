# frozen_string_literal: true

# P105-5d: rake tasks announce progress through stage/tick lines;
# when their stdout is a pipe (a background log) Ruby's default block
# buffering held those lines back for the length of a multi-hour pass —
# the no-silent-passes class. Flush as written, always.
$stdout.sync = true

require "rake/testtask"

# Keep every task's `desc` on the task object (rake records them only under
# -T/-D otherwise): `reconstruction:book` lists the tools:* tasks with them.
Rake::TaskManager.record_task_metadata = true

# `rake test` runs the suite across worker processes (test/parallel/runner.rb:
# N = Etc.nprocessors, NABU_TEST_WORKERS overrides) and prints ONE merged
# Minitest-shaped report. The single-process path stays: `rake test TEST=path`
# (one file, unparallelized) and the kill-switch NABU_TEST_SERIAL=1 both run
# the classic Rake::TestTask, exposed directly as `rake test:serial`.
Rake::TestTask.new(:"test:serial") do |t|
  t.libs << "test"
  t.libs << "lib"
  t.test_files = FileList["test/**/*_test.rb"]
  t.warning = false
end

desc "Run the test suite (parallel workers; TEST=path or NABU_TEST_SERIAL=1 → single process)"
task :test do
  if ENV["TEST"] || ENV["NABU_TEST_SERIAL"] == "1"
    Rake::Task[:"test:serial"].invoke
  else
    ruby "test/parallel/runner.rb" do |ok, _status|
      abort "rake test: suite FAILED (see report above)" unless ok
    end
  end
end

desc "Run RuboCop"
task :lint do
  sh "rubocop"
end

namespace :lint do
  desc "Run RuboCop with safe autocorrections"
  task :fix do
    sh "rubocop -a"
  end
end

# Fixture sentinel (P5-4). Network-CAPABLE, human-initiated only — the suite
# never runs these (their logic is tested with mocked fetches + tmp dirs). Thin
# wrappers over Nabu::FixtureSentinel; all logic lives there.
namespace :fixtures do
  desc "Re-fetch upstream and drift-check fixtures (no arg = all sources); NEVER overwrites"
  task :check, [:source] do |_task, args|
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"

    require_relative "lib/nabu/ops/proof_cadence"
    sentinel = Nabu::FixtureSentinel.new
    sources = args[:source] ? [args[:source]] : sentinel.sources
    results = sources.map { |source| sentinel.check(source) }
    results.each { |result| print_check_report(result) }
    abort "fixtures:check found drift or fetch/adapter-test failures" unless results.all?(&:ok?)

    # The cadence stamp (Nabu::Ops::ProofCadence): only a clean FULL run
    # re-proves the sentinel — a single-source check stamps nothing.
    next if args[:source]

    stamp = Nabu::Ops::ProofCadence.record!(local_dir: Nabu::Config.load.local_dir, proof: "fixtures-check",
                                            detail: "#{results.size} source(s) clean")
    puts "fixtures:check — all #{results.size} source(s) clean; cadence stamped at #{stamp}"
  end

  desc "Re-fetch and OVERWRITE checked-in fixtures for a source (explicit adoption)"
  task :refresh, [:source] do |_task, args|
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"

    source = Nabu::FixtureSentinel.demand_source(args[:source])
    result = Nabu::FixtureSentinel.new.refresh(source)
    puts "[#{result.source}] refreshed: #{result.updated.join(', ')}" unless result.updated.empty?
    puts "[#{result.source}] skipped (not refetchable): #{result.skipped.join(', ')}" unless result.skipped.empty?
    puts result.reminder
  end
end

# Fresh-machine restore drill (P7-2). Fully LOCAL: backs up the live tree to a
# tmp target, restores into a fresh tmp "machine", rebuilds from restored
# canonical, verifies, replays the golden queries, and cross-checks counts —
# proving "restorable from an rsync backup with zero services" without touching
# the live setup (backup is read-only on its sources; all writes go under tmp).
# The orchestrator runs this against the LIVE corpus at acceptance.
# ONE MODE since P77-r12: the backup carries no db/ (owner ruling 2026-08-16),
# so every drill is the pure three-folder restore + full re-derivation — THE
# LAW'S PROOF (P71-8). ops:drill_pure remains as the habitual alias.
namespace :ops do
  desc "THE LAW'S PROOF: back up the three folders, restore into a tmp root, rebuild, verify, assert derivation"
  task :drill do
    run_drill
  end

  desc "Alias of ops:drill (every drill is the pure drill since P77-r12)"
  task drill_pure: :drill
end

# The online db snapshot (Nabu::Ops::DbSnapshot — its class comment holds
# the WAL reasoning and the RESTORE procedure): every db/*.sqlite3 through
# VACUUM INTO, never a file copy. Owner-fired; refuses a missing/non-writable
# or occupied target and an in-progress rebuild.
namespace :db do
  desc "Snapshot every db/*.sqlite3 into TARGET_DIR via VACUUM INTO (online, WAL-safe; " \
       "a CACHE of derived state — restore per Nabu::Ops::DbSnapshot) (db:snapshot[target_dir])"
  task :snapshot, %i[target_dir] do |_t, args|
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    require "nabu/ops/db_snapshot"

    config = Nabu::Config.load
    rebuild_check = lambda do
      ledger = File.file?(config.history_path) ? Nabu::Store.connect(config.history_path, readonly: true) : nil
      Nabu::Ops::DbSnapshot.rebuild_in_progress(ledger: ledger, ps_output: Nabu::Ops::GitHooks.ps_output)
    ensure
      ledger&.disconnect
    end
    Nabu::Ops::DbSnapshot.new(db_dir: config.db_dir, target: args[:target_dir], rebuild_check: rebuild_check).run!
  rescue Nabu::Ops::DbSnapshot::Refused => e
    abort "db:snapshot refused — #{e.message}"
  end

  # The snapshot's restore (Nabu::Ops::DbSnapshot.restore!): drops each
  # replaced db file WITH its -wal/-shm sidecars, then copies the snapshot
  # back. Refuses while a rebuild runs or any process (an MCP server, a
  # sync) holds one of those files open — the holders are named.
  desc "Restore db/*.sqlite3 from a db:snapshot dir (sidecars dropped first; refuses open holders " \
       "and a running rebuild) (db:restore[snapshot_dir])"
  task :restore, %i[snapshot_dir] do |_t, args|
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    require "nabu/ops/db_snapshot"
    require "nabu/ops/rebuild_preflight"

    config = Nabu::Config.load
    rebuild_check = lambda do
      ledger = File.file?(config.history_path) ? Nabu::Store.connect(config.history_path, readonly: true) : nil
      Nabu::Ops::DbSnapshot.rebuild_in_progress(ledger: ledger, ps_output: Nabu::Ops::GitHooks.ps_output)
    ensure
      ledger&.disconnect
    end
    Nabu::Ops::DbSnapshot.restore!(source: args[:snapshot_dir], db_dir: config.db_dir, rebuild_check: rebuild_check)
  rescue Nabu::Ops::DbSnapshot::Refused => e
    abort "db:restore refused — #{e.message}"
  end
end

# The full rebuild's before/after pair around the owner-fired `nabu rebuild`
# (runbook: docs/ops.md "The full rebuild — census, rebuild, verify").
# rebuild:census captures the BEFORE picture (Nabu::Ops::RebuildCensus — O(1)
# reads, one JSON file under local/rebuild/); rebuild:verify is the ONE
# read-only AFTER command (Nabu::Ops::RebuildVerify): every check a labeled
# PASS/WARN/FAIL/SKIP line, heavy checks announced with their cost first,
# exit 1 on any FAIL. QUICK=1 skips the heavy checks (integrity, inspect);
# FULL_INTEGRITY=1 runs integrity_check instead of quick_check; SAMPLE/SEED
# size the aggregates recount.
namespace :rebuild do
  desc "Capture the pre-rebuild census (per-source counts, db file sizes) into local/rebuild/ — before nabu rebuild"
  task :census do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    require "nabu/ops/rebuild_census"

    config = Nabu::Config.load
    abort "rebuild:census — no catalog at #{config.catalog_path}" unless File.file?(config.catalog_path)
    catalog = Nabu::Store.connect(config.catalog_path, readonly: true)
    ledger = (Nabu::Store.connect(config.history_path, readonly: true) if File.file?(config.history_path))
    path, census = Nabu::Ops::RebuildCensus.capture!(catalog: catalog, db_dir: config.db_dir,
                                                     local_dir: config.local_dir, ledger: ledger)
    puts Nabu::Ops::RebuildCensus.summary(census, path)
  rescue Nabu::Ops::RebuildCensus::Refused => e
    abort "rebuild:census refused — #{e.message}"
  ensure
    catalog&.disconnect
    ledger&.disconnect
  end

  desc "Verify the latest full rebuild against its census — one read-only command, PASS/WARN/FAIL/SKIP per " \
       "check, exit 1 on FAIL (QUICK=1 skips the heavy checks; FULL_INTEGRITY=1)"
  task :verify do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    require "nabu/ops/rebuild_verify"

    $stdout.sync = true
    config = Nabu::Config.load
    registry = Nabu::SourceRegistry.load(config.sources_path)
    abort "rebuild:verify — no catalog at #{config.catalog_path}" unless File.file?(config.catalog_path)
    catalog = Nabu::Store.connect(config.catalog_path, readonly: true)
    fulltext = (Nabu::Store.connect_fulltext(config.fulltext_path, readonly: true) if File.file?(config.fulltext_path))
    ledger = (Nabu::Store.connect(config.history_path, readonly: true) if File.file?(config.history_path))
    stamps_plan = -> { Nabu::IncrementalRebuild.new(config: config, registry: registry).plan }
    # Read-only proof that a stamp dirty by code moved since the rebuild's
    # commit is that commit's own (the stamps:rebless_by_diff machinery).
    stamp_proof = Nabu::Ops::StampDiff.new(config: config, registry: registry, catalog: catalog, ledger: ledger)
    report = Nabu::Ops::RebuildVerify.new(
      catalog: catalog, fulltext: fulltext, ledger: ledger, db_dir: config.db_dir, local_dir: config.local_dir,
      cjk_slugs: registry.cjk_slugs, fuzzy_slugs: registry.fuzzy_slugs, stamps_plan: stamps_plan,
      stamp_proof: stamp_proof,
      trickle_dir: File.join(config.local_dir, Nabu::Ops::Trickle::DIRNAME),
      quick: ENV["QUICK"] == "1", full_integrity: ENV["FULL_INTEGRITY"] == "1",
      sample: Integer(ENV.fetch("SAMPLE", "8"), 10), seed: Integer(ENV.fetch("SEED", "1"), 10)
    ).run!
    abort "rebuild:verify FAILED — #{report.count(:fail)} check(s) failed (see above)" if report.failed?
  ensure
    catalog&.disconnect
    fulltext&.disconnect
    ledger&.disconnect
  end

  desc "Name in the ledger what the latest rebuild's replays quarantined, read from its catalogue's journal " \
       "(for replays recorded before replays kept their findings; exact counts only; DRY_RUN=1 writes nothing)"
  task :replay_findings do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    require "nabu/ops/replay_findings"

    config = Nabu::Config.load
    abort "rebuild:replay_findings — no catalog at #{config.catalog_path}" unless File.file?(config.catalog_path)
    abort "rebuild:replay_findings — no ledger at #{config.history_path}" unless File.file?(config.history_path)
    catalog = Nabu::Store.connect(config.catalog_path, readonly: true)
    ledger = Nabu::Store.connect(config.history_path)
    dry_run = ENV["DRY_RUN"] == "1"
    report = Nabu::Ops::ReplayFindings.new(ledger: ledger, catalog: catalog).backfill!(dry_run: dry_run)
    verb = dry_run ? "would name" : "named"
    report.recorded.each { |slug, count| puts "#{slug}: #{verb} #{count} quarantined" }
    puts "rebuild:replay_findings — #{verb} the quarantines of #{report.recorded.size} replay(s); " \
         "#{report.skipped.size} replay(s) left alone (their catalogue's journal does not hold their count)"
  ensure
    catalog&.disconnect
    ledger&.disconnect
  end
end

# The text_normalized diet's reclaim pass (Nabu::Store::TextNormalizedDiet
# holds the design): rows stored in full whose search form is text or SQLite's
# lower(text) take the sentinel in place. Owner-fired; dry run first:
#   rake "diet:text_normalized[dry_run]"   — counts + projected bytes, no writes
#   rake "diet:text_normalized"            — the pass (resumes a saved cursor)
# BATCH=<ids per window> overrides the window size.
namespace :diet do
  desc "Slim stored passages.text_normalized to the ''/lower sentinels in place (owner-fired; " \
       "[dry_run] = count + projected bytes only; resumable; space returns at VACUUM/rebuild/db:snapshot)"
  task :text_normalized, %i[mode] do |_t, args|
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    require "nabu/ops/db_snapshot"
    require "nabu/store/text_normalized_diet"

    $stdout.sync = true
    dry_run = args[:mode].to_s == "dry_run"
    abort "diet:text_normalized — unknown mode #{args[:mode].inspect} (use [dry_run] or none)" \
      unless dry_run || args[:mode].to_s.empty?

    config = Nabu::Config.load
    abort "diet:text_normalized — no catalog at #{config.catalog_path}" unless File.file?(config.catalog_path)
    rebuild_check = lambda do
      ledger = File.file?(config.history_path) ? Nabu::Store.connect(config.history_path, readonly: true) : nil
      Nabu::Ops::DbSnapshot.rebuild_in_progress(ledger: ledger, ps_output: Nabu::Ops::GitHooks.ps_output)
    ensure
      ledger&.disconnect
    end
    catalog = Nabu::Store.connect(config.catalog_path)
    batch = Integer(ENV.fetch("BATCH", Nabu::Store::TextNormalizedDiet::BATCH_ROWS))
    Nabu::Store::TextNormalizedDiet.new(catalog: catalog, catalog_path: config.catalog_path, batch_rows: batch,
                                        rebuild_check: rebuild_check).run!(dry_run: dry_run)
  rescue Nabu::Store::TextNormalizedDiet::Refused => e
    abort "diet:text_normalized refused — #{e.message}"
  ensure
    catalog&.disconnect
  end
end

# The drill's harness discipline (P77-r12, after the 2026-08-15 night the
# owner reconstructed from a 724-byte log and 521 GB of leaked tmp):
# - every run logs to its OWN timestamped file under ~/Library/Logs/nabu/
#   (no shell redirect needed — two same-day runs can never clobber each
#   other's evidence again), and both paths print FIRST, before any work;
# - a CRASH (exception, ^C, kill) prints the real error into the log and
#   REMOVES the workspace — aborted runs prove nothing and keep nothing
#   (owner ruling 2026-08-16); the log is the evidence;
# - a COMPLETED failing drill keeps its workspace (report.txt,
#   verify-issues.tsv, the restored machine/ — the P77-r10 autopsy);
#   KEEP_WORKSPACE=1 additionally keeps it on success.
def run_drill
  $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
  require "nabu"
  require "tmpdir"
  require_relative "lib/nabu/ops/proof_cadence"

  log_path = drill_log_path
  File.open(log_path, "w") do |log_file|
    log_file.sync = true
    say = lambda do |message|
      puts message
      log_file.puts message
    end

    config = Nabu::Config.load
    say.call "drill log       → #{log_path}"
    # P77-r14: the drill cleans its own mess — prior workspaces (kept
    # evidence included) are superseded by this run; small evidence
    # files are salvaged beside the logs, the ~290 GB bulk dies.
    Nabu::Ops::Drill.sweep_prior_workspaces!(salvage_root: File.dirname(log_path)).each do |swept|
      say.call "swept prior drill workspace #{swept[:workspace]}" \
               "#{" (evidence → #{swept[:salvaged]})" if swept[:salvaged]}"
    end
    workspace = Dir.mktmpdir("nabu-drill")
    say.call "drill workspace → #{workspace}"
    begin
      report = Nabu::Ops::Drill.new(config: config, workspace: workspace).run
    rescue Nabu::Ops::Drill::Error => e
      # A DESIGNED refusal (space guard, failed backup section): the
      # message is the whole diagnosis — no backtrace, no crash banner.
      say.call "DRILL REFUSED: #{e.message}"
      FileUtils.remove_entry(workspace)
      abort "ops:drill REFUSED — nothing was written; see above"
    rescue StandardError, SignalException => e
      # Log-and-abort, never swallowed: the crash, its cause (Shell errors
      # carry stderr in the message now), and the cleanup are all on record.
      say.call "DRILL CRASHED: #{e.class}: #{e.message}"
      say.call e.backtrace.first(15).join("\n") if e.backtrace
      FileUtils.remove_entry(workspace)
      say.call "workspace removed — an aborted run proves nothing and keeps nothing " \
               "(owner ruling 2026-08-16); this log is the evidence"
      abort "ops:drill CRASHED — see #{log_path}"
    end
    say.call report.render
    if report.ok? && ENV["KEEP_WORKSPACE"].to_s.empty?
      FileUtils.remove_entry(workspace)
    else
      say.call "drill workspace kept at #{workspace} (report.txt · verify-issues.tsv · the restored machine/)"
    end
    abort "ops:drill FAILED — db/ does NOT fully derive from the three folders (see #{log_path})" unless report.ok?

    # The cadence stamp (Nabu::Ops::ProofCadence): a passing drill only.
    stamp = Nabu::Ops::ProofCadence.record!(local_dir: config.local_dir, proof: "ops-drill",
                                            detail: "derivation proven; log #{log_path}")
    say.call "drill cadence stamped at #{stamp}"
  end
end

# One log file per run, timestamped to the second — never `>` over the
# previous run's evidence.
def drill_log_path
  dir = File.expand_path("~/Library/Logs/nabu")
  FileUtils.mkdir_p(dir)
  File.join(dir, "drill-#{Time.now.strftime('%Y-%m-%d_%H%M%S')}.log")
end

# The Han variant-fold table (P37-2). Regenerates lib/nabu/hani.rb from the
# HELD Unihan Variants data — read-only on canonical/, writes ONLY the
# generated lib file. Changing the table changes text_normalized for lzh/och:
# the conventions §9 rebuild-storm caveat applies (P36-1 fingerprints dirty;
# the owner schedules the re-derive). Provenance and the resolution rule live
# on Nabu::Ops::HaniFoldBuilder.
namespace :fold do
  desc "Regenerate lib/nabu/hani.rb from canonical/unihan/Unihan_Variants.txt (or [path])"
  task :hani, [:variants_path] do |_task, args|
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"

    path = args[:variants_path] || File.expand_path("canonical/unihan/Unihan_Variants.txt", __dir__)
    builder = Nabu::Ops::HaniFoldBuilder.new(variants_path: path)
    File.write(File.expand_path("lib/nabu/hani.rb", __dir__), builder.render)
    census = builder.census
    puts "lib/nabu/hani.rb regenerated: #{builder.table.size} pairs " \
         "(Unihan #{census.unihan_version}, file date #{census.unihan_date})"
    puts "refused: #{census.self_ambiguous.size} self-listing, #{census.multi_trad.size} multi-traditional, " \
         "#{census.trad_simp_conflicts.size} trad/simp conflicts, #{census.z_conflicts.size} z-conflicts, " \
         "#{census.cycles} cycle(s); #{census.semantic_lines_excluded} semantic lines excluded"
    puts "NOTE: a changed table changes lzh/och text_normalized — plan the §9 rebuild (owner-scheduled)."
  end

  desc "Regenerate lib/nabu/jpn.rb from Unihan (kJinmeiyoKanji/kJoyoKanji) + KANJIDIC2 variants"
  task :jpn, [:mappings_path, :kanjidic_path] do |_task, args|
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"

    mappings = args[:mappings_path] ||
               File.expand_path("canonical/unihan/Unihan_OtherMappings.txt", __dir__)
    kanjidic = args[:kanjidic_path] ||
               File.expand_path("canonical/edrdg/kanjidic2/kanjidic2.xml.gz", __dir__)
    builder = Nabu::Ops::JpnFoldBuilder.new(mappings_path: mappings, kanjidic_path: kanjidic)
    File.write(File.expand_path("lib/nabu/jpn.rb", __dir__), builder.render)
    census = builder.census
    puts "lib/nabu/jpn.rb regenerated: #{census.reform_pairs} reform 1:1 pairs, #{census.fold_entries} " \
         "fold entries (Unihan #{census.unihan_version}, KANJIDIC2 #{census.kanjidic_version})"
    puts "  lane 1 jinmeiyō: #{census.jinmeiyo_pairs}  lane 2 kanjidic 1:1: #{census.kanjidic_singles}  " \
         "merges: #{census.merges.size} (#{census.merges.values.sum(&:size)} olds)"
    puts "refused: #{census.ambiguous_refused.size} one-to-many ambiguous, " \
         "#{census.jinmeiyo_conflicts.size} jinmeiyō-lane conflicts; " \
         "dropped #{census.nfc_identity_dropped} NFC-identity"
    puts "NOTE: a changed table changes jpn text_normalized — plan the §9 rebuild (owner-scheduled)."
  end

  desc "Regenerate lib/nabu/xct.rb from config/ewts/rules.csv (or [rules_path])"
  task :xct, [:rules_path] do |_task, args|
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"

    path = args[:rules_path] || Nabu::Ops::XctFoldBuilder::RULES_PATH
    builder = Nabu::Ops::XctFoldBuilder.new(rules_path: path)
    File.write(File.expand_path("lib/nabu/xct.rb", __dir__), builder.render)
    puts "lib/nabu/xct.rb regenerated: #{builder.rows.size} rules (sha256 #{builder.rules_sha256[0, 12]})"
    puts "NOTE: a changed table changes xct/bod/otb text_normalized — plan the §9 rebuild (owner-scheduled)."
  end
end

# The Aozora gaiji IDS lane (P39-5). Regenerates config/gaiji/aozora-ids.tsv
# from the HELD, checked-in composition-description census (NOT canonical, NOT
# the catalog — a pure function of a small TSV, so it runs anywhere). Rung 2 of
# the P38-2 display ladder for aozora; full grammar + refusal policy on
# Nabu::Ops::AozoraIdsBuilder.
namespace :gaiji do
  desc "Regenerate config/gaiji/aozora-ids.tsv from config/gaiji/aozora-descriptions.tsv"
  task :aozora_ids, [:census_path] do |_task, args|
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"

    census = args[:census_path] ||
             File.expand_path("config/gaiji/aozora-descriptions.tsv", __dir__)
    builder = Nabu::Ops::AozoraIdsBuilder.new(census_path: census)
    File.write(File.expand_path("config/gaiji/aozora-ids.tsv", __dir__), builder.render)
    c = builder.census
    puts "config/gaiji/aozora-ids.tsv regenerated: #{c.derived} IDS entries from " \
         "#{c.descriptions} composition descriptions"
    pct = (100.0 * c.derived_occurrences / c.composition_occurrences).round(1)
    puts "  derived #{c.derived_occurrences}/#{c.composition_occurrences} composition " \
         "occurrences (#{pct}%)"
    puts "  refused: #{c.refused.map { |cls, n| "#{n} #{cls}" }.join(', ')}"
  end
end

# OWNER-ONLY escape hatch (P39-1): rewrite every derivation stamp against
# current code WITHOUT re-deriving — for fingerprint FORMULA changes only,
# valid ONLY immediately after a verified full rebuild on unchanged
# canonical. Misuse = silent under-derivation (the refusal message and
# Nabu::Ops::StampRebless spell it out; docs/ops.md "Derivation stamps").
namespace :stamps do
  # What the derivation fingerprint digests, and whether a branch touched
  # it (Nabu::Ops::StampTouch): read from git and the fingerprint's own
  # lists in seconds — no canonical tree, no database. `touched` exits 1
  # when a whole-library component (shared core, migration, fold rules,
  # alignment table, index core, the fingerprint's formula) changed since
  # BASE; the dry run (`nabu rebuild --incremental --dry-run`) then prices
  # what moved.
  desc "List every file the derivation fingerprint digests, by component"
  task :digest_files do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    require_relative "lib/nabu/ops/stamp_touch"

    files = Nabu::Ops::StampTouch.new(repo_dir: __dir__).digest_files
    Nabu::Ops::StampTouch::ORDER.each do |component|
      paths = files.fetch(component)
      puts "#{Nabu::Ops::StampTouch.report_mark(component)} #{Nabu::Ops::StampTouch::LABELS.fetch(component)} " \
           "(#{paths.size})"
      paths.each { |path| puts "    #{path}" }
    end
  end

  desc "Which files changed since BASE fall inside the derivation fingerprint (exit 1 on a whole-library one)"
  task :touched, [:base] do |_task, args|
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    require_relative "lib/nabu/ops/stamp_touch"

    base = args[:base].to_s.strip
    abort 'stamps:touched — name the base commit: rake "stamps:touched[BASE]"' if base.empty?
    begin
      report = Nabu::Ops::StampTouch.new(repo_dir: __dir__).touched(base)
    rescue Nabu::Error => e
      abort e.message
    end
    puts Nabu::Ops::StampTouch.render(report)
    exit 1 if report.whole_library?
  end

  desc "Rebless derivation stamps against current code (owner-only; requires attestation)"
  task :rebless, [:attestation] do |_task, args|
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"

    config = Nabu::Config.load
    registry = Nabu::SourceRegistry.load(config.sources_path)
    begin
      Nabu::Ops::StampRebless.new(config: config, registry: registry)
                             .run(attestation: args[:attestation])
    rescue Nabu::Error => e
      abort e.message
    end
  end

  # The BY-PROOF sibling (Nabu::Ops::StampProof): for semantic no-op
  # refactors (pure moves) that dirty every stamp. Each DIRTY source whose
  # drift is code-only re-parses a deterministic stratified sample through
  # current code WITHOUT writing the catalog; byte-identical => that
  # source's stamp is reblessed, any divergence => it stays dirty, named.
  # Never fetches. Its own attestation: canonical unchanged since stamping.
  desc "Rebless dirty stamps proven by a re-parse sample (owner-only; requires attestation[,sample])"
  task :rebless_by_proof, %i[attestation sample] do |_task, args|
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"

    $stdout.sync = true
    config = Nabu::Config.load
    registry = Nabu::SourceRegistry.load(config.sources_path)
    begin
      Nabu::Ops::StampProof.new(config: config, registry: registry)
                           .run(attestation: args[:attestation], sample: args[:sample])
    rescue Nabu::Error => e
      abort e.message
    end
  end

  # The EXACT sibling (Nabu::Ops::StampDiff): for fingerprint-bookkeeping
  # changes since the last full rebuild. A stamp is rewritten only when the
  # base commit's own code reproduces the stored stamp AND the running
  # formula finds every file the source depends on byte-identical at the
  # base and now (and the index code too); everything else stays dirty,
  # named. Parses nothing. Base: the argument, else the code revision the
  # last completed full rebuild recorded. DRY_RUN=1 prints the verdicts and
  # writes nothing; the real run refuses beside any other library writer.
  desc "Rebless stamps whose only drift is the fingerprint formula, proven against the base commit (DRY_RUN=1)"
  task :rebless_by_diff, [:base] do |_task, args|
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"

    $stdout.sync = true
    config = Nabu::Config.load
    registry = Nabu::SourceRegistry.load(config.sources_path)
    begin
      Nabu::Ops::StampDiff.new(config: config, registry: registry)
                          .run(base: args[:base], dry_run: ENV["DRY_RUN"] == "1")
    rescue Nabu::Error => e
      abort e.message
    end
  end
end

# The inspected-object text instrument (Nabu::Ops::InspectTextScrub): live
# passages of one source whose text is a printed Ruby Hash/object, found
# with the conformance invariant's own detector. Read-only, always: the
# default scans (count + samples); SCRUB=1 re-parses the affected documents
# in memory from canonical/ and prints the source-wide resync — there is no
# per-document sync path, and a document that now quarantines keeps its
# held rows until the next FULL rebuild (the loader's quarantine shield).
namespace :scrub do
  desc "Scan a source's live passages for inspect-shaped text; SCRUB=1 diagnoses the resync (read-only)"
  task :inspect_text, [:slug] do |_task, args|
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"

    slug = args[:slug] or abort 'usage: rake "scrub:inspect_text[slug]" (SCRUB=1 to diagnose)'
    config = Nabu::Config.load
    catalog = Nabu::Store.connect(config.catalog_path, readonly: true)
    scrub = ENV["SCRUB"] == "1"
    adapter = nil
    if scrub
      entry = Nabu::SourceRegistry.load(config.sources_path)[slug] or abort "scrub: unknown source #{slug}"
      adapter = entry.build_adapter
    end
    puts Nabu::Ops::InspectTextScrub.new(catalog: catalog, slug: slug, adapter: adapter, scrub: scrub,
                                         workdir: config.source_workdir(slug)).report
  rescue Nabu::Error => e
    abort e.message
  ensure
    catalog&.disconnect
  end
end

# The census of passages of extreme length (Store::PassageLengths): per
# source, then the longest by urn. Read-only; CATALOG=path reads another
# catalogue. One pass over the passages table, about three minutes on the
# full library.
namespace :passages do
  desc "Census of live passages of [threshold] characters or more (default 100,000): per source, longest (read-only)"
  task :lengths, [:threshold] do |_task, args|
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"

    threshold = Integer(args[:threshold] || Nabu::Store::PassageLengths::THRESHOLD)
    catalog_path = ENV.fetch("CATALOG") { Nabu::Config.load.catalog_path }
    abort "passages:lengths — no catalog at #{catalog_path}" unless File.file?(catalog_path)

    catalog = Nabu::Store.connect(catalog_path, readonly: true)
    puts Nabu::Ops::PassageLengthCensus.new(catalog: catalog, threshold: threshold).report
  rescue ArgumentError => e
    abort "passages:lengths — #{e.message}"
  ensure
    catalog&.disconnect
  end
end

# The one-time backfill of the edited-file attic rule (architecture §8,
# GitFetch::EditKeeper): every edit the source's clone merged since its last
# commit before SINCE is checked, and the old version of a file whose edit
# dropped a document goes to the attic. Writes canonical/<slug>/.attic only,
# under the source's fetch lock; the document returns at the source's next
# load (`bin/nabu sync <slug> --parse-only`). Idempotent.
namespace :attic do
  desc "Keep in the attic the old version of every file an edit emptied of its document since SINCE (a date)"
  task :keep_edits, %i[slug since] do |_task, args|
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"

    slug = args[:slug] or abort 'usage: rake "attic:keep_edits[slug,YYYY-MM-DD]"'
    since = args[:since] or abort 'usage: rake "attic:keep_edits[slug,YYYY-MM-DD]"'
    config = Nabu::Config.load
    entry = Nabu::SourceRegistry.load(config.sources_path)[slug] or abort "attic: unknown source #{slug}"
    adapter = entry.build_adapter
    abort "attic: #{slug} declares no edit check (Adapter#edit_keeper)" unless adapter.edit_keeper
    kept = Nabu::FetchLock.hold(canonical_dir: config.canonical_dir, slug: slug) do
      adapter.keep_vanished_edits!(config.source_workdir(slug), since: since)
    end
    puts "attic: #{slug}: kept #{kept.size} edited file(s) whose document vanished since #{since}"
    kept.each { |rel| puts "  #{rel}" }
  rescue Nabu::Error => e
    abort e.message
  end
end

# The clarify lane (nabu_clarify's title index) re-derived standalone over
# the live catalog — a STAGE re-derive (the reconcile_stages! path the
# incremental rebuild takes), never a full reindex: it reads only names
# (document titles, sources, headwords, places) and writes only the
# fulltext clarify_* tables, then advances the "clarify" stage stamp.
# Catalog-only reads; minutes on the full library.
namespace :index do
  desc "Re-derive the nabu_clarify title index (fulltext clarify lane) over the live catalog"
  task :clarify do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"

    config = Nabu::Config.load
    catalog = Nabu::Store.connect(config.catalog_path, readonly: true)
    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    summary = Nabu::Store::Indexer.rebuild_clarify!(catalog: catalog, fulltext: fulltext, stamp: true)
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    puts "index:clarify done — #{summary.fetch(:entries)} entries in " \
         "#{Object.new.extend(Nabu::DurationFormat).format_duration(elapsed)}"
  ensure
    catalog&.disconnect
    fulltext&.disconnect
  end

  # The translations lane (`search --translations`): annotation-held
  # translations (Nabu::TranslationKeys' registry sources) re-derived
  # standalone over the live catalog — the same stage re-derive shape as
  # clarify: reads only the registry sources' annotations, writes only
  # the fulltext passages_translations tables, advances the stage stamp.
  desc "Re-derive the annotation-held translations index (search --translations) over the live catalog"
  task :translations do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"

    config = Nabu::Config.load
    catalog = Nabu::Store.connect(config.catalog_path, readonly: true)
    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    summary = Nabu::Store::TranslationIndex.rebuild!(catalog: catalog, fulltext: fulltext, stamp: true)
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    puts "index:translations done — #{summary.fetch(:passages)} passages from " \
         "#{summary.fetch(:sources)} sources in " \
         "#{Object.new.extend(Nabu::DurationFormat).format_duration(elapsed)}"
    fulltext[Nabu::Store::TranslationIndex::SCOPE_TABLE].order(:slug).each do |row|
      puts "  #{row.fetch(:slug)}: #{row.fetch(:passages)}"
    end
  ensure
    catalog&.disconnect
    fulltext&.disconnect
  end

  # The form-keyed index on the lemma surface-form table
  # (Query::LemmaFormIndex) behind `nabu lemma FORM` / `search
  # --lemma`'s "a form of" answer (Query::FormOf). A rebuild builds it with
  # the table; this adds it to a fulltext file built before it, in one
  # sorted pass over the table. Idempotent: a present index is kept.
  desc "Add the form-keyed index to the lemma surface-form table (lemma tulit → fero) if absent"
  task :lemma_form_index do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"

    config = Nabu::Config.load
    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    state = Nabu::Query::LemmaFormIndex.ensure!(fulltext)
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    puts "index:lemma_form_index done — #{state} " \
         "(#{Object.new.extend(Nabu::DurationFormat).format_duration(elapsed)})"
  ensure
    fulltext&.disconnect
  end

  # The annotations lane (`search --annotations`): the declared searchable
  # annotation layers (Nabu::AnnotationKeys' sources). With no argument,
  # the index:translations shape — the whole lane re-derived standalone
  # over the live catalog, stage stamp advanced. With slugs
  # (`rake "index:annotations[cantus,korpus16]"`), the targeted builder:
  # each named source's slice derived alone (the lane created if absent),
  # every other slice untouched, the stamp left for a whole-lane pass.
  # Reads only those sources' annotations; writes only the fulltext
  # passages_annotations tables.
  desc "Re-derive the declared annotation layers index (search --annotations); [slug,…] = those sources only"
  task :annotations do |_task, args|
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"

    config = Nabu::Config.load
    catalog = Nabu::Store.connect(config.catalog_path, readonly: true)
    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
    index = Nabu::Store::AnnotationIndex
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    slugs = args.extras
    if slugs.empty?
      summary = index.rebuild!(catalog: catalog, fulltext: fulltext, stamp: true)
      label = "#{summary.fetch(:passages)} passages from #{summary.fetch(:sources)} sources"
    else
      counts = slugs.map { |slug| index.build_source!(catalog: catalog, fulltext: fulltext, slug: slug) }
      label = "#{counts.sum} passages from #{slugs.join(', ')}"
    end
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    puts "index:annotations done — #{label} in " \
         "#{Object.new.extend(Nabu::DurationFormat).format_duration(elapsed)}"
    fulltext[index::SCOPE_TABLE].order(:slug).each do |row|
      puts "  #{row.fetch(:slug)}: #{row.fetch(:passages)}"
    end
  ensure
    catalog&.disconnect
    fulltext&.disconnect
  end

  # The token-gloss lane (`search --gloss WORD` with no query): the
  # upstream token glosses of the Query::TokenGlosses sources re-derived
  # standalone over the live catalog — the index:translations shape:
  # reads only those sources' annotations, writes only the fulltext
  # token_glosses tables, advances the stage stamp.
  desc "Re-derive the token-gloss index (search --gloss WORD across lemmas) over the live catalog"
  task :glosses do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"

    config = Nabu::Config.load
    catalog = Nabu::Store.connect(config.catalog_path, readonly: true)
    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    summary = Nabu::Store::GlossIndex.rebuild!(catalog: catalog, fulltext: fulltext, stamp: true)
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    puts "index:glosses done — #{summary.fetch(:words)} words (#{summary.fetch(:tokens)} tokens) from " \
         "#{summary.fetch(:sources)} sources in " \
         "#{Object.new.extend(Nabu::DurationFormat).format_duration(elapsed)}"
    fulltext[Nabu::Store::GlossIndex::SCOPE_TABLE].order(:slug).each do |row|
      puts "  #{row.fetch(:slug)}: #{row.fetch(:words)} words, #{row.fetch(:tokens)} tokens"
    end
  ensure
    catalog&.disconnect
    fulltext&.disconnect
  end

  # The meaning lane (`define --meaning WORD`, with or without --lang):
  # every live dictionary entry's gloss and leading senses re-derived
  # standalone over the live catalog — reads only the dictionary tables,
  # writes only the fulltext dictionary_meanings tables, advances the
  # stage stamp. Each source commits on its own, so an interrupted run
  # leaves whole sources; re-run it to finish.
  desc "Re-derive the meaning index (define --meaning WORD) over the live catalog"
  task :meaning do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"

    config = Nabu::Config.load
    catalog = Nabu::Store.connect(config.catalog_path, readonly: true)
    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    summary = Nabu::Store::MeaningIndex.rebuild!(catalog: catalog, fulltext: fulltext, stamp: true)
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    puts "index:meaning done — #{summary.fetch(:entries)} entries of #{summary.fetch(:dictionaries)} " \
         "dictionaries from #{summary.fetch(:sources)} sources in " \
         "#{Object.new.extend(Nabu::DurationFormat).format_duration(elapsed)}"
  ensure
    catalog&.disconnect
    fulltext&.disconnect
  end

  # The gloss-lines lane (`search --gloss-lines`): each passage's token
  # glosses as one line (the Query::TokenGlosses sources). With no
  # argument, the index:annotations shape — the whole lane re-derived
  # standalone over the live catalog, stage stamp advanced. With slugs
  # (`rake "index:gloss_lines[bhsa,achemenet]"`), the targeted builder:
  # each named source's slice derived alone (the lane created if absent),
  # every other slice untouched, the stamp left for a whole-lane pass.
  # Reads only those sources' annotations; writes only the fulltext
  # passages_gloss_lines tables.
  desc "Re-derive the token gloss-lines index (search --gloss-lines); [slug,…] = those sources only"
  task :gloss_lines do |_task, args|
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"

    config = Nabu::Config.load
    catalog = Nabu::Store.connect(config.catalog_path, readonly: true)
    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
    index = Nabu::Store::GlossLineIndex
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    clock = Object.new.extend(Nabu::DurationFormat)
    elapsed = -> { clock.format_duration(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) }
    slugs = args.extras
    if slugs.empty?
      summary = index.rebuild!(catalog: catalog, fulltext: fulltext, stamp: true)
      label = "#{summary.fetch(:passages)} passages from #{summary.fetch(:sources)} sources"
    else
      # One progress line per finished source — readable DURING the run.
      counts = slugs.map do |slug|
        index.build_source!(catalog: catalog, fulltext: fulltext, slug: slug)
             .tap { |count| puts "  #{slug}: #{count} passages (#{elapsed.call} elapsed)" }
      end
      label = "#{counts.sum} passages from #{slugs.join(', ')}"
    end
    puts "index:gloss_lines done — #{label} in #{elapsed.call}"
    fulltext[index::SCOPE_TABLE].order(:slug).each do |row|
      puts "  #{row.fetch(:slug)}: #{row.fetch(:passages)}"
    end
  ensure
    catalog&.disconnect
    fulltext&.disconnect
  end
end

# The short handle (owner request 2026-07-22). Same task, same attestation
# guard — the friction lives in the ARGUMENT (a claim you must be able to
# make truthfully), not the task name.
desc "Short alias for stamps:rebless (owner-only; requires attestation)"
task :bless, [:attestation] do |_task, args|
  Rake::Task["stamps:rebless"].invoke(args[:attestation])
end

# Gate rider (P24-0, site/MAINTENANCE.md standing duty): flag drift between
# the canonical/local-source dossier descriptions and the public map
# (docs/library.md; site/library.md is its printed copy, covered
# transitively). Presence/mention check, never verbatim equality — the rule
# is journaled in Nabu::Ops::DossierDrift. Never generates; exit 1 on drift.
namespace :site do
  desc "Gate check: source-dossier descriptions vs docs/library.md, and no site placeholder (exit 1 on either)"
  task :check do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"

    config = Nabu::Config.load
    check = Nabu::Ops::DossierDrift.new(
      shelf_dir: Nabu::SourceShelf.dir(config),
      registry: Nabu::SourceRegistry.load(config.sources_path),
      library_md: File.expand_path("docs/library.md", __dir__),
      site_library_md: File.expand_path("site/library.md", __dir__)
    )
    findings = check.findings
    findings.each { |finding| puts "DRIFT #{finding.slug} — #{finding.message}" }
    # The placeholder scan (the suite's test/site/site_placeholders_test.rb):
    # a half-made page fails the gate.
    placeholders = Nabu::Ops::SitePlaceholders.new(site_dir: File.expand_path("site", __dir__)).findings
    placeholders.each { |f| puts "PLACEHOLDER site/#{f.path}:#{f.line} #{f.reason} — #{f.text[0, 120]}" }
    if findings.empty? && placeholders.empty?
      puts "site:check clean — dossier descriptions and docs/library.md cover each other; no site placeholder"
    else
      abort "site:check found #{findings.size} drift finding(s) and #{placeholders.size} placeholder(s)"
    end
  end

  desc "Regenerate the per-axis site pages (site/axis/*.md + /axis/ index) from the registry + fragments + live counts"
  task :axes do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    require "date"

    config = Nabu::Config.load
    # The catalog is read READ-ONLY for the holdings numbers; NABU_AXES_CATALOG
    # points the generator at another checkout's live db (a worktree run wants
    # the main checkout's synced catalog for honest, dated counts).
    catalog_path = ENV.fetch("NABU_AXES_CATALOG", config.catalog_path)
    generator = Nabu::Ops::AxisPages.new(
      registry: Nabu::SourceRegistry.load(config.sources_path),
      fragments_path: File.expand_path("site/axis/_fragments.yml", __dir__),
      output_dir: File.expand_path("site/axis", __dir__),
      catalog_path: catalog_path,
      # The lemma shelf's holdings live in fulltext (P105-5a) — the
      # sibling file beside whichever catalog is being read.
      fulltext_path: File.join(File.dirname(catalog_path), Nabu::Config::FULLTEXT_DB_FILENAME),
      as_of: Date.today,
      # A feature module's holdings cell states its declared function: phrase.
      module_functions: Nabu::Ops::ModuleFunctions.load(config.sources_path),
      # The hand-written walk-throughs, one include per desk; read, never written.
      examples_dir: File.expand_path("site/_includes/desk_examples", __dir__)
    )
    results = generator.generate!
    counts = File.exist?(catalog_path) ? "live catalog #{catalog_path}" : "no catalog (holdings say so)"
    puts "site:axes wrote #{results.size} pages (#{results.size - 1} desks + index) — #{counts}"
  end

  desc "Serve the site for staged-change review (port 4747; PORT=n overrides — 4000 stays with siblings)"
  task :preview do
    port = ENV.fetch("PORT", "4747")
    puts "site:preview → http://127.0.0.1:#{port}/nabu/  (Ctrl-C stops)"
    # No livereload: its default port (35729) is another cross-project
    # collision on a box that previews sibling sites (nabu-edubba).
    site_dir = File.expand_path("site", __dir__)
    # The site has its OWN Gemfile + vendor/bundle (no .bundle/config on
    # disk); shed the root bundle's env or `bundle exec` resolves against
    # the root Gemfile (no jekyll there), and point BUNDLE_PATH at the
    # vendored gems explicitly.
    env = {
      "BUNDLE_GEMFILE" => File.join(site_dir, "Gemfile"),
      "BUNDLE_PATH" => File.join(site_dir, "vendor", "bundle")
    }
    exec(env, "bundle", "exec", "jekyll", "serve",
         "--port", port, "--host", "127.0.0.1",
         chdir: site_dir)
  end
end

# Gate rider (P35-6, dev-loop §6b rule 3): every era-bound literal in
# query/render/fetch code carries its `# census: <n>, <date>[, basis]` or
# `# const: <reason>` justification. PRESENCE check only (staleness is the
# gate reviewer's re-diff duty); also enforced inside the suite
# (test/ops/census_check_test.rb), so `rake test` catches an unstamped
# literal the day it lands. Exit 1 lists the misses.
namespace :census do
  desc "Gate check: era-bound literals carry # census:/# const: markers (miss = exit 1)"
  task :check do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"

    findings = Nabu::Ops::CensusCheck.new(root: __dir__).findings
    findings.each { |f| puts "UNSTAMPED #{f.path}:#{f.line} #{f.constant} — #{f.message}" }
    if findings.empty?
      puts "census:check clean — every era-bound literal carries its census/const marker"
    else
      abort "census:check found #{findings.size} unstamped era-bound literal(s)"
    end
  end

  desc "Read-only: each held Wikisource source's pages against its own census in canonical/ (short = exit 1)"
  task :wikisource do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"

    config = Nabu::Config.load
    slugs = Nabu::SourceRegistry.load(config.sources_path).each_source.select do |entry|
      klass = Object.const_get(entry.adapter_class_name)
      klass.name.include?("Wikisource") ||
        (klass.const_defined?(:API_URL) && klass::API_URL.to_s.include?("wikisource.org"))
    rescue NameError
      false
    end.map(&:slug)
    # CANONICAL=/path reads another checkout's canonical/ (a worktree
    # checking the main checkout's held tree).
    canonical = ENV.fetch("CANONICAL", config.canonical_dir)
    registry = Nabu::SourceRegistry.load(config.sources_path)
    bodies = slugs.filter_map do |slug|
      klass = Object.const_get(registry[slug].adapter_class_name)
      [slug, klass::BODY] if klass.const_defined?(:BODY) && klass::BODY.is_a?(Range)
    end.to_h
    rows = Nabu::Ops::WikisourceCensusCheck.new(canonical_dir: canonical, slugs: slugs, bodies: bodies).rows
    rows.each do |row|
      detail = if row.census
                 "#{row.held} page file(s); #{row.census}: #{row.census_count} entr(ies), #{row.missing.size} missing"
               else
                 "#{row.held} page file(s); no census file; largest #{Nabu::Ops::WikisourceCensusCheck::BATCH}-page " \
                   "run #{row.largest_batch_bytes} bytes of wikitext"
               end
      puts "#{row.verdict.to_s.upcase.ljust(9)} #{row.slug}: #{detail}"
      row.missing.first(10).each { |title| puts "    missing: #{title}" }
    end
    short = rows.select { |row| row.verdict == :short }
    abort "census:wikisource: #{short.size} source(s) short: #{short.map(&:slug).join(', ')}" unless short.empty?
  end
end

# The lect: filter timing harness (Nabu::Ops::LectFilterBench): per
# (term, lect) case, the same search with and without the lect filter,
# median wall times printed. Both databases open READONLY (the engine
# refuses writes). Overrides: CATALOG=/path/catalog.sqlite3
# FULLTEXT=/path/fulltext.sqlite3 CASES="rex@lat,λόγος@grc:koi" REPEATS=5
# LIMIT=20 LECTS=/path/nabu-lects (a registry checkout, bare — default:
# the instance's canonical/nabu-lects with its overrides and overlay).
# The working boards' numbering self-check. The boards (.docs/) are
# gitignored LOCAL files: a checkout without them — any public clone, a
# lane worktree — gets an announced skip and exit 0. BOARDS_DIR overrides
# the location (e.g. a worktree checking the main checkout's boards).
# The same task runs the GH watch-list staleness guard
# The post-release directory probe (ops §12 step 8): the Glama listing
# auto-rebuilds from every GitHub release, and a broken rebuild fails on
# THEIR builder where our CI never looks. The probe reads the public
# listing page (released version visible?) and the score badge (grade,
# informational). VERSION=x.y.z overrides the checked-out Nabu::VERSION.
namespace :release do
  desc "Post-release check: the released version is visible on the Glama listing (missing = exit 1)"
  task :glama do
    require_relative "lib/nabu/ops/glama_release_check"
    version = ENV.fetch("VERSION", Nabu::VERSION)
    report = Nabu::Ops::GlamaReleaseCheck.new(version: version).run
    report.findings.each { |finding| puts "STALE  glama listing: #{finding}" }
    abort "release:glama — #{version} not confirmed on the listing" unless report.clean?

    grade = report.grade ? "score #{report.grade}" : "score not evaluated yet (their queue)"
    puts "release:glama — #{version} visible on #{Nabu::Ops::GlamaReleaseCheck::LISTING_URL} · #{grade}"
  end
end

# Software Heritage "save code now" for the whole repo family — ONE
# owner-fired command (direct POSTs are permission-gated in loop
# sessions): asks SWH to archive each repo and prints the snapshot
# SWHIDs already on record (a fresh save's SWHID appears on a LATER
# run — their queue). Rejected saves fail the task.
namespace :outreach do
  desc "Software Heritage save-code-now for arvicco/nabu + sisters; prints recorded SWHIDs"
  task :swh do
    require_relative "lib/nabu/ops/swh_save"
    report = Nabu::Ops::SwhSave.new.run
    report.rows.each do |row|
      swhid = row.snapshot_swhid || "no visit recorded yet (their queue)"
      puts format("  %<repo>-14s save: %<status>-9s %<swhid>s", repo: row.repo, status: row.request_status,
                                                                swhid: swhid)
    end
    report.findings.each { |finding| puts "FINDING  #{finding}" }
    abort "outreach:swh — #{report.findings.size} finding(s)" unless report.clean?

    puts "outreach:swh — #{report.rows.size} repos saved/queued at archive.softwareheritage.org"
  end

  # The channel-surface probe (Nabu::Ops::OutreachProbe): informational,
  # never fails on an unmet expectation — the table IS the product.
  desc "Probe the outreach channel surfaces from .docs/outreach/probes.yml; one delta line per probe. " \
       "Rows (a top-level `probes:` list): {name, kind: http, url, expect: 200|\"substring\"} · " \
       "{name, kind: registry, q, expect?: \"name substring\"} · " \
       "{name, kind: gh_pr|gh_issue, repo: owner/repo, number, expect?: OPEN|MERGED|CLOSED}; " \
       "the previous run's observations live beside it in probes-last.yml (the delta)"
  task :probe do
    require_relative "lib/nabu/ops/outreach_probe"
    dir = ENV.fetch("BOARDS_DIR", File.expand_path(".docs", __dir__))
    report = Nabu::Ops::OutreachProbe.new(boards_dir: dir).run
    if report.skipped
      puts "outreach:probe — no #{Nabu::Ops::OutreachProbe::FILE} under #{dir} (a public clone or a worktree); skipped"
      next
    end
    report.results.each { |result| puts "  #{result.line}" }
    puts "outreach:probe — #{report.results.size} probe(s): #{report.changed} changed, " \
         "#{report.unmet} expectation(s) not met"
  rescue Nabu::Ops::OutreachProbe::ProbeError => e
    abort "outreach:probe — #{e.message}"
  end
end

# Save one message's attachments into the local intake folder
# (Nabu::Ops::MailFetch, JMAP, read-only against the mailbox): the token
# is the settings overlay's email.download_token; one line per file
# (name · bytes · sha256); exit 1 on any failure.
namespace :mail do
  desc "Save a message's attachments into .docs/inbox/ over JMAP (read-only) — " \
       "mail:fetch[EMAIL_ID,FILTER]; FILTER = optional case-insensitive file-name substring"
  task :fetch, %i[email_id filter] do |_t, args|
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu/config"
    require "nabu/ops/mail_fetch"
    fetch = Nabu::Ops::MailFetch
    email_id = args[:email_id].to_s.strip
    abort 'usage: rake "mail:fetch[EMAIL_ID]" or rake "mail:fetch[EMAIL_ID,FILTER]"' if email_id.empty?

    token = fetch.token!(local_dir: Nabu::Config.load.local_dir)
    inbox = File.expand_path(File.join(".docs", "inbox"), __dir__)
    report = fetch.new(token: token, inbox_dir: inbox, log: $stdout).run(email_id, filter: args[:filter])
    abort "mail:fetch — #{report.failures} failure(s) of #{report.outcomes.size}" unless report.ok?

    puts "mail:fetch — #{report.outcomes.size} attachment(s) in #{inbox}"
  rescue Nabu::Ops::MailFetch::Error => e
    abort "mail:fetch — #{e.message}"
  end

  # Attach one local file to a saved draft (Nabu::Ops::MailDraftAttach,
  # JMAP): upload the file, then ONE Email/set creates the draft's copy
  # with the file and destroys the original; the copy is read back and
  # printed. Never sends. The token is the settings overlay's
  # email.drafts_token, else email.download_token (it needs write access
  # to mail; a missing scope is named plainly). Exit 1 on any refusal.
  desc "Attach a local file to a saved draft over JMAP, never sending — " \
       "mail:draft_attach[DRAFT_ID,PATH] (PATH under .docs/artifacts/, at most 20 MB) or " \
       "mail:draft_attach[DRAFT_ID,PATH,anywhere] for a path elsewhere; prints the new draft id, " \
       "recipients, subject and attachments read back from the server"
  task :draft_attach, %i[draft_id path flag] do |_t, args|
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu/config"
    require "nabu/ops/mail_draft_attach"
    attach = Nabu::Ops::MailDraftAttach
    usage = 'usage: rake "mail:draft_attach[DRAFT_ID,PATH]" or rake "mail:draft_attach[DRAFT_ID,PATH,anywhere]"'
    draft_id = args[:draft_id].to_s.strip
    path = args[:path].to_s.strip
    flag = args[:flag].to_s.strip
    abort usage if draft_id.empty? || path.empty? || !["", "anywhere"].include?(flag)

    key, token = attach.token!(local_dir: Nabu::Config.load.local_dir)
    attach.new(token: token, token_key: key, artifacts_dir: File.expand_path(".docs/artifacts", __dir__))
          .run(draft_id, path, allow_outside: flag == "anywhere")
  rescue Nabu::Ops::MailDraftAttach::Error => e
    abort "mail:draft_attach — #{e.message}"
  end
end

# The documented command flows EXECUTED, not proofread
# (Nabu::Ops::DocsVerify; the plan is config/docs_verify.yml): the
# quickstart walkthroughs, the README install block and the MCP
# registration recipes run in a throwaway sandbox (a fresh clone of the
# committed HEAD), one OK/FAIL verdict line per documented claim. The
# default mode is offline (network steps print NET and never run; an
# unroutable proxy guards the rest); `rake "docs:verify[network]"` adds the
# real syncs (the starter shelf: ~690 MB, ten to fifteen minutes).
namespace :docs do
  desc "Run the documented command flows in a fresh-clone sandbox; [network] adds the real syncs"
  task :verify, [:mode] do |_task, args|
    require_relative "lib/nabu/ops/docs_verify"
    mode = args[:mode].to_s == "network" ? :network : :offline
    abort "docs:verify — unknown mode #{args[:mode].inspect} (offline or network)" unless
      [nil, "", "offline", "network"].include?(args[:mode])
    ok = Nabu::Ops::DocsVerify.run_sandboxed(repo: __dir__, mode: mode)
    abort "docs:verify — documented claims failed (verdict lines above)" unless ok
  end
end

# The offline bundle for Windows (Nabu::Ops::WindowsGems): every gem the
# lockfile resolves to on x64-mingw-ucrt plus the lockfile's bundler, as one
# zip, each gem checked against the lockfile's CHECKSUMS. Network (it
# downloads from rubygems.org); standard library only, so CI runs it under
# plain `rake` before any bundle exists. The release workflow attaches the
# zip to each release (.github/workflows/windows-install.yml).
namespace :windows do
  desc "Build the offline gem bundle for Windows (x64-mingw-ucrt) from Gemfile.lock [out path]"
  task :gems, [:out] do |_task, args|
    require_relative "lib/nabu/ops/windows_gems"
    out = args[:out] || Nabu::Ops::WindowsGems::DEFAULT_OUT
    report = Nabu::Ops::WindowsGems.build(lockfile: File.read(File.join(__dir__, "Gemfile.lock")), out: out)
    puts "windows:gems — #{report.entries.size} gems, #{(report.bytes / 1_048_576.0).round(1)} MB → #{report.path}"
    puts "sha256 #{report.sha256}"
  rescue Nabu::Ops::WindowsGems::Error => e
    abort "windows:gems — #{e.message}"
  end
end

# (Nabu::Ops::WatchListCheck): any still-watched row whose checked date is
# over a week old fails the task, named; boards without the section skip.
# And the watch-sweep probe (Nabu::Ops::WatchSweepCheck): the watch list's
# newest checked date older than the open phase's adoption date (the
# loop-state phase's plan header, "ADOPTED <date>") fails, naming each
# watched row checked before the adoption; a closed phase, no plan doc or
# no watch list skips, said in one line.
# And the watch-replies probe (Nabu::Ops::WatchRepliesCheck): every
# still-watched thread's GitHub timeline (one read-only `gh api` call per
# thread) - a comment, pull-request review or close by someone else after
# the row's checked stamp, unanswered by a later post of ours, fails,
# named with its link; an unreadable thread fails; no gh skips.
# And the phase-register freshness probe (Nabu::Ops::PhaseRegisterCheck):
# the register's newest `## P<N>` row must reach the highest phase merged
# on the local main branch (git log, offline); no register file skips.
# And the declared-rule liveness probe (Nabu::Ops::RuleLivenessCheck): a
# lect facet rule whose source holds live documents but which never
# compiled a journal row fails, named; no catalog/journal skips.
# And the standing-proof cadence probe (Nabu::Ops::ProofCadence): ops:drill
# and a full fixtures:check each stamp local/proofs/<proof>.yml on success;
# either unstamped or older than 60 days fails, named; no local/proofs/ skips.
# And the tooling duty probe (Nabu::Ops::ToolingCheck): a current phase
# whose number divides by three must name a tooling packet or a stated
# carries-no-tooling reason, and the newest closed gate must have stamped
# its scenario tally on .docs/tooling/plan.md; no tooling/ dir skips.
# And the incident-register status probe (Nabu::Ops::IncidentRegisterCheck):
# every incident row's (`## <sigil>I-n ·`) bracketed suffix must carry OPEN, CLOSED,
# FIX-STAGED or MITIGATED — a row without one fails, named; no register skips.
# And the backup-age probe (Nabu::Ops::BackupAgeCheck): the nightly
# backup's last verified generation older than 7 days, or the second copy
# (the whole-library export) older than 30, fails, named; a box that keeps
# no backups (no target, no run on record) skips.
# And the embed-staleness probe (Nabu::Ops::EmbedStalenessCheck) —
# INFORMATIONAL, never fails: the newest embed stamp in vectors.sqlite3
# held against the newest source addition (first succeeded ledger run);
# a gap past the threshold prints one NOTE line. No vectors/ledger skips.
# And the acquisition-board shape probe (Nabu::Ops::AcquisitionShapeCheck):
# a segment section dated from the 2026-12-20 rulings on lacking its opening
# tables or its closing basket, or a ladder candidate without its share
# before 1500 and its text quality, fails, named; an older ladder prints
# one NOTE line. No board skips.
# And the run-requests probe (Nabu::Ops::RunRequestsCheck): the register
# file the settings overlay names (boards.run_requests) differing from a
# fresh render (stale or hand-edited) is re-rendered by the check, said in
# one NOTE line (it fails only when the render cannot be written); an
# asked request filed before the gate mark, or an older run record left
# (local/config/run_approvals/, or a card not in format 3) fails, named.
# No register path set skips the register finding, said in one NOTE line.
# And the lect-ladder probe (Nabu::Ops::LectLadders, `rake lects:ladders`):
# a historic stage the outside list names that the registry lacks, on the
# ladder of a language with held text, fails, named; the other missing
# stages print one NOTE line. No registry on the box skips.
namespace :boards do
  desc "Gate check: register 'Next number' headers vs minted numbers + GH watch-list staleness and sweep " \
       "+ phase-register freshness vs merged phases + incident-row status tokens (stale = exit 1)"
  task :check do
    require_relative "lib/nabu/ops/board_check"
    require_relative "lib/nabu/ops/watch_list_check"
    require_relative "lib/nabu/ops/watch_sweep_check"
    require_relative "lib/nabu/ops/phase_register_check"
    require_relative "lib/nabu/ops/acquisition_check"
    require_relative "lib/nabu/ops/acquisition_shape_check"
    require_relative "lib/nabu/ops/queue_groom_check"
    require_relative "lib/nabu/ops/tooling_check"
    require_relative "lib/nabu/ops/source_readiness_check"
    require_relative "lib/nabu/ops/rule_liveness_check"
    require_relative "lib/nabu/ops/incident_register_check"
    require_relative "lib/nabu/ops/decision_register_check"
    require_relative "lib/nabu/ops/proof_cadence"
    dir = ENV.fetch("BOARDS_DIR", File.expand_path(".docs", __dir__))
    report = Nabu::Ops::BoardCheck.new(boards_dir: dir).run
    if report.skipped
      puts "boards:check — no boards at #{dir} (a public clone or a worktree); skipped"
      next
    end
    report.findings.each { |finding| puts "STALE  #{finding.register}: #{finding.message}" }

    watch = Nabu::Ops::WatchListCheck.new(boards_dir: dir).run
    watch.findings.each { |finding| puts "STALE  watch list #{finding}" }

    # The watch list is swept when a phase opens: its newest checked date
    # may be no older than the open phase's adoption date.
    sweep = Nabu::Ops::WatchSweepCheck.new(boards_dir: dir).run
    sweep.findings.each { |finding| puts "STALE  watch sweep #{finding}" }

    # And no reply sits unread: each watched thread's timeline (comments,
    # pull-request reviews, closes) read through gh, held against its row's
    # checked stamp and our own later posts.
    require_relative "lib/nabu/ops/watch_replies_check"
    replies = Nabu::Ops::WatchRepliesCheck.new(boards_dir: dir).run
    replies.findings.each { |finding| puts "STALE  watch replies #{finding}" }

    phases = Nabu::Ops::PhaseRegisterCheck.new(
      register_path: File.join(dir, Nabu::Ops::PhaseRegisterCheck::FILE), repo: __dir__
    ).run
    phases.findings.each { |finding| puts "STALE  phase register #{finding}" }

    incidents = Nabu::Ops::IncidentRegisterCheck.new(
      register_path: File.join(dir, Nabu::Ops::IncidentRegisterCheck::FILE)
    ).run
    incidents.findings.each { |finding| puts "STALE  incident register #{finding}" }

    decisions = Nabu::Ops::DecisionRegisterCheck.new(
      register_path: File.join(dir, Nabu::Ops::DecisionRegisterCheck::FILE)
    ).run
    decisions.findings.each { |finding| puts "STALE  decision register #{finding}" }

    require_relative "lib/nabu/ops/rail_plan"
    require_relative "lib/nabu/ops/run_roster"
    require_relative "lib/nabu/ops/run_approvals"
    # A crawl ledgers a run only when it loads: its roster row and run
    # cards say whether it ran since (state files, no scan).
    rail_config = Nabu::Config.load
    rail_registry = Nabu::SourceRegistry.load(rail_config.sources_path)
    crawl_activity = Nabu::Ops::AcquisitionCheck.crawl_activity(
      rows: Nabu::Ops::RunRoster.new(registry: rail_registry, canonical_dir: rail_config.canonical_dir,
                                     local_dir: rail_config.local_dir).rows,
      cards: Nabu::Ops::RunCards.new(dir: Nabu::Ops::RunCards.dir(rail_config.local_dir)).all
    )
    acquisition = Nabu::Ops::AcquisitionCheck.new(
      boards_dir: dir, adapters_dir: File.expand_path("lib/nabu/adapters", __dir__),
      ledger_path: File.expand_path("local/history.sqlite3", __dir__),
      suspensions: Nabu::Ops::RailPlan.suspensions(rail_registry),
      parkings: Nabu::Ops::RailPlan.parkings(rail_registry), crawl_activity: crawl_activity,
      open_requests: Nabu::Ops::AcquisitionCheck.open_requests(
        Nabu::Ops::RunApprovals.new(dir: Nabu::Ops::RunApprovals.dir(rail_config.local_dir)).all
      )
    ).run
    acquisition.findings.each { |finding| puts "STALE  acquisition #{finding}" }
    acquisition.notes.each { |note| puts "NOTE  acquisition #{note}" }

    shape = Nabu::Ops::AcquisitionShapeCheck.new(boards_dir: dir).run
    shape.findings.each { |finding| puts "STALE  acquisition shape #{finding}" }
    shape.notes.each { |note| puts "NOTE  acquisition shape: #{note}" }

    groom = Nabu::Ops::QueueGroomCheck.new(boards_dir: dir).run
    groom.findings.each { |finding| puts "STALE  #{finding}" }

    tooling = Nabu::Ops::ToolingCheck.new(boards_dir: dir).run
    tooling.findings.each { |finding| puts "STALE  tooling #{finding}" }

    # A crawl suspended by its adapter's own declaration cannot sync: the
    # probe names it in a note with the declared reason instead of failing.
    readiness_registry = Nabu::SourceRegistry.load(File.expand_path("config/sources", __dir__))
    declared_suspension = lambda do |slug|
      entry = readiness_registry[slug]
      entry && Nabu::PacedCrawl.schedules_of(entry.adapter_class).find(&:suspended?)&.suspended
    end
    readiness = Nabu::Ops::SourceReadinessCheck.new(
      sources_path: File.expand_path("config/sources", __dir__),
      ledger_path: File.expand_path("local/history.sqlite3", __dir__),
      suspended: declared_suspension
    ).run
    readiness.findings.each { |finding| puts "STALE  readiness #{finding}" }
    readiness.notes.each { |note| puts "NOTE  readiness #{note}" }

    liveness = Nabu::Ops::RuleLivenessCheck.new(
      rules_paths: [File.expand_path("config/lect_facet_rules.yml", __dir__),
                    File.expand_path("local/config/lect_facet_rules.yml", __dir__)],
      catalog_path: File.expand_path("db/catalog.sqlite3", __dir__),
      journal_path: File.expand_path("db/lects.sqlite3", __dir__)
    ).run
    liveness.findings.each { |finding| puts "STALE  rule liveness #{finding}" }

    # The ladder probe (Nabu::Ops::LectLadders): a stage the outside list
    # names that the registry lacks, on the ladder of a language with held
    # text, is STALE; the rest are one NOTE line (`rake lects:ladders` lists them).
    require_relative "lib/nabu/ops/lect_ladders"
    ladders = Nabu::Ops::LectLadders.for_instance(config: Nabu::Config.load, repo: __dir__)
    ladders&.findings&.each { |row| puts "STALE  lect ladder #{Nabu::Ops::LectLadders.render_row(row, status: false)}" }
    if ladders && !ladders.notes.empty?
      puts "NOTE  lect ladders: #{ladders.notes.size} missing stage(s) on languages without held text " \
           "(rake lects:ladders lists them)"
    end

    cadence = Nabu::Ops::ProofCadence::Check.new(local_dir: File.expand_path("local", __dir__)).run
    cadence.findings.each { |finding| puts "STALE  proof cadence #{finding}" }

    # The backup alarm: each copy's last VERIFIED backup against its
    # threshold (the nightly volume generation; the whole-library export
    # for the second box). Overdue = STALE; within = a NOTE line.
    require_relative "lib/nabu/ops/backup_age_check"
    backup_config = Nabu::Config.load
    backups = Nabu::Ops::BackupAgeCheck.new(ledger_path: backup_config.history_path,
                                            target: backup_config.backup_target,
                                            transfer_target: backup_config.transfer_target).run
    backups.findings.each { |finding| puts "STALE  #{finding}" }
    backups.notes.each { |note| puts "NOTE  #{note}" }

    # Informational (never joins the failures): the vectors' catch-up is an
    # owner-fired run, so a lag is a fact to see, not a gate to fail.
    require_relative "lib/nabu/ops/embed_staleness_check"
    config = Nabu::Config.load
    embed = Nabu::Ops::EmbedStalenessCheck.new(
      vectors_path: config.vectors_path, ledger_path: config.history_path,
      embed_slugs: Nabu::SourceRegistry.load(config.sources_path).embed_slugs
    ).run
    puts "NOTE  embed staleness: #{embed.finding}" unless embed.clean?

    # The run requests: the register is the tool's render, never a hand
    # edit; nothing asked outlives its gate; no record in an older shape.
    require_relative "lib/nabu/ops/run_requests_check"
    requests = Nabu::Ops::RunRequestsCheck.new(local_dir: config.local_dir).run
    requests.findings.each { |finding| puts "STALE  #{finding}" }
    requests.notes.each { |note| puts "NOTE  #{note}" }

    failures = []
    failures << "#{report.findings.size} stale register header(s)" unless report.clean?
    failures << "#{watch.findings.size} stale GH watch row(s)" unless watch.clean?
    failures << "GH watch list not swept since the phase's adoption" unless sweep.clean?
    failures << "#{replies.findings.size} unread GH reply(ies) or unreadable thread(s)" unless replies.clean?
    failures << "phase register behind the merged phases" unless phases.clean?
    failures << "#{incidents.findings.size} status-less incident row(s)" unless incidents.clean?
    failures << "#{decisions.findings.size} parked ruled decision row(s)" unless decisions.clean?
    failures << "#{acquisition.findings.size} acquisition-duty finding(s)" unless acquisition.clean?
    failures << "#{shape.findings.size} acquisition-board shape finding(s)" unless shape.clean?
    failures << "#{groom.findings.size} ungroomed queue row(s)" unless groom.clean?
    failures << "#{tooling.findings.size} tooling-duty finding(s)" unless tooling.clean?
    failures << "#{readiness.findings.size} never-synced source(s)" unless readiness.clean?
    failures << "#{liveness.findings.size} never-compiled lect rule(s)" unless liveness.clean?
    failures << "#{ladders.findings.size} missing ladder stage(s) on held languages" if ladders&.findings&.any?
    failures << "#{cadence.findings.size} overdue standing proof(s)" unless cadence.clean?
    failures << "#{backups.findings.size} overdue backup copy(ies)" unless backups.clean?
    failures << "#{requests.findings.size} run-request finding(s)" unless requests.clean?
    abort "boards:check — #{failures.join(', ')}" unless failures.empty?

    puts "boards:check — #{report.registers.size} register header(s) current: #{report.registers.join(', ')}"
    if watch.skipped
      puts "boards:check — no GH watch list section on the boards; watch check skipped"
    else
      puts "boards:check — #{watch.rows} GH watch row(s) checked within " \
           "#{Nabu::Ops::WatchListCheck::MAX_AGE_DAYS} days"
    end
    if replies.skipped
      puts "boards:check — watch replies probe skipped (#{replies.reason})"
    else
      puts "boards:check — #{replies.threads} watched GH thread(s) read: no reply after its checked stamp unread"
    end
    if sweep.skipped
      puts "boards:check — watch sweep probe skipped (#{sweep.reason})"
    else
      puts "boards:check — GH watch list swept since P#{sweep.phase}'s adoption " \
           "(newest checked #{sweep.newest.iso8601}, adopted #{sweep.adopted.iso8601})"
    end
    if phases.skipped
      puts "boards:check — no #{Nabu::Ops::PhaseRegisterCheck::FILE} on the boards; phase-register probe skipped"
    else
      merged = phases.highest_merged ? "P#{phases.highest_merged}" : "none"
      puts "boards:check — phase register current: newest row P#{phases.newest_row}, highest merged phase #{merged}"
    end
    if incidents.skipped
      puts "boards:check — no #{Nabu::Ops::IncidentRegisterCheck::FILE} on the boards; incident-status probe skipped"
    else
      puts "boards:check — #{incidents.rows} incident row(s) each carry a status token"
    end
    puts "boards:check — acquisition duties current (segment named, rail fresh, roster suspensions match)" if
      acquisition.clean?
    puts "boards:check — acquisition board in its ruled shape (segment parts, ladder columns)" unless shape.skipped
    puts "boards:check — #{groom.summary} (phase-register cross-check clean)" unless groom.skipped
    if tooling.skipped
      puts "boards:check — no tooling board on this box; tooling probe skipped"
    else
      puts "boards:check — tooling duties current (segment named on a third phase, gate tally stamped)"
    end
    puts "boards:check — every registered source has ledger runs (readiness probe clean)" unless readiness.skipped
    if liveness.skipped
      puts "boards:check — no catalog/lect journal/rules on this box; rule-liveness probe skipped"
    else
      puts "boards:check — #{liveness.rules} declared lect rule(s) live (rule-liveness probe clean)"
    end
    if ladders.nil?
      puts "boards:check — no nabu-lects registry on this box; ladder probe skipped"
    else
      puts "boards:check — #{ladders.languages.size} registry language(s): every held ladder whole " \
           "against the outside list (ladder probe clean)"
    end
    if cadence.skipped
      puts "boards:check — no local/#{Nabu::Ops::ProofCadence::DIRNAME}/ on this box; proof-cadence probe skipped"
    else
      stamps = cadence.stamps.map { |proof, date| "#{proof} #{date.iso8601}" }.join(", ")
      puts "boards:check — standing proofs run within #{Nabu::Ops::ProofCadence::MAX_AGE_DAYS} days: #{stamps}"
    end
    if embed.skipped
      puts "boards:check — embed-staleness probe skipped (#{embed.skip_reason})"
    elsif embed.clean?
      puts "boards:check — vectors current: newest embed stamp #{embed.stamp.utc.to_date.iso8601} within " \
           "#{Nabu::Ops::EmbedStalenessCheck::THRESHOLD_DAYS} days of the newest source addition"
    end
  end

  # The owner's open actions from LIVE reads only (Nabu::Ops::DeskReport):
  # the mailbox's drafts (JMAP, read-only, the email.download_token of the
  # settings overlay — never printed), open pull requests on this
  # repository and its sisters (`gh pr list`; a head branch that is a local
  # branch of the sibling checkout is marked), the run requests asked,
  # answered or running, the open decision items, each backup copy's age. Every line
  # carries its read time and source; an unreadable surface prints "not
  # readable" with the reason. No cache. Always exit 0 (a report, never a
  # gate). No boards (a public clone or a worktree) = an announced skip;
  # BOARDS_DIR overrides the location.
  desc "The owner's open actions read live: drafts, open PRs on the repo family, run requests asked or " \
       "running, open decision items, backup age (a report; exit 0)"
  task :desk do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    require "nabu/ops/desk_report"
    require "nabu/ops/mail_drafts"
    dir = ENV.fetch("BOARDS_DIR", File.expand_path(".docs", __dir__))
    config = Nabu::Config.load
    drafts = lambda do
      token = Nabu::Ops::MailFetch.token!(local_dir: config.local_dir)
      Nabu::Ops::MailDrafts.new(token: token).read
    end
    repos = Nabu::Ops::DeskReport::FAMILY.map do |name|
      Nabu::Ops::DeskReport::Repo.new(name: "arvicco/#{name}",
                                      checkout: name == "nabu" ? __dir__ : File.expand_path("../#{name}", __dir__))
    end
    report = Nabu::Ops::DeskReport.new(
      boards_dir: dir, local_dir: config.local_dir, ledger_path: config.history_path,
      backup_target: config.backup_target, repos: repos, drafts: drafts
    ).run
    if report.skipped
      puts "boards:desk — no boards at #{dir} (a public clone or a worktree); skipped"
      next
    end
    report.lines.each { |line| puts line }
    puts "boards:desk — #{report.lines.size} line(s), each read live at the time shown"
  end
end

# The task-scenario set as a gate instrument (Nabu::Ops::ScenarioRun):
# every scenario's read commands run one at a time against the live
# library, held against the scenario's machine-checkable expect: list and
# the latency budgets; the report names every scenario that does not pass
# first, then the tally, the budget breaches and the verdicts that moved
# from the recorded ones.
# The scenario file is untracked working material: SCENARIOS_FILE
# overrides the default path, and an absent file skips. SCENARIOS_OUT (a
# directory, or a file path) writes the dated tally; SCENARIOS_GATE names
# the gate in its board row; SCENARIOS_TIMEOUT sets the per-command kill.
# Scenarios that ask the local front end (curl/lsof at
# http://127.0.0.1:PORT/) run against one `bin/nabu server --port 0
# --no-browser` the task starts for the run and stops at its end.
# A gate, like the test suite: exit 1 when any scenario of the run (or of
# the ids named) does not pass — wrong, cannot be asked, slow, unverified —
# and when the ids named select no scenario at all.
namespace :scenarios do
  desc "Gate instrument: run the task scenarios against the live library and print the tally " \
       "([ids] = scenario ids, commas or spaces; SCENARIOS_IDS / SCENARIOS_FILE / SCENARIOS_OUT / SCENARIOS_GATE)"
  task :run, [:ids] do |_task, args|
    require_relative "lib/nabu/ops/scenario_run"
    $stdout.sync = true
    path = ENV.fetch("SCENARIOS_FILE", File.expand_path(Nabu::Ops::ScenarioRun::DEFAULT_FILE, __dir__))
    # Ids by commas or spaces, in the brackets (rake splits those on
    # commas: every argument is taken) or in SCENARIOS_IDS.
    named = args.to_a.empty? ? ENV.fetch("SCENARIOS_IDS", nil) : args.to_a.join(" ")
    ids = Nabu::Ops::ScenarioRun.parse_ids(named)
    timeout = Float(ENV.fetch("SCENARIOS_TIMEOUT", Nabu::Ops::ScenarioRun::TIMEOUT_S))
    report = Nabu::Ops::ScenarioRun.new(
      path: path, ids: ids, timeout: timeout, progress: ->(line) { puts line },
      runner: Nabu::Ops::ScenarioRun.cli_runner(root: __dir__),
      program_runner: Nabu::Ops::ScenarioRun.program_runner(root: __dir__),
      front_end: Nabu::Ops::ScenarioRun.front_end(root: __dir__)
    ).run
    Nabu::Ops::ScenarioRun.render(report).each { |line| puts line }
    next if report.skipped

    abort Nabu::Ops::ScenarioRun.gate_failure(report) if report.verdicts.empty?

    gate = ENV.fetch("SCENARIOS_GATE", nil)
    puts "board row: #{Nabu::Ops::ScenarioRun.board_row(report, gate: gate)}"
    if (out = ENV.fetch("SCENARIOS_OUT", nil))
      puts "scenarios:run — tally written to #{Nabu::Ops::ScenarioRun.write_tally(report, out: out, gate: gate)}"
    end
    stop = Nabu::Ops::ScenarioRun.gate_failure(report)
    abort stop if stop
  end
end

# The plan census on the live library (Nabu::Ops::PlanLive), for the gate's
# tooling review: every probe of config/plan_budgets.yml run once,
# READ-ONLY (any write is refused before SQLite sees it), every full scan of
# a table the library's own statistics call large reported. Exits non-zero
# on an undeclared one. The suite runs the same probes on the fixture
# library and its four-fold enlargement (test/plan_budgets_test.rb).
namespace :plans do
  desc "Gate instrument: read the reader surfaces' query plans on the live library, read-only " \
       "(PLANS_THRESHOLD = rows at which a table is large)"
  task :live do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    require "nabu/ops/plan_live"
    $stdout.sync = true
    threshold = Integer(ENV.fetch("PLANS_THRESHOLD", Nabu::Ops::PlanLive::THRESHOLD.to_s), 10)
    report = Nabu::Ops::PlanLive.new(config: Nabu::Config.load, budget: Nabu::Ops::PlanBudget.load,
                                     cli: Nabu::CLI, threshold: threshold, progress: ->(line) { puts line }).run
    next if report.clean?

    abort "plans:live: failing — the findings flagged above are not declared in config/plan_budgets.yml"
  end
end

# The coverage table against an outside list (Nabu::Ops::CoverageYardstick):
# the catalog's derived language tables read against ISO 639-3's historical
# languages, read-only. Writes a dated Markdown file (a second run the same
# day overwrites; a previous dated file yields deltas) and prints a summary.
# The ISO table is the pinned copy under local/reference/iso-639-3/ (its
# terms forbid redistributing it from a public repository); ISO_TABLE,
# CATALOG override the paths. No .docs/ and no path given: summary only.
namespace :coverage do
  desc "Coverage table against ISO 639-3's historical languages (read-only; dated file + deltas)"
  task :yardstick, [:out] do |_task, args|
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    require "nabu/ops/coverage_yardstick"

    config = Nabu::Config.load
    catalog_path = ENV.fetch("CATALOG", config.catalog_path)
    abort "coverage:yardstick — no catalog at #{catalog_path}" unless File.file?(catalog_path)

    catalog = Nabu::Store.connect(catalog_path, readonly: true)
    iso_path = ENV.fetch("ISO_TABLE", File.join(config.local_dir, "reference", "iso-639-3", "iso-639-3.tab"))
    yardstick = Nabu::Ops::CoverageYardstick.new(
      catalog: catalog, iso_path: iso_path,
      lects: Nabu::Lects.load_default(config: config, overlay: {}),
      stage_isos: Nabu::Ops::CoverageYardstick.stage_isos(
        File.join(config.canonical_dir, Nabu::Lects::SLUG, Nabu::Lects::LECTS_FILE)
      )
    )
    boards = File.expand_path(".docs", __dir__)
    out = args[:out] || (File.join(boards, "acquisition") if File.directory?(boards))
    if out
      puts yardstick.write(out).summary
    else
      puts yardstick.summary_only
      puts "coverage:yardstick — no .docs/ on this box and no path given; no file written"
    end
  rescue Nabu::Ops::CoverageYardstick::MissingTable => e
    abort "coverage:yardstick — #{e.message}"
  ensure
    catalog&.disconnect
  end

  # The yield record per segment, its printing half (Nabu::Ops::SegmentYield):
  # the acquisition board's yield table read against the catalog's per-source
  # counts — passages and entries per segment and per method. Read-only.
  desc "Passages and entries per acquisition segment and per method, from the board's yield table (read-only)"
  task :yield do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    require "nabu/ops/segment_yield"

    config = Nabu::Config.load
    catalog_path = ENV.fetch("CATALOG", config.catalog_path)
    abort "coverage:yield — no catalog at #{catalog_path}" unless File.file?(catalog_path)

    catalog = Nabu::Store.connect(catalog_path, readonly: true)
    dir = ENV.fetch("BOARDS_DIR", File.expand_path(".docs", __dir__))
    report = Nabu::Ops::SegmentYield.new(boards_dir: dir, catalog: catalog).run
    skipped = "coverage:yield — no yield-record table on the acquisition board at #{dir}; skipped"
    puts report.skipped ? skipped : report.render
  ensure
    catalog&.disconnect
  end
end

# The ladder audit (Nabu::Ops::LectLadders): every language the lect
# registry holds, in any stage, against the historic stages Glottolog's tree
# (pinned extract, config/glottolog/), ISO 639-3's historical class (the
# instance's pinned table) and the declared table (config/lect_ladders.yml)
# name for it. Read-only. A missing stage on the ladder of a language with
# held text is a failure line (the boards:check probe fails on it); the
# rest are notes. Overrides: LECTS=/path/nabu-lects, CATALOG, ISO_TABLE.
# [out] writes the report to a file as well.
namespace :lects do
  desc "Ladder audit: each registry language's historic stages against Glottolog, ISO 639-3 H and the " \
       "declared table ([out] = also write the report to this file; read-only, exit 0)"
  task :ladders, [:out] do |_task, args|
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    require "nabu/ops/lect_ladders"
    report = Nabu::Ops::LectLadders.for_instance(
      config: Nabu::Config.load, repo: __dir__, lects_dir: ENV.fetch("LECTS", nil),
      catalog_path: ENV.fetch("CATALOG", nil), iso_path: ENV.fetch("ISO_TABLE", nil)
    )
    next puts("lects:ladders — no nabu-lects registry on this box; skipped") unless report

    text = Nabu::Ops::LectLadders.render(report)
    puts text
    File.write(args[:out], text) if args[:out]
  end

  # Re-pin the Glottolog extract from a downloaded full languoid table
  # (glottolog_languoid.csv, unzipped from GLOTTOLOG_URL): the extraction
  # rule of LectLadders.extract against the instance's registry. Local read
  # only; the download and the README's version/sha256 lines are the re-pin's
  # other two steps.
  desc "Re-pin config/glottolog/languoids.csv from a full Glottolog languoid table [csv] (local read)"
  task :ladders_pin, [:csv] do |_task, args|
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    require "nabu/ops/lect_ladders"
    abort "lects:ladders_pin — give the unzipped languoid table: rake 'lects:ladders_pin[path]'" unless args[:csv]
    config = Nabu::Config.load
    dir = ENV.fetch("LECTS", File.join(config.canonical_dir, Nabu::Lects::SLUG))
    registry = YAML.safe_load_file(File.join(dir, Nabu::Lects::LECTS_FILE))
    codemap = YAML.safe_load_file(File.join(dir, Nabu::Lects::CODEMAP_FILE))
    iso_path = ENV.fetch("ISO_TABLE", File.join(config.local_dir, "reference", "iso-639-3", "iso-639-3.tab"))
    iso_historical = (Nabu::Ops::LectLadders.iso_historical(iso_path) if File.file?(iso_path))
    rows = Nabu::Ops::LectLadders.extract(tree: Nabu::Ops::LectLadders::Tree.read(args[:csv]),
                                          anchors: registry.fetch("anchors", {}), codemap: codemap.fetch("map", {}),
                                          iso_historical: iso_historical)
    path = File.expand_path(Nabu::Ops::LectLadders::EXTRACT_FILE, __dir__)
    Nabu::Ops::LectLadders.write_extract(rows, path)
    puts "lects:ladders_pin — #{rows.size} languoid(s) written to #{path}"
  end
end

namespace :bench do
  desc "Time the lect: filter's catalog-join path over a catalog (read-only)"
  task :lect_filter do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"

    config = Nabu::Config.load
    catalog = Nabu::Store.connect(ENV.fetch("CATALOG", config.catalog_path), readonly: true)
    fulltext = Nabu::Store.connect_fulltext(ENV.fetch("FULLTEXT", config.fulltext_path), readonly: true)
    lects = (ENV["LECTS"] ? Nabu::Lects.load(ENV["LECTS"]) : Nabu::Lects.load_default(config: config)) or
      abort "bench:lect_filter: nabu-lects module not synced"
    bench = Nabu::Ops::LectFilterBench.new(catalog: catalog, fulltext: fulltext, lects: lects,
                                           repeats: Integer(ENV.fetch("REPEATS", "5")),
                                           limit: Integer(ENV.fetch("LIMIT", "20")))
    cases = Nabu::Ops::LectFilterBench.parse_cases(ENV.fetch("CASES", Nabu::Ops::LectFilterBench::DEFAULT_CASES))
    puts bench.report(bench.run(cases))
  ensure
    catalog&.disconnect
    fulltext&.disconnect
  end

  desc "Parallels recall@K against a held gold set (GOLD=edh-edr|…|census, PRODUCER, K, SAMPLE, SEED; read-only)"
  task :parallels do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"

    bench_class = Nabu::Ops::ParallelsBench
    options = bench_class.options_from_env(ENV)
    config = Nabu::Config.load
    catalog = Nabu::Store.connect(config.catalog_path, readonly: true)
    links = Nabu::Store::LinkLayers.open_readonly(config) or abort "bench:parallels: no links journal on this box"
    bench = bench_class.new(links: links, catalog: catalog)
    if options.gold == "census"
      puts bench_class.render_census(bench.census)
      next
    end

    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path, readonly: true)
    producer = bench_class.producer_for(options, catalog: catalog, fulltext: fulltext, links: links)
    report = bench.run(gold: bench.gold_set(bench_class.recipe(options.gold)), producer: producer,
                       ks: options.ks, sample: options.sample, seed: options.seed)
    puts bench_class.render(report)
    path = options.out || bench_class.default_sidecar(db_dir: config.db_dir, report: report)
    puts "  sidecar: #{bench_class.write_sidecar(report, path)}"
  rescue Nabu::Error => e
    abort e.message
  ensure
    catalog&.disconnect
    fulltext&.disconnect
    links&.disconnect
  end
end

# Print one check result to stdout.
def print_check_report(result)
  puts "[#{result.source}]"
  result.files.each do |f|
    detail = f.detail ? " (#{f.detail})" : ""
    puts "  #{f.status}: #{f.path}#{detail}"
  end
  at = result.adapter_test
  puts "  adapter test: #{adapter_test_label(at)}" if at
  puts "  => #{result.ok? ? 'clean' : 'DRIFT'}"
end

def adapter_test_label(adapter_test)
  return "skipped (#{adapter_test.detail})" unless adapter_test.ran

  adapter_test.passed ? "passed" : "FAILED"
end

task default: :test

# The one-command phase gate (Nabu::Ops::GatePipeline): site:refresh →
# skills:scaffold → test → lint → boards:check → site:check, each step its
# own child rake process whose real exit status decides; the first red step
# stops the run, named with its exit code. One flushed line per step with
# its elapsed seconds. The step tasks stay runnable on their own.
desc "The phase gate in one command: site:refresh, skills:scaffold, test, lint, boards:check, " \
     "site:check (first red stops, exit 1)"
task :gate do
  require_relative "lib/nabu/ops/gate_pipeline"
  gate = Nabu::Ops::GatePipeline
  report = gate.new(runner: gate.rake_runner(rakefile: File.expand_path("Rakefile", __dir__))).run
  abort "gate: RED at #{report.failed_step} (exit #{report.exit_status})" unless report.green?
end

# The single-source-of-truth site data projection (P58 rider): registry +
# live-census facts into site/_data/*.yml, read by the pages through Liquid —
# a new desk or a fresh census lands everywhere by regeneration, never by
# prose-chasing. The drift guard (test/site/site_data_test.rb) fails the
# suite when the committed desks.yml goes stale against the registry.
namespace :site do
  desc "Regenerate site/_data (desks + census) and site/llms.txt from the registries and the live catalog"
  task :data do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"

    config = Nabu::Config.load
    catalog_path = ENV.fetch("NABU_AXES_CATALOG", config.catalog_path)
    fulltext_path = ENV.fetch("NABU_SITE_FULLTEXT", config.fulltext_path)
    abort "site:data needs the live catalog (#{catalog_path})" unless File.exist?(catalog_path)
    abort "site:data needs the fulltext index (#{fulltext_path})" unless File.exist?(fulltext_path)
    # The canonical tree quickstart's disk figures measure (one du walk);
    # a worktree run points NABU_SITE_CANONICAL at the main checkout's.
    canonical_dir = ENV.fetch("NABU_SITE_CANONICAL", config.canonical_dir)
    abort "site:data needs the canonical tree (#{canonical_dir})" unless File.directory?(canonical_dir)

    written = Nabu::Ops::SiteData.new(
      registry: Nabu::SourceRegistry.load(config.sources_path),
      data_dir: File.expand_path("site/_data", __dir__),
      catalog_path: catalog_path, fulltext_path: fulltext_path, canonical_dir: canonical_dir,
      # The desks index's measured sync times read the ledger's stage
      # timings; a worktree run points NABU_SITE_LEDGER at the main checkout's.
      ledger_path: ENV.fetch("NABU_SITE_LEDGER", config.history_path)
    ).generate!
    # llms.txt renders from the SSOT files just written — never typed.
    written << Nabu::Ops::LlmsTxt.write!(site_dir: File.expand_path("site", __dir__))
    puts "site:data wrote #{written.join(', ')}"
  end

  # The /sources/ corpus table: one row per live public source (registry
  # membership) with the hand prose of site/_data/source_notes.yml — a pure
  # projection, no catalog needed (holdings render from sources.yml at
  # build). The suite's drift guard fails until it is re-run.
  desc "Regenerate the /sources/ corpus table (site/_includes/sources_table.md) from the registry + source notes"
  task :sources do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"

    config = Nabu::Config.load
    registry = Nabu::SourceRegistry.load(config.sources_path)
    site_dir = File.expand_path("site", __dir__)
    # The dossier descriptions are projected into tracked site data where
    # the local-source shelf exists (NABU_SITE_SOURCE_SHELF points a
    # worktree run at the main checkout's shelf); a public clone keeps the
    # committed projection.
    # Only the rows no hand note covers are projected: nothing reaches the
    # public tree that the page does not print.
    shelf_dir = ENV.fetch("NABU_SITE_SOURCE_SHELF", Nabu::SourceShelf.dir(config))
    if File.directory?(shelf_dir)
      needed = Nabu::Ops::SourcesTable.load(registry: registry, site_dir: site_dir).from_dossiers
      projection = Nabu::Ops::SourceDescriptions.project(slugs: needed, shelf: Nabu::SourceShelf.new(dir: shelf_dir))
      puts "site:sources wrote #{Nabu::Ops::SourceDescriptions.write!(site_dir, projection.cells)} — " \
           "#{projection.cells.size} dossier descriptions"
      unless projection.refused.empty?
        warn "site:sources: dossiers left unpublished for workflow text (rewrite them): " \
             "#{projection.refused.join('; ')}"
      end
    else
      puts "site:sources: no local-source shelf at #{shelf_dir} — keeping the committed descriptions"
    end
    table = Nabu::Ops::SourcesTable.load(registry: registry, site_dir: site_dir,
                                         module_functions: Nabu::Ops::ModuleFunctions.load(config.sources_path))
    path = table.write!
    puts "site:sources wrote #{path} — #{table.slugs.size} live public sources, " \
         "#{table.from_dossiers.size} described from their dossiers"
    puts "site:sources wrote #{table.write_modules!} — #{table.module_slugs.size} feature modules"
    warn "site:sources: notes for sources not live and public: #{table.orphans.join(', ')}" unless table.orphans.empty?
  end

  desc "The one gate refresh: site:data + site:axes + site:sources"
  task refresh: %i[data axes sources]
end

# The MCP skill pack (docs/mcp.md §8): skills/nabu-<desk>/SKILL.md per
# research desk. scaffold creates a missing desk's skeleton (seed prose
# from this box's source dossiers + the live-verified examples curated in
# site/axis/_mcp.yml) and re-projects every skill's managed
# sources lanes from the registry — prose is never rewritten. check is the
# read-only drift report (the suite's test/skills guard enforces the same).
namespace :skills do
  skill_pack = lambda do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"

    config = Nabu::Config.load
    shelf = Nabu::SourceShelf.new(dir: Nabu::SourceShelf.dir(config))
    dossier = lambda do |slug|
      shelf.load(slug)&.description
    rescue Nabu::SourceDossier::FormatError
      nil
    end
    examples_path = File.expand_path("site/axis/_mcp.yml", __dir__)
    examples = (YAML.safe_load_file(examples_path) || {}).transform_values { |axis| axis["mcp"] }
    Nabu::Ops::SkillPack.new(registry: Nabu::SourceRegistry.load(config.sources_path),
                             skills_dir: File.expand_path("skills", __dir__),
                             dossier: dossier, examples: examples)
  end

  desc "Scaffold missing desk skills + refresh every skill's managed sources block from the registry"
  task :scaffold do
    skill_pack.call.sync!.each do |result|
      puts "#{result.action.to_s.ljust(9)} #{result.path}" unless result.action == :unchanged
    end
  end

  desc "Drift check: desk skills whose managed sources lanes disagree with the registry (stale = exit 1)"
  task :check do
    stale = skill_pack.call.stale
    abort "skills:check: stale — run `rake skills:scaffold`:\n  #{stale.join("\n  ")}" unless stale.empty?
    puts "skills:check: every desk skill matches the registry"
  end
end

# External-tool bootstraps (owner rule 2026-09-03): every tool an
# enrichment lane runs on installs through ONE tracked, idempotent task
# — never a list of shell incantations handed to a human. Network-
# capable, human-initiated only; the suite tests the logic with
# injected shells/downloads (test/tool_bootstrap_test.rb) and never
# runs these. Thin wrappers; all logic in Nabu::ToolBootstrap.
namespace :tools do
  desc "Install the WHOLE semantic-search stack (venv + model + sqlite-vec); idempotent"
  task :embed do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    Nabu::ToolBootstrap.new.embed!
  end

  desc "Install the silver-lemma stack (venv + stanza + models); LANG defaults to la"
  task :stanza, [:lang] do |_task, args|
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    Nabu::ToolBootstrap.new.stanza!(lang: args[:lang] || "la")
  end

  desc "Show the tool board: what is installed, where, and what isn't"
  task :status do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    Nabu::ToolBootstrap.new.print_status
    Nabu::Ops::GitHooks::Installer.new(root: __dir__).status.each do |tool, state|
      puts format("%<tool>-52s %<state>s", tool: tool, state: state)
    end
  end

  # The local git hook pack (conflict markers, the mid-rebuild hold,
  # commit-message attribution/id refusals). Symlinks the tracked
  # script/git-hooks/* into the shared hooks dir — no network, idempotent.
  # Lives beside ToolBootstrap rather than in it: lib/nabu/ops/ sits
  # outside the derivation fingerprint's shared core, so the hook pack
  # never dirties a stamp.
  desc "Install the git hook pack (pre-commit, pre-merge-commit, commit-msg, pre-push symlinks); idempotent"
  task :hooks do
    require_relative "lib/nabu/ops/git_hooks"
    Nabu::Ops::GitHooks::Installer.new(root: __dir__).install!
  end
end

# Lane worktrees run the STRICT suite: link the main checkout's
# local/{fixtures,shelves,config} into this worktree's local/ so the
# StrictSkips gate binds as on the main checkout. Idempotent; a no-op on
# the main checkout. All logic in Nabu::Ops::WorktreePrep.
namespace :worktree do
  desc "Link the main checkout's local/{fixtures,shelves,config} into this worktree; idempotent"
  task :prepare do
    require_relative "lib/nabu/ops/worktree_prep"
    Nabu::Ops::WorktreePrep.new(root: __dir__).prepare!
  end
end

# The standalone corpus-wide builder pass (P104; owner rule 2026-09-26:
# rebuilds are owner-fired INTER-PHASE steps — a phase's builder-side
# changes refresh projections through this task, never via a rebuild).
# The O(1) library accounting (Store::SourceAggregates, migration 054):
# the one-time population of an existing live catalog. Counts are
# recounted from the catalog (one documents scan + one passages-join scan
# — minutes at full-library scale, the migration-019 backfill's price);
# the fulltext columns come from the index file's own finish stamps,
# pending markers and O(1) behind probes (read-only on the index). Every
# later write keeps the table current; `nabu rebuild` re-derives it.
namespace :aggregates do
  desc "Backfill the per-source O(1) accounting table (source_aggregates) from the live catalog + index"
  task :backfill do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"

    config = Nabu::Config.load
    catalog = Nabu::Store.connect(config.catalog_path)
    abort "aggregates:backfill — catalog predates migration 054 (run a sync or rebuild first)" \
      unless Nabu::Store::SourceAggregates.available?(catalog)

    fulltext = (Nabu::Store.connect_fulltext(config.fulltext_path, readonly: true) if File.exist?(config.fulltext_path))
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    rows = Nabu::Store::SourceAggregates.backfill!(catalog: catalog, fulltext: fulltext)
    totals = Nabu::Store::SourceAggregates.rollup(catalog)
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    puts "aggregates:backfill done — #{rows} sources · #{totals.fetch(:documents_count)} documents · " \
         "#{totals.fetch(:passages_count)} passages · #{totals.fetch(:behind_sources)} behind in " \
         "#{Object.new.extend(Nabu::DurationFormat).format_duration(elapsed)}"
  ensure
    catalog&.disconnect
    fulltext&.disconnect
  end

  # The embed census (Nabu::Ops::EmbedCensus): fills the
  # vector_coverage_count column — per source, the live passages holding a
  # vector for the production model. EXPLICIT ONLY: never inside sync or
  # rebuild (vectors.sqlite3 outlives rebuilds; the column reads NULL after
  # one until this runs again). Presence only, no text hashing — an index
  # walk over the vector rows (one catalog urn lookup per 1,000), read-only
  # on the vectors file. The freshness verdict (stale vs fresh) stays with
  # `nabu embed --status`. MODEL=name overrides the model.
  desc "Fill source_aggregates.vector_coverage_count from vectors.sqlite3 (explicit; presence-only census)"
  task :embed_census do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    require "nabu/ops/embed_census"

    $stdout.sync = true
    config = Nabu::Config.load
    abort "aggregates:embed_census — no vectors file at #{config.vectors_path}" unless File.exist?(config.vectors_path)
    catalog = Nabu::Store.connect(config.catalog_path)
    abort "aggregates:embed_census — catalog predates migration 054 (run a sync or rebuild first)" \
      unless Nabu::Store::SourceAggregates.available?(catalog)

    vectors = Nabu::Store.connect(config.vectors_path, readonly: true)
    model = ENV.fetch("MODEL", Nabu::Embed::MODEL)
    puts "aggregates:embed_census — walking #{model} vector rows (one tick per 100,000)"
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    tick = ->(seen) { puts "  … #{seen} vector rows walked" if (seen % 100_000).zero? }
    tally = Nabu::Ops::EmbedCensus.run!(catalog: catalog, vectors: vectors, model: model, progress: tick)
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    rows = Nabu::Store::SourceAggregates.all(catalog)
    slugs = catalog[:sources].select_hash(:id, :slug)
    flagged = Nabu::SourceRegistry.load(config.sources_path).embed_slugs.to_set
    rows.values.sort_by { |row| slugs[row.source_id].to_s }.each do |row|
      slug = slugs[row.source_id]
      next unless flagged.include?(slug) || row.vector_coverage_count.to_i.positive?

      scope = flagged.include?(slug) ? "embed-flagged" : "not flagged"
      puts format("  %<slug>-28s %<covered>10d / %<live>10d live passages (%<scope>s)",
                  slug: slug, covered: row.vector_coverage_count.to_i, live: row.passages_count, scope: scope)
    end
    covered = tally.values.sum
    puts "aggregates:embed_census done — #{covered} live passages embedded across #{tally.size} sources " \
         "(#{flagged.size} embed-flagged) in #{Object.new.extend(Nabu::DurationFormat).format_duration(elapsed)}"
  ensure
    catalog&.disconnect
    vectors&.disconnect
  end
end

namespace :builders do
  # Verbose (Ops::StageGuide — the intro + one green line per stage):
  # `rake builders:refresh[verbose]` or `rake --verbose builders:refresh`.
  desc "Re-project timeline + places + facets + kind axis + lect facets + " \
       "dictionary stats + derge titles + works + lemma rollups + century words over the live catalog " \
       "([verbose] explains each stage)"
  task :refresh, [:verbose] do |_task, args|
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    config = Nabu::Config.load
    catalog = Nabu::Store.connect(File.join(config.db_dir, "catalog.sqlite3")) # adopts the catalog's fold version
    verbose = args[:verbose] == "verbose" || Rake::FileUtilsExt.verbose_flag == true
    narrator = verbose ? Nabu::Ops::StageGuide::Narrator.new(io: $stdout) : nil
    narrator&.intro(:builders_refresh)
    progress = Nabu::ProgressReporter.new(
      on_stage: ->(name, _eta = nil) { puts "  stage: #{name}" },
      on_load_tick: ->(count, _errored) { puts "  … #{count}" if (count % 100_000).zero? },
      on_explain: narrator
    )
    # Each builder's wall time lands in the ledger (stage_timings, kind
    # "builders") so the next refresh is priced from this one.
    ledger = Nabu::Store::Ledger.open!(config.history_path)
    last = Nabu::Store::StageTimings.last(ledger, kind: Nabu::Ops::BuilderRefresh::KIND,
                                                  scope: Nabu::Ops::BuilderRefresh::SCOPE,
                                                  stage: Nabu::Ops::BuilderRefresh::TOTAL)
    puts "  the last refresh took #{Nabu::Eta.format_seconds(last[:seconds])}" if last
    summary = Nabu::Ops::BuilderRefresh.run(catalog: catalog, config: config,
                                            progress: progress, ledger: ledger)
    puts "builders:refresh done — facets #{summary.facets.rows} rows · " \
         "passage facets #{summary.passage_facets.rows} rows · " \
         "entities #{summary.entities&.rows || 'n/a (catalog predates migration 049)'} rows · " \
         "entry facets #{summary.entry_facets.rows} rows · " \
         "lect #{summary.lect_rows} rows · dictionaries #{summary.dictionary_stats} · " \
         "derge titles #{summary.derge_titles.titled} · " \
         "lemma rollup #{summary.lemma_rollups.lemma_rows} rows · " \
         "lemma denominators #{summary.lemma_rollups.denominator_rows} rows · " \
         "language mix #{summary.lemma_rollups.mix_rows} docs"
    Nabu::Store::SameSentenceLinks.report_lines(catalog).each { |line| puts "  same-sentence #{line}" }
    puts "  #{Nabu::Store::WorkRegistry.report_line(summary.works)}"
    puts "  lemma totals #{summary.lemma_totals || 'n/a (no lemma-frequency table)'} rows"
    puts "  #{Nabu::Query::FormTables.summary_line(summary.form_tables)}"
    puts "  #{Nabu::Store::CenturyWords.report_line(summary.century_words)}"
    puts "  #{Nabu::Store::CenturyTermWords.report_line(summary.century_terms)}"
    puts "  #{Nabu::Store::SourceWords.report_line(summary.source_words)}" if summary.source_words
    puts "  #{Nabu::Store::PassageStrata.report_line(summary.passage_strata)}"
    puts "  #{Nabu::Store::SignSearch.report_line(summary.sign_search)}"
    puts "  #{Nabu::Store::FindspotTexts.report_line(summary.findspot_texts)}"
    failures = Nabu::Ops::BuilderRefresh.failures(summary)
    abort "builders:refresh: #{failures.size} stage(s) did not write — #{failures.join('; ')}" if failures.any?
  ensure
    catalog&.disconnect
    ledger&.disconnect
  end

  # The prepared reader tables a load left behind (Ops::BuilderRefresh
  # .behind — passage strata, century terms, tier runs, findspot texts),
  # each refreshed by its own refresh; `[report]` names them and changes
  # nothing. A full rebuild rebuilds them all; this is the one command
  # after syncs, instead of a builder name per table. Timed into the
  # ledger like a builder stage.
  desc "Refresh every prepared reader table a load left behind (passage strata, century words then terms, " \
       "tier runs, findspot texts, form tables; [report] = name them only)"
  task :behind, [:mode] do |_task, args|
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    $stdout.sync = true
    config = Nabu::Config.load
    catalog = Nabu::Store.connect(File.join(config.db_dir, "catalog.sqlite3")) # the house busy timeout
    Nabu::Store.migrate!(catalog) unless args[:mode] == "report"
    behind = Nabu::Ops::BuilderRefresh.behind(catalog: catalog, config: config)
    puts(behind.empty? ? "builders:behind — every prepared reader table is current" : "builders:behind:")
    behind.each { |item| puts "  #{item.table}: #{item.detail}" }
    next if behind.empty? || args[:mode] == "report"

    ledger = Nabu::Store::Ledger.open!(config.history_path)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    refreshed = Nabu::Ops::BuilderRefresh.refresh_behind!(catalog: catalog, behind: behind, config: config,
                                                          fulltext_path: config.fulltext_path)
    refreshed.each { |table, summary| puts "  refreshed #{table}#{' — its builder wrote nothing' if summary.nil?}" }
    Nabu::Store::StageTimings.record!(ledger, kind: Nabu::Ops::BuilderRefresh::KIND,
                                              scope: Nabu::Ops::BuilderRefresh::SCOPE, stage: "behind",
                                              seconds: Process.clock_gettime(Process::CLOCK_MONOTONIC) - started,
                                              rows: refreshed.size)
    terms_left = Nabu::Ops::BuilderRefresh.century_terms_left(catalog)
    puts(if terms_left.empty?
           "  century terms answer for every source"
         else
           "  century terms still read #{terms_left.size} source(s) as changed: #{terms_left.first(8).join(', ')}"
         end)
    left = Nabu::Ops::BuilderRefresh.behind(catalog: catalog, config: config)
    abort "builders:behind: still behind — #{left.map { |item| "#{item.table} (#{item.detail})" }.join('; ')}" if
      left.any?
  ensure
    catalog&.disconnect
    ledger&.disconnect
  end

  # The gold and silver lemma totals alone (Store::LemmaFrequencies
  # totals): one row per language and tier, re-summed from the live index's
  # frequency table, which `vocab`, the language cards and the `list` census
  # read instead of summing that table at each call. No rebuild, no stamp
  # moved; a fulltext without the table answers from the sum as before.
  # Timed into the ledger like a builder stage.
  desc "Re-sum the gold and silver lemma totals per language from the index's frequency table (no rebuild)"
  task :lemma_totals do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    config = Nabu::Config.load
    ledger = Nabu::Store::Ledger.open!(config.history_path)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    rows = Nabu::Ops::BuilderRefresh.lemma_totals!(config.fulltext_path)
    seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    abort "builders:lemma_totals: the index carries no lemma-frequency table" if rows.nil?
    Nabu::Store::StageTimings.record!(ledger, kind: Nabu::Ops::BuilderRefresh::KIND,
                                              scope: Nabu::Ops::BuilderRefresh::SCOPE, stage: "lemma totals",
                                              seconds: seconds, rows: rows)
    puts "builders:lemma_totals — #{rows} language and tier rows in #{seconds.round(1)}s"
  ensure
    ledger&.disconnect
  end

  # The words of the dated library per century alone (Store::CenturyWords):
  # the denominator of `vocab --by-century`'s rate per million, re-derived
  # from the live index's size record and the timeline without the whole
  # builder pass. Applies pending migrations first (072 creates the table).
  # The run is timed into the ledger like a builder stage.
  desc "Re-derive the words per century of the dated library (the denominator of vocab --by-century's per million)"
  task :century_words do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    config = Nabu::Config.load
    catalog = Nabu::Store.connect(File.join(config.db_dir, "catalog.sqlite3")) # adopts the catalog's fold version
    Nabu::Store.migrate!(catalog)
    ledger = Nabu::Store::Ledger.open!(config.history_path)
    last = Nabu::Store::StageTimings.last(ledger, kind: Nabu::Ops::BuilderRefresh::KIND,
                                                  scope: Nabu::Ops::BuilderRefresh::SCOPE, stage: "century words")
    puts "  the last build took #{Nabu::Eta.format_seconds(last[:seconds])}" if last
    summary = Nabu::Store::CenturyWords.rebuild!(catalog: catalog, fulltext_path: config.fulltext_path)
    Nabu::Store::StageTimings.record!(ledger, kind: Nabu::Ops::BuilderRefresh::KIND,
                                              scope: Nabu::Ops::BuilderRefresh::SCOPE, stage: "century words",
                                              seconds: summary.seconds, rows: summary.rows)
    puts Nabu::Store::CenturyWords.report_line(summary)
  ensure
    catalog&.disconnect
    ledger&.disconnect
  end

  # The most frequent terms' diachrony counted ahead alone
  # (Store::CenturyTermWords): what `vocab --by-century` reads for a very
  # frequent word. Applies pending migrations first (074 creates the
  # tables). Run after century words (its stamp names them). Timed into
  # the ledger like a builder stage.
  desc "Count ahead the century-by-century words of the most frequent index terms (vocab --by-century)"
  task :century_terms do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    config = Nabu::Config.load
    catalog = Nabu::Store.connect(File.join(config.db_dir, "catalog.sqlite3")) # adopts the catalog's fold version
    Nabu::Store.migrate!(catalog)
    ledger = Nabu::Store::Ledger.open!(config.history_path)
    last = Nabu::Store::StageTimings.last(ledger, kind: Nabu::Ops::BuilderRefresh::KIND,
                                                  scope: Nabu::Ops::BuilderRefresh::SCOPE, stage: "century terms")
    puts "  the last build took #{Nabu::Eta.format_seconds(last[:seconds])}" if last
    summary = Nabu::Store::CenturyTermWords.rebuild!(catalog: catalog, fulltext_path: config.fulltext_path)
    # A build that could not count leaves the table as it was: no ledger
    # row (it priced nothing) and a failing exit.
    abort Nabu::Store::CenturyTermWords.report_line(summary) if summary.problem
    Nabu::Store::StageTimings.record!(ledger, kind: Nabu::Ops::BuilderRefresh::KIND,
                                              scope: Nabu::Ops::BuilderRefresh::SCOPE, stage: "century terms",
                                              seconds: summary.seconds, rows: summary.rows)
    puts Nabu::Store::CenturyTermWords.report_line(summary)
  ensure
    catalog&.disconnect
    ledger&.disconnect
  end

  # Each source's words per language and the copies the word commands
  # count once, alone (Store::SourceWords): what `freq`, `collocates
  # --words` and `entity` take a language's exact size and their copies
  # from. Reads the index's size record by the tier runs' id ranges (run
  # rake builders:tier_runs first when passages were filed since). Applies
  # pending migrations first (083 creates the tables). Timed into the
  # ledger like a builder stage.
  desc "Count each source's words per language and the copies of one text (freq, collocates --words, entity)"
  task :source_words do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    config = Nabu::Config.load
    catalog = Nabu::Store.connect(File.join(config.db_dir, "catalog.sqlite3")) # adopts the catalog's fold version
    Nabu::Store.migrate!(catalog)
    ledger = Nabu::Store::Ledger.open!(config.history_path)
    last = Nabu::Store::StageTimings.last(ledger, kind: Nabu::Ops::BuilderRefresh::KIND,
                                                  scope: Nabu::Ops::BuilderRefresh::SCOPE, stage: "source words")
    puts "  the last build took #{Nabu::Eta.format_seconds(last[:seconds])}" if last
    summary = Nabu::Store::SourceWords.rebuild!(catalog: catalog, fulltext_path: config.fulltext_path)
    abort Nabu::Store::SourceWords.report_line(summary) if summary.problem
    Nabu::Store::StageTimings.record!(ledger, kind: Nabu::Ops::BuilderRefresh::KIND,
                                              scope: Nabu::Ops::BuilderRefresh::SCOPE, stage: "source words",
                                              seconds: summary.seconds, rows: summary.rows)
    puts Nabu::Store::SourceWords.report_line(summary)
  ensure
    catalog&.disconnect
    ledger&.disconnect
  end

  # The prepared sample strata alone (Store::PassageStrata): what `export
  # passages --stratum` draws from in seconds. Re-reads only the sources
  # whose content changed since the last build (everything when nothing is
  # built yet, or the timeline's dates or the builder's code moved);
  # FULL=1 re-reads everything; WORKERS=n sets the forked readers (default
  # cores − 1, at most 8). Applies pending migrations first (073 creates
  # the tables). Timed into the ledger like a builder stage.
  desc "Re-derive the prepared sample strata (what export passages --stratum draws from)"
  task :passage_strata do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    $stdout.sync = true
    config = Nabu::Config.load
    catalog = Nabu::Store.connect(File.join(config.db_dir, "catalog.sqlite3")) # the house busy timeout
    Nabu::Store.migrate!(catalog)
    ledger = Nabu::Store::Ledger.open!(config.history_path)
    last = Nabu::Store::StageTimings.last(ledger, kind: Nabu::Ops::BuilderRefresh::KIND,
                                                  scope: Nabu::Ops::BuilderRefresh::SCOPE, stage: "passage strata")
    puts "  the last build took #{Nabu::Eta.format_seconds(last[:seconds])}" if last
    progress = lambda do |slug, passages, seconds|
      puts "  #{slug}: #{passages} passages (#{seconds.round(1)}s)" if seconds >= 10
    end
    builder = Nabu::Store::PassageStrata
    workers = ENV.fetch("WORKERS", nil) && Integer(ENV.fetch("WORKERS", nil))
    summary = if ENV["FULL"] == "1"
                builder.rebuild!(catalog: catalog, progress: progress, workers: workers)
              else
                builder.refresh!(catalog: catalog, progress: progress, workers: workers)
              end
    Nabu::Store::StageTimings.record!(ledger, kind: Nabu::Ops::BuilderRefresh::KIND,
                                              scope: Nabu::Ops::BuilderRefresh::SCOPE, stage: "passage strata",
                                              seconds: summary.seconds, rows: summary.passages)
    puts builder.report_line(summary)
    abort "builders:passage_strata: sources left stale — #{summary.unwritten.join(', ')}" if summary.unwritten.any?
  ensure
    catalog&.disconnect
    ledger&.disconnect
  end

  # The sign search index alone (Store::SignSearch): what `nabu char --as
  # component|sense|cantonese|…`, the sign tool and the sign screen read.
  # Counts first and replaces the index in one step, waiting on a locked
  # catalogue; a build that finds nothing to file fails and leaves the
  # index as it was. Applies pending migrations first (076 creates the
  # tables). Timed into the ledger like a builder stage.
  desc "Re-derive the sign search index (signs by component, sense and reading: nabu char --as)"
  task :sign_search do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    $stdout.sync = true
    config = Nabu::Config.load
    catalog = Nabu::Store.connect(File.join(config.db_dir, "catalog.sqlite3")) # the house busy timeout
    Nabu::Store.migrate!(catalog)
    ledger = Nabu::Store::Ledger.open!(config.history_path)
    last = Nabu::Store::StageTimings.last(ledger, kind: Nabu::Ops::BuilderRefresh::KIND,
                                                  scope: Nabu::Ops::BuilderRefresh::SCOPE, stage: "sign search")
    puts "  the last build took #{Nabu::Eta.format_seconds(last[:seconds])}" if last
    summary = Nabu::Store::SignSearch.rebuild!(catalog: catalog, canonical_dir: config.canonical_dir,
                                               fulltext_path: config.fulltext_path)
    abort Nabu::Store::SignSearch.report_line(summary) if summary.problem
    Nabu::Store::StageTimings.record!(ledger, kind: Nabu::Ops::BuilderRefresh::KIND,
                                              scope: Nabu::Ops::BuilderRefresh::SCOPE, stage: "sign search",
                                              seconds: summary.seconds, rows: summary.rows)
    puts Nabu::Store::SignSearch.report_line(summary)
  ensure
    catalog&.disconnect
    ledger&.disconnect
  end

  # Each source's runs of passage ids alone (Store::TierRuns): what the
  # search lanes bound their index reads with to read one tier. Files the
  # passages added since the last build onto it (a whole build when none is
  # usable); FULL=1 builds whole. Applies pending migrations first (077
  # creates the tables). Timed into the ledger like a builder stage.
  desc "Re-derive the tier runs (each source's passage-id runs: search by tier on every lane)"
  task :tier_runs do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    $stdout.sync = true
    config = Nabu::Config.load
    catalog = Nabu::Store.connect(File.join(config.db_dir, "catalog.sqlite3")) # the house busy timeout
    Nabu::Store.migrate!(catalog)
    ledger = Nabu::Store::Ledger.open!(config.history_path)
    last = Nabu::Store::StageTimings.last(ledger, kind: Nabu::Ops::BuilderRefresh::KIND,
                                                  scope: Nabu::Ops::BuilderRefresh::SCOPE, stage: "tier runs")
    puts "  the last build took #{Nabu::Eta.format_seconds(last[:seconds])}" if last
    builder = Nabu::Store::TierRuns
    summary = ENV["FULL"] == "1" ? builder.rebuild!(catalog: catalog) : builder.refresh!(catalog: catalog)
    abort builder.report_line(summary) if summary.nil?
    Nabu::Store::StageTimings.record!(ledger, kind: Nabu::Ops::BuilderRefresh::KIND,
                                              scope: Nabu::Ops::BuilderRefresh::SCOPE, stage: "tier runs",
                                              seconds: summary.seconds, rows: summary.runs)
    puts builder.report_line(summary)
  ensure
    catalog&.disconnect
    ledger&.disconnect
  end

  # The distinct findspot texts of the id-less documents alone
  # (Store::FindspotTexts): what `nabu place NAME`'s unlinked tail reads.
  # Replaces the table in one step, waiting on a locked catalogue. Applies
  # pending migrations first (082 creates the tables). Timed into the
  # ledger like a builder stage.
  desc "Re-derive the findspot texts (the distinct findspots of id-less documents: the place card's unlinked tail)"
  task :findspot_texts do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    $stdout.sync = true
    config = Nabu::Config.load
    catalog = Nabu::Store.connect(File.join(config.db_dir, "catalog.sqlite3")) # the house busy timeout
    Nabu::Store.migrate!(catalog)
    ledger = Nabu::Store::Ledger.open!(config.history_path)
    last = Nabu::Store::StageTimings.last(ledger, kind: Nabu::Ops::BuilderRefresh::KIND,
                                                  scope: Nabu::Ops::BuilderRefresh::SCOPE, stage: "findspot texts")
    puts "  the last build took #{Nabu::Eta.format_seconds(last[:seconds])}" if last
    builder = Nabu::Store::FindspotTexts
    summary = builder.rebuild!(catalog: catalog)
    abort builder.report_line(summary) if summary.nil?
    Nabu::Store::StageTimings.record!(ledger, kind: Nabu::Ops::BuilderRefresh::KIND,
                                              scope: Nabu::Ops::BuilderRefresh::SCOPE, stage: "findspot texts",
                                              seconds: summary.seconds, rows: summary.rows)
    puts builder.report_line(summary)
  ensure
    catalog&.disconnect
    ledger&.disconnect
  end

  # The precompiled form tables behind define's Sanskrit and Latin
  # fallbacks (Query::FormTables) alone — no catalog read, no rebuild:
  # each lane is parsed from its canonical file (nabu-data's form-lemma
  # CSV, the LiLa Turtle dump) into db/form-tables.sqlite3. A fresh lane
  # is kept; [force] rebuilds both.
  desc "Build the precompiled form tables (define's Sanskrit, Latin and Tibetan; the published Greek, " \
       "Old Norse and Old Irish form–lemma tables) from canonical ([force] rebuilds fresh lanes)"
  task :form_tables, [:mode] do |_task, args|
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    config = Nabu::Config.load
    puts "builders:form_tables → #{config.form_tables_path}"
    force = args[:mode] == "force"
    result = Nabu::Query::FormTables.ensure!(path: config.form_tables_path, canonical_dir: config.canonical_dir,
                                             force: force)
    # The published Greek, Old Norse and Old Irish form–lemma tables
    # (Query::PublishedFormLemma) ride the same file and the same task.
    result = result.merge(Nabu::Query::PublishedFormLemma.ensure!(path: config.form_tables_path,
                                                                  canonical_dir: config.canonical_dir, force: force))
    puts "builders:form_tables done — #{Nabu::Query::FormTables.summary_line(result)}"
  end

  # The same-sentence link alone (Store::SameSentenceLinks) with the lemma
  # rollups that read it — the targeted refresh behind the library-wide
  # count-once gold figures, without the whole builder pass. `[report]`
  # prints the standing measure without building.
  desc "Re-derive the same-sentence links + lemma rollups and print the count-once measure ([report] = print only)"
  task :same_sentence, [:mode] do |_task, args|
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    config = Nabu::Config.load
    catalog = Nabu::Store.connect(File.join(config.db_dir, "catalog.sqlite3")) # adopts the catalog's fold version
    unless args[:mode] == "report"
      # Pending migrations only (idempotent): 057 adds the link table and
      # the count-once columns — a table create and two O(1) ADD COLUMNs.
      Nabu::Store.migrate!(catalog)
      # The price first (Ops::SameSentenceRefresh — the ledger's last run
      # of this pass scaled to the lemma index it will read), and the run
      # recorded with that size so the next one is priced.
      ledger = Nabu::Store::Ledger.open!(config.history_path)
      rows = Nabu::Store::LemmaRollup.input_rows(catalog, config.fulltext_path)
      puts "builders:same_sentence #{Nabu::Ops::SameSentenceRefresh.estimate_line(ledger, rows: rows)}"
      # A stage is one statement, the lemma rollup one statement a piece
      # (each piece names itself as it ends): a forked ticker prints each
      # line and ticks every minute inside the longest.
      require "nabu/statement_ticker"
      summary = Nabu::Ops::SameSentenceRefresh.timed(ledger: ledger, rows: rows) do
        built = Nabu::StatementTicker.watch do |ticker|
          Nabu::Store::LemmaRollup.rebuild!(catalog: catalog, fulltext_path: config.fulltext_path,
                                            progress: ticker.method(:stage))
        end
        built if built.links
      end
      abort "builders:same_sentence: the catalog carries no lemma rollups to re-derive" if summary.nil?
      links = summary.links
      puts "same-sentence links: #{links.groups} groups · #{links.linked_sentences} linked sentences · " \
           "#{links.discounted_sentences} copies counted once · #{links.short_groups} short groups · " \
           "#{links.distinct_groups} not one text " \
           "(#{links.seconds.round(1)}s) · lemma rollup #{summary.lemma_rows} rows · " \
           "lemma denominators #{summary.denominator_rows} rows (#{summary.seconds.round(1)}s)"
    end
    lines = Nabu::Store::SameSentenceLinks.report_lines(catalog)
    puts lines.empty? ? "no same-sentence links" : lines
  ensure
    catalog&.disconnect
    ledger&.disconnect
  end

  # The work registry alone (Store::WorkRegistry): re-files every live
  # document under the work its identifiers name, without the whole
  # builder pass. Applies pending migrations first (058 creates the two
  # tables). Prints one timing line.
  desc "Re-derive the work registry (works + work_documents) from the live catalog and config/works.yml"
  task :works do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    config = Nabu::Config.load
    catalog = Nabu::Store.connect(File.join(config.db_dir, "catalog.sqlite3")) # adopts the catalog's fold version
    Nabu::Store.migrate!(catalog)
    puts Nabu::Store::WorkRegistry.report_line(Nabu::Store::WorkRegistry.rebuild!(catalog: catalog))
  ensure
    catalog&.disconnect
  end

  # The kind axis alone (Store::KindBuilder): after a change to
  # config/kind_map.yml or config/kind_classes.yml, re-projects every
  # document's kind without the whole builder pass (whose lemma rollups
  # alone run for about half an hour). About half a minute on the full
  # library. Prints the builder's own summary.
  desc "Re-derive the kind axis (document kinds + kind_stats) from the live catalog and the kind map"
  task :kinds do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    config = Nabu::Config.load
    catalog = Nabu::Store.connect(File.join(config.db_dir, "catalog.sqlite3")) # adopts the catalog's fold version
    Nabu::Store.migrate!(catalog)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    result = Nabu::Store::KindBuilder.rebuild!(catalog: catalog, kinds: Nabu::Kinds.load_default(config: config),
                                               canonical_dir: config.canonical_dir)
    elapsed = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).round(1)
    puts "builders:kinds — #{result.inspect[0, 300]} in #{elapsed}s"
  ensure
    catalog&.disconnect
  end

  # The license-override passage counts alone (Store::SourceStats
  # .fill_override_passages!): fills the column migration 065 adds to
  # source_stats, so the status readers stop walking the overridden
  # documents' passages per call. Applies pending migrations first (065 is
  # an O(1) ADD COLUMN). One grouped read over the live overridden
  # documents, rows written in one transaction; no rebuild, no stamp moved.
  desc "Fill source_stats' license-override passage counts from the live catalog (no rebuild)"
  task :override_passages do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    config = Nabu::Config.load
    catalog = Nabu::Store.connect(File.join(config.db_dir, "catalog.sqlite3")) # adopts the catalog's fold version
    Nabu::Store.migrate!(catalog)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    rows = Nabu::Store::SourceStats.fill_override_passages!(catalog)
    seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    abort "builders:override_passages: the catalog carries no source_stats table" if rows.nil?
    puts "builders:override_passages — #{rows} source rows filled in #{seconds.round(1)}s"
  ensure
    catalog&.disconnect
  end

  # The narrow sibling for documents: one source's document facet slice
  # (Store::FacetBuilder.refresh_source! — the post-sync seam), for a
  # facet_map.yml fields edit over metadata the catalog already holds: a
  # re-parse of unchanged documents skips the catalog lanes, so the new
  # facet would otherwise wait for the whole refresh.
  desc "Re-project ONE source's document facets from the loaded documents (facet_map.yml fields)"
  task :facets, [:slug] do |_task, args|
    abort "usage: rake builders:facets[SLUG]" if args[:slug].to_s.strip.empty?
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    config = Nabu::Config.load
    catalog = Nabu::Store.connect(File.join(config.db_dir, "catalog.sqlite3")) # adopts the catalog's fold version
    rows = Nabu::Store::FacetBuilder.refresh_source!(catalog: catalog, slug: args[:slug],
                                                     facet_map: Nabu::FacetMap.load_default(config: config))
    puts "builders:facets #{args[:slug]} — #{rows.inspect}"
  ensure
    catalog&.disconnect
  end

  # The narrow sibling for passage dates: one registered source's
  # passage-grain date rows (Store::TimelineBuilder::PassageDates
  # .refresh_source! — the post-sync seam), for a lane change over
  # annotations the catalog already holds: a re-parse of unchanged
  # documents skips the catalog lanes. Seconds, where the whole refresh is
  # minutes.
  desc "Re-project ONE source's passage-grain dates from the loaded passages (TimelineBuilder::PassageDates)"
  task :passage_dates, [:slug] do |_task, args|
    abort "usage: rake builders:passage_dates[SLUG]" if args[:slug].to_s.strip.empty?
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    config = Nabu::Config.load
    catalog = Nabu::Store.connect(File.join(config.db_dir, "catalog.sqlite3")) # adopts the catalog's fold version
    rows = Nabu::Store::TimelineBuilder::PassageDates.refresh_source!(catalog: catalog, slug: args[:slug])
    puts "builders:passage_dates #{args[:slug]} — #{rows} passage date rows"
  ensure
    catalog&.disconnect
  end

  # The document-grain twin: one source's catalog-metadata date and place
  # rows (Store::TimelineBuilder::MetadataDates.refresh_source! — the
  # post-sync seam), for a repair-rule change over metadata the catalog
  # already holds. Prints the rows written and any range refused as
  # reversed.
  desc "Re-project ONE source's document dates and places from the loaded metadata (TimelineBuilder::MetadataDates)"
  task :metadata_dates, [:slug] do |_task, args|
    abort "usage: rake builders:metadata_dates[SLUG]" if args[:slug].to_s.strip.empty?
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    config = Nabu::Config.load
    catalog = Nabu::Store.connect(File.join(config.db_dir, "catalog.sqlite3")) # adopts the catalog's fold version
    dates = Nabu::Store::TimelineBuilder::MetadataDates
    rows = Nabu::Store::BuilderWrite.write!(catalog, builder: "timeline") do
      written = dates.refresh_source!(catalog: catalog, slug: args[:slug], canonical_dir: config.canonical_dir)
      Nabu::Store::DateCensus.refresh_sources!(catalog: catalog, slugs: [args[:slug]])
      written
    end
    refused = dates.reversed_refused.fetch(args[:slug], 0)
    puts "builders:metadata_dates #{args[:slug]} — #{rows} axis rows, #{refused} reversed ranges refused"
  ensure
    catalog&.disconnect
  end

  # The narrow sibling: one source's dictionary-entry facet slice
  # (Store::EntryFacetBuilder.refresh_source! — the post-sync seam), for a
  # facet_map.yml entry_fields edit (a keyed rule's derived keys included)
  # that needs no re-parse. Seconds, where the whole refresh is minutes.
  desc "Re-project ONE source's dictionary-entry facets from the loaded entries (facet_map.yml entry_fields)"
  task :entry_facets, [:slug] do |_task, args|
    abort "usage: rake builders:entry_facets[SLUG]" if args[:slug].to_s.strip.empty?
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    config = Nabu::Config.load
    catalog = Nabu::Store.connect(File.join(config.db_dir, "catalog.sqlite3")) # adopts the catalog's fold version
    rows = Nabu::Store::EntryFacetBuilder.refresh_source!(catalog: catalog, slug: args[:slug],
                                                          facet_map: Nabu::FacetMap.load_default(config: config))
    puts "builders:entry_facets #{args[:slug]} — #{rows} entry facet pairs"
  ensure
    catalog&.disconnect
  end
end

# The demo slice (Nabu::DemoBuild): the self-contained, open/attribution-
# only demo library the OCI image bakes in (Dockerfile `demo` target). The
# build runs REAL syncs — network, minutes — and is fired per release on
# this box (it needs the full library; GitHub-hosted CI cannot build it),
# never by the suite (test/demo_build_test.rb injects the runner).
# Knobs: DEMO_OUT (default tmp/demo), DEMO_WORK (default <out>-work, the
# full canonical fetch kept between runs), DEMO_MAX_MB (size ceiling).
namespace :demo do
  desc "Build the demo library slice for the image (REAL syncs, network); DEMO_OUT defaults to tmp/demo"
  task :build do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    registry = Nabu::SourceRegistry.load(File.join(__dir__, "config", "sources"))
    census = Nabu::DemoBuild.from_env(ENV, registry: registry).build!
    puts JSON.pretty_generate(census.except(:files))
  end

  desc "Print the demo plan and run its license guard (no network)"
  task :plan do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    registry = Nabu::SourceRegistry.load(File.join(__dir__, "config", "sources"))
    demo = Nabu::DemoBuild.from_env(ENV, registry: registry)
    demo.guard!.each do |slug|
      puts format("%<slug>-20s %<klass>s", slug: slug, klass: registry[slug].manifest.license_class)
    end
    puts "license guard: clean -> #{demo.out_dir}"
  end

  # The LOCAL half of the image rail (Nabu::Ops::DemoPublish): the slice
  # needs this box's full library, so GitHub-hosted CI never builds the
  # image — this task does, multi-arch, tagged :<server.json version> and
  # :latest, pushed to GHCR. It is SELF-CONTAINED: ghcr auth is probed
  # (and `docker login ghcr.io` run inline if missing), a multi-platform
  # buildx builder is found or created, the push is verified to be a real
  # amd64+arm64 index on BOTH tags, the pushed image is smoked, and both
  # tags must pull ANONYMOUSLY (demo:public) — one command, no setup steps
  # around it. Runs at RELEASE moments only (ops
  # §12 step 7); .github/workflows/demo-release.yml is the normal path.
  # Knobs: DEMO_OUT (the slice, default tmp/demo), DEMO_PLATFORMS
  # (comma list, default linux/amd64,linux/arm64), DEMO_BUILDER (overrides
  # the preflight's builder choice).
  desc "Build + push + verify + smoke + public-check the demo image (self-contained: auth, builder, multi-arch inside)"
  task :publish do
    require_relative "lib/nabu/ops/demo_publish"
    publish = Nabu::Ops::DemoPublish
    slice = File.expand_path(ENV.fetch("DEMO_OUT", "").strip.then { |v| v.empty? ? "tmp/demo" : v }, __dir__)
    platforms = ENV.fetch("DEMO_PLATFORMS", "").split(",").map(&:strip).reject(&:empty?)
    options = { root: __dir__, slice: slice }
    options[:platforms] = platforms unless platforms.empty?
    # The preflight always runs (daemon + auth + builder probes); a
    # DEMO_BUILDER override replaces only its builder CHOICE — before this,
    # the override skipped the whole preflight and a stopped daemon died
    # deep in buildx as a raw shell error.
    builder = publish::Preflight.ensure!
    override = ENV.fetch("DEMO_BUILDER", "").strip
    builder = override unless override.empty?
    options[:builder] = builder if builder
    puts "$ #{publish.publish_argv(**options).join(' ')}"
    publish.publish!(**options)
    publish.verify_pushed!(root: __dir__)
    image = "#{publish::IMAGE}:#{publish.version(root: __dir__)}"
    result = publish::Smoke.run!(image: image, docker_args: ["--pull=always"],
                                 expected_tools: publish::Smoke.declared_tools(root: __dir__))
    # The verify and the smoke both ran under this box's ghcr login; a new
    # package lands PRIVATE, so success is reported only once an
    # anonymous registry read of both tags answers 200 (demo:public).
    publish::PublicPull.check!(root: __dir__, after_push: true)
    puts "pushed, verified, smoked + public #{image} — #{result.server}, #{result.tools.size} tools"
  rescue Nabu::Ops::DemoPublish::NotPublic => e
    abort "demo:publish — #{e.message}"
  end

  # The anonymous-pull proof on its own (Nabu::Ops::DemoPublish::PublicPull):
  # no credentials — an anonymous ghcr.io pull token, then each tag's
  # manifest. Exits 1 naming the package settings page when the package is
  # private. Release rail (ops §12 step 7): `gh release create` only after
  # this passes.
  desc "Prove the demo image's :<version> and :latest pull anonymously (no credentials) — run before gh release create"
  task :public do
    require_relative "lib/nabu/ops/demo_publish"
    Nabu::Ops::DemoPublish::PublicPull.check!(root: __dir__, log: $stdout)
  rescue Nabu::Ops::DemoPublish::NotPublic => e
    abort "demo:public — #{e.message}"
  end

  # The MCP Registry listing as ONE command: installs mcp-publisher if
  # missing (brew), device-flow login, publish server.json. The release
  # workflow's github-oidc publish is the normal path; this is the local
  # fallback for the same act.
  desc "Publish server.json to the MCP Registry (self-contained: install, device-flow login, publish)"
  task :register do
    require "json"
    require_relative "lib/nabu/ops/listing_bundle"
    if Nabu::Ops::ListingBundle.unfilled?(JSON.parse(File.read(File.join(__dir__, "server.json"))))
      abort "demo:register — server.json offers the one-file bundle without its sha256; the listing is " \
            "published by `gh workflow run demo-release.yml -f jobs=registry-publish` (it fills the hash " \
            "from the release asset), or fill it first: script/listing-bundle server.json <the release's .mcpb>"
    end
    sh "command -v mcp-publisher >/dev/null 2>&1 || brew install mcp-publisher"
    sh "mcp-publisher login github"
    sh "mcp-publisher publish ./server.json"
  end

  # The demo eval pack (eval/demo/pack.yml) against a running server —
  # script/demo-eval is the entry point; this task forwards to it.
  # IMAGE (default :latest over docker stdio), MCP_URL (an HTTP-mode
  # server) or MCP_COMMAND (a local stdio server) picks the target; ONLY
  # narrows to comma-separated task ids.
  desc "Run the demo eval pack against a server (IMAGE | MCP_URL | MCP_COMMAND; ONLY=ids)"
  task :eval do
    argv = [RbConfig.ruby, File.join(__dir__, "script", "demo-eval")]
    { "MCP_URL" => "--url", "MCP_COMMAND" => "--command", "IMAGE" => "--image", "ONLY" => "--only" }.each do |var, flag|
      value = ENV.fetch(var, "").strip
      argv += [flag, value] unless value.empty?
    end
    sh(*argv)
  end

  # The MCP stdio smoke on its own (initialize → tools/list → nabu_status).
  # IMAGE defaults to the public :latest; DEMO_SMOKE_ARGS adds docker run
  # flags (e.g. "--memory=512m --pull=always").
  desc "MCP stdio smoke against the demo image (IMAGE, default ghcr.io/arvicco/nabu-ancient-corpora:latest)"
  task :smoke do
    require_relative "lib/nabu/ops/demo_publish"
    smoke = Nabu::Ops::DemoPublish::Smoke
    image = ENV.fetch("IMAGE", "").strip.then { |v| v.empty? ? "#{Nabu::Ops::DemoPublish::IMAGE}:latest" : v }
    result = smoke.run!(image: image, docker_args: ENV.fetch("DEMO_SMOKE_ARGS", "").split)
    puts "ok #{image} — #{result.server}, protocol #{result.protocol}, #{result.tools.size} tools"
  end
end

# The paced-crawl chain (architecture §19): N slices of a source's paced
# lanes through the shared runner — per-slice progress asserted, consecutive
# zero-yield slices stopped at the spec's declared budget, the cone's end
# honored. The sanctioned way to run a standing slice's chain; never a bash
# loop of syncs. Loads only the adapter + engine (no catalog writes beyond
# the crawl's own fetch gateway).
namespace :crawl do
  desc "Run N paced-crawl slices of SOURCE through the chain runner (crawl:chain[slug,n])"
  task :chain, %i[slug n] do |_t, args|
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    require "nabu/paced_crawl_chain"

    slug = args[:slug].to_s.strip
    abort "crawl:chain[slug,n] — name a source slug" if slug.empty?
    slices = Integer(args[:n] || 1)
    config = Nabu::Config.load
    registry = Nabu::SourceRegistry.load(config.sources_path)
    entry = registry[slug] or abort "unknown source: #{slug}"
    adapter = entry.build_adapter
    unless adapter.respond_to?(:paced_crawls)
      abort "#{slug} does not ride the paced-crawl rail (no paced_crawls lanes) — " \
            "use bin/nabu sync #{slug} as usual"
    end
    workdir = File.join(config.canonical_dir, slug)
    progress = ->(line) { $stderr.print(line) }
    adapter.paced_crawls(workdir, progress: progress).each do |name, engine|
      warn "== #{slug} / #{name}: #{slices} slice(s) =="
      summary = Nabu::PacedCrawl::Chain.new(engine: engine, slices: slices).run!
      abort "#{slug}/#{name}: #{summary.stop_reason}" if summary.stalled?
    end
    warn "chain complete — run bin/nabu sync #{slug} to load what the crawl stored"
  end
end

# The acquisition plan's park / re-check conditions as one batch of HTTP
# state checks (Nabu::Ops::AcquisitionProbe — row shape in its class doc):
# the probe list is the gitignored .docs/acquisition/probes.yml (absent =
# announced skip; ACQUISITION_PROBES=path overrides). One request per row,
# short timeout, no retries, ≤3 redirects; then the held-vs-searchable line
# from the live dbs, read-only. Network; informational (never exits 1 on a
# CHANGED row).
namespace :acquisition do
  desc "Probe the acquisition plan's park/re-check URLs (.docs/acquisition/probes.yml rows: " \
       "name, url, expect = status code | any | body substring, note, timeout = optional seconds) " \
       "+ the held-vs-searchable delta"
  task :probe do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    require "nabu/ops/acquisition_probe"

    path = ENV.fetch("ACQUISITION_PROBES", File.expand_path(".docs/acquisition/probes.yml", __dir__))
    if File.file?(path)
      Nabu::Ops::AcquisitionProbe.new(rows: Nabu::Ops::AcquisitionProbe.load(path)).run
    else
      puts "acquisition:probe — no probe list at #{path} (a public clone or a worktree); probes skipped"
    end
    config = Nabu::Config.load
    puts Nabu::Ops::AcquisitionProbe.searchable_delta(catalog_path: config.catalog_path,
                                                      fulltext_path: config.fulltext_path)
  rescue Nabu::Ops::AcquisitionProbe::Invalid => e
    abort "acquisition:probe — #{e.message}"
  end
end

# The phase's paced-crawl plan, generated from the adapters' own Schedule
# declarations and the ledger's measured slice times (Nabu::Ops::RailPlan;
# the 2026-11-13 hand-assembled chain over-run). Parallel lanes, one per
# source; slices_per_phase is a cap; no budget = the caps-only view. The
# `lane <slug> step N: <command>` lines are the machine-consumable plan;
# each step is rail:step (the yield-guarded sync), and sources the crawl
# ledger marks exhausted, or whose Schedule declares `suspended:`, are
# skipped (listed, the suspension with its reason).
namespace :rail do
  desc "Print the phase's paced-crawl plan as parallel lanes (rail:plan[budget_minutes], budget optional)"
  task :plan, %i[budget] do |_t, args|
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    require "nabu/ops/rail_plan"

    config = Nabu::Config.load
    registry = Nabu::SourceRegistry.load(config.sources_path)
    budget = args[:budget].to_s.strip
    ledger = File.file?(config.history_path) ? Nabu::Store.connect(config.history_path, readonly: true) : nil
    begin
      plan = Nabu::Ops::RailPlan.new(registry: registry, ledger: ledger, canonical_dir: config.canonical_dir,
                                     budget_minutes: budget.empty? ? nil : Float(budget)).plan
      print Nabu::Ops::RailPlan.render(plan)
    ensure
      ledger&.disconnect
    end
  end

  # One plan step (Nabu::Ops::RailStep): `bin/nabu sync SLUG` between two
  # offline diagnoses of the source's paced lanes. Exit 3 = the lane stops
  # (zero yield, or the cone is exhausted), so the plan's && chain breaks.
  desc "Run one yield-guarded rail step: sync SOURCE, stop the lane (exit 3) on zero yield (rail:step[slug])"
  task :step, %i[slug] do |_t, args|
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    require "nabu/ops/rail_step"

    slug = args[:slug].to_s.strip
    abort "rail:step[slug] — name a source slug" if slug.empty?
    config = Nabu::Config.load
    registry = Nabu::SourceRegistry.load(config.sources_path)
    entry = registry[slug] or abort "unknown source: #{slug}"
    adapter = entry.build_adapter
    abort "#{slug} does not ride the paced-crawl rail (no paced_crawls lanes)" unless adapter.respond_to?(:paced_crawls)

    engines = adapter.paced_crawls(File.join(config.canonical_dir, slug))
    sync = -> { Nabu::Shell.stream(File.expand_path("bin/nabu", __dir__), "sync", slug) { |line| $stdout.print(line) } }
    verdict = Nabu::Ops::RailStep.new(slug: slug, engines: engines, sync: sync).run!
    puts verdict.line
    exit 3 if verdict.stop?
  end
end

# The trickle runner (Nabu::Ops::Trickle, architecture §19): an owner-fired
# standing crawl of one paced-crawl source, detached from any session, its
# slices back to back at the engine's declared pace until the cone ends, a
# declared stop condition, a stop request or a fatal error. It only crawls;
# loading stays with `bin/nabu sync SLUG --parse-only`. State and progress:
# local/trickle/<slug>.{pid,log,stop}. Runbook: docs/manual/trickle-runner.md.
#
# start and stop are thin aliases of the long-run control surface's crawl
# kind (Nabu::Ops::LongRuns — `bin/nabu runs start crawl SLUG` / `runs stop
# ID`): the same runner, checks, files and messages. start IS that start
# (Control#start!: the scope, the starter rule, the crawl's own checks, the
# run card), so no crawl runs off the carded path.
namespace :trickle do
  trickle_setup = lambda do |args, task|
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    require "nabu/ops/long_runs"

    slug = args[:slug].to_s.strip
    abort "trickle:#{task}[slug] — name a source slug" if slug.empty?
    config = Nabu::Config.load
    registry = Nabu::SourceRegistry.load(config.sources_path)
    # The live run cards (local/runs/) the overlap table judges at start.
    control = Nabu::Ops::LongRuns::Control.new(config: config, registry: registry,
                                               cards: Nabu::Ops::LongRuns.cards(config.local_dir))
    [slug, registry, control]
  end

  desc "Detach a standing paced crawl of SOURCE at its declared pace (trickle:start[slug])"
  task :start, %i[slug] do |_t, args|
    slug, _registry, control = trickle_setup.call(args, "start")
    control.start!(kind: "crawl", scope: slug)
  rescue Nabu::Ops::LongRuns::Refused => e
    abort "trickle:start refused — #{e.message}"
  end

  desc "Ask every 20th listed item of SOURCE not yet held (at most 40, at its pace) and parse " \
       "what comes back; print what stops (trickle:sample[slug])"
  task :sample, %i[slug] do |_t, args|
    slug, _registry, control = trickle_setup.call(args, "sample")
    control.sample!(slug)
  rescue Nabu::Ops::LongRuns::Refused => e
    abort "trickle:sample refused — #{e.message}"
  end

  desc "Ask SOURCE's trickle to stop after its current request (trickle:stop[slug]; idempotent)"
  task :stop, %i[slug] do |_t, args|
    slug, _registry, control = trickle_setup.call(args, "stop")
    wait = ENV.fetch("TRICKLE_STOP_WAIT", Nabu::Ops::Trickle::Control::DEFAULT_STOP_WAIT.to_s)
    control.stop_crawl(slug, wait: Float(wait))
  end

  # The roster of every declared paced crawl (Nabu::Ops::RunRoster — the
  # same as `bin/nabu runs roster`): every source whose adapter declares
  # paced crawls, never only the ones with files in local/trickle/ — as
  # the at-a-glance table (`bin/nabu runs roster --detail` the two-line form).
  desc "Table of every declared paced crawl: state, held/remaining, unloaded, approval, last event"
  task :status do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    require "nabu/ops/run_roster"

    config = Nabu::Config.load
    index = Nabu::Ops::RunRoster.index_reader(fulltext_path: config.fulltext_path, catalog_path: config.catalog_path)
    documents = Nabu::Ops::RunRoster.documents_reader(catalog_path: config.catalog_path)
    registry = Nabu::SourceRegistry.load(config.sources_path)
    refreshes = Nabu::Ops::RunRoster.refresh_reader(fulltext_path: config.fulltext_path,
                                                    catalog_path: config.catalog_path, registry: registry)
    roster = Nabu::Ops::RunRoster.new(registry: registry,
                                      canonical_dir: config.canonical_dir, local_dir: config.local_dir,
                                      ledger: Nabu::Ops::LoadBacklog.ledger(config.history_path), index_state: index,
                                      documents: documents, refreshes: refreshes)
    print Nabu::Ops::RunRoster.table(roster.rows, width: Nabu::Ops::RunRoster::Table.width)
    print Nabu::Ops::RunRoster.off_rail_block(roster.off_rail)
    print Nabu::Ops::RunRoster.refresh_block(roster.refreshes)
  end
end

# The reconstruction census (Nabu::Ops::Reconstruction::SourceClass): how
# each registered source's canonical asset would come back with canonical/
# lost and no backup — per-class counts, the attic-flagged sources (upstream
# deletions only a backup holds), and the local/ inventory by role.
namespace :reconstruction do
  desc "Print the reconstruction census: sources per re-acquisition class, attic list, local/ inventory"
  task :census do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    require "nabu/ops/reconstruction/source_class"

    config = Nabu::Config.load
    source_class = Nabu::Ops::Reconstruction::SourceClass
    print source_class.render(source_class.from_config(config).census, local_dir: config.local_dir)
  end

  # The Reconstruction Book (Nabu::Ops::Reconstruction::Book): reads the
  # instance (grants, the canonical/ attic) through Nabu::Config — so run it
  # on the reference instance — and writes docs/reconstruction.md into this
  # checkout. Byte-freshness rides the gate ritual, like site:refresh; the
  # suite guards shape and coverage only.
  desc "Regenerate docs/reconstruction.md (the Reconstruction Book) on the reference instance — a gate step"
  task :book do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "nabu"
    require "nabu/ops/reconstruction/book"

    tool_tasks = Rake::Task.tasks.select { |task| task.name.start_with?("tools:") }
    tool_tasks = tool_tasks.map { |task| [task.name_with_args, task.comment] }
    book = Nabu::Ops::Reconstruction::Book.from_config(Nabu::Config.load, tool_tasks: tool_tasks)
    path = File.join(__dir__, Nabu::Ops::Reconstruction::Book::OUTPUT_FILE)
    File.write(path, book.render)
    puts "wrote #{path}"
  end
end

# The parity of the command line and the assistant's tools, generated from
# the two option lists (Nabu::MCP::Parity, config/mcp_parity.yml): the
# table as Markdown on stdout, for the tooling board. OUT=FILE writes it
# there instead. Exits non-zero while a gap has no declared reason.
namespace :mcp do
  desc "Print the command line / assistant tool parity table (Markdown; OUT=FILE to write it)"
  task :parity do
    require_relative "lib/nabu"
    require_relative "lib/nabu/cli"
    require_relative "lib/nabu/mcp/tools"
    require_relative "lib/nabu/mcp/parity"
    require_relative "lib/nabu/ui/screen_parity"
    parity = Nabu::MCP::Parity.load
    screens = Nabu::UI::ScreenParity.load
    table = "#{parity.markdown(reader_commands: Nabu::ReaderCommands::NAMES)}\n#{screens.markdown}"
    if (out = ENV.fetch("OUT", nil))
      File.write(out, table)
      puts "mcp:parity — wrote #{out}"
    else
      puts table
    end
    closed = parity.stale.map { |gap| "#{gap.tool} #{gap.side} #{gap.name}" }
    unless closed.empty?
      warn "mcp:parity — declared gaps now closed (drop them from config/mcp_parity.yml): #{closed.join('; ')}"
    end
    closed = screens.stale
    warn "mcp:parity — screens: declarations that no longer hold: #{closed.join('; ')}" unless closed.empty?
    missing = parity.undeclared.map { |cell| "#{cell.tool} #{cell.side} #{cell.name}" } +
              screens.unscreened + screens.undeclared + screens.uncalled_routes
    abort "mcp:parity — undeclared gaps: #{missing.join('; ')}" unless missing.empty?
  end
end
