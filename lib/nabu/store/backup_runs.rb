# frozen_string_literal: true

require "json"
require "time"

module Nabu
  module Store
    # Backup runs as ledger rows (ledger migration 017), and the alarm that
    # reads them.
    #
    # Why: nothing on the box could tell whether the nightly backup had
    # ever run — its log was empty, the ledger held only sync and rebuild
    # rows, and no check looked. A run now opens its row FIRST and closes
    # it with what it carried and whether the copy was VERIFIED; a guard
    # that stops it (an unmounted volume, no room) closes it "refused"
    # with the reason, so even the nights that did nothing are on record.
    #
    # Two copies are watched, each against its own threshold:
    #
    #   * "volume" — `nabu backup`, a generation on the backup volume
    #     (nightly by the launchd job; loud past VOLUME_MAX_AGE_DAYS);
    #   * "transfer" — `nabu reconstruct backupset --whole --export DIR`,
    #     the whole-library copy on the transport drive that the second box
    #     receives (`reconstruct receive`): the second copy of the two-box
    #     plan, carried by hand, so loud only past TRANSFER_MAX_AGE_DAYS.
    #
    # Only a VERIFIED run resets a copy's clock: a newer failed run is
    # named beside the age, never counted as a backup. The alarm lines are
    # read by `nabu status`, `nabu index doctor`, `nabu health` (loud =
    # ANOMALY) and `rake boards:check` (loud = STALE).
    #
    # Reader convention (RebuildRuns'): a nil or pre-017 ledger has nothing
    # to say, and the writers decline silently there.
    module BackupRuns
      TABLE = :backup_runs

      KINDS = %w[volume transfer].freeze

      # const: the nightly copy — a week of nights with no verified
      # generation fails loudly.
      VOLUME_MAX_AGE_DAYS = 7
      # const: the hand-carried second copy (an export of the whole
      # library to the transport drive) — monthly is the declared cadence.
      TRANSFER_MAX_AGE_DAYS = 30

      MAX_AGE_DAYS = { "volume" => VOLUME_MAX_AGE_DAYS, "transfer" => TRANSFER_MAX_AGE_DAYS }.freeze

      # The command that makes each copy (named in every loud line). The
      # second copy's command takes the transport drive's folder (#command):
      # a line shown to the operator runs as printed, never with a
      # placeholder path.
      COMMANDS = {
        "volume" => "bin/nabu backup",
        "transfer" => "bin/nabu reconstruct backupset --whole --export"
      }.freeze

      # Where the transport drive's folder is declared when no export is on
      # record yet (the settings overlay, Config#transfer_target).
      TRANSFER_SETTING = "backup.transfer in local/config/settings.yml"

      LABELS = { "volume" => "backup", "transfer" => "second copy" }.freeze

      # One copy's verdict: +loud+ past the threshold or with no verified
      # record; +line+ the sentence every surface prints.
      Alarm = Data.define(:kind, :loud, :line, :age_days) do
        def loud? = loud
      end

      module_function

      # Open the run's row; returns its id (nil on a pre-016 or nil ledger).
      def start!(ledger, kind:, target:, generation: nil, at: Time.now, pid: Process.pid)
        return nil unless table?(ledger)

        ledger[TABLE].insert(kind: kind, target: target.to_s, generation: generation,
                             started_at: iso(at), status: "running", verified: false, pid: pid)
      end

      # Close the run with what it carried. +sections+: name → {files,
      # bytes}; +homes+: the instance homes the copy holds.
      def finish!(ledger, id, status:, verified:, files: nil, bytes: nil, sections: {}, homes: [],
                  notes: nil, at: Time.now)
        return if id.nil?

        ledger[TABLE].where(id: id).update(status: status, verified: verified ? true : false,
                                           files: files, bytes: bytes, finished_at: iso(at),
                                           sections: JSON.generate(sections), homes: JSON.generate(homes),
                                           notes: notes)
      end

      # A guard stopped the run before any copy.
      def refuse!(ledger, id, reason, at: Time.now)
        return if id.nil?

        ledger[TABLE].where(id: id).update(status: "refused", finished_at: iso(at), notes: reason.to_s)
      end

      # A raised run (an error after the copy began).
      def fail!(ledger, id, reason, at: Time.now)
        return if id.nil?

        ledger[TABLE].where(id: id).update(status: "failed", finished_at: iso(at), notes: reason.to_s)
      end

      def latest_verified(ledger, kind:)
        return nil unless table?(ledger)

        ledger[TABLE].where(kind: kind, verified: true).order(Sequel.desc(:started_at), Sequel.desc(:id)).first
      end

      def latest(ledger, kind:)
        return nil unless table?(ledger)

        ledger[TABLE].where(kind: kind).order(Sequel.desc(:started_at), Sequel.desc(:id)).first
      end

      # The latest +limit+ rows of any kind, newest first.
      def recent(ledger, limit: 10)
        return [] unless table?(ledger)

        ledger[TABLE].order(Sequel.desc(:started_at), Sequel.desc(:id)).limit(limit).all
      end

      # One Alarm per watched copy, in KINDS order; empty for a nil or
      # pre-016 ledger.
      # +transfer_target+: the transport drive's folder from the settings
      # (Config#transfer_target), named in the second copy's command.
      def alarms(ledger, now: Time.now, transfer_target: nil)
        return [] unless table?(ledger)

        KINDS.map { |kind| alarm(ledger, kind, now, transfer_target) }
      end

      # The lines a status surface prints: every alarm's line.
      def lines(ledger, now: Time.now, transfer_target: nil)
        alarms(ledger, now: now, transfer_target: transfer_target).map(&:line)
      end

      # Whether this box keeps backups at all: a configured target, or any
      # backup run on record. A box with neither (a public clone, a drill
      # workspace, the suite's temp libraries) is not watched — the
      # alarm would be noise there; the owner's box has a target.
      def watched?(ledger, target:)
        return false unless table?(ledger)

        !target.nil? || !ledger[TABLE].empty?
      end

      # The alarms of a watched box, none otherwise (#watched?).
      def watched_alarms(ledger, target:, now: Time.now, transfer_target: nil)
        watched?(ledger, target: target) ? alarms(ledger, now: now, transfer_target: transfer_target) : []
      end

      # The runnable command that makes +kind+'s copy. The second copy's
      # folder: the settings' transport drive, else the last recorded
      # export's folder; with neither, the line says what is missing
      # instead of printing a made-up path.
      def command(ledger, kind, transfer_target: nil)
        base = COMMANDS.fetch(kind)
        return base unless kind == "transfer"

        dest = transfer_target.to_s.strip
        dest = latest(ledger, kind: kind)&.fetch(:target, nil).to_s if dest.empty? && table?(ledger)
        return "#{base} #{dest}" unless dest.empty?

        "#{base} with a folder on the transport drive (no drive recorded: set #{TRANSFER_SETTING})"
      end

      def alarm(ledger, kind, now, transfer_target)
        good = latest_verified(ledger, kind: kind)
        last = latest(ledger, kind: kind)
        limit = MAX_AGE_DAYS.fetch(kind)
        run = command(ledger, kind, transfer_target: transfer_target)
        return missing(kind, last, run) if good.nil?

        started = Time.iso8601(good[:started_at])
        days = ((now - started) / 86_400).floor
        if days > limit
          line = "⚠ #{LABELS.fetch(kind)}: the last verified #{noun(kind)} is #{days} days old " \
                 "(#{started.utc.strftime('%Y-%m-%d')}, #{good[:target]}) — past the #{limit}-day threshold" \
                 "#{latest_note(last, good)}; run: #{run}"
          return Alarm.new(kind: kind, loud: true, line: line, age_days: days)
        end

        generation = good[:generation] ? ", generation #{good[:generation]}" : ""
        line = "#{LABELS.fetch(kind)}: last verified #{started.utc.strftime('%Y-%m-%d')} (#{ago(days)}) → " \
               "#{good[:target]}#{generation}#{latest_note(last, good)}"
        Alarm.new(kind: kind, loud: false, line: line, age_days: days)
      end
      private_class_method :alarm

      def missing(kind, last, run)
        what = if kind == "volume" then "backup on record"
               else "second copy on record (a whole-library export for the second box)"
               end
        line = "⚠ #{LABELS.fetch(kind)}: no verified #{what}#{latest_note(last, nil)}; " \
               "run: #{run}"
        Alarm.new(kind: kind, loud: true, line: line, age_days: nil)
      end
      private_class_method :missing

      # A run newer than the verified one that did not verify, named.
      def latest_note(last, good)
        return "" if last.nil? || (good && last[:id] == good[:id])

        reason = last[:notes].to_s.empty? ? "" : ": #{last[:notes].to_s.lines.first.to_s.strip[0, 120]}"
        " — the latest run (#{last[:started_at].to_s[0, 10]}) #{last[:status]}#{reason}"
      end
      private_class_method :latest_note

      def noun(kind) = kind == "volume" ? "backup" : "whole-library export"
      private_class_method :noun

      def ago(days)
        return "today" if days.zero?

        days == 1 ? "1 day ago" : "#{days} days ago"
      end
      private_class_method :ago

      def iso(time) = time.utc.iso8601
      private_class_method :iso

      def table?(ledger)
        !ledger.nil? && ledger.table_exists?(TABLE)
      end
    end
  end
end
