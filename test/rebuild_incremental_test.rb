# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# `nabu rebuild --incremental` (P36-1). THE INVARIANT IS SACRED: the full
# rebuild remains the reference; an incremental rebuild must land the catalog
# and index in a state content-equivalent to a fresh full rebuild of the same
# canonical tree (counts + content shas — row ids and revision counters are
# bookkeeping full rebuild re-mints by design). Clean sources must be left
# untouched at ROW IDENTITY (same ids, same bytes), not merely same counts.
class RebuildIncrementalTest < Minitest::Test
  ILIAD = "Iliad\nμῆνιν\nἄειδε\n"
  ODYSSEY = "Odyssey\nἄνδρα\n"
  # The tally's memo clause when fresh fixture files may sit in the racy
  # window (tree counts vary with the clock; no git trees in the fixture).
  MEMO_ANY_TREES = /memo: trees \d+ hit \d+ miss, repos 0 hit 0 miss/
  THEOGONY = "Theogony\nμουσάων\n"

  # The rig declining a document BY RULE (Nabu::DocumentSkipped) when its
  # title line is SKIP_TITLE — the loaded → rule-skipped transition.
  class RuleSkipAdapter < TestAdapter
    SKIP_TITLE = "CATALOG-ONLY"

    def parse(document_ref)
      if File.foreach(document_ref.path, encoding: Encoding::UTF_8).first&.strip == SKIP_TITLE
        raise Nabu::DocumentSkipped.new("catalog-only #{document_ref.id}", reason: "catalog-only")
      end

      super
    end
  end

  def setup
    @root = Dir.mktmpdir("nabu-incremental")
    @canonical = File.join(@root, "canonical")
    @db_dir = File.join(@root, "db")
    @sources_path = File.join(@root, "sources.yml")
    write_sources(<<~YAML)
      alpha:
        adapter: TestAdapter
      beta:
        adapter: TestAdapter
      lexica:
        adapter: Nabu::Adapters::Lexica
    YAML
    write_canonical("alpha", "a.txt" => ILIAD)
    write_canonical("beta", "b.txt" => ODYSSEY)
    FileUtils.cp_r(Nabu::TestSupport.fixtures("lexica"), File.join(@canonical, "lexica"))
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  # -- stamps: full rebuild writes them ------------------------------------

  def test_full_rebuild_stamps_every_replayed_source
    full_rebuilder.run

    with_db do |db|
      # Per-source stamps; the __corpus-builders__ sentinel (P89-1) rides the
      # same table and has its own test below.
      stamps = db[:derivation_stamps].exclude(slug: sentinel_slugs).order(:slug).all
      assert_equal(%w[alpha beta lexica], stamps.map { |row| row[:slug] })
      stamps.each do |row|
        assert_match(/\A\h{64}\z/, row[:fingerprint])
        assert_equal Nabu::DerivationFingerprint.stamp_migration_level, row[:migration_level]
        refute_nil row[:stamped_at]
      end
    end
  end

  # P50-r1 (owner ruling D50-a): both rebuild flavors mirror the replay's
  # canonical identity onto the sources row — the last-INGEST record the
  # `nabu data build` stale-ingest guard reads (sync writes the same column).
  def test_replays_record_the_ingest_identity_on_the_sources_row
    full_rebuilder.run
    with_db do |db|
      db[:sources].order(:slug).all.each do |row|
        stamp = db[:derivation_stamps].first(slug: row[:slug])
        assert_equal stamp[:canonical_identity], row[:last_ingest_identity],
                     "#{row[:slug]}: sources.last_ingest_identity must equal the stamp's canonical identity"
      end
    end

    write_canonical("beta", "b.txt" => "Odyssey\nἄνδρα πολύτροπον\n")
    incremental_rebuilder.run
    with_db do |db|
      assert_equal Nabu::DerivationFingerprint.canonical_identity(File.join(@canonical, "beta")),
                   db[:sources].first(slug: "beta")[:last_ingest_identity],
                   "a dirty replay must re-record the identity it just derived from"
    end
  end

  # -- the sacred invariant ------------------------------------------------

  def test_incremental_skips_clean_sources_and_rederives_only_the_dirty_one
    full_rebuilder.run
    before_alpha = raw_rows(:passages, source: "alpha")
    before_lexica = raw_rows(:dictionary_entries)

    # Dirty ONE source: a changed byte in beta's canonical tree.
    write_canonical("beta", "b.txt" => "Odyssey\nἄνδρα πολύτροπον\n")

    result = incremental_rebuilder.run

    assert_equal %w[beta], result.outcomes.map(&:slug)
    assert_equal %w[alpha lexica], result.cleans.map(&:slug).sort
    # P42-4: a dirty replay shifted the distribution — planner stats refreshed.
    assert_equal "catalog + index", result.analyzed&.scope
    # Clean sources are untouched at ROW IDENTITY: ids, revisions, bytes.
    assert_equal before_alpha, raw_rows(:passages, source: "alpha")
    assert_equal before_lexica, raw_rows(:dictionary_entries)
    # The dirty source really re-derived.
    texts = raw_rows(:passages, source: "beta").map { |row| row[:text] }
    assert_includes texts, "ἄνδρα πολύτροπον"

    # And the final state ≡ a fresh full rebuild of the same tree.
    assert_incremental_state_equals_fresh_full_rebuild
  end

  # A loaded document whose file stops parsing (the rig raises ParseError
  # on an empty file): a fresh full rebuild never mints it, so the
  # incremental replay must take its passages out of the live set and the
  # index too — kept only as a withdrawn tombstone, reason "quarantined".
  # When the file parses again, the round trip lands back on the full
  # rebuild's state exactly.
  def test_incremental_withdraws_a_newly_quarantined_document_like_a_full_rebuild
    full_rebuilder.run
    good = File.read(File.join(@canonical, "beta", "b.txt"))

    write_canonical("beta", "b.txt" => "")
    result = incremental_rebuilder.run

    assert_equal %w[beta], result.outcomes.map(&:slug)
    report = result.outcomes.first.report
    assert_equal [1, 1, 1], [report.errored, report.withdrawn, report.parse_withdrawn]
    assert_equal [[true, Nabu::Store::Loader::QUARANTINED]], beta_withdrawal_state
    assert_includes result.warnings, result.outcomes.first
    assert(result.outcomes.first.warning_lines.any? { |line| line.start_with?("withdrew 1 held document(s)") },
           "the rebuild output names the withdrawn-by-parse count")
    assert_incremental_state_equals_fresh_full_rebuild(live: true)

    write_canonical("beta", "b.txt" => good)
    incremental_rebuilder.run

    assert_equal [[false, nil]], beta_withdrawal_state
    assert_incremental_state_equals_fresh_full_rebuild
  end

  # The rule-skip twin: a loaded document the adapter now declines by rule
  # is withdrawn ("skipped-by-rule") exactly as a full rebuild would not
  # mint it, and comes back when the rule lets it through.
  def test_incremental_withdraws_a_newly_rule_skipped_document_like_a_full_rebuild
    write_sources(<<~YAML)
      alpha:
        adapter: TestAdapter
      beta:
        adapter: RebuildIncrementalTest::RuleSkipAdapter
      lexica:
        adapter: Nabu::Adapters::Lexica
    YAML
    full_rebuilder.run
    good = File.read(File.join(@canonical, "beta", "b.txt"))

    write_canonical("beta", "b.txt" => "#{RuleSkipAdapter::SKIP_TITLE}\nἄνδρα\n")
    report = incremental_rebuilder.run.outcomes.first.report

    assert_equal [1, 1, 1], [report.skipped_by_rule, report.withdrawn, report.parse_withdrawn]
    assert_equal [[true, Nabu::Store::Loader::SKIPPED_BY_RULE]], beta_withdrawal_state
    assert_incremental_state_equals_fresh_full_rebuild(live: true)

    write_canonical("beta", "b.txt" => good)
    incremental_rebuilder.run

    assert_equal [[false, nil]], beta_withdrawal_state
    assert_incremental_state_equals_fresh_full_rebuild
  end

  # The dictionary loader's entry-grain breaker on the incremental path:
  # twelve held glossary entries whose file stops parsing exceed the limit
  # (max(10, 20% of 12) = 10) — every entry stays served, the line names
  # entries, and the source stays unstamped until the parse recovers.
  def test_incremental_dictionary_parse_breaker_keeps_entries_unstamped
    write_sources(<<~YAML)
      glossy:
        adapter: DictionaryTestAdapter
    YAML
    good = (1..12).map { |i| "g#{i}\tλόγος#{i}\tword #{i}\n" }.join
    write_canonical("glossy", "glossary.tsv" => good)
    full_rebuilder.run

    write_canonical("glossy", "glossary.tsv" => "#{good}malformed\n")
    outcome = incremental_rebuilder.run.outcomes.find { |o| o.slug == "glossy" }

    assert_equal [12, 0], outcome.report.to_h.values_at(:parse_held, :withdrawn)
    breaker = outcome.warning_lines.find { |line| line.start_with?("PARSE BREAKER") }
    assert_match(/PARSE BREAKER: 12 held entr\(ies\)/, breaker)
    assert_equal 12, raw_rows(:dictionary_entries).count { |row| !row[:withdrawn] }, "every held entry stays served"
    assert_equal [:dirty], incremental_rebuilder.plan.verdicts.select { |v| v.slug == "glossy" }.map(&:state),
                 "a tripped dictionary breaker leaves the source unstamped"

    write_canonical("glossy", "glossary.tsv" => good)
    incremental_rebuilder.run

    assert_equal [:clean], incremental_rebuilder.plan.verdicts.select { |v| v.slug == "glossy" }.map(&:state)
  end

  # The parse breaker on the incremental path: eleven of thirteen held beta
  # documents newly failing exceeds the limit (max(10, 20% of 13) = 10), so
  # NOTHING is withdrawn and the state deliberately differs from a full
  # rebuild until the operator decides. The source stays unstamped, so the
  # next incremental replays it and warns again. A fresh full rebuild holds
  # no rows, so the breaker never trips there.
  def test_incremental_parse_breaker_keeps_rows_unstamped_until_the_parse_recovers
    files = (1..12).to_h { |i| ["b#{i}.txt", "Odyssey #{i}\nστίχος #{i}\n"] }
    write_canonical("beta", files)
    full_rebuilder.run

    write_canonical("beta", files.keys.first(11).to_h { |name| [name, ""] })
    result = incremental_rebuilder.run

    outcome = result.outcomes.find { |o| o.slug == "beta" }
    assert_equal [11, 0, 0], outcome.report.to_h.values_at(:parse_held, :withdrawn, :parse_withdrawn)
    assert outcome.report.parse_breaker_tripped?
    breaker = outcome.warning_lines.find { |line| line.start_with?("PARSE BREAKER") }
    assert breaker, "the rebuild output names the tripped breaker"
    assert_includes breaker, "bin/nabu sync beta --parse-only --force"
    assert_equal 13, raw_rows(:documents, source: "beta").count { |row| !row[:withdrawn] },
                 "every held beta row stays served"
    refute_equal content_state(fresh_full_dir, live: true), content_state(@db_dir, live: true),
                 "under the breaker the incremental state deliberately differs from a full rebuild"
    assert_equal [:dirty], incremental_rebuilder.plan.verdicts.select { |v| v.slug == "beta" }.map(&:state),
                 "a tripped breaker leaves the source unstamped"
    fresh = Nabu::Rebuild.new(config: config(db_dir: fresh_full_dir), registry: registry).run
    refute(fresh.outcomes.any? { |o| o.report.parse_breaker_tripped? }, "inert on a fresh catalog")

    write_canonical("beta", files)
    incremental_rebuilder.run

    assert_incremental_state_equals_fresh_full_rebuild
  end

  def fresh_full_dir
    dir = File.join(@root, "db-fresh")
    FileUtils.rm_rf(dir)
    full_rebuilder(db_dir: dir).run
    dir
  end

  def beta_withdrawal_state
    raw_rows(:documents, source: "beta").map { |row| row.values_at(:withdrawn, :withdrawn_reason) }
  end

  # The dirty replay's run row stays open past its load: a kill in the
  # index refresh that follows leaves it running (loaded_at stamped) — and
  # a later run never retro-closes it: the dead run's row stays the record
  # of a dead run.
  def test_incremental_replay_row_closes_only_at_run_end
    full_rebuilder.run
    write_canonical("beta", "b.txt" => "Odyssey\nἄνδρα πολύτροπον\n")

    original = Nabu::Store::Indexer.method(:refresh_source!)
    Nabu::Store::Indexer.define_singleton_method(:refresh_source!) { |*, **| raise Interrupt }
    begin
      assert_raises(Interrupt) { incremental_rebuilder.run }
    ensure
      Nabu::Store::Indexer.define_singleton_method(:refresh_source!, original)
    end
    killed = with_ledger { |ledger| ledger[:runs].where(source_slug: "beta").order(:id).last }
    assert_equal "running", killed[:status], "a run killed in its index stage never reads succeeded"
    refute_nil killed[:loaded_at]
    assert_nil killed[:finished_at]
    assert_nil killed[:lanes_at], "a killed run never claims its lanes ran"

    write_canonical("alpha", "a.txt" => "Iliad\nμῆνιν ἄειδε θεά\n")
    incremental_rebuilder.run
    rows = with_ledger { |ledger| ledger[:runs].where(kind: "rebuild").order(:id).all }
    assert_equal "running", rows.find { |row| row[:id] == killed[:id] }[:status]
    assert_equal "succeeded", rows.last[:status], "the healthy run's row closes at its end"
    assert_equal "alpha", rows.last[:source_slug]
    refute_nil rows.last[:lanes_at], "the corpus lane stages ran: the replay row carries the lanes-ran marker"
  end

  def test_incremental_with_nothing_dirty_is_a_no_op_on_rows_and_index
    full_rebuilder.run
    before_passages = raw_rows(:passages)
    before_fts = fts_snapshot

    result = incremental_rebuilder.run

    assert_empty result.outcomes
    assert_equal %w[alpha beta lexica], result.cleans.map(&:slug).sort
    assert_equal before_passages, raw_rows(:passages)
    assert_equal before_fts, fts_snapshot
    assert_nil result.axes, "corpus-wide builders must not run when nothing is dirty"
    assert_nil result.facets
    assert_nil result.analyzed, "a clean-swept run touched no rows — no ANALYZE (P42-4)"
  end

  def test_a_missing_stamp_means_dirty
    full_rebuilder.run
    with_db(write: true) { |db| db[:derivation_stamps].where(slug: "beta").delete }

    result = incremental_rebuilder.run

    assert_equal %w[beta], result.outcomes.map(&:slug)
    assert_equal %w[alpha lexica], result.cleans.map(&:slug).sort
    with_db do |db|
      assert_equal 3, db[:derivation_stamps].exclude(slug: sentinel_slugs).count,
                   "the re-derive re-stamps"
    end
  end

  def test_a_fold_wiring_change_dirties_every_source
    # normalize.rb is the global fold wiring — it stays corpus-wide (P39-1).
    full_rebuilder.run

    result = with_changed_fold_file("normalize.rb") { incremental_rebuilder.run }

    assert_equal %w[alpha beta lexica], result.outcomes.map(&:slug).sort
    assert_empty result.cleans
  end

  # -- fold-digest granularity (P39-1) -------------------------------------

  def test_a_jpn_fold_module_change_dirties_only_jpn_sources
    add_jpn_source
    full_rebuilder.run

    result = with_changed_fold_file("jpn.rb") { incremental_rebuilder.run }

    assert_equal %w[gamma], result.outcomes.map(&:slug)
    assert_equal %w[alpha beta lexica], result.cleans.map(&:slug).sort
  end

  def test_a_hani_fold_module_change_dirties_jpn_sources_too
    # jpn composes THROUGH hani (the generated table bakes Hani.fold in), so
    # a hani change dirties the jpn source; grc/lat sources stay clean.
    add_jpn_source
    full_rebuilder.run

    result = with_changed_fold_file("hani.rb") { incremental_rebuilder.run }

    assert_equal %w[gamma], result.outcomes.map(&:slug)
    assert_equal %w[alpha beta lexica], result.cleans.map(&:slug).sort
  end

  def test_a_dirty_fold_verdict_names_the_changed_module
    add_jpn_source
    full_rebuilder.run

    plan = with_changed_fold_file("jpn.rb") { incremental_rebuilder.plan }

    verdicts = plan.verdicts.to_h { |v| [v.slug, [v.state, v.reason]] }
    assert_equal [:dirty, "fold(jpn.rb)"], verdicts.fetch("gamma")
    assert_equal [:clean, nil], verdicts.fetch("alpha")
  end

  # A verdict carries EVERY drifted component (additively: +reason+ stays
  # the first blame) — parser drift behind a canonical move is named too.
  def test_a_dirty_verdict_names_every_drifted_component
    full_rebuilder.run
    with_db(write: true) do |db|
      db[:derivation_stamps].where(slug: "beta").update(parser_digest: "0" * 64, fingerprint: "0" * 64)
    end
    write_canonical("beta", "b.txt" => THEOGONY)

    verdict = incremental_rebuilder.plan.verdicts.find { |v| v.slug == "beta" }
    assert_equal :dirty, verdict.state
    assert_equal :canonical, verdict.reason
    assert_equal %i[canonical parser], verdict.reasons
    assert_equal "canonical + parser", verdict.drift_label
    clean = incremental_rebuilder.plan.verdicts.find { |v| v.slug == "alpha" }
    assert_empty clean.reasons
  end

  # -- P89-1 (owner ruling, option c): the corpus-builder carve-out --------

  def test_full_rebuild_mints_the_builders_sentinel
    full_rebuilder.run

    with_db do |db|
      row = db[:derivation_stamps].first(slug: builders_slug)
      refute_nil row, "the full rebuild must mint the __corpus-builders__ sentinel"
      assert_equal Nabu::DerivationFingerprint.builders_digest, row[:fingerprint]
    end
  end

  def test_a_builder_file_change_reruns_corpus_builders_without_dirtying_sources
    # The artifact-script replay hole (fixed 2026-10-13): corpus_builders
    # drops every axis row through the timeline rebuild and must re-derive
    # this lane too, not leave it for the next full rebuild.
    FileUtils.mkdir_p(File.join(@root, "config"))
    File.write(File.join(@root, "config", "artifact_scripts.yml"), <<~YAML)
      sources:
        alpha:
          grc:
            script: grek
    YAML
    full_rebuilder.run
    before_passages = raw_rows(:passages)
    with_db do |db|
      refute db[:document_axes].where(axis_source: "artifact-script").empty?,
             "the full rebuild mints the artifact-script lane"
    end
    with_db(write: true) { |db| db[:language_mix].delete } # proves the re-run re-mints it
    with_db(write: true) { |db| db[:document_axes].where(axis_source: "artifact-script").delete }

    result = with_changed_builder_file("metadata_dates.rb") { incremental_rebuilder.run }

    assert_empty result.outcomes, "a builder-only edit must not replay any source (owner ruling)"
    assert_equal %w[alpha beta lexica], result.cleans.map(&:slug).sort
    refute_nil result.axes, "the covering mechanism: builders re-run on their own digest drift"
    refute_nil result.facets
    assert_equal before_passages, raw_rows(:passages), "no source row may move"
    with_db { |db| refute db[:language_mix].empty?, "the lemma rollups ride the builders' re-run (P121-2)" }
    with_db do |db|
      refute db[:document_axes].where(axis_source: "artifact-script").empty?,
             "the artifact-script lane rides the builders' re-run (the replay-hole fix)"
    end

    # The sentinel re-minted at the drifted digest: a second run inside the
    # same diversion is fully clean, builders included.
    second = with_changed_builder_file("metadata_dates.rb") { incremental_rebuilder.run }
    assert_empty second.outcomes
    assert_nil second.axes, "builders must not re-run once their digest is stamped"
  end

  # The 2026-11-12 lect-stats drift class, rebuild flavor: a builders-only
  # re-run (clean sources, unchanged journal) re-projects document_facets
  # through FacetBuilder but skips LectFacets — so the facet builder must
  # leave the lect rows alone, or the lect axis goes dark corpus-wide while
  # lect_stats keeps claiming staged documents.
  def test_a_builders_only_rerun_keeps_the_lect_axis
    FileUtils.cp_r(Nabu::TestSupport.fixtures("nabu-lects"), File.join(@canonical, "nabu-lects"))
    Nabu::LectRulings.append!(config.lect_rulings_path,
                              urn: "urn:nabu:test_adapter:a", code: "grc", lect_id: "grc:koi")
    full_rebuilder.run
    before = with_db { |db| db[:document_facets].where(facet: "lect").select_map(%i[document_id value]) }
    refute_empty before, "the rig stages one document (the ruling)"

    result = with_changed_builder_file("metadata_dates.rb") { incremental_rebuilder.run }

    assert_empty result.outcomes
    refute_nil result.facets, "the facet builders re-ran"
    with_db do |db|
      assert_equal before, db[:document_facets].where(facet: "lect").select_map(%i[document_id value]),
                   "a builders-only re-run must keep the lect axis"
      facet = db[:document_facets].where(facet: "lect").group_and_count(:value).to_hash(:value, :count)
      assert_equal facet, db[:lect_stats].where(kind: "lect").to_hash(:key, :documents)
    end
  end

  def test_dry_run_reports_builders_drift
    full_rebuilder.run

    plan = with_changed_builder_file("metadata_dates.rb") { incremental_rebuilder.plan }

    assert plan.builders_dirty, "the dry run must announce the builders re-run honestly"
    assert(plan.verdicts.all? { |v| v.state == :clean }, "no source verdict may dirty")
    refute incremental_rebuilder.plan.builders_dirty, "clean when the digest matches the sentinel"
  end

  # -- P112-4: the fulltext-index carve-out ---------------------------

  def test_full_rebuild_mints_the_index_sentinel
    full_rebuilder.run

    with_db do |db|
      row = db[:derivation_stamps].first(slug: index_slug)

      refute_nil row, "the full rebuild must mint the __fulltext-index__ sentinel"
      assert_equal Nabu::DerivationFingerprint.index_core_digest, row[:fingerprint]
    end
  end

  def test_an_index_file_change_rederives_the_index_without_dirtying_sources
    full_rebuilder.run
    before_passages = raw_rows(:passages)
    before_fts = fts_snapshot

    result = with_changed_index_file("indexer.rb") { incremental_rebuilder.run }

    assert_empty result.outcomes, "an index-only edit must not replay any source (the P111 lesson)"
    assert_equal %w[alpha beta lexica], result.cleans.map(&:slug).sort
    refute_nil result.indexed, "the covering mechanism: the index re-derives on its own digest drift"
    assert_equal before_passages, raw_rows(:passages), "no catalog row may move"
    assert_equal before_fts, fts_snapshot, "an unchanged catalog re-derives an identical index"

    # The sentinel re-minted at the drifted digest: a second run inside the
    # same diversion is fully clean, index included.
    second = with_changed_index_file("indexer.rb") { incremental_rebuilder.run }

    assert_empty second.outcomes
    assert_nil second.indexed, "the index must not re-derive once its digest is stamped"
  end

  def test_a_missing_index_sentinel_self_heals
    full_rebuilder.run
    with_db(write: true) { |db| db[:derivation_stamps].where(slug: index_slug).delete }

    result = incremental_rebuilder.run

    assert_empty result.outcomes
    refute_nil result.indexed, "an absent sentinel reads dirty — one index rebuild, then stamped"
    with_db { |db| refute_nil db[:derivation_stamps].first(slug: index_slug) }
  end

  def test_dry_run_reports_index_drift
    full_rebuilder.run

    plan = with_changed_index_file("indexer.rb") { incremental_rebuilder.plan }

    assert plan.index_dirty, "the dry run must announce the index re-derivation honestly"
    assert(plan.verdicts.all? { |v| v.state == :clean }, "no source verdict may dirty")
    refute incremental_rebuilder.plan.index_dirty, "clean when the digest matches the sentinel"
  end

  def index_slug = Nabu::Store::DerivationStamp::INDEX_SLUG

  def with_changed_index_file(basename)
    singleton = Nabu::DerivationFingerprint.singleton_class
    original = Nabu::DerivationFingerprint.method(:index_file_digest)
    singleton.define_method(:index_file_digest) do |path|
      File.basename(path) == basename ? "changed-#{basename}" : original.call(path)
    end
    yield
  ensure
    singleton.define_method(:index_file_digest, original)
  end

  # -- P89-1 (owner ruling, option b): the --trust-derivations bridge ------

  def test_trust_derivations_restamps_shared_core_drift_without_replay
    full_rebuilder.run
    before_passages = raw_rows(:passages)
    before_fts = fts_snapshot
    derived = with_db { |db| db[:derivation_stamps].to_hash(:slug, :stamped_at) }

    result = with_changed_shared_core do
      incremental_rebuilder(trust_derivations: true, code_voucher: voucher(true)).run
    end

    assert_empty result.outcomes, "trust must not replay a shared-core-only drift"
    assert_equal %w[alpha beta lexica], result.trusted.map(&:slug).sort
    assert_equal before_passages, raw_rows(:passages), "trust must not touch a row"
    assert_equal before_fts, fts_snapshot, "trust must not touch the index"
    stamped = with_db { |db| db[:derivation_stamps].to_hash(:slug, :stamped_at) }
    %w[alpha beta lexica].each do |slug|
      assert_equal derived.fetch(slug), stamped.fetch(slug),
                   "a trusted re-stamp is no replay: #{slug}'s stamped_at stays"
    end

    # The re-minted stamps hold: a PLAIN incremental inside the same
    # diversion sweeps clean — the ~16 h wall is paid off in stamps alone.
    followup = with_changed_shared_core { incremental_rebuilder.run }
    assert_empty followup.outcomes
    assert_equal %w[alpha beta lexica], followup.cleans.map(&:slug).sort
  end

  def test_trusted_sources_leave_a_durable_stage_line_as_they_happen
    # Owner feedback 2026-08-30: the 142-source trust sweep was invisible
    # in the transcript — only the end summary carried it. Each trust now
    # opens a stage (which the reporter closes durably at the next one).
    full_rebuilder.run
    labels = []
    probe = Nabu::ProgressReporter.new(on_stage: ->(label, _eta) { labels << label })

    with_changed_shared_core do
      incremental_rebuilder(trust_derivations: true, code_voucher: voucher(true)).run(progress: probe)
    end

    %w[alpha beta lexica].each do |slug|
      assert(labels.any? { |l| l.include?(slug) && l.include?("trusted") },
             "#{slug}'s trust must announce as a stage; saw: #{labels.inspect}")
    end
  end

  # -- the pre-replay announcements (owner UX rule 2026-10-07) ------------
  # The warm pass and the verdict sweep (a non-git tree is sha256-hashed
  # file by file — ndl-kotenseki alone is 1.1 GB) ran in total silence for
  # minutes. Each now speaks through the progress seam, the sweep carries
  # its ledger ETA, and a closing tally names the job's size.

  def test_run_announces_warm_per_source_verdicts_and_the_tally_in_order
    full_rebuilder.run
    write_canonical("beta", "b.txt" => "Odyssey\nἄνδρα πολύτροπον\n")
    events = []

    result = incremental_rebuilder.run(progress: spy(events))

    assert_equal [:stage, "pinning code identities (3 sources)"], events[0].first(2)
    assert_equal [:note, "verdict sweep: fingerprinting 3 canonical trees — first run — no estimate"],
                 events[1]
    assert_equal(["verdict alpha (1/3)", "verdict beta (2/3)", "verdict lexica (3/3)"],
                 events[2, 3].map { |event| event[1] })
    assert(events[2, 3].all? { |event| event.first == :stage })
    assert_equal :note, events[5].first
    # Fresh fixture files sit inside the racy window, so the memo counts
    # vary with the clock — the shape is pinned here, exact counts below.
    assert_match(/\Averdicts: 2 clean · 1 dirty · 0 skipped \(\d+s\) · #{MEMO_ANY_TREES}\z/,
                 events[5][1])
    assert_equal [:stage, "beta"], events[6].first(2), "the replay stages follow the tally"
    # The verdicts themselves are untouched by the announcing.
    assert_equal %w[beta], result.outcomes.map(&:slug)
    assert_equal %w[alpha lexica], result.cleans.map(&:slug).sort
  end

  def test_an_incremental_run_records_its_run_row_and_narrows_the_plan_to_the_dirty_set
    full_rebuilder.run
    write_canonical("beta", "b.txt" => THEOGONY)
    incremental_rebuilder.run

    row = with_ledger { |ledger| ledger[Nabu::Store::RebuildRuns::TABLE].order(:id).last }
    assert_equal "incremental", row[:mode]
    refute_nil row[:completed_at]
    assert_includes JSON.parse(row[:planned_stages]), "replay:beta"
    refute_includes JSON.parse(row[:planned_stages]), "replay:alpha", "a clean source is not planned work"
  end

  def test_an_incremental_dry_run_records_no_run_row
    full_rebuilder.run
    before = with_ledger { |ledger| ledger[Nabu::Store::RebuildRuns::TABLE].count }
    incremental_rebuilder.plan
    after = with_ledger { |ledger| ledger[Nabu::Store::RebuildRuns::TABLE].count }
    assert_equal before, after
  end

  def test_the_sweep_records_its_wall_time_and_the_next_run_speaks_the_estimate
    full_rebuilder.run
    incremental_rebuilder.run

    row = with_ledger do |ledger|
      Nabu::Store::StageTimings.last(ledger, kind: "rebuild", scope: "corpus", stage: "verdict_sweep")
    end
    refute_nil row, "the sweep's wall time lands in the ledger's stage_timings"
    assert_equal 3, row[:rows], "the denominator is the trees fingerprinted"
    assert_operator row[:seconds], :>=, 0

    events = []
    incremental_rebuilder.run(progress: spy(events))
    sweep = events.find { |event| event.first == :note && event[1].start_with?("verdict sweep") }
    assert_match(/\Averdict sweep: fingerprinting 3 canonical trees — ~\d+s \(last run \d+s over 3 rows\)\z/,
                 sweep[1])
  end

  # -- the stage ledger: every timed stage of a run (kind "incremental") ---

  def test_a_dirty_run_records_every_stage_it_ran
    full_rebuilder.run
    write_canonical("beta", "b.txt" => THEOGONY)
    result = incremental_rebuilder.run

    rows = incremental_rows
    corpus = %w[code_identities enrichments place_index person_index stats honkoku_ndl_catalog timeline
                silver_dates silver_meter place_apply artifact_scripts facets kind_axis passage_facets
                entity_index loan_index entry_facets hiero_postings sign_concordances han_keys lect_journal lect_facets
                dictionary_stats derge_titles aes_titles works lemma_rollups century_words passage_strata century_terms
                sign_search tier_runs findspot_texts source_words
                links analyze
                lects_checkpoint]
    assert_equal corpus.sort, rows.select { |row| row[:scope] == "corpus" }.map { |row| row[:stage] }.sort
    report = result.outcomes.first.report
    assert_equal 1, report.added + report.updated, "beta's one document revised"
    assert_equal({ %w[beta replay] => report.added + report.updated, %w[beta index_refresh] => result.indexed },
                 rows.reject { |row| row[:scope] == "corpus" }.to_h { |row| [[row[:scope], row[:stage]], row[:rows]] },
                 "per-source stages only for the dirty source: its replayed documents, its slice's members")
    assert_equal 3, rows.find { |row| row[:stage] == "code_identities" }[:rows], "the sources pinned"
    assert(rows.all? { |row| row[:seconds] >= 0 })
    with_ledger do |ledger|
      refute Nabu::Store::StageTimings.last(ledger, kind: "rebuild", scope: "beta", stage: "replay"),
             "an incremental never writes the full rebuild's reference rows"
    end
  end

  def test_a_clean_run_records_only_the_stages_a_clean_run_pays
    full_rebuilder.run
    incremental_rebuilder.run

    assert_equal %w[code_identities enrichments lect_journal lects_checkpoint person_index place_index],
                 incremental_rows.map { |row| row[:stage] }.sort,
                 "no replay, no builders, no index work: a skip records no near-zero row"
  end

  def test_an_index_core_rederivation_records_the_whole_index_with_its_passage_count
    full_rebuilder.run
    result = with_changed_index_file("indexer.rb") { incremental_rebuilder.run }

    row = incremental_rows.find { |found| found[:stage] == "fulltext_index" }
    refute_nil row
    assert_equal result.indexed, row[:rows]
  end

  def test_a_stage_reconcile_records_only_when_a_stage_rederived
    full_rebuilder.run
    ft = Nabu::Store.connect_fulltext(config.fulltext_path)
    ft[:stage_stamps].where(stage: "clarify").update(version: "v0-stale")
    ft.disconnect
    incremental_rebuilder.run

    assert_equal(["stage_reconcile"], incremental_rows.map { |row| row[:stage] } & %w[stage_reconcile])
    incremental_rebuilder.run
    assert_empty incremental_rows.map { |row| row[:stage] } & %w[stage_reconcile],
                 "nothing stale: the reconcile is a stamp read, never a near-zero row"
  end

  def test_a_rebuilt_cjk_lane_records_its_passage_count
    write_sources(<<~YAML)
      alpha:
        adapter: TestAdapter
        cjk_index: true
      beta:
        adapter: TestAdapter
    YAML
    write_canonical("alpha", "a.txt" => "Alpha\n六龍御天\n")
    full_rebuilder.run
    write_canonical("alpha", "a.txt" => "Alpha\n六龍御天\n飛龍在天\n")
    incremental_rebuilder.run

    row = incremental_rows.find { |found| found[:stage] == "cjk_lane" }
    assert_equal 2, row&.dig(:rows), "the flagged replay rebuilt the lane: rows = passages indexed"
  end

  # Recording only: the same dirty run with the recorder silenced lands
  # the same catalog + index and the same result.
  def test_the_recorder_leaves_the_run_unchanged
    other_dir = File.join(@root, "db-twin")
    full_rebuilder.run
    full_rebuilder(db_dir: other_dir).run
    write_canonical("beta", "b.txt" => THEOGONY)

    silent = silencing_stage_timings { incremental_rebuilder(db_dir: other_dir).run }
    recorded = incremental_rebuilder.run

    summary = ->(result) { [result.outcomes.map(&:slug), result.cleans.map(&:slug), result.indexed] }
    assert_equal summary.call(silent), summary.call(recorded)
    assert_equal content_state(other_dir), content_state(@db_dir)
  end

  def test_unreplayable_sources_count_as_skipped_and_are_not_fingerprinted
    write_sources(<<~YAML)
      alpha:
        adapter: TestAdapter
      beta:
        adapter: TestAdapter
      lexica:
        adapter: Nabu::Adapters::Lexica
      ghost:
        adapter: TestAdapter
    YAML
    full_rebuilder.run
    events = []

    incremental_rebuilder.run(progress: spy(events))

    labels = events.map { |event| event[1] }
    assert_includes labels, "pinning code identities (4 sources)"
    refute(labels.any? { |label| label.include?("ghost") }, "an absent tree has nothing to fingerprint")
    assert(labels.any? { |label| label.match?(/\Averdicts: 3 clean · 0 dirty · 1 skipped \(\d+s\) · memo: /) })
  end

  def test_dry_run_plan_announces_the_same_sweep_and_records_nothing
    full_rebuilder.run
    write_canonical("beta", "b.txt" => "Odyssey\nἄνδρα πολύτροπον\n")
    events = []

    plan = incremental_rebuilder.plan(progress: spy(events))

    assert_equal [:stage, "pinning code identities (3 sources)"], events[0].first(2)
    assert_match(/\Averdict sweep: fingerprinting 3 canonical trees — /, events[1][1])
    assert_equal(["verdict alpha (1/3)", "verdict beta (2/3)", "verdict lexica (3/3)"],
                 events[2, 3].map { |event| event[1] })
    assert_match(/\Averdicts: 2 clean · 1 dirty · 0 skipped \(\d+s\) · #{MEMO_ANY_TREES}\z/,
                 events[5][1])
    assert_equal 6, events.size
    assert_equal({ "alpha" => :clean, "beta" => :dirty, "lexica" => :clean },
                 plan.verdicts.to_h { |verdict| [verdict.slug, verdict.state] })
    row = with_ledger do |ledger|
      Nabu::Store::StageTimings.last(ledger, kind: "rebuild", scope: "corpus", stage: "verdict_sweep")
    end
    assert_nil row, "a dry run reads the ETA but never records a timing"
  end

  # -- the plain-tree identity memo (CanonicalIdentityCache) ---------------
  # The sweep re-hashed every byte of every non-git tree on every run. The
  # memo must change the COST only: verdicts cold ≡ verdicts warm, and a
  # same-size edit with its mtime restored still reads dirty.

  def test_verdicts_are_identical_with_the_memo_cold_and_warm
    past_the_racy_window do
      full_rebuilder.run
      assert_equal 3, identity_memo_trees.size, "the full rebuild (refresh mode) warms the memo"

      warm = plan_states
      File.delete(identity_memo_path)
      cold = plan_states
      assert_equal({ "alpha" => :clean, "beta" => :clean, "lexica" => :clean }, warm)
      assert_equal cold, warm

      # The hazard edit: same size, in place, mtime restored — only ctime moves.
      file = File.join(@canonical, "beta", "b.txt")
      mtime = File.stat(file).mtime
      File.open(file, "r+") { |io| io.write("X") }
      File.utime(mtime, mtime, file)
      warm = plan_states
      File.delete(identity_memo_path)
      cold = plan_states
      assert_equal({ "alpha" => :clean, "beta" => :dirty, "lexica" => :clean }, warm)
      assert_equal cold, warm

      result = incremental_rebuilder.run
      assert_equal %w[beta], result.outcomes.map(&:slug)
      assert_incremental_state_equals_fresh_full_rebuild
    end
  end

  def test_a_warm_sweep_hashes_no_plain_tree_and_still_announces_its_eta
    past_the_racy_window do
      full_rebuilder.run
      incremental_rebuilder.run # records the sweep's first timing

      events = []
      hashed = counting_content_hashes { incremental_rebuilder.run(progress: spy(events)) }

      assert_equal 0, hashed, "every untouched plain tree answers from the memo"
      header = events.find { |event| event.first == :note && event[1].start_with?("verdict sweep") }
      assert_match(/\Averdict sweep: fingerprinting 3 canonical trees — ~\d+s \(last run \d+s over 3 rows\)\z/,
                   header[1])
      tally = events.find { |event| event.first == :note && event[1].start_with?("verdicts: ") }
      all_hit = /memo: trees 3 hit 0 miss, repos 0 hit 0 miss/
      assert_match(/\Averdicts: 3 clean · 0 dirty · 0 skipped \(\d+s\) · #{all_hit}\z/,
                   tally[1], "a warm sweep says the memo answered every tree")
      rows = with_ledger do |ledger|
        ledger[:stage_timings].where(kind: "rebuild", scope: "corpus", stage: "verdict_sweep").count
      end
      assert_equal 2, rows, "each real sweep records its (now cheaper) wall time for the next ETA"

      write_canonical("beta", "b.txt" => "Odyssey\nἄνδρα πολύτροπον\n")
      hashed = counting_content_hashes { incremental_rebuilder.plan }
      assert_equal 1, hashed, "only the drifted tree is re-hashed"
    end
  end

  # -- the git-repo identity memo (GitIdentityCache) -----------------------
  # kanripo's 5,162 embedded repos paid `git status` + `rev-parse` each on
  # every sweep. The memo must change the COST only: verdicts cold ≡ warm
  # across the git drift matrix, and a warm sweep pays no git call.

  def test_git_tree_verdicts_are_identical_with_the_repo_memo_cold_and_warm
    alpha = File.join(@canonical, "alpha")
    git_init(alpha)
    past_the_racy_window do
      full_rebuilder.run
      assert_equal 1, JSON.parse(File.read(repo_memo_path)).fetch("repos").size,
                   "the full rebuild (refresh mode) warms the repo memo"

      events = []
      calls = counting_git_calls { incremental_rebuilder.plan(progress: spy(events)) }
      assert_equal 0, calls, "an untouched repo answers without a single git call"
      tally = events.find { |event| event.first == :note && event[1].start_with?("verdicts: ") }
      assert_match(/ · memo: trees 2 hit 0 miss, repos 1 hit 0 miss\z/, tally[1])

      assert_cold_equals_warm("alpha" => :clean)
    end

    # The drift matrix: each step is old news to a clock past the window.
    File.write(File.join(alpha, "a.txt"), "Iliad\ntampered\nἄειδε\n") # a dirty tracked file
    past_the_racy_window { assert_cold_equals_warm("alpha" => :dirty) }

    git(alpha, "checkout", "--quiet", "--", "a.txt")
    File.write(File.join(alpha, "stray.txt"), "untracked\nline\n") # an untracked file
    past_the_racy_window { assert_cold_equals_warm("alpha" => :dirty) }

    File.delete(File.join(alpha, "stray.txt"))
    FileUtils.touch(File.join(alpha, ".git", "index")) # an index touch: same bytes, same verdict
    past_the_racy_window { assert_cold_equals_warm("alpha" => :clean) }

    File.write(File.join(alpha, "a.txt"), "Iliad\nrevised upstream\nἄειδε\n") # a new commit
    git(alpha, "add", ".")
    git(alpha, "-c", "user.email=test@nabu", "-c", "user.name=test", "commit", "--quiet", "-m", "revise")
    past_the_racy_window do
      assert_cold_equals_warm("alpha" => :dirty)
      result = incremental_rebuilder.run
      assert_equal %w[alpha], result.outcomes.map(&:slug)
      assert_incremental_state_equals_fresh_full_rebuild
    end
  end

  def test_bare_api_callers_stay_silent_and_unbroken
    full_rebuilder.run
    write_canonical("beta", "b.txt" => "Odyssey\nἄνδρα πολύτροπον\n")

    assert_equal %w[beta], incremental_rebuilder.run.outcomes.map(&:slug)
    full_rebuilder.run
    write_canonical("beta", "b.txt" => "Odyssey\nchanged again\n")
    assert_equal [:dirty], incremental_rebuilder.plan.verdicts.select { |v| v.slug == "beta" }.map(&:state)
    # A reporter without the note callable (every pre-existing caller) is a no-op.
    Nabu::ProgressReporter.new.note("anything")
    stages = []
    incremental_rebuilder.plan(progress: Nabu::ProgressReporter.new(on_stage: ->(label, _eta) { stages << label }))
    assert_includes stages, "verdict beta (2/3)"
  end

  # The sweep runs BEFORE any replay, but one replay can write another
  # source's tree: a dictionary's language-notes accretion lands in the
  # local-language shelf (the sanctioned P19-1 exception). That shelf must
  # be re-verified after the replays, exactly as the old interleaved loop
  # fingerprinted it — never a stale sweep-time verdict.
  def test_a_shelf_written_by_an_earlier_replay_is_reverified_before_its_turn
    write_sources(<<~YAML)
      liv:
        adapter: Nabu::Adapters::Liv
      local-language:
        adapter: Nabu::Adapters::LocalLanguage
    YAML
    FileUtils.cp_r(Nabu::TestSupport.fixtures("liv"), File.join(@canonical, "liv"))
    full_rebuilder.run
    shelf = File.join(config.shelves_dir, "local-language", "ine-pro.md")
    accreted = File.read(shelf)
    # The owner strips the witness section; a run stamps the shelf as edited.
    File.write(shelf, accreted.sub(/^## .*witness:liv.*\z/m, ""))
    refute_equal accreted, File.read(shelf), "precondition: the edit removed the accreted section"
    assert_equal %w[local-language], incremental_rebuilder.run.outcomes.map(&:slug)

    # Dirty liv: its replay re-accretes the section into the shelf mid-run.
    write_canonical("liv", "touch.txt" => "dirty\n")
    result = incremental_rebuilder.run

    assert_equal accreted, File.read(shelf), "precondition: the replay re-accreted the section"
    assert_equal %w[liv local-language], result.outcomes.map(&:slug),
                 "the shelf a replay just wrote must replay in the same run"
  end

  def test_trust_derivations_replays_when_the_voucher_cannot_vouch
    # The tshet-uinh shape: the source's OWN parser files changed after the
    # stamp — trust must fall through to an honest replay, never a re-stamp.
    full_rebuilder.run

    result = with_changed_shared_core do
      incremental_rebuilder(trust_derivations: true, code_voucher: voucher(false)).run
    end

    assert_equal %w[alpha beta lexica], result.outcomes.map(&:slug).sort
    assert_empty result.trusted
  end

  def test_trust_vouches_against_the_eldest_stamp_never_each_stamps_own_time
    # The lying-stamp hazard (the 2026-08-29 tshet-uinh specimen): a long
    # run stamps late from disk bytes while its rows come from code loaded
    # at start. The voucher must therefore be asked about the ELDEST stamp
    # (≈ run start), not the trusted source's own stamped_at.
    full_rebuilder.run
    eldest = Time.now - 86_400
    with_db(write: true) do |db|
      db[:derivation_stamps].where(slug: "alpha").update(stamped_at: eldest)
    end

    asked = []
    probe = Object.new.tap do |stub|
      stub.define_singleton_method(:vouches?) do |since:, **|
        asked << since
        true
      end
    end
    with_changed_shared_core do
      incremental_rebuilder(trust_derivations: true, code_voucher: probe).run
    end

    refute_empty asked
    asked.each do |since|
      assert_in_delta eldest.to_f, Time.parse(since.to_s).to_f, 1.0,
                      "every vouch must use the eldest stamp as its horizon"
    end
  end

  def test_trust_derivations_never_trusts_canonical_or_fold_drift
    add_jpn_source
    full_rebuilder.run
    write_canonical("beta", "b.txt" => "Odyssey\nἄνδρα πολύτροπον\n")

    result = with_changed_fold_file("jpn.rb") do
      incremental_rebuilder(trust_derivations: true, code_voucher: voucher(true)).run
    end

    assert_equal %w[beta gamma], result.outcomes.map(&:slug).sort,
                 "canonical drift (beta) and fold drift (gamma) are real data changes — always replayed"
    assert_empty result.trusted
    assert_equal %w[alpha lexica], result.cleans.map(&:slug).sort
  end

  def test_a_schema_behind_catalog_refuses_incremental_loudly
    full_rebuilder.run
    with_db(write: true) { |db| db[:schema_info].update(version: row_shaping_gap) }

    error = assert_raises(Nabu::Error) { incremental_rebuilder.run }
    assert_match(/full rebuild/, error.message)
  end

  # A migration that only adds builder tables is applied by the
  # incremental run itself; no source stamp moves and nothing replays.
  def test_a_pending_builder_table_migration_is_applied_without_a_replay
    full_rebuilder.run
    with_db(write: true) do |db|
      require "sequel/extensions/migration"
      Sequel::Migrator.run(db, Nabu::Store::MIGRATIONS_DIR, target: 82, allow_missing_migration_files: true)
      refute db.table_exists?(:source_words)
    end
    assert_nil incremental_rebuilder.plan.refusal

    result = incremental_rebuilder.run

    assert_empty result.outcomes, "a builder-table migration replays no source"
    assert_equal %w[alpha beta lexica], result.cleans.map(&:slug).sort
    with_db do |db|
      assert db.table_exists?(:source_words)
      assert_equal latest_migration, db[:schema_info].get(:version)
    end
  end

  def test_no_catalog_refuses_incremental
    error = assert_raises(Nabu::Error) { incremental_rebuilder.run }
    assert_match(/full rebuild/, error.message)
  end

  def test_orphan_rows_for_an_unreplayable_source_refuse_incremental
    full_rebuilder.run
    # The owner deletes a canonical tree: a full rebuild would drop its rows,
    # so an incremental one must refuse rather than silently diverge.
    FileUtils.remove_entry(File.join(@canonical, "beta"))

    error = assert_raises(Nabu::Error) { incremental_rebuilder.run }
    assert_match(/beta/, error.message)
    assert_match(/full rebuild/, error.message)
  end

  # A source enabled and attempted but never fetched leaves a sources row and
  # holds nothing: a full rebuild has nothing of it to drop, so it must not
  # block the incremental — the sweep sizes the rest and names it skipped.
  def test_a_source_row_holding_nothing_does_not_refuse_incremental
    write_sources(<<~YAML)
      alpha:
        adapter: TestAdapter
      beta:
        adapter: TestAdapter
      lexica:
        adapter: Nabu::Adapters::Lexica
      ghost:
        adapter: TestAdapter
    YAML
    full_rebuilder.run
    with_db(write: true) do |db|
      db[:sources].insert(slug: "ghost", name: "Ghost", adapter_class: "TestAdapter", license_class: "open")
    end

    plan = incremental_rebuilder.plan

    assert_nil plan.refusal
    verdicts = plan.verdicts.to_h { |v| [v.slug, [v.state, v.reason]] }
    assert_equal %i[skip no_canonical], verdicts.fetch("ghost")
    assert_equal [:clean, nil], verdicts.fetch("alpha")
  end

  def test_a_source_row_holding_withdrawn_documents_still_refuses_incremental
    full_rebuilder.run
    with_db(write: true) { |db| db[:documents].update(withdrawn: true) }
    FileUtils.remove_entry(File.join(@canonical, "beta"))

    assert_match(/beta/, incremental_rebuilder.plan.refusal)
  end

  # -- dry run -------------------------------------------------------------

  def test_incremental_plan_reports_verdicts_and_touches_nothing
    full_rebuilder.run
    write_canonical("beta", "b.txt" => "Odyssey\nἄνδρα πολύτροπον\n")
    catalog_bytes = File.binread(catalog_path)

    plan = incremental_rebuilder.plan

    assert_nil plan.refusal
    verdicts = plan.verdicts.to_h { |v| [v.slug, [v.state, v.reason]] }
    assert_equal [:clean, nil], verdicts.fetch("alpha")
    assert_equal %i[dirty canonical], verdicts.fetch("beta")
    assert_equal [:clean, nil], verdicts.fetch("lexica")
    assert_equal catalog_bytes, File.binread(catalog_path), "plan must write nothing"
  end

  def test_incremental_plan_reports_the_schema_refusal
    full_rebuilder.run
    with_db(write: true) { |db| db[:schema_info].update(version: row_shaping_gap) }

    plan = incremental_rebuilder.plan

    assert_match(/full rebuild/, plan.refusal)
  end

  # -- P70: dirty runs re-derive the sibling dbs like the full rebuild -----

  def test_dirty_incremental_rederives_lect_journal_and_links
    full_rebuilder.run
    # A config ruling awaiting derivation + stray journal-only rows that a
    # re-derivation must kill (they are backed by neither config nor mine).
    Nabu::LectRulings.append!(config.lect_rulings_path,
                              urn: "urn:nabu:alpha:a", code: "grc", lect_id: "grc:koine")
    lects = Nabu::Store::LectJournal.open!(config.lects_journal_path)
    lects[:lect_assignments].insert(urn: "urn:stray", code: "grc", lect_id: "grc:doric",
                                    basis: "owner", created_at: Time.now)
    lects.disconnect
    links = Nabu::Store::LinksJournal.open!(config.links_path)
    run_id = links[:link_runs].insert(producer: "manual", scope: "manual", params_json: "{}",
                                      code_version: "0", created_at: Time.now)
    links[:links].insert(from_urn: "urn:stray", to_urn: "urn:stray2", kind: "reference",
                         run_id: run_id, created_at: Time.now)
    links.disconnect

    write_canonical("beta", "b.txt" => "Odyssey\nἄνδρα πολύτροπον\n")
    result = incremental_rebuilder.run

    assert_empty result.link_failures
    lects = Nabu::Store::LectJournal.open!(config.lects_journal_path)
    rows = lects[:lect_assignments].select_hash(:urn, :lect_id)
    lects.disconnect
    assert_equal "grc:koine", rows["urn:nabu:alpha:a"], "the config ruling must land in the journal"
    refute rows.key?("urn:stray"), "a journal-only row is backed by nothing — the re-derivation kills it"
    links = Nabu::Store::LinksJournal.open!(config.links_path)
    assert_equal 0, links[:links].where(from_urn: "urn:stray").count,
                 "a journal-only link is backed by nothing — the re-mine kills it"
    links.disconnect
  end

  # Every incremental re-mints the journal, so every incremental ends with
  # its WAL folded back (TRUNCATE) — dirty or clean.
  def test_incremental_ends_with_the_lect_journal_wal_checkpointed
    full_rebuilder.run
    reader = Nabu::Store::LectJournal.open!(config.lects_journal_path) # an overlay-shaped reader
    Nabu::LectRulings.append!(config.lect_rulings_path,
                              urn: "urn:nabu:alpha:a", code: "grc", lect_id: "grc:koine")
    incremental_rebuilder.run

    assert_equal 0, File.size?("#{config.lects_journal_path}-wal").to_i
    assert(incremental_rows.any? { |row| row[:stage] == "lects_checkpoint" })
  ensure
    reader&.disconnect
  end

  # P71-6: the lect journal re-derives on EVERY incremental run — a
  # hand-edited ruling propagates on a CLEAN sweep too (the journal
  # stage is seconds-scale; only links stays dirty-gated).
  def test_clean_incremental_still_rederives_a_hand_edited_ruling
    full_rebuilder.run
    Nabu::LectRulings.append!(config.lect_rulings_path,
                              urn: "urn:nabu:alpha:a", code: "grc", lect_id: "grc:koine")

    result = incremental_rebuilder.run

    assert_empty result.outcomes, "nothing was dirty — a clean sweep"
    lects = Nabu::Store::LectJournal.open!(config.lects_journal_path)
    rows = lects[:lect_assignments].select_hash(:urn, :lect_id)
    lects.disconnect
    assert_equal "grc:koine", rows["urn:nabu:alpha:a"],
                 "the hand-edited ruling lands without a dirty source"
  end

  def test_incremental_refuses_a_malformed_rulings_file_before_any_replay
    full_rebuilder.run
    FileUtils.mkdir_p(File.dirname(config.lect_rulings_path))
    File.write(config.lect_rulings_path, "rulings:\n- urn: urn:d:1\n")
    write_canonical("beta", "b.txt" => "Odyssey\nchanged\n")
    before = File.binread(catalog_path)

    assert_raises(Nabu::Error) { incremental_rebuilder.run }

    assert_equal before, File.binread(catalog_path), "the refusal must precede any replay work"
  end

  # -- the cjk bigram lane: rebuild-cadence (2026-11-11 ruling) ------------

  # Syncs never write the lane; the rebuild catches it up. A dirty flagged
  # replay rebuilds it whole, and a pure config-flag drift (built scope ≠
  # flags) does too — the path that heals a lane an interrupted rebuild
  # left empty or a flag edit left stale.
  def test_incremental_catches_the_cjk_lane_up
    write_sources(<<~YAML)
      alpha:
        adapter: TestAdapter
        cjk_index: true
      beta:
        adapter: TestAdapter
    YAML
    write_canonical("alpha", "a.txt" => "Alpha\n六龍御天\n")
    full_rebuilder.run
    assert_equal 1, cjk_lane_count

    write_canonical("alpha", "a.txt" => "Alpha\n六龍御天\n飛龍在天\n")
    incremental_rebuilder.run
    assert_equal 2, cjk_lane_count, "the flagged replay rebuilt the lane whole"

    write_sources(<<~YAML)
      alpha:
        adapter: TestAdapter
      beta:
        adapter: TestAdapter
    YAML
    incremental_rebuilder.run
    assert_equal 0, cjk_lane_count, "a de-flag lands at the next rebuild (scope drift)"
  end

  # -- helpers -------------------------------------------------------------

  private

  def cjk_lane_count(db_dir: @db_dir)
    ft = Nabu::Store.connect_fulltext(File.join(db_dir, "fulltext.sqlite3"), readonly: true)
    ft[:passages_cjk].count
  ensure
    ft&.disconnect
  end

  def config(db_dir: @db_dir)
    Nabu::Config.new(
      canonical_dir: @canonical, db_dir: db_dir,
      sources_path: @sources_path, config_path: File.join(@root, "config", "nabu.yml")
    )
  end

  def registry = Nabu::SourceRegistry.load(@sources_path)

  def full_rebuilder(db_dir: @db_dir)
    Nabu::Rebuild.new(config: config(db_dir: db_dir), registry: registry)
  end

  def incremental_rebuilder(trust_derivations: false, code_voucher: nil, db_dir: @db_dir)
    Nabu::IncrementalRebuild.new(config: config(db_dir: db_dir), registry: registry,
                                 trust_derivations: trust_derivations, code_voucher: code_voucher)
  end

  # The LAST incremental run's stage rows (kind "incremental"), oldest
  # first — every row since the latest code_identities row (its first).
  def incremental_rows
    with_ledger do |ledger|
      rows = ledger[:stage_timings].where(kind: Nabu::IncrementalRebuild::TIMING_KIND)
      first = rows.where(stage: "code_identities").max(:id)
      rows.where { id >= first }.order(:id).select(:scope, :stage, :seconds, :rows).all
    end
  end

  # Run the block with StageTimings.record! declining (the table-less
  # ledger's behavior) — the recorder off, everything else real.
  def silencing_stage_timings
    singleton = Nabu::Store::StageTimings.singleton_class
    original = Nabu::Store::StageTimings.method(:record!)
    singleton.define_method(:record!) { |*, **| nil }
    yield
  ensure
    singleton.define_method(:record!, original)
  end

  # A progress spy recording stages ([:stage, label, eta]) and notes
  # ([:note, line]) in one ordered stream.
  def spy(events)
    Nabu::ProgressReporter.new(on_stage: ->(label, eta) { events << [:stage, label, eta] },
                               on_note: ->(line) { events << [:note, line] })
  end

  def with_ledger
    ledger = Nabu::Store.connect(config.history_path, readonly: true)
    yield ledger
  ensure
    ledger&.disconnect
  end

  def identity_memo_path = File.join(@db_dir, Nabu::CanonicalIdentityCache::FILENAME)

  def identity_memo_trees = JSON.parse(File.read(identity_memo_path)).fetch("trees")

  def plan_states = incremental_rebuilder.plan.verdicts.to_h { |verdict| [verdict.slug, verdict.state] }

  def repo_memo_path = File.join(@db_dir, Nabu::GitIdentityCache::FILENAME)

  # Plan verdicts with both memos warm, then cold (deleted), asserting the
  # two agree and match +expected+ (the other two sources stay clean).
  def assert_cold_equals_warm(expected)
    expected = { "alpha" => :clean, "beta" => :clean, "lexica" => :clean }.merge(expected)
    warm = plan_states
    [identity_memo_path, repo_memo_path].each { |path| FileUtils.rm_f(path) }
    cold = plan_states
    assert_equal expected, warm
    assert_equal cold, warm, "the memo may change the cost, never a verdict"
  end

  def git_init(dir)
    git(dir, "init", "--quiet")
    git(dir, "add", ".")
    git(dir, "-c", "user.email=test@nabu", "-c", "user.name=test", "commit", "--quiet", "-m", "seed")
  end

  def git(dir, *) = Nabu::Shell.run("git", "-C", dir, *)

  # How many git subprocesses the block spawned.
  def counting_git_calls
    count = 0
    singleton = Nabu::Shell.singleton_class
    original = Nabu::Shell.method(:run)
    singleton.define_method(:run) do |*argv|
      count += 1 if argv.first == "git"
      original.call(*argv)
    end
    yield
    count
  ensure
    singleton.define_method(:run, original)
  end

  # Step both memos' census clocks 60 s ahead: freshly written fixture
  # files sit outside the racy window (ctime cannot be backdated).
  def past_the_racy_window
    memos = [Nabu::CanonicalIdentityCache, Nabu::GitIdentityCache]
    originals = memos.map { |memo| memo.method(:now) }
    memos.each { |memo| memo.singleton_class.define_method(:now) { Time.now + 60 } }
    yield
  ensure
    memos.zip(originals).each { |memo, original| memo.singleton_class.define_method(:now, original) }
  end

  # How many plain-file content hashes the block paid.
  def counting_content_hashes
    count = 0
    singleton = Nabu::DerivationFingerprint.singleton_class
    original = Nabu::DerivationFingerprint.method(:content_file_digest)
    singleton.define_method(:content_file_digest) do |path|
      count += 1
      original.call(path)
    end
    yield
    count
  ensure
    singleton.define_method(:content_file_digest, original)
  end

  def builders_slug = Nabu::Store::DerivationStamp::BUILDERS_SLUG

  def sentinel_slugs = Nabu::Store::DerivationStamp::SENTINEL_SLUGS

  # A CodeVoucher stand-in with a fixed verdict (the git-backed real one has
  # its own test file).
  def voucher(verdict)
    Object.new.tap do |stub|
      stub.define_singleton_method(:vouches?) { |**| verdict }
    end
  end

  # Simulate a shared-core code change (the stale-stamp type specimen: a store/
  # file edited mid-flight) by diverting the private instance digest.
  def with_changed_shared_core
    original = Nabu::DerivationFingerprint.instance_method(:shared_core_digest)
    Nabu::DerivationFingerprint.define_method(:shared_core_digest) { "diverted-core" }
    Nabu::DerivationFingerprint.send(:private, :shared_core_digest)
    yield
  ensure
    Nabu::DerivationFingerprint.define_method(:shared_core_digest, original)
    Nabu::DerivationFingerprint.send(:private, :shared_core_digest)
  end

  def catalog_path = config.catalog_path

  def latest_migration = Nabu::DerivationFingerprint.migration_level

  # A schema level with a row-shaping migration still to apply.
  def row_shaping_gap = Nabu::DerivationFingerprint.stamp_migration_level - 1

  def write_sources(yaml) = File.write(@sources_path, yaml)

  # Register the jpn-minting source beside the shared trio (the granularity
  # tests' CJK counterpart; existing tests keep their exact slug lists).
  def add_jpn_source
    write_sources(<<~YAML)
      alpha:
        adapter: TestAdapter
      beta:
        adapter: TestAdapter
      lexica:
        adapter: Nabu::Adapters::Lexica
      gamma:
        adapter: JpnTestAdapter
    YAML
    write_canonical("gamma", "g.txt" => "草枕\n學問はどこまでも\n")
  end

  # The builders-digest counterpart of with_changed_fold_file (P89-1).
  def with_changed_builder_file(basename)
    singleton = Nabu::DerivationFingerprint.singleton_class
    original = Nabu::DerivationFingerprint.method(:builder_file_digest)
    singleton.define_method(:builder_file_digest) do |path|
      File.basename(path) == basename ? "changed-#{basename}" : original.call(path)
    end
    yield
  ensure
    singleton.define_method(:builder_file_digest, original)
  end

  # Simulate a content change to ONE fold file (no minitest/mock in this
  # suite): divert its digest; define, yield, restore.
  def with_changed_fold_file(basename)
    singleton = Nabu::DerivationFingerprint.singleton_class
    original = Nabu::DerivationFingerprint.method(:fold_file_digest)
    singleton.define_method(:fold_file_digest) do |path|
      File.basename(path) == basename ? "changed-#{basename}" : original.call(path)
    end
    yield
  ensure
    singleton.define_method(:fold_file_digest, original)
  end

  def write_canonical(slug, files)
    dir = File.join(@canonical, slug)
    FileUtils.mkdir_p(dir)
    files.each { |name, content| File.write(File.join(dir, name), content) }
  end

  def with_db(write: false, db_dir: @db_dir)
    db = Nabu::Store.connect(File.join(db_dir, "catalog.sqlite3"), readonly: !write)
    yield db
  ensure
    db&.disconnect
  end

  # Whole rows (ids, revisions and all) — the row-identity comparator for
  # "clean sources are untouched".
  def raw_rows(table, source: nil, db_dir: @db_dir)
    with_db(db_dir: db_dir) do |db|
      dataset = db[table]
      if source
        source_id = db[:sources].where(slug: source).get(:id)
        dataset = if table == :passages
                    dataset.where(document_id: db[:documents].where(source_id: source_id).select(:id))
                  else
                    dataset.where(source_id: source_id)
                  end
      end
      dataset.order(:id).all
    end
  end

  # passages_fts is contentless (P93-1) — nothing readable but rowids
  # (= passage ids), so the content snapshot maps them through the same
  # db_dir's catalog to urn + text (the id-independent comparison the
  # comparator note below demands).
  def fts_snapshot(db_dir: @db_dir)
    ft = Nabu::Store.connect_fulltext(File.join(db_dir, "fulltext.sqlite3"), readonly: true)
    cat = Nabu::Store.connect(File.join(db_dir, "catalog.sqlite3"), readonly: true)
    ids = ft[:passages_fts].select_map(Sequel.lit("rowid"))
    cat[:passages].where(id: ids).select_order_map(%i[urn text_normalized])
  ensure
    cat&.disconnect
    ft&.disconnect
  end

  # Content-equivalence comparator (modulo re-minted ids/revisions): urn-keyed
  # content columns for documents, passages and dictionary entries, plus the
  # index, axes and facet projections.
  #
  # +live+: compare the LIVE set only (withdrawn documents and their
  # passages left out) — for transitions whose incremental result honestly
  # keeps a withdrawn tombstone a fresh full rebuild never mints. The
  # caller pins the tombstone itself separately.
  def content_state(db_dir, live: false)
    state = with_db(db_dir: db_dir) do |db|
      documents = db[:documents]
      passages = db[:passages]
      if live
        documents = documents.where(Sequel[:documents][:withdrawn] => false)
        passages = passages.where(Sequel[:passages][:withdrawn] => false,
                                  document_id: db[:documents].where(withdrawn: false).select(:id))
      end
      {
        documents: documents.join(:sources, id: :source_id)
                            .select_order_map(%i[slug urn language title content_sha256 withdrawn]),
        passages: passages.select_order_map(%i[urn sequence language text text_normalized
                                               content_sha256 withdrawn]),
        dictionary_entries: db[:dictionary_entries].select_order_map(%i[urn entry_id headword gloss
                                                                        body content_sha256 withdrawn]),
        axes: db[:document_axes].count,
        facets: db[:document_facets].count,
        # Migration 054: the O(1) accounting (timestamps are bookkeeping).
        aggregates: aggregates_state(db, live: live)
      }
    end
    state.merge(fts: fts_snapshot(db_dir: db_dir))
  end

  # The source_aggregates projection. +live+ also drops an all-zero row
  # (no live documents, passages or index members): a source whose every
  # document was withdrawn keeps its row at zero, which reads exactly as a
  # fresh rebuild's absent row does (SourceAggregates.fetch's empty).
  def aggregates_state(db, live:)
    rows = db[:source_aggregates].join(:sources, id: :source_id)
                                 .select_order_map(%i[slug documents_count passages_count fts_member_count fts_behind])
    return rows unless live

    rows.reject do |_slug, documents, passages, members, behind|
      [documents, passages, members.to_i].all?(&:zero?) && !behind
    end
  end

  def assert_incremental_state_equals_fresh_full_rebuild(live: false)
    fresh_dir = File.join(@root, "db-fresh")
    FileUtils.rm_rf(fresh_dir)
    full_rebuilder(db_dir: fresh_dir).run
    assert_equal content_state(fresh_dir, live: live), content_state(@db_dir, live: live),
                 "incremental result must be content-equivalent to a fresh full rebuild"
  end
end
