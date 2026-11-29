# frozen_string_literal: true

require "time"

require_relative "run_cards"

module Nabu
  module Ops
    # The WATCHER behind `nabu runs watch` (architecture §20): an outside
    # process that polls the run cards and says one line whenever a run's
    # READ state changes — started, finished (exit status + result line),
    # stopped, cancelled, queued, stopping, died, stalled, overrun. It reads
    # only: it never signals, restarts or writes anything; every state it
    # reports is the cards' own read-time computation (RunCards), so a
    # watcher that is not running loses nothing but its lines.
    #
    # The first poll is the baseline: one line per live or queued card
    # (ended cards are history and stay silent). Later polls print only
    # changes — a card that appears, or one whose state moved.
    class RunWatch
      # The read states that need the owner's eye on a run that should be live.
      ALARM_STATES = %w[died stalled overrun].freeze

      def initialize(cards:)
        @cards = cards
        @seen = nil
      end

      # The lines this poll owes (possibly none).
      def poll
        cards = @cards.all
        first = @seen.nil?
        before = @seen || {}
        @seen = cards.to_h { |card| [card.id, card.state] }
        lines = cards.filter_map do |card|
          if first
            baseline(card) if card.live? || card.queued?
          elsif before[card.id] != card.state
            change(card, before[card.id])
          end
        end
        lines.map { |text| "#{@cards.now.iso8601} #{text}" }
      end

      # The cards of runs that should be live but read died/stalled/overrun
      # (a died card the owner closed is recorded died and no longer counts).
      def alarms
        @cards.all.select do |card|
          ALARM_STATES.include?(card.state) && %w[running stopping].include?(card.recorded_state)
        end
      end

      private

      def baseline(card) = "#{card.state.upcase} #{subject(card)} — #{detail(card)}"

      def change(card, was)
        verb = case card.state
               when "running" then %w[stalled overrun].include?(was) ? "RUNNING again" : "STARTED"
               else card.state.upcase
               end
        "#{verb} #{subject(card)} — #{detail(card)}"
      end

      def subject(card) = "#{card.kind} of #{card.scope} [#{card.id}]"

      def detail(card)
        case card.state
        when "queued" then "queued by #{card.queued_by}; start: nabu runs start #{card.id}"
        when "running", "stopping" then "pid #{card.pid}#{price(card)}"
        when "stalled" then "pid #{card.pid}; heartbeat silent since #{RunCards.iso(card.heartbeat_at)}"
        when "overrun" then "pid #{card.pid}; past #{RunCards::OVERRUN_FACTOR}x its price#{price(card)}"
        when "died" then died(card)
        when "finished" then "exit #{card.exit_status}: #{card.result}"
        else card.result.to_s
        end
      end

      def died(card)
        return card.result.to_s if card.recorded_state == "died"

        "pid #{card.pid} gone without its finish write"
      end

      def price(card)
        card.price_seconds ? " (priced ~#{Nabu::Eta.format_seconds(card.price_seconds)})" : " (unpriced)"
      end
    end
  end
end
