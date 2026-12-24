# frozen_string_literal: true

require "nabu/ops/run_approvals"

# Seeds the run-request gateway (Nabu::Ops::RunApprovals) for the suite:
# a request filed with every required field, then — where a test needs a
# card a run may begin under — answered yes by the owner at a terminal.
module RunRequestSeed
  module_function

  # The required fields a request carries, each overridable.
  def fields(**overrides)
    { what: "Load the test source.", follows: "nothing", why_asked: "priced over the line",
      changes: { "documents" => 10 }, estimate_seconds: 1800.0, basis: "ledger: the test's own figures",
      limit_seconds: 7200.0, limit_reason: "three times the estimate" }.merge(overrides)
  end

  # An asked card of +kind+ and +scope+ with the hours limit +hours+ and
  # the other meters of +limits+ (a RunApprovals::Limits).
  def ask!(gateway, kind:, scope:, hours: 2, limits: nil, **overrides)
    card, = gateway.request!(kind: kind, scope: scope, limits: limits,
                             **fields(limit_seconds: hours * 3600.0, **overrides))
    card
  end

  # An answered card (the owner's yes at a terminal); returns its name.
  def answered!(gateway, kind:, scope:, hours: 2, limits: nil, words: nil, **overrides)
    card = ask!(gateway, kind: kind, scope: scope, hours: hours, limits: limits, **overrides)
    gateway.answer_yes!(card.name, started_by: "owner", terminal: true, words: words).name
  end
end
