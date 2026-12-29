# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "digest"

# The P18-7 mechanical invariants: each one forced red (the motivating silent
# state, seeded on fixture dbs) then green (the healthy shape produces NO
# finding — zero-signal silence). LocalCheckTest covers the fold into `nabu
# health`'s report; this exercises the checks themselves.
class InvariantsTest < Minitest::Test
  include StoreTestDB

  def setup
    @ledger = ledger_test_db
    @db = store_test_db
    @now = Time.utc(2026, 7, 14)
  end

  # -- last-run honesty ------------------------------------------------------

  def test_failed_last_run_is_loud_with_the_error_detail
    source = seed_source("coptic-scriptorium")
    seed_run(source, status: "succeeded", finished_at: @now - 86_400)
    seed_run(source, status: "failed", notes: "SQLite3::BusyException: database is locked", finished_at: @now)

    finding = find(:failed_run, entry("coptic-scriptorium"))
    assert_predicate finding, :loud?
    assert_match(/FAILED/, finding.message)
    assert_match(/BusyException/, finding.message)
    assert_match(/re-run/, finding.message)
  end

  def test_a_source_whose_latest_run_succeeded_has_no_failed_run_finding
    source = seed_source("ok")
    seed_run(source, status: "failed", finished_at: @now - 86_400)
    seed_run(source, status: "succeeded", finished_at: @now)
    seed_docs(source, 2)

    assert_nil find(:failed_run, entry("ok"))
  end

  # The Coptic case: the failed sync left 152 partial docs that nobody saw.
  # Provenance rows written during the failed run name it a PARTIAL LOAD.
  def test_failed_run_with_rows_written_during_it_is_a_partial_load
    source = seed_source("coptic-scriptorium")
    seed_run(source, status: "failed", started_at: @now - 60, finished_at: @now)
    doc = seed_docs(source, 1).first
    @db[:provenance].insert(document_id: doc[:id], event: "loaded", at: @now - 30)

    finding = find(:partial_load, entry("coptic-scriptorium"))
    assert_predicate finding, :loud?
    assert_match(/partial load: 1 catalog row/, finding.message)
  end

  def test_failed_run_that_wrote_nothing_is_not_a_partial_load
    source = seed_source("clean-fail")
    doc = seed_docs(source, 1).first
    @db[:provenance].insert(document_id: doc[:id], event: "loaded", at: @now - 3_600) # BEFORE the failed run
    seed_run(source, status: "failed", started_at: @now - 60, finished_at: @now)

    assert_nil find(:partial_load, entry("clean-fail"))
  end

  # -- synced-vs-populated (P23-3a refinement of enabled-vs-populated) --------

  # The half-loaded-catalog signature: the ledger says a run succeeded, the
  # (fresh) catalog holds nothing for the source.
  def test_source_with_ok_latest_run_and_zero_rows_is_loud
    source = seed_source("hollow")
    seed_run(source, status: "succeeded")

    finding = find(:synced_unpopulated, entry("hollow"))
    assert_predicate finding, :loud?
    assert_match(/zero documents/, finding.message)
  end

  # The liv case (2026-07-14): a DISABLED source synced anyway to zero rows —
  # succeeded run, empty shelf, silent because the old invariant watched
  # `enabled` sources only. Enablement is irrelevant: a succeeded run PROMISES
  # rows, whatever the flag says.
  def test_disabled_source_with_ok_latest_run_and_zero_rows_is_loud_too
    source = seed_source("liv")
    seed_run(source, status: "succeeded")

    finding = find(:synced_unpopulated, entry("liv", wired: false))
    assert_predicate finding, :loud?
  end

  def test_populated_or_never_run_sources_are_silent
    populated = seed_source("populated")
    seed_run(populated, status: "succeeded")
    seed_docs(populated, 1)
    assert_nil find(:synced_unpopulated, entry("populated"))

    seed_source("never-run")
    assert_nil find(:synced_unpopulated, entry("never-run"))
  end

  # A FAILED latest run is last_run_honesty's story (one loud finding, not
  # two): the zero-rows check gates on the LATEST run having succeeded, so an
  # older ok run behind a fresh failure stays out of this finding.
  def test_failed_latest_run_is_not_a_synced_unpopulated_finding
    source = seed_source("fail-after-ok")
    seed_run(source, status: "succeeded", finished_at: @now - 86_400)
    seed_run(source, status: "failed", finished_at: @now)

    assert_nil find(:synced_unpopulated, entry("fail-after-ok"))
    refute_nil find(:failed_run, entry("fail-after-ok"))
  end

  def test_dictionary_entries_count_as_populated
    source = seed_source("lexica")
    seed_run(source, status: "succeeded")
    seed_dictionary(source, entries: 3)

    assert_nil find(:synced_unpopulated, entry("lexica"))
  end

  # P42-8: a kind: module row FETCHES reference data but mints NO catalog rows
  # by design (bridging, kr-gaiji on the live box). A succeeded run + zero rows
  # is EXPECTED for it, not the half-loaded signature — so it never raises the
  # loud zero-rows anomaly; it downgrades to an :info line (never affects exit).
  def test_feature_module_with_ok_run_and_zero_rows_is_info_not_anomaly
    source = seed_source("bridging")
    seed_run(source, status: "succeeded")

    assert_nil find(:synced_unpopulated, module_entry("bridging")),
               "a succeeded, zero-rows module must not raise the loud zero-rows anomaly"
    info = find(:module_no_rows, module_entry("bridging"))
    refute_nil info, "a succeeded, zero-rows module gets an informational note"
    assert_equal :info, info.severity
    refute_predicate info, :loud?
  end

  # The exemption is the zero-rows-after-SUCCESS rule alone: a module whose
  # LATEST run FAILED still alarms normally (last_run_honesty), and never
  # gets the by-design info note (which gates on a succeeded run).
  def test_feature_module_with_failed_run_still_alarms
    source = seed_source("kr-gaiji")
    seed_run(source, status: "failed")

    refute_nil find(:failed_run, module_entry("kr-gaiji")),
               "a failed module run is still loud"
    assert_nil find(:module_no_rows, module_entry("kr-gaiji"))
    assert_nil find(:synced_unpopulated, module_entry("kr-gaiji"))
  end

  # P24-1: the owner-notes shelf is populated by urn_notes rows — its own
  # grain, never the documents/entries test (which would read forever-empty).
  class NotesKindAdapter < Nabu::Adapter
    def self.content_kind = :notes
  end

  # P24-1 grain + the P98-1 shelf stance (owner-directed): an
  # owner shelf may be legitimately empty — zero rows after a succeeded
  # local fetch is a state, not the half-loaded signature. It downgrades to
  # an :info note (kind-gated on shelf?, so a plain source's hollow
  # signature stays loud); rows arriving retire the note through the
  # populated? test at the shelf's own grain (urn_notes here).
  def test_empty_owner_shelf_is_a_note_never_the_hollow_anomaly
    source = seed_source("local-notes")
    seed_run(source, status: "succeeded")
    shelf = entry("local-notes", adapter: "InvariantsTest::NotesKindAdapter").with(kind: "shelf")

    assert_nil find(:synced_unpopulated, shelf),
               "an empty shelf must not raise the loud zero-rows anomaly"
    note = find(:shelf_empty, shelf)
    refute_nil note, "the by-design empty-shelf note replaces the anomaly"
    assert_equal :info, note.severity

    @db[:urn_notes].insert(urn: "urn:t:1", note: "n", topic: "notes",
                           added: "2026-07-16", provenance: "local-notes/notes.yml")
    assert_nil find(:shelf_empty, shelf.with(kind: "shelf")),
               "urn_notes rows count as populated and retire the note"
  end

  # -- flag-vs-artifact: fuzzy_index vs trigram ------------------------------

  # The real day-long state: fuzzy_index flipped ON, no trigram table built.
  def test_fuzzy_flag_without_trigram_table_is_loud
    seed_indexed_source("papyri-ddbdp")
    @fulltext.drop_table(Nabu::Store::Indexer::TRIGRAM_TABLE)

    finding = find(:fuzzy_unindexed, entry("papyri-ddbdp", fuzzy: true))
    assert_predicate finding, :loud?
    assert_match(/trigram index is absent/, finding.message)
  end

  # Flag flipped after the last reindex: the scope table proves the miss.
  def test_fuzzy_flag_outside_the_built_scope_is_loud
    seed_indexed_source("papyri-ddbdp", fuzzy_slugs: []) # indexed WITHOUT the source
    finding = find(:fuzzy_unindexed, entry("papyri-ddbdp", fuzzy: true))
    assert_predicate finding, :loud?
    assert_match(/not in the trigram scope/, finding.message)
  end

  def test_fuzzy_flag_with_a_built_trigram_index_is_silent
    seed_indexed_source("papyri-ddbdp", fuzzy_slugs: ["papyri-ddbdp"])
    assert_nil find(:fuzzy_unindexed, entry("papyri-ddbdp", fuzzy: true))
  end

  def test_unflagged_source_never_checks_the_trigram_index
    seed_indexed_source("perseus-greek")
    @fulltext.drop_table(Nabu::Store::Indexer::TRIGRAM_TABLE)
    assert_nil find(:fuzzy_unindexed, entry("perseus-greek"))
  end

  # -- index freshness + segment pressure (P112-3) ---------------------

  def refresh_slice(slug)
    Nabu::Store::Indexer.refresh_source!(catalog: @db, fulltext: @fulltext, slug: slug)
  end

  def test_fresh_slice_stamp_is_silent
    seed_indexed_source("perseus-greek")
    refresh_slice("perseus-greek")

    assert_nil find(:index_slice_stale, entry("perseus-greek"))
    assert_nil find(:index_slice_pending, entry("perseus-greek"))
  end

  def test_pending_slice_is_loud
    seed_indexed_source("perseus-greek")
    refresh_slice("perseus-greek")
    @fulltext[Nabu::Store::Indexer::SLICE_REFRESHES_TABLE]
      .where(slug: "perseus-greek").update(finished_at: nil)

    finding = find(:index_slice_pending, entry("perseus-greek"))

    assert_predicate finding, :loud?
    assert_match(/never finished/, finding.message)
  end

  def test_stale_slice_stamp_is_loud
    source = seed_indexed_source("perseus-greek")
    refresh_slice("perseus-greek")
    # The catalog moves on while the index does not (a skip-gate hole's
    # signature): a new live passage lands with no refresh.
    doc = seed_docs(source, 1).first
    @db[:passages].insert(document_id: doc[:id], urn: "urn:t:perseus-greek:p2", sequence: 0,
                          language: "grc", text: "ἄνδρα μοι", text_normalized: "ανδρα μοι",
                          content_sha_raw: "x", withdrawn: false)

    finding = find(:index_slice_stale, entry("perseus-greek"))

    assert_predicate finding, :loud?
    assert_match(/catalog holds 2/, finding.message)
  end

  def test_no_stamp_row_is_fresh_by_construction
    seed_indexed_source("perseus-greek") # rebuilt, slice_refreshes absent
    assert_nil find(:index_slice_stale, entry("perseus-greek"))
  end

  def test_p111_era_stamp_without_columns_makes_no_claim
    seed_indexed_source("perseus-greek")
    refresh_slice("perseus-greek")
    @fulltext[Nabu::Store::Indexer::SLICE_REFRESHES_TABLE]
      .where(slug: "perseus-greek").update(live_rows: nil, max_passage_id: nil)

    assert_nil find(:index_slice_stale, entry("perseus-greek"))
  end

  def test_segment_pressure_warns_then_anomalies
    seed_indexed_source("perseus-greek")
    gauges = { segments: Nabu::Store::FtsStructure::SEGMENT_WARN, pages: 10,
               tombstone_pages: 0, tombstone_share: 0.0, levels: 1 }
    checker = invariants
    stub_gauges(gauges) do
      finding = checker.global.find { |f| f.kind == :index_segment_pressure }

      refute_nil finding
      assert_equal :soft, finding.severity
    end
    stub_gauges(gauges.merge(segments: Nabu::Store::FtsStructure::SEGMENT_ANOMALY)) do
      finding = checker.global.find { |f| f.kind == :index_segment_pressure }

      assert_predicate finding, :loud?
      assert_match(/hard cap 2000/, finding.message)
    end
  end

  def test_quiet_segment_count_reports_nothing
    seed_indexed_source("perseus-greek")
    findings = invariants.global.select { |f| f.kind == :index_segment_pressure }

    assert_empty findings, "a freshly built index sits far from the cap"
  end

  # The forbidding_index_work pattern: swap the module function, restore.
  def stub_gauges(gauges)
    mod = Nabu::Store::FtsStructure
    original = mod.method(:gauges)
    mod.define_singleton_method(:gauges) do |_fulltext, table|
      table == Nabu::Store::Indexer::TABLE ? gauges : nil
    end
    yield
  ensure
    mod.define_singleton_method(:gauges, original)
  end

  # -- flag-vs-artifact: timeline extractor families vs document_axes -------------

  def test_timeline_family_with_zero_rows_is_loud
    source = seed_source("edh")
    seed_docs(source, 2)

    finding = find(:timeline_missing, entry("edh"))
    assert_predicate finding, :loud?
    assert_match(/timeline extractor \(edh\)/, finding.message)
    assert_match(/nabu rebuild/, finding.message)
  end

  def test_timeline_family_with_rows_is_silent_and_non_family_sources_never_check
    source = seed_source("edh")
    doc = seed_docs(source, 1).first
    @db[:document_axes].insert(document_id: doc[:id], not_before: 100, not_after: 200,
                               axis_source: "edh")
    assert_nil find(:timeline_missing, entry("edh"))

    plain = seed_source("perseus-greek")
    seed_docs(plain, 1)
    assert_nil find(:timeline_missing, entry("perseus-greek"))
  end

  # -- flag-vs-artifact: reflex-bearing adapters vs dictionary_reflexes -------

  # The cu case: reflex extraction shipped, 0 rows pending resync.
  def test_reflex_bearing_adapter_with_zero_reflex_rows_is_loud
    source = seed_source("wiktionary-cu")
    seed_dictionary(source, entries: 2)

    finding = find(:reflexes_missing, entry("wiktionary-cu", adapter: "Nabu::Adapters::WiktionaryCu"))
    assert_predicate finding, :loud?
    assert_match(/dictionary_reflexes has 0 rows/, finding.message)
    assert_match(/--parse-only/, finding.message)
  end

  def test_reflex_rows_present_is_silent_and_non_reflex_adapters_never_check
    source = seed_source("wiktionary-cu")
    entry_id = seed_dictionary(source, entries: 1).first
    @db[:dictionary_reflexes].insert(dictionary_entry_id: entry_id, seq: 0,
                                     lang_code: "ru", word: "бог")
    assert_nil find(:reflexes_missing, entry("wiktionary-cu", adapter: "Nabu::Adapters::WiktionaryCu"))

    lexica = seed_source("lexica")
    seed_dictionary(lexica, entries: 1)
    assert_nil find(:reflexes_missing, entry("lexica", adapter: "Nabu::Adapters::Lexica"))
  end

  # -- flag-vs-artifact: language_names census vs loaded reflexes -------------

  def test_reflexes_without_the_language_census_is_loud
    source = seed_source("wiktionary-cu")
    entry_id = seed_dictionary(source, entries: 1).first
    @db[:dictionary_reflexes].insert(dictionary_entry_id: entry_id, seq: 0,
                                     lang_code: "ru", word: "бог")

    finding = find(:language_census_missing, entry("wiktionary-cu", adapter: "Nabu::Adapters::WiktionaryCu"))
    assert_predicate finding, :loud?
    assert_match(/language_names census is empty/, finding.message)
  end

  # An etymon-only shelf (Ket, the Saami and Mordvin splits): its reflex rows
  # are the entry's own etymology templates, which name no language — the
  # parser leaves lang_name nil by design, so no load can fill the census and
  # an empty one is the right state, never a resync remedy.
  def test_etymon_only_reflexes_need_no_language_census
    source = seed_source("wiktionary-ket")
    entry_id = seed_dictionary(source, entries: 1).first
    @db[:dictionary_reflexes].insert(dictionary_entry_id: entry_id, seq: 0, lang_code: "yeu-pro",
                                     word: "*ʔes", relation: "inherited")

    assert_nil find(:language_census_missing, entry("wiktionary-ket", adapter: "Nabu::Adapters::WiktionaryKet"))
  end

  def test_census_present_is_silent
    source = seed_source("wiktionary-cu")
    entry_id = seed_dictionary(source, entries: 1).first
    @db[:dictionary_reflexes].insert(dictionary_entry_id: entry_id, seq: 0,
                                     lang_code: "ru", word: "бог")
    dictionary_id = @db[:dictionaries].where(source_id: source[:id]).get(:id)
    @db[:language_names].insert(dictionary_id: dictionary_id, lang_code: "ru",
                                name: "Russian", occurrences: 1)

    assert_nil find(:language_census_missing, entry("wiktionary-cu", adapter: "Nabu::Adapters::WiktionaryCu"))
  end

  # -- quarantine creep joins the per-source findings --------------------------

  def test_quarantine_creep_surfaces_per_source
    seed_source("creeper")
    @ledger[:quarantine_baselines].insert(source_slug: "creeper", baseline: 1_200,
                                          anchor: 1_000, recorded_at: @now)
    finding = find(:quarantine_creep, entry("creeper"))
    assert_predicate finding, :loud?
  end

  # -- pending migrations (global) ---------------------------------------------

  def test_fully_migrated_dbs_produce_no_global_findings
    assert_empty invariants.global
  end

  def test_catalog_behind_the_migration_dir_is_a_soft_finding
    stale = Nabu::Store.connect("sqlite::memory:")
    require "sequel/extensions/migration"
    Sequel::Migrator.run(stale, Nabu::Store::MIGRATIONS_DIR, target: 10, allow_missing_migration_files: true)

    findings = invariants(catalog: stale).global
    finding = findings.find { |f| f.kind == :pending_migrations }
    assert finding, "expected a pending-migrations finding"
    assert_predicate finding, :soft?
    assert_match(/catalog migrations pending: schema at 10/, finding.message)
  ensure
    stale&.disconnect
  end

  def test_ledger_behind_the_migration_dir_is_a_soft_finding
    stale = Nabu::Store::Ledger.connect("sqlite::memory:")
    require "sequel/extensions/migration"
    Sequel::Migrator.run(stale, Nabu::Store::Ledger::MIGRATIONS_DIR, target: 4)

    finding = invariants(ledger: stale).global.find { |f| f.kind == :pending_migrations }
    assert finding
    assert_match(/ledger migrations pending: schema at 4/, finding.message)
  ensure
    stale&.disconnect
  end

  def test_absent_dbs_produce_no_global_findings
    checker = Nabu::Health::Invariants.new(registry: nil, catalog: nil, fulltext: nil, ledger: nil)
    assert_empty checker.global
  end

  # -- stale open run rows (global) ---------------------------------------------

  # The run-row lifecycle (ledger migration 011) closes a row only at
  # OPERATION end, so a row still "running" long past any plausible
  # operation is a killed run nobody noticed. Old open rows surface; a
  # recent open row (a live operation) and closed rows never do.
  def test_open_run_rows_past_the_threshold_are_a_soft_finding
    stale_at = @now - Nabu::Health::Invariants::STALE_OPEN_RUN_SECONDS - 60
    open_run("glaux", started_at: stale_at)
    open_run("dta", kind: "rebuild", started_at: stale_at - 86_400, loaded_at: stale_at)
    open_run("live-now", started_at: @now - 3_600) # an operation in flight
    @ledger[:runs].insert(source_slug: "closed", kind: "sync", started_at: stale_at - 86_400,
                          finished_at: stale_at, status: "failed")

    finding = global_finding(:stale_open_runs)
    refute_nil finding
    assert_predicate finding, :soft?
    assert_match(/2 run rows still "running"/, finding.message)
    assert_match(/dta \(rebuild/, finding.message, "the oldest row leads the examples")
    assert_match(/glaux \(sync/, finding.message)
    refute_match(/live-now/, finding.message)
    assert_match(/1 died after its load/, finding.message)
    assert_match(%r{bin/nabu runs close-stale}, finding.message, "the finding names its remedy")
  end

  def test_a_single_stale_open_row_reads_in_the_singular
    open_run("kanripo", started_at: @now - Nabu::Health::Invariants::STALE_OPEN_RUN_SECONDS - 1)

    assert_match(/1 run row still "running"/, global_finding(:stale_open_runs).message)
  end

  def test_open_rows_inside_the_threshold_are_silent
    open_run("rebuilding", kind: "rebuild",
                           started_at: @now - Nabu::Health::Invariants::STALE_OPEN_RUN_SECONDS + 60)

    assert_nil global_finding(:stale_open_runs)
  end

  # `nabu runs close-stale` settles killed rows "abandoned" — closed
  # history, so the finding stops counting them.
  def test_abandoned_rows_are_not_stale_open_runs
    stale_at = @now - Nabu::Health::Invariants::STALE_OPEN_RUN_SECONDS - 60
    @ledger[:runs].insert(source_slug: "glaux", kind: "sync", started_at: stale_at,
                          finished_at: @now, status: "abandoned")

    assert_nil global_finding(:stale_open_runs)
  end

  def test_the_threshold_clears_the_longest_legitimate_open_row
    # The longest a healthy row stays open: a rebuild's first replayed
    # source, open until the whole replay + corpus stages finish.
    assert_operator Nabu::Health::Invariants::STALE_OPEN_RUN_SECONDS, :>=, 24 * 3_600
  end

  # -- source_stats drift (D42-a, global) -------------------------------------

  # The contract: source_stats is DERIVED and the loader is its only writer.
  # `nabu health` holds the table against one rotating source's true counts
  # per run (O(one source), never the corpus) — a bypassing write path is a
  # bug this probe catches loudly.

  def test_matching_source_stats_produce_no_drift_finding
    source = seed_source("texts")
    seed_docs(source, 2)
    Nabu::Store::SourceStats.derive!(@db, note: "test")

    assert_nil global_finding(:stats_drift)
  end

  def test_tampered_source_stats_row_is_loud_drift_naming_the_numbers
    source = seed_source("texts")
    seed_docs(source, 2)
    Nabu::Store::SourceStats.derive!(@db, note: "test")
    @db[:source_stats].update(live_documents: 7)

    finding = global_finding(:stats_drift)
    assert_predicate finding, :loud?
    assert_match(/texts/, finding.message)
    assert_match(/live_documents stats=7 actual=2/, finding.message)
    assert_match(/rebuild/, finding.message, "the remedy is named")
  end

  def test_documents_written_past_the_loader_read_as_drift_too
    source = seed_source("texts")
    Nabu::Store::SourceStats.derive!(@db, note: "test")
    seed_docs(source, 2) # a direct write the loader never saw -> no stats row

    finding = global_finding(:stats_drift)
    assert_predicate finding, :loud?
    assert_match(/live_documents stats=0 actual=2/, finding.message)
  end

  def test_tampered_passage_count_is_caught_under_the_probe_cap
    source = seed_source("texts")
    doc = seed_docs(source, 1).first
    @db[:passages].insert(document_id: doc[:id], urn: "urn:t:texts:p1", sequence: 0,
                          language: "grc", text: "t", text_normalized: "t",
                          content_sha_raw: "x", withdrawn: false)
    Nabu::Store::SourceStats.derive!(@db, note: "test")
    @db[:source_stats].update(live_passages: 99)

    finding = global_finding(:stats_drift)
    assert_predicate finding, :loud?
    assert_match(/live_passages stats=99 actual=1/, finding.message)
  end

  def test_probe_rotates_across_sources_by_day
    first = seed_source("alpha")
    second = seed_source("beta")
    seed_docs(first, 1)
    seed_docs(second, 1)
    Nabu::Store::SourceStats.derive!(@db, note: "test")
    @db[:source_stats].update(live_documents: 9) # both rows tampered

    named = [Time.utc(2026, 7, 14), Time.utc(2026, 7, 15)].map do |now|
      checker = Nabu::Health::Invariants.new(registry: nil, catalog: @db, fulltext: @fulltext,
                                             ledger: @ledger, now: now)
      checker.global.find { |f| f.kind == :stats_drift }.message[/on (\w+):/, 1]
    end
    assert_equal %w[alpha beta], named.sort, "consecutive days probe different sources"
  end

  def test_pre019_catalog_produces_no_drift_finding
    seed_docs(seed_source("texts"), 2)
    @db.drop_table(:source_stats_languages)
    @db.drop_table(:source_stats)

    assert_nil global_finding(:stats_drift), "pending_migrations covers the missing table"
  end

  # -- lane drift (P47-r3: the generalized EDR/Elephantine audit) ------------

  def seed_lane_doc(slug, urn, metadata_json)
    source_id = @db[:sources].where(slug: slug).get(:id) || seed_source(slug)[:id]
    @db[:documents].insert(
      source_id: source_id, urn: urn, title: urn, language: "grc",
      content_sha256: urn, revision: 1, withdrawn: false, metadata_json: metadata_json
    )
  end

  def test_facet_lane_drift_fires_for_a_dark_source_and_clears_with_rows
    doc_id = seed_lane_doc("edr", "urn:nabu:edr:x1", '{"facets":{"genre":{"value":"epitaph"}}}')
    finding = global_finding(:facet_lane_drift)
    refute_nil finding, "facet metadata with zero rows is a dark lane"
    assert_match(/edr/, finding.message)

    @db[:document_facets].insert(document_id: doc_id, facet: "genre", value: "epitaph")
    assert_nil global_finding(:facet_lane_drift), "one projected row clears the source"
  end

  def test_timeline_lane_drift_fires_for_a_dark_source_and_clears_with_rows
    doc_id = seed_lane_doc("newsource", "urn:nabu:newsource:x1",
                           '{"date":{"not_before":-450}}')
    finding = global_finding(:timeline_lane_drift)
    refute_nil finding, "date bounds with zero axis rows is a dark lane"
    assert_match(/newsource/, finding.message)
    assert_match(/MetadataDates::SHAPES/, finding.message, "the remedy names the roster")

    @db[:document_axes].insert(document_id: doc_id, not_before: -450, axis_source: "newsource")
    assert_nil global_finding(:timeline_lane_drift)
  end

  # P59-0: the standing reversed-bounds report. The 82-row extractor defect
  # cluster satisfied lect date-band containment vacuously (the P58
  # check-dates incident); after the per-extractor repairs, any reversed
  # interval reaching document_axes is a NEW defect and must be loud.
  def test_reversed_axis_bounds_fire_per_extractor_and_clear_when_repaired
    doc_id = seed_lane_doc("newsource", "urn:nabu:newsource:x2",
                           '{"date":{"not_before":27}}')
    @db[:document_axes].insert(document_id: doc_id, not_before: 27, not_after: 26,
                               date_raw: "27-26 BCE", axis_source: "newsource")
    finding = global_finding(:reversed_axis_bounds)
    refute_nil finding, "not_before > not_after is always a defect — no interval runs backwards"
    assert_equal :loud, finding.severity
    assert_match(/newsource: 1/, finding.message, "the report names the extractor and its row count")

    @db[:document_axes].where(document_id: doc_id).update(not_before: -27, not_after: -26)
    assert_nil global_finding(:reversed_axis_bounds), "a repaired lane clears the finding"
  end

  # P107 (the aggressive-mining law, 2026-09-26, made self-enforcing): a source
  # whose document metadata carries axis-SHAPED top-level keys — raw
  # ore, not the structured shapes the drift twins watch — while its
  # axes/facet lane holds zero rows is exactly "fetches axis-shaped
  # fields and drops them", the declared defect. Declared coarseness
  # exempts via MINING_EXEMPT, key by key, each with its reason.
  def test_unmined_axis_metadata_fires_per_dark_lane_and_clears_with_rows
    doc_id = seed_lane_doc("rawore", "urn:nabu:rawore:x1",
                           '{"dating":"reign of Assurbanipal","findspot":"Nineveh"}')
    finding = global_finding(:unmined_axis_metadata)
    refute_nil finding, "raw date- and place-shaped keys with zero rows are unmined ore"
    assert_match(/rawore/, finding.message)
    assert_match(/dating/, finding.message)
    assert_match(/findspot/, finding.message)
    assert_match(/MINING_EXEMPT/, finding.message, "the remedy names the declared-coarseness ledger")

    # P118-R4 S4: per-KEY — the row must carry the key's own value (here
    # date_raw), not merely exist in the lane.
    @db[:document_axes].insert(document_id: doc_id, not_before: -650, axis_source: "rawore",
                               date_raw: "reign of Assurbanipal")
    dates_cleared = global_finding(:unmined_axis_metadata)
    refute_match(/dating/, dates_cleared.message, "a mined key clears")
    assert_match(/findspot/, dates_cleared.message, "the places lane stays dark")

    @db[:document_axes].where(document_id: doc_id).update(place_name: "Nineveh")
    assert_nil global_finding(:unmined_axis_metadata)
  end

  # P118-R4 S4 (the held-but-dark audit's tripwire blind spots): the
  # census was lane-grained (one row anywhere in the lane cleared every
  # key) and whole-token (iedc "toponyms" missed "toponym").
  def test_unmined_axis_metadata_is_per_key_inside_a_dated_source
    doc_id = seed_lane_doc("rawore4", "urn:nabu:rawore4:x1",
                           '{"date":"1450","dynasty":"Joseon"}')
    @db[:document_axes].insert(document_id: doc_id, not_before: 1450, not_after: 1450,
                               date_raw: "1450", axis_source: "rawore4")
    finding = global_finding(:unmined_axis_metadata)
    refute_nil finding, "a dated source still carrying an unprojected dynasty key is ore"
    assert_match(/rawore4 \(dates: dynasty\)/, finding.message, "only the dark key is named")

    @db[:document_facets].insert(document_id: doc_id, facet: "dynasty", value: "Joseon")
    assert_nil global_finding(:unmined_axis_metadata), "a key traced into ANY lane is mined"
  end

  def test_unmined_axis_metadata_matches_plurals_compounds_and_the_wider_vocabulary
    seed_lane_doc("rawore5", "urn:nabu:rawore5:x1",
                  '{"toponyms":[{"name":"Saint-Denis","lat":48.9}],"dcs_time_slot":"epic",' \
                  '"ndc":"913","topic":"Recht","material":"stone","settlement":"Bergen",' \
                  '"datefrom":"12800101"}')
    message = global_finding(:unmined_axis_metadata).message
    %w[toponyms dcs_time_slot ndc topic material settlement datefrom].each do |key|
      assert_match(/rawore5 \(.*\b#{key}\b/, message, "#{key} is axis ore")
    end
  end

  def test_unmined_axis_metadata_skips_false_friend_compounds
    seed_lane_doc("rawore6", "urn:nabu:rawore6:x1",
                  '{"website":"https://x","timestamp":"2026","original_title":"T",' \
                  '"placeholder_transcriptions":1}')
    assert_nil global_finding(:unmined_axis_metadata),
               "website/timestamp/original_*/placeholder_* are machinery, titles and counts, not axis ore"
  end

  def test_unmined_axis_metadata_traces_transformed_values
    doc_id = seed_lane_doc("rawore7", "urn:nabu:rawore7:x1",
                           '{"datefrom":"12800101","year_to":1290,' \
                           '"origplace":"[Imprynted at London :"}')
    @db[:document_axes].insert(document_id: doc_id, not_before: 1280, not_after: 1290,
                               place_name: "Imprynted at London", axis_source: "rawore7")
    bce_id = seed_lane_doc("rawore7", "urn:nabu:rawore7:x2", '{"year_from":650.0}')
    @db[:document_axes].insert(document_id: bce_id, not_before: -650, axis_source: "rawore7")
    assert_nil global_finding(:unmined_axis_metadata),
               "compact dates, integer and float-typed BCE years and cleaned imprint places " \
               "all trace to their rows"
  end

  def test_unmined_axis_metadata_genre_lane_watches_document_facets
    doc_id = seed_lane_doc("rawore2", "urn:nabu:rawore2:x1", '{"doctype":"letter"}')
    finding = global_finding(:unmined_axis_metadata)
    refute_nil finding
    assert_match(/rawore2.*doctype/, finding.message)

    @db[:document_facets].insert(document_id: doc_id, facet: "genre", value: "letter")
    assert_nil global_finding(:unmined_axis_metadata), "one facet row clears the genre lane"
  end

  def test_unmined_axis_metadata_ignores_fetch_bookkeeping_keys
    seed_lane_doc("rawore3", "urn:nabu:rawore3:x1",
                  '{"file":"a.xml","fetched_at":"2026-09-28","url":"https://x","period_style":"x"}')
    finding = global_finding(:unmined_axis_metadata)
    return unless finding

    refute_match(/rawore3.*(file|fetched_at|url)/, finding.message,
                 "fetch bookkeeping is not axis ore")
  end

  # The census's passage blind spot: axis ore can ride passage
  # ANNOTATIONS (per-charter dating lines, per-entry places), which the
  # document-metadata sample never sees. Passage keys are sampled across
  # the source's documents and must trace into that document's axis rows
  # (passage grain included) or the source's passage facet values.
  def seed_lane_passage(doc_id, sequence, annotations)
    @db[:passages].insert(
      document_id: doc_id, urn: "#{doc_id}:#{sequence}", sequence: sequence, text: "t",
      text_normalized: "t", annotations_json: JSON.generate(annotations), content_sha_raw: "x#{sequence}"
    )
  end

  def test_unmined_axis_metadata_watches_passage_annotations
    doc_id = seed_lane_doc("rawore8", "urn:nabu:rawore8:c1", "{}")
    passage = seed_lane_passage(doc_id, 0, { "unit" => "tenor", "date" => "(498) Dezember 29, Reims",
                                             "place" => "Reims", "work" => "Greg. Tur. hist." })
    finding = global_finding(:unmined_axis_metadata)
    refute_nil finding, "date- and place-shaped passage annotations with no rows are unmined ore"
    assert_match(/rawore8 \(passage dates: date; passage places: place\)/, finding.message,
                 "passage keys are named as passage-grain, never confused with document metadata")

    @db[:document_axes].insert(document_id: doc_id, not_before: 498, not_after: 498,
                               date_raw: "(498) Dezember 29, Reims", place_name: "Reims",
                               passage_seq_from: 0, passage_seq_to: 0, axis_source: "rawore8-charters")
    assert_nil global_finding(:unmined_axis_metadata), "a passage-grain axis row mines both keys"
    refute_nil passage
  end

  def test_passage_facet_values_mine_passage_annotation_keys
    doc_id = seed_lane_doc("rawore9", "urn:nabu:rawore9:e1", "{}")
    passage = seed_lane_passage(doc_id, 0, { "places" => [{ "value" => "漢城", "ref" => nil }] })
    refute_nil global_finding(:unmined_axis_metadata)

    source_id = @db[:sources].where(slug: "rawore9").get(:id)
    value_id = @db[:passage_facet_values].insert(source_id: source_id, facet: "place", value: "漢城")
    @db[:passage_facets].insert(value_id: value_id, passage_id: passage)
    assert_nil global_finding(:unmined_axis_metadata), "the passage facet lane mines the key"
  end

  def test_passage_mining_exempt_declares_passage_keys_with_reasons
    exempt = Nabu::Health::Invariants::PASSAGE_MINING_EXEMPT
    exempt.each do |slug, keys|
      keys.each { |key, reason| refute_empty reason.to_s.strip, "#{slug}/#{key} (passage) needs its reason" }
    end
    slug, keys = exempt.first
    doc_id = seed_lane_doc(slug, "urn:nabu:#{slug}:exempt1", "{}")
    seed_lane_passage(doc_id, 0, { keys.keys.first => "an undeclared-looking value" })
    finding = global_finding(:unmined_axis_metadata)
    assert(finding.nil? || !finding.message.include?(slug), "a declared passage key is exempt")
  end

  # manroto's record dates project at passage grain (the PassageDates
  # lane), so entry_date needs no exemption: the record's clause traces
  # into its row. The live annotation shape (taizu.01, record 3).
  def test_manroto_entry_date_is_mined_by_the_passage_date_lane
    refute Nabu::Health::Invariants::PASSAGE_MINING_EXEMPT.key?("manroto"), "the lane projects it"
    doc_id = seed_lane_doc("manroto", "urn:nabu:manroto:taizu.01",
                           '{"date":{"not_before":1607,"not_after":1609,"raw":"records state 1608, 1609"}}')
    seed_lane_passage(doc_id, 0, { "locator" => "101000110",
                                   "entry_date" => { "raw" => "SUWAYAN BONIO ANIYA", "cycle" => "SUWAYAN BONIO",
                                                     "year" => 1608 } })
    Nabu::Store::TimelineBuilder::PassageDates.refresh_source!(catalog: @db, slug: "manroto")
    finding = global_finding(:unmined_axis_metadata)
    assert(finding.nil? || !finding.message.include?("manroto"), finding&.message)
  end

  # The mining-law sweep's dates declarations: the modern digital
  # editions' publication years (kannada/prakrit, the Ollett TEI header's
  # publicationStmt date) are never text dates, and CDLI's
  # dates_referenced is consumed by CdliDates + the ruler facet (the
  # first-N sample only meets its "00.00.00.00" filler).
  def test_mining_sweep_declares_the_non_text_and_consumed_dates
    exempt = Nabu::Health::Invariants::MINING_EXEMPT
    %w[kannada-texts prakrit-texts].each do |slug|
      assert_match(/digital edition/, exempt.dig(slug, "digital_edition_date").to_s, slug)
    end
    assert_match(/\Aconsumed:/, exempt.dig("cdli", "dates_referenced").to_s)
  end

  # The mining-law sweep, dates half (live census 2026-11-04): the date-
  # shaped keys that stay unprojected, each declared — consumed keys whose
  # values cannot trace by value (a two-character era name, a bare regnal
  # number; pta's edition years projecting only as the fallback the
  # composition-dated sample never meets), and keys that are not the
  # text's date (a digitization campaign year, a modern translation's
  # year, web-record timestamps, a polity, the necrology's death years).
  def test_dates_sweep_declares_its_consumed_and_non_text_keys
    exempt = Nabu::Health::Invariants::MINING_EXEMPT
    { %w[tianyige reign_era] => /\Aconsumed:/, %w[tianyige reign_year] => /\Aconsumed:/,
      %w[pta edition_year] => /\Aconsumed:/, %w[pta source_date] => /\Aconsumed:/,
      %w[ban-wikisource index_year] => /photograph/, %w[lotsawa-house translation_year] => /translation/,
      %w[aio updated] => /record/, %w[paramara dynasty] => /dynasty/ }.each do |(slug, key), reason|
      assert_match reason, exempt.dig(slug, key).to_s, "#{slug}/#{key}"
    end
    assert_match(/death/, Nabu::Health::Invariants::PASSAGE_MINING_EXEMPT.dig("divinum-officium", "entry_years").to_s)
  end

  # cllg-freed's edition_year projects only as the EDITION_FALLBACK for
  # the works the TLG canon dates "Varia"/"Incertum" (384 rows, census
  # 2026-11-12); a canon-dated work keeps its composition row, so the
  # first-N census sample — all canon-dated — never meets it (the pta
  # shape). The live document's metadata and rows verbatim
  # (urn tlg0001.tlg001, the Argonautica), the description trimmed.
  def test_cllg_freed_edition_year_is_declared_consumed
    meta = '{"author":"Apollonius Rhodius Epic.","author_label":"Apollonius Rhodius Epic.",' \
           '"date":{"class":"composition","not_after":-201,"not_before":-300,"raw":"c. 3 B.C."},' \
           '"edition_year":"1961","editions":[{"date":"1961","editors":["Fraenkel, H."],"place":"Oxford",' \
           '"publisher":"Clarendon Press","title":"Apollonii Rhodii Argonautica"}],"editors":["Fraenkel, H."],' \
           '"epithets":["Epic."],"genre":"Epic.","tlg":"tlg0001.tlg001","tlg_date":"c. 3 B.C.",' \
           '"work_title":"Argonautica"}'
    doc_id = seed_lane_doc("cllg-freed", "urn:nabu:cllg-freed:tlg0001.tlg001", meta)
    @db[:document_axes].insert(document_id: doc_id, not_before: -300, not_after: -201, date_raw: "c. 3 B.C.",
                               date_class: "composition", axis_source: "cllg-freed")
    @db[:document_facets].insert(document_id: doc_id, facet: "kind", value: "literary/narrative/epic",
                                 raw: "Epic.")
    finding = global_finding(:unmined_axis_metadata)
    refute_match(/cllg-freed/, finding&.message.to_s, "date/tlg_date/genre trace; edition_year is declared")
    assert_match(/\Aconsumed:/, Nabu::Health::Invariants::MINING_EXEMPT.dig("cllg-freed", "edition_year").to_s)
  end

  # tianyige's era + year are consumed into the projected date (the live
  # document's metadata and axis row, trimmed): "洪武" is two characters
  # and "4" one, below the containment rule's floor — declared, not ore.
  def test_tianyige_reign_keys_are_declared_consumed
    meta = '{"date":{"class":"composition","not_after":1371,"not_before":1371,"raw":"洪武4 (Ming Hongwu)"},' \
           '"dynasty":"Ming","exam_level":"palace (殿試)","reign_era":"洪武","reign_year":4,"western_year":1371}'
    doc_id = seed_lane_doc("tianyige", "urn:nabu:tianyige:t1", meta)
    @db[:document_axes].insert(document_id: doc_id, not_before: 1371, not_after: 1371,
                               date_raw: "洪武4 (Ming Hongwu)", date_class: "composition", axis_source: "tianyige")
    finding = global_finding(:unmined_axis_metadata)
    refute_match(/tianyige/, finding&.message.to_s, "the reign keys are declared consumed")
  end

  # The ore census of 2026-12-28: holding towns, lineage and machinery
  # are declared, the real ore projects through the facet map.
  def test_ore_census_of_december_declares_holdings_and_maps_the_real_ore
    exempt = Nabu::Health::Invariants::MINING_EXEMPT
    assert_match(/holding library/, exempt.dig("edb", "repository_settlement").to_s)
    assert_match(/ownership history/, exempt.dig("betamasaheft-manuscripts", "provenance").to_s)
    assert_match(/onomastic/, exempt.dig("pnm", "origin_note").to_s)
    facet_map = Nabu::FacetMap.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "facet_map.yml"))
    { "koenigsfelden" => "material", "drat" => "period", "belgu" => "material",
      "my-wikisource" => "period" }.each do |slug, field|
      assert_includes facet_map.fields_for(slug).keys, field, slug
    end
  end

  def test_mining_exempt_entries_each_carry_a_reason
    Nabu::Health::Invariants::MINING_EXEMPT.each do |slug, keys|
      assert_kind_of Hash, keys, "#{slug}: exemptions are key => reason"
      keys.each do |key, reason|
        refute_empty reason.to_s.strip, "#{slug}/#{key}: declared coarseness must state its reason"
      end
    end
  end

  # The mining law's places sweep (live census 2026-10-21): the
  # place-shaped keys that are honestly NOT an origin/findspot claim —
  # custodial chains, sub-site find context beside a present museum,
  # in-situ qualifiers, author biography — each declared with its reason.
  def test_places_sweep_declares_its_non_origin_keys
    declared = { "gams-zrcalo" => "provenance", "ig-cyprus" => "provenance",
                 "openiti" => "author_places", "rundata" => "original_site" }
    declared.each do |slug, key|
      reason = Nabu::Health::Invariants::MINING_EXEMPT.dig(slug, key)
      refute_nil reason, "#{slug}/#{key} must be declared"
      refute_empty reason.strip
    end
  end

  # gams-zrcalo's one codex (Borg. L. VII. 9) carries the TEI origPlace
  # as orig_place — and upstream's only value is its explicit unknown
  # sentinel, which the place lane reads and mints as unplaced. The key
  # is consumed, but a sentinel can never trace into a row, so the
  # census needs the declaration. The live document's metadata verbatim
  # (its date projects; nothing else is axis ore).
  def test_gams_zrcalo_orig_place_sentinel_is_declared_consumed
    meta = '{"date":{"not_after":1445,"not_before":1445,"raw":"1445"},' \
           '"edition":"semi-diplomatic Latin-script transliteration (GAMS o:speculum.01)",' \
           '"edition_date":"2022","gams_pid":"o:speculum.01","orig_place":"place of origin unknown",' \
           '"provenance":"Pre-owned: Frano Depope (17st ct); Osor, Krk; Matej Savić (from 1772); ' \
           'Rome, Library Congregatio de propaganda fide Vatican Apostolic Library",' \
           '"repository":"Biblioteca Apostolica Vaticana","script_original":"Glagolitic script",' \
           '"settlement":"Città del Vaticano","shelfmark":"Borg. L. VII. 9, illirico 9"}'
    doc_id = seed_lane_doc("gams-zrcalo", "urn:nabu:gams-zrcalo:speculum.01", meta)
    @db[:document_axes].insert(document_id: doc_id, not_before: 1445, not_after: 1445,
                               date_raw: "1445", axis_source: "gams-zrcalo")
    finding = global_finding(:unmined_axis_metadata)
    assert(finding.nil? || !finding.message.include?("gams-zrcalo"),
           "the unknown-sentinel orig_place is declared: #{finding&.message}")
    assert_match(/\Aconsumed:/, Nabu::Health::Invariants::MINING_EXEMPT.dig("gams-zrcalo", "orig_place").to_s)
  end

  # bim-sahcoba's place_role is the adapter's constant qualifier
  # ("imprint", on all 8 of the 15 works that carry a place) beside the
  # "place" key, which projects — the ticha shape. The live document's
  # metadata and axis row verbatim (urn:nabu:bim-sahcoba:materra).
  def test_bim_sahcoba_place_role_qualifier_is_declared
    meta = '{"author":"Esteve Materra","bim_file":"Materra_automatikoa.tsv",' \
           '"date":{"not_after":1623,"not_before":1623,"raw":"title page: Bordelen, Jacques Millanges … 1623"},' \
           '"dialect":"Labourdin","genre":"catechism","language":"eu","place":"Bordeaux","place_role":"imprint"}'
    doc_id = seed_lane_doc("bim-sahcoba", "urn:nabu:bim-sahcoba:materra", meta)
    @db[:document_axes].insert(document_id: doc_id, not_before: 1623, not_after: 1623,
                               date_raw: "title page: Bordelen, Jacques Millanges … 1623",
                               place_name: "Bordeaux", axis_source: "bim-sahcoba")
    finding = global_finding(:unmined_axis_metadata)
    refute_match(/place_role/, finding&.message.to_s, "the imprint qualifier is declared, not ore")
    assert_match(/qualifier/, Nabu::Health::Invariants::MINING_EXEMPT.dig("bim-sahcoba", "place_role").to_s)
  end

  # The mining-law sweep, places + genre half (live census 2026-11-04).
  # emmo's "dateline" and ninjal-textdb's "imprint" are constant per-source
  # role qualifiers beside the "place" key that projects (the ticha /
  # bim-sahcoba shape); hmml's provenance is ownership prose; its
  # genre_uris are the AAT/LCGFT ids of the genre LABELS the kind fold
  # already consumes (one id per label, census-verified); TCP's tcp_class
  # is curation status, not genre.
  def test_places_genre_sweep_declares_its_qualifiers_and_non_axis_keys
    exempt = Nabu::Health::Invariants::MINING_EXEMPT
    assert_match(/qualifier/, exempt.dig("emmo", "place_role").to_s)
    assert_match(/qualifier/, exempt.dig("ninjal-textdb", "place_role").to_s)
    assert_match(/ownership/, exempt.dig("hmml-reading-room", "provenance").to_s)
    assert_match(/\Aconsumed:/, exempt.dig("hmml-reading-room", "genre_uris").to_s)
    %w[ecco-tcp evans-tcp].each do |slug|
      assert_match(/curation status/, exempt.dig(slug, "tcp_class").to_s, slug)
    end
  end

  # emmo's dateline qualifier, on a live document's own metadata shape
  # (urn:nabu:emmo:La13, trimmed to its axis keys — "dateline" on 46 of
  # the 46 emmo letters that carry a place, census 2026-11-04).
  def test_emmo_dateline_qualifier_is_not_ore
    meta = '{"date":{"class":"composition","not_after":1620,"not_before":1620,"raw":"1620 March 27"},' \
           '"document_type":"Letter","place":"Oxford","place_role":"dateline","shelfmark":"L.a.13"}'
    doc_id = seed_lane_doc("emmo", "urn:nabu:emmo:La13", meta)
    @db[:document_axes].insert(document_id: doc_id, not_before: 1620, not_after: 1620,
                               date_raw: "1620 March 27", place_name: "Oxford", axis_source: "emmo")
    finding = global_finding(:unmined_axis_metadata)
    refute_match(/place_role/, finding&.message.to_s, "the dateline qualifier is declared, not ore")
  end

  # The shipped errata carries pta's Caesarea ref: PTA's TEI writes
  # https://pleiades.stoa.org/places/67841 for Caesarea (Eusebius,
  # Hippolytus), an id live Pleiades does not know (json 404,
  # 2026-11-04) — Caesarea Maritima is 678401 (a lost 0).
  def test_shipped_errata_records_the_pta_caesarea_slip
    errata = YAML.safe_load_file(File.expand_path("../../config/place_ref_errata.yml", __dir__))
    row = errata.dig("pleiades", "67841")
    refute_nil row, "pleiades:67841 is a verified upstream defect"
    assert_equal "nonexistent", row["verdict"]
    assert_equal "678401", row["intended"]
    assert_equal "pta", row["asserted_by"]
  end

  # P61-4: the ~script claim is byte-checkable BY DESIGN (D60-b — the axis
  # claims the held surface) — this invariant is the P60-1 census made
  # permanent: sample the claimed slice's passages, classify by Unicode
  # script property, shout when the bytes contradict the claim.
  def test_script_surface_mismatch_fires_on_contradicting_bytes_and_clears
    doc_id = seed_lane_doc("newsource", "urn:nabu:newsource:sc1", "{}")
    @db[:document_facets].insert(document_id: doc_id, facet: "lect", value: "grc~latn")
    @db[:passages].insert(document_id: doc_id, urn: "urn:nabu:newsource:sc1:1", sequence: 0,
                          text: "μῆνιν ἄειδε θεά", text_normalized: "x", content_sha_raw: "x")
    finding = global_finding(:script_surface_mismatch)
    refute_nil finding, "Greek bytes under a ~latn claim contradict the held-surface semantics"
    assert_equal :loud, finding.severity
    assert_match(/grc~latn.*grek/, finding.message, "the report names the claim and the measured script")

    @db[:passages].where(document_id: doc_id).update(text: "arma virumque cano")
    assert_nil global_finding(:script_surface_mismatch), "matching bytes clear the finding"
  end

  # P61-4: the places analogue of reversed bounds — a pleiades-bearing
  # place_ref whose id the local gazetteer no longer resolves. Non-pleiades
  # refs (trismegistos, geonames) are out of the local index's scope by
  # design and never flagged; an empty index is the feature-off posture.
  def test_unresolvable_place_refs_fire_for_missing_gazetteer_ids_and_respect_scope
    doc_a = seed_lane_doc("newsource", "urn:nabu:newsource:pl1", "{}")
    doc_b = seed_lane_doc("newsource", "urn:nabu:newsource:pl2", "{}")
    doc_c = seed_lane_doc("newsource", "urn:nabu:newsource:pl3", "{}")
    @db[:document_axes].insert(document_id: doc_a, axis_source: "t",
                               place_ref: "https://pleiades.stoa.org/places/111 " \
                                          "https://www.trismegistos.org/place/9")
    @db[:document_axes].insert(document_id: doc_b, axis_source: "t",
                               place_ref: "https://pleiades.stoa.org/places/999")
    @db[:document_axes].insert(document_id: doc_c, axis_source: "t",
                               place_ref: "https://www.trismegistos.org/place/1628")
    assert_nil global_finding(:unresolvable_place_refs),
               "an EMPTY place_index is the feature-off posture — no dump, no findings"

    @db[:place_index].insert(gazetteer: "pleiades", place_id: "111", title: "Resolved", position: 0)
    finding = global_finding(:unresolvable_place_refs)
    refute_nil finding, "pleiades id 999 is not in the gazetteer"
    assert_match(/1 unresolvable/, finding.message,
                 "doc_a resolves, doc_c is out of pleiades scope — exactly one defect")
  end

  # P98-2 (the health-check triage): a REVIEWED dangling ref — recorded in
  # config/place_ref_errata.yml after verification against live Pleiades
  # (nonexistent id, superseded/erratum tombstone) — folds into one info
  # rollup; an UNREVIEWED dangling ref still alarms loud, so the errata
  # file can never silence a fresh regression.
  def test_reviewed_dangling_refs_fold_into_the_errata_note
    doc_ok = seed_lane_doc("newsource", "urn:nabu:newsource:e1", "{}")
    doc_rev = seed_lane_doc("newsource", "urn:nabu:newsource:e2", "{}")
    @db[:document_axes].insert(document_id: doc_ok, axis_source: "t", place_ref: "pleiades:111")
    @db[:document_axes].insert(document_id: doc_rev, axis_source: "t",
                               place_ref: "https://pleiades.stoa.org/places/9249509021")
    @db[:place_index].insert(gazetteer: "pleiades", place_id: "111", title: "Resolved", position: 0)

    Dir.mktmpdir do |dir|
      path = File.join(dir, "place_ref_errata.yml")
      File.write(path, { "pleiades" => { "9249509021" => {
        "verdict" => "nonexistent", "checked" => "2026-09-12"
      } } }.to_yaml)

      assert_nil global_finding(:unresolvable_place_refs, errata_path: path),
                 "the one dangling ref is reviewed — no loud finding"
      note = global_finding(:reviewed_place_refs, errata_path: path)
      refute_nil note, "reviewed refs fold into the info rollup"
      assert_equal :info, note.severity
      assert_match(/1 reviewed dangling/, note.message)

      doc_new = seed_lane_doc("newsource", "urn:nabu:newsource:e3", "{}")
      @db[:document_axes].insert(document_id: doc_new, axis_source: "t", place_ref: "pleiades:999")
      loud = global_finding(:unresolvable_place_refs, errata_path: path)
      refute_nil loud, "an unreviewed newcomer still alarms"
      assert_match(/1 unresolvable/, loud.message)
    end
  end

  # P63-7: a registry row whose verbatim string vanished from its source's
  # axes is stale knowledge — announced softly; a live string is silent.
  def test_registry_orphan_names_fire_only_for_vanished_strings
    src = Nabu::Store::Source.create(slug: "cdli", name: "CDLI", adapter_class: "T",
                                     license_class: "open")
    doc = Nabu::Store::Document.create(source_id: src.id, urn: "urn:nabu:cdli:x", title: "x",
                                       language: "sux", content_sha256: "x", revision: 1,
                                       withdrawn: false)
    @db[:document_axes].insert(document_id: doc.id, axis_source: "t",
                               place_name: "Girsu (mod. Tello)")
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "nabu-places"))
      FileUtils.cp(File.join(Nabu::TestSupport.fixtures("nabu-places"), "names.yml"),
                   File.join(root, "nabu-places"))
      finding = local_invariants(root).global.find { |f| f.kind == :registry_orphan_names }
      refute_nil finding, "the fixture's other cdli rows have no live axes strings here"
      assert_equal :soft, finding.severity
      refute_includes finding.message, "Girsu (mod. Tello)?", "the live string never fires"
      assert_includes finding.message, "cdli:"
    end
  end

  # P107 (the R-health rider): a decision born of the MINED lane occurs
  # in the links journal's 「name」 details, not document_axes — the
  # 2026-09-28 live health run fired all 10 kanripo rows as "orphaned"
  # against a lane they never lived in. Either surface now counts.
  def test_mined_lane_decisions_are_not_orphans
    Nabu::Store::Source.create(slug: "cdli", name: "CDLI", adapter_class: "T",
                               license_class: "open")
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "nabu-places"))
      FileUtils.cp(File.join(Nabu::TestSupport.fixtures("nabu-places"), "names.yml"),
                   File.join(root, "nabu-places"))
      registry = Nabu::Places.load_default(canonical_dir: root)
      mined_name = registry.decisions_for("cdli").keys.first
      journal_path = File.join(root, "links.sqlite3")
      journal = Nabu::Store::LinksJournal.migrate!(
        Nabu::Store::LinksJournal.connect("sqlite://#{journal_path}")
      )
      run_id = Nabu::Store::LinksJournal.record_run!(journal, producer: "place-mine",
                                                              scope: "cdli", params: {},
                                                              code_version: "t/1")
      Nabu::Store::LinksJournal.write_edge!(journal, from_urn: "urn:nabu:cdli:x:1",
                                                     to_urn: "urn:nabu:place:chgis:hvd_1",
                                                     kind: "place-candidate", score: nil,
                                                     run_id: run_id,
                                                     detail: "mined 「#{mined_name}」 (chgis)")
      journal.disconnect

      count = lambda do |journal_arg|
        checker = Nabu::Health::Invariants.new(registry: nil, catalog: @db, fulltext: @fulltext,
                                               ledger: @ledger, canonical_dir: root, now: @now,
                                               links_journal_path: journal_arg)
        finding = checker.global.find { |f| f.kind == :registry_orphan_names }
        finding ? finding.message[/\A(\d+)/, 1].to_i : 0
      end
      without = count.call(nil)
      with = count.call(journal_path)
      assert_equal without - 1, with,
                   "the mined name (#{mined_name}) stops firing once the journal carries its edge"
    end
  end

  # The cost-law fallback: once the place mine WITHHOLDS a ruled
  # (region/rejected) name, its edges are gone by design — the mine's run
  # row records the name (params.ruled_out), and that counts as occurring.
  def test_a_name_the_mine_withheld_by_ruling_is_not_an_orphan
    Nabu::Store::Source.create(slug: "cdli", name: "CDLI", adapter_class: "T", license_class: "open")
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "nabu-places"))
      FileUtils.cp(File.join(Nabu::TestSupport.fixtures("nabu-places"), "names.yml"),
                   File.join(root, "nabu-places"))
      withheld = Nabu::Places.load_default(canonical_dir: root).decisions_for("cdli").keys.first
      journal_path = File.join(root, "links.sqlite3")
      journal = Nabu::Store::LinksJournal.open!(journal_path)
      Nabu::Store::LinksJournal.record_run!(journal, producer: "place-mine", scope: "cdli:chgis",
                                                     params: { kind: "place-candidate", ruled_out: { withheld => 7 } },
                                                     code_version: "t/1")
      journal.disconnect
      count = lambda do |path|
        finding = Nabu::Health::Invariants.new(registry: nil, catalog: @db, fulltext: @fulltext, ledger: @ledger,
                                               canonical_dir: root, now: @now, links_journal_path: path)
                                          .global.find { |f| f.kind == :registry_orphan_names }
        finding ? finding.message[/\A(\d+)/, 1].to_i : 0
      end
      assert_equal count.call(nil) - 1, count.call(journal_path), "the withheld name (#{withheld}) is not an orphan"
    end
  end

  # -- the backup alarm and the space forecast ---------------------------------

  def test_a_box_with_a_backup_target_and_no_verified_backup_is_loud
    findings = Nabu::Health::Invariants.new(registry: nil, catalog: nil, fulltext: nil, ledger: @ledger, now: @now,
                                            backup_target: "/Volumes/B/nabu").global
    backup = findings.select { |f| f.kind == :backup_age }
    assert_equal 2, backup.size, "both copies: the volume backup and the second copy"
    assert backup.all?(&:loud?)
    assert_match(/no verified backup on record/, backup.first.message)
  end

  def test_a_backup_past_seven_days_is_loud_and_a_fresh_one_silent
    seed_backup("volume", at: @now - (8 * 86_400))
    seed_backup("transfer", at: @now - (2 * 86_400))
    findings = Nabu::Health::Invariants.new(registry: nil, catalog: nil, fulltext: nil, ledger: @ledger,
                                            now: @now).global.select { |f| f.kind == :backup_age }
    assert_equal 1, findings.size
    assert_match(/8 days old .* past the 7-day threshold/, findings.first.message)

    seed_backup("volume", at: @now - 3_600)
    findings = Nabu::Health::Invariants.new(registry: nil, catalog: nil, fulltext: nil, ledger: @ledger,
                                            now: @now).global.select { |f| f.kind == :backup_age }
    assert_empty findings
  end

  def test_a_box_that_keeps_no_backups_hears_nothing
    findings = Nabu::Health::Invariants.new(registry: nil, catalog: nil, fulltext: nil, ledger: @ledger,
                                            now: @now).global
    assert_empty(findings.select { |f| f.kind == :backup_age })
  end

  def test_free_space_below_the_largest_pass_is_loud
    pass = Nabu::Ops::SpaceForecast::Pass.new(name: "the whole-index shadow", need: 100 * (1024**3), basis: "x")
    short = Nabu::Ops::SpaceForecast::Verdict.new(free: 40 * (1024**3), passes: [pass])
    finding = Nabu::Health::Invariants.new(registry: nil, catalog: nil, fulltext: nil, ledger: nil,
                                           space: -> { short }).global.find { |f| f.kind == :space_short }
    assert_predicate finding, :loud?
    assert_match(/40\.0 GiB free; the largest pass, the whole-index shadow, needs ≈ 100\.0 GiB .* 60\.0 GiB short/,
                 finding.message)

    roomy = Nabu::Ops::SpaceForecast::Verdict.new(free: 400 * (1024**3), passes: [pass])
    assert_nil(Nabu::Health::Invariants.new(registry: nil, catalog: nil, fulltext: nil, ledger: nil,
                                            space: -> { roomy }).global.find { |f| f.kind == :space_short })
  end

  def seed_backup(kind, at:)
    id = Nabu::Store::BackupRuns.start!(@ledger, kind: kind, target: "/Volumes/B/nabu", at: at)
    Nabu::Store::BackupRuns.finish!(@ledger, id, status: "succeeded", verified: true, at: at)
  end

  # -- the mined layers (the cost law) -----------------------------------------

  def mined_invariants(root, now: @now)
    Nabu::Health::Invariants.new(registry: nil, catalog: @db, fulltext: @fulltext, ledger: @ledger, now: now,
                                 links_journal_path: File.join(root, "links.sqlite3"),
                                 mined_links_path: File.join(root, "mined-links.sqlite3"))
  end

  def seed_mined_layer(root, edges:, catalog: { "perseus-latin" => "i1" }, slice: nil)
    inputs = { "producer_code" => Nabu::LinkStamps.code_digests.fetch("parallels") }
    Nabu::Store::MinedLinks.mine!(File.join(root, "mined-links.sqlite3"), producer: "parallels",
                                                                          scope: "perseus-latin", stamp: "s",
                                                                          inputs: inputs, catalog: catalog,
                                                                          slice: slice) do |db|
      run = Nabu::Store::LinksJournal.record_run!(db, producer: "parallels", scope: "perseus-latin", params: {},
                                                      code_version: "p/2")
      edges.each do |from, to|
        Nabu::Store::LinksJournal.write_edge!(db, from_urn: from, to_urn: to, kind: "parallel", score: 0.5,
                                                  run_id: run)
      end
      Nabu::Store::LinksJournal.finish_run!(db, run)
    end
  end

  def seed_latin
    src = Nabu::Store::Source.create(slug: "perseus-latin", name: "PL", adapter_class: "T", license_class: "open")
    @db[:sources].where(id: src.id).update(last_ingest_identity: "i1")
    doc = Nabu::Store::Document.create(source_id: src.id, urn: "urn:l:d", title: "d", language: "lat",
                                       content_sha256: "x", revision: 1, withdrawn: false)
    %w[urn:l:d:1 urn:l:d:2].each_with_index do |urn, i|
      Nabu::Store::Passage.create(document_id: doc.id, urn: urn, sequence: i, language: "lat", text: "t",
                                  text_normalized: "t", content_sha_raw: "x", revision: 1, withdrawn: false)
    end
  end

  def test_a_current_mined_layer_is_an_info_line_with_its_age
    seed_latin
    Dir.mktmpdir do |root|
      seed_mined_layer(root, edges: [%w[urn:l:d:1 urn:l:d:2]])
      finding = mined_invariants(root, now: Time.now + (3 * 86_400)).global.find { |f| f.kind == :mined_layer }
      assert_equal :info, finding.severity
      assert_match(/\Amined layer parallels perseus-latin: 1 edges mined \d{4}-\d\d-\d\d \(3 days ago\) — current/,
                   finding.message)
    end
  end

  def test_a_stale_or_orphaned_mined_layer_is_soft_and_names_the_mine_command
    seed_latin
    Dir.mktmpdir do |root|
      seed_mined_layer(root, edges: [%w[urn:l:d:1 urn:l:d:2], %w[urn:l:d:1 urn:gone:9]])
      @db[:sources].where(slug: "perseus-latin").update(last_ingest_identity: "i2")
      finding = mined_invariants(root).global.find { |f| f.kind == :mined_layer }
      assert_equal :soft, finding.severity
      assert_match(/STALE: 1 member source\(s\) re-ingested since \(e\.g\. perseus-latin\)/, finding.message)
      assert_match(/1 of 2 sampled edges have an endpoint no longer in the catalog/, finding.message)
      assert_match(/`nabu links mine perseus-latin` re-mines it \(owner-fired\)\z/, finding.message)
    end
  end

  # The slice grain: perseus-latin's lat lane is recorded as [2, 1] (the
  # two seed_latin passages) beside a lane-less reference member.
  LATIN_SLICE = { "lang" => "lat", "members" => { "perseus-latin" => [2, 1] } }.freeze

  def seed_reference_member
    Nabu::Store::Source.create(slug: "pleiades", name: "G", adapter_class: "T", license_class: "open")
    @db[:sources].where(slug: "pleiades").update(last_ingest_identity: "g1")
  end

  def sliced_catalog = { "perseus-latin" => "i1", "pleiades" => "g1" }

  # Store-side edit of a seeded layer's measured seconds (test setup only).
  def set_mined_seconds(root, seconds)
    db = Nabu::Store.connect(File.join(root, "mined-links.sqlite3"))
    db[:mined_layers].update(seconds: seconds)
    db.disconnect
  end

  def test_a_touch_outside_the_layers_language_slice_stays_current
    seed_latin
    seed_reference_member
    Dir.mktmpdir do |root|
      seed_mined_layer(root, edges: [%w[urn:l:d:1 urn:l:d:2]], catalog: sliced_catalog, slice: LATIN_SLICE)
      @db[:sources].where(slug: "pleiades").update(last_ingest_identity: "g2")
      finding = mined_invariants(root).global.find { |f| f.kind == :mined_layer }
      assert_equal :info, finding.severity
      assert_match(/— current against the catalog \(1 re-ingested member source\(s\), lat slice unchanged\)\z/,
                   finding.message)
    end
  end

  def test_a_moved_language_slice_is_stale_and_carries_the_measured_cost
    seed_latin
    seed_reference_member
    Dir.mktmpdir do |root|
      seed_mined_layer(root, edges: [%w[urn:l:d:1 urn:l:d:2]], catalog: sliced_catalog, slice: LATIN_SLICE)
      set_mined_seconds(root, 12_189.49)
      @db[:sources].where(slug: "perseus-latin").update(last_ingest_identity: "i2")
      @db[:passages].where(urn: "urn:l:d:2").update(revision: 2)
      finding = mined_invariants(root).global.find { |f| f.kind == :mined_layer }
      assert_equal :soft, finding.severity
      assert_match(/STALE: 1 member source\(s\)' lat slice moved since \(e\.g\. perseus-latin\); re-mine ≈ 203m09s, measured — `nabu links mine perseus-latin` re-mines it \(owner-fired\)\z/, # rubocop:disable Layout/LineLength
                   finding.message)
    end
  end

  def test_a_layer_without_a_slice_keeps_the_coarse_verdict_and_says_so
    seed_latin
    seed_reference_member
    Dir.mktmpdir do |root|
      seed_mined_layer(root, edges: [%w[urn:l:d:1 urn:l:d:2]], catalog: sliced_catalog)
      set_mined_seconds(root, nil)
      @db[:sources].where(slug: "pleiades").update(last_ingest_identity: "g2")
      finding = mined_invariants(root).global.find { |f| f.kind == :mined_layer }
      assert_equal :soft, finding.severity, "an old layer's coarse claim is never upgraded"
      assert_match(/STALE: 1 member source\(s\) re-ingested since \(e\.g\. pleiades\) — identity unrecorded at slice grain, precise from its next mine — `nabu links mine/, # rubocop:disable Layout/LineLength
                   finding.message)
      refute_match(/re-mine ≈/, finding.message, "no measured cost recorded, none shown")
    end
  end

  # -- the silver meter shelf (P152, the cost law) ----------------------------

  def meter_invariants(root, now: @now)
    Nabu::Health::Invariants.new(registry: nil, catalog: @db, fulltext: @fulltext, ledger: @ledger, now: now,
                                 workdir_resolver: ->(slug) { File.join(root, slug) })
  end

  def shelve_scans(root, *shas, version: Nabu::Scansion::VERSION, at: Time.now)
    records = shas.each_with_index.map do |sha, i|
      Nabu::MeterShelf::Record.new(kind: "passage", urn: "urn:l:d:#{i + 1}", language: "lat", content_sha256: sha,
                                   status: "scanned", meter: "hexameter", feet: "DDSSD",
                                   quantities: "-uu-uu-----uu--", word_pattern: "x", basis: "unique",
                                   scanner: "nabu-scan", scanner_version: version)
    end
    Nabu::MeterShelf.new(dir: File.join(root, "local-meter")).append_batch!(records: records, now: at)
  end

  def test_a_current_silver_meter_shelf_is_an_info_line_with_its_age
    seed_latin
    Dir.mktmpdir do |root|
      shelve_scans(root, "x", "x", at: Time.now)
      finding = meter_invariants(root, now: Time.now + (2 * 86_400)).global.find { |f| f.kind == :silver_meter_layer }
      assert_equal :info, finding.severity
      assert_match(/silver meter shelf: 2 scanned line\(s\), newest .* \(2 days ago\), not armed — current/,
                   finding.message)
    end
  end

  def test_a_stale_silver_meter_shelf_is_soft_and_names_the_rerun
    seed_latin
    Dir.mktmpdir do |root|
      shelve_scans(root, "x", "moved", version: "nabu-scan/0")
      finding = meter_invariants(root).global.find { |f| f.kind == :silver_meter_layer }
      assert_equal :soft, finding.severity
      assert_match(/STALE: 2 line\(s\) scanned by an older scanner/, finding.message)
      assert_match(/STALE: 1 of 2 sampled scanned texts moved since their scan/, finding.message)
      assert_match(/`nabu scan-meter --run` re-scans \(owner-fired\)\z/, finding.message)
    end
  end

  def test_no_meter_shelf_no_finding
    Dir.mktmpdir do |root|
      assert_nil(meter_invariants(root).global.find { |f| f.kind == :silver_meter_layer })
    end
  end

  def test_a_migrated_layer_without_a_catalog_identity_says_so_honestly
    seed_latin
    Dir.mktmpdir do |root|
      seed_mined_layer(root, edges: [%w[urn:l:d:1 urn:l:d:2]], catalog: nil)
      finding = mined_invariants(root).global.find { |f| f.kind == :mined_layer }
      assert_equal :info, finding.severity
      assert_match(/catalog identity unrecorded \(mine layer\) — known from its next mine/, finding.message)
    end
  end

  def test_heavy_runs_still_in_the_journal_are_a_soft_finding
    Dir.mktmpdir do |root|
      journal = Nabu::Store::LinksJournal.open!(File.join(root, "links.sqlite3"))
      Nabu::Store::LinksJournal.record_run!(journal, producer: "parallels", scope: "x", params: {}, code_version: "v")
      journal.disconnect
      finding = mined_invariants(root).global.find { |f| f.kind == :mined_layers_unmigrated }
      assert_equal :soft, finding.severity
      assert_match(%r{1 heavy run\(s\) still in db/links\.sqlite3 — `nabu links migrate-mined` moves them},
                   finding.message)
      assert_empty(mined_invariants(root).global.select { |f| f.kind == :mined_layer }, "no store, no layer lines")
    end
  end

  # P63-4 (Dp-b): the namespaced mint spelling (`pleiades:<id>`, the itant
  # metadata lift) is verified exactly like the verbatim URL spelling.
  def test_unresolvable_place_refs_verify_namespaced_pleiades_mints_too
    doc_ok = seed_lane_doc("newsource", "urn:nabu:newsource:ns1", "{}")
    doc_bad = seed_lane_doc("newsource", "urn:nabu:newsource:ns2", "{}")
    @db[:document_axes].insert(document_id: doc_ok, axis_source: "t", place_ref: "pleiades:111")
    @db[:document_axes].insert(document_id: doc_bad, axis_source: "t", place_ref: "pleiades:999")
    @db[:place_index].insert(gazetteer: "pleiades", place_id: "111", title: "Resolved", position: 0)
    finding = global_finding(:unresolvable_place_refs)
    refute_nil finding
    assert_includes finding.message, "pleiades:999"
    refute_includes finding.message, "pleiades:111"
  end

  # -- local shelves (P19-1): dossier files vs records; pins vs the tree ------

  def local_entry
    entry("local-language", adapter: "Nabu::Adapters::LocalLanguage").with(kind: "shelf")
  end

  def local_invariants(root)
    Nabu::Health::Invariants.new(registry: nil, catalog: @db, fulltext: @fulltext,
                                 ledger: @ledger, canonical_dir: root)
  end

  def seed_local_pin(rel, sha)
    @ledger[:pins].insert(source_slug: "local-language", repo_url: "local:#{rel}", last_sync_sha: sha)
  end

  def write_dossier(root, rel, body)
    path = File.join(root, "local-language", rel)
    FileUtils.mkdir_p(File.dirname(path)) # rel may nest (the .attic/ case)
    File.write(path, body)
    Digest::SHA256.hexdigest(body)
  end

  def test_dossiers_on_disk_with_zero_records_is_loud
    Dir.mktmpdir do |root|
      source = seed_source("local-language")
      seed_run(source, status: "succeeded")
      write_dossier(root, "chu.md", "---\ncode: chu\n---\nprose\n")

      finding = local_invariants(root).for_source(local_entry).find { |f| f.kind == :dossiers_unindexed }
      assert_predicate finding, :loud?
      assert_match(/zero derived language records/, finding.message)

      @db[:language_records].insert(lang_code: "chu", kind: "context", body: "prose", source: "dossier")
      assert_nil(local_invariants(root).for_source(local_entry).find { |f| f.kind == :dossiers_unindexed })
    end
  end

  def test_pinned_dossier_vanished_without_attic_is_loud
    Dir.mktmpdir do |root|
      seed_source("local-language")
      sha = write_dossier(root, "chu.md", "---\ncode: chu\n---\nprose\n")
      seed_local_pin("chu.md", sha)
      seed_local_pin("zle.md", "feedbeef")

      finding = local_invariants(root).for_source(local_entry).find { |f| f.kind == :dossiers_vanished }
      assert_predicate finding, :loud?
      assert_match(/zle\.md/, finding.message)
      assert_match(/attic/, finding.message)
    end
  end

  def test_pinned_dossier_retired_into_the_attic_is_quiet
    Dir.mktmpdir do |root|
      seed_source("local-language")
      write_dossier(root, File.join(Nabu::Adapter::ATTIC_DIRNAME, "zle.md"), "---\ncode: zle\n---\nold\n")
      seed_local_pin("zle.md", "feedbeef")

      assert_nil(local_invariants(root).for_source(local_entry).find { |f| f.kind == :dossiers_vanished })
    end
  end

  def test_edited_dossier_reads_soft_stale_naming_the_rescan
    Dir.mktmpdir do |root|
      seed_source("local-language")
      write_dossier(root, "chu.md", "---\ncode: chu\n---\nedited since the scan\n")
      seed_local_pin("chu.md", "0" * 64)

      finding = local_invariants(root).for_source(local_entry).find { |f| f.kind == :dossiers_stale }
      assert_predicate finding, :soft?
      assert_match(/sync local-language/, finding.message)
    end
  end

  def test_local_checks_skip_without_a_canonical_dir
    seed_source("local-language")
    seed_local_pin("chu.md", "0" * 64)
    findings = invariants.for_source(local_entry)
    assert_empty(findings.select { |f| %i[dossiers_vanished dossiers_stale dossiers_unindexed].include?(f.kind) })
  end

  # -- the lect stats↔facet invariant (P106-7 — the 2026-09-26
  # incident: the killed rebuild committed LectFacets' wholesale DELETE,
  # the axis went dark corpus-wide while lect_stats kept its stale rows,
  # and nothing went red for a day) --------------------------------------

  def test_lect_stats_beside_a_zeroed_facet_is_loud
    @db[:lect_stats].insert(kind: "lect", key: "lat:med", documents: 5)

    finding = global_finding(:lect_axis_dark)
    assert_predicate finding, :loud?
    assert_match(/lect materialize|builders:refresh/, finding.message)
  end

  def test_matching_lect_census_is_silent
    source = seed_source("texts")
    doc = seed_lect_doc(source, "la-med", "urn:t:lect:1")
    @db[:document_facets].insert(document_id: doc, facet: "lect", value: "lat:med")
    @db[:lect_stats].insert(kind: "lect", key: "lat:med", documents: 1)

    assert_nil global_finding(:lect_axis_dark)
    assert_nil global_finding(:lect_census_drift)
  end

  def test_lect_census_key_drift_is_loud
    source = seed_source("texts")
    doc = seed_lect_doc(source, "la-med", "urn:t:lect:1")
    @db[:document_facets].insert(document_id: doc, facet: "lect", value: "lat:med")
    @db[:lect_stats].insert(kind: "lect", key: "lat:med", documents: 5)

    finding = global_finding(:lect_census_drift)
    assert_predicate finding, :loud?
    assert_match(/lat:med stats=5 actual=1/, finding.message)
  end

  def test_a_facet_value_the_stats_never_heard_of_is_drift_too
    source = seed_source("texts")
    doc = seed_lect_doc(source, "grc", "urn:t:lect:2")
    @db[:document_facets].insert(document_id: doc, facet: "lect", value: "grc:koi")

    finding = global_finding(:lect_census_drift)
    assert_predicate finding, :loud?
    assert_match(/grc:koi stats=0 actual=1/, finding.message)
  end

  # The incident's front door: an override-ruled source (derom's la-vul →
  # roa:pro in the fixture registry) holding live documents with ZERO lect
  # facet rows — the ruling promises a materialized resolution.
  def test_override_ruled_source_with_a_dark_staging_is_loud
    source = seed_source("derom")
    seed_lect_doc(source, "la-vul", "urn:t:lect:3")

    finding = lects_invariants.global.find { |f| f.kind == :lect_override_dark }
    assert_predicate finding, :loud?
    assert_match(/derom/, finding.message)
    assert_match(/la-vul/, finding.message)
  end

  def test_override_ruled_source_with_staged_rows_is_silent
    source = seed_source("derom")
    doc = seed_lect_doc(source, "la-vul", "urn:t:lect:4")
    @db[:document_facets].insert(document_id: doc, facet: "lect", value: "roa:pro")
    @db[:lect_stats].insert(kind: "lect", key: "roa:pro", documents: 1)

    assert_nil(lects_invariants.global.find { |f| f.kind == :lect_override_dark })
  end

  def test_override_check_skips_without_a_lects_registry
    source = seed_source("derom")
    seed_lect_doc(source, "la-vul", "urn:t:lect:5")

    assert_nil(invariants.global.find { |f| f.kind == :lect_override_dark })
  end

  def seed_lect_doc(source, language, urn)
    @db[:documents].insert(source_id: source[:id], urn: urn, language: language,
                           content_sha256: "x", withdrawn: false)
  end

  def lects_invariants
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"),
                             overrides_path: File.join(Nabu::Config::PROJECT_ROOT, "config",
                                                       "lect_overrides.yml"))
    Nabu::Health::Invariants.new(registry: nil, catalog: @db, fulltext: @fulltext,
                                 ledger: @ledger, now: @now, lects: lects)
  end

  def invariants(catalog: @db, fulltext: @fulltext, ledger: @ledger, errata_path: nil)
    Nabu::Health::Invariants.new(registry: nil, catalog: catalog, fulltext: fulltext, ledger: ledger,
                                 now: @now, place_ref_errata_path: errata_path)
  end

  def global_finding(kind, errata_path: nil)
    invariants(errata_path: errata_path).global.find { |finding| finding.kind == kind }
  end

  def find(kind, entry)
    invariants.for_source(entry).find { |finding| finding.kind == kind }
  end

  def entry(slug, wired: true, fuzzy: false, adapter: "TestAdapter")
    Nabu::SourceRegistry::Entry.new(
      slug: slug, adapter_class_name: adapter, wired: wired,
      sync_policy: "manual", fuzzy_index: fuzzy
    )
  end

  # A kind: module registry row (P39-0): fetches reference data, mints no
  # catalog rows (feature_module? true).
  def module_entry(slug, adapter: "TestAdapter")
    entry(slug, wired: false, adapter: adapter).with(kind: "module")
  end

  def seed_source(slug)
    id = @db[:sources].insert(slug: slug, name: slug, adapter_class: "X",
                              license_class: "open", enabled: true)
    { id: id, slug: slug }
  end

  def open_run(slug, started_at:, kind: "sync", loaded_at: nil)
    @ledger[:runs].insert(source_slug: slug, kind: kind, started_at: started_at,
                          loaded_at: loaded_at, status: "running")
  end

  def seed_run(source, status:, started_at: @now, finished_at: @now, notes: nil)
    @ledger[:runs].insert(source_slug: source[:slug], kind: "sync", started_at: started_at,
                          finished_at: finished_at, status: status, notes: notes)
  end

  def seed_docs(source, count)
    count.times.map do |i|
      @seq = (@seq || 0) + 1
      id = @db[:documents].insert(source_id: source[:id], urn: "urn:t:#{source[:slug]}:#{@seq}",
                                  content_sha256: "x", withdrawn: false)
      { id: id, index: i }
    end
  end

  def seed_dictionary(source, entries:)
    dictionary_id = @db[:dictionaries].insert(source_id: source[:id], slug: source[:slug],
                                              title: "D", language: "grc")
    entries.times.map do |i|
      @db[:dictionary_entries].insert(
        dictionary_id: dictionary_id, urn: "urn:nabu:dict:#{source[:slug]}:e#{i}",
        entry_id: "e#{i}", key_raw: "k", headword: "h", headword_folded: "h",
        body: "b", content_sha256: "x", withdrawn: false
      )
    end
  end

  # A source with one live indexed passage; builds @fulltext with the trigram
  # pass scoped to +fuzzy_slugs+.
  def seed_indexed_source(slug, fuzzy_slugs: [slug])
    source = seed_source(slug)
    doc = seed_docs(source, 1).first
    @db[:passages].insert(document_id: doc[:id], urn: "urn:t:#{slug}:p1", sequence: 0,
                          language: "grc", text: "μῆνιν ἄειδε θεά", text_normalized: "μηνιν αειδε θεα",
                          content_sha_raw: "x", withdrawn: false)
    @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
    Nabu::Store::Indexer.rebuild!(catalog: @db, fulltext: @fulltext, fuzzy_slugs: fuzzy_slugs)
    source
  end
end
