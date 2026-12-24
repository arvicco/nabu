# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "yaml"
require "nabu/ops/run_request_migration"
require "nabu/store/ledger"

# The one migration of the older run records (Nabu::Ops::RunRequestMigration):
# every record under local/config/run_approvals/ becomes a format-3 card
# under local/config/run_requests/, and the old folder goes once every one
# was written and validates — no record left in an old shape, no second
# list. Tested on a public fixture of our own shapes and on a copy of the
# sixteen real records of the owner's box (restricted; on this box a
# missing copy fails, never skips).
class RunRequestMigrationTest < Minitest::Test
  A = Nabu::Ops::RunApprovals
  M = Nabu::Ops::RunRequestMigration
  PUBLIC = Nabu::TestSupport.fixtures("run_requests")
  REAL_SLUG = "run-requests-2026-12-23"
  REAL = Nabu::TestSupport.local_fixtures(REAL_SLUG)

  def setup
    @tmp = Dir.mktmpdir("run-request-migration")
    @local = File.join(@tmp, "local")
    @register = File.join(@tmp, "run-requests.md")
  end

  def teardown
    FileUtils.rm_rf(@tmp)
  end

  def seed(from)
    FileUtils.mkdir_p(File.join(@local, "config"))
    FileUtils.cp_r(File.join(from, "run_approvals"), M.old_dir(@local))
    FileUtils.cp_r(File.join(from, "runs"), File.join(@local, "runs"))
  end

  def gateway = A.new(dir: A.dir(@local), register: @register)

  def migration(supplement: {}, ledger: nil)
    row = ledger ? ->(id) { Nabu::Store::Ledger.run_row(ledger, id) } : ->(_id) {}
    M.new(local_dir: @local, gateway: gateway, supplement: supplement, ledger_row: row)
  end

  def snapshot = Dir.glob(File.join(A.dir(@local), "*.yml")).to_h { |path| [path, File.binread(path)] }

  # -- the public fixture: one record of each older shape ----------------------------

  PUBLIC_SUPPLEMENT = { 1 => { "what" => "First load of beta: 4,000 texts.", "follows" => "a search probe",
                               "queue_row" => "row-9", "changes" => { "documents" => 4000 } } }.freeze

  def test_both_older_shapes_become_cards_and_the_old_folder_goes
    seed(PUBLIC)
    result = migration(supplement: PUBLIC_SUPPLEMENT).run
    assert result.ok, result.lines.join("\n")
    assert_equal "requests migrate: 2 read · 2 written · 2 valid · 0 left in the old shape", result.lines[0]
    assert_equal "removed #{M.old_dir(@local)}/ (2 records)", result.lines[1]
    assert_equal "register rendered: #{@register} (1 asked · 0 answered · 0 running · 1 ended)", result.lines[2]
    refute Dir.exist?(M.old_dir(@local)), "no compatibility folder survives"

    alpha = gateway.find("alpha")
    assert_equal [2, "ended", "succeeded", "indexed 52000 passages (2m01s) (11m40s)", "approve", 7200.0],
                 [alpha.number, alpha.state, alpha.outcome, alpha.outcome_note, alpha.answer.verb, alpha.limit_seconds]
    assert_equal({ "seconds" => 700.0, "of" => 7200.0 }, alpha.used)
    assert_equal [Time.utc(2026, 12, 1, 10, 12, 40), "20261201T100100Z-load-alpha-queued"],
                 [alpha.ended_at, alpha.runs.first.card]
    assert_includes alpha.reconstructed, "asked: not asked — approved directly by the owner with `runs approve`; " \
                                         "whether at a terminal was not recorded"
    assert_includes alpha.reconstructed, "migrated from format 1 (20261201-load-alpha.yml)"

    beta = gateway.find("beta")
    assert_equal [1, "asked", "First load of beta: 4,000 texts.", "a search probe", "row-9"],
                 [beta.number, beta.state, beta.what, beta.follows, beta.queue_row]
    assert_equal "nothing runs; the source stays fetched and unloaded, on queue row row-9", beta.on_no
    assert_match(/\Aat filing: unpriced — the ledger holds no load timing for beta\. The loop's line at filing: first/,
                 beta.basis)
    %w[what changes follows queue_row].each do |field|
      assert_includes beta.reconstructed, "#{field}: supplied at migration from the queue row"
    end
    assert(beta.reconstructed.any? { |line| line.start_with?("the loop's line at filing: first load of beta") })
    assert_equal "beta", gateway.resolve("1", states: %w[asked]).cards.first.name, "the earlier number still finds it"
  end

  def test_a_second_run_finds_nothing_and_changes_no_byte
    seed(PUBLIC)
    assert migration(supplement: PUBLIC_SUPPLEMENT).run.ok
    before = snapshot
    again = migration(supplement: PUBLIC_SUPPLEMENT).run
    assert_equal ["requests migrate: nothing to migrate (2 cards in format 3)"], again.lines
    assert again.ok
    assert_equal before, snapshot

    # An interrupted run (both folders): re-derived from the old one, the
    # same bytes written, then the old folder removed.
    FileUtils.cp_r(File.join(PUBLIC, "run_approvals"), M.old_dir(@local))
    assert migration(supplement: PUBLIC_SUPPLEMENT).run.ok
    assert_equal before, snapshot
    refute Dir.exist?(M.old_dir(@local))
  end

  def test_an_unreadable_record_removes_nothing_and_fails
    seed(PUBLIC)
    File.write(File.join(M.old_dir(@local), "20261202-load-beta.yml"), "id: [unclosed\n")
    result = migration.run
    refute result.ok
    assert_match(/20261202-load-beta\.yml does not read .* — nothing written, nothing removed/, result.lines.last)
    assert_equal 2, Dir.glob(File.join(M.old_dir(@local), "*.yml")).size
    refute Dir.exist?(A.dir(@local)), "no card written"
  end

  def test_a_run_whose_card_is_absent_is_never_guessed
    seed(PUBLIC)
    FileUtils.rm(Dir.glob(File.join(@local, "runs", "*.json")))
    result = migration.run
    refute result.ok
    assert_match(/its run 20261201T100100Z-load-alpha-queued has no run card .* refuses rather than guess/,
                 result.lines.last)
    assert Dir.exist?(M.old_dir(@local))
  end

  def test_the_dry_run_prints_the_table_and_writes_nothing
    seed(PUBLIC)
    result = migration(supplement: PUBLIC_SUPPLEMENT).run(dry_run: true)
    assert result.ok
    assert_includes result.lines, "| 1 | 20261202-load-beta | beta | load · beta | asked | — | — | — of 2h |"
    assert_includes result.lines,
                    "| 2 | 20261201-load-alpha | alpha | load · alpha | ended | succeeded | 2026-12-01T10:12:40Z | " \
                    "11m40s of 2h |"
    refute Dir.exist?(A.dir(@local))
    assert Dir.exist?(M.old_dir(@local))
  end

  # -- the sixteen real records ------------------------------------------------------

  # name → [state, outcome, ended_at (UTC), used seconds] — the design
  # note's table of the sixteen, as they are after the migration.
  REAL_ROWS = {
    "wellcome" => ["ended", "succeeded", "2026-12-08T05:11:34Z", 8814.917],
    "crawl-arak29-bible" => ["ended", "succeeded", "2026-12-12T07:47:38Z", 5472.316],
    "crawl-nrich-geumseokmun" => ["ended", "succeeded", "2026-12-12T20:47:27Z", 52_256.972],
    "tlhdig" => ["ended", "withdrawn", "2026-12-12T20:37:10Z", 0.0],
    "tlhdig-2" => ["ended", "succeeded", "2026-12-13T03:15:37Z", 5915.797],
    "tlhdig-3" => ["ended", "cancelled", "2026-12-13T01:30:59Z", 0.0],
    "crawl-hawramani-lexicon" => ["ended", "stopped", "2026-12-18T19:12:31Z", 396_032.177],
    "crawl-hawramani-lexicon-2" => ["ended", "succeeded", "2026-12-21T23:56:01Z", 109_578.674],
    "oracc" => ["ended", "succeeded", "2026-12-23T06:15:14Z", 489.104],
    "lnb-newspapers" => ["ended", "succeeded", "2026-12-23T06:06:32Z", 3574.671],
    "mitra-parallel" => ["ended", "succeeded", "2026-12-23T18:42:37Z", 808.988],
    "skvr" => ["asked", nil, nil, nil],
    "erab" => ["asked", nil, nil, nil],
    "giellalt-corpus" => ["asked", nil, nil, nil],
    "ud" => ["ended", "withdrawn", "2026-12-23T09:18:51Z", 0.0],
    "vnsk" => ["asked", nil, nil, nil]
  }.freeze

  def real!
    skip "restricted fixture #{REAL_SLUG} absent (a public clone)" unless Nabu::TestSupport.local_fixtures?(REAL_SLUG)

    seed(REAL)
    previous = ENV.fetch("TZ", nil)
    ENV["TZ"] = "Europe/Berlin" # the box's zone the ledger's local times were written in
    migration(supplement: YAML.safe_load_file(File.join(REAL, "supplement.yml")),
              ledger: File.join(REAL, "history.sqlite3")).run
  ensure
    ENV["TZ"] = previous
  end

  def test_the_sixteen_real_records_sixteen_in_sixteen_out
    result = real!
    assert result.ok, result.lines.join("\n")
    assert_equal "requests migrate: 16 read · 16 written · 16 valid · 0 left in the old shape", result.lines[0]
    assert_equal "removed #{M.old_dir(@local)}/ (16 records, .lock)", result.lines[1]
    assert_equal "register rendered: #{@register} (4 asked · 0 answered · 0 running · 12 ended)", result.lines[2]
    refute Dir.exist?(M.old_dir(@local))

    cards = gateway.all.sort_by(&:number)
    assert_equal (1..16).to_a, cards.map(&:number), "every old number survives as the earlier number"
    rows = cards.to_h do |card|
      [card.name, [card.state, card.outcome, card.ended_at&.iso8601, card.used && card.used["seconds"]]]
    end
    assert_equal REAL_ROWS, rows
    cards.each { |card| assert_empty A.problems(YAML.safe_load_file(card.path)), card.name }
    assert(cards.all?(&:reconstructed), "every card says what was reconstructed")
  end

  def test_the_real_records_carry_the_supplement_and_the_outcome_notes
    assert real!.ok
    supplement = YAML.safe_load_file(File.join(REAL, "supplement.yml"))
    skvr = gateway.find("skvr")
    assert_equal supplement.dig(12, "queue_row"), skvr.queue_row
    assert_equal "a search probe, then the source is wired, placed on the Uralic shelf and the site refreshed",
                 skvr.follows
    assert_equal({ "documents" => 89_247, "passages_note" => "an estimated 1.5 to 2.5 million lines (one passage " \
                                                             "per line)" }, skvr.changes)
    assert_includes skvr.reconstructed, "changes.disk_bytes: not recorded at filing (priced at the first re-price)"
    assert_equal supplement.dig(14, "decision"), gateway.find("giellalt-corpus").decision
    refute_nil gateway.find("giellalt-corpus").decision
    assert_equal "moot: ran outside the request (`sync ud --parse-only`, ledger run 9912, 3m59s, succeeded)",
                 gateway.find("ud").outcome_note
    revoked = YAML.safe_load_file(gateway.find("tlhdig-3").path)
    assert_equal %w[cancelled no], [revoked["outcome"], revoked.dig("answer", "cancelled", "verb")]
    assert_equal 5_939_759, gateway.find("wellcome").changes["passages"]
    hawramani = gateway.find("crawl-hawramani-lexicon")
    assert_equal ["stopped", 54_165], [hawramani.outcome, hawramani.changes["held"]]
  end
end
