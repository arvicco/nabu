# frozen_string_literal: true

require "test_helper"
require "nabu/ops/plan_live"

# The live half of the plan census (`rake plans:live`), run here on the
# shared fixture library: the large tables come from the library's own
# statistics, every probe runs read-only, an undeclared full scan of a
# large table is flagged with the table's size, a declared one is listed
# with its reason, and nothing is written.
class PlanLiveTest < Minitest::Test
  def setup
    @config = PlanLibrary.config(scale: 1)
  end

  def test_large_tables_come_from_the_librarys_statistics
    live = plan_live(budget(probes: []), threshold: 50)
    sizes = live.large_tables
    assert_operator sizes.fetch("passages"), :>=, 50
    assert sizes.key?("passages_fts"), "a virtual table is sized by its shadow tables"
    refute sizes.key?("sources"), "a small table is not large"
  end

  # A small table keyed by a large id (the tier table keys by passage
  # id) is sized by its rows, not by its largest key: the statistics
  # table where the file has one, else a count bounded at the threshold.
  def test_a_small_table_with_large_keys_is_not_large
    Dir.mktmpdir do |dir|
      db = SQLite3::Database.new(File.join(dir, "catalog.sqlite3"))
      db.execute("CREATE TABLE runs (first_id INTEGER PRIMARY KEY, last_id INTEGER)")
      db.execute("CREATE TABLE stated (id INTEGER PRIMARY KEY, note TEXT)")
      db.execute("CREATE INDEX stated_note ON stated (note)")
      db.execute("INSERT INTO runs VALUES (5000000, 5000100), (9000000, 9000400)")
      db.execute("INSERT INTO stated VALUES (7000000, 'a'), (7000001, 'b')")
      db.execute("CREATE TABLE big (id INTEGER PRIMARY KEY)")
      db.execute("WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 60) " \
                 "INSERT INTO big SELECT i FROM n")
      db.execute("ANALYZE stated")
      db.close
      sizes = Nabu::Ops::PlanLive.new(config: Struct.new(:db_dir).new(dir), budget: budget(probes: []),
                                      cli: Nabu::CLI, threshold: 50).large_tables
      refute sizes.key?("runs"), "two rows keyed by a passage id are not a large table"
      refute sizes.key?("stated"), "the statistics table counts the rows"
      assert sizes.key?("big"), "a table at the threshold is large"
    end
  end

  def test_an_undeclared_scan_is_flagged_and_a_declared_one_listed
    flagged = plan_live(budget(probes: [%w[list --by-date]]), threshold: 1).run
    refute flagged.clean?
    assert(flagged.lines.any? do |line|
      line.match?(/FLAG.*full scan of date_census \((?:about )?\d+ rows(?: or more)?\)/)
    end, flagged.lines.join("\n"))

    declared = budget(probes: [%w[list --by-date]],
                      scans: [{ "table" => "date_census", "reason" => "the dated census reads its whole small table" }])
    report = plan_live(declared, threshold: 1).run
    assert(report.lines.any? do |line|
      line.include?("declared: date_census — the dated census reads its whole small table")
    end,
           report.lines.join("\n"))
  end

  def test_the_reading_writes_nothing
    before = File.mtime(@config.catalog_path)
    digest = Digest::SHA256.file(@config.catalog_path).hexdigest
    plan_live(budget(probes: [%w[search λόγος --limit 2], %w[status]]), threshold: 100_000).run
    assert_equal digest, Digest::SHA256.file(@config.catalog_path).hexdigest
    assert_equal before, File.mtime(@config.catalog_path)
  end

  # The export probe draws a sample and writes it with a manifest: the
  # live reading points it at a temporary folder of its own, removed
  # afterwards, so the checkout's exports/ is never written.
  def test_the_export_probe_writes_nothing_into_the_checkout
    exports = @config.exports_dir
    before = Dir.exist?(exports) ? Dir.children(exports).sort : []
    temps = Dir.glob(File.join(Dir.tmpdir, "nabu-plans-live*"))
    report = plan_live(budget(probes: [%w[export passages --lang grc --stratum century --per-cell 5 --seed 7
                                          --format csv]]), threshold: 100_000).run
    assert(report.lines.any? { |line| line.start_with?("ok   nabu export passages") }, report.lines.join("\n"))
    assert_equal before, (Dir.exist?(exports) ? Dir.children(exports).sort : []),
                 "the probe wrote into #{exports}"
    assert_equal temps, Dir.glob(File.join(Dir.tmpdir, "nabu-plans-live*")), "the temporary folder is removed"
  end

  private

  def budget(probes:, scans: [])
    surfaces = (Nabu::ReaderCommands::NAMES + Nabu::Ops::PlanBudget::EXTRA_SURFACES).to_h { |name| [name, { "probes" => [] }] }
    probes.each { |argv| (surfaces[argv.first]["probes"] ||= []) << argv }
    probes.map(&:first).uniq.each { |name| surfaces[name]["scans"] = scans }
    Nabu::Ops::PlanBudget.new("large_tables" => [], "surfaces" => surfaces)
  end

  def plan_live(budget, threshold:)
    Nabu::Ops::PlanLive.new(config: @config, budget: budget, cli: Nabu::CLI, threshold: threshold,
                            around: ->(&blk) { with_config(@config, &blk) })
  end

  def with_config(config)
    original = Nabu::Config.method(:load)
    Nabu::Config.define_singleton_method(:load) { |*, **| config }
    yield
  ensure
    Nabu::Config.define_singleton_method(:load, original)
  end
end
