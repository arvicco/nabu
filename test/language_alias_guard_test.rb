# frozen_string_literal: true

require "test_helper"
require_relative "../lib/nabu/query/language_alias_audit"

# The live guard: one registry language held under two codes the reader's
# alias table does not connect (the dan/da shape — `--lang dan` found
# nothing while the Danish text sat under da) is a FAILURE here, measured
# against the codes this box's catalog actually stores and the registry it
# actually holds (canonical/nabu-lects, with Glottolog through
# canonical/cldf-spine). A box without the catalog or the registry skips
# (a public clone, a worktree); the logic itself is pinned in
# test/query/language_alias_audit_test.rb.
#
# AWAITING lists the gaps already written up as registry code-map rows:
# each is tolerated until the row reaches canonical/nabu-lects, and the
# guard fails the moment one closes, so the list is kept exact.
class LanguageAliasGuardTest < Minitest::Test
  AWAITING = {
    # wold-swahili stores swh (Swahili, the individual language; Glottolog
    # swah1253's ISO code); the registry anchors sw and maps only the
    # macrolanguage swa.
    "swh" => "sw"
  }.freeze

  def test_every_stored_code_of_a_registry_language_is_connected
    config = Nabu::Config.load
    lects_dir = File.join(config.canonical_dir, Nabu::Lects::SLUG)
    skip "no catalog on this box (public clone or worktree)" unless File.file?(config.catalog_path)
    audit = Nabu::Query::LanguageAliasAudit.load(lects_dir: lects_dir,
                                                 spine_dir: File.join(config.canonical_dir, Nabu::CldfSpine::SLUG))
    skip "the lect registry is not synced (canonical/nabu-lects)" if audit.nil?

    catalog = Nabu::Store.connect(config.catalog_path, readonly: true)
    findings = audit.findings(Nabu::Query::LanguageAliasAudit.stored_codes(catalog))
    open_gaps = findings.reject { |finding| AWAITING[finding.code] == finding.anchor }
    assert_empty open_gaps.map(&:to_s),
                 "a registry language is stored under a code the alias table does not connect — " \
                 "add the code-map row to nabu-lects (a registry pull request), or list it in AWAITING"
    closed = AWAITING.keys - findings.map(&:code)
    assert_empty closed, "these awaited rows reached the registry — drop them from AWAITING"
  ensure
    catalog&.disconnect
  end
end
