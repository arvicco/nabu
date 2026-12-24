# frozen_string_literal: true

# The `nabu requests` command family — the run requests' register in the
# terminal (the same text the register file carries), one card in full,
# the render, the one migration of the older records, the loop's
# withdraw and gate, and the write-through of the register's path in
# the settings overlay. Lives under cli/ (outside the derivation
# fingerprint).
require "json"
require "yaml"

require_relative "../config"
require_relative "../process_probe"
require_relative "../ops/run_approvals"
require_relative "../ops/run_cards"
require_relative "../ops/run_request_migration"
require_relative "../ops/run_requests"
require_relative "../ops/settings_line"
require_relative "../store"
require_relative "../store/ledger"

module Nabu
  # `nabu requests`: the run requests (Ops::RunApprovals, architecture
  # §20) — what the loop asks before it starts a long job, the owner's
  # answers (`bin/nabu yes NAME` / `bin/nabu no NAME`) and how each job
  # ended.
  class RequestsCLI < Thor
    namespace "requests"
    default_command :list

    class << self
      # The suite's seams: alive (pid → bool).
      attr_writer :seams

      def seams = @seams || {}
    end

    def self.exit_on_failure?
      true
    end

    desc "list", "The register in the terminal: asked · answered · running · ended (the same cards as the file)"
    long_desc <<~HELP, wrap: false
      Prints the run requests exactly as the register file reads (the one
      renderer; heading marks dropped): the asked cards — what the job is,
      why it is asked, what it changes, its estimate and limit, what yes
      and no do — then the answered and running ones, then the ended ones
      as a table (every one since the last gate, then the --ended N before
      it; default #{Nabu::Ops::RunRequests::EARLIER}). Reads only.

      Examples:
        nabu requests
        nabu requests --ended 50
        nabu requests --json
    HELP
    option :ended, type: :numeric, banner: "N", desc: "Ended requests from before the last gate to show"
    option :json, type: :boolean, default: false, desc: "Machine-readable output (every card)"
    def list
      gateway = run_requests
      cards = gateway.all
      return say(JSON.pretty_generate(cards.map { |card| Nabu::Ops::RunRequests.to_json_h(card) })) if options[:json]

      text = Nabu::Ops::RunRequests.new.render(cards, gate: gateway.gate_mark, today: Time.now.utc.to_date,
                                                      earlier: options[:ended]&.to_i)
      say Nabu::Ops::RunRequests.terminal(text)
    rescue Nabu::Ops::RunApprovals::Error => e
      raise Thor::Error, "requests: #{e.message}"
    end

    desc "show NAME", "One request with every field, including what was reconstructed at the migration"
    def show(ref)
      card = run_requests.resolve(ref).cards.first
      say File.read(card.path, encoding: Encoding::UTF_8)
    rescue Nabu::Ops::RunApprovals::Refused, Nabu::Ops::RunApprovals::Error => e
      raise Thor::Error, "requests show: #{e.message}"
    end

    desc "render", "Write the register file now (the path the settings overlay names under boards.run_requests)"
    def render
      say run_requests.render!
    rescue Nabu::Ops::RunApprovals::Error => e
      raise Thor::Error, "requests render: #{e.message}"
    end

    desc "migrate", "Convert every older run record (local/config/run_approvals/) to a format-3 card — once"
    long_desc <<~HELP, wrap: false
      Reads every record under local/config/run_approvals/ (formats 1 and
      2), joins each to its run cards (and, for a job that ran outside its
      request, the history ledger's run row), names it, writes it as a
      format-3 card under local/config/run_requests/ through the gateway,
      and removes the old folder only when every record read was written
      and validates. Prints the counts, then the register line.

      --supplement FILE: a YAML file keyed by the old number giving any
      of what, follows, queue_row, decision, changes — fields the older
      records never carried; each lands with a line under
      "reconstructed". --dry-run prints the table of what would be
      written and writes nothing. A second run finds nothing to migrate.

      Examples:
        nabu requests migrate --dry-run --supplement /path/to/supplement.yml
        nabu requests migrate --supplement /path/to/supplement.yml
    HELP
    option :supplement, type: :string, banner: "FILE", desc: "Fields the old records never carried, by old number"
    option :dry_run, type: :boolean, default: false, desc: "Print what would be written; write nothing"
    def migrate
      config = Nabu::Config.load
      migration = Nabu::Ops::RunRequestMigration.new(
        local_dir: config.local_dir, gateway: run_requests, supplement: supplement,
        ledger_row: ->(id) { Nabu::Store::Ledger.run_row(config.history_path, id) }
      )
      result = migration.run(dry_run: options[:dry_run])
      result.lines.each { |line| say line }
      raise Thor::Error, "requests migrate: not done" unless result.ok
    end

    desc "withdraw NAME --reason TEXT", "Withdraw an asked or answered request (the loop or the owner: it only reduces)"
    option :reason, type: :string, required: true, banner: "TEXT", desc: "Why, in words (kept on the card)"
    def withdraw(ref)
      gateway = run_requests
      resolution = gateway.resolve(ref, states: %w[asked answered])
      resolution.cards.each do |card|
        done = gateway.withdraw!(card.name, reason: options[:reason], started_by: Nabu::Ops::RunCards.started_by,
                                            terminal: Nabu::Ops::RunCards.at_terminal?)
        say "Withdrew #{done.name}#{" #{resolution.note}" if resolution.note}: nothing runs under it."
      end
    rescue Nabu::Ops::RunApprovals::Refused, Nabu::Ops::RunApprovals::Error => e
      raise Thor::Error, "requests withdraw refused — #{e.message}"
    end

    desc "gate", "The gate: every asked request expires and the gate mark is written (the loop, at every gate)"
    long_desc <<~HELP, wrap: false
      At every phase gate: each request still asked expires (the loop
      files it again or drops it with a reason), and the gate mark
      (local/config/run_requests/gate.yml) is written — "ended since the
      last gate" counts from it. Anyone may run it: it only reduces.
    HELP
    def gate
      expired = run_requests.gate!
      names = expired.any? ? ": #{expired.map(&:name).join(', ')}" : ""
      say "gate marked: #{expired.size} asked request(s) expired#{names}"
    rescue Nabu::Ops::RunApprovals::Error => e
      raise Thor::Error, "requests gate: #{e.message}"
    end

    desc "reprice", "Re-price every asked request by the ask rule now (the loop): estimate, basis, limit, disk"
    long_desc <<~HELP, wrap: false
      For every request still ASKED, prices the job now exactly as a loop
      start would (`nabu runs price`: the ledger's rate table, the last
      sync, a discover and a time-boxed parse sample) and writes on the
      card its estimate, the basis, what it changes (with the disk
      figure), the limit (#{Nabu::Ops::RunPricing::LIMIT_FACTOR}x the estimate, #{Nabu::Ops::RunPricing::LIMIT_FLOOR / 60} minutes at least — a limit
      the loop asked at filing is kept under "reconstructed"), why it is
      asked, and when it was priced; then renders the register once.

      It never changes a state, withdraws, answers or starts anything: a
      card the price now puts under the line stays asked and says
      "priced under the line today; kept because the owner has not
      answered". A card that cannot be priced is left as it was, the line
      saying why. Anyone may run it: it only re-describes.
    HELP
    def reprice
      config = Nabu::Config.load
      gateway = run_requests
      control = reprice_control(config)
      asked = gateway.all.select(&:asked?)
      return say("requests reprice: no asked request") if asked.empty?

      at = Time.now.utc
      fields = {}
      asked.each do |card|
        quote = control.quote(kind: card.kind, scope: card.scope,
                              request: Nabu::Ops::LongRuns::Request.new(passages: card_passages(card)))
        limit = quote[:limit] || card.limit_seconds
        fields[card.name] = Nabu::Ops::RunPricing.card_fields(
          price: quote[:price], decision: quote[:decision], limit: limit,
          limit_reason: quote[:limit] ? quote[:limit_reason] : card.limit_reason, at: at
        )
      rescue Nabu::Ops::LongRuns::Refused => e
        say "#{card.name}: not repriced — #{e.message}"
      end
      cards, register = gateway.reprice!(fields)
      cards.each { |card| say reprice_line(card) }
      say register
    rescue Nabu::Ops::RunApprovals::Error => e
      raise Thor::Error, "requests reprice: #{e.message}"
    end

    desc "board PATH", "Set the register file's path in the settings overlay (boards.run_requests)"
    long_desc <<~HELP, wrap: false
      Writes the one key boards.run_requests in local/config/settings.yml
      (a relative PATH is read against the repository root), keeping every
      other line of the file byte for byte. Prints nothing of the file.

      Example:
        nabu requests board .docs/run-requests.md
    HELP
    def board(path)
      config = Nabu::Config.load
      verb = Nabu::Ops::SettingsLine.new(path: Nabu::Config.local_settings_path(config.local_dir))
                                    .set!(keys: Nabu::Ops::RunApprovals::SETTING, value: path)
      say "#{verb == :added ? 'set' : 'replaced'} #{Nabu::Ops::RunApprovals::SETTING.join('.')} in the settings " \
          "overlay; every other line kept"
    rescue Nabu::Ops::SettingsLine::Error => e
      raise Thor::Error, "requests board: #{e.message}"
    end

    no_commands do
      def run_requests
        alive = self.class.seams.fetch(:alive) { Nabu::ProcessProbe.method(:alive?) }
        Nabu::Ops::RunApprovals.new(dir: Nabu::Ops::RunApprovals.dir(Nabu::Config.load.local_dir), alive: alive)
      end

      # The pricer behind `reprice`: the long-run control's quote (the
      # suite plants its seams through RunsCLI.control_seams).
      def reprice_control(config)
        require_relative "../ops/long_runs"
        require_relative "../source_registry"
        seams = defined?(Nabu::RunsCLI) ? Nabu::RunsCLI.control_seams : {}
        Nabu::Ops::LongRuns::Control.new(config: config, registry: Nabu::SourceRegistry.load(config.sources_path),
                                         cards: Nabu::Ops::LongRuns.cards(config.local_dir), out: $stdout,
                                         **seams.slice(:pricer, :alive, :ledger, :budget))
      end

      # A card's passage count, when it carries one (a load whose parse
      # cannot be measured is priced over it).
      def card_passages(card)
        value = card.changes["passages"]
        value.is_a?(Numeric) ? value : nil
      end

      def reprice_line(card)
        estimate = card.estimate_seconds ? "~#{Nabu::Eta.format_seconds(card.estimate_seconds)}" : "no price"
        "#{card.name}: #{estimate}, limit #{Nabu::Eta.format_seconds(card.limit_seconds)} — #{card.why_asked}"
      end

      def supplement
        return {} unless options[:supplement]

        data = YAML.safe_load_file(options[:supplement])
        raise Thor::Error, "requests migrate: the supplement is not a mapping by old number" unless data.is_a?(Hash)

        data
      rescue Psych::Exception, SystemCallError => e
        raise Thor::Error, "requests migrate: the supplement does not read (#{e.class})"
      end
    end
  end
end
