# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# `nabu rebuild` core (P1-5). Rebuild manages its own file-backed SQLite, so —
# unlike the in-memory store tests — these build a real db file under a tmpdir
# and reconnect to it to inspect the result. TestAdapter is the source; the
# registry is built from a sources.yml written into the tmpdir.
class RebuildTest < Minitest::Test
  # TestAdapter variant that quarantines every bad* ref (a "parser
  # regression" on rebuild). Top-level-resolvable via its full nested name.
  class PoisonAdapter < TestAdapter
    def parse(document_ref)
      raise Nabu::ParseError, "poisoned" if document_ref.id.start_with?("urn:nabu:test_adapter:bad")

      super
    end
  end

  # Stamps each document's metadata with the pid that parsed it.
  class PidAdapter < TestAdapter
    def parse(document_ref)
      document = super
      stamped = Nabu::Document.new(urn: document.urn, language: document.language, title: document.title,
                                   canonical_path: document.canonical_path, metadata: { "pid" => Process.pid })
      document.passages.each { |passage| stamped << passage }
      stamped
    end
  end

  # The same, opted in to the forked parse pool.
  class ParallelPidAdapter < PidAdapter
    def self.parallel_parse? = true
  end

  # A short TestAdapter document: line 1 title, remaining lines passages.
  ILIAD = "Iliad\nμῆνιν\nἄειδε\n"
  ODYSSEY = "Odyssey\nἄνδρα\n"

  def setup
    @root = Dir.mktmpdir("nabu-rebuild")
    @canonical = File.join(@root, "canonical")
    @db_dir = File.join(@root, "db")
    @sources_path = File.join(@root, "sources.yml")
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  # -- acceptance: reproducible modulo ids ---------------------------------

  def test_rebuild_reproduces_identical_passage_rows_modulo_ids
    write_sources(<<~YAML)
      corpus:
        adapter: TestAdapter
        wired: true
    YAML
    write_canonical("corpus", "one.txt" => ILIAD, "two.txt" => ODYSSEY)

    first = rebuilder.run
    assert_equal %w[corpus], first.outcomes.map(&:slug)
    assert_equal 2, first.outcomes.first.report.added # two documents
    snapshot_before = passage_snapshot
    assert_equal 3, snapshot_before.size # μῆνιν, ἄειδε, ἄνδρα

    second = rebuilder.run

    # A second rebuild off the same canonical dir yields byte-identical passage
    # content, and revisions reset to 1 both times (fresh load, never revised).
    assert_equal snapshot_before, passage_snapshot
    assert(snapshot_before.all? { |row| row.fetch(:revision) == 1 })
    assert_equal %w[corpus], second.outcomes.map(&:slug)
  end

  # -- parallel replay -------------------------------------------------------

  # Only adapters that declare parallel_parse? fan their parses out to
  # forked workers (beside the rebuild's own open catalog, index and
  # ledger handles); every other source replays in-process. Both land the
  # same rows a serial rebuild lands.
  def test_parallel_parse_fans_out_only_for_opted_in_adapters
    write_sources(<<~YAML)
      fanned:
        adapter: RebuildTest::ParallelPidAdapter
        wired: true
      serial:
        adapter: RebuildTest::PidAdapter
        wired: true
    YAML
    write_canonical("fanned", "one.txt" => ILIAD, "two.txt" => ODYSSEY, "three.txt" => ILIAD)
    write_canonical("serial", "four.txt" => ILIAD, "five.txt" => ODYSSEY) # TestAdapter urns are filename-keyed

    result = rebuilder(parse_workers: 3).run

    assert_equal([3, 2], result.outcomes.map { |outcome| outcome.report.added })
    pids = parsing_pids
    refute_includes pids.fetch("fanned"), Process.pid, "the opted-in source parsed in workers"
    assert_equal [Process.pid], pids.fetch("serial"), "the rest parse in-process"
    assert_equal 8, passage_snapshot.size
  end

  def test_parse_workers_default_to_the_pool_default
    assert_equal Nabu::ParsePool.default_workers, rebuilder.parse_workers
    assert_equal 1, rebuilder(parse_workers: 1).parse_workers
  end

  def test_only_audited_adapters_opt_in_to_parallel_parse
    refute_predicate TestAdapter, :parallel_parse?, "the base default is serial"
    %w[Openiti EeboTcp Dta Okhc Kanripo Cbeta].each do |name|
      assert_predicate Nabu::Adapters.const_get(name), :parallel_parse?, "#{name} is audited parse-pure"
    end
  end

  # -- source_stats re-derivation (P42-0) -----------------------------------

  # The write-time census is derived data: a rebuild must leave it wholesale-
  # derived from the freshly replayed catalog (rebuildability invariant).
  def test_rebuild_derives_source_stats_wholesale
    write_sources(<<~YAML)
      corpus:
        adapter: TestAdapter
        wired: true
    YAML
    write_canonical("corpus", "one.txt" => ILIAD, "two.txt" => ODYSSEY)

    rebuilder.run

    with_db do |db|
      row = db[:source_stats].first || flunk("rebuild left no source_stats row")
      assert_equal 2, row[:live_documents]
      assert_equal 3, row[:live_passages]
      assert_equal "derived (rebuild)", row[:note]
      assert_equal [%w[grc], [2], [3]],
                   db[:source_stats_languages].select_map(%i[language documents passages]).transpose
    end
  end

  # Migration 054: the O(1) accounting is derived — a rebuild lands every
  # source's counts and its fulltext membership, nothing behind.
  def test_rebuild_lands_correct_source_aggregates
    write_sources(<<~YAML)
      corpus:
        adapter: TestAdapter
        wired: true
    YAML
    write_canonical("corpus", "one.txt" => ILIAD, "two.txt" => ODYSSEY)

    rebuilder.run

    with_db do |db|
      row = db[:source_aggregates].first || flunk("rebuild left no source_aggregates row")
      assert_equal [2, 3, 3, false], row.values_at(:documents_count, :passages_count, :fts_member_count, :fts_behind)
      assert_empty Nabu::Store::SourceAggregates.drift(db, [row[:source_id]])
    end
  end

  # P121-2: the lemma attestation rollups are derived — the rebuild re-mints
  # them from the fresh catalog + index (the language-mix rows prove the
  # stage ran; lemma_rollup's own math lives in the store test).
  def test_rebuild_derives_the_lemma_rollups
    write_sources(<<~YAML)
      corpus:
        adapter: TestAdapter
        wired: true
    YAML
    write_canonical("corpus", "one.txt" => ILIAD, "two.txt" => ODYSSEY)

    rebuilder.run

    with_db do |db|
      assert_equal [["grc", 1, 0], ["grc", 1, 0]],
                   db[:language_mix].select_map(%i[languages language_count switches])
      assert_equal [[nil, 2, 3]], db[:language_curve].select_map(%i[century documents passages])
    end
  end

  # -- place index re-derivation (P45-6) ------------------------------------

  # The derived Pleiades place index is f(canonical dump): a rebuild must
  # regenerate it into the fresh catalog from canonical/pleiades bytes alone,
  # exactly like source_stats — the rebuildability invariant.
  def test_rebuild_derives_the_place_index_from_the_canonical_dump
    write_sources(<<~YAML)
      pleiades:
        adapter: Nabu::Adapters::Pleiades
        kind: module
        wired: false
        sync_policy: manual
    YAML
    write_canonical("pleiades",
                    "pleiades-places.json" => File.read(File.join(Nabu::TestSupport.fixtures("pleiades"),
                                                                  "dump.json")))

    rebuilder.run

    with_db do |db|
      resolver = Nabu::Store::PlaceIndex.resolver(db) || flunk("rebuild left the place index underived")
      assert_equal 2, resolver.size
      assert_equal "Sparta", resolver.place("570685").title
    end
  end

  # The edh person-index slice is f(canonical pers CSV) — a rebuild
  # re-derives it like the cbdb slice, keyed under its own authority.
  def test_rebuild_derives_the_edh_person_slice
    write_sources(<<~YAML)
      edh:
        adapter: Nabu::Adapters::Edh
        wired: true
        sync_policy: frozen
    YAML
    FileUtils.mkdir_p(@canonical)
    FileUtils.cp_r(Nabu::TestSupport.fixtures("edh"), File.join(@canonical, "edh"))

    rebuilder.run

    with_db do |db|
      resolver = Nabu::Store::PersonIndex.resolver(db, authority: "edh") ||
                 flunk("rebuild left the edh person slice underived")
      assert_equal 5, resolver.size
      assert_nil Nabu::Store::PersonIndex.resolver(db, authority: "cbdb"), "no cbdb artifact, no cbdb slice"
    end
  end

  # -- post-load ANALYZE (P42-4) --------------------------------------------

  # A full rebuild leaves a fresh db with NO planner statistics; it must
  # ANALYZE the catalog AND the fulltext index at the end (ops §10), and
  # report the one honest line via Result#analyzed.
  def test_rebuild_analyzes_catalog_and_index
    write_sources(<<~YAML)
      corpus:
        adapter: TestAdapter
        wired: true
    YAML
    write_canonical("corpus", "one.txt" => ILIAD, "two.txt" => ODYSSEY)

    result = rebuilder.run
    refute_nil result.analyzed, "a rebuild always refreshes planner stats"
    assert_equal "catalog + index", result.analyzed.scope
    assert_operator result.analyzed.seconds, :>=, 0.0

    with_db { |db| assert db.table_exists?(:sqlite_stat1), "the rebuilt catalog was ANALYZEd" }
    with_fulltext { |ft| assert ft.table_exists?(:sqlite_stat1), "the rebuilt index was ANALYZEd" }
  end

  # -- progress stages (owner feedback 2026-07-18: a long rebuild must say
  # which source it is on, and the CLI adds per-stage timing) ---------------

  def test_rebuild_announces_each_source_and_trailing_phase_as_a_stage
    write_sources(<<~YAML)
      corpus:
        adapter: TestAdapter
        wired: true
    YAML
    write_canonical("corpus", "one.txt" => ILIAD)

    stages = []
    reporter = Nabu::ProgressReporter.new(on_stage: ->(label, _eta) { stages << label })
    rebuilder.run(progress: reporter)

    assert_equal ["corpus", "honkoku ndl catalog", "timeline", "silver dates", "silver meter", "place apply",
                  "facets", "kind axis", "passage facets", "entity index", "loan index", "entry facets",
                  "hiero postings",
                  "sign concordances", "han keys", "lect journal",
                  "lect facets", "dictionary stats", "derge titles", "aes titles", "works", "artifact scripts",
                  "source stats", "fulltext index", "lemma rollups", "century words", "passage strata", "century terms",
                  "sign search", "tier runs", "findspot texts", "source words",
                  "links",
                  "analyze",
                  "lects wal checkpoint"],
                 stages.grep_v(/\Afulltext index — /)
    inside = stages.grep(/\Afulltext index — /)
    assert_equal "fulltext index — passages of corpus, from passage 1", inside.first,
                 "the index stage names the source its passage pass writes"
    after = inside.count { |label| label.include?("after the passages") }
    assert_equal Nabu::Store::Indexer::AFTER_PASSAGES.size, after, "and every sub-stage after the passages"
  end

  def test_progress_reporter_stage_is_nil_safe
    Nabu::ProgressReporter.new.stage("anything") # no on_stage → no-op, no raise
  end

  # -- the stage profiler (P36-0) rides on every rebuild --------------------

  def test_rebuild_result_carries_a_profile_with_per_source_and_corpus_stages
    write_sources(<<~YAML)
      corpus:
        adapter: TestAdapter
        wired: true
    YAML
    write_canonical("corpus", "one.txt" => ILIAD, "two.txt" => ODYSSEY)

    profile = rebuilder.run.profile
    refute_nil profile, "every rebuild carries a RebuildProfile"
    refute_predicate profile, :empty?

    # The source got a :load roll-up with a parse/insert split (plain Loader is
    # instrumented), and the corpus-wide stages all ran.
    assert_equal %w[corpus], profile.source_scopes
    breakdown = profile.breakdown("corpus")
    refute_nil breakdown, "the plain Loader records a parse/insert split"
    assert_operator breakdown[:parse], :>=, 0.0
    assert_operator breakdown[:insert], :>=, 0.0
    # parse + insert are components of :load, never exceeding it (allow a small
    # epsilon for the roll-up's own clock-read overhead).
    assert_operator breakdown[:parse] + breakdown[:insert], :<=,
                    profile.seconds(scope: "corpus", stage: :load) + 1e-3

    corpus_stages = profile.corpus_stages
    assert_includes corpus_stages, :timeline
    assert_includes corpus_stages, :facets
    assert_includes corpus_stages, :passage_facets
    assert_includes corpus_stages, :entry_facets
    assert_includes corpus_stages, :entity_index
    assert_includes corpus_stages, :loan_index
    assert_includes corpus_stages, :stats
    assert_includes corpus_stages, :fts_lemma
    assert_includes corpus_stages, :trigram

    # The grand total is the sum of the load roll-up plus the corpus stages, and
    # every recorded stage is non-negative (monotonic clock).
    assert_operator profile.grand_total, :>, 0.0
    assert_in_delta profile.load_total + profile.index_total, profile.grand_total, 1e-9
  end

  # -- deferred secondary indexes are recreated (P36-2) --------------------

  # Rebuild drops the non-unique bulk-table indexes, replays with them absent,
  # and recreates them at the end — the finished catalog must carry them again
  # (a query-time regression otherwise), while the fulltext lemma table gets
  # its three deferred B-tree indexes back too.
  def test_rebuild_leaves_the_deferred_indexes_in_place
    write_sources(<<~YAML)
      corpus:
        adapter: TestAdapter
        wired: true
    YAML
    write_canonical("corpus", "one.txt" => ILIAD, "two.txt" => ODYSSEY)

    rebuilder.run

    db = Nabu::Store.connect(catalog_path)
    passage_idx = db.indexes(:passages).values.map { |i| i[:columns] }
    provenance_idx = db.indexes(:provenance).values.map { |i| i[:columns] }
    refute_includes passage_idx, [:document_id],
                    "migration 048 retired the single-column index; the rebuild must not resurrect it"
    assert_includes passage_idx, %i[document_id sequence]
    assert_includes passage_idx, [:language]
    assert_includes provenance_idx, [:passage_id]
    assert_includes provenance_idx, [:document_id]
  ensure
    db&.disconnect
  end

  # The full rebuild is the catalog's from-scratch generation: the fresh
  # file is minted at the catalog page size, while the index beside it
  # keeps the generic one (Store class doc, the page-size door).
  def test_rebuild_mints_the_catalog_at_the_catalog_page_size
    write_sources(<<~YAML)
      corpus:
        adapter: TestAdapter
        wired: true
    YAML
    write_canonical("corpus", "one.txt" => ILIAD)

    rebuilder.run

    with_db { |db| assert_equal Nabu::Store::CATALOG_PAGE_SIZE, db.fetch("PRAGMA page_size").single_value }
    with_fulltext { |ft| assert_equal Nabu::Store::PAGE_SIZE, ft.fetch("PRAGMA page_size").single_value }
  end

  # -- fulltext index is rebuilt too (P4-1) --------------------------------

  def test_rebuild_populates_the_fulltext_index
    write_sources(<<~YAML)
      corpus:
        adapter: TestAdapter
        wired: true
    YAML
    write_canonical("corpus", "one.txt" => ILIAD, "two.txt" => ODYSSEY)

    result = rebuilder.run

    assert_equal 3, result.indexed, "μῆνιν, ἄειδε, ἄνδρα indexed"
    with_fulltext do |ft|
      assert_equal 3, ft[:passages_fts].count
      # Diacritic-stripped query finds the polytonic passage (Indexer folds).
      hits = ft[:passages_fts].where(Sequel.lit("passages_fts MATCH ?", "μηνιν")).all
      assert_equal 1, hits.size
    end
  end

  # -- stale WAL sidecars are dropped with the db (P57 incident) -----------
  #
  # 2026-08-02: `nabu rebuild` on the live box deleted catalog.sqlite3 but
  # left the previous WAL session's -shm/-wal at the same path (a
  # long-running process still held the old inode); the fresh connection
  # then died with "disk I/O error" on PRAGMA journal_mode=wal. The drop
  # step must take the sidecars with the database — for the fulltext index
  # too, which is deleted the same way.
  # The discriminating pin: the drop step must unlink the -wal/-shm WITH the
  # main file (a cross-process holder can't be spawned in a unit suite; this
  # tests the mechanism the incident proved necessary).
  def test_drop_database_files_takes_the_wal_sidecars_with_the_db
    FileUtils.mkdir_p(@db_dir)
    db = File.join(@db_dir, "victim.sqlite3")
    [db, "#{db}-wal", "#{db}-shm"].each { |f| File.write(f, "x") }

    Nabu::Store.drop_database_files!(db)

    [db, "#{db}-wal", "#{db}-shm"].each do |f|
      refute File.exist?(f), "#{File.basename(f)} must be unlinked with the database"
    end
  end

  def test_rebuild_survives_a_connection_still_holding_the_old_catalog
    write_sources(<<~YAML)
      corpus:
        adapter: TestAdapter
        wired: true
    YAML
    write_canonical("corpus", "one.txt" => ILIAD)
    rebuilder.run # mint the first catalog

    holder = Nabu::Store.connect(catalog_path) # the long-running process
    holder[:documents].count # force a real WAL session (-shm mmapped)

    result = rebuilder.run # drop + recreate while held — the incident

    assert_equal %w[corpus], result.outcomes.map(&:slug),
                 "rebuild completes while another connection holds the old catalog"
    fresh = Nabu::Store.connect(catalog_path)
    assert_equal 1, fresh[:documents].count
    fresh.disconnect
  ensure
    holder&.disconnect
  end

  # -- timeline is rebuilt from canonical (P15-2) -------------------

  def test_rebuild_regenerates_the_document_axes
    write_sources(<<~YAML)
      corpus:
        adapter: TestAdapter
        wired: true
    YAML
    write_canonical("corpus", "one.txt" => ILIAD, "two.txt" => ODYSSEY)

    result = rebuilder.run

    # The TestAdapter corpus carries no HGV/goo300k/IMP urns, so zero rows — but
    # the pass RAN (a Summary, so `nabu rebuild` regenerates the timeline) and the
    # table exists in the fresh catalog.
    refute_nil result.axes
    assert_equal 0, result.axes.total
    db = Nabu::Store.connect(catalog_path)
    assert db.table_exists?(:document_axes)
    assert_equal 0, db[:document_axes].count
  ensure
    db&.disconnect
  end

  # P122-1: the silver-date lane survives `nabu rebuild` — an armed
  # local-dates shelf (local/, permanent) re-projects into the fresh
  # catalog behind the timeline; an unarmed one never reaches db/.
  def test_rebuild_replays_the_armed_silver_date_shelf
    write_sources(<<~YAML)
      corpus:
        adapter: TestAdapter
        wired: true
    YAML
    write_canonical("corpus", "one.txt" => ILIAD, "two.txt" => ODYSSEY)
    shelf = Nabu::DateShelf.new(dir: Nabu::DateShelf.dir(config))
    shelf.append_batch!(records: [Nabu::DateShelf::Record.new(
      urn: "urn:nabu:test_adapter:one", not_before: -750, not_after: -650, basis: "model",
      estimator: "chronos", estimator_version: "0.3", confidence: 0.6, note: nil, generated_at: nil
    )])

    rebuilder.run
    with_db { |db| assert_equal 0, db[:document_axes].where(date_class: "silver").count }

    shelf.arm!
    rebuilder.run
    with_db do |db|
      row = db[:document_axes].where(date_class: "silver").first
      refute_nil row, "the armed shelf re-projects into the rebuilt catalog"
      assert_equal [-750, -650], [row[:not_before], row[:not_after]]
      assert_equal "urn:nabu:test_adapter:one", db[:documents].where(id: row[:document_id]).get(:urn)
    end
  end

  # P152: the silver-meter lane survives `nabu rebuild` — an armed
  # local-meter shelf re-projects into the fresh catalog's enrichments
  # (re-resolving urns to the re-minted passage ids); unarmed, never.
  def test_rebuild_replays_the_armed_silver_meter_shelf
    write_sources(<<~YAML)
      corpus:
        adapter: TestAdapter
        wired: true
    YAML
    write_canonical("corpus", "one.txt" => ILIAD, "two.txt" => ODYSSEY)
    rebuilder.run
    urn, sha = with_db { |db| db[:passages].order(:id).get(%i[urn content_sha256]) }
    shelf = Nabu::MeterShelf.new(dir: Nabu::MeterShelf.dir(config))
    shelf.append_batch!(records: [Nabu::MeterShelf::Record.new(
      kind: "passage", urn: urn, language: "grc", content_sha256: sha, status: "scanned", meter: "hexameter",
      feet: "DDDDD", quantities: "-uu-uu-uu-uu-uu--", word_pattern: "-uu -uu", basis: "unique",
      scanner: "nabu-scan", scanner_version: "nabu-scan/1"
    )])

    rebuilder.run
    with_db { |db| assert_equal 0, db[:enrichments].where(model: "nabu-scan").count }

    shelf.arm!
    rebuilder.run
    with_db do |db|
      row = db[:enrichments].where(model: "nabu-scan").first
      refute_nil row, "the armed shelf re-projects into the rebuilt catalog"
      assert_equal urn, db[:passages].where(id: row[:passage_id]).get(:urn)
      assert_equal "silver", JSON.parse(row[:payload_json])["grade"]
    end
  end

  # -- facets are rebuilt from the replayed documents (P17-2) ----------------

  def test_rebuild_regenerates_document_facets_and_edh_timeline_end_to_end
    write_sources(<<~YAML)
      edh:
        adapter: Nabu::Adapters::Edh
        wired: false
        sync_policy: frozen
    YAML
    # The checked-in edh fixture IS the canonical layout — replaying it
    # exercises the whole chain: parse (EAGLE terms + CSV join) → loader
    # (metadata_json) → FacetBuilder (facet rows) + EdhDates (timeline rows).
    FileUtils.mkdir_p(@canonical)
    FileUtils.cp_r(Nabu::TestSupport.fixtures("edh"), File.join(@canonical, "edh"))
    FileUtils.rm_f(Dir[File.join(@canonical, "edh", "{README.md,manifest.yml}")])

    result = rebuilder.run

    # 5 fixture records since P23-3c: the two fully-lost inscriptions land as
    # whole-inscription fallback passages, facets/axes riding along (HD029093
    # carries no material — 3 facets; HD081183 all four).
    assert_equal 5, result.outcomes.first.report.added
    refute_nil result.facets
    assert_equal 5, result.facets.documents
    assert_equal 20, result.facets.rows,
                 "4+4+4 facets × 3 line-grain records + 3 + 4 fallback records, " \
                 "+ HD000001's erhaltung condition facet (P104-1)"
    assert_equal 5, result.axes.edh
    db = Nabu::Store.connect(catalog_path)
    epitaphs = db[:document_facets].where(facet: "genre", value: "epitaph").count
    assert_equal 1, epitaphs
    assert_equal 20, db[:document_facets].count
  ensure
    db&.disconnect
  end

  def test_rebuild_facets_pass_runs_even_when_nothing_is_faceted
    write_sources(<<~YAML)
      corpus:
        adapter: TestAdapter
        wired: true
    YAML
    write_canonical("corpus", "one.txt" => ILIAD)

    result = rebuilder.run

    refute_nil result.facets
    assert_equal 0, result.facets.rows
    db = Nabu::Store.connect(catalog_path)
    assert db.table_exists?(:document_facets)
    assert_equal 0, db[:document_facets].count
  ensure
    db&.disconnect
  end

  # -- dry-run touches nothing ---------------------------------------------

  def test_plan_lists_actions_and_changes_nothing
    write_sources(<<~YAML)
      corpus:
        adapter: TestAdapter
      ghost:
        adapter: TestAdapter
    YAML
    write_canonical("corpus", "one.txt" => ILIAD)

    rebuilder.run # build a db first
    path = catalog_path
    before_mtime = File.mtime(path)
    before_bytes = File.binread(path)

    plan = rebuilder.plan

    assert_equal path, plan.db_path
    assert plan.db_exists
    assert_equal [["corpus", :replay], ["ghost", :skip_no_canonical]], plan.items
    # The db file is untouched: same mtime, same bytes.
    assert_equal before_mtime, File.mtime(path)
    assert_equal before_bytes, File.binread(path)
  end

  # -- skip when no canonical data -----------------------------------------

  def test_sources_without_canonical_data_are_skipped
    write_sources(<<~YAML)
      corpus:
        adapter: TestAdapter
      empty-src:
        adapter: TestAdapter
      absent-src:
        adapter: TestAdapter
    YAML
    write_canonical("corpus", "one.txt" => ILIAD)
    FileUtils.mkdir_p(File.join(@canonical, "empty-src")) # exists but empty

    result = rebuilder.run

    assert_equal %w[corpus], result.outcomes.map(&:slug)
    assert_equal %w[absent-src empty-src], result.skips.map(&:slug).sort
    assert(result.skips.all? { |skip| skip.reason == :no_canonical })
    # A skip is not a run: only the replayed source gets a runs row / sources row.
    with_ledger { assert_equal 1, Nabu::Store::Run.count }
    with_db { assert_equal %w[corpus], Nabu::Store::Source.select_order_map(:slug) }
  end

  # -- stage timings persist to the ledger (P78-r1) ---------------------

  # The P36-0 profiler measured and DISCARDED; now every rebuild appends its
  # per-source :load roll-ups and corpus stages to the ledger's stage_timings
  # so the NEXT run can render an ETA. Rebuild-surviving by construction
  # (the ledger is never touched by the db drop).
  def test_rebuild_persists_stage_timings_to_the_ledger
    # Slug deliberately NOT "corpus": the (kind, scope, stage) key reserves
    # scope="corpus" for corpus-wide stages; per-source rows carry the slug
    # and the per-source-only stage names (:load/:parse/:insert) keep the
    # two vocabularies disjoint even for a perversely named source.
    write_sources(<<~YAML)
      hexameter:
        adapter: TestAdapter
    YAML
    write_canonical("hexameter", "one.txt" => ILIAD)

    rebuilder.run

    with_ledger do |ledger|
      load_row = Nabu::Store::StageTimings.last(ledger, kind: "rebuild", scope: "hexameter",
                                                        stage: "load")
      refute_nil load_row, "the per-source :load roll-up lands under kind=rebuild"
      assert_operator load_row[:seconds], :>=, 0.0
      assert_equal 1, load_row[:rows], "rows carries the replayed document count (drift scaling)"
      timeline = Nabu::Store::StageTimings.last(ledger, kind: "rebuild", scope: "corpus",
                                                        stage: "timeline")
      refute_nil timeline, "corpus stages land under scope=corpus"
      refute_nil Nabu::Store::StageTimings.last(ledger, kind: "rebuild", scope: "corpus",
                                                        stage: "analyze")
    end
  end

  # Every stage the full rebuild runs lands a row: the producer replays,
  # the deferred-index build, the silver/place projections, the code
  # pinning, each index sub-stage (the five tail lanes included) — and
  # each source's derivation stamp (its canonical-tree hash).
  def test_rebuild_records_every_stage_it_runs
    write_sources(<<~YAML)
      hexameter:
        adapter: TestAdapter
    YAML
    write_canonical("hexameter", "one.txt" => ILIAD)

    result = rebuilder.run

    with_ledger do |ledger|
      corpus = ledger[:stage_timings].where(kind: "rebuild", scope: "corpus").select_map(:stage)
      own = Nabu::RebuildProfile::CORPUS_STAGE_LABELS.keys - Nabu::RebuildProfile::TAIL_STAGES
      assert_empty own.map(&:to_s) - corpus, "every labelled corpus stage ran and recorded"
      corpus_rows = ledger[:stage_timings].where(kind: "rebuild", scope: "corpus")
      rows = corpus_rows.exclude(stage: "lemma_rollups").select_map(:rows).uniq
      assert_equal [result.indexed], rows, "corpus rows carry the indexed passage count"
      rollup = corpus_rows.where(stage: "lemma_rollups").get(:rows)
      assert_equal 0, rollup, "the lemma rollup is sized by the lemma index it reads (no lemmas in this library)"
      stamp = Nabu::Store::StageTimings.last(ledger, kind: "rebuild", scope: "hexameter", stage: "stamp")
      refute_nil stamp, "the per-source stamp (the tree hash) records"
      assert_nil stamp[:rows], "no work-size denominator in hand for a tree hash"
    end
  end

  # Recording only: the same rebuild with the recorder silenced lands the
  # same passages and the same index count.
  def test_the_recorder_leaves_the_rebuild_unchanged
    write_sources(<<~YAML)
      hexameter:
        adapter: TestAdapter
    YAML
    write_canonical("hexameter", "one.txt" => ILIAD)
    singleton = Nabu::Store::StageTimings.singleton_class
    original = Nabu::Store::StageTimings.method(:record!)
    singleton.define_method(:record!) { |*, **| nil }
    silent = begin
      [rebuilder.run.indexed, passage_snapshot]
    ensure
      singleton.define_method(:record!, original)
    end

    assert_equal silent, [rebuilder.run.indexed, passage_snapshot]
  end

  # P78-r2: the announcements SPEAK the history — first run honestly empty,
  # second run estimating from the first's persisted timings.
  def test_a_second_rebuild_announces_stages_with_estimates_from_history
    write_sources(<<~YAML)
      hexameter:
        adapter: TestAdapter
    YAML
    write_canonical("hexameter", "one.txt" => ILIAD)
    capture = ->(into) { Nabu::ProgressReporter.new(on_stage: ->(label, eta) { into << [label, eta] }) }

    first = []
    rebuilder.run(progress: capture.call(first))
    eta = first.assoc("timeline").fetch(1)
    refute_nil eta, "the runner consults the history for every profiled stage"
    assert_predicate eta, :none?, "first run — no estimate, honestly"

    second = []
    rebuilder.run(progress: capture.call(second))
    timeline = second.assoc("timeline").fetch(1)
    refute_predicate timeline, :none?
    assert_match(/\A~.+\(last run /, timeline.render)
    refute_predicate second.assoc("hexameter").fetch(1), :none?, "per-source load estimates too"
    refute_predicate second.assoc("fulltext index").fetch(1), :none?,
                     "the umbrella stage sums the recorded index sub-stages"
    assert_nil second.assoc("place apply").fetch(1),
               "a stage announced without an estimate carries no eta — the CLI stays quiet, never guesses"
  end

  def test_a_second_rebuild_appends_timing_history_rather_than_overwriting
    write_sources(<<~YAML)
      corpus:
        adapter: TestAdapter
    YAML
    write_canonical("corpus", "one.txt" => ILIAD)

    rebuilder.run
    rebuilder.run

    with_ledger do |ledger|
      rows = ledger[:stage_timings].where(kind: "rebuild", scope: "corpus", stage: "timeline").count
      assert_equal 2, rows, "history appends; the latest row governs the estimate"
    end
  end

  # -- errored > 0: DELTA-aware vs the ledger baseline (P18-7) ---------------

  # First rebuild with a quarantine and no baseline: the recording is
  # announced once (soft), and the baseline lands in the LEDGER.
  def test_first_quarantined_rebuild_announces_and_records_the_baseline
    write_sources(<<~YAML)
      corpus:
        adapter: RebuildTest::PoisonAdapter
    YAML
    write_canonical("corpus", "good.txt" => ILIAD, "bad.txt" => "Bad\nx\n")

    result = rebuilder.run

    outcome = result.outcomes.fetch(0)
    assert_equal 1, outcome.report.added   # good.txt loaded
    assert_equal 1, outcome.report.errored # bad.txt quarantined
    assert_predicate outcome, :warning?
    assert_equal :quarantine_baseline_recorded, outcome.quarantine.kind
    assert_equal [outcome], result.warnings
    with_ledger do |ledger|
      # The batch still succeeded (quarantine never aborts): a run row exists —
      # and the baseline row landed, rebuild-surviving by construction.
      assert_equal 1, Nabu::Store::Run.where(status: "succeeded").count
      assert_equal({ baseline: 1, anchor: 1 },
                   ledger[:quarantine_baselines].where(source_slug: "corpus")
                                                .select(:baseline, :anchor).first)
    end
  end

  # The standing-quarantine case: a SECOND rebuild with the same errored count
  # matches the baseline and is SILENT (papyri's 9,312 stops shouting); the
  # count CHANGING shouts the delta.
  def test_rebuild_quarantine_warning_is_silent_on_baseline_and_loud_on_change
    write_sources(<<~YAML)
      corpus:
        adapter: RebuildTest::PoisonAdapter
    YAML
    write_canonical("corpus", "good.txt" => ILIAD, "bad.txt" => "Bad\nx\n")

    rebuilder.run # records baseline 1
    steady = rebuilder.run
    refute_predicate steady.outcomes.fetch(0), :warning?
    assert_empty steady.warnings, "errored == baseline must print nothing"

    # A new poisoned file: errored 1 → 2 — the delta shouts.
    write_canonical("corpus", "bad2.txt" => "Bad\ny\n")
    changed = rebuilder.run.outcomes.fetch(0)
    assert_predicate changed, :warning?
    assert_equal :quarantine_delta, changed.quarantine.kind
    assert_predicate changed.quarantine, :loud?
    assert_match(/\(\+1\)/, changed.quarantine.message)

    # Baseline auto-advanced: the next rebuild at 2 is silent again.
    assert_empty rebuilder.run.warnings
  end

  # -- disabled source with local data is still replayed -------------------

  def test_disabled_source_with_canonical_data_is_replayed
    write_sources(<<~YAML)
      corpus:
        adapter: TestAdapter
        wired: false
    YAML
    write_canonical("corpus", "one.txt" => ILIAD)

    result = rebuilder.run

    assert_equal %w[corpus], result.outcomes.map(&:slug)
    assert_empty result.skips
    assert_equal 2, passage_snapshot.size
    # sync_source! seeds the row's enabled from the registry entry (disabled).
    with_db { refute Nabu::Store::Source.first(slug: "corpus").enabled }
  end

  # -- dictionary sources replay too (P11-4, the rebuild-safety pin) --------

  def test_rebuild_replays_a_dictionary_source_identically
    write_sources(<<~YAML)
      lexica:
        adapter: Nabu::Adapters::Lexica
        wired: false
    YAML
    FileUtils.mkdir_p(@canonical)
    FileUtils.cp_r(Nabu::TestSupport.fixtures("lexica"), File.join(@canonical, "lexica"))

    first = rebuilder.run
    assert_equal %w[lexica], first.outcomes.map(&:slug)
    assert_equal 8, first.outcomes.first.report.added
    before = dictionary_snapshot
    refute_empty before.first, "expected dictionary entries after rebuild"

    rebuilder.run

    # db = f(canonical): a second rebuild re-mints ids but reproduces entries
    # and citations byte-identically, revisions reset to 1.
    assert_equal before, dictionary_snapshot
    with_db { assert(Nabu::Store::DictionaryEntry.all.all? { |row| row.revision == 1 }) }
  end

  # -- the secondary dictionary lane replays too (P104-4) --------------

  # A passages source with a declared dictionary lane replays BOTH shapes
  # under the same rebuild run — db/ stays f(canonical) with the glossary
  # shelf included, and a second rebuild reproduces the entries
  # byte-identically.
  def test_rebuild_replays_the_secondary_dictionary_lane
    write_sources(<<~YAML)
      corpus:
        adapter: LaneTestAdapter
        wired: true
    YAML
    write_canonical("corpus", "one.txt" => ILIAD,
                              "glossary.tsv" => "g1\tμῆνις\twrath\ng2\tθεά\tgoddess\n")

    first = rebuilder.run
    outcome = first.outcomes.first
    assert_equal 3, outcome.report.added, "1 document + 2 lane entries under one combined replay report"
    before = with_db do |db|
      assert_equal %w[test-lexicon], db[:dictionaries].select_map(:slug)
      db[:dictionary_entries].order(:urn).select_map(%i[urn entry_id headword content_sha256 revision])
    end
    assert_equal 2, before.size
    assert_equal "urn:nabu:dict:test-lexicon:g1", before.first[0]

    rebuilder.run

    after = with_db do |db|
      db[:dictionary_entries].order(:urn).select_map(%i[urn entry_id headword content_sha256 revision])
    end
    assert_equal before, after, "a second rebuild must reproduce the lane's entries byte-identically"
  end

  # No lane files on disk = no dictionaries and no error — the lane's
  # absent-cone posture under rebuild.
  def test_rebuild_with_a_lane_bearing_source_and_no_lane_files_is_the_honest_noop
    write_sources(<<~YAML)
      corpus:
        adapter: LaneTestAdapter
        wired: true
    YAML
    write_canonical("corpus", "one.txt" => ILIAD)

    result = rebuilder.run

    assert_equal 1, result.outcomes.first.report.added, "just the document"
    with_db do |db|
      assert_equal 0, db[:dictionaries].count
      assert_equal 0, db[:dictionary_entries].count
    end
  end

  # -- one succeeded run row per rebuilt source ----------------------------

  def test_writes_one_succeeded_rebuild_run_row_per_rebuilt_source
    write_sources(<<~YAML)
      alpha:
        adapter: TestAdapter
      beta:
        adapter: TestAdapter
    YAML
    # Distinct filenames per source keep the minted urns from colliding on the
    # global documents.urn index (TestAdapter mints urns from the filename).
    write_canonical("alpha", "a.txt" => ILIAD)
    write_canonical("beta", "b.txt" => ODYSSEY)

    result = rebuilder.run

    assert_equal %w[alpha beta], result.outcomes.map(&:slug)
    runs = with_ledger do
      Nabu::Store::Run.order(:id).all.map { |run| [run.source_slug, run.kind, run.status] }
    end
    assert_equal [%w[alpha rebuild succeeded], %w[beta rebuild succeeded]], runs
  end

  # The lanes-ran marker (ledger migration 015): the corpus lane stages
  # (timeline, facets, kinds…) ran for every replayed source, so each
  # replay row is stamped — the next no-op sync reads its lanes lit.
  def test_a_completed_rebuild_stamps_every_replay_row_lanes_ran
    write_sources(<<~YAML)
      alpha:
        adapter: TestAdapter
    YAML
    write_canonical("alpha", "a.txt" => ILIAD)

    rebuilder.run

    stamps = with_ledger { Nabu::Store::Run.where(kind: "rebuild").select_map(:lanes_at) }
    assert_equal 1, stamps.size
    refute_nil stamps.first
  end

  # A rebuild killed in its corpus stages (the fulltext index here) must not
  # leave a ledger of "succeeded" replay rows over a half-built library: every
  # source's row stays open (running, loaded_at stamped) until the WHOLE
  # rebuild ends — a dead rebuild reads dead in the ledger, not only on disk.
  def test_a_rebuild_killed_in_the_index_stage_leaves_every_replay_row_open
    write_sources(<<~YAML)
      alpha:
        adapter: TestAdapter
      beta:
        adapter: TestAdapter
    YAML
    write_canonical("alpha", "a.txt" => ILIAD)
    write_canonical("beta", "b.txt" => ODYSSEY)

    original = Nabu::Store::Indexer.method(:rebuild!)
    Nabu::Store::Indexer.define_singleton_method(:rebuild!) { |*, **| raise Interrupt }
    begin
      assert_raises(Interrupt) { rebuilder.run }
    ensure
      Nabu::Store::Indexer.define_singleton_method(:rebuild!, original)
    end

    rows = with_ledger do
      Nabu::Store::Run.order(:id).all.map { |run| [run.source_slug, run.status, !run.loaded_at.nil?, run.finished_at] }
    end
    assert_equal [["alpha", "running", true, nil], ["beta", "running", true, nil]], rows
    assert_equal([nil, nil], with_ledger { Nabu::Store::Run.order(:id).select_map(:lanes_at) })
  end

  def test_a_rebuild_whose_corpus_stage_raises_closes_every_replay_row_failed
    write_sources(<<~YAML)
      alpha:
        adapter: TestAdapter
    YAML
    write_canonical("alpha", "a.txt" => ILIAD)

    original = Nabu::Store::Indexer.method(:rebuild!)
    Nabu::Store::Indexer.define_singleton_method(:rebuild!) { |*, **| raise Nabu::Error, "index boom" }
    begin
      assert_raises(Nabu::Error) { rebuilder.run }
    ensure
      Nabu::Store::Indexer.define_singleton_method(:rebuild!, original)
    end

    run = with_ledger { Nabu::Store::Run.order(:id).last }
    assert_equal "failed", run.status
    assert_match(/after the load: index boom/, run.notes)
  end

  # -- rebuild runs are machine-visible ---------------------------------------
  # A run row at START (mode, code revision, planned stages, pid),
  # completed_at stamped as the run's LAST act; stage timings flush PER
  # STAGE so a killed run still leaves the stages it finished on record.

  def test_a_completed_rebuild_records_its_run_row_start_to_finish
    write_sources(<<~YAML)
      hexameter:
        adapter: TestAdapter
    YAML
    write_canonical("hexameter", "one.txt" => ILIAD)

    rebuilder.run

    row = with_ledger { |ledger| ledger[Nabu::Store::RebuildRuns::TABLE].order(:id).last }
    assert_equal "full", row[:mode]
    refute_nil row[:started_at]
    refute_nil row[:completed_at], "the last act stamps completion"
    assert_equal Process.pid, row[:pid]
    planned = JSON.parse(row[:planned_stages])
    assert_includes planned, "load:hexameter"
    assert_includes planned, "fulltext_index"
    done = with_ledger { |ledger| Nabu::Store::RebuildRuns.done_stages(ledger, row[:id]) }
    assert_equal planned, done, "every planned stage returned, in the planned order"
    assert_nil(with_ledger { |ledger| Nabu::Store::RebuildRuns.attention(ledger) })
  end

  def test_a_rebuild_killed_mid_run_leaves_its_row_incomplete_and_its_finished_stages_flushed
    write_sources(<<~YAML)
      hexameter:
        adapter: TestAdapter
    YAML
    write_canonical("hexameter", "one.txt" => ILIAD)

    original = Nabu::Store::Indexer.method(:rebuild!)
    Nabu::Store::Indexer.define_singleton_method(:rebuild!) { |*, **| raise Interrupt }
    begin
      assert_raises(Interrupt) { rebuilder.run }
    ensure
      Nabu::Store::Indexer.define_singleton_method(:rebuild!, original)
    end

    with_ledger do |ledger|
      row = ledger[Nabu::Store::RebuildRuns::TABLE].order(:id).last
      assert_nil row[:completed_at], "a killed run never reads completed"
      refute_nil Nabu::Store::StageTimings.last(ledger, kind: "rebuild", scope: "hexameter", stage: "load"),
                 "the replay's timing flushed when its stage ended, not at run end"
      refute_nil Nabu::Store::StageTimings.last(ledger, kind: "rebuild", scope: "corpus", stage: "timeline")
      assert_nil Nabu::Store::StageTimings.last(ledger, kind: "rebuild", scope: "corpus", stage: "analyze"),
                 "a stage the run never reached records nothing"
    end
  end

  def test_a_rebuild_that_raises_records_the_failure_on_its_run_row
    write_sources(<<~YAML)
      alpha:
        adapter: TestAdapter
    YAML
    write_canonical("alpha", "a.txt" => ILIAD)

    original = Nabu::Store::Indexer.method(:rebuild!)
    Nabu::Store::Indexer.define_singleton_method(:rebuild!) { |*, **| raise Nabu::Error, "index boom" }
    begin
      assert_raises(Nabu::Error) { rebuilder.run }
    ensure
      Nabu::Store::Indexer.define_singleton_method(:rebuild!, original)
    end

    line = with_ledger { |ledger| Nabu::Store::RebuildRuns.attention(ledger) }
    assert_match(/stopped in fulltext_index \(index boom\); every stage before it is built — /, line)
    assert_match(/`nabu rebuild --resume` runs the rest/, line)
  end

  def test_a_rebuild_that_dies_in_its_loads_is_not_resumable
    write_sources(<<~YAML)
      alpha:
        adapter: TestAdapter
    YAML
    write_canonical("alpha", "a.txt" => ILIAD)

    original = Nabu::Rebuild.instance_method(:replay)
    Nabu::Rebuild.define_method(:replay) { |*| raise Nabu::Error, "parse boom" }
    begin
      assert_raises(Nabu::Error) { rebuilder.run }
    ensure
      Nabu::Rebuild.define_method(:replay, original)
    end

    line = with_ledger { |ledger| Nabu::Store::RebuildRuns.attention(ledger) }
    assert_match(/never completed \(failed in load:alpha: parse boom\) — the index may be partial/, line)
    error = assert_raises(Nabu::Error) { rebuilder.resume }
    assert_match(/stopped before every source was loaded/, error.message)
  end

  # -- the tail and the resume ------------------------------------------------

  # A tail stage that records when it ran and fails while +failing+ holds.
  def tail_stage(key, group, trace, failing: nil)
    Nabu::Rebuild::TailStage.new(key: key, group: group, work: lambda { |context|
      trace << [key, context.outcomes.map(&:slug)]
      raise Nabu::Error, "#{key} boom" if failing&.call
    })
  end

  def test_the_tail_runs_its_projections_before_analyze_and_its_closing_stages_last
    write_sources(<<~YAML)
      alpha:
        adapter: TestAdapter
    YAML
    write_canonical("alpha", "a.txt" => ILIAD)
    trace = []
    tail = [tail_stage(:verify, :closing, trace), tail_stage(:form_tables, :projection, trace)]

    rebuilder.run(tail: tail)

    assert_equal [[:form_tables, ["alpha"]], [:verify, ["alpha"]]], trace
    row = with_ledger { |ledger| ledger[Nabu::Store::RebuildRuns::TABLE].order(:id).last }
    done = with_ledger { |ledger| Nabu::Store::RebuildRuns.done_stages(ledger, row[:id]) }
    assert_operator done.index("links"), :<, done.index("form_tables")
    assert_operator done.index("form_tables"), :<, done.index("analyze"), "planner statistics follow the projection"
    assert_equal "verify", done.last, "the closing stage is the run's last"
    refute_nil row[:completed_at]
    with_ledger do |ledger|
      refute_nil Nabu::Store::StageTimings.last(ledger, kind: "rebuild", scope: "corpus", stage: "verify"),
                 "a tail stage the profile knows is priced for the next run"
    end
  end

  def test_a_failed_closing_stage_is_resumed_without_redoing_the_finished_stages
    write_sources(<<~YAML)
      alpha:
        adapter: TestAdapter
    YAML
    write_canonical("alpha", "a.txt" => ILIAD)
    trace = []
    failing = true
    tail = [tail_stage(:form_tables, :projection, trace), tail_stage(:verify, :closing, trace, failing: -> { failing })]

    assert_raises(Nabu::Error) { rebuilder.run(tail: tail) }
    row = with_ledger { |ledger| ledger[Nabu::Store::RebuildRuns::TABLE].order(:id).last }
    assert_nil row[:completed_at]
    assert_equal "failed in verify: verify boom", row[:notes]
    replay = with_ledger { |ledger| ledger[:runs].where(kind: "rebuild", source_slug: "alpha").first }
    assert_equal "failed", replay[:status]

    failing = false
    trace.clear
    timeline = Nabu::Store::TimelineBuilder.method(:rebuild!)
    Nabu::Store::TimelineBuilder.define_singleton_method(:rebuild!) { |*, **| flunk "a finished stage ran again" }
    begin
      result = rebuilder.resume(tail: tail)
    ensure
      Nabu::Store::TimelineBuilder.define_singleton_method(:rebuild!, timeline)
    end

    assert_equal [[:verify, []]], trace, "only the stage that failed runs again"
    assert_equal 2, result.indexed, "the index the first process built is counted from its ledger row"
    row = with_ledger { |ledger| ledger[Nabu::Store::RebuildRuns::TABLE].where(id: row[:id]).first }
    refute_nil row[:completed_at], "the same run row completes"
    assert_nil row[:notes]
    replay = with_ledger { |ledger| ledger[:runs].where(kind: "rebuild", source_slug: "alpha").first }
    assert_equal "succeeded", replay[:status], "the replay row closes with the resumed run"
    with_db { |db| assert_equal 2, db[:passages].count }
    assert_nil(with_ledger { |ledger| Nabu::Store::RebuildRuns.attention(ledger) })
  end

  def test_a_run_that_failed_in_its_index_resumes_with_a_fresh_index
    write_sources(<<~YAML)
      alpha:
        adapter: TestAdapter
    YAML
    write_canonical("alpha", "a.txt" => ILIAD)

    original = Nabu::Store::Indexer.method(:rebuild!)
    Nabu::Store::Indexer.define_singleton_method(:rebuild!) { |*, **| raise Nabu::Error, "index boom" }
    begin
      assert_raises(Nabu::Error) { rebuilder.run }
    ensure
      Nabu::Store::Indexer.define_singleton_method(:rebuild!, original)
    end

    result = rebuilder.resume
    assert_equal 2, result.indexed
    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path, readonly: true)
    assert_operator fulltext[:passages_fts].count, :>, 0
    fulltext.disconnect
    assert_nil(with_ledger { |ledger| Nabu::Store::RebuildRuns.attention(ledger) })
  end

  # -- the ledger survives rebuild (P7-1) -----------------------------------

  def test_rebuild_never_touches_seeded_ledger_history
    write_sources(<<~YAML)
      corpus:
        adapter: TestAdapter
        wired: true
    YAML
    write_canonical("corpus", "one.txt" => ILIAD)
    at = Time.utc(2026, 7, 1)
    seed_ledger do
      Nabu::Store::Run.create(source_slug: "corpus", kind: "sync", started_at: at, finished_at: at,
                              added: 5, updated: 1, errored: 0, status: "succeeded")
      Nabu::Store::Pin.create(source_slug: "corpus", repo_url: "https://example/corpus",
                              last_sync_sha: "pinned-sha", license_baseline_sha256: "lic-sha")
      Nabu::Store::Revision.create(urn: "urn:nabu:test_adapter:one:1", event: "revised",
                                   old_sha: "aaa", new_sha: "bbb", at: at)
    end

    rebuilder.run

    with_ledger do
      # The seeded sync history is intact; the rebuild appended its own
      # kind=rebuild run row and nothing else.
      sync_runs = Nabu::Store::Run.where(source_slug: "corpus", kind: "sync").all
      assert_equal 1, sync_runs.size
      assert_equal 5, sync_runs.first.added
      pin = Nabu::Store::Pin.first(source_slug: "corpus")
      assert_equal "pinned-sha", pin.last_sync_sha
      assert_equal "lic-sha", pin.license_baseline_sha256
      assert_equal 1, Nabu::Store::Revision.count, "a replay only inserts: no new durable revisions"
      assert_equal "revised", Nabu::Store::Revision.first.event
      assert_equal 1, Nabu::Store::Run.where(kind: "rebuild").count
    end
    # And the catalog really was rebuilt fresh around it.
    with_db { assert_equal 1, Nabu::Store::Document.where(withdrawn: false).count }
  end

  # -- the links journal survives rebuild (P16-1) ----------------------------

  # -- the links journal is DERIVED (P70-3b, inverting the P43 contract) ---
  #
  # Rebuild re-mines the links wholesale: slug-scoped reference producers
  # replay from the registry, batch scopes replay from
  # config/link_scopes.yml. A journal row with NO durable scope behind it
  # (the pre-P70 shape below) is honestly wiped — it was non-derived data
  # hiding in db/. (A cheap producer's run: a HEAVY producer's runs are
  # preserved for `nabu links migrate-mined` — rebuild_link_stamps_test.)
  def test_rebuild_rederives_the_links_journal
    write_sources(<<~YAML)
      corpus:
        adapter: TestAdapter
        wired: true
    YAML
    write_canonical("corpus", "one.txt" => ILIAD)
    rebuilder.run # first build: the catalog exists, urns minted

    journal = Nabu::Store::LinksJournal.open!(config.links_path)
    run_id = Nabu::Store::LinksJournal.record_run!(
      journal, producer: "formulas", scope: "urn:nabu:test_adapter",
               params: { min_count: 2 }, code_version: "t/1"
    )
    Nabu::Store::LinksJournal.write_edge!(
      journal, from_urn: "urn:nabu:test_adapter:one:1", to_urn: "urn:nabu:test_adapter:one:2",
               kind: "formula", score: 1.5, run_id: run_id
    )
    journal.disconnect

    rebuilder.run # the links stage wipes and re-mines

    journal = Nabu::Store::LinksJournal.open_readonly(config.links_path)
    assert_equal 0, journal[:links].count,
                 "a journal-only edge with no durable scope is wiped — db/ holds only derived data"
    journal.disconnect
  end

  # -- the lect journal is DERIVED (P70, inverting the P58-1 contract) -------
  #
  # The P58-1 test pinned "rebuild never touches the journal" — under the
  # derivability contract the guarantee INVERTS: rebuild RE-DERIVES the
  # whole journal from config/lect_rulings.yml (+ rules + infer-dates), so
  # an owner ruling survives rebuild THROUGH its config source of truth,
  # and a journal row with no config backing is honestly wiped (it was
  # non-derived data hiding in db/).

  def test_rebuild_rederives_the_journal_from_config_rulings
    write_sources(<<~YAML)
      corpus:
        adapter: TestAdapter
        wired: true
    YAML
    write_canonical("corpus", "one.txt" => ILIAD)
    Nabu::LectRulings.append!(config.lect_rulings_path, urn: "urn:nabu:test_adapter:one:1",
                                                        code: "grc", lect_id: "grc:koi",
                                                        note: "ruling")
    # A stray journal-only row (the pre-P70 shape): no config backing.
    journal = Nabu::Store::LectJournal.open!(config.lects_journal_path)
    Nabu::Store::LectJournal.assign!(journal, urn: "urn:nabu:test_adapter:one:1", code: "lat",
                                              lect_id: "lat:med", basis: "owner", note: "stray")
    journal.disconnect

    rebuilder.run

    journal = Nabu::Store::LectJournal.open_readonly(config.lects_journal_path)
    assert_equal({ "grc" => "grc:koi" },
                 Nabu::Store::LectJournal.overlay_for(journal, "urn:nabu:test_adapter:one:1"),
                 "the config-backed ruling survives rebuild via re-derivation")
    stray = journal[:lect_assignments].where(code: "lat").count
    assert_equal 0, stray,
                 "a journal row with no config source of truth is wiped — db/ holds only derived data"
    journal.disconnect
  end

  # The journal is re-minted wholesale every rebuild while the registry's
  # read-only overlay connections stay open, so no "last close" ever folds
  # its WAL back (a live full rebuild left a 125 MB lects WAL beside the
  # 169 MB file). The rebuild's last stage checkpoints it (TRUNCATE).
  def test_rebuild_ends_with_the_lect_journal_wal_checkpointed
    write_sources(<<~YAML)
      corpus:
        adapter: TestAdapter
        wired: true
    YAML
    write_canonical("corpus", "one.txt" => ILIAD)
    Nabu::LectRulings.append!(config.lect_rulings_path, urn: "urn:nabu:test_adapter:one:1",
                                                        code: "grc", lect_id: "grc:koi", note: "ruling")
    # A reader holding the journal open across the run (the overlay shape).
    reader = Nabu::Store::LectJournal.open!(config.lects_journal_path)
    stages = []
    rebuilder.run(progress: Nabu::ProgressReporter.new(on_stage: ->(label, _eta) { stages << label }))

    wal = "#{config.lects_journal_path}-wal"
    assert_equal 0, File.size?(wal).to_i, "the lects WAL is truncated at the rebuild's end"
    assert_equal "lects wal checkpoint", stages.last
    with_ledger do |ledger|
      refute_nil Nabu::Store::StageTimings.last(ledger, kind: "rebuild", scope: "corpus",
                                                        stage: "lects_checkpoint")
    end
  ensure
    reader&.disconnect
  end

  # Trend continuity across the rebuild boundary: source ids are re-minted by
  # the rebuild, but runs are slug-keyed, so history reads continuously.
  def test_run_history_is_continuous_across_id_reminting
    write_sources(<<~YAML)
      corpus:
        adapter: TestAdapter
        wired: true
    YAML
    write_canonical("corpus", "one.txt" => ILIAD)

    rebuilder.run
    first_id = with_db { Nabu::Store::Source.first(slug: "corpus").id }
    seed_ledger do
      Nabu::Store::Run.create(source_slug: "corpus", kind: "sync", started_at: Time.now,
                              finished_at: Time.now, added: 2, status: "succeeded")
    end

    rebuilder.run # drops the catalog; the source row is re-minted

    second_id = with_db { Nabu::Store::Source.first(slug: "corpus").id }
    with_ledger do
      slug_runs = Nabu::Store::Run.where(source_slug: "corpus")
      assert_equal 1, slug_runs.where(kind: "sync").count, "sync history crossed the rebuild boundary"
      assert_equal 2, slug_runs.where(kind: "rebuild").count
    end
    # The invariant the slug-keying protects against: ids DO change on rebuild
    # for a fresh file db (both are 1 here — assert only that history never
    # referenced them).
    assert_kind_of Integer, first_id
    assert_kind_of Integer, second_id
  end

  # A pre-P7-1 catalog still carries runs/source_repos: rebuild must lift them
  # into the ledger BEFORE deleting the file, or the history dies with it.
  def test_rebuild_lifts_legacy_history_before_dropping_the_catalog
    write_sources(<<~YAML)
      corpus:
        adapter: TestAdapter
        wired: true
    YAML
    write_canonical("corpus", "one.txt" => ILIAD)
    build_legacy_catalog

    rebuilder.run

    with_ledger do
      lifted = Nabu::Store::Run.where(source_slug: "corpus", kind: "sync").all
      assert_equal 1, lifted.size, "the legacy catalog's run history was lifted, not dropped"
      assert_equal 9, lifted.first.added
      assert_equal "legacy-sha", Nabu::Store::Pin.first(source_slug: "corpus").last_sync_sha
    end
  end

  # -- helpers -------------------------------------------------------------

  private

  def rebuilder(**)
    Nabu::Rebuild.new(config: config, registry: Nabu::SourceRegistry.load(@sources_path), **)
  end

  # slug => the distinct pids that parsed its documents.
  def parsing_pids
    with_db do |db|
      db[:documents].join(:sources, id: :source_id)
                    .select_map([Sequel[:sources][:slug], Sequel[:documents][:metadata_json]])
                    .group_by(&:first)
                    .transform_values { |rows| rows.map { |_, json| JSON.parse(json).fetch("pid") }.uniq }
    end
  end

  def config
    Nabu::Config.new(
      canonical_dir: @canonical, db_dir: @db_dir,
      sources_path: @sources_path,
      config_path: File.join(@root, "config", "nabu.yml")
    )
  end

  def catalog_path = config.catalog_path

  def write_sources(yaml) = File.write(@sources_path, yaml)

  def write_canonical(slug, files)
    dir = File.join(@canonical, slug)
    FileUtils.mkdir_p(dir)
    files.each { |name, content| File.write(File.join(dir, name), content) }
  end

  # Reconnect to the rebuilt file db and yield it, rebinding the models.
  def with_db
    db = Nabu::Store.connect(catalog_path)
    Nabu::Store.setup!(db)
    yield db
  ensure
    db&.disconnect
  end

  # Reconnect to the history ledger and yield, rebinding the ledger models.
  def with_ledger
    db = Nabu::Store::Ledger.connect(config.history_path)
    Nabu::Store::Ledger.setup!(db)
    yield db
  ensure
    db&.disconnect
  end

  # Create (and migrate) the ledger file, run the seeding block, disconnect.
  def seed_ledger(&)
    db = Nabu::Store::Ledger.open!(config.history_path)
    yield
  ensure
    db&.disconnect
  end

  # A pre-P7-1 catalog file (migrations 001–004: runs/source_repos still in
  # it) seeded with one source + run + last_sync_sha pin.
  def build_legacy_catalog
    FileUtils.mkdir_p(File.dirname(catalog_path))
    db = Nabu::Store.connect(catalog_path)
    require "sequel/extensions/migration"
    Sequel::Migrator.run(db, Nabu::Store::MIGRATIONS_DIR, target: 4,
                                                          allow_missing_migration_files: true)
    sid = db[:sources].insert(slug: "corpus", name: "corpus", adapter_class: "TestAdapter",
                              license_class: "open", upstream_url: "https://example/corpus",
                              last_sync_sha: "legacy-sha")
    db[:runs].insert(source_id: sid, started_at: Time.now, finished_at: Time.now,
                     added: 9, status: "succeeded")
    db.disconnect
  end

  # Reconnect to the rebuilt fulltext index file and yield the handle.
  def with_fulltext
    ft = Nabu::Store.connect_fulltext(config.fulltext_path)
    yield ft
  ensure
    ft&.disconnect
  end

  # Passage rows reduced to the content-bearing columns (ids excluded).
  # Entries + citations modulo re-minted ids: content columns only, citation
  # rows keyed by their owning entry's urn.
  def dictionary_snapshot
    with_db do
      entries = Nabu::Store::DictionaryEntry.order(:urn).all.map do |entry|
        entry.values.slice(:urn, :entry_id, :key_raw, :headword, :headword_folded,
                           :gloss, :body, :content_sha256, :withdrawn)
      end
      citations = Nabu::Store::DictionaryCitation
                  .join(:dictionary_entries, id: :dictionary_entry_id)
                  .order(Sequel[:dictionary_entries][:urn], Sequel[:dictionary_citations][:seq])
                  .select_map([Sequel[:dictionary_entries][:urn], :seq, :urn_raw, :cts_work, :citation, :label])
      [entries, citations]
    end
  end

  def passage_snapshot
    with_db do
      Nabu::Store::Passage.order(:urn).all.map do |passage|
        passage.values.slice(
          :urn, :sequence, :language, :text, :text_normalized,
          :annotations_json, :content_sha256, :revision
        )
      end
    end
  end
end
