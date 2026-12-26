# frozen_string_literal: true

require "io/console"
require "thor"
require_relative "version"
require_relative "display"
require_relative "duration_format"
require_relative "cli/data"
require_relative "cli/lect"
require_relative "cli/layer"
require_relative "cli/index"
require_relative "cli/creds"
require_relative "cli/export"
require_relative "cli/runs"
require_relative "cli/requests"
require_relative "cli/reconstruct"
require_relative "cli/reuse"
require_relative "links_mine_commands"

# CLI flag conventions (P90-3 standing rules, applied whenever a command is
# next touched — never as a sweep):
#   ① `--lang` is the ONE language-filter spelling, accepting a comma list
#      where plural makes sense; legacy spellings (`--langs`, `--languages`)
#      stay as quiet aliases of it.
#   ② `--json` is the machine-readable opt-in convention (`--format` is
#      reserved for commands with more than two real formats).
module Nabu
  # Command-line entry point. Only `version` is functional in Phase 0; the
  # ingest/query subcommands are stubs that report "not implemented" and exit 1
  # so scripts and CI can rely on the failure signal before the real work lands.
  class CLI < Thor
    include DurationFormat

    # The DataCLI namespace note applies at the root too: without it Thor
    # 1.5's `tree` labels its root with the class auto-namespace ("nabu:c_l_i").
    namespace "nabu"

    # The tag-semantics note the axis-grouped surfaces (`list --axis`,
    # `status --axis`, P35-1) state ONCE: axes are TAGS over the source list,
    # so a source appears under every axis it serves — never a folder owning it.
    AXIS_TAG_NOTE = "Axes are tags, not folders — a source appears under every desk it serves."

    # Raise Thor::Error (rather than aborting the process abruptly) so failures
    # surface a clean stderr message and a non-zero exit status.
    def self.exit_on_failure?
      true
    end

    # The commands bin/nabu boots WITHOUT the adapter tree (lib/nabu_core.rb
    # alone): they read the catalogue and never construct an adapter, so a
    # search or a define does not pay for loading every adapter file first.
    # A registry entry that resolves its adapter class loads the tree on
    # demand (SourceRegistry::Entry#adapter_class). Every other command,
    # and these with a writing flag, boot the whole library.
    READER_COMMANDS = %w[
      align axis char cite clarify cognates collocates concord define entity etym help info keywords kind
      language lemma links list parallels person place search sense show signs tree version vocab
    ].freeze
    WRITING_FLAGS = /\A--(?:batch|restart|export|dry-run|workers)/

    def self.reader_command?(args)
      args = Array(args).map(&:to_s)
      return true if args.empty? || Thor::HELP_MAPPINGS.include?(args.first) || Thor::HELP_MAPPINGS.include?(args[1])
      return false if args.any? { |arg| arg.match?(WRITING_FLAGS) }

      READER_COMMANDS.include?(args.first)
    end

    # `nabu search --help` (owner report 2026-07-18): this Thor build does
    # not intercept a help flag AFTER a command name, so "--help" reached
    # FTS5 as the literal query. Route `nabu CMD --help|-h` to `nabu help
    # CMD` for every known command; a literal "--help" stays searchable via
    # quoting inside a longer query (the fts literal fallback).
    def self.start(given_args = ARGV, config = {})
      if Thor::HELP_MAPPINGS.include?(given_args[1]) &&
         all_commands.key?(normalize_command_name(given_args.first.to_s))
        given_args = ["help", given_args.first]
      end
      # P44-i1b: a ^C is an OPERATOR DECISION, not a crash — one honest line
      # and the conventional 130, never a thread-backtrace storm. (Open3's
      # internal reader threads also die noisily at interrupt; bin/nabu turns
      # their report_on_exception chatter off.) State safety is the atomic
      # fetchers' job — an interrupted acquisition leaves staging debris the
      # next run sweeps, announced.
      super
    rescue Interrupt
      warn "\n#{interrupted_line(given_args)}"
      exit 130
    end

    # What a re-run does after a ^C: the generic line, or a command's own
    # where a re-run continues rather than starting fresh.
    INTERRUPTED_LINES = {
      %w[reconstruct receive] => "interrupted — run the same command again: it checks the drive again and " \
                                 "continues the copy; what already arrived is not copied twice."
    }.freeze
    INTERRUPTED_GENERIC = "interrupted — partial work is staged safely; the next run cleans up and starts fresh."
    # An export (backupset --export) re-run to the same folder resumes:
    # rsync -a --delete per entry copies only what is missing or changed.
    INTERRUPTED_EXPORT = "interrupted — run the same command again: the copy continues where it stopped; what " \
                         "already arrived is not copied twice."

    def self.interrupted_line(args)
      args = Array(args)
      if args.first(2) == %w[reconstruct backupset] && args.any? { |arg| arg.to_s.start_with?("--export") }
        return INTERRUPTED_EXPORT
      end

      INTERRUPTED_LINES.fetch(args.first(2), INTERRUPTED_GENERIC)
    end

    # The --display flag, shared by every command that renders passage text to
    # the terminal (P27-0: show, align, search, concord, parallels, cognates).
    # Modes come from the Nabu::Display registry so sibling packets can add
    # modes (reading, …) without touching this declaration.
    def self.display_option
      option :display, type: :string, default: Nabu::Display::DEFAULT_MODE, banner: "MODE",
                       desc: "Display mode: default (config/display.yml policies), " \
                             "full (every stored byte, no transforms), plain (strip all " \
                             "defined mark classes), reading (edition apparatus simplified, " \
                             "qere read), diplomatic (edition marks as stored), " \
                             "translit (romanized rendering), " \
                             "mono (default without token colors) — see docs/display.md"
    end

    desc "version", "Print the Nabu version"
    def version
      say Nabu::VERSION
    end

    desc "data SUBCOMMAND ...ARGS", "The nabu-data production rail: document and build publishable derived datasets"
    subcommand "data", DataCLI

    desc "lect SUBCOMMAND ...ARGS", "Per-document lect rulings: the journaled overlay tier of lect resolution"
    subcommand "lect", LectCLI

    desc "creds SUBCOMMAND ...ARGS", "Stored upstream credentials (gated member areas): set, list"
    subcommand "creds", CredsCLI

    # P61-2: `nabu layer` is the core-layers front door — today one
    # command, `suggest`, the generalized census (lect + dating + places +
    # script sections). `nabu lect suggest` stays as the historical alias;
    # both run the same report.
    desc "layer SUBCOMMAND ...ARGS", "Core-layer postures: the generalized suggest front door"
    subcommand "layer", LayerCLI

    # P112-3: the fulltext-index operations surface — gauges,
    # freshness stamps, and the standalone merge consolidation; P168 adds
    # the explicit per-source slice refresh (index_policy: deferred).
    desc "index SUBCOMMAND ...ARGS",
         "Fulltext-index operations: doctor (gauges + freshness), refresh SLUG (one source's slice)"
    subcommand "index", IndexCLI

    # P121-1: `nabu export` is a command family — the research tables
    # (documents, links: a file + license manifest under exports/) and the
    # passage stream, which stays the DEFAULT command so `nabu export
    # --format jsonl ...` is byte-unchanged (ExportCLI).
    desc "runs [SUBCOMMAND] ...ARGS",
         "What runs on this box: the run cards (list, show ID, --json); close-stale (ledger rows nobody closed)"
    subcommand "runs", RunsCLI

    # The run requests: what the loop asks before a long job, the owner's
    # answers, how each job ended — the register in the terminal.
    desc "requests [SUBCOMMAND] ...ARGS",
         "Run requests: the register (asked · answered · running · ended), show NAME, render, migrate, gate"
    subcommand "requests", RequestsCLI

    # P180: the bare-clone story as two read-only cards — the ordered
    # bootstrap plan with measured ETAs, and the probe battery against the
    # published census.
    desc "reconstruct SUBCOMMAND ...ARGS",
         "Bare-clone reconstruction: plan (ordered bootstrap with measured ETAs), verify (census probes)"
    subcommand "reconstruct", ReconstructCLI

    desc "export SUBCOMMAND ...ARGS",
         "Research exports — documents/links tables with a license manifest — and the passage stream"
    subcommand "export", ExportCLI

    # The reuse-batch redesign: the parallels postings engine's store —
    # build (the census, the only trigger) and status (provenance +
    # staleness).
    desc "reuse SUBCOMMAND ...ARGS",
         "Gram-postings stores for parallels --engine postings: build SCOPE, status"
    subcommand "reuse", ReuseCLI
  end
end

# The CLI command areas (pure carve-outs of the one CLI class above).
require_relative "cli/sync"
require_relative "cli/census"
require_relative "cli/profile"
require_relative "cli/admin"
require_relative "cli/query"
require_relative "cli/links"
require_relative "cli/clarify"
require_relative "cli/enrich"
require_relative "cli/meter"
require_relative "cli/lexicon"
require_relative "cli/signs"
require_relative "cli/reference"
require_relative "cli/passage_display"
require_relative "cli/entities"
require_relative "cli/senses"
require_relative "cli/roots"
require_relative "cli/meaning"
require_relative "cli/progress"
require_relative "cli/answers"
require_relative "cli/support"
require_relative "cli/language_stage_guard"

# A stage typed in a language option is taken by the readers that filter
# by stage and refused in a sentence by every other command (the guard's
# note) — one gate for every Thor class with a --lang command.
[Nabu::CLI, Nabu::ExportCLI, Nabu::ReuseCLI, Nabu::LectCLI].each do |commands|
  commands.include(Nabu::LanguageStageGuard)
end
