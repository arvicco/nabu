# frozen_string_literal: true

require "yaml"
require "fileutils"

module Nabu
  # The fetch-grant gate (P42-r1, owner-approved design 2026-07-23). Some
  # sources carry a right to fetch that a PUBLIC clone of nabu does NOT convey
  # (no public license covers the retrieval). A future user's sync of such a
  # source must not fetch under someone else's grant — so a
  # `grant_required: true` source demands an explicit, recorded acknowledgment
  # before its first fetch.
  #
  # This is DISTINCT from ordinary public-license obligations: CC BY-NC-SA needs
  # no gate (the license-class machinery already carries attribution and the
  # no-redistribution posture). The gate criterion is solely "the right to FETCH
  # is not conveyed by a public license."
  #
  # The gate is an ON-RAMP, not just a wall: every refusal and every batch skip
  # points at the request scaffold (the registry's request_hint — whom to ask
  # and what to promise), so a new user learns how to obtain their own grant.
  #
  # This class owns the POLICY and the ledger record; the interactive IO (the
  # TTY prompt, reading the typed word) lives in the CLI, which drives this gate.
  class GrantGate
    # The word a user must type to acknowledge (not y/n — a deliberate,
    # unambiguous act). Compared case-insensitively after stripping.
    TYPED_WORD = "granted"

    # +ledger+ is the history ledger (Store::Ledger db handle) — nil is
    # tolerated as "no ledger yet". +grants_path+ (P70, the derivability
    # contract) is config/grants.yml — the SOURCE OF TRUTH: record! writes
    # it first (the ledger row is a historical mirror), acknowledged?
    # reads it first (ledger fallback covers pre-P70 boxes), and a restore
    # from canonical+config alone keeps every grant. +provenance_path+ is
    # the instance's local/config/grants-provenance.yml (who granted, when
    # — SourceRegistry::GRANTS_PROVENANCE), written only by #carry!.
    def initialize(ledger:, grants_path: nil, provenance_path: nil)
      @ledger = ledger
      @grants_path = grants_path
      @provenance_path = provenance_path
    end

    # Has this source's grant already been acknowledged? Config file first
    # (the P70 truth), then the ledger (pre-P70 fallback; guards on the
    # table's existence so a pre-P42 ledger reads as un-acknowledged).
    def acknowledged?(slug)
      return true if config_grants.any? { |g| g["source"] == slug }
      return false unless @ledger.respond_to?(:table_exists?) && @ledger.table_exists?(:grant_acknowledgments)

      @ledger[:grant_acknowledgments].where(source_slug: slug).any?
    end

    # Owner-editable file: tolerate an unquoted `at: 2026-07-23` (YAML
    # parses it as a Date, which safe_load rejects by default).
    def config_grants
      return [] unless @grants_path && File.file?(@grants_path)

      (YAML.safe_load_file(@grants_path, permitted_classes: [Date]) || {}).fetch("grants", nil) || []
    end

    # A grant-required source with no recorded acknowledgment — the condition
    # both the interactive gate and the batch skip test for.
    def blocked?(entry)
      entry.grant_required? && !acknowledged?(entry.slug)
    end

    # Record the acknowledgment durably (idempotent — a second call is a no-op,
    # so re-syncing never appends). +how+ is "typed" (interactive prompt) or
    # "flag" (scripted --grant-acknowledged). +terms+ is the grant terms shown,
    # frozen verbatim as the audit of what was agreed to.
    def record!(slug:, terms:, how:)
      return if acknowledged?(slug)

      # P70: the config file is written FIRST — the durable record; the
      # ledger row is the historical mirror.
      if @grants_path
        write_grants(config_grants + [{ "source" => slug, "how" => how,
                                        "at" => Time.now.strftime("%Y-%m-%d"), "terms" => terms }])
      end
      # The ledger mirror — skipped honestly when no ledger (or a pre-P42
      # one) is around: config is the source of truth either way.
      return unless @ledger.respond_to?(:table_exists?) && @ledger.table_exists?(:grant_acknowledgments)

      @ledger[:grant_acknowledgments].insert(
        source_slug: slug, terms: terms, how: how, created_at: Time.now
      )
    end

    # A box transfer's arrival (`reconstruct receive`): the source's grant
    # row as the sending box recorded it (+grant+: its grants.yml row, the
    # date and how kept — the agreement is the same one, carried) and, when
    # the sending box held one, its +provenance+ row, appended to the
    # instance's provenance file (the owner's other rows and comments
    # kept). Returns the slug recorded; nil (a no-op) when already recorded here.
    def carry!(slug:, grant:, provenance: nil)
      return nil if acknowledged?(slug)

      write_grants(config_grants + [grant.merge("source" => slug)])
      carry_provenance!(slug, provenance) if provenance && @provenance_path
      slug
    end

    # Does a typed answer acknowledge the grant? (case-insensitive, stripped —
    # the deliberate word, never y/n).
    def self.acknowledged_answer?(answer)
      answer.to_s.strip.casecmp?(TYPED_WORD)
    end

    # The review block the gate prints before the prompt AND embeds in every
    # refusal/skip — the terms verbatim, the criterion, and the request
    # scaffold. The provenance line (who granted, when, which channel) renders
    # ONLY on a box whose local/config/grants-provenance.yml holds it — the
    # public registry never carries it. Pure text so it is testable without
    # any IO. +entry+ carries the Grant block (grant_required guaranteed).
    def self.notice(entry)
      grant = entry.grant
      lines = ["#{entry.slug}: fetch requires a GRANT this public clone does not carry.",
               "  terms: #{grant.terms}"]
      lines << "  on this box: #{provenance_text(grant)}" if grant.provenance?
      lines << "  The right to fetch is not conveyed by a public license — you need your own grant."
      lines << "  request your own: #{grant.request_hint}"
      lines.join("\n")
    end

    # "granted by <grantor>, <date> · <thread>", rendering whichever fields
    # the instance row carries.
    def self.provenance_text(grant)
      who = ["granted by #{grant.grantor || 'the grantor'}", grant.date].compact.join(", ")
      [who, grant.thread].compact.join(" · ")
    end
    private_class_method :provenance_text

    # The one line the prompt shows to solicit the typed word.
    def self.prompt_line(entry)
      "  type `#{TYPED_WORD}` to acknowledge these terms and sync #{entry.slug} (anything else aborts):"
    end

    # The explanatory abort text for a refusal or a no-TTY environment: the full
    # notice plus the scaffold pointer — the on-ramp, never a bare wall. The
    # commands it names are the ones that WORK, in order: `sync` refuses a
    # source that is not enabled before any grant, so `enable` always comes
    # first — and for a private (blocked) source it is `enable` by slug that
    # shows the terms and asks the typed word; a public grant source is asked
    # by `sync` (test/grant_instruction_test.rb follows this text as printed).
    def self.abort_message(entry)
      "#{notice(entry)}\n  Nothing was fetched. #{next_steps(entry)}"
    end

    # The ordered working commands to review the terms and fetch.
    def self.next_steps(entry)
      slug = entry.slug
      if entry.blocked?
        "Run `nabu enable #{slug}` on a terminal to review the terms and type `#{TYPED_WORD}`, " \
          "then `nabu sync #{slug}` (or pass --grant-acknowledged to enable once you hold your own grant)."
      else
        "Run `nabu enable #{slug}` (a no-op if it is enabled already), then `nabu sync #{slug}` on a " \
          "terminal to review the terms and type `#{TYPED_WORD}` (or pass --grant-acknowledged to sync " \
          "once you hold your own grant)."
      end
    end

    # The one honest line a batch (`sync --all`, axis expansion) prints for a
    # grant-blocked source it skips — never a mid-batch prompt.
    def self.skip_line(slug)
      "skipped (grant required): #{slug} — run `nabu sync #{slug}` to review the terms"
    end

    private

    def write_grants(grants)
      FileUtils.mkdir_p(File.dirname(@grants_path))
      File.write(@grants_path,
                 "# config/grants.yml — the owner's recorded grant agreements (P70:\n" \
                 "# the source of truth; the ledger row is a historical mirror).\n" +
                 YAML.dump("grants" => grants))
    end

    def carry_provenance!(slug, row)
      held = File.file?(@provenance_path) ? File.read(@provenance_path) : ""
      rows = YAML.safe_load(held, permitted_classes: [Date]) || {}
      return if rows.is_a?(Hash) && rows.key?(slug)

      FileUtils.mkdir_p(File.dirname(@provenance_path))
      text = held.empty? || held.end_with?("\n") ? held : "#{held}\n"
      File.write(@provenance_path, text + YAML.dump(slug => row).delete_prefix("---\n"))
    end
  end
end
