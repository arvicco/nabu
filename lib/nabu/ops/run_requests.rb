# frozen_string_literal: true

require_relative "../eta"
require_relative "run_approvals"
require_relative "run_cards"

module Nabu
  module Ops
    # The ONE LIST of run requests and approvals (architecture §20), read
    # through the approvals gateway and written by nothing here: `nabu runs
    # requests` and the desk report (`rake boards:desk`) print it under
    # three headings —
    #
    #   waiting for the owner's answer   the loop's numbered requests
    #   in force                         with what their runs used and what
    #                                    is left
    #   closed since the owner last      refused, spent, finished, handed
    #   looked                           back, cancelled or revoked after the
    #                                    read marker (`runs requests --mark`)
    #
    # — each record saying where it came from (the loop or the owner, at a
    # terminal or not, the date). And the CARRY-OVER report (#closable):
    # which approvals in force the closing rule would close now — a limit
    # spent, or the job finished by the conservative per-kind rule (the
    # crawl's cone exhausted; the last load ended succeeded with no backlog
    # left; a command kind's last run ended succeeded) — WITHOUT closing
    # any: the owner sees that list first.
    class RunRequests
      HEADINGS = { waiting: "waiting for the owner's answer", in_force: "in force",
                   closed: "closed since the owner last looked" }.freeze

      # How a closing by hand reads, by its verb.
      CLOSERS = { "no" => "answered no", "release" => "handed back" }.freeze

      Listing = Data.define(:waiting, :in_force, :closed, :mark)
      # An approval in force the closing rule would close, and why.
      Closable = Data.define(:record, :reason)

      # +cards+: the run-card gateway (a run's exit status; nil = none
      # readable). +complete+: (kind, scope) → whether a crawl's cone is
      # exhausted (the roster's "complete"). +backlog+: slug → the
      # source's unloaded backlog (nil = unmeasured).
      def initialize(approvals:, cards: nil, complete: ->(_kind, _scope) { false }, backlog: ->(_slug) {})
        @approvals = approvals
        @cards = cards
        @complete = complete
        @backlog = backlog
      end

      def listing
        all = @approvals.all.sort_by(&:number)
        mark = @approvals.read_mark
        closed = all.select(&:ended?).select { |record| mark.nil? || record.ended_at > mark }
        Listing.new(waiting: all.select(&:waiting?), in_force: all.select(&:in_force?), closed: closed, mark: mark)
      end

      # The listing as text: three headings, each record its lines
      # (+compact+: one line each — the desk report).
      def lines(listing = self.listing, compact: false)
        mark = listing.mark ? "the marker of #{RunRequests.day(listing.mark)}" : "no marker yet — every closed one"
        HEADINGS.flat_map do |key, heading|
          records = listing.public_send(key)
          head = "#{heading}#{" (#{mark})" if key == :closed}: #{records.empty? ? 'none' : records.size}"
          [head] + records.flat_map { |record| record_lines(record, key, compact) }
        end
      end

      # The approvals in force the closing rule would close now (writes
      # nothing).
      def closable
        @approvals.all.select(&:in_force?).sort_by(&:number).filter_map do |record|
          reason = spent(record) || (finished(record) unless record.standing?)
          reason && Closable.new(record: record, reason: reason)
        end
      end

      # One record as JSON (`runs requests --json`).
      def to_json_h(record)
        { "number" => record.number, "id" => record.id, "state" => record.state, "kind" => record.kind,
          "scope" => record.scope, "limits" => record.limits.to_h, "asked" => record.asked&.to_h,
          "why" => record.why, "words" => record.words, "standing" => record.standing?,
          "price_seconds" => record.price_seconds, "price_note" => record.price_note,
          "origin" => origin_json(record.origin), "answer" => record.answer,
          "requested_at" => RunCards.iso(record.requested_at), "approved_at" => RunCards.iso(record.approved_at),
          "ended_at" => RunCards.iso(record.ended_at), "closing" => record.ended? ? closing(record) : nil,
          "consumed" => @approvals.consumed(record).to_h, "remaining" => @approvals.remaining(record).to_h,
          "runs" => record.runs.map { |entry| { "id" => entry.id, "ending" => entry.ending } },
          "format" => record.format, "path" => record.path }
      end

      def self.day(time) = time&.utc&.strftime("%Y-%m-%d")

      # A budget as "2h30m elapsed, 1,000 passages" ("—" when nothing).
      def self.budget(budget)
        parts = []
        parts << "#{Nabu::Eta.format_seconds([budget.seconds, 0].max)} elapsed" if budget.seconds
        parts << "#{Nabu::Eta.commas([budget.passages, 0].max)} passages" if budget.passages
        parts << "#{Nabu::Eta.commas([budget.bytes, 0].max)} bytes" if budget.bytes
        parts.empty? ? "—" : parts.join(", ")
      end

      # The price as recorded ("~1h (ledger …)"), nil when none was noted.
      def self.price(record)
        return nil if record.price_seconds.nil? && record.price_note.nil?
        return record.price_note.to_s if record.price_seconds.nil?

        "~#{Nabu::Eta.format_seconds(record.price_seconds)}#{" (#{record.price_note})" if record.price_note}"
      end

      private

      def record_lines(record, key, compact)
        head = "  #{record.number}  #{record.kind} #{record.scope} — #{summary(record, key)}"
        rest = [where(record), *("answer: bin/nabu yes #{record.number} · bin/nabu no #{record.number}" if
          key == :waiting)]
        compact ? ["#{head} · #{rest.join(' · ')}"] : [head] + rest.map { |line| "      #{line}" }
      end

      def summary(record, key)
        case key
        when :waiting
          price = RunRequests.price(record)
          "asks up to #{record.limits.render}#{"; price #{price}" if price}"
        when :in_force
          left = @approvals.remaining(record)
          "up to #{record.limits.render}; used #{RunRequests.budget(used(record, left))}, left " \
            "#{RunRequests.budget(left)}#{'; standing' if record.standing?}#{'; a run is live' if live?(record)}"
        else "#{record.state} #{RunRequests.day(record.ended_at)}: #{closing(record)}"
        end
      end

      # Where it came from, and the answer where there is one.
      def where(record)
        made = record.waiting? || record.why ? "asked by #{record.origin&.describe}" : approved_by(record)
        made += ": #{record.why.inspect}" if record.why
        answer = record.answer && RunApprovals::Origin.from_h(record.answer)
        made += "; answered #{record.answer['verb']} by #{answer.describe}" if answer
        closer = record.closed_by && RunApprovals::Origin.from_h(record.closed_by)
        made += "; #{CLOSERS.fetch(record.closed_by['verb'], 'closed')} by #{closer.describe}" if closer
        made += "; words #{record.words.inspect}" if record.words && !record.answer
        made
      end

      def approved_by(record)
        return "approved by #{record.origin&.describe} — carried over from the first format" if record.carried?

        "approved by #{record.origin&.describe}"
      end

      def closing(record) = record.refused? ? "refused by the owner" : record.closing

      def live?(record) = !@approvals.live_entry(record).nil?

      # Used, shown on the meters the approval limits (left non-nil).
      def used(record, left)
        used = @approvals.consumed(record)
        used.with(seconds: left.seconds && used.seconds, passages: left.passages && used.passages,
                  bytes: left.bytes && used.bytes)
      end

      def origin_json(origin)
        origin && { "by" => origin.by, "terminal" => origin.terminal, "at" => RunCards.iso(origin.at),
                    "carried" => origin.carried }
      end

      def spent(record)
        meter, = @approvals.remaining(record).spent
        meter && "its #{meter} limit is spent"
      end

      # The conservative per-kind rule (LongRuns.command_finished's table)
      # read off what is on record; nil = not shown finished.
      def finished(record)
        return "the crawl's cone is exhausted (the roster reads complete)" if
          record.kind == "crawl" && @complete.call("crawl", record.scope)

        last = record.runs.select(&:ended?).max_by { |entry| entry.ended_at.to_f }
        return nil unless last && succeeded?(last)

        if record.kind == "load"
          @backlog.call(record.scope)&.zero? ? "its last load (#{last.id}) ended succeeded with no backlog left" : nil
        elsif record.kind != "crawl"
          "its last run (#{last.id}) ended succeeded"
        end
      end

      def succeeded?(entry)
        card = @cards&.find(entry.id)
        card && card.state == "finished" && card.exit_status.to_i.zero? && !card.exit_status.nil?
      rescue RunCards::Error
        false
      end
    end
  end
end
