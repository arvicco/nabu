# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "json"
require "nabu/ops/desk_report"
require "nabu/ops/mail_drafts"

module Ops
  # Nabu::Ops::DeskReport (`rake boards:desk`): the owner's open actions
  # from live reads only. The mailbox and `gh` sit behind injected seams
  # (no network); approvals, the register and the backup ledger are real
  # files in a temp dir. Register text is built from the sigil constant:
  # tracked files never carry it literally.
  class DeskReportTest < Minitest::Test
    D = Nabu::Ops::DeskReport
    A = Nabu::Ops::RunApprovals
    S = Nabu::Ops::BoardCheck::SIGIL
    NOW = Time.utc(2026, 12, 20, 12, 0, 0)
    STAMP = "2026-12-20T12:00:00Z"

    def setup
      @tmp = Dir.mktmpdir("desk-report")
      @boards = File.join(@tmp, ".docs")
      @local = File.join(@tmp, "local")
      @ledger = File.join(@local, "history.sqlite3")
      @checkout = File.join(@tmp, "nabu")
      FileUtils.mkdir_p([@boards, @local, @checkout])
      @calls = []
    end

    def teardown
      FileUtils.rm_rf(@tmp)
    end

    def listing(*drafts) = Nabu::Ops::MailDrafts::Listing.new(total: drafts.size, drafts: drafts)

    def draft(subject, to, days_ago)
      Nabu::Ops::MailDrafts::Draft.new(subject: subject, to: to, saved_at: NOW - (days_ago * 86_400))
    end

    # gh answers per repo from +prs+ (a Hash name → Array, or an Error to
    # raise); git answers the checkout's branches.
    def runner(prs: {}, branches: "phase-9\nmain\n")
      lambda do |*argv|
        @calls << argv
        case argv
        in ["gh", "pr", "list", "--repo", name, *]
          answer = prs.fetch(name, [])
          raise answer if answer.is_a?(Exception)

          answer.is_a?(String) ? answer : JSON.generate(answer)
        in ["git", "-C", _dir, "for-each-ref", *]
          raise branches if branches.is_a?(Exception)

          branches
        end
      end
    end

    def report(drafts: -> { listing }, runner: self.runner, repos: [repo], complete: ->(_kind, _scope) { false },
               target: nil, alive: ->(_pid) { false })
      D.new(boards_dir: @boards, local_dir: @local, ledger_path: @ledger, backup_target: target, repos: repos,
            drafts: drafts, runner: runner, alive: alive, complete: complete, clock: -> { NOW }).run
    end

    def repo = D::Repo.new(name: "arvicco/nabu", checkout: @checkout)

    def section(lines, name) = lines.select { |line| line.section == name }.map(&:text)

    def shell_error(message) = Nabu::Shell::Error.new(message, status: 1, stderr: "")

    # -- the frame ------------------------------------------------------------------

    def test_a_checkout_without_boards_is_a_skip
      FileUtils.rm_rf(@boards)
      result = report
      assert result.skipped
      assert_empty result.lines
      assert_empty @calls, "a skipped report reads nothing"
    end

    def test_every_line_carries_its_read_time_and_source
      lines = report.lines
      refute_empty lines
      lines.each do |line|
        assert_equal NOW, line.read_at
        refute_empty line.source
        assert line.to_s.start_with?(STAMP), line.to_s
      end
      assert_equal %w[drafts prs approvals decisions backup], lines.map(&:section).uniq
    end

    # -- drafts -------------------------------------------------------------------------

    def test_drafts_print_count_then_subject_recipient_and_age
      drafts = -> { listing(draft("Re: the corpus", ["editor@example.org"], 3), draft("", [], 0.25)) }
      assert_equal ["2 draft(s) waiting",
                    "\"Re: the corpus\" → editor@example.org · saved 2026-12-17, 3 day(s) old",
                    "\"(no subject)\" → (no recipient) · saved 2026-12-20, 6 hour(s) old"],
                   section(report(drafts: drafts).lines, "drafts")
    end

    def test_an_unreadable_mailbox_is_one_line_with_the_reason
      drafts = -> { raise Nabu::Ops::MailFetch::Error, "the JMAP session was refused (HTTP 401)" }
      assert_equal ["not readable — the JMAP session was refused (HTTP 401)"],
                   section(report(drafts: drafts).lines, "drafts")
    end

    def test_no_mail_route_says_so
      assert_equal ["not readable from here (no mail route on this box)"], section(report(drafts: nil).lines, "drafts")
    end

    # -- pull requests --------------------------------------------------------------------

    def test_open_prs_are_listed_and_marked_when_their_branch_is_local
      prs = { "arvicco/nabu" => [
        { "number" => 262, "title" => "P9", "headRefName" => "phase-9", "createdAt" => "2026-12-18T00:00:00Z",
          "url" => "https://github.com/arvicco/nabu/pull/262" },
        { "number" => 7, "title" => "Fix", "headRefName" => "someone/fix", "createdAt" => "2026-12-20T09:00:00Z",
          "url" => "https://github.com/arvicco/nabu/pull/7" }
      ] }
      lines = report(runner: runner(prs: prs)).lines.select { |line| line.section == "prs" }
      assert_equal "gh arvicco/nabu", lines.first.source
      texts = lines.map(&:text)
      assert_equal "2 open pull request(s) (branches marked against #{@checkout})", texts[0]
      assert_equal "#262 \"P9\" (branch phase-9, made in this checkout) · opened 2026-12-18, 2 day(s) ago · " \
                   "https://github.com/arvicco/nabu/pull/262", texts[1]
      assert_equal "#7 \"Fix\" (branch someone/fix) · opened 2026-12-20, 3 hour(s) ago · " \
                   "https://github.com/arvicco/nabu/pull/7", texts[2]
      assert_includes @calls, ["gh", "pr", "list", "--repo", "arvicco/nabu", "--state", "open", "--json",
                               D::PR_FIELDS, "--limit", D::PR_LIMIT]
    end

    def test_each_repo_is_asked_and_one_unreadable_repo_does_not_hide_the_others
      repos = [D::Repo.new(name: "arvicco/nabu", checkout: @checkout),
               D::Repo.new(name: "arvicco/nabu-lects", checkout: nil),
               D::Repo.new(name: "arvicco/nabu-data", checkout: File.join(@tmp, "absent"))]
      prs = { "arvicco/nabu" => shell_error("command failed (exit 4): gh — not logged in") }
      texts = section(report(repos: repos, runner: runner(prs: prs)).lines, "prs")
      assert_equal ["not readable — command failed (exit 4): gh — not logged in",
                    "0 open pull request(s) (no local checkout here — branches not marked)",
                    "0 open pull request(s) (no local checkout here — branches not marked)"], texts
    end

    def test_a_non_json_answer_and_unreadable_branches_are_named
      texts = section(report(runner: runner(prs: { "arvicco/nabu" => "oops" })).lines, "prs")
      assert_equal ["not readable — gh did not answer JSON"], texts

      prs = { "arvicco/nabu" => [{ "number" => 1, "title" => "T", "headRefName" => "phase-9", "url" => "u" }] }
      texts = section(report(runner: runner(prs: prs, branches: shell_error("command failed (exit 128): git")))
                        .lines, "prs")
      assert_equal ["1 open pull request(s) (local branches not readable — command failed (exit 128): git)",
                    "#1 \"T\" (branch phase-9) · u"], texts
    end

    # -- run approvals ----------------------------------------------------------------------

    def approvals = A.new(dir: A.dir(@local), now: -> { NOW }, alive: ->(_pid) { false })

    def approve(kind, scope)
      approvals.approve!(kind: kind, scope: scope, limits: A::Limits.new(hours: 2), words: "go ahead",
                         price_seconds: 600.0, price_note: "ledger", started_by: "owner")
    end

    # The section's idle / stopped notes, past the one list's lines.
    def owed(texts) = texts.select { |text| text.start_with?("approval ") || text.end_with?("none idle or stopped") }

    def run_under(id, run_id, ending)
      approvals.begin_run!(id, run_id: run_id, pid: 4242)
      approvals.end_run!(id, run_id: run_id, ending: ending, seconds: 60, bytes: nil, passages: nil)
    end

    def test_idle_and_stopped_approvals_are_listed_finished_revoked_and_complete_are_not
      idle = approve("crawl", "alpha")
      stopped = approve("load", "beta")
      run_under(stopped, "r1", "stopped")
      finished = approve("load", "gamma")
      run_under(finished, "r2", "finished")
      revoked = approve("crawl", "delta")
      approvals.revoke!(revoked, started_by: "owner")
      approve("crawl", "done-scope")
      unsettled = approve("embed", "corpus")
      approvals.begin_run!(unsettled, run_id: "r3", pid: 4242)

      complete = ->(kind, scope) { kind == "crawl" && scope == "done-scope" }
      listed = section(report(complete: complete).lines, "approvals")
      # The one list first, under its three headings, one line a record.
      assert_equal ["waiting for the owner's answer: none", "in force: 5"], listed.first(2)
      assert_includes listed, "closed since the owner last looked (no marker yet — every closed one): 1"
      assert(listed.any? { |text| text.start_with?("4  crawl delta — closed 2026-12-20: revoked by the owner · ") })
      texts = owed(listed)
      assert_equal 3, texts.size, texts.inspect
      assert_includes texts, "approval #{unsettled} (embed corpus) is in force; its last run r3 died " \
                             "(not yet settled) and none is live"
      assert_includes texts, "approval #{idle} (crawl alpha) is in force and no run has started under it"
      assert_includes texts, "approval #{stopped} (load beta) is in force; its last run r1 ended stopped on " \
                             "2026-12-20 and none is live"
    end

    # 2026-12-20: the Arabic lexicon crawl was restarted under a NEW
    # approval a minute before; the desk read the older approval of the
    # same scope, saw its last run stopped, and said "none is live" while
    # the crawl ran. A live run of the same kind and scope — under any
    # approval, or a roster card with none — answers for every approval of
    # that scope.
    def test_a_live_run_of_the_same_scope_silences_an_older_approval
      live_pid = 777
      alive = ->(pid) { pid == live_pid }
      store = A.new(dir: A.dir(@local), now: -> { NOW }, alive: alive)
      older = approve("crawl", "lexicon")
      run_under(older, "r1", "stopped")
      newer = approve("crawl", "lexicon")
      store.begin_run!(newer, run_id: "r2", pid: live_pid)
      carded = approve("crawl", "roster-only")
      run_under(carded, "r3", "stopped")
      cards = Nabu::Ops::RunCards.new(dir: Nabu::Ops::RunCards.dir(@local), now: -> { NOW }, alive: alive)
      cards.start!(kind: "crawl", scope: "roster-only", pid: live_pid, started_by: "loop")
      lone = approve("crawl", "quiet")
      run_under(lone, "r4", "stopped")

      texts = owed(section(report(alive: alive).lines, "approvals"))
      assert_equal ["approval #{lone} (crawl quiet) is in force; its last run r4 ended stopped on 2026-12-20 " \
                    "and none is live"], texts
    end

    def test_no_approvals_directory_and_nothing_owed_say_so
      assert_equal ["none on this box (no approvals directory)"], section(report.lines, "approvals")
      run_under(approve("load", "gamma"), "r1", "finished")
      assert_equal ["1 approval(s) on record; none idle or stopped"], owed(section(report.lines, "approvals"))
    end

    def test_an_unreadable_approval_is_a_not_readable_line
      FileUtils.mkdir_p(A.dir(@local))
      File.write(File.join(A.dir(@local), "broken.yml"), "- just\n- a list\n")
      texts = section(report.lines, "approvals")
      assert_equal 1, texts.size
      assert_match(/\Anot readable — /, texts.first)
    end

    # -- decision items ---------------------------------------------------------------------

    def test_open_decision_items_print_by_number_and_title
      File.write(File.join(@boards, D::DECISIONS_FILE),
                 "# Decisions\n\nNext number: #{S}R-12.\n\n## #{S}R-10 · Which copy counts  [minted 2026-12-18]\n\n" \
                 "body\n\n## #{S}R-11 · A second question\n\nbody\n")
      assert_equal ["2 open item(s)", "#{S}R-10 Which copy counts", "#{S}R-11 A second question"],
                   section(report.lines, "decisions")
    end

    def test_an_absent_register_is_a_clean_skip
      assert_equal ["no register file on this box; skipped"], section(report.lines, "decisions")
    end

    # -- backup -----------------------------------------------------------------------------

    def seed_backup(kind, days_ago)
      ledger = Nabu::Store::Ledger.open!(@ledger)
      at = NOW - (days_ago * 86_400)
      id = Nabu::Store::BackupRuns.start!(ledger, kind: kind, target: "/Volumes/B/nabu", at: at)
      Nabu::Store::BackupRuns.finish!(ledger, id, status: "succeeded", verified: true, at: at)
    ensure
      ledger&.disconnect
    end

    def test_backup_age_reads_the_ledger
      seed_backup("volume", 9)
      seed_backup("transfer", 3)
      texts = section(report(target: "/Volumes/B/nabu").lines, "backup")
      assert_equal 2, texts.size
      assert_match(/\AOVERDUE backup: the last verified backup is 9 days old/, texts[0])
      assert_match(/\Asecond copy: last verified/, texts[1])
    end

    def test_no_backup_on_record_says_so
      assert_equal ["no backup on record on this box"], section(report.lines, "backup")
    end

    def test_an_unreadable_ledger_is_a_not_readable_line
      File.write(@ledger, "not a database at all, just bytes" * 100)
      texts = section(report(target: "/Volumes/B/nabu").lines, "backup")
      assert_equal 1, texts.size
      assert_match(/\Anot readable — /, texts.first)
    end
  end
end
