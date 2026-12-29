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
    # The transport drive, as a mounted volume under a scratch volumes
    # directory (Discovery's environment seam stands in for /Volumes).
    @vol = File.join(@tmp, "vol")
    @drive = File.join(@vol, "Drive", "nabu-move")
    FileUtils.mkdir_p(@vol)
    @volumes_env = ENV.fetch(Nabu::Ops::Reconstruction::Discovery::ENV_VAR, nil)
    ENV[Nabu::Ops::Reconstruction::Discovery::ENV_VAR] = @vol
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
    ENV[Nabu::Ops::Reconstruction::Discovery::ENV_VAR] = @volumes_env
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
    name = RunRequestSeed.answered!(approvals, kind: "crawl", scope: "rail", hours: 8, words: "crawl rail for a day")
    @approval = approvals.find(name).id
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
    assert_includes out, "on the receiving box, in a fresh clone's checkout, with this drive plugged in: " \
                         "`bin/nabu reconstruct receive` — it finds the export on the mounted drive (here: #{@drive})"
    refute_match(/\bDEST\b/, out, "the closing lines name the real folder, never the placeholder")
    refute_includes out, "rsync -a DEST/", "the whole library is received by one command"
    assert_path_exists File.join(tree(@drive), "a.xml")
    # The whole export is the second backup copy: checked against the
    # live tree and recorded in the backup ledger as a verified transfer.
    assert_match(/^second copy: verified — all \d+ files present when the copy began are on the drive/, out)
    assert_match(/^  verify: \d+ path\(s\), .* in /, err)
    ledger = Nabu::Store::Ledger.connect(@config.history_path)
    row = ledger[:backup_runs].first
    assert_equal ["transfer", @drive, true], [row[:kind], row[:target], row[:verified]]
  ensure
    ledger&.disconnect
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
    assert_includes err, "on the mounted drives: no export"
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

  # --- no path from the operator: the export is found on the mounted drives --

  # The operator's failed first receive (2026-12-10): a runbook's shell
  # placeholder in single quotes reached the tool as a literal "$D", and
  # the tool answered with a bare "no record" line.
  def test_receive_with_no_argument_finds_the_export_on_the_mounted_drive
    whole_library_on_box_a
    export_whole
    out, err, status = on_box(@box_a) { run_cli(["reconstruct", "receive", "--root", @box_b]) }

    assert_nil status, err
    first = out.lines.first.chomp
    assert_match(/\Areconstruct receive: the export on the mounted drive: #{Regexp.escape(@drive)} — \d{4}-\d\d-\d\d, /,
                 first)
    assert first.end_with?(", the whole library"), first
    assert_path_exists File.join(tree(@box_b), "a.xml")
    assert_path_exists File.join(@box_b, "reconstruction-manifest.yml")
  end

  def test_receive_with_no_argument_lists_several_exports_and_stops
    whole_library_on_box_a
    export_whole
    other = File.join(@vol, "Spare", "nabu-old")
    FileUtils.mkdir_p(File.dirname(other))
    FileUtils.cp_r(@drive, other)
    out, err, status = on_box(@box_a) { run_cli(["reconstruct", "receive", "--root", @box_b]) }

    assert_equal 1, status
    assert_empty out
    assert_match(/\Areconstruct receive: 2 exports are on the mounted drives — name the one to take:/, err)
    [@drive, other].each do |dest|
      assert_match(/^    #{Regexp.escape(dest)} — \d{4}-\d\d-\d\d, .*, the whole library$/, err)
    end
    assert_includes err, "e.g. bin/nabu reconstruct receive #{@drive}"
    refute_path_exists tree(@box_b), "nothing copied"
  end

  def test_receive_with_no_argument_and_no_export_names_the_volumes_looked_at
    FileUtils.mkdir_p(File.join(@vol, "Drive"))
    out, err, status = on_box(@box_a) { run_cli(["reconstruct", "receive", "--root", @box_b]) }

    assert_equal 1, status
    assert_empty out
    assert_includes err, "reconstruct receive: no export is on a mounted drive — looked on #{File.join(@vol, 'Drive')}"
  end

  def test_an_unexpanded_shell_placeholder_is_named_and_the_drives_listed
    whole_library_on_box_a
    export_whole
    out, err, status = on_box(@box_a) { run_cli(["reconstruct", "receive", "$D", "--root", @box_b]) }

    assert_equal 1, status
    assert_empty out
    lines = err.lines.map(&:chomp)
    assert_match(/\Areconstruct receive: "\$D" was not expanded by the shell \(single quotes keep a \$ as typed\)/,
                 lines[0])
    refute_includes err, "no record at"
    assert_equal "  on the mounted drives:", lines[1]
    assert_match(/^    #{Regexp.escape(@drive)} — /, lines[2])
    refute_path_exists tree(@box_b)
  end

  def test_a_folder_that_does_not_exist_is_named_and_the_drives_listed
    gone = File.join(@tmp, "no-such-folder")
    _out, err, status = on_box(@box_a) { run_cli(["reconstruct", "receive", gone, "--root", @box_b]) }

    assert_equal 1, status
    assert_match(/\Areconstruct receive: there is no folder #{Regexp.escape(gone)}\n/, err)
    assert_includes err, "  on the mounted drives: no export — "
  end

  def test_a_scoped_receive_finds_only_an_export_of_its_scope
    crawl_on_box_a
    whole = File.join(@vol, "Other", "whole")
    on_box(@box_a) { run_cli(["reconstruct", "backupset", "--whole", "--export", whole]) }
    export
    out, err, status = on_box(@box_a) { run_cli(["reconstruct", "receive", "--scope", "rail", "--root", @box_b]) }

    assert_nil status, err
    assert_match(/\Areconstruct receive: the export on the mounted drive: #{Regexp.escape(@drive)} — .*, scoped: rail$/,
                 out.lines.first.chomp)
    assert_path_exists File.join(tree(@box_b), "a.xml")
  end

  def test_check_with_no_argument_checks_the_drives_copy_it_finds
    crawl_on_box_a
    export
    out, err, status = on_box(@box_a) { run_cli(["reconstruct", "check", "--scope", "rail"]) }

    assert_nil status, err
    assert_match(/\Areconstruct check: the export on the mounted drive: #{Regexp.escape(@drive)} — /, out)
    assert_includes out, "checking the drive's copy against its record"
    assert_includes out, "ok         canonical/rail"
  end

  def test_check_of_an_unexpanded_placeholder_is_named_and_the_drives_listed
    _out, err, status = on_box(@box_a) { run_cli(["reconstruct", "check", "$D/reconstruction-manifest.yml"]) }

    assert_equal 1, status
    assert_match(%r{\Areconstruct check: "\$D/reconstruction-manifest.yml" was not expanded by the shell},
                 err)
    assert_includes err, "on the mounted drives: no export"
  end

  # Ctrl-C on a receive: a re-run continues (rsync, the record re-checked),
  # so the line says so — not the generic "starts fresh".
  def test_an_interrupted_receive_says_a_re_run_continues
    whole_library_on_box_a
    export_whole
    original = Nabu::Ops::Reconstruction::Receive.instance_method(:copy!)
    Nabu::Ops::Reconstruction::Receive.send(:define_method, :copy!) { |_items| raise Interrupt }
    _out, err, status = on_box(@box_a) { run_cli(["reconstruct", "receive", "--root", @box_b]) }

    assert_equal 130, status
    assert_includes err, "interrupted — run the same command again: it checks the drive again and continues " \
                         "the copy; what already arrived is not copied twice"
    refute_includes err, "starts fresh"
  ensure
    Nabu::Ops::Reconstruction::Receive.send(:define_method, :copy!, original)
  end

  # Ctrl-C on an export: a re-run to the same folder resumes (rsync -a
  # --delete per entry), so the line says so. A plain card keeps the
  # generic line.
  def test_an_interrupted_export_says_a_re_run_continues
    crawl_on_box_a
    original = Nabu::Ops::Reconstruction::Transfer.instance_method(:run!)
    Nabu::Ops::Reconstruction::Transfer.send(:define_method, :run!) { raise Interrupt }
    _out, err, status = on_box(@box_a) { run_cli(["reconstruct", "backupset", "--whole", "--export", @drive]) }

    assert_equal 130, status
    assert_includes err, "interrupted — run the same command again: the copy continues where it stopped; " \
                         "what already arrived is not copied twice"
    refute_includes err, "starts fresh"
    assert_includes Nabu::CLI.interrupted_line(%w[reconstruct backupset --whole]), "starts fresh"
    assert_includes Nabu::CLI.interrupted_line(%w[reconstruct backupset --export=/x]), "the copy continues"
  ensure
    Nabu::Ops::Reconstruction::Transfer.send(:define_method, :run!, original)
  end

  # A hard kill mid-copy can leave rsync's temp file (".NAME.XXXXXX")
  # beside the file it was writing; the re-run sweeps it before the
  # after-copy check, which would otherwise read the tree as mismatched.
  def test_a_re_run_receive_sweeps_rsync_temp_files_a_killed_copy_left
    whole_library_on_box_a
    export_whole
    receive_whole
    FileUtils.rm(File.join(tree(@box_b), "a.xml"))
    File.write(File.join(tree(@box_b), ".a.xml.mqZLKK9c3a"), "<a")
    File.write(File.join(@box_b, "local", ".vectors.sqlite3.Xy12Ab"), "vec")

    out, err, status = receive_whole
    assert_nil status, err
    refute_path_exists File.join(tree(@box_b), ".a.xml.mqZLKK9c3a")
    refute_path_exists File.join(@box_b, "local", ".vectors.sqlite3.Xy12Ab")
    assert_includes out, "removed 2 leftover temp file(s) of an interrupted copy"
    assert_path_exists File.join(tree(@box_b), "a.xml")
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
    approval = RunApprovals.new(dir: File.join(@drive, "local", "config", "run_requests")).find(@approval)
    assert_equal ["carried", nil], [approval.runs.first.ending, approval.runs.first.pid]
    refute_path_exists File.join(@drive, "local", "trickle"), "no pid file, no seen mark"
    assert_equal({ "held" => 2, "settled" => 2 }, record["crawls"]["rail"].slice("held", "settled"))
    assert_includes out, "on the receiving box, in its checkout, with this drive plugged in: " \
                         "`bin/nabu reconstruct receive --scope rail` — it finds the export on the mounted drive " \
                         "(here: #{@drive})"
    assert_equal "rail", record["scope"], "the record names the scope its export took"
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
    assert_equal ["crawl rail for a day", "carried"], [approval.answer.words, approval.runs.first.ending]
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
    verify = "bin/nabu reconstruct verify --against #{@drive}/reconstruction-manifest.yml --scope rail --strict"
    assert_match(/^  after the load: #{Regexp.escape(verify)}$/, out, "the verify names the drive's real record")
    assert_equal 2, Dir.glob(File.join(tree(@box_b), "*.xml")).size, "nothing was started"
  end

  def test_a_second_receive_copies_nothing
    crawl_on_box_a
    export
    receive
    paths = %w[canonical local/runs local/config/run_requests local/config/profile.yml]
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
    assert_match(/the scope takes instance — receive --scope moves sources/, err)
    refute_path_exists @box_b
  end

  # --- a source fetched under a recorded licence grant ------------------------

  GRANTED_RAIL = <<~YAML
    rail:
      adapter: TransferCommandCrawlAdapter
      wired: true
      grant_required: true
      grant:
        terms: one delivery, research use only
        request_hint: ask the source
  YAML

  # Box A holds rail under a recorded grant, with its provenance.
  def grant_rail_on_box_a
    File.write(@config.sources_path, GRANTED_RAIL)
    FileUtils.mkdir_p(File.dirname(@config.grants_path))
    File.write(@config.grants_path, YAML.dump("grants" => [{ "source" => "rail", "how" => "typed",
                                                             "at" => "2026-07-23",
                                                             "terms" => "one delivery, research use only" }]))
    File.write(File.join(@config.local_dir, "config", "grants-provenance.yml"),
               "rail:\n  grantor: the source\n  date: '2026-07-20'\n")
  end

  def granted_on?(box)
    Nabu::GrantGate.new(ledger: nil, grants_path: File.join(box, "local", "config", "grants.yml"))
                   .acknowledged?("rail")
  end

  # The scoped copy leaves local/ behind, so the grant must travel in the
  # record: without it `runs start load rail` is refused on the receiver
  # ("fetch requires a GRANT this public clone does not carry").
  def test_a_scoped_receive_records_the_carried_grant_and_its_provenance
    crawl_on_box_a
    grant_rail_on_box_a
    export
    assert_equal "typed", record.dig("grants", "rail", "grant", "how")

    out, err, status = receive
    assert_nil status, err
    assert granted_on?(@box_b), "the grant arrived through the gateway"
    assert_match(/recorded the licence grant of rail \(carried by the copy\)/, out)
    provenance = YAML.safe_load_file(File.join(@box_b, "local", "config", "grants-provenance.yml"))
    assert_equal({ "grantor" => "the source", "date" => "2026-07-20" }, provenance["rail"])

    again, = receive
    refute_match(/recorded the licence grant/, again, "a second receive records nothing twice")
  end

  # A drill into a scratch tree (--root): the enable step of a private
  # grant-gated source reads the RECEIVING tree's grants — the one the copy
  # just wrote — never the grants of the checkout the command runs from.
  def test_a_root_receive_enables_against_the_receiving_trees_grants
    crawl_on_box_a
    grant_rail_on_box_a
    File.write(@config.sources_path, GRANTED_RAIL.sub("  grant_required: true\n",
                                                      "  grant_required: true\n  availability: blocked\n"))
    export
    FileUtils.rm_f(@config.grants_path) # the running checkout holds no grant of its own

    out, err, status = with_stdin_not_a_tty { receive }
    assert_nil status, err
    assert granted_on?(@box_b)
    assert_match(/rail: grant already acknowledged — enabling/, out)
    refute_match(/fetch requires a GRANT/, out + err.to_s)
    refute_path_exists @config.grants_path, "nothing is written into the running checkout's instance"
  end

  def with_stdin_not_a_tty
    original = $stdin
    $stdin = StringIO.new("")
    yield
  ensure
    $stdin = original
  end

  # --- the whole library, received in one command ----------------------------

  # Box A as a whole library: the crawl tree with an attic inside it, the
  # instance (with the grant and the vectors inside it), the working notes.
  def whole_library_on_box_a
    crawl_on_box_a
    grant_rail_on_box_a
    FileUtils.mkdir_p(File.join(tree(@box_a), ".attic"))
    File.write(File.join(tree(@box_a), ".attic", "gone.xml"), "<gone/>")
    File.write(@config.vectors_path, "vectors")
    FileUtils.mkdir_p(File.join(@box_a, ".docs", "plans"))
    File.write(File.join(@box_a, ".docs", "plans", "board.md"), "# board\n")
  end

  def export_whole
    on_box(@box_a) { run_cli(["reconstruct", "backupset", "--whole", "--export", @drive]) }
  end

  def receive_whole(*extra)
    on_box(@box_a) { run_cli(["reconstruct", "receive", @drive, "--root", @box_b, *extra]) }
  end

  def with_free_bytes(bytes)
    original = CLI.method(:free_bytes)
    CLI.define_singleton_method(:free_bytes) { |_path| bytes }
    yield
  ensure
    CLI.define_singleton_method(:free_bytes, original)
  end

  def test_the_whole_library_is_received_in_one_command
    whole_library_on_box_a
    _out, err, status = export_whole
    assert_nil status, err
    assert_equal true, record["whole"]
    assert_operator record.dig("db", "bytes"), :>, 0, "the record names the databases' size"
    assert_includes record["trees"].map { |t| t["path"] }, ".docs"

    out, err, status = receive_whole
    assert_nil status, err
    %w[canonical/rail local .docs].each do |rel|
      assert_equal Manifest.digest(File.join(@drive, rel)), Manifest.digest(File.join(@box_b, rel)), rel
    end
    assert_equal "vectors", File.read(File.join(@box_b, "local", "vectors.sqlite3")), "the vectors ride in local/"
    refute_includes record["trees"].map { |t| t["path"] }, "db/vectors.sqlite3", "no separate vectors entry"
    assert_equal "<gone/>", File.read(File.join(tree(@box_b), ".attic", "gone.xml")), "the attic is copied"
    assert_path_exists File.join(@box_b, "reconstruction-manifest.yml"), "the record lands beside db/"
    assert granted_on?(@box_b), "the grant came with local/"
    order = ["1. the drive's copy against its record", "2. the copy", "3. this checkout against the record",
             "4. next"]
    lines = out.lines.map(&:strip)
    positions = order.map { |text| lines.index { |line| line.start_with?(text) } }
    assert positions.all?, "every step is reported: #{out}"
    assert_equal positions.sort, positions
    assert_match(/^  bundle exec rake tools:embed tools:hooks$/, out)
    assert_match(%r{^  bin/nabu rebuild }, out)
    assert_match(%r{^  bin/nabu reconstruct verify --against reconstruction-manifest.yml --strict$}, out)
    assert_match(/^  receive: \d+ path\(s\), .* in /, err, "the copy shows its live line")
    refute_path_exists File.join(@box_b, "db", "catalog.sqlite3"), "nothing was run"
  end

  # An export written before the vectors moved into local/: they travel as
  # their own tree at db/vectors.sqlite3 (kind "vectors"), and local/ does
  # not hold them. Rewrites the drive and its record into that shape.
  def make_the_export_an_old_generation_one
    FileUtils.mkdir_p(File.join(@drive, "db"))
    File.rename(File.join(@drive, "local", "vectors.sqlite3"), File.join(@drive, "db", "vectors.sqlite3"))
    old = record
    trees = old["trees"].map do |tree|
      tree["path"] == "local" ? tree.merge(Manifest.digest(File.join(@drive, "local"))) : tree
    end
    vectors = { "path" => "db/vectors.sqlite3", "kind" => "vectors" }
    trees.insert(1, vectors.merge(Manifest.digest(File.join(@drive, "db", "vectors.sqlite3"))))
    Manifest.write(old.merge("trees" => trees), File.join(@drive, Nabu::Ops::Reconstruction::Transfer::MANIFEST_FILE))
  end

  def test_an_old_generation_whole_export_lands_the_vectors_at_their_local_home
    whole_library_on_box_a
    export_whole
    make_the_export_an_old_generation_one

    out, err, status = receive_whole
    assert_nil status, err
    assert_equal "vectors", File.read(File.join(@box_b, "local", "vectors.sqlite3"))
    refute_path_exists File.join(@box_b, "db", "vectors.sqlite3"), "never at the old place"
    after = out[out.index("3. this checkout")..]
    assert_match(%r{^  ok +db/vectors\.sqlite3$}, after, "found at its home after the copy")
    assert_match(%r{^  db/vectors\.sqlite3 -> local/vectors\.sqlite3  — }, out, "the plan names where it lands")

    again, err, status = receive_whole
    assert_nil status, err
    assert_match(/copied 0 file\(s\) — already here, nothing to copy/, again, "a re-run copies nothing twice")

    checked, err, status = on_box(@box_a) { run_cli(["reconstruct", "check", @drive, "--root", @box_b]) }
    assert_nil status, err
    refute_match(/ABSENT|MISMATCH/, checked)
  end

  # A scoped receive never takes the instance — an old record's vectors
  # tree included.
  def test_an_old_generation_scoped_receive_leaves_the_vectors_behind
    crawl_on_box_a
    File.write(@config.vectors_path, "vectors")
    export_whole
    make_the_export_an_old_generation_one

    _out, err, status = receive
    assert_nil status, err
    refute_path_exists File.join(@box_b, "local", "vectors.sqlite3")
    refute_path_exists File.join(@box_b, "db", "vectors.sqlite3")
  end

  # Interrupted mid-copy (a file of the copy missing here, nothing else
  # changed), the same command continues: only what is missing is copied.
  def test_an_interrupted_whole_receive_continues_when_run_again
    whole_library_on_box_a
    export_whole
    receive_whole
    FileUtils.rm(File.join(tree(@box_b), "a.xml"))
    FileUtils.rm_rf(File.join(@box_b, ".docs"))
    FileUtils.rm(File.join(@box_b, "reconstruction-manifest.yml"))

    out, err, status = receive_whole
    assert_nil status, err
    assert_match(/copied 2 file\(s\)/, out)
    assert_path_exists File.join(tree(@box_b), "a.xml")
    assert_path_exists File.join(@box_b, "reconstruction-manifest.yml")

    again, = receive_whole
    assert_match(/copied 0 file\(s\) — already here, nothing to copy/, again)
  end

  def test_a_whole_receive_refuses_a_checkout_that_holds_a_library
    whole_library_on_box_a
    export_whole
    FileUtils.mkdir_p(File.join(@box_b, "db"))
    File.write(File.join(@box_b, "db", "catalog.sqlite3"), "")

    _out, err, status = receive_whole
    assert_equal 1, status
    assert_match(/\Areconstruct receive: this checkout already holds a library/, err.lines.last)
    refute_path_exists tree(@box_b)
  end

  def test_a_whole_receive_refuses_a_checkout_with_an_instance_of_its_own
    whole_library_on_box_a
    export_whole
    FileUtils.mkdir_p(File.join(@box_b, "local", "config"))
    File.write(File.join(@box_b, "local", "config", "lect_rulings.yml"), "own: rulings\n")

    _out, err, status = receive_whole
    assert_equal 1, status
    assert_match(%r{holds an instance of its own: 1 file\(s\) under local/ the drive does not carry },
                 err)
    assert_includes err, "(e.g. local/config/lect_rulings.yml)"
    refute_path_exists tree(@box_b)
  end

  # Room for the copy AND the rebuild after it (the record's database
  # figure, with the rebuild's headroom) — one line, nothing copied.
  def test_a_whole_receive_refuses_a_volume_without_room_for_the_copy_and_the_rebuild
    whole_library_on_box_a
    export_whole
    copy = record["trees"].sum { |t| t["bytes"].to_i }

    _out, err, status = with_free_bytes(copy + 1) { receive_whole }
    assert_equal 1, status
    line = err.lines.last
    assert_match(/has \S+ \S+ free; the copy still needs \S+ \S+ \(of \S+ \S+\) and the rebuild after it ≈ /, line)
    assert_match(/1\.25× the carried record: the reference box's databases\) — \S+ \S+ short$/, line)
    refute_match(/\.rb:\d+/, err, "no stack trace")
    refute_path_exists tree(@box_b)
  end

  # A record written before exports said `whole:` is judged by its shape:
  # the instance carried and no attic-only entry is what a whole export
  # always wrote.
  def test_a_record_that_predates_the_whole_flag_is_judged_by_its_shape
    receive = Nabu::Ops::Reconstruction::Receive
    shaped = { "trees" => [{ "path" => "local" }, { "path" => "canonical/rail" }] }

    assert receive.whole_record?(shaped)
    refute receive.whole_record?(shaped.merge("whole" => false))
    refute receive.whole_record?("trees" => [{ "path" => "local" }, { "path" => "canonical/x/.attic" }])
    refute receive.whole_record?("trees" => [{ "path" => "canonical/rail" }])
  end

  # --- a scoped card sizes its scope; a scoped verify counts its scope -------

  def test_a_scoped_card_sizes_only_its_scope
    whole_library_on_box_a
    sized = []
    original = Nabu::Shell.method(:run)
    Nabu::Shell.define_singleton_method(:run) do |*argv|
      sized << argv.last if argv.first == "du"
      original.call(*argv)
    end
    out, err, status = on_box(@box_a) { run_cli(["reconstruct", "backupset", "--whole", "--scope", "rail"]) }

    assert_nil status, err
    assert_equal [tree(@box_a)], sized, "only the scope's path is measured"
    assert_match(/scope: rail — 1 of 3 paths/, out)
  ensure
    Nabu::Shell.define_singleton_method(:run, original)
  end

  def test_a_scoped_verify_counts_the_scope_in_its_presence_line
    File.write(@config.sources_path, "rail:\n  adapter: #{TransferCommandCrawlAdapter.name}\n  wired: true\n" \
                                     "other:\n  adapter: TestAdapter\n  wired: true\n")
    crawl_on_box_a
    export
    out, err, status = on_box(@box_a) do
      run_cli(["reconstruct", "verify", "--against", File.join(@drive, "reconstruction-manifest.yml"),
               "--scope", "rail"])
    end

    assert_nil status, err
    assert_match(/^presence: 1 live source\(s\) in the scope; /, out)
    refute_match(/^presence: 2 live sources/, out)
  end

  # --- the combined set: one command, its attic-only entries after ----------

  # Box A's combined set: the instance, the rail crawl tree and the attic
  # of a source whose tree is re-synced, not carried.
  def combined_set_on_box_a
    crawl_on_box_a
    File.write(@config.sources_path, "rail:\n  adapter: #{TransferCommandCrawlAdapter.name}\n  wired: true\n" \
                                     "other:\n  adapter: TestAdapter\n  wired: true\n")
    FileUtils.mkdir_p(File.join(@box_a, "canonical", "other", ".attic"))
    File.write(File.join(@box_a, "canonical", "other", ".attic", "gone.xml"), "<gone/>")
    on_box(@box_a) { run_cli(["reconstruct", "backupset", "--export", @drive, "--no-sizes"]) }
  end

  def test_the_combined_set_export_names_the_receive_never_a_typed_rsync
    out, err, status = combined_set_on_box_a
    assert_nil status, err
    assert_includes out, "`bin/nabu reconstruct receive`"
    assert_includes out, "`bin/nabu reconstruct receive --attics`"
    refute_includes out, "rsync -a", "the combined set is restored by its own command"
  end

  # The combined set comes in by one command into a fresh clone, its
  # attic-only entries aside (a restored attic alone would make the
  # source's directory non-empty, and its first fetch wants an empty one);
  # after the source's first sync, `--attics` brings them.
  def test_the_combined_set_is_received_in_one_command_with_its_attics_after
    combined_set_on_box_a
    out, err, status = receive_whole
    assert_nil status, err
    %w[local canonical/rail].each do |rel|
      assert_equal Manifest.digest(File.join(@drive, rel)), Manifest.digest(File.join(@box_b, rel)), rel
    end
    refute_path_exists File.join(@box_b, "canonical", "other"), "the attic-only entry waits"
    assert_path_exists File.join(@box_b, "reconstruction-manifest.yml"), "the record lands beside db/"
    assert_match(/the combined set, its attic-only entries aside, from .* into #{Regexp.escape(@box_b)}/, out)
    assert_includes out, "bin/nabu reconstruct receive #{@drive} --attics"

    _out, err, status = receive_whole("--attics")
    assert_equal 1, status, "an attic before its source's first sync is refused"
    assert_match(/other has no tree here yet — sync it first/, err)

    FileUtils.mkdir_p(File.join(@box_b, "canonical", "other"))
    File.write(File.join(@box_b, "canonical", "other", "a.txt"), "synced")
    out, err, status = receive_whole("--attics")
    assert_nil status, err
    assert_equal "<gone/>", File.read(File.join(@box_b, "canonical", "other", ".attic", "gone.xml"))
    assert_includes out, "bin/nabu reconstruct verify --against reconstruction-manifest.yml --strict"
  end

  def test_attics_is_refused_for_a_whole_copy_and_a_scope
    whole_library_on_box_a
    export_whole
    _out, err, status = receive_whole("--attics")
    assert_equal 1, status
    assert_match(/--attics takes the attic-only entries of a combined set/, err)
  end
end
