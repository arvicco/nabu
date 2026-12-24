# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "yaml"
require "nabu/ops/run_requests"
require "nabu/ops/run_request_migration"
require "nabu/store/ledger"

# The register of run requests (Nabu::Ops::RunRequests): ONE renderer for
# the file the settings overlay names and for `bin/nabu requests` in the
# terminal — asked, answered, running (cards) and ended (a table).
class RunRequestsTest < Minitest::Test
  A = Nabu::Ops::RunApprovals
  R = Nabu::Ops::RunRequests
  S = RunRequestSeed
  REAL_SLUG = "run-requests-2026-12-23"
  REAL = Nabu::TestSupport.local_fixtures(REAL_SLUG)
  TODAY = Date.new(2026, 12, 23)

  def setup
    @tmp = Dir.mktmpdir("run-requests-render")
    @now = Time.utc(2026, 12, 23, 7, 0, 0)
  end

  def teardown
    FileUtils.rm_rf(@tmp)
  end

  def gateway(register: nil) = A.new(dir: A.dir(File.join(@tmp, "local")), now: -> { @now }, register: register)

  def render(gate: nil) = R.new.render(gateway.all, gate: gate, today: TODAY)

  def test_an_asked_card_says_what_why_changes_estimate_limit_yes_no_and_follows
    S.ask!(gateway, kind: "load", scope: "skvr", what: "First load of the Old Poems (SKVR): 89,247 songs.",
                    changes: { "documents" => 89_247, "disk_bytes" => 1_900_000_000 }, estimate_seconds: 1980.0,
                    basis: "first load: parse sampled 60s", queue_row: "row-3", follows: "a search probe")
    text = render
    assert_includes text, <<~CARD
      ### skvr — first load of the Old Poems
      asked by the loop 2026-12-23 · queue row row-3 · expires at the next gate
      - **What:** First load of the Old Poems (SKVR): 89,247 songs.
      - **Why asked:** priced over the line.
      - **What it changes:** 89,247 documents; disk: 1.9 GB.
      - **Estimate:** ~33m — first load: parse sampled 60s.
      - **Limit:** 2h — three times the estimate.
      - **Yes:** starts at once: `sync skvr --parse-only`; the log path is printed; the alarm rings when it ends.
      - **No:** nothing runs; the source stays fetched and unloaded, on queue row row-3.
      - **Follows by itself:** a search probe.
      - **Answer:** `bin/nabu yes skvr` · `bin/nabu no skvr`
    CARD
    assert_match(/^## Asked \(1\)$/, text)
    assert_match(/^## Answered \(0\)$/, text)
    assert_match(/^## Running \(0\)$/, text)
    assert_match(/^## Ended \(0\) — since the last gate: 0 · earlier: 0$/, text)
    assert_match(/a job priced over the line \(30 minutes\) is asked unless it fits the phase's allowance for longer /,
                 text)
    assert_match(/allowance for longer jobs \(1h a phase, counted from the last gate; none used\); a job priced /, text)
    assert_match(/over the allowance is always asked\./, text)
    used = R.new(used_seconds: 42 * 60).render([], gate: nil, today: TODAY)
    assert_match(/\(1h a phase, counted from the last gate; 42m used\)/, used)
  end

  def test_a_basket_is_a_heading_with_its_total_then_its_items
    %w[skvr erab].each do |scope|
      S.ask!(gateway, kind: "load", scope: scope, basket: "first-loads-2026-12-23", estimate_seconds: 1200.0)
    end
    text = render
    assert_includes text, "### basket first-loads-2026-12-23 — 2 item(s), estimate 40m in all"
    assert_match(/^#### skvr — load the test source$\n.*^#### erab — /m, text)
  end

  def test_the_ended_table_counts_from_the_gate_newest_first
    S.ask!(gateway, kind: "load", scope: "old")
    gateway.withdraw!("old", reason: "moot", started_by: "loop", terminal: false)
    @now += 3600
    gate = { "at" => @now, "tally_seconds" => 0.0 }
    @now += 60
    S.ask!(gateway, kind: "crawl", scope: "new")
    gateway.answer_no!("crawl-new", started_by: "owner", terminal: true)
    text = render(gate: gate)
    assert_match(/^## Ended \(2\) — since the last gate: 1 · earlier: 1$/, text)
    assert_includes text, <<~ROWS
      | crawl-new | — | crawl new | loop 12-23 · no 12-23 | refused | refused by the owner | — |
      | old | — | load old | loop 12-23 · not answered | withdrawn | withdrawn by the loop: moot | — |
    ROWS
    assert_match(/^1 earlier ended request\(s\) not shown/, R.new.render(gateway.all, gate: gate, today: TODAY,
                                                                                      earlier: 0))
  end

  def test_the_terminal_prints_the_same_text_without_heading_marks
    S.ask!(gateway, kind: "load", scope: "skvr")
    text = render
    terminal = R.terminal(text)
    refute_match(/^#/, terminal)
    assert_equal text.lines.size, terminal.lines.size
    assert_equal text.gsub(/^#+ /, ""), terminal
  end

  def test_with_no_register_key_nothing_is_rendered
    local = File.join(@tmp, "local")
    FileUtils.mkdir_p(File.join(local, "config"))
    File.write(File.join(local, "config", "settings.yml"), "alarm:\n  command: true\n")
    assert_nil A.register_path(local)
    S.ask!(A.new(dir: A.dir(local)), kind: "load", scope: "skvr")
    assert_equal "register not rendered: no `boards.run_requests` in the settings overlay",
                 A.new(dir: A.dir(local)).render!
    File.write(File.join(local, "config", "settings.yml"), "boards:\n  run_requests: #{@tmp}/board.md\n")
    assert_equal "#{@tmp}/board.md", A.register_path(local)
    assert_match(/\Aregister rendered: .*board\.md \(1 asked · 0 answered · 0 running · 0 ended\)\z/,
                 A.new(dir: A.dir(local)).render!)
  end

  # The golden register: the sixteen real records, migrated, rendered — the
  # file exactly as the owner reads it (the "Rendered" date line aside).
  def test_the_real_records_render_to_the_golden_register
    skip "restricted fixture #{REAL_SLUG} absent (a public clone)" unless Nabu::TestSupport.local_fixtures?(REAL_SLUG)

    local = File.join(@tmp, "local")
    FileUtils.mkdir_p(File.join(local, "config"))
    FileUtils.cp_r(File.join(REAL, "run_approvals"), Nabu::Ops::RunRequestMigration.old_dir(local))
    FileUtils.cp_r(File.join(REAL, "runs"), File.join(local, "runs"))
    register = File.join(@tmp, "run-requests.md")
    previous = ENV.fetch("TZ", nil)
    ENV["TZ"] = "Europe/Berlin"
    result = Nabu::Ops::RunRequestMigration.new(
      local_dir: local, gateway: A.new(dir: A.dir(local), register: register),
      supplement: YAML.safe_load_file(File.join(REAL, "supplement.yml")),
      ledger_row: ->(id) { Nabu::Store::Ledger.run_row(File.join(REAL, "history.sqlite3"), id) }
    ).run
    assert result.ok, result.lines.join("\n")
    undated = ->(text) { text.sub(/ Rendered \d{4}-\d{2}-\d{2}\.$/, "") }
    assert_equal undated.call(File.read(File.join(REAL, "register.md"))), undated.call(File.read(register))
    cards = A.new(dir: A.dir(local), register: nil).all
    assert_equal R.terminal(File.read(register)).sub(/ Rendered \d{4}-\d{2}-\d{2}\.$/, ""),
                 R.terminal(R.new.render(cards, gate: nil, today: TODAY)).sub(/ Rendered \d{4}-\d{2}-\d{2}\.$/, ""),
                 "the terminal prints the file's own text"
  ensure
    ENV["TZ"] = previous
  end
end
