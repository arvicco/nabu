# frozen_string_literal: true

require_relative "run_approvals"

module Nabu
  module Ops
    # The idle-approval probe (`rake boards:check`; INFORMATIONAL — notes
    # only, never a failure). A run approval the owner wrote is a standing
    # order: an approval in force (not waiting, refused or closed) under
    # which no run has ever started, for a scope that is not complete, is
    # owed work and
    # gets one NOTE line naming it. Read through the approvals gateway
    # (RunApprovals#all), nothing else.
    #
    # +complete+: (kind, scope) → whether the scope has nothing left to
    # run (a crawl whose every lane is exhausted — the roster's
    # "complete"); asked only for an idle approval. A box with no
    # approvals directory skips silently (a public clone); an unreadable
    # approval file is a note of its own, never a raise.
    class RunApprovalCheck
      Report = Data.define(:skipped, :notes) do
        def clean? = notes.empty?
      end

      def initialize(local_dir:, complete: ->(_kind, _scope) { false })
        @approvals = RunApprovals.new(dir: RunApprovals.dir(local_dir))
        @complete = complete
      end

      def run
        return Report.new(skipped: true, notes: []) unless Dir.exist?(@approvals.dir)

        idle = @approvals.all.select { |approval| approval.in_force? && approval.runs.empty? }
        notes = idle.reject { |approval| @complete.call(approval.kind, approval.scope) }.map do |approval|
          "run approval #{approval.id} (#{approval.kind} #{approval.scope}) is in force and no run has started " \
            "under it"
        end
        Report.new(skipped: false, notes: notes)
      rescue RunApprovals::Error => e
        Report.new(skipped: false, notes: ["run approvals unreadable: #{e.message}"])
      end
    end
  end
end
