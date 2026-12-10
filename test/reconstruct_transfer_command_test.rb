# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "stringio"

# A paced-crawl source for the box-transfer commands: one lane over its
# canonical tree, an id held when its payload file is on disk, the
# engine's ledger in the tree. Its fetch writes the payload (no network).
class TransferCommandCrawlAdapter
  LANE = Nabu::PacedCrawl::Spec.new(
    name: "pages", ledger_file: ".pages-ledger.json", classes: { denied: "denied" }, delay: 0.01, slice: 2,
    schedule: Nabu::PacedCrawl::Schedule.new(cadence: :per_phase, slices_per_phase: 1, stop_after_zero_slices: 2)
  )

  def paced_crawls(workdir, progress: nil)
    { "pages" => Nabu::PacedCrawl::Engine.new(
      spec: LANE, dir: workdir, progress: progress, universe: -> { %w[a b c d e f] },
      held: ->(id) { File.exist?(File.join(workdir, "#{id}.xml")) },
      fetch_one: lambda { |id|
        File.write(File.join(workdir, "#{id}.xml"), "<#{id}/>")
        Nabu::PacedCrawl::Outcome.new(status: :ok, evidence: { http_status: 200, body_head: "" })
      },
      sleeper: ->(_) {}
    ) }
  end
end

