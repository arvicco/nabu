# frozen_string_literal: true

# Nabu::CLI — the owner's two-word answers to the loop's run requests:
# `nabu yes NAME` and `nabu no NAME` (Ops::RunApprovals, architecture
# §20). Carved out of lib/nabu/cli.rb, the registry that loads it (outside
# the derivation fingerprint).
require_relative "../ops/run_approvals"
require_relative "../ops/run_cards"

module Nabu
  class CLI < Thor
    desc "yes NAME", "Answer the loop's run request NAME: yes (the owner, at a terminal)"
    long_desc <<~HELP, wrap: false
      Answers request NAME yes: the loop may then start the job it asked
      for — that kind and scope, never wider — within the limit on its
      card, or the one given here (each form given replaces the asked
      one). NAME is the request's name (`bin/nabu requests` lists them),
      the name of a basket (every asked item), or — for one release — its
      earlier number. Prints one sentence per request answered.

      Owner-only: refused without a terminal (and with NABU_RUN_BY=loop).

      Examples:
        nabu yes skvr
        nabu yes skvr --hours 3
    HELP
    option :hours, type: :numeric, banner: "N", desc: "Elapsed hours in place of the asked limit"
    option :passages, type: :numeric, banner: "N", desc: "Passages in place of the asked limit (embed, lemma)"
    option :bytes, type: :numeric, banner: "N", desc: "Store growth in place of the asked limit (embed, lemma, reuse)"
    option :share, type: :numeric, banner: "PCT", desc: "A percent of the whole named by --of (embed)"
    option :of, type: :string, banner: "WHOLE", desc: "The whole a --share is of (embed: unembedded)"
    option :words, type: :string, banner: "TEXT", desc: "The owner's words, recorded verbatim (default: the command)"
    def yes(ref)
      limits = Nabu::Ops::RunApprovals::Limits.new(hours: options[:hours], passages: options[:passages],
                                                   bytes: options[:bytes], share_percent: options[:share],
                                                   share_of: options[:of])
      gateway = run_answers
      resolution = gateway.resolve(ref, states: %w[asked])
      resolution.cards.each do |card|
        record = gateway.answer_yes!(card.name, started_by: Nabu::Ops::RunCards.started_by,
                                                terminal: Nabu::Ops::RunCards.at_terminal?,
                                                limits: limits.none? && !limits.share_of ? nil : limits,
                                                words: options[:words] || typed_yes(ref))
        say "Answered yes to #{record.name}#{" #{resolution.note}" if resolution.note}: the loop may run " \
            "#{record.kind} #{record.scope} for up to #{record.limits.render}."
      end
    rescue Nabu::Ops::RunApprovals::Refused, Nabu::Ops::RunApprovals::Error => e
      raise Thor::Error, "yes refused — #{e.message}"
    end

    desc "no NAME", "Answer the loop's run request NAME: no — or cancel it when answered or running (the owner)"
    long_desc <<~HELP, wrap: false
      An asked request NAME is refused: nothing runs. An answered or
      running one is cancelled: a live run under it stops at its next
      progress check (within a minute). Prints one sentence per request.

      Owner-only: refused without a terminal (and with NABU_RUN_BY=loop).

      Examples:
        nabu no skvr
    HELP
    option :words, type: :string, banner: "TEXT", desc: "The owner's words, recorded verbatim (default: the command)"
    def no(ref)
      gateway = run_answers
      resolution = gateway.resolve(ref, states: %w[asked answered running])
      resolution.cards.each do |card|
        record, verb = gateway.answer_no!(card.name, started_by: Nabu::Ops::RunCards.started_by,
                                                     terminal: Nabu::Ops::RunCards.at_terminal?,
                                                     words: options[:words] || "no #{ref}")
        note = resolution.note ? " #{resolution.note}" : ""
        if verb == :refused
          say "Refused #{record.name}#{note}: #{record.on_no}."
        else
          say "Cancelled #{record.name}#{note}: a live run under it stops at its next progress check."
        end
      end
    rescue Nabu::Ops::RunApprovals::Refused, Nabu::Ops::RunApprovals::Error => e
      raise Thor::Error, "no refused — #{e.message}"
    end

    no_commands do
      def run_answers
        Nabu::Ops::RunApprovals.new(dir: Nabu::Ops::RunApprovals.dir(Nabu::Config.load.local_dir))
      end

      # The owner's words when none are given: the command as typed.
      def typed_yes(ref)
        flags = %i[hours passages bytes share of].filter_map { |key| "--#{key} #{options[key]}" if options[key] }
        ["yes", ref, *flags].join(" ")
      end
    end
  end
end
