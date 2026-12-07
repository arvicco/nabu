# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "stringio"
require "nabu/ops/reconstruction/transfer"
require "nabu/ops/reconstruction/scope"

# The export behind `reconstruct backupset --export DEST`: the set (or the
# part a scope takes) copied under DEST, then the one full reference record
# beside it, digesting the copy. Planted trees, an in-memory catalog, real
# rsync into a temp DEST; no box data.
class ReconstructionTransferTest < Minitest::Test
  include StoreTestDB

  BackupSet = Nabu::Ops::Reconstruction::BackupSet
  Manifest = Nabu::Ops::Reconstruction::Manifest
  Scope = Nabu::Ops::Reconstruction::Scope
  Transfer = Nabu::Ops::Reconstruction::Transfer
  Verdict = Nabu::Ops::Reconstruction::SourceClass::Verdict

  def entry(slug)
    Nabu::SourceRegistry::Entry.new(slug: slug, adapter_class_name: "TestAdapter", wired: true,
                                    sync_policy: "manual")
  end

  def setup
    @catalog = store_test_db
    @tmp = Dir.mktmpdir("nabu-transfer")
    @canonical = File.join(@tmp, "canonical")
    @local = File.join(@tmp, "local")
    @dest = File.join(@tmp, "drive")
    plant("local/history.txt", "rows")
    plant("canonical/rail/page-1.xml", "<p/>")
    plant("canonical/byhand/drop.zip", "zip")
    @ledger = Nabu::Store::Ledger.migrate!(Sequel.sqlite)
    @registry = Nabu::SourceRegistry.new([entry("rail"), entry("byhand")])
    @verdicts = [Verdict.new(slug: "rail", klass: :rail_paced, computed: :rail_paced, attic: false),
                 Verdict.new(slug: "byhand", klass: :manual, computed: :manual, attic: false)]
  end

  def teardown
    @ledger.disconnect
    FileUtils.remove_entry(@tmp)
  end

  def plant(rel, content)
    path = File.join(@tmp, rel)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end

  def set
    BackupSet.new(registry: @registry, verdicts: @verdicts, ledger: @ledger, canonical_dir: @canonical,
                  local_dir: @local, vectors_path: File.join(@tmp, "vectors.sqlite3"), sizes: false).build
  end

  def scope(text) = Scope.parse(text, registry: @registry)

  def builder(result)
    lambda do |digest_root:, digest_scope:, previous_trees:, digests:|
      Manifest.new(registry: @registry, catalog: @catalog, entries: result.all_entries, root: @tmp,
                   canonical_dir: @canonical, commit: "abc123", as_of: "2026-12-07", digest_root: digest_root,
                   digest_scope: digest_scope, previous_trees: previous_trees, digests: digests,
                   held_count: ->(_slug) {}, pins: ->(_slug) {}).build
    end
  end

  def transfer(result)
    Transfer.new(result: result, root: @tmp, dest: @dest, manifest: builder(result), out: StringIO.new).run!
  end

  def test_a_scoped_copy_carries_its_part_and_the_one_full_record
    result = set.within(scope("rail"))
    record = transfer(result)

    assert_path_exists File.join(@dest, "canonical", "rail", "page-1.xml")
    refute_path_exists File.join(@dest, "local")
    assert_equal %w[canonical/byhand canonical/rail local], record["trees"].map { |t| t["path"] }.sort,
                 "the record describes the whole set"
    loaded = Manifest.load(File.join(@dest, Transfer::MANIFEST_FILE))
    assert_equal [:ok], Manifest.check(loaded, root: @dest, scope: scope("rail")).map(&:status)
    assert_equal [:undigested], Manifest.check(loaded, root: @dest, scope: scope("instance")).map(&:status)
  end

  def test_copies_part_by_part_grow_one_record
    transfer(set.within(scope("rail")))
    transfer(set.within(scope("instance,byhand")))

    loaded = Manifest.load(File.join(@dest, Transfer::MANIFEST_FILE))
    assert_equal %i[ok], Manifest.check(loaded, root: @dest).map(&:status).uniq,
                 "after both parts the whole record checks against the copy"
  end

  def test_copying_twice_changes_nothing
    transfer(set)
    first = File.read(File.join(@dest, Transfer::MANIFEST_FILE))
    tree = Manifest.digest(@dest)

    transfer(set)
    assert_equal first, File.read(File.join(@dest, Transfer::MANIFEST_FILE))
    assert_equal tree, Manifest.digest(@dest)

    scoped = set.within(scope("rail"))
    transfer(scoped)
    transfer(scoped)
    assert_equal first, File.read(File.join(@dest, Transfer::MANIFEST_FILE)),
                 "a scoped re-copy keeps every earlier digest"
  end
end