# `nabu reconstruct backupset --scope S --export DEST` on box A and `nabu
# reconstruct receive DEST --scope S` on box B, end to end through the CLI:
# two temporary libraries and a temporary drive, real rsync, no network.
# The export's crawl pause is injected (no live process to stop).
class ReconstructTransferCommandTest < Minitest::Test
  CLI = Nabu::ReconstructCLI
  Manifest = Nabu::Ops::Reconstruction::Manifest
  CrawlPause = Nabu::Ops::Reconstruction::CrawlPause
  RunCards = Nabu::Ops::RunCards
  RunApprovals = Nabu::Ops::RunApprovals

  def setup
    @tmp = Dir.mktmpdir("nabu-transfer-cli")
    @box_a = File.join(@tmp, "box-a")
    @box_b = File.join(@tmp, "box-b")
    @drive = File.join(@tmp, "drive")
    sources = File.join(@tmp, "config", "sources.yml")
    FileUtils.mkdir_p(File.dirname(sources))
    File.write(sources, "rail:\n  adapter: #{TransferCommandCrawlAdapter.name}\n  wired: true\n")
    @config = Nabu::Config.new(canonical_dir: File.join(@box_a, "canonical"), db_dir: File.join(@box_a, "db"),
                               local_dir: File.join(@box_a, "local"), sources_path: sources,
                               config_path: File.join(@tmp, "config", "nabu.yml"))
    FileUtils.mkdir_p(@config.db_dir)
    catalog = Nabu::Store.connect(@config.catalog_path)
    Nabu::Store.migrate!(catalog)
    catalog.disconnect
    @events = []
  end

  def teardown
    FileUtils.remove_entry(@tmp)
  end

  def tree(box) = File.join(box, "canonical", "rail")

  def lane(dir) = TransferCommandCrawlAdapter.new.paced_crawls(dir)

  # Box A mid-crawl: two payloads held, its card running, its approval's
  # run open, its pid file and seen mark in local/trickle/.
  def crawl_on_box_a
    FileUtils.mkdir_p(tree(@box_a))
    lane(tree(@box_a))["pages"].slice!
    cards = RunCards.new(dir: RunCards.dir(@config.local_dir), alive: ->(_) { true })
    @card = cards.start!(kind: "crawl", scope: "rail", pid: 4242, started_by: "owner", heartbeat_every: 120)
    approvals = RunApprovals.new(dir: RunApprovals.dir(@config.local_dir), alive: ->(_) { true })
    @approval = approvals.approve!(kind: "crawl", scope: "rail", limits: RunApprovals::Limits.new(hours: 8),
                                   words: "crawl rail for a day", price_seconds: nil, price_note: "unpriced",
                                   started_by: "owner")
    approvals.begin_run!(@approval, run_id: @card, pid: 4242)
    trickle = File.join(@config.local_dir, "trickle")
    FileUtils.mkdir_p(trickle)
    File.write(File.join(trickle, "rail.pid"), "4242\n")
    Nabu::Ops::CrawlPositions.new(dir: trickle)
                             .record!(Nabu::Ops::CrawlPositions.read("rail", lane(tree(@box_a))))
  end

  # The crawl of rail live on box A: its stop and start land in @events.
  def fake_pause(_config, _registry)
    running = { "rail" => { approval: @approval } }
    events = @events
    CrawlPause.new(live: ->(slug) { running[slug] },
                   stop: lambda { |slug|
                     events << [:stop, slug]
                     running.delete(slug)
                   },
                   start: lambda { |slug, approval|
                     events << [:start, slug, approval]
                     running[slug] = { approval: approval }
                   },
                   out: StringIO.new, wait: 1, sleeper: ->(_) {})
  end

  def export(scope = "rail")
    pause = method(:fake_pause)
    original = CLI.instance_method(:crawl_pause)
    CLI.no_commands { CLI.send(:define_method, :crawl_pause) { |config, registry| pause.call(config, registry) } }
    on_box(@box_a) { run_cli(["reconstruct", "backupset", "--scope", scope, "--export", @drive, "--no-sizes"]) }
  ensure
    CLI.no_commands { CLI.send(:define_method, :crawl_pause, original) }
  end

  def receive(*extra, scope: "rail")
    on_box(@box_a) { run_cli(["reconstruct", "receive", @drive, "--scope", scope, "--root", @box_b, *extra]) }
  end

  def on_box(root)
    config = @config
    original_load = Nabu::Config.method(:load)
    original_root = CLI.method(:library_root)
    Nabu::Config.define_singleton_method(:load) { |*, **| config }
    CLI.define_singleton_method(:library_root) { root }
    yield
  ensure
    Nabu::Config.define_singleton_method(:load, original_load)
    CLI.define_singleton_method(:library_root, original_root)
  end

  def run_cli(argv)
    status = nil
    out, err = capture_io do
      exc = begin
        Nabu::CLI.start(argv)
        nil
      rescue SystemExit => e
        e
      end
      status = exc&.status
    end
    [out, err, status]
  end

  def record = Manifest.load(File.join(@drive, Nabu::Ops::Reconstruction::Transfer::MANIFEST_FILE))

  # --- the destination is judged first, in one plain line -------------------

  # The owner's failed first export (2026-12-09): the destination named a
  # drive that was not mounted; the command sized the set, printed the
  # whole card, then died in a stack trace at the first mkdir.
  def test_an_unmounted_destination_is_refused_before_the_card_in_one_line
    crawl_on_box_a
    gone = "/Volumes/NABU-TEST-NO-SUCH-VOLUME/nabu-move"
    out, err, status = on_box(@box_a) { run_cli(["reconstruct", "backupset", "--whole", "--export", gone]) }

    assert_equal 1, status
    assert_empty out, "no card before the refusal"
    assert_match(%r{\Areconstruct backupset --export: no volume is mounted at /Volumes/NABU-TEST-NO-SUCH-VOLUME — },
                 err)
    assert_includes err, "mounted now:"
    refute_match(/fileutils|Errno|\.rb:\d+/, err, "no stack trace")
    assert_equal 1, err.lines.size
  end

  def test_a_destination_that_cannot_be_created_is_refused_in_one_line
    locked = File.join(@tmp, "locked")
    FileUtils.mkdir_p(locked)
    FileUtils.chmod(0o555, locked)
    out, err, status = on_box(@box_a) do
      run_cli(["reconstruct", "backupset", "--export", File.join(locked, "x", "y"), "--no-sizes"])
    end

    assert_equal 1, status
    assert_empty out
    assert_match(/cannot be created: .*locked is not writable/, err)
  ensure
    FileUtils.chmod(0o755, locked)
  end

  # --- the whole library, with a line for every pass -------------------------

  def test_a_whole_export_shows_each_pass_and_names_the_restore_that_works
    crawl_on_box_a
    out, err, status = on_box(@box_a) { run_cli(["reconstruct", "backupset", "--whole", "--export", @drive]) }

    assert_nil status, err
    assert_includes out, "the whole library: every source tree carried"
    assert_match(/^ +\S+ \S+  paced-crawl trees$/, out, "the card is one line per class")
    refute_includes out, "exporting ", "no line per path: the live line names the path"
    assert_includes err, "sizing the set"
    assert_match(%r{^  copy 0/\d+ }, err, "the copy opens its line")
    assert_match(/^  copy: \d+ path\(s\), .* in /, err, "and closes it with a summary")
    assert_match(/^  digest: \d+ path\(s\), .* in /, err)
    assert_includes out,
                    "on the receiving box: `bin/nabu reconstruct check DEST/reconstruction-manifest.yml --root DEST`"
    assert_includes out, "`rsync -a DEST/ ./`"
    refute_includes out, "reconstruct receive", "receive refuses the instance and the vectors"
    assert_path_exists File.join(tree(@drive), "a.xml")
  end

  def test_check_shows_its_pass
    crawl_on_box_a
    export
    out, err, status = on_box(@box_a) do
      run_cli(["reconstruct", "check", File.join(@drive, "reconstruction-manifest.yml"), "--root", @drive,
               "--scope", "rail"])
    end

    assert_nil status, err
    assert_includes out, "ok         canonical/rail"
    assert_match(/^  check: 1 path\(s\), .* in /, err)
  end

  def test_check_refuses_a_record_that_is_not_there_in_one_line
    missing = File.join(@drive, "reconstruction-manifest.yml")
    _out, err, status = on_box(@box_a) { run_cli(["reconstruct", "check", missing]) }

    assert_equal 1, status
    assert_includes err, "reconstruct check: no record at #{missing}"
    assert_includes err, "restore the copy first"
    refute_includes err, "Errno"
  end

  def test_check_refuses_a_file_that_is_not_a_record
    path = File.join(@drive, "notes.yml")
    FileUtils.mkdir_p(@drive)
    File.write(path, "just: text\n")
    _out, err, status = on_box(@box_a) { run_cli(["reconstruct", "check", path]) }

    assert_equal 1, status
    assert_includes err, "reconstruct check: #{path} is not a transfer record"
  end

  # --- the export wiring ----------------------------------------------------

  def test_export_pauses_the_live_crawl_and_carries_its_state_and_position
    crawl_on_box_a
    out, err, status = export

    assert_nil status, err
    assert_equal [[:stop, "rail"], [:start, "rail", @approval]], @events, "paused for its own copy, resumed"
    assert_match(%r{canonical/rail: the copy matches the paused tree exactly}, out)
    assert_path_exists File.join(tree(@drive), "a.xml")
    card = RunCards.new(dir: File.join(@drive, "local", "runs"), alive: ->(_) { true }).find(@card)
    assert_equal ["stopped", nil], [card.state, card.pid]
    approval = RunApprovals.new(dir: File.join(@drive, "local", "config", "run_approvals")).find(@approval)
    assert_equal ["carried", nil], [approval.runs.first.ending, approval.runs.first.pid]
    refute_path_exists File.join(@drive, "local", "trickle"), "no pid file, no seen mark"
    assert_equal({ "held" => 2, "settled" => 2 }, record["crawls"]["rail"].slice("held", "settled"))
    assert_match(%r{on the receiving box, in its checkout: `bin/nabu reconstruct receive DEST --scope rail`}, out)
  end

  # --- the receive ----------------------------------------------------------

  def test_receive_takes_the_copy_into_an_empty_box_checks_it_and_enables_the_source
    crawl_on_box_a
    export
    out, err, status = receive

    assert_nil status, err
    assert_equal Manifest.digest(tree(@box_a)), Manifest.digest(tree(@box_b)), "the trees are equal"
    card = RunCards.new(dir: RunCards.dir(File.join(@box_b, "local")), alive: ->(_) { true }).find(@card)
    assert_equal ["stopped", nil], [card.state, card.pid], "the card arrives with its process stripped"
    approval = RunApprovals.new(dir: RunApprovals.dir(File.join(@box_b, "local"))).find(@approval)
    assert_equal ["crawl rail for a day", "carried"], [approval.words, approval.runs.first.ending]
    refute_path_exists File.join(@box_b, "local", "trickle", "rail.pid")
    order = ["1. the drive's copy against its record", "2. the copy", "3. this checkout against the record",
             "4. positions", "5. enable", "6. next"]
    lines = out.lines.map(&:strip)
    positions = order.map { |text| lines.index { |line| line.start_with?(text) } }
    assert positions.all?, "every step is reported: #{out}"
    assert_equal positions.sort, positions
    assert_match(/record: held 2, settled 2/, out, "the positions card carries the drive's position")
    assert_match(/the tree here is the record's copy/, out)
    assert_includes File.read(File.join(@box_b, "local", "config", "profile.yml")), "rail"
    assert_match(%r{^  bin/nabu runs start load rail$}, out)
    assert_match(%r{^  bin/nabu runs start crawl rail$}, out)
    assert_equal 2, Dir.glob(File.join(tree(@box_b), "*.xml")).size, "nothing was started"
  end

  def test_a_second_receive_copies_nothing
    crawl_on_box_a
    export
    receive
    paths = %w[canonical local/runs local/config/run_approvals local/config/profile.yml]
    before = paths.map { |rel| Manifest.digest(File.join(@box_b, rel)) }

    out, err, status = receive
    assert_nil status, err
    assert_match(/copied 0 file\(s\) — already here, nothing to copy/, out)
    assert_match(/nothing enabled \(already so\)/, out)
    after = paths.map { |rel| Manifest.digest(File.join(@box_b, rel)) }
    assert_equal before, after
  end

  def test_receive_never_deletes_what_the_drive_lacks
    crawl_on_box_a
    export
    FileUtils.mkdir_p(File.join(@box_b, "local", "runs"))
    File.write(File.join(@box_b, "local", "runs", "own.json"), "{}")
    _out, err, status = receive
    assert_nil status, err
    assert_path_exists File.join(@box_b, "local", "runs", "own.json")
  end

  def test_receive_refuses_to_overwrite_a_newer_crawl_tree_here
    crawl_on_box_a
    export
    receive
    lane(tree(@box_b))["pages"].slice!
    ahead = Manifest.digest(tree(@box_b))

    _out, err, status = receive
    assert_equal 1, status
    assert_match(/rail: the crawl tree here \(held 4, settled 4.*\) is NEWER than the drive's copy \(held 2, settled 2/,
                 err)
    assert_equal ahead, Manifest.digest(tree(@box_b)), "nothing was copied"
  end

  def test_receive_refuses_a_copy_older_than_one_this_box_has_seen
    crawl_on_box_a
    export
    marks = Nabu::Ops::CrawlPositions.new(dir: File.join(@box_b, "local", "trickle"))
    marks.record!(Nabu::Ops::CrawlPositions::Position.new(slug: "rail", held: 5, settled: 5, at: nil, box: "b"))

    _out, err, status = receive
    assert_equal 1, status
    assert_match(/already seen a newer position .* --forget rail/, err)
    refute_path_exists tree(@box_b)
  end

  def test_a_corrupted_drive_fails_the_first_check_and_copies_nothing
    crawl_on_box_a
    export
    File.write(File.join(tree(@drive), "a.xml"), "<tampered/>")

    out, err, status = receive
    assert_equal 1, status
    assert_match(%r{MISMATCH\s+canonical/rail}, out)
    assert_match(/the drive's copy .* does not match its own record/, err)
    refute_path_exists tree(@box_b)
    refute_path_exists File.join(@box_b, "local")
  end

  def test_dry_run_reports_what_would_be_copied_and_writes_nothing
    crawl_on_box_a
    export
    out, err, status = receive("--dry-run")

    assert_nil status, err
    assert_match(%r{would copy 3 path\(s\).*\n  canonical/rail  — 3 file\(s\) new or changed here}, out)
    assert_match(/would enable: rail/, out)
    refute_match(/3\. this checkout/, out)
    refute_path_exists @box_b
  end

  def test_receive_refuses_a_scope_taking_the_instance
    crawl_on_box_a
    export("instance")
    _out, err, status = receive(scope: "instance")
    assert_equal 1, status
    assert_match(/the scope takes instance — receive moves sources/, err)
    refute_path_exists @box_b
  end
end
