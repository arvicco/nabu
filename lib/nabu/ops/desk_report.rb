# frozen_string_literal: true

require "json"
require "time"

require_relative "../errors"
require_relative "../shell"
require_relative "board_check"
require_relative "backup_age_check"
require_relative "run_approvals"
require_relative "run_cards"
require_relative "run_requests"

module Nabu
  module Ops
    # `rake boards:desk` — the open actions waiting on the repository
    # owner, read from the LIVE surfaces at the moment of the run and
    # nowhere else. Five sections:
    #
    #   drafts     the mailbox's saved drafts: count, then subject,
    #              recipients and age each (the +drafts+ seam)
    #   prs        open pull requests on this repository and its sister
    #              repositories (`gh pr list`, through the +runner+ seam),
    #              each marked when its head branch exists as a local
    #              branch of the repository's checkout here
    #   approvals  the one list of run requests and approvals (waiting for
    #              the owner's answer · in force · closed since the owner
    #              last looked — Ops::RunRequests), then the approvals in
    #              force with no run started under them,
    #              and approvals whose last run stopped (any ending but
    #              "finished") with none live
    #   decisions  the open rows of the local decision register, by
    #              number and title
    #   backup     each backup copy's age from the backup ledger
    #
    # Every line carries the time it was read and the surface it was read
    # from. A surface that cannot be read is ONE line "not readable — the
    # reason": the report never prints a remembered value, and there is no
    # cache anywhere in it. Read-only throughout; the rake task exits 0
    # whatever it finds (it is a report, never a gate).
    #
    # A LOCAL instrument: a checkout without the boards directory (a
    # public clone, a lane worktree) is an announced skip, as boards:check.
    class DeskReport
      # The repository family on GitHub (owner arvicco): this repository
      # first, then its sisters.
      FAMILY = %w[nabu nabu-lects nabu-places nabu-data nabu-edubba nabu-skill].freeze
      DECISIONS_FILE = "decision-register.md"
      DECISION_ROW = /^##\s+#{BoardCheck::SIGIL}R-(\d+)\s+·\s*(.*)$/
      PR_FIELDS = "number,title,headRefName,createdAt,url"
      PR_LIMIT = "100"
      # A run's ending that is not a stop; every other recorded ending
      # (stopped, died, carried, cancelled) is one.
      FINISHED = "finished"

      # One repository to ask: +name+ owner/repo, +checkout+ the local
      # clone whose branches mark a pull request as made here (nil = none
      # on this box).
      Repo = Data.define(:name, :checkout)
      Line = Data.define(:section, :source, :read_at, :text) do
        def to_s = "#{read_at.utc.iso8601}  #{section.ljust(9)}  #{source}  —  #{text}"
      end
      Report = Data.define(:skipped, :lines)

      # +drafts+: a callable → MailDrafts::Listing (raising Nabu::Error
      # with a reason when unreadable), or nil when no mail route fits.
      # +runner+: argv → stdout, raising Nabu::Shell::Error. +alive+: pid
      # → whether the process lives. +complete+: (kind, scope) → whether
      # the scope has nothing left to run. +clock+: → the time a read
      # ended (stamped on its lines).
      def initialize(boards_dir:, local_dir:, ledger_path:, backup_target:, repos:, drafts:,
                     runner: Nabu::Shell.method(:run), alive: ProcessProbe.method(:alive?),
                     complete: ->(_kind, _scope) { false }, clock: -> { Time.now.utc })
        @boards_dir = boards_dir
        @local_dir = local_dir
        @ledger_path = ledger_path
        @backup_target = backup_target
        @repos = repos
        @drafts = drafts
        @runner = runner
        @alive = alive
        @complete = complete
        @clock = clock
      end

      def run
        return Report.new(skipped: true, lines: []) unless Dir.exist?(@boards_dir)

        Report.new(skipped: false, lines: drafts + pull_requests + approvals + decisions + backup)
      end

      private

      def line(section, source, text) = Line.new(section: section, source: source, read_at: @clock.call, text: text)

      def unreadable(section, source, reason) = [line(section, source, "not readable — #{reason}")]

      # -- drafts ---------------------------------------------------------------------

      def drafts
        return [line("drafts", "mailbox", "not readable from here (no mail route on this box)")] if @drafts.nil?

        listing = @drafts.call
        read_at = @clock.call
        head = Line.new(section: "drafts", source: "mailbox", read_at: read_at,
                        text: "#{listing.total} draft(s) waiting")
        [head] + listing.drafts.map do |draft|
          Line.new(section: "drafts", source: "mailbox", read_at: read_at, text: draft_text(draft, read_at))
        end
      rescue Nabu::Error => e
        unreadable("drafts", "mailbox", e.message)
      end

      def draft_text(draft, now)
        subject = draft.subject.strip.empty? ? "(no subject)" : draft.subject.strip
        to = draft.to.empty? ? "(no recipient)" : draft.to.join(", ")
        saved = draft.saved_at
        age = saved ? "saved #{saved.utc.to_date.iso8601}, #{age(now - saved)} old" : "age unknown"
        "#{subject.inspect} → #{to} · #{age}"
      end

      def age(seconds)
        hours = (seconds / 3600).floor
        hours < 48 ? "#{[hours, 0].max} hour(s)" : "#{hours / 24} day(s)"
      end

      # -- pull requests ----------------------------------------------------------------

      def pull_requests = @repos.flat_map { |repo| repo_prs(repo) }

      def repo_prs(repo)
        source = "gh #{repo.name}"
        prs = JSON.parse(@runner.call("gh", "pr", "list", "--repo", repo.name, "--state", "open",
                                      "--json", PR_FIELDS, "--limit", PR_LIMIT))
        return unreadable("prs", source, "gh answered something other than a list") unless prs.is_a?(Array)

        read_at = @clock.call
        branches, marking = local_branches(repo)
        head = Line.new(section: "prs", source: source, read_at: read_at,
                        text: "#{prs.size} open pull request(s) (#{marking})")
        [head] + prs.map do |pr|
          Line.new(section: "prs", source: source, read_at: read_at, text: pr_text(pr, branches, read_at))
        end
      rescue Nabu::Shell::Error => e
        unreadable("prs", source, e.message)
      rescue JSON::ParserError
        unreadable("prs", source, "gh did not answer JSON")
      end

      def pr_text(pull, branches, now)
        branch = pull["headRefName"].to_s
        mark = branches&.include?(branch) ? ", made in this checkout" : ""
        opened = pull["createdAt"] && Time.iso8601(pull["createdAt"].to_s)
        when_opened = opened ? " · opened #{opened.utc.to_date.iso8601}, #{age(now - opened)} ago" : ""
        "##{pull['number']} #{pull['title'].to_s.inspect} (branch #{branch}#{mark})#{when_opened} · #{pull['url']}"
      rescue ArgumentError
        "##{pull['number']} #{pull['title'].to_s.inspect} (branch #{branch}#{mark}) · #{pull['url']}"
      end

      # The checkout's local branch names and the phrase saying how the
      # marks were made; nil names when they cannot be read.
      def local_branches(repo)
        return [nil, "no local checkout here — branches not marked"] unless repo.checkout && Dir.exist?(repo.checkout)

        out = @runner.call("git", "-C", repo.checkout, "for-each-ref", "--format=%(refname:short)", "refs/heads")
        [out.lines.map(&:strip).reject(&:empty?), "branches marked against #{repo.checkout}"]
      rescue Nabu::Shell::Error => e
        [nil, "local branches not readable — #{e.message}"]
      end

      # -- run approvals ------------------------------------------------------------------

      # The one list (RunRequests: waiting for the owner's answer · in
      # force · closed since the owner last looked, one line a record),
      # then the approvals in force that are idle or whose last run
      # stopped with none live.
      def approvals
        store = RunApprovals.new(dir: RunApprovals.dir(@local_dir), alive: @alive)
        return [line("approvals", "run approvals", "none on this box (no approvals directory)")] unless
          Dir.exist?(store.dir)

        all = store.all
        live = live_scopes(store, all)
        read_at = @clock.call
        listed = RunRequests.new(approvals: store).lines(compact: true).map(&:strip)
        idle = all.select { |approval| approval.in_force? && !live.include?([approval.kind, approval.scope]) }
        owed = idle.filter_map { |approval| approval_text(store, approval) }
        owed = ["#{all.size} approval(s) on record; none idle or stopped"] if owed.empty?
        (listed + owed).map do |text|
          Line.new(section: "approvals", source: "run approvals", read_at: read_at, text: text)
        end
      rescue Nabu::Error, SystemCallError => e
        unreadable("approvals", "run approvals", e.message)
      end

      # The [kind, scope] pairs with a run live NOW: a live run under any
      # approval, and every live card on the run roster (a run started
      # with no approval, or under a newer one). An approval whose scope
      # has one is not idle, whichever approval the run was started under
      # (2026-12-20: a crawl restarted under a new approval while the desk
      # read the older one's stopped run and said none was live).
      def live_scopes(store, approvals)
        under = approvals.select { |approval| store.live_entry(approval) }.map { |a| [a.kind, a.scope] }
        cards = RunCards.new(dir: RunCards.dir(@local_dir), alive: @alive).live.map { |card| [card.kind, card.scope] }
        (under + cards).to_set
      end

      def approval_text(store, approval)
        what = "approval #{approval.id} (#{approval.kind} #{approval.scope})"
        return nil if store.live_entry(approval) || @complete.call(approval.kind, approval.scope)
        return "#{what} is in force and no run has started under it" if approval.runs.empty?

        last = approval.runs.max_by { |entry| entry.started_at.to_f }
        return nil if last.ending == FINISHED

        # Not live and never closed: its process is gone without a word.
        ending = last.ended? ? "ended #{last.ending || 'unrecorded'}" : "died (not yet settled)"
        ended = last.ended_at ? " on #{last.ended_at.utc.to_date.iso8601}" : ""
        refusal = store.refusal(approval)
        text = "#{what} is in force; its last run #{last.id} #{ending}#{ended} and none is live"
        refusal ? "#{text} (#{refusal})" : text
      end

      # -- decision items -----------------------------------------------------------------

      def decisions
        path = File.join(@boards_dir, DECISIONS_FILE)
        source = DECISIONS_FILE
        return [line("decisions", source, "no register file on this box; skipped")] unless File.file?(path)

        rows = File.read(path, encoding: Encoding::UTF_8).scan(DECISION_ROW)
        read_at = @clock.call
        head = Line.new(section: "decisions", source: source, read_at: read_at, text: "#{rows.size} open item(s)")
        [head] + rows.map do |number, rest|
          title = rest.sub(/\s*\[[^\]]*\]\s*\z/, "").strip
          Line.new(section: "decisions", source: source, read_at: read_at,
                   text: "#{BoardCheck::SIGIL}R-#{number} #{title}")
        end
      rescue SystemCallError, ArgumentError => e
        unreadable("decisions", source, e.message)
      end

      # -- backup ---------------------------------------------------------------------------

      def backup
        report = BackupAgeCheck.new(ledger_path: @ledger_path, target: @backup_target, now: @clock.call).run
        source = "backup ledger"
        return [line("backup", source, "no backup on record on this box")] if report.skipped

        report.findings.map { |text| line("backup", source, "OVERDUE #{text}") } +
          report.notes.map { |text| line("backup", source, text) }
      rescue Sequel::Error, SystemCallError => e
        unreadable("backup", "backup ledger", e.message)
      end
    end
  end
end
