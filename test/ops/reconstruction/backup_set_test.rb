# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "nabu/ops/reconstruction/backup_set"
require "nabu/ops/reconstruction/scope"

# `nabu reconstruct backupset`: the combined restore path — the computed
# set of expensive-to-reacquire paths (the instance, vectors, rail trees,
# extra-huge trees, attic subtrees) with the re-sync remainder summed.
# Planted ledger, registry, verdicts and trees; no box data, no du (sizes
# off except the one sizing test).
class ReconstructionBackupSetTest < Minitest::Test
  BackupSet = Nabu::Ops::Reconstruction::BackupSet
  Verdict = Nabu::Ops::Reconstruction::SourceClass::Verdict

  def entry(slug, kind: "source", wired: true)
    Nabu::SourceRegistry::Entry.new(slug: slug, adapter_class_name: "PlainAdapter", wired: wired,
                                    sync_policy: "manual", kind: kind)
  end

  def verdict(slug, klass, attic: false)
    Verdict.new(slug: slug, klass: klass, computed: klass, attic: attic)
  end

  def setup
    @tmp = Dir.mktmpdir("nabu-backupset")
    @canonical = File.join(@tmp, "canonical")
    @local = File.join(@tmp, "local")
    @vectors = File.join(@tmp, "vectors.sqlite3")
    FileUtils.mkdir_p(@local)
    File.write(@vectors, "v")
    %w[alpha huge rail gamma byhand slowhand].each { |slug| FileUtils.mkdir_p(File.join(@canonical, slug)) }
    FileUtils.mkdir_p(File.join(@canonical, "gamma", ".attic"))
    FileUtils.mkdir_p(File.join(@canonical, "huge", ".attic"))
    FileUtils.mkdir_p(File.join(@canonical, "slowhand", ".attic"))
    @ledger = Nabu::Store::Ledger.migrate!(Sequel.sqlite)
    @registry = Nabu::SourceRegistry.new([entry("lects", kind: "module"), entry("alpha"), entry("huge"),
                                          entry("rail"), entry("gamma"), entry("cold", wired: false),
                                          entry("byhand"), entry("slowhand")])
    @verdicts = [verdict("lects", :public_stable), verdict("alpha", :public_stable),
                 verdict("huge", :public_stable, attic: true), verdict("rail", :rail_paced),
                 verdict("gamma", :public_stable, attic: true), verdict("cold", :public_stable),
                 verdict("byhand", :manual), verdict("slowhand", :manual, attic: true)]
    sync_run("alpha", 100)
    sync_run("huge", 3_600)
    sync_run("gamma", 50)
    sync_run("byhand", 50)
    sync_run("slowhand", 3_600)
  end

  def teardown
    @ledger.disconnect
    FileUtils.remove_entry(@tmp)
  end

  def sync_run(slug, seconds)
    start = Time.utc(2026, 11, 1, 10)
    @ledger[:runs].insert(source_slug: slug, kind: "sync", status: "succeeded", started_at: start,
                          finished_at: start + seconds)
  end

  def build(**overrides)
    BackupSet.new(registry: @registry, verdicts: @verdicts, ledger: @ledger, canonical_dir: @canonical,
                  local_dir: @local, vectors_path: @vectors, sizes: false, **overrides).build
  end

  def paths(result) = result.entries.map(&:path)

  def test_the_set_holds_instance_vectors_rail_huge_and_foreign_attics
    result = build

    assert_includes paths(result), @local
    assert_includes paths(result), @vectors
    assert_includes paths(result), File.join(@canonical, "rail")
    assert_includes paths(result), File.join(@canonical, "huge")
    assert_includes paths(result), File.join(@canonical, "gamma", ".attic")
  end

  def test_a_fast_source_resyncs_and_a_covered_tree_needs_no_attic_entry
    result = build

    refute_includes paths(result), File.join(@canonical, "alpha")
    refute_includes paths(result), File.join(@canonical, "huge", ".attic"),
                    "a whole-tree entry already covers its attic"
  end

  def test_manual_trees_join_the_set_by_class_exactly_once
    result = build

    byhand = result.entries.find { |e| e.path == File.join(@canonical, "byhand") }
    refute_nil byhand, "a fast manual tree still rides the set — the route is human-hours, not compute"
    assert_match(/human/, byhand.reason)
    slow = result.entries.select { |e| e.path == File.join(@canonical, "slowhand") }
    assert_equal 1, slow.size, "a manual tree past the threshold appears once, as manual"
    assert_match(/human/, slow.first.reason)
    refute_includes paths(result), File.join(@canonical, "slowhand", ".attic"),
                    "a whole-tree manual entry already covers its attic"
  end

  # The flags beside the class: a granted manual drop (the emailed-archive
  # case) and a granted crawl are carried like the drop and the crawl they
  # are; a source both crawled and dropped is carried once.
  def flagged_build
    %w[dropped crawled both].each { |slug| FileUtils.mkdir_p(File.join(@canonical, slug)) }
    added = %w[dropped crawled both].map { |slug| entry(slug) }
    @registry = Nabu::SourceRegistry.new(@registry.each_source.to_a + added)
    @verdicts += [Verdict.new(slug: "dropped", klass: :granted, computed: :granted, attic: false, manual_drop: true),
                  Verdict.new(slug: "crawled", klass: :granted, computed: :granted, attic: false, crawl: true),
                  Verdict.new(slug: "both", klass: :manual, computed: :manual, attic: false, manual_drop: true,
                              crawl: true)]
    build
  end

  def test_a_granted_manual_drop_and_a_granted_crawl_are_carried
    result = flagged_build

    dropped = result.entries.find { |e| e.path == File.join(@canonical, "dropped") }
    refute_nil dropped, "a granted source that arrived as a manual drop has no re-fetch route — it is carried"
    assert_match(/human/, dropped.reason)
    crawled = result.entries.find { |e| e.path == File.join(@canonical, "crawled") }
    refute_nil crawled, "a granted crawl is carried like any paced crawl"
    assert_match(/paced/, crawled.reason)
    assert_equal(1, result.entries.count { |e| e.path == File.join(@canonical, "both") })
  end

  def test_the_remainder_counts_only_wired_unbacked_sources
    result = build

    # alpha + gamma (measured) + lects (module, wired, unmeasured); cold is
    # unwired, rail and huge are backed up.
    assert_equal 3, result.resync_count
    assert_equal 150, result.resync_seconds
    assert_equal 1, result.resync_unmeasured
  end

  def test_the_threshold_is_overridable
    result = build(threshold: 2 * 3_600)

    refute_includes paths(result), File.join(@canonical, "huge")
    assert_includes paths(result), File.join(@canonical, "huge", ".attic"),
                    "a tree out of the set leaves its attic bytes in it"
    assert_equal 4, result.resync_count
  end

  def test_absent_instance_pieces_are_skipped_never_raised
    FileUtils.rm(@vectors)
    FileUtils.remove_entry(@local)
    result = build

    refute_includes paths(result), @vectors
    refute_includes paths(result), @local
  end

  def test_render_carries_reasons_counts_and_the_restore_order
    text = BackupSet.render(build)

    assert_includes text, "months-class to re-crawl"
    assert_includes text, "extra-huge: last re-sync measured 1h"
    assert_includes text, "upstream-deleted bytes"
    assert_includes text, "re-sync remainder: 3 wired sources"
    assert_includes text, "restore order:"
    assert_match(%r{sync the remainder desk by desk.*restore the \.attic/ subtrees \(after each source's first sync\)},
                 text, "a restored attic alone blocks a git source's first clone")
  end

  def test_export_materializes_the_set_at_repo_relative_paths_and_is_rerunnable
    File.write(File.join(@local, "ledger.txt"), "rows")
    File.write(File.join(@canonical, "rail", "page.xml"), "<p/>")
    dest = File.join(@tmp, "drive")
    result = build

    seen = []
    BackupSet.export(result, root: @tmp, dest: dest) { |rel| seen << rel }

    assert_includes seen, "local"
    assert_equal "rows", File.read(File.join(dest, "local", "ledger.txt"))
    assert_equal "<p/>", File.read(File.join(dest, "canonical", "rail", "page.xml"))
    assert_path_exists File.join(dest, "vectors.sqlite3")
    assert_path_exists File.join(dest, "canonical", "gamma", ".attic")

    File.write(File.join(@local, "ledger.txt"), "rows2")
    BackupSet.export(result, root: @tmp, dest: dest)
    assert_equal "rows2", File.read(File.join(dest, "local", "ledger.txt")), "a re-run refreshes in place"
  end

  # A re-export prunes what the live tree no longer holds (the regular
  # backup's --delete): a stale database side-file left in the copy would
  # be replayed over the newer main file on the receiver.
  def test_a_re_export_prunes_files_gone_from_the_live_tree
    File.write(File.join(@local, "history.sqlite3-wal"), "old frames")
    dest = File.join(@tmp, "drive")
    result = build
    BackupSet.export(result, root: @tmp, dest: dest)
    assert_path_exists File.join(dest, "local", "history.sqlite3-wal")

    FileUtils.rm(File.join(@local, "history.sqlite3-wal"))
    BackupSet.export(result, root: @tmp, dest: dest)

    refute_path_exists File.join(dest, "local", "history.sqlite3-wal")
  end

  # Crawl runner state never travels: a carried pid file makes the
  # receiver's `trickle start` refuse, a carried stop flag halts its first
  # crawl. The rest of local/trickle/ (the logs) rides along.
  def test_export_leaves_crawl_pid_files_and_stop_flags_behind
    trickle = File.join(@local, "trickle")
    FileUtils.mkdir_p(trickle)
    File.write(File.join(trickle, "wellcome.pid"), "4242\n")
    File.write(File.join(trickle, "wellcome.stop"), "")
    File.write(File.join(trickle, "wellcome.log"), "START\n")
    dest = File.join(@tmp, "drive")
    FileUtils.mkdir_p(File.join(dest, "local", "trickle"))
    File.write(File.join(dest, "local", "trickle", "e-rara.pid"), "99\n")

    BackupSet.export(build, root: @tmp, dest: dest)

    refute_path_exists File.join(dest, "local", "trickle", "wellcome.pid")
    refute_path_exists File.join(dest, "local", "trickle", "wellcome.stop")
    refute_path_exists File.join(dest, "local", "trickle", "e-rara.pid"), "an earlier export's pid file is pruned"
    assert_path_exists File.join(dest, "local", "trickle", "wellcome.log")
  end

  # --- a scope takes part of the set ----------------------------------------

  def scope(text) = Nabu::Ops::Reconstruction::Scope.parse(text, registry: @registry)

  def test_every_entry_names_its_path_class_and_source
    kinds = build.entries.to_h { |e| [e.path.delete_prefix("#{@tmp}/"), [e.kind, e.slug]] }

    assert_equal ["instance", nil], kinds["local"]
    assert_equal ["vectors", nil], kinds["vectors.sqlite3"]
    assert_equal %w[crawls rail], kinds["canonical/rail"]
    assert_equal %w[manual byhand], kinds["canonical/byhand"]
    assert_equal %w[huge huge], kinds["canonical/huge"]
    assert_equal %w[attics gamma], kinds["canonical/gamma/.attic"]
  end

  def test_a_scope_takes_its_part_and_names_what_it_cannot_carry
    result = build.within(scope("rail,gamma,alpha,vectors"))

    assert_equal %w[canonical/gamma/.attic canonical/rail vectors.sqlite3],
                 result.entries.map { |e| e.path.delete_prefix("#{@tmp}/") }.sort
    assert_equal build.entries.size, result.all_entries.size, "the whole set stays beside the part"
    assert_equal ["alpha"], result.uncarried, "alpha re-syncs: nothing of it is in the set"
    text = BackupSet.render(result)
    assert_match(/scope: rail,gamma,alpha,vectors — 3 of \d+ paths/, text)
    assert_match(/not in the set \(re-synced from upstream on the receiver\): alpha/, text)
  end

  def test_a_scoped_export_copies_only_its_part
    File.write(File.join(@canonical, "rail", "page.xml"), "<p/>")
    dest = File.join(@tmp, "drive")
    BackupSet.export(build.within(scope("crawls")), root: @tmp, dest: dest)

    assert_path_exists File.join(dest, "canonical", "rail", "page.xml")
    refute_path_exists File.join(dest, "local")
    refute_path_exists File.join(dest, "vectors.sqlite3")
  end

  def test_sizes_come_from_du_when_asked
    File.write(File.join(@canonical, "rail", "blob"), "x" * 10)
    result = BackupSet.new(registry: @registry, verdicts: @verdicts, ledger: @ledger,
                           canonical_dir: @canonical, local_dir: @local, vectors_path: @vectors,
                           sizes: true).build
    rail = result.entries.find { |e| e.path == File.join(@canonical, "rail") }

    assert_operator rail.bytes, :>, 0
  end
end
