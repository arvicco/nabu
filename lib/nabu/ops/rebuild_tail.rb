# frozen_string_literal: true

require "time"
require_relative "rebuild_entry"
require_relative "rebuild_verify"
require_relative "replay_findings"
require_relative "embed_census"
require_relative "stamp_diff"
require_relative "trickle"
require_relative "../backup"

module Nabu
  module Ops
    # The stages a full rebuild runs on the library it has just built
    # (owner ruling 2026-12-30: a rebuild takes care of everything — no
    # command is left to run after it). Each is a Rebuild::TailStage, run
    # inside Rebuild#run under the same run row, announced, timed into the
    # ledger, recorded done, and resumable by `nabu rebuild --resume`:
    #
    # projection group — after the links stage, before the planner
    # statistics:
    #   (the lemma shelf's lanes — the CLI adds one stage per language)
    #   form tables     define's precompiled form tables (kept where fresh)
    #                   and the lemma surface-form index the index rebuild
    #                   re-created bare
    # closing group — after the run's own last stage:
    #   replay findings the quarantines older replay rows counted without
    #                   naming them, named from the catalogue's journal
    #   embed census    the per-source vector coverage the catalogue lost
    #                   (the vectors themselves outlive the rebuild)
    #   library state   the citable library state recorded in the ledger
    #   verify          `rake rebuild:verify` against this run's own row:
    #                   a FAIL fails the run (resumable at this stage) and
    #                   its one-line verdict is kept on the row
    #   backup          `nabu backup` to the configured volume, when one is
    #                   configured and mounted; with none, or the volume
    #                   absent, the stage says so in one line and the run
    #                   stands (plugging a drive in is not a step the
    #                   rebuild can take; `nabu status` keeps the overdue
    #                   line); a copy that fails fails the stage
    #
    # Lives in ops/ (outside every derivation digest): it derives no row
    # the stamps vouch for.
    class RebuildTail
      # Collects the tail's stages in run order.
      class Stages
        def initialize
          @list = []
        end

        def add(stage) = @list << stage

        # One stage; +label+ is the literal its progress line and the
        # stage guide read.
        def stage(label, key:, group: :closing, &work)
          @list << Rebuild::TailStage.new(key: key, label: label, group: group, work: work)
        end

        def to_a = @list.dup
      end

      # +out+: a callable taking one line (the run log and the terminal).
      # +verify_seams+ / +backup_seams+: keyword overrides for
      # Ops::RebuildVerify / Nabu::Backup (the suite's lsof and rsync).
      def initialize(config:, registry:, out:, verify_seams: {}, backup_seams: {})
        @config = config
        @registry = registry
        @out = out
        @verify_seams = verify_seams
        @backup_seams = backup_seams
      end

      # What the restore drill's tail (+mode+ :drill) leaves out, and why —
      # the line its report prints.
      DRILL_LEFT_OUT = "lemma-shelf lanes (the projection pass lives in the nabu command; the drill checks the " \
                       "three-folder law, not the silver layer) · verify (the drill runs its own integrity " \
                       "check, golden queries and counts against the live library) · backup (it would copy " \
                       "the throwaway restore onto the real backup volume) · library state (the drill records " \
                       "its own, under its own trigger)"

      # The tail in run order; +lanes+: the lemma shelf's projection
      # stages, placed first in the projection group. +mode+ :incremental
      # (`rebuild --incremental`) keeps the form tables and the library
      # state: the verification reads a full run against its census, and
      # the backup follows a full run.
      def stages(lanes: [], mode: :full)
        tail = Stages.new
        lanes.each { |lane| tail.add(lane) }
        tail.stage("form tables", key: :form_tables, group: :projection) { form_tables }
        if mode == :drill
          tail.stage("replay findings", key: :replay_findings) { replay_findings }
          tail.stage("embed census", key: :embed_census) { embed_census }
          return tail.to_a
        end
        if mode == :incremental
          tail.stage("library state", key: :library_state) { library_state(trigger: "rebuild --incremental") }
          return tail.to_a
        end

        tail.stage("replay findings", key: :replay_findings) { replay_findings }
        tail.stage("embed census", key: :embed_census) { embed_census }
        tail.stage("library state", key: :library_state) { library_state }
        tail.stage("verify", key: :verify) { |context| verify(context.run_id) }
        tail.stage("backup", key: :backup) { backup }
        tail.to_a
      end

      # define's form tables (stale lanes rebuilt, fresh kept) and the
      # lemma form index. Returns nil: no index row moved.
      def form_tables
        @out.call("  #{Query::FormTables.summary_line(RebuildEntry.form_tables!(config: @config))}")
        @out.call("  lemma form index: #{RebuildEntry.lemma_form_index!(config: @config)}")
        nil
      end

      # Replays recorded before replays kept their findings, named from the
      # catalogue's journal (exact or nothing; this run's own replays
      # record theirs as they load).
      def replay_findings
        with_handles(ledger_writable: true) do |catalog, _fulltext, ledger|
          report = ReplayFindings.new(ledger: ledger, catalog: catalog).backfill!
          @out.call("  replay findings: named the quarantines of #{report.recorded.size} replay(s); " \
                    "#{report.skipped.size} left as they are (their catalogue's journal does not hold the count)")
          report
        end
      end

      # The per-source vector coverage (`rake aggregates:embed_census`):
      # the vectors outlive the rebuild, the catalog's coverage column does
      # not. No vectors file: one line.
      def embed_census
        path = @config.vectors_path
        unless File.file?(path)
          @out.call("  embed census: no vectors file at #{path} — nothing to count")
          return nil
        end

        catalog = Store.connect(@config.catalog_path)
        vectors = Store.connect(path, readonly: true)
        tally = EmbedCensus.run!(catalog: catalog, vectors: vectors, model: Embed::MODEL)
        @out.call("  embed census: #{tally ? tally.values.sum : 0} live passages embedded across " \
                  "#{tally ? tally.size : 0} sources (#{Embed::MODEL})")
        tally
      ensure
        catalog&.disconnect
        vectors&.disconnect
      end

      def library_state(trigger: "rebuild")
        state = RebuildEntry.record_state!(config: @config, trigger: trigger)
        @out.call("  library state #{state.label}") if state
        state
      end

      # The verification against this run's own row, read as complete now.
      # Returns the report; a FAIL raises after the verdict is kept.
      def verify(run_id)
        report = with_handles do |catalog, fulltext, ledger|
          RebuildVerify.new(
            catalog: catalog, fulltext: fulltext, ledger: ledger, db_dir: @config.db_dir,
            local_dir: @config.local_dir, cjk_slugs: @registry.cjk_slugs, fuzzy_slugs: @registry.fuzzy_slugs,
            stamps_plan: -> { IncrementalRebuild.new(config: @config, registry: @registry).plan },
            stamp_proof: StampDiff.new(config: @config, registry: @registry, catalog: catalog, ledger: ledger),
            trickle_dir: File.join(@config.local_dir, Trickle::DIRNAME),
            run: own_run(ledger, run_id), out: LineWriter.new(@out), **@verify_seams
          ).run!
        end
        verdict = verdict_line(report)
        keep_verdict(run_id, verdict)
        if report.failed?
          report.checks.select { |check| check.status == :fail }.each do |check|
            @out.call("  verify FAILED — #{check.name}: #{check.detail}")
          end
          raise Nabu::Error, "verify: #{failed_checks(report)}"
        end

        report
      end

      # The backup, when a target is configured; a refusal (no target, the
      # volume not mounted, no room) is one line and the run stands.
      def backup
        if @config.backup_target.nil?
          @out.call("  backup: skipped — no backup target configured (backup: target: in local/config/settings.yml)")
          return nil
        end

        unless @backup_seams[:allow_unmounted] || Backup::MountGuard.mounted?(@config.backup_target)
          @out.call("  backup: not taken — the volume of #{@config.backup_target} is not mounted; `nabu status` " \
                    "keeps saying a backup is owed until one is taken")
          return nil
        end

        result = with_ledger { |ledger| Backup.new(config: @config, ledger: ledger, **@backup_seams).run }
        unless result.ok?
          names = result.failed.map(&:name)
          reason = names.empty? ? "the copy differs from the live tree" : "#{names.join(', ')} failed"
          raise Nabu::Error, "backup to #{result.target}: #{reason}"
        end

        @out.call("  backup → #{result.target}: #{result.files} files, verified")
        result
      rescue Backup::Error => e
        @out.call("  backup: not taken — #{e.message.lines.first.to_s.strip}; `nabu status` keeps saying a backup " \
                  "is owed until one is taken")
        nil
      end

      # An IO-shaped writer over the one-line callable (RebuildVerify
      # prints with #puts).
      class LineWriter
        def initialize(out)
          @out = out
        end

        def puts(line = "") = @out.call(line.to_s)
      end

      private

      def own_run(ledger, run_id)
        row = run_id && ledger && ledger[Store::RebuildRuns::TABLE].where(id: run_id).first
        return nil if row.nil?

        RebuildVerify::Run.new(id: row[:id], started_at: Time.iso8601(row[:started_at].to_s), completed_at: Time.now,
                               git_sha: row[:git_sha], notes: nil, pid: row[:pid])
      end

      def verdict_line(report)
        head = report.failed? ? "verify FAILED" : "verified"
        "#{head}: #{report.count(:pass)} pass, #{report.count(:warn)} warn, #{report.count(:fail)} fail, " \
          "#{report.count(:skip)} skip"
      end

      def failed_checks(report)
        names = report.checks.select { |check| check.status == :fail }.map(&:name)
        "#{names.size} check(s) failed — #{names.join(', ')} (the lines above say why)"
      end

      def keep_verdict(run_id, verdict)
        with_ledger { |ledger| Store::RebuildRuns.verdict!(ledger, run_id, verdict) }
      end

      # Read-only catalog and index, the ledger (writable when asked).
      def with_handles(ledger_writable: false)
        catalog = Store.connect(@config.catalog_path, readonly: true)
        fulltext = (Store.connect_fulltext(@config.fulltext_path, readonly: true) if File.file?(@config.fulltext_path))
        ledger = ledger_writable ? Store::Ledger.open!(@config.history_path) : read_ledger
        yield catalog, fulltext, ledger
      ensure
        catalog&.disconnect
        fulltext&.disconnect
        ledger&.disconnect
      end

      def read_ledger
        File.file?(@config.history_path) ? Store.connect(@config.history_path, readonly: true) : nil
      end

      def with_ledger
        ledger = Store::Ledger.open!(@config.history_path)
        yield ledger
      ensure
        ledger&.disconnect
      end
    end
  end
end
