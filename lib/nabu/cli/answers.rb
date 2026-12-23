# frozen_string_literal: true

# Nabu::CLI — the owner's two-word answers to the loop's run requests:
# `nabu yes NAME` and `nabu no NAME` (Ops::RunApprovals, architecture §20
# "Who starts"). A yes ACTS: the answer is recorded and the job starts at
# once, detached, under the card (Ops::LongRuns::Control#start_answered!).
# Carved out of lib/nabu/cli.rb, the registry that loads it (outside the
# derivation fingerprint).
require_relative "../ops/run_approvals"
require_relative "../ops/run_cards"
require_relative "../ops/long_runs"
require_relative "runs"

module Nabu
  class CLI < Thor
    desc "yes NAME", "Answer the loop's run request NAME yes — and start the job now (the owner, at a terminal)"
    long_desc <<~HELP, wrap: false
      Answers request NAME yes and STARTS the job at once, detached, held
      to the limit on its card (or the one given here) and charged to it:
      prints its pid, command, estimate, limit and log. When another
      catalog writer is running, the job is queued behind it and starts by
      itself when that ends — its limit is not spent while it waits. At the
      job's end the outcome, the time used and the run's result line are
      written on the card and the register, and the owner's alarm rings
      once.

      NAME is the request's name (`bin/nabu requests` lists them), the name
      of a basket (every asked item, run one after another in one child;
      --except leaves items out), or — for one release — its earlier
      number. A request still answered or running whose run died starts
      again under the same card (the time already used is charged).

      Owner-only: refused without a terminal (and with NABU_RUN_BY=loop).

      Examples:
        nabu yes skvr
        nabu yes skvr --hours 3
        nabu yes first-loads-2026-12-23 --except erab
    HELP
    option :hours, type: :numeric, banner: "N", desc: "Elapsed hours in place of the asked limit"
    option :passages, type: :numeric, banner: "N", desc: "Passages in place of the asked limit (embed, lemma)"
    option :bytes, type: :numeric, banner: "N", desc: "Store growth in place of the asked limit (embed, lemma, reuse)"
    option :share, type: :numeric, banner: "PCT", desc: "A percent of the whole named by --of (embed)"
    option :of, type: :string, banner: "WHOLE", desc: "The whole a --share is of (embed: unembedded)"
    option :except, type: :array, banner: "NAMES", desc: "Basket items left out (they stay asked)"
    option :words, type: :string, banner: "TEXT", desc: "The owner's words, recorded verbatim (default: the command)"
    def yes(ref)
      started_by, terminal = owner_only!("yes")
      gateway = run_answers
      resolution = gateway.resolve(ref, states: %w[asked answered running])
      say resolution.note if resolution.note
      records = answer_each(gateway, leave_out(resolution), started_by: started_by, terminal: terminal, ref: ref)
      start_answered(answer_control, resolution, records)
    rescue Nabu::Ops::RunApprovals::Refused, Nabu::Ops::RunApprovals::Error => e
      raise Thor::Error, "yes refused — #{e.message}"
    end

    desc "no NAME", "Answer the loop's run request NAME no — or cancel it when answered or running (the owner)"
    long_desc <<~HELP, wrap: false
      An asked request NAME is refused: nothing runs. An answered or
      running one is cancelled: a run waiting its turn never starts, a
      live run under it stops at its next progress check (within a
      minute). NAME may be a basket (every open item). Prints one sentence
      per request.

      Owner-only: refused without a terminal (and with NABU_RUN_BY=loop).

      Examples:
        nabu no skvr
    HELP
    option :words, type: :string, banner: "TEXT", desc: "The owner's words, recorded verbatim (default: the command)"
    def no(ref)
      started_by, terminal = owner_only!("no")
      gateway = run_answers
      resolution = gateway.resolve(ref, states: %w[asked answered running])
      resolution.cards.each do |card|
        record, verb = gateway.answer_no!(card.name, started_by: started_by, terminal: terminal,
                                                     words: options[:words] || "no #{ref}")
        note = resolution.note ? " #{resolution.note}" : ""
        say "#{verb == :refused ? 'Refused' : 'Cancelled'} #{record.name}#{note}: #{no_sentence(verb, card, record)}."
      end
    rescue Nabu::Ops::RunApprovals::Refused, Nabu::Ops::RunApprovals::Error => e
      raise Thor::Error, "no refused — #{e.message}"
    end

    no_commands do
      def run_answers
        alive = Nabu::RunsCLI.control_seams.fetch(:alive) { Nabu::ProcessProbe.method(:alive?) }
        Nabu::Ops::RunApprovals.new(dir: Nabu::Ops::RunApprovals.dir(Nabu::Config.load.local_dir), alive: alive)
      end

      # The long-run control the answer starts through (the suite's seams
      # ride RunsCLI.control_seams: nothing is really spawned in a test).
      def answer_control
        config = Nabu::Config.load
        Nabu::Ops::LongRuns::Control.new(config: config, registry: Nabu::SourceRegistry.load(config.sources_path),
                                         cards: Nabu::Ops::LongRuns.cards(config.local_dir),
                                         out: $stdout, **Nabu::RunsCLI.control_seams)
      end

      # Only the owner answers: a command typed at a terminal (the rule
      # RunCards.started_by decides — no terminal, or NABU_RUN_BY=loop, is
      # the loop). Refused before anything is read; [started_by, terminal].
      def owner_only!(verb)
        started_by = Nabu::Ops::RunCards.started_by
        raise Thor::Error, "#{verb} refused — #{Nabu::Ops::RunApprovals::OWNER_ONLY}" unless started_by == "owner"

        [started_by, Nabu::Ops::RunCards.at_terminal?]
      end

      # The resolved cards less a basket's --except items.
      def leave_out(resolution)
        names = Array(options[:except])
        return resolution.cards if names.empty?

        unknown = names - resolution.cards.map(&:name)
        raise Thor::Error, "yes refused — --except names no open item of the basket: #{unknown.join(', ')}" if
          unknown.any?

        resolution.cards.reject { |card| names.include?(card.name) }
      end

      # Each asked card answered yes (the limits given here replace the
      # asked ones); an answered or running one is taken as it stands —
      # unless a run under it is alive, which is said and left alone.
      def answer_each(gateway, cards, started_by:, terminal:, ref:)
        cards.filter_map do |card|
          live = gateway.live_entry(card)
          if live
            say "#{card.name}: already running (pid #{live.pid}, run card #{live.card || live.id}) — " \
                "stop it with bin/nabu no #{card.name}"
            next
          end
          next card unless card.asked?

          gateway.answer_yes!(card.name, started_by: started_by, terminal: terminal, limits: given_limits,
                                         words: options[:words] || typed_yes(ref))
        end
      end

      def given_limits
        limits = Nabu::Ops::RunApprovals::Limits.new(hours: options[:hours], passages: options[:passages],
                                                     bytes: options[:bytes], share_percent: options[:share],
                                                     share_of: options[:of])
        limits.none? && !limits.share_of ? nil : limits
      end

      # The start: a basket answered whole runs its items in series (one
      # chain child); a single request starts its own child. A refused
      # start leaves the answer standing and says why (exit 1).
      def start_answered(control, resolution, records)
        return if records.empty?
        return control.start_basket!(resolution.basket, records) if resolution.basket && records.size > 1

        refused = records.filter_map do |record|
          control.start_answered!(record)
          nil
        rescue Nabu::Ops::LongRuns::Refused => e
          "#{record.name}: answered yes; not started — #{e.message} (the answer stands: the loop's next start of " \
          "#{record.kind} #{record.scope} runs under it)"
        end
        raise Thor::Error, refused.join("\n") if refused.any?
      end

      def no_sentence(verb, before, after)
        return after.on_no.to_s.delete_suffix(".") if verb == :refused
        return "a live run under it stops at its next progress check" if before.running?

        "nothing starts under it (a run waiting its turn is cancelled)"
      end

      # The owner's words when none are given: the command as typed.
      def typed_yes(ref)
        flags = %i[hours passages bytes share of].filter_map { |key| "--#{key} #{options[key]}" if options[key] }
        ["yes", ref, *flags].join(" ")
      end
    end
  end
end
