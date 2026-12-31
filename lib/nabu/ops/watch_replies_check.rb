# frozen_string_literal: true

require "json"
require "time"
require_relative "watch_list_check"

module Nabu
  module Ops
    # `rake boards:check` — no reply on a watched GitHub thread sits unread.
    # WatchListCheck and WatchSweepCheck judge only the boards' dates; this
    # probe reads each still-watched thread's GitHub timeline (one `gh api`
    # call per thread, read-only) and fails on any comment, pull-request
    # REVIEW or state change by someone else that came after the row's
    # checked stamp and that no post of ours answers since. Reviews matter:
    # a maintainer's review is no issue comment, and a sweep that listed
    # comments only left one unread across two gates.
    #
    # The checked stamp is a date or a date and UTC time ("checked
    # 2026-12-27T13:05Z", WatchListCheck::CHECKED). A date alone cannot
    # tell a reply of the same day from the sweep before it, so an item of
    # that day counts as unread until the stamp carries the sweep's time or
    # a later date — the conservative reading, since the review that sat
    # unread came hours after a same-day sweep.
    #
    # Skips, said in one line: no boards, no watched row, or no `gh` able
    # to name the account (a public clone, a box without the GitHub
    # client). A thread gh cannot read is a finding: an unreadable thread
    # cannot be judged read.
    class WatchRepliesCheck
      Item = Data.define(:kind, :login, :at, :url)
      Report = Data.define(:skipped, :reason, :threads, :findings) do
        def clean? = findings.empty?
      end

      THREAD = %r{\A(?<repo>[\w.-]+/[\w.-]+)#(?<number>\d+)}
      # Timeline events that are someone speaking or acting on the thread.
      STATE_EVENTS = %w[closed reopened merged].freeze

      # +fetch+: (repo, number) → the timeline as `gh api --paginate
      # --slurp` prints it (an array of pages); +account+: → the account's login.
      def initialize(boards_dir:, fetch: nil, account: nil)
        @dir = boards_dir
        @fetch = fetch || method(:gh_timeline)
        @account = account || method(:gh_login)
      end

      def run
        return skip("no boards at #{@dir}") unless File.directory?(@dir)

        rows = WatchListCheck.new(boards_dir: @dir).rows.reject(&:retired?)
        return skip("no watched GH thread on the boards") if rows.empty?

        login = account_login
        return skip("gh cannot name the account (#{@account_error})") unless login

        findings = rows.map { |row| Thread.new { judge(row, login) } }.flat_map(&:value)
        Report.new(skipped: false, reason: nil, threads: rows.size, findings: findings)
      end

      # The Items of a timeline (pages or a flat list): comments, submitted
      # reviews, and closes/reopens/merges, each with its author and instant.
      def self.items(timeline)
        Array(timeline).flatten.filter_map do |event|
          case event["event"]
          when "commented"
            item("comment", event["user"] || event["actor"], event["created_at"], event["html_url"])
          when "reviewed"
            next if event["state"].to_s.casecmp?("pending")

            item("review", event["user"], event["submitted_at"], event["html_url"])
          when *STATE_EVENTS
            item(event["event"], event["actor"], event["created_at"], event["html_url"])
          end
        end
      end

      def self.item(kind, user, instant, url)
        login = user.is_a?(Hash) ? user["login"] : nil
        return nil unless login && instant

        Item.new(kind: kind, login: login, at: Time.iso8601(instant).utc, url: url)
      rescue ArgumentError
        nil
      end

      # The items of others after the row's stamp that no later post of
      # +account+ answers.
      def self.unread(items, account:, checked:, checked_at:)
        mine = items.select { |item| item.login.casecmp?(account) }.map(&:at)
        last_mine = mine.max
        items.reject { |item| item.login.casecmp?(account) }.select do |item|
          after = checked_at ? item.at > checked_at : item.at.to_date >= checked
          after && (last_mine.nil? || last_mine < item.at)
        end
      end

      private

      # The account's login, or nil with @account_error set.
      def account_login
        @account.call
      rescue Nabu::Error => e
        @account_error = e.message
        nil
      end

      def judge(row, login)
        label = "#{row.file}: #{row.id} · #{row.thread}"
        ref = row.thread.match(THREAD)
        return ["#{label} — the thread reference cannot be read"] unless ref
        return [] unless row.checked # WatchListCheck names an undatable row

        items = self.class.items(@fetch.call(ref[:repo], ref[:number].to_i))
        self.class.unread(items, account: login, checked: row.checked, checked_at: row.checked_at).map do |item|
          "#{label} — unread #{item.kind} by #{item.login} #{item.at.iso8601} after the stamp " \
            "(checked #{row.checked_at&.iso8601 || row.checked.iso8601}): #{item.url}; read it, then re-stamp the row"
        end
      rescue Nabu::Error, JSON::ParserError => e
        ["#{label} — could not be read (#{e.message.lines.first.to_s.strip})"]
      end

      def gh_timeline(repo, number)
        JSON.parse(Shell.run("gh", "api", "--paginate", "--slurp",
                             "repos/#{repo}/issues/#{number}/timeline?per_page=100"))
      rescue Shell::Error => e
        raise Nabu::Error, "gh: #{e.message.lines.first.to_s.strip}"
      end

      def gh_login
        Shell.run("gh", "api", "user", "--jq", ".login").strip
      rescue Shell::Error => e
        raise Nabu::Error, "gh: #{e.message.lines.first.to_s.strip}"
      end

      def skip(reason)
        Report.new(skipped: true, reason: reason, threads: 0, findings: [])
      end
    end
  end
end
