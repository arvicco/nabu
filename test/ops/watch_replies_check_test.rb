# frozen_string_literal: true

require "test_helper"
require "json"
require "tmpdir"
require "fileutils"
require "nabu/ops/watch_replies_check"

module Ops
  # Nabu::Ops::WatchRepliesCheck (`rake boards:check`). Anchor: a
  # maintainer's pull-request REVIEW (alexsosn/Agora#291, 2026-12-27
  # 12:32:12Z) sat unread across two gates — the sweep listed issue
  # comments only, and the row's checked date said the thread was read the
  # same day, before the review. The timeline below is the thread's real
  # recorded shape (test/fixtures/gh_watch/README.md); no network.
  class WatchRepliesCheckTest < Minitest::Test
    C = Nabu::Ops::WatchRepliesCheck
    ME = "arvicco"
    THREAD = "alexsosn/Agora#291"
    TIMELINE = JSON.parse(File.read(File.expand_path("../fixtures/gh_watch/agora_pull_291_timeline.json", __dir__)))

    # The recorded timeline cut at +before+ (an ISO instant): the thread
    # as GitHub served it at that moment.
    def timeline_until(before)
      [TIMELINE.flatten.select { |event| (event["created_at"] || event["submitted_at"]).to_s < before }]
    end

    def check(rows, timeline: TIMELINE, account: ME)
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, "register.md"),
                   "# Register\n\n## GH watch list\n\n#{rows.map { |row| "#{row}\n" }.join}\n## Next\n")
        fetched = []
        fetch = lambda do |repo, number|
          fetched << "#{repo}##{number}"
          timeline
        end
        report = C.new(boards_dir: dir, fetch: fetch, account: -> { account }).run
        return [report, fetched]
      end
    end

    def test_the_recorded_reviews_and_comments_are_read_from_the_timeline
      items = C.items(TIMELINE)
      reviews = items.select { |item| item.kind == "review" }
      assert_equal(%w[2026-11-04T13:18:57Z 2026-12-27T12:32:12Z], reviews.map { |item| item.at.utc.iso8601 })
      assert(reviews.all? { |item| item.login == "alexsosn" })
      assert_equal(5, items.count { |item| item.kind == "comment" })
      refute(items.any? { |item| %w[mentioned subscribed committed].include?(item.kind) })
    end

    # The incident itself: the row checked on the review's own day, before
    # it, and no post of ours after it until 2026-12-29.
    def test_a_review_after_the_last_sweep_fails_the_check_and_names_it
      report, = check(["- w-1 · #{THREAD} · checked 2026-12-27 · OPEN"],
                      timeline: timeline_until("2026-12-28T00:00:00Z"))
      refute_predicate report, :clean?
      assert_equal 1, report.findings.size
      assert_match(%r{w-1 · alexsosn/Agora#291 — unread review by alexsosn 2026-12-27T12:32:12Z},
                   report.findings.first)
      assert_match(/pullrequestreview-/, report.findings.first)
    end

    def test_a_timed_checked_stamp_after_the_review_clears_it
      report, = check(["- w-1 · #{THREAD} · checked 2026-12-27T13:00Z · OPEN"],
                      timeline: timeline_until("2026-12-28T00:00:00Z"))
      assert_predicate report, :clean?
      report, = check(["- w-1 · #{THREAD} · checked 2026-12-27T12:00Z · OPEN"],
                      timeline: timeline_until("2026-12-28T00:00:00Z"))
      refute_predicate report, :clean?
    end

    def test_our_own_later_post_answers_what_came_before_it
      # The whole thread: the maintainer's 2026-12-29 comment was answered
      # by ours of 2026-12-30, so nothing is unread even from an old sweep.
      report, = check(["- w-1 · #{THREAD} · checked 2026-12-20 · OPEN"])
      assert_predicate report, :clean?
    end

    def test_a_comment_after_the_last_sweep_fails_too
      report, = check(["- w-1 · #{THREAD} · checked 2026-12-29T06:30Z · OPEN"],
                      timeline: timeline_until("2026-12-30T00:00:00Z"))
      assert_equal 1, report.findings.size
      assert_match(/unread comment by alexsosn 2026-12-29T08:42:03Z/, report.findings.first)
    end

    def test_retired_rows_are_not_fetched_and_an_unreadable_thread_is_a_finding
      rows = ["- w-1 · #{THREAD} · checked 2026-12-30 · CLOSED merged",
              "- w-2 · example/repo#7 · checked 2026-12-30 · OPEN"]
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, "register.md"), "## GH watch list\n\n#{rows.join("\n")}\n")
        fetch = ->(_repo, _number) { raise Nabu::Error, "gh: HTTP 404" }
        report = C.new(boards_dir: dir, fetch: fetch, account: -> { ME }).run
        assert_equal 1, report.threads
        assert_equal 1, report.findings.size
        assert_match(%r{w-2 · example/repo#7 — could not be read \(gh: HTTP 404\)}, report.findings.first)
      end
    end

    def test_no_boards_no_rows_or_no_gh_skip_with_a_reason
      report = C.new(boards_dir: "/nonexistent/boards", fetch: ->(*) { [] }, account: -> { ME }).run
      assert report.skipped
      report, fetched = check([])
      assert report.skipped
      assert_empty fetched
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, "register.md"), "## GH watch list\n\n- w-1 · #{THREAD} · checked 2026-12-30 · OPEN\n")
        report = C.new(boards_dir: dir, fetch: ->(*) { [] }, account: -> { raise Nabu::Error, "gh: not logged in" }).run
        assert report.skipped
        assert_match(/not logged in/, report.reason)
      end
    end
  end
end
