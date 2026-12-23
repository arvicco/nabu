# frozen_string_literal: true

# Nabu::CLI — the owner's two-word answers to the loop's run requests:
# `nabu yes N` and `nabu no N` (Ops::RunApprovals, architecture §20).
# Carved out of lib/nabu/cli.rb, the registry that loads it (outside the
# derivation fingerprint).
require_relative "../ops/run_approvals"
require_relative "../ops/run_cards"

module Nabu
  class CLI < Thor
    desc "yes N", "Answer the loop's run request N: yes (the owner, at a terminal)"
    long_desc <<~HELP, wrap: false
      Puts request N in force: the loop may then start (and restart) the
      run it asked for — that kind and scope, never wider — within the
      limits it asked, or the ones given here (each form given replaces
      the asked one). Prints one sentence saying what was approved. The
      approval closes by itself when a limit is spent or the job it was
      for finishes — unless --standing.

      Owner-only: refused without a terminal (and with NABU_RUN_BY=loop).
      `nabu runs requests` lists what waits.

      Examples:
        nabu yes 3
        nabu yes 3 --hours 6
        nabu yes 4 --standing
    HELP
    option :hours, type: :numeric, banner: "N", desc: "Elapsed hours in place of the asked limit"
    option :passages, type: :numeric, banner: "N", desc: "Passages in place of the asked limit (embed, lemma)"
    option :bytes, type: :numeric, banner: "N", desc: "Store growth in place of the asked limit (embed, lemma, reuse)"
    option :share, type: :numeric, banner: "PCT", desc: "A percent of the whole named by --of (embed)"
    option :of, type: :string, banner: "WHOLE", desc: "The whole a --share is of (embed: unembedded)"
    option :standing, type: :boolean, default: false, desc: "Do not close when the job it is for finishes"
    option :words, type: :string, banner: "TEXT", desc: "The owner's words, recorded verbatim (default: the command)"
    def yes(ref)
      limits = Nabu::Ops::RunApprovals::Limits.new(hours: options[:hours], passages: options[:passages],
                                                   bytes: options[:bytes], share_percent: options[:share],
                                                   share_of: options[:of])
      record = run_answers.answer_yes!(ref, started_by: Nabu::Ops::RunCards.started_by,
                                            terminal: Nabu::Ops::RunCards.at_terminal?,
                                            limits: limits.none? && !limits.share_of ? nil : limits,
                                            standing: options[:standing], words: options[:words] || typed_yes(ref))
      say "Approved request #{record.number}: the loop may run #{record.kind} #{record.scope} for up to " \
          "#{record.limits.render}#{standing_note(record)}."
    rescue Nabu::Ops::RunApprovals::Refused, Nabu::Ops::RunApprovals::Error => e
      raise Thor::Error, "yes refused — #{e.message}"
    end

    desc "no N", "Answer the loop's run request N: no — or cancel approval N in force (the owner, at a terminal)"
    long_desc <<~HELP, wrap: false
      A waiting request N is refused. An approval N in force is cancelled:
      the loop may no longer start it, and a live run under it stops at its
      next progress check (within a minute). Prints one sentence saying
      what was refused or cancelled.

      Owner-only: refused without a terminal (and with NABU_RUN_BY=loop).

      Examples:
        nabu no 3
    HELP
    def no(ref)
      record, verb = run_answers.answer_no!(ref, started_by: Nabu::Ops::RunCards.started_by,
                                                 terminal: Nabu::Ops::RunCards.at_terminal?)
      if verb == :refused
        say "Refused request #{record.number}: the loop may not run #{record.kind} #{record.scope}."
      else
        say "Cancelled approval #{record.number}: the loop may no longer run #{record.kind} #{record.scope}; a live " \
            "run under it stops at its next progress check."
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
        flags << "--standing" if options[:standing]
        ["yes", ref, *flags].join(" ")
      end

      def standing_note(record)
        record.standing? ? ", standing — it does not close when the job finishes" : ""
      end
    end
  end
end
