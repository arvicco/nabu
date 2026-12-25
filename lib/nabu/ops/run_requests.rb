# frozen_string_literal: true

require "json"

require_relative "../eta"
require_relative "run_pricing"

module Nabu
  module Ops
    # The REGISTER of run requests (architecture §20): one renderer, read
    # from the cards the gateway (Ops::RunApprovals) holds and written by
    # nothing here — the gateway writes its output to the register file
    # the settings overlay names, and `bin/nabu requests` prints the same
    # text in the terminal (#terminal: the heading marks dropped), so the
    # file and the terminal cannot drift.
    #
    # Sections, in order: Asked, Answered, Running (oldest asked first; a
    # basket is a heading with its total estimate, then its items), and
    # Ended (a table, newest first: every card ended since the last gate,
    # then the +earlier+ before it). Each open card says what the job is,
    # why it is asked, what it changes, its estimate and the limit at
    # which it is stopped, what yes and no do and what follows by itself.
    class RunRequests
      # const: ended cards from before the last gate the register shows by default
      EARLIER = 20
      SECTIONS = %w[asked answered running].freeze
      HEAD = {
        "asked" => "Asked", "answered" => "Answered", "running" => "Running"
      }.freeze

      # +line_seconds+: the price over which a job asks; +budget_seconds+:
      # the phase's allowance for longer jobs the loop may start unasked
      # (the pricing rule's constants); +used_seconds+: how much of it the
      # loop's unasked starts since the gate mark used — all said in the
      # register's preamble.
      def initialize(line_seconds: RunPricing::ASK_LINE, budget_seconds: RunPricing::PHASE_BUDGET, used_seconds: 0)
        @line_seconds = line_seconds
        @budget_seconds = budget_seconds
        @used_seconds = used_seconds.to_f
      end

      # The register's markdown. +gate+: the gate mark ({"at" => Time} or
      # nil); +today+: the date the render is stamped with; +earlier+: how
      # many ended cards from before the gate to show (nil = EARLIER).
      def render(cards, gate:, today:, earlier: nil)
        lines = preamble(today)
        SECTIONS.each do |state|
          open = cards.select { |card| card.state == state }.sort_by { |card| [card.asked.at.to_f, card.number.to_i] }
          lines << "" << "## #{HEAD[state]} (#{open.size})"
          open_section(open).each { |line| lines << line }
        end
        lines.concat(ended_section(cards.select(&:ended?), gate, earlier || EARLIER))
        "#{lines.join("\n")}\n"
      end

      # The terminal's print of the same text: no heading marks.
      def self.terminal(markdown) = markdown.gsub(/^#+ /, "")

      # One card as JSON (the CLI's --json).
      def self.to_json_h(card)
        { "name" => card.name, "id" => card.id, "number" => card.number, "state" => card.state,
          "outcome" => card.outcome, "kind" => card.kind, "scope" => card.scope, "basket" => card.basket,
          "what" => card.what, "why_asked" => card.why_asked, "changes" => card.changes,
          "estimate_seconds" => card.estimate_seconds, "basis" => card.basis, "limit_seconds" => card.limit_in_force,
          "limit_reason" => card.limit_reason, "on_yes" => card.on_yes, "on_no" => card.on_no,
          "follows" => card.follows, "queue_row" => card.queue_row, "decision" => card.decision,
          "asked_at" => card.asked.at&.iso8601, "asked_by" => card.asked.by,
          "answered_at" => card.answer&.at&.iso8601, "ended_at" => card.ended_at&.iso8601,
          "outcome_note" => card.outcome_note, "used" => card.used, "result" => card.result,
          "runs" => card.runs.map { |entry| { "id" => entry.id, "ending" => entry.ending, "log" => entry.log } },
          "reconstructed" => card.reconstructed, "path" => card.path, "sample" => card.sample }
      end

      # "3h", "13m29s", "2h26m" (Eta's coarse form); "—" for nil.
      def self.span(seconds) = seconds.nil? ? "—" : Nabu::Eta.format_seconds(seconds)

      private

      def preamble(today)
        line = RunRequests.span(@line_seconds).sub(/\A(\d+)m\z/, '\1 minutes')
        ["# Run requests", "",
         "Rendered by `bin/nabu requests render` from local/config/run_requests/ — never edit by hand. " \
         "Rendered #{today.strftime('%Y-%m-%d')}.",
         "A run request is the loop asking you before it starts one long job on the library: a load, a crawl, an " \
         "embedding run.",
         "The tool decides when to ask, not the loop: #{ask_rule(line)}",
         "Each card says what the job is, why it is asked, what it changes, its estimate and the limit at which it " \
         "is stopped, and what yes and no do.",
         "Yes — `bin/nabu yes NAME` typed at a terminal — starts it at once, or right after the job running now; " \
         "the alarm rings at its end and the outcome is written here.",
         "No — `bin/nabu no NAME` — refuses it and nothing runs; on a running job, no stops it within a minute.",
         "A basket of alike jobs is answered whole by the basket's name, or item by item by each name.",
         "A request not answered by the next gate expires; the loop files it again or drops it with a reason.",
         "States: asked → answered → running → ended (succeeded · failed · stopped · refused · cancelled · " \
         "expired · withdrawn).",
         "Words: a request is the ask, an answer is your yes or no, a run is the job itself (its card under " \
         "`bin/nabu runs`)."]
      end

      # The ask rule in words, with the allowance and how much is used.
      def ask_rule(line)
        return "a job priced over the line (#{line}) is asked; the phase has no allowance for longer jobs." unless
          @budget_seconds.to_f.positive?

        used = @used_seconds.positive? ? "#{RunRequests.span(@used_seconds)} used" : "none used"
        "a job priced over the line (#{line}) is asked unless it fits the phase's allowance for longer jobs " \
          "(#{RunRequests.span(@budget_seconds)} a phase, counted from the last gate; #{used}); a job priced over " \
          "the allowance is always asked."
      end

      # The open cards, a basket's items under its heading.
      def open_section(cards)
        lines = []
        done = []
        cards.each do |card|
          next if done.include?(card)

          if card.basket
            items = cards.select { |other| other.basket == card.basket }
            done.concat(items)
            total = items.sum { |item| item.estimate_seconds.to_f }
            lines << "" << "### basket #{card.basket} — #{items.size} item(s), estimate #{RunRequests.span(total)} " \
                           "in all"
            items.each { |item| lines.concat(card_lines(item, "####")) }
          else
            done << card
            lines.concat(card_lines(card, "###"))
          end
        end
        lines
      end

      def card_lines(card, mark)
        lines = ["", "#{mark} #{card.name} — #{card.title}", byline(card)]
        lines << item("What", card.what)
        lines << item("Why asked", card.why_asked) if card.asked?
        lines << item("What it changes", changes(card.changes))
        lines << item("Estimate", estimate(card))
        lines << item("Limit", "#{RunRequests.span(card.limit_in_force)} — #{limit_reason(card)}")
        lines << item("Sample before the read", card.sample) if card.sample
        lines.concat(state_items(card))
        lines
      end

      def state_items(card)
        case card.state
        when "asked"
          [item("Yes", card.on_yes), item("No", card.on_no), item("Follows by itself", card.follows),
           (item("Related decision", card.decision) if card.decision),
           "- **Answer:** `bin/nabu yes #{card.name}` · `bin/nabu no #{card.name}`"].compact
        when "answered"
          [item("Follows by itself", card.follows), "- **Not started yet** — `bin/nabu no #{card.name}` cancels it"]
        else
          entry = card.runs.max_by { |run| run.started_at.to_f }
          [item("Running since", "#{entry.started_at.utc.strftime('%Y-%m-%d %H:%MZ')} (run #{entry.id})"),
           (item("Log", entry.log) if entry.log), item("Follows by itself", card.follows),
           "- **Stop:** `bin/nabu no #{card.name}`"].compact
        end
      end

      def byline(card)
        parts = []
        parts << "earlier number #{card.number}" if card.reconstructed
        parts << asked_phrase(card)
        parts << "answered yes #{card.answer.at.utc.strftime('%Y-%m-%d')}" if card.answer && !card.asked?
        parts << "queue row #{card.queue_row}" if card.queue_row
        parts << "decision #{card.decision.split(' — ').first}" if card.decision
        parts << "expires at the next gate" if card.asked?
        parts.join(" · ")
      end

      def asked_phrase(card)
        return "approved by the owner #{card.answer.at.utc.strftime('%Y-%m-%d')}" if card.answer&.verb == "approve"

        "asked by #{card.asked.by == 'loop' ? 'the loop' : 'the owner'} #{card.asked.day}"
      end

      def limit_reason(card)
        return "given by the owner at the answer" if card.answer&.limit_given

        card.limit_reason
      end

      def item(label, text) = "- **#{label}:** #{sentence(text)}"

      def sentence(text)
        body = text.to_s.strip
        body.match?(/[.!?]\z/) ? body : "#{body}."
      end

      def estimate(card)
        return card.basis.to_s if card.estimate_seconds.nil?

        "~#{RunRequests.span(card.estimate_seconds)} — #{card.basis}"
      end

      def changes(changes)
        hash = changes.to_h.transform_keys(&:to_s)
        parts = []
        parts << "#{Nabu::Eta.commas(hash['documents'])} documents" if hash["documents"]
        parts << "#{Nabu::Eta.commas(hash['passages'])} passages" if hash["passages"]
        parts << hash["passages_note"] if hash["passages_note"]
        parts << "+#{Nabu::Eta.commas(hash['held'])} held" if hash["held"]
        parts << hash["note"] if hash["note"]
        parts << (hash["disk_bytes"] ? "disk: #{bytes(hash['disk_bytes'])}" : "disk: priced at the first re-price")
        parts.join("; ")
      end

      def bytes(count)
        value = count.to_f
        return "#{format('%.1f', value / 1e9)} GB" if value >= 1e9

        "#{format('%.0f', value / 1e6)} MB"
      end

      def ended_section(ended, gate, earlier)
        mark = gate && gate["at"]
        since, before = ended.sort_by { |card| [-card.ended_at.to_f, card.name] }
                             .partition { |card| mark && card.ended_at >= mark }
        shown = before.first(earlier)
        lines = ["", "## Ended (#{ended.size}) — since the last gate: #{since.size} · earlier: #{before.size}"]
        unless ended.empty?
          lines << "" << "| name | earlier no. | job | asked / answered | outcome | how it ended | used of limit |"
          lines << "|---|---|---|---|---|---|---|"
          (since + shown).each { |card| lines << row(card) }
        end
        if before.size > shown.size
          lines << "" << "#{before.size - shown.size} earlier ended request(s) not shown " \
                         "(`bin/nabu requests --ended N` shows more)."
        end
        lines << "" << "Each ended card's full fields: `bin/nabu requests show NAME`. Fields marked " \
                       "\"not recorded at filing\" were never written when the request was made."
        lines
      end

      def row(card)
        used = card.used ? "#{RunRequests.span(card.used['seconds'])} of #{RunRequests.span(card.used['of'])}" : "—"
        cells = [card.name, card.reconstructed ? card.number.to_s : "—", "#{card.kind} #{card.scope}",
                 exchange(card), card.outcome, card.outcome_note.to_s, used]
        "| #{cells.map { |cell| cell.to_s.gsub('|', '\\|') }.join(' | ')} |"
      end

      def exchange(card)
        answer = card.answer
        day = ->(time) { time&.utc&.strftime("%m-%d") }
        return "approved by the owner #{day.call(answer.at)}" if answer&.verb == "approve"

        who = card.asked.by == "loop" ? "loop" : "owner"
        said = answer ? "#{answer.verb} #{day.call(answer.at)}" : "not answered"
        "#{who} #{day.call(card.asked.at)} · #{said}"
      end
    end
  end
end
