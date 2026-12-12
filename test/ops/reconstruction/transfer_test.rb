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

  def builder(result, positions: nil)
    lambda do |digest_root:, digest_scope:, previous_trees:, digests:|
      Manifest.new(registry: @registry, catalog: @catalog, entries: result.all_entries, root: @tmp,
                   canonical_dir: @canonical, commit: "abc123", as_of: "2026-12-07", digest_root: digest_root,
                   digest_scope: digest_scope, previous_trees: previous_trees, digests: digests,
                   held_count: ->(_slug) {}, pins: ->(_slug) {}, positions: positions).build
    end
  end

  def transfer(result, out: StringIO.new, **extra)
    positions = extra.delete(:positions)
    Transfer.new(result: result, root: @tmp, dest: @dest, manifest: builder(result, positions: positions),
                 out: out, **extra).run!
  end

  # --- the vectors ride inside local/ ---------------------------------------

  # A re-export over a copy an earlier export wrote while the vectors were
  # their own tree at db/vectors.sqlite3: the copy of local/ now holds
  # them, and the stale old-place copy goes — a hand rsync of the folder
  # back would otherwise plant both copies on the receiver.
  def test_a_re_export_prunes_the_vectors_an_earlier_export_left_at_their_old_place
    plant("local/vectors.sqlite3", "vec")
    plant("drive/db/vectors.sqlite3", "old vec")
    out = StringIO.new

    transfer(set, out: out)

    assert_equal "vec", File.read(File.join(@dest, "local", "vectors.sqlite3"))
    refute_path_exists File.join(@dest, "db", "vectors.sqlite3")
    assert_match(%r{removed the vectors an earlier export left at db/vectors\.sqlite3}, out.string)
  end

  # A copy without local/ (a source scope) leaves an old-place copy alone.
  def test_a_copy_without_the_instance_keeps_the_old_place_copy
    plant("local/vectors.sqlite3", "vec")
    plant("drive/db/vectors.sqlite3", "old vec")

    transfer(set.within(scope("crawls")))

    assert_path_exists File.join(@dest, "db", "vectors.sqlite3")
  end

  # --- the crawl position travels with every copy --------------------------

  P = Nabu::PacedCrawl
  Carry = Nabu::Ops::Reconstruction::Carry
  CP = Nabu::Ops::CrawlPositions

  # A paced lane over a canonical tree: an id is held when its payload file
  # is on disk; the engine's ledger lives in the tree.
  def lane(dir, universe: %w[a b c d e f])
    P::Engine.new(
      spec: P::Spec.new(name: "pages", ledger_file: ".pages-ledger.json", classes: { denied: "denied" },
                        delay: 0.01, slice: 2,
                        schedule: P::Schedule.new(cadence: :per_phase, slices_per_phase: 1, stop_after_zero_slices: 2)),
      dir: dir, universe: -> { universe },
      held: ->(id) { File.exist?(File.join(dir, "#{id}.xml")) },
      fetch_one: lambda do |id|
        File.write(File.join(dir, "#{id}.xml"), "<#{id}/>")
        P::Outcome.new(status: :ok, evidence: { http_status: 200, body_head: "" })
      end,
      sleeper: ->(_) {}
    )
  end

  # The origin box mid-crawl: two payloads held, its card running, its
  # approval's run open, its pid file and seen mark in local/trickle/.
  def crawl_on_origin
    FileUtils.rm_f(File.join(@canonical, "rail", "page-1.xml"))
    lane(File.join(@canonical, "rail")).slice!
    cards = Nabu::Ops::RunCards.new(dir: Nabu::Ops::RunCards.dir(@local), alive: ->(_) { true })
    @card = cards.start!(kind: "crawl", scope: "rail", pid: 4242, started_by: "owner", heartbeat_every: 120)
    approvals = Nabu::Ops::RunApprovals.new(dir: Nabu::Ops::RunApprovals.dir(@local), alive: ->(_) { true })
    @approval = approvals.approve!(kind: "crawl", scope: "rail", limits: Nabu::Ops::RunApprovals::Limits.new(hours: 8),
                                   words: "crawl rail for a day", price_seconds: nil, price_note: "unpriced",
                                   started_by: "owner")
    approvals.begin_run!(@approval, run_id: @card, pid: 4242)
    plant("local/trickle/rail.pid", "4242\n")
    origin = CP.read("rail", { "pages" => lane(File.join(@canonical, "rail")) })
    CP.new(dir: File.join(@local, "trickle")).record!(origin)
  end

  def dest_positions
    ->(slug) { CP.read(slug, { "pages" => lane(File.join(@dest, "canonical", slug)) }, box: "origin") }
  end

  def crawl_state = ->(slug) { Carry.state_files(local_dir: @local, slug: slug) }

  def test_a_scoped_copy_of_a_crawl_carries_its_position_and_approval_terms_without_its_process
    crawl_on_origin
    record = transfer(set.within(scope("rail")), positions: dest_positions, crawl_state: crawl_state)

    copied = Nabu::Ops::RunCards.new(dir: File.join(@dest, "local", "runs"), alive: ->(_) { true }).find(@card)
    assert_equal "stopped", copied.state, "a card running on the origin arrives resumable, not running"
    assert_nil copied.pid
    assert_match(%r{resume there: bin/nabu runs start crawl rail}, copied.result)
    approval = Nabu::Ops::RunApprovals.new(dir: File.join(@dest, "local", "config", "run_approvals")).find(@approval)
    assert_equal ["crawl rail for a day", 8.0], [approval.words, approval.limits.hours], "the terms travel"
    assert_equal ["carried", nil], [approval.runs.first.ending, approval.runs.first.pid]
    refute_path_exists File.join(@dest, "local", "trickle"), "no pid file, no seen mark"
    assert_equal({ "held" => 2, "settled" => 2, "box" => "origin" }, record["crawls"]["rail"].except("at"))
    assert_equal "running", Nabu::Ops::RunCards.new(dir: Nabu::Ops::RunCards.dir(@local), alive: ->(_) { true })
                                               .find(@card).state, "this box's own card is untouched"
  end

  def test_a_whole_copy_strips_pid_files_and_seen_marks_and_carries_running_cards
    crawl_on_origin
    transfer(set)

    refute_path_exists File.join(@dest, "local", "trickle", "rail.pid")
    refute_path_exists File.join(@dest, "local", "trickle", "rail.seen.json")
    copied = Nabu::Ops::RunCards.new(dir: File.join(@dest, "local", "runs"), alive: ->(_) { true }).find(@card)
    assert_equal ["stopped", nil], [copied.state, copied.pid]

    record = File.read(File.join(@dest, Transfer::MANIFEST_FILE))
    tree = Manifest.digest(@dest)
    transfer(set)
    assert_equal record, File.read(File.join(@dest, Transfer::MANIFEST_FILE)),
                 "copying twice changes nothing, the carried card and approval included"
    assert_equal tree, Manifest.digest(@dest)
  end

  # --- a live crawl is paused for its own source's copy -----------------------

  CrawlPause = Nabu::Ops::Reconstruction::CrawlPause

  # The fake crawl of rail: running until stopped; stop and start land in
  # +events+ and, as lines, in the transfer's own output (the order of
  # record against its "exporting" lines).
  def live_pause(events, out)
    running = { "rail" => { approval: "20261129-crawl-rail" } }
    CrawlPause.new(live: ->(slug) { running[slug] },
                   stop: lambda { |slug|
                     events << [:stop, slug]
                     running.delete(slug)
                   },
                   start: lambda { |slug, approval|
                     events << [:start, slug, approval]
                     running[slug] = { approval: approval }
                   },
                   out: out, wait: 1, sleeper: ->(_) {})
  end

  def test_a_live_crawl_is_paused_for_its_trees_copy_only_and_the_copy_is_checked_exactly
    events = []
    out = StringIO.new
    record = transfer(set, out: out, pause: live_pause(events, out))

    assert_equal [[:stop, "rail"], [:start, "rail", "20261129-crawl-rail"]], events
    lines = out.string.lines.map(&:strip)
    order = ["exporting local", "exporting canonical/rail", "pausing the live crawl of rail",
             "canonical/rail: the copy matches the paused tree exactly", "resumed the crawl of rail"]
    positions = order.map { |text| lines.index { |line| line.start_with?(text) } }
    assert positions.all?, "every step is logged: #{lines.inspect}"
    assert_equal positions.sort, positions, "only the crawl's own tree waits on its pause"
    rail = record["trees"].find { |tree| tree["path"] == "canonical/rail" }
    assert_equal Manifest.digest(File.join(@canonical, "rail"))["sha256"], rail["sha256"]
  end

  def test_a_tree_that_moves_during_its_copy_is_refused_and_the_crawl_still_resumes
    events = []
    live = File.join(@canonical, "rail")
    moving = lambda do |path|
      File.write(File.join(live, "late.xml"), "<late/>") if path == live
      Manifest.digest(path)
    end

    error = assert_raises(CrawlPause::Error) do
      transfer(set, pause: live_pause(events, StringIO.new), digest: moving)
    end
    assert_match(%r{canonical/rail: the copy differs from the paused tree}, error.message)
    assert_equal [[:stop, "rail"], [:start, "rail", "20261129-crawl-rail"]], events,
                 "a failed copy still resumes the crawl"
    refute_path_exists File.join(@dest, Transfer::MANIFEST_FILE), "nothing is recorded for a moving tree"
  end

  # The destination continues the crawl from the point the copy reached,
  # never from the start; and once it has gone further, an older copy
  # restored over it is refused.
  def test_the_destination_resumes_from_the_transferred_position
    crawl_on_origin
    transfer(set.within(scope("rail")), crawl_state: crawl_state)
    box_two = File.join(@dest, "canonical", "rail")
    trickle = Nabu::Ops::Trickle
    paths = trickle::Paths.new(dir: File.join(@dest, "local", "trickle"), slug: "rail")
    marks = CP.new(dir: paths.dir)
    marks.admit!(CP.read("rail", { "pages" => lane(box_two) }))

    summary = trickle::Runner.new(slug: "rail", engines: { "pages" => lane(box_two) }, paths: paths, pid: 99,
                                  positions: marks, sleeper: ->(_) {}).run!
    assert_equal [4, 6], [summary.added, summary.held], "two came with the copy; the destination crawled the rest"
    assert_match(%r{START rail/pages \(pid 99\): held 2, remaining 4}, File.read(paths.log))

    FileUtils.rm(Dir.glob(File.join(box_two, "{c,d,e,f}.xml")))
    error = assert_raises(CP::Refused) { marks.admit!(CP.read("rail", { "pages" => lane(box_two) })) }
    assert_match(/OLDER than one this box has already seen/, error.message)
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
