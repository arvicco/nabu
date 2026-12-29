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
    @vectors = File.join(@local, "vectors.sqlite3")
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

  def test_the_set_holds_the_instance_rail_huge_and_foreign_attics
    result = build

    assert_includes paths(result), @local
    refute_includes paths(result), @vectors, "the vectors ride inside local/, no entry of their own"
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
    assert_match(/sync the remainder desk by desk.*receive --attics \(after each such source's first sync\)/,
                 text, "a restored attic alone blocks a git source's first clone")
    assert_includes text, "an attic inside a carried tree travels with it"
  end

  # --whole: every wired source's tree is carried, measured or not; the
  # attics travel inside their trees and nothing is left to re-fetch.
  def test_whole_carries_every_wired_tree_and_leaves_no_attic_only_entry
    result = build(whole: true)

    %w[alpha huge gamma rail byhand slowhand].each do |slug|
      assert_includes paths(result), File.join(@canonical, slug)
    end
    refute(result.entries.any? { |entry| entry.kind == "attics" }, "an attic inside a carried tree is no entry")
    assert_equal 1, result.resync_count, "only the module with no tree is left"

    text = BackupSet.render(result)

    assert_includes text, "the whole library: every source tree carried"
    assert_includes text, "the whole library — carried, not re-fetched"
    refute_includes text, "extra-huge"
    refute_includes text, "threshold:"
  end

  # A module (a sister repository, wired: false by construction) and an
  # unwired source with a tree are part of the library on disk too: the
  # whole copy carries every registered tree, so nothing is fetched there.
  def test_whole_carries_module_and_unwired_trees_too
    FileUtils.mkdir_p(File.join(@canonical, "lects"))
    FileUtils.mkdir_p(File.join(@canonical, "cold"))
    result = build(whole: true)

    assert_includes paths(result), File.join(@canonical, "lects")
    assert_includes paths(result), File.join(@canonical, "cold")
    refute_includes paths(build), File.join(@canonical, "lects"), "the combined set re-fetches a module"
  end

  # The combined set comes in by the receive command, never a typed rsync:
  # with nothing to re-sync and no attic-only entry, that is the whole of it.
  def test_a_set_with_nothing_to_resync_and_no_attic_only_entry_restores_by_one_receive
    @registry = Nabu::SourceRegistry.new([entry("alpha"), entry("huge"), entry("rail"), entry("gamma"),
                                          entry("byhand"), entry("slowhand")])
    text = BackupSet.render(build(threshold: 0))

    assert_includes text, "restore order: 1. clone + bundle install + rake tools:*  2. in the clone, the drive " \
                          "plugged in: reconstruct receive (it checks the drive, copies the set in, checks the " \
                          "checkout)  3. the rebuild  4. reconstruct verify --against"
    refute_includes text, "rsync"
    refute_includes text, "attic"
  end

  # With a remainder and attic-only entries: the receive, the re-syncs, then
  # the attics by the same command.
  def test_a_combined_set_names_the_receive_the_resyncs_and_the_attics_after
    text = BackupSet.render(build)
    assert_includes text, "2. in the clone, the drive plugged in: reconstruct receive (it checks the drive, " \
                          "copies the set in, its attic-only entries aside (an attic inside a carried tree " \
                          "travels with it), checks the checkout)  " \
                          "3. enable + sync the remainder desk by desk (the Book's command path)  " \
                          "4. reconstruct receive --attics (after each such source's first sync)  5. the rebuild"
    refute_includes text, "rsync"
  end

  # The whole library restores by the one receive command.
  def test_the_whole_library_restores_by_the_one_receive_command
    text = BackupSet.render(build(whole: true))

    assert_includes text, "2. in the clone, the drive plugged in: reconstruct receive (it finds the export on " \
                          "the mounted drive; checks the drive, copies the set in, checks the checkout)  " \
                          "3. rake tools:embed tools:hooks  4. the rebuild  " \
                          "5. reconstruct verify --against reconstruction-manifest.yml --strict"
    refute_match(/\bDEST\b/, text)
    refute_includes text, "re-sync remainder", "nothing is re-synced from a whole copy"
  end

  def test_the_compact_card_is_one_line_per_class
    File.write(File.join(@canonical, "alpha", "a.txt"), "x" * 5000)
    text = BackupSet.render(build(whole: true, sizes: true), compact: true)

    # An empty directory sizes as 0 on APFS and as one block on ext4: the
    # size column is "-" or a figure, the class words are the claim.
    size = /(?:-|[\d.]+ \S+)/
    assert_match(%r{^ +#{size}  the instance \(local/\)}, text)
    assert_match(/^ +#{size}  3 source trees$/, text)
    assert_match(/^ +#{size}  2 manual-drop trees$/, text)
    assert_match(/^ +#{size}  paced-crawl trees$/, text)
    refute_includes text, @canonical, "no path is listed"
    assert_match(/^backup set: 7 paths/, text)
  end

  def test_each_tree_is_sized_once_and_announced_before_its_du
    announced = []
    build(whole: true, sizes: true, on_size: ->(path) { announced << path })

    assert_equal announced.uniq, announced, "no tree is sized twice"
    assert_equal 7, announced.size
  end

  # The copy reports its bytes as they land: each file rsync copies, and
  # an entry settled at its end (a re-run copies nothing and still counts).
  class Recorder
    attr_reader :events

    def initialize = @events = []
    def entry(label, bytes: nil) = @events << [:entry, label, bytes]
    def add(bytes) = @events << [:add, bytes]
    def entry_done = @events << [:done]
  end

  def test_export_reports_each_copied_files_bytes
    File.write(File.join(@canonical, "rail", "page.xml"), "x" * 4321)
    File.write(File.join(@canonical, "rail", "two.xml"), "y" * 1000)
    dest = File.join(@tmp, "drive")
    result = build

    first = Recorder.new
    BackupSet.export(result, root: @tmp, dest: dest, progress: first)

    assert_includes first.events, [:entry, "canonical/rail", nil]
    assert_includes first.events, [:add, 4321]
    assert_includes first.events, [:add, 1000]
    assert_equal result.entries.size, first.events.count([:done])

    again = Recorder.new
    BackupSet.export(result, root: @tmp, dest: dest, progress: again)

    refute_includes again.events, [:add, 4321], "nothing is copied twice"
    assert_equal result.entries.size, again.events.count([:done])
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
    assert_path_exists File.join(dest, "local", "vectors.sqlite3"), "the vectors ride inside local/"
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
    assert_equal %w[crawls rail], kinds["canonical/rail"]
    assert_equal %w[manual byhand], kinds["canonical/byhand"]
    assert_equal %w[huge huge], kinds["canonical/huge"]
    assert_equal %w[attics gamma], kinds["canonical/gamma/.attic"]
    refute(kinds.keys.any? { |path| path.end_with?("vectors.sqlite3") }, "the vectors ride inside local/")
  end

  # A box whose vectors could not yet move home (a process held the old
  # db/ file) still carries them: an instance path of their own.
  def test_vectors_still_at_their_old_place_ride_as_an_instance_path
    FileUtils.rm(@vectors)
    legacy = File.join(@tmp, "db", "vectors.sqlite3")
    FileUtils.mkdir_p(File.dirname(legacy))
    File.write(legacy, "v")
    kinds = build(vectors_path: legacy).entries.to_h { |e| [e.path.delete_prefix("#{@tmp}/"), e.kind] }

    assert_equal "instance", kinds["db/vectors.sqlite3"]
    assert_equal "instance", kinds["local"]
  end

  def test_a_scope_takes_its_part_and_names_what_it_cannot_carry
    result = build.within(scope("rail,gamma,alpha,instance"))

    assert_equal %w[canonical/gamma/.attic canonical/rail local],
                 result.entries.map { |e| e.path.delete_prefix("#{@tmp}/") }.sort
    assert_equal build.entries.size, result.all_entries.size, "the whole set stays beside the part"
    assert_equal ["alpha"], result.uncarried, "alpha re-syncs: nothing of it is in the set"
    text = BackupSet.render(result)
    assert_match(/scope: rail,gamma,alpha,instance — 3 of \d+ paths/, text)
    assert_match(/not in the set \(re-synced from upstream on the receiver\): alpha/, text)
  end

  def test_a_scoped_export_copies_only_its_part
    File.write(File.join(@canonical, "rail", "page.xml"), "<p/>")
    dest = File.join(@tmp, "drive")
    BackupSet.export(build.within(scope("crawls")), root: @tmp, dest: dest)

    assert_path_exists File.join(dest, "canonical", "rail", "page.xml")
    refute_path_exists File.join(dest, "local")
  end

  # A scoped card sizes only what its scope takes: the rest of the set is
  # listed in the full record, never measured (a du of a whole library is
  # minutes).
  def test_a_scoped_build_sizes_only_its_scope
    announced = []
    result = build(whole: true, sizes: true, scope: scope("rail"), on_size: ->(path) { announced << path })

    assert_equal [File.join(@canonical, "rail")], announced
    sized = result.all_entries.reject { |e| e.bytes.nil? }.map(&:path)
    assert_equal [File.join(@canonical, "rail")], sized
    assert_equal [File.join(@canonical, "rail")], result.within(scope("rail")).entries.map(&:path)
  end

  # --- the checkout's working notes --------------------------------------------

  def test_the_working_notes_travel_as_their_own_path_class_when_present
    notes = File.join(@tmp, ".docs")
    FileUtils.mkdir_p(notes)
    result = build(whole: true, notes_dir: notes)

    entry = result.entries.find { |e| e.path == notes }
    assert_equal "notes", entry&.kind
    assert_includes BackupSet.render(result, compact: true), "the checkout's working notes (.docs/)"
    assert_equal [notes], build(whole: true, notes_dir: notes).within(scope("notes")).entries.map(&:path)

    FileUtils.rm_rf(notes)
    refute(build(whole: true, notes_dir: notes).entries.any? { |e| e.kind == "notes" }, "absent: no entry")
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
