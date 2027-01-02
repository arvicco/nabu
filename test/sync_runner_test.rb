# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# SyncRunner (P2-4). No network anywhere: the test adapters are in-memory (they
# touch no files), returning a FetchReport from #fetch and counting the calls,
# so the withdrawal circuit breaker, parse-only, and --all policy filtering can
# all be exercised deterministically against a fresh in-memory catalog.
class SyncRunnerTest < Minitest::Test
  include StoreTestDB

  # --- test adapters ------------------------------------------------------

  # discover yields refs whose id IS the document urn — the identity Perseus has
  # and the breaker relies on — so (existing urns − discovered ids) is a real
  # withdrawal prediction. Class-level state (urns/counter/sha) so the registry's
  # no-arg construction can reach it.
  class BreakerAdapter < Nabu::Adapter
    class << self
      attr_accessor :urns, :fetch_count, :fetch_sha, :fetch_error, :doc_metadata

      def reset!(urns: [], doc_metadata: {})
        self.urns = urns
        self.fetch_count = 0
        self.fetch_sha = "sha-1"
        self.fetch_error = false
        self.doc_metadata = doc_metadata
      end
    end

    MANIFEST = Nabu::SourceManifest.new(
      id: "breaker", name: "Breaker", license: "CC0 1.0", license_class: "open",
      upstream_url: "https://example.invalid/breaker", parser_family: "plaintext"
    )
    def self.manifest = MANIFEST

    def fetch(_workdir, **)
      self.class.fetch_count += 1
      raise Nabu::FetchError, "boom" if self.class.fetch_error

      Nabu::FetchReport.new(sha: self.class.fetch_sha, fetched_at: Time.now, notes: nil)
    end

    def discover(workdir)
      return enum_for(:discover, workdir) unless block_given?

      self.class.urns.each do |urn|
        yield Nabu::DocumentRef.new(source_id: MANIFEST.id, id: urn, path: File.join(workdir, "x"))
      end
    end

    def parse(ref)
      doc = Nabu::Document.new(urn: ref.id, language: "grc", title: "t", canonical_path: ref.path,
                               metadata: self.class.doc_metadata || {})
      doc << Nabu::Passage.new(urn: "#{ref.id}:1", language: "grc", text: "α", text_normalized: "α", sequence: 0)
      doc
    end
  end

  # BreakerAdapter whose parse raises for the urns in +failing+ — held
  # documents whose file stops parsing (the parse breaker's rig).
  class FailingParseAdapter < BreakerAdapter
    class << self
      attr_accessor :failing
    end

    def parse(ref)
      raise Nabu::ParseError, "now unparseable" if Array(self.class.failing).include?(ref.id)

      super
    end
  end

  # A one-document source with a per-subclass fetch counter, for --all policy
  # filtering. Each subclass names its own slug and gets its own @fetches.
  class CountingSource < Nabu::Adapter
    def self.slug = raise(NotImplementedError)
    def self.fetches = @fetches ||= 0
    def self.reset! = (@fetches = 0).tap { @text = nil }
    def self.bump! = @fetches = fetches + 1
    # Mutable passage text so a test can make a re-sync content-bearing
    # (P110-1: an idempotent re-sync no longer reindexes).
    def self.text = @text ||= "α"

    class << self
      attr_writer :text
    end

    def self.manifest
      Nabu::SourceManifest.new(
        id: slug, name: slug, license: "CC0 1.0", license_class: "open",
        upstream_url: "https://example.invalid/#{slug}", parser_family: "plaintext"
      )
    end

    def fetch(_workdir, **)
      self.class.bump!
      Nabu::FetchReport.new(sha: "sha-#{self.class.slug}", fetched_at: Time.now, notes: nil)
    end

    def discover(workdir)
      return enum_for(:discover, workdir) unless block_given?

      yield Nabu::DocumentRef.new(source_id: self.class.slug, id: "urn:test:#{self.class.slug}:1",
                                  path: File.join(workdir, "x"))
    end

    def parse(ref)
      text = self.class.text
      doc = Nabu::Document.new(urn: ref.id, language: "grc", title: "t", canonical_path: ref.path)
      doc << Nabu::Passage.new(urn: "#{ref.id}:1", language: "grc", text: text, text_normalized: text,
                               sequence: 0)
      doc
    end
  end

  # Quarantines every discovered ref (parse always raises ParseError), so a sync
  # yields a high errored count with 0 added — used to trip the inline P5-5
  # quarantine-spike warning against a seeded low-errored history.
  class SpikeAdapter < Nabu::Adapter
    MANIFEST = Nabu::SourceManifest.new(
      id: "spike", name: "Spike", license: "CC0 1.0", license_class: "open",
      upstream_url: "https://example.invalid/spike", parser_family: "plaintext"
    )
    def self.manifest = MANIFEST

    def fetch(_workdir, **) = Nabu::FetchReport.new(sha: "s", fetched_at: Time.now, notes: nil)

    def discover(workdir)
      return enum_for(:discover, workdir) unless block_given?

      90.times do |i|
        yield Nabu::DocumentRef.new(source_id: MANIFEST.id, id: "urn:spike:#{i}", path: File.join(workdir, "x"))
      end
    end

    def parse(_ref) = raise(Nabu::ParseError, "bad")
  end

  # A multi-repo source (UD shape): fetch returns a FetchReport whose +repos+
  # maps each upstream repo_url to its HEAD sha, so update_source_state pins one
  # ledger pin per repo. Class-level +repos+ so a re-sync can drop a repo
  # (stale-pin removal) or advance a sha. discover yields one doc so the load
  # path runs.
  class MultiRepoAdapter < Nabu::Adapter
    class << self
      attr_accessor :repos

      def reset!(repos: {})
        self.repos = repos
      end
    end

    MANIFEST = Nabu::SourceManifest.new(
      id: "multi", name: "Multi", license: "CC0 1.0", license_class: "open",
      upstream_url: "https://github.com/acme", parser_family: "plaintext"
    )
    def self.manifest = MANIFEST

    def fetch(_workdir, **)
      Nabu::FetchReport.new(sha: self.class.repos.values.last, fetched_at: Time.now,
                            notes: nil, repos: self.class.repos)
    end

    def discover(workdir)
      return enum_for(:discover, workdir) unless block_given?

      yield Nabu::DocumentRef.new(source_id: MANIFEST.id, id: "urn:multi:1", path: File.join(workdir, "x"))
    end

    def parse(ref)
      doc = Nabu::Document.new(urn: ref.id, language: "grc", title: "t", canonical_path: ref.path)
      doc << Nabu::Passage.new(urn: "#{ref.id}:1", language: "grc", text: "α", text_normalized: "α", sequence: 0)
      doc
    end
  end

  # P19-4: a reference_edges? source — one document whose metadata carries
  # related: targets (one urn, one language code); a sync must refresh
  # kind=reference edges into the links journal via LibraryReferences.
  class ReferenceAdapter < Nabu::Adapter
    MANIFEST = Nabu::SourceManifest.new(
      id: "refsrc", name: "RefSrc", license: "per-item manifest", license_class: "research_private",
      upstream_url: "canonical/refsrc (local)", parser_family: "plaintext"
    )
    def self.manifest = MANIFEST
    def self.reference_edges? = true

    def fetch(_workdir, **) = Nabu::FetchReport.new(sha: "s", fetched_at: Time.now, notes: nil)

    def discover(workdir)
      return enum_for(:discover, workdir) unless block_given?

      yield Nabu::DocumentRef.new(source_id: MANIFEST.id, id: "urn:nabu:refsrc:c:article",
                                  path: File.join(workdir, "x"))
    end

    def parse(ref)
      doc = Nabu::Document.new(
        urn: ref.id, language: "und", title: "Article", canonical_path: ref.path,
        metadata: { "kind" => "article", "collection" => "c",
                    "related" => ["urn:nabu:ccmh:mar:mt", "chu"] }
      )
      doc << Nabu::Passage.new(urn: "#{ref.id}:1", language: "und", text: "t", sequence: 1)
      doc
    end
  end

  # P26-5 Part A: an index-inert local shelf — its content kind mints neither
  # passages nor dictionary entries, so its sync must perform NO index work.
  # discover yields nothing (the loaders take an empty batch); one subclass
  # per inert kind so the routing is pinned for all three.
  class InertShelf < Nabu::Adapter
    def self.slug = raise(NotImplementedError)
    def self.kind = raise(NotImplementedError)
    def self.content_kind = kind

    def self.manifest
      Nabu::SourceManifest.new(
        id: slug, name: slug, license: "Owner-authored (local shelf)", license_class: "open",
        upstream_url: "canonical/#{slug} (local)", parser_family: "plaintext"
      )
    end

    def fetch(_workdir, **) = Nabu::FetchReport.new(sha: "s", fetched_at: Time.now, notes: nil)

    def discover(workdir)
      return enum_for(:discover, workdir) unless block_given?

      self
    end

    def parse(_ref) = raise(NotImplementedError)
  end

  class NotesShelf < InertShelf
    def self.slug = "notes-shelf"
    def self.kind = :notes
  end

  class LanguageShelfSrc < InertShelf
    def self.slug = "language-shelf"
    def self.kind = :language
  end

  class SourceShelfSrc < InertShelf
    def self.slug = "source-shelf"
    def self.kind = :source
  end

  class LiveEnabled  < CountingSource; def self.slug = "live-enabled";  end
  class LiveDisabled < CountingSource; def self.slug = "live-disabled"; end
  class ManualSrc    < CountingSource; def self.slug = "manual-src";    end
  class FrozenSrc    < CountingSource; def self.slug = "frozen-src";    end
  class OkLive       < CountingSource; def self.slug = "ok-live";       end

  class FailingLive < CountingSource
    def self.slug = "failing-live"
    def fetch(_workdir, **) = raise(Nabu::FetchError, "down")
  end

  def setup
    @ledger = ledger_test_db
    @db = store_test_db
    @root = Dir.mktmpdir("nabu-sync")
    @canonical = File.join(@root, "canonical")
    FileUtils.mkdir_p(@canonical)
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  # --- circuit breaker ----------------------------------------------------

  def test_breaker_aborts_before_loading_and_force_overrides
    urns = (1..5).map { |i| "urn:cts:test:w#{i}" }
    BreakerAdapter.reset!(urns: urns)
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))

    first = runner.sync("breaker")
    refute first.aborted?
    assert_equal 5, first.load_report.added
    assert_equal 5, live_docs

    # Re-sync where discover yields only 2 of 5 → would withdraw 3 (60% > 20%).
    BreakerAdapter.urns = urns.first(2)
    aborted = runner.sync("breaker")
    assert aborted.aborted?
    assert_equal 5, aborted.breaker.existing_count
    assert_equal 3, aborted.breaker.would_withdraw_count
    assert_equal 5, live_docs, "a tripped breaker withdraws nothing"
    assert_equal "aborted", last_run_status

    # --force proceeds: 3 withdrawn, run succeeded.
    forced = runner.sync("breaker", force: true)
    refute forced.aborted?
    assert_equal 3, forced.load_report.withdrawn
    assert_equal 2, live_docs
    assert_equal "succeeded", last_run_status
  end

  def test_exactly_at_threshold_does_not_trip
    urns = (1..5).map { |i| "urn:cts:test:w#{i}" }
    BreakerAdapter.reset!(urns: urns)
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    runner.sync("breaker")

    # discover yields 4 of 5 → would withdraw exactly 1 (= 20%); strict > → no trip.
    BreakerAdapter.urns = urns.first(4)
    outcome = runner.sync("breaker")
    refute outcome.aborted?
    assert_equal 1, outcome.load_report.withdrawn
    assert_equal 4, live_docs
    assert_equal "succeeded", last_run_status
  end

  # --- per-source fetch lock (P44-i1c) ------------------------------------

  # A second process fetching the SAME source finds the lock held and fails
  # fast with the named error — never queues, never races (the glaux incident).
  # Here the "other process" is a second exclusive flock on the slug's lock file
  # (flock is per open file description, so it excludes this one too).
  def test_held_fetch_lock_makes_a_concurrent_sync_fail_fast
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))

    holder = hold_fetch_lock("breaker")
    begin
      err = assert_raises(Nabu::FetchLock::AlreadyHeld) { runner.sync("breaker") }
      assert_equal "breaker", err.slug
      assert_includes err.message, "breaker"
      assert_equal 0, BreakerAdapter.fetch_count, "the guarded adapter fetch never ran"
      assert_equal 0, live_docs, "a lock-blocked sync loads nothing"
    ensure
      holder.flock(File::LOCK_UN)
      holder.close
    end
  end

  # --parse-only never enters the fetch phase, so a held lock does NOT block it
  # (it may reindex concurrently with another process's fetch). Scope proof.
  def test_parse_only_is_not_blocked_by_a_held_fetch_lock
    BreakerAdapter.reset!(urns: (1..3).map { |i| "urn:cts:test:w#{i}" })
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))

    holder = hold_fetch_lock("breaker")
    begin
      outcome = runner.sync("breaker", parse_only: true)
      refute outcome.aborted?
      assert_equal 3, outcome.load_report.added
      assert_equal 0, BreakerAdapter.fetch_count, "parse-only never fetches"
      assert_equal "succeeded", last_run_status
    ensure
      holder.flock(File::LOCK_UN)
      holder.close
    end
  end

  # --- the catalog write window (parallel-sync collision, 2026-11-13) -----

  # The fetch stays OUTSIDE the window (fully parallel with another source's
  # writer); the load queues behind the held window — announced through the
  # progress note seam — and, under a bounded wait, gives up before loading.
  def test_sync_fetches_freely_but_queues_its_load_behind_the_catalog_write_window
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    notes = []
    reporter = Nabu::ProgressReporter.new(on_note: ->(line) { notes << line })

    holder = hold_catalog_write_window("other-source")
    with_catalog_lock_timeout("0.1") do
      assert_raises(Nabu::CatalogWriteLock::Timeout) { runner.sync("breaker", progress: reporter) }
    end
    assert_equal 1, BreakerAdapter.fetch_count, "the fetch ran outside the window"
    assert_equal 0, live_docs, "nothing loads while another writer holds the window"
    assert(notes.any? { |l| l.include?("catalog write window: breaker waiting on other-source's writer") },
           "the queued writer names the holder: #{notes.inspect}")
  ensure
    release_window(holder)
  end

  def test_sync_holds_the_window_through_the_index_slice_and_releases_it
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    held_during_index = nil
    probe = lambda do
      held_during_index = !window_free?
    end
    original = Nabu::Store::Indexer.method(:refresh_source!)
    Nabu::Store::Indexer.define_singleton_method(:refresh_source!) do |**kwargs|
      probe.call
      original.call(**kwargs)
    end
    begin
      refute runner.sync("breaker").aborted?
    ensure
      Nabu::Store::Indexer.define_singleton_method(:refresh_source!, original)
    end
    assert held_during_index, "the index slice runs inside the write window"
    assert window_free?, "the window is released once the sync returns"
  end

  def test_index_entry_takes_the_catalog_write_window
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner = make_runner(registry(deferred_entry("breaker", BreakerAdapter)))
    runner.sync("breaker")

    holder = hold_catalog_write_window("other-source")
    with_catalog_lock_timeout("0.1") do
      assert_raises(Nabu::CatalogWriteLock::Timeout) { runner.index_entry("breaker") }
    end
    release_window(holder)
    holder = nil
    assert_equal 1, runner.index_entry("breaker")
  ensure
    release_window(holder)
  end

  # --- the honkoku <- NDL catalog join -------------------------------------

  # A sync of EITHER side re-merges the NDL record onto honkoku rows and
  # re-projects honkoku's metadata-date slice behind it (an ndl-kotenseki
  # sync never refreshes honkoku's slices on its own); other slugs no-op.
  def test_an_ndl_sync_rejoins_honkoku_and_reprojects_its_dates
    honkoku = Nabu::Store::Source.create(slug: "honkoku", name: "h", adapter_class: "X",
                                         license_class: "attribution")
    doc = Nabu::Store::Document.create(
      source_id: honkoku.id, urn: "urn:nabu:honkoku:p:m", language: "jpn", content_sha256: "h", revision: 1,
      metadata_json: JSON.generate("manifest" => "https://dl.ndl.go.jp/api/iiif/2532153/manifest.json")
    )
    File.symlink(File.join(Nabu::TestSupport::FIXTURES_ROOT, "ndl-kotenseki"), File.join(@canonical, "ndl-kotenseki"))
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))

    runner.send(:refresh_honkoku_ndl_catalog, entry("breaker", BreakerAdapter, wired: true))
    assert_nil JSON.parse(@db[:documents].where(id: doc.id).get(:metadata_json))["ndl_catalog"],
               "an unrelated sync touches nothing"

    runner.send(:refresh_honkoku_ndl_catalog, entry("ndl-kotenseki", BreakerAdapter, wired: true))
    assert_equal "2532153", JSON.parse(@db[:documents].where(id: doc.id).get(:metadata_json))["ndl_catalog"]["pid"]
    assert_equal [1605, 1605], @db[:document_axes].where(document_id: doc.id).get(%i[not_before not_after])
  end

  # --- the ITKC author-era join ----------------------------------------------

  # A sync of okhc, itkc or the itkc-catalog module re-derives the lane
  # (the catalog module mints no documents, so no load-gated lane would
  # ever run for it); any other slug touches nothing.
  def test_an_itkc_catalog_sync_redates_the_okhc_munjip_records
    okhc = Nabu::Store::Source.create(slug: "okhc", name: "o", adapter_class: "X", license_class: "nc")
    doc = Nabu::Store::Document.create(
      source_id: okhc.id, urn: "urn:nabu:okhc:klc:ITKC_MO_0004A_0010_010_0010", language: "lzh",
      content_sha256: "o", revision: 1, metadata_json: "{}"
    )
    File.symlink(File.join(Nabu::TestSupport::FIXTURES_ROOT, "itkc-catalog"), File.join(@canonical, "itkc-catalog"))
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))

    runner.send(:refresh_itkc_author_dates, entry("breaker", BreakerAdapter, wired: true))
    assert_equal 0, @db[:document_axes].count, "an unrelated sync touches nothing"

    runner.send(:refresh_itkc_author_dates, entry("itkc-catalog", BreakerAdapter, wired: true))
    runner.send(:refresh_itkc_author_dates, entry("okhc", BreakerAdapter, wired: true))
    assert_equal [[1168, 1241, "okhc-authors"]],
                 @db[:document_axes].where(document_id: doc.id).select_map(%i[not_before not_after axis_source])
  end

  # --- post-load ANALYZE (P42-4) ------------------------------------------

  # The trigger is the changed-row count (added + updated + withdrawn) against
  # ANALYZE_MIN_CHANGED_ROWS, strict >. A skip-run (nothing changed, only
  # skipped) is never bulk — the waste case the threshold exists to avoid.
  def test_bulk_load_predicate_fires_above_threshold_only
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    n = Nabu::SyncRunner::ANALYZE_MIN_CHANGED_ROWS

    assert runner.send(:bulk_load?, load_report(added: n + 1)), "> threshold is bulk"
    assert runner.send(:bulk_load?, load_report(updated: n, withdrawn: 1)), "u + w count too"
    refute runner.send(:bulk_load?, load_report(added: n)), "= threshold is not bulk (strict >)"
    refute runner.send(:bulk_load?, load_report(added: 5, skipped: 9_999_999)),
           "a skip-run (only skipped) never analyzes"
    refute runner.send(:bulk_load?, nil), "no load report → not bulk"
  end

  # A small real sync is far below the bulk floor, so it refreshes no planner
  # stats and the report line stays silent (analyzed nil).
  def test_sub_threshold_sync_skips_analyze_silently
    BreakerAdapter.reset!(urns: (1..5).map { |i| "urn:cts:test:w#{i}" })
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))

    outcome = runner.sync("breaker")
    refute outcome.aborted?
    assert_equal 5, outcome.load_report.added
    assert_nil outcome.analyzed, "a 5-row load is far below the bulk threshold — no ANALYZE"
    refute @db.table_exists?(:sqlite_stat1), "no ANALYZE ran, so no planner stats were written"
  end

  # A bulk load ANALYZEs the catalog AND the fulltext index (a passage source
  # is not index-inert). A 10k-row fixture is impractical, so the bulk verdict
  # is forced here — the threshold logic itself is pinned above.
  def test_bulk_passage_sync_analyzes_catalog_and_index
    BreakerAdapter.reset!(urns: (1..5).map { |i| "urn:cts:test:w#{i}" })
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))

    force_bulk!(runner)
    outcome = runner.sync("breaker")
    refute_nil outcome.analyzed, "a bulk load refreshes planner stats"
    assert_equal "catalog + index", outcome.analyzed.scope
    assert_operator outcome.analyzed.seconds, :>=, 0.0
    assert @db.table_exists?(:sqlite_stat1), "the catalog was ANALYZEd (legal on in-memory)"
    ft = Nabu::Store.connect_fulltext(config.fulltext_path)
    assert ft.table_exists?(:sqlite_stat1), "the fulltext index was ANALYZEd too"
    row = Nabu::Store::StageTimings.last(@ledger, kind: "sync", scope: "breaker", stage: "analyze")
    refute_nil row, "the post-load ANALYZE lands its wall time in the stage ledger"
    assert_in_delta outcome.analyzed.seconds, row[:seconds], 1e-6
  ensure
    ft&.disconnect
  end

  # The planner-statistics pass is minutes of ONE statement on the live
  # library (499 s after a dictionary sync, 2026-12-20, with no line at
  # all): it opens a stage of its own, priced from the latest pass of any
  # source, and runs inside the reporter's statement seam — the ticker
  # that prints "still running" once a minute while the statement holds
  # the process.
  def test_the_planner_stats_pass_opens_a_priced_stage_and_runs_under_the_statement_ticker
    plant_analyze(ago: 2 * 60 * 60)
    stages = []
    statements = []
    progress = Nabu::ProgressReporter.new(
      on_stage: ->(label, eta) { stages << [label, eta] },
      on_statement: lambda { |label, &work|
        statements << label
        work.call
      }
    )
    BreakerAdapter.reset!(urns: (1..5).map { |i| "urn:cts:test:w#{i}" })
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    force_bulk!(runner)
    outcome = runner.sync("breaker", progress: progress)

    assert_kind_of Nabu::Store::AnalyzeReport, outcome.analyzed
    label, eta = stages.find { |each_label, _| each_label.start_with?("analyze: breaker") }
    refute_nil label, "the pass opens its own stage: #{stages.map(&:first).inspect}"
    assert_match(/planner statistics \(catalog \+ index\)/, label)
    assert_in_delta 335.0, eta.seconds, 1e-6, "priced from the latest pass of ANY source (a corpus-wide pass)"
    assert_equal [label], statements, "the statement seam wraps the pass under the same label"
  end

  # Without a statement seam (a reporter from before it, or none) the
  # pass simply runs.
  def test_the_planner_stats_pass_runs_without_a_statement_seam
    outcome = bulk_breaker_sync(progress: Nabu::ProgressReporter.new)
    assert_kind_of Nabu::Store::AnalyzeReport, outcome.analyzed
  end

  # The post-index lemma rollups (they read the fulltext index) time
  # themselves into the stage ledger like every other index-adjacent pass.
  def test_lemma_rollups_land_a_stage_row
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    runner.sync("breaker")

    refute_nil Nabu::Store::StageTimings.last(@ledger, kind: "sync", scope: "breaker", stage: "lemma_rollups")
  end

  # An index-inert grain touches no index, so a bulk inert load ANALYZEs the
  # catalog ONLY — and creates no fulltext file to analyze.
  def test_bulk_inert_sync_analyzes_catalog_only
    runner = make_runner(registry(entry(NotesShelf.slug, NotesShelf, wired: true, kind: "shelf")))

    force_bulk!(runner)
    outcome = runner.sync(NotesShelf.slug)
    assert_equal "catalog", outcome.analyzed.scope
    refute File.exist?(config.fulltext_path), "an inert sync creates no fulltext file to analyze"
  end

  # The freshness window: a bulk load skips the pass when the last
  # completed one is younger than ANALYZE_FRESH_SECONDS — stated, with its
  # age — runs it when that pass is older or absent, and always runs it
  # when forced.
  def plant_analyze(ago:, kind: "sync", stage: "analyze")
    Nabu::Store::StageTimings.record!(@ledger, kind: kind, scope: "elsewhere", stage: stage, seconds: 335.0,
                                               at: Time.now - ago)
  end

  def bulk_breaker_sync(**)
    BreakerAdapter.reset!(urns: (1..5).map { |i| "urn:cts:test:w#{i}" })
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    force_bulk!(runner)
    runner.sync("breaker", **)
  end

  def test_a_fresh_planner_stats_pass_skips_the_next_one_with_its_age
    plant_analyze(ago: 10 * 60, kind: "rebuild")
    outcome = bulk_breaker_sync

    assert_kind_of Nabu::SyncRunner::AnalyzeSkipped, outcome.analyzed
    assert_in_delta 600, outcome.analyzed.age, 30
    assert_equal "catalog + index", outcome.analyzed.scope
    refute @db.table_exists?(:sqlite_stat1), "no ANALYZE ran"
  end

  def test_an_old_planner_stats_pass_runs_the_next_one
    plant_analyze(ago: 2 * 60 * 60)
    outcome = bulk_breaker_sync

    assert_kind_of Nabu::Store::AnalyzeReport, outcome.analyzed
    assert @db.table_exists?(:sqlite_stat1)
  end

  def test_a_forced_planner_stats_pass_never_skips
    plant_analyze(ago: 60)
    outcome = bulk_breaker_sync(reanalyze: true)

    assert_kind_of Nabu::Store::AnalyzeReport, outcome.analyzed
    assert @db.table_exists?(:sqlite_stat1)
  end

  # An index-inert sync's catalog-only pass vouches for the catalog
  # alone: an index-bearing load still analyzes; an inert one skips.
  def test_a_catalog_only_pass_does_not_vouch_for_the_index
    plant_analyze(ago: 60, stage: Nabu::SyncRunner::ANALYZE_CATALOG_STAGE)

    assert_kind_of Nabu::Store::AnalyzeReport, bulk_breaker_sync.analyzed
    runner = make_runner(registry(entry(NotesShelf.slug, NotesShelf, wired: true, kind: "shelf")))
    force_bulk!(runner)
    assert_kind_of Nabu::SyncRunner::AnalyzeSkipped, runner.sync(NotesShelf.slug).analyzed
  end

  # --- the held whole-index shadow ------------------------------------------

  # A ledger pricing the in-place rewrite far above the whole-index
  # shadow flips the write path to the shadow (the classifier's forecast
  # flip — the shadow trigger a one-passage fixture can reach).
  def plant_shadow_flip
    timings = Nabu::Store::StageTimings
    timings.record!(@ledger, kind: "sync", scope: "elsewhere", stage: "fts_rewrite", seconds: 100.0, rows: 1)
    timings.record!(@ledger, kind: "sync", scope: "corpus", stage: "fts_shadow", seconds: 3_600.0, rows: 1_000)
  end

  def shadow_bound_runner
    LiveEnabled.reset!
    runner = make_runner(registry(entry("live-enabled", LiveEnabled, wired: true)))
    runner.sync("live-enabled") # the first sync builds the index
    plant_shadow_flip
    LiveEnabled.text = "β"
    runner
  end

  def test_an_unattended_sync_holds_the_whole_index_shadow_and_leaves_the_slice_pending
    runner = shadow_bound_runner
    outcome = runner.sync("live-enabled")

    held = outcome.indexed
    assert_kind_of Nabu::SyncRunner::IndexHeld, held
    assert_equal 1, outcome.load_report.updated, "the load is in"
    assert_equal [1, 1, 1], [held.rows, held.written, held.deleted]
    assert_match(/\Alive-enabled: index step HELD — the write path is the whole-index passages_fts shadow: ~1 rows /,
                 held.line)
    assert_match(/forecast ~3\.6s \(ledger: last run 60m00s over 1,000 rows; scaled for 1\)/, held.line)
    assert held.line.end_with?("Run the index step with: bin/nabu index refresh live-enabled"), held.line
    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
    assert Nabu::Store::Indexer.slice_pending?(fulltext, "live-enabled"), "index doctor lists the held slice"
    fulltext.disconnect

    runner.index_entry("live-enabled") # the named command heals it
    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
    refute Nabu::Store::Indexer.slice_pending?(fulltext, "live-enabled")
    assert_equal 1, fulltext[:passages_fts].where(Sequel.lit("passages_fts MATCH ?", "β")).count
  ensure
    fulltext&.disconnect
    LiveEnabled.reset!
  end

  def test_an_allowed_sync_prices_the_whole_index_shadow_then_runs_it
    runner = shadow_bound_runner
    stages = []
    reporter = Nabu::ProgressReporter.new(on_stage: ->(label, _eta) { stages << label })
    outcome = runner.sync("live-enabled", allow_whole_index: true, progress: reporter)

    assert_equal 1, outcome.indexed
    price = stages.index { |label| label.start_with?("index slice: live-enabled — whole-index shadow ahead: ~1 rows") }
    refute_nil price, stages.inspect
    assert_operator(price, :<, stages.index { |label| label.include?("passages_fts shadow build") })
    assert_equal 2, @ledger[Nabu::Store::StageTimings::TABLE].where(kind: "sync", stage: "fts_shadow").count,
                 "the planted timing plus the run's own (its printed forecast rides beside under its own kind)"
  ensure
    LiveEnabled.reset!
  end

  # The space preflight: an allowed shadow the disk cannot hold is held at
  # its decision, the slice pending, the reason on the progress line.
  def test_an_allowed_shadow_without_disk_room_is_held
    runner = shadow_bound_runner
    stages = []
    reporter = Nabu::ProgressReporter.new(on_stage: ->(label, _eta) { stages << label })
    original = Nabu::Ops::SpaceForecast.method(:free_bytes)
    Nabu::Ops::SpaceForecast.define_singleton_method(:free_bytes) { |_path| 1 }
    outcome = runner.sync("live-enabled", allow_whole_index: true, progress: reporter)

    assert_kind_of Nabu::SyncRunner::IndexHeld, outcome.indexed
    assert(stages.any? { |label| label.match?(/shadow needs ≈ .* short.*; holding the whole-index shadow/) },
           stages.inspect)
  ensure
    Nabu::Ops::SpaceForecast.define_singleton_method(:free_bytes, original) if original
    LiveEnabled.reset!
  end

  # --- the held cjk lane append ----------------------------------------------

  # A source flagged `cjk_index: true` after the lane was built, re-synced
  # unattended with the lane append priced past the inline budget: the
  # shadow's hold rule — the step held before any write, the slice pending,
  # the one command named; that command appends it.
  def test_an_unattended_sync_holds_an_over_budget_cjk_append_and_index_refresh_runs_it
    LiveEnabled.reset!
    make_runner(registry(entry("live-enabled", LiveEnabled, wired: true))).sync("live-enabled") # lane: no flags
    Nabu::Store::StageTimings.record!(@ledger, kind: "sync", scope: "elsewhere", stage: "cjk_append",
                                               seconds: 3_600.0, rows: 1)
    flagged = Nabu::SourceRegistry::Entry.new(slug: "live-enabled", adapter_class_name: LiveEnabled.name,
                                              wired: true, sync_policy: "auto", kind: "source", cjk_index: true)
    runner = make_runner(registry(flagged))
    LiveEnabled.text = "時乘六龍"

    outcome = runner.sync("live-enabled")

    held = outcome.indexed
    assert_kind_of Nabu::SyncRunner::IndexHeld, held
    assert_equal "cjk lane append", held.what
    assert held.line.start_with?("live-enabled: index step HELD — the cjk bigram lane append is past the 15m00s " \
                                 "inline budget: ~1 live passages to append"), held.line
    assert held.line.end_with?("Run the index step with: bin/nabu index refresh live-enabled"), held.line
    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
    assert Nabu::Store::Indexer.slice_pending?(fulltext, "live-enabled"), "index doctor lists the held slice"
    assert_empty fulltext[Nabu::Store::Indexer::CJK_SCOPE_TABLE].select_map(:slug)
    fulltext.disconnect

    runner.index_entry("live-enabled") # the named command: no gate, the append runs
    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
    refute Nabu::Store::Indexer.slice_pending?(fulltext, "live-enabled")
    assert_equal %w[live-enabled], fulltext[Nabu::Store::Indexer::CJK_SCOPE_TABLE].select_map(:slug)
    assert_equal 1, fulltext[:passages_cjk].where(Sequel.lit("passages_cjk MATCH ?", '"六龍"')).count
  ensure
    fulltext&.disconnect
    LiveEnabled.reset!
  end

  def load_report(added: 0, updated: 0, withdrawn: 0, skipped: 0, errored: 0)
    Nabu::Store::LoadReport.new(added: added, updated: updated, withdrawn: withdrawn,
                                skipped: skipped, errored: errored)
  end

  # Force the bulk-load verdict on ONE runner instance (no minitest/mock in
  # this suite — a singleton override, the fold-file diversion pattern): a
  # real 10k-row fixture is impractical, and the threshold logic itself is
  # pinned by test_bulk_load_predicate_fires_above_threshold_only.
  def force_bulk!(runner)
    def runner.bulk_load?(_load_report) = true
  end

  # --- parse-only ---------------------------------------------------------

  def test_parse_only_never_fetches
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1 urn:cts:test:w2])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))

    outcome = runner.sync("breaker", parse_only: true)
    assert_equal 0, BreakerAdapter.fetch_count, "parse-only must never fetch"
    assert_nil outcome.fetch_report
    assert_equal 2, outcome.load_report.added
  end

  # P121-2: the lemma attestation rollups follow the sync (per-source
  # drop-and-reproject) — the language-mix row lands without a rebuild.
  def test_sync_refreshes_the_language_mix_rollup
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1 urn:cts:test:w2])
    make_runner(registry(entry("breaker", BreakerAdapter, wired: true))).sync("breaker", parse_only: true)
    assert_equal %w[grc grc], @db[:language_mix].order(:urn).select_map(:languages)
  end

  # The passage-grain facet slice follows a changed load: a source the
  # shipped facet_map does not rule for passage_fields drops any stale
  # slice it carried (the refresh is wholesale per source).
  def test_sync_refreshes_the_passage_facet_slice
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    runner.sync("breaker", parse_only: true)
    source_id = @db[:sources].where(slug: "breaker").get(:id)
    value_id = @db[:passage_facet_values].insert(source_id: source_id, facet: "subject", value: "stale")
    @db[:passage_facets].insert(value_id: value_id, passage_id: @db[:passages].get(:id))

    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1 urn:cts:test:w2])
    runner.sync("breaker", parse_only: true)
    assert_equal 0, @db[:passage_facet_values].count
    assert_equal 0, @db[:passage_facets].count
  end

  # The lect facet slice follows a changed load too: a source override
  # stages the newly loaded documents at once, so the sync's staging census
  # reads them staged — never "unstaged" until the next builders refresh.
  def test_sync_refreshes_the_lect_facet_slice_before_the_staging_census
    FileUtils.cp_r(Nabu::TestSupport.fixtures("nabu-lects"), File.join(@canonical, "nabu-lects"))
    FileUtils.mkdir_p(File.join(@root, "config"))
    File.write(File.join(@root, "config", "lect_overrides.yml"),
               "sources:\n  breaker:\n    grc: { lect: \"grc:koi\", tier: approximation }\n")
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1 urn:cts:test:w2])
    report = make_runner(registry(entry("breaker", BreakerAdapter, wired: true))).sync("breaker", parse_only: true)

    assert_equal %w[grc:koi grc:koi], @db[:document_facets].where(facet: "lect").select_map(:value)
    assert_equal 0, report.lect_staging.unstaged
    assert_equal 2, report.lect_staging.stageable
  end

  # An override added after a source's last load takes at its next sync
  # even when the load changes nothing: the lect slice is recomputed on
  # every load, so the staging line never reports documents the override
  # already stages as carrying no stage.
  def test_an_unchanged_load_still_refreshes_the_lect_facet_slice
    FileUtils.cp_r(Nabu::TestSupport.fixtures("nabu-lects"), File.join(@canonical, "nabu-lects"))
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1 urn:cts:test:w2])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    assert_equal 2, runner.sync("breaker", parse_only: true).lect_staging.unstaged

    FileUtils.mkdir_p(File.join(@root, "config"))
    File.write(File.join(@root, "config", "lect_overrides.yml"),
               "sources:\n  breaker:\n    grc: { lect: \"grc:koi\", tier: approximation }\n")
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1 urn:cts:test:w2])
    report = make_runner(registry(entry("breaker", BreakerAdapter, wired: true))).sync("breaker", parse_only: true)

    assert_equal 0, report.load_report.added + report.load_report.updated, "the second load changes nothing"
    assert_equal %w[grc:koi grc:koi], @db[:document_facets].where(facet: "lect").select_map(:value)
    assert_equal 0, report.lect_staging.unstaged
  end

  # A source's first load stages its dated documents by date band at once
  # (lect infer-dates --source, run by the sync for its own slug): a Greek
  # text dated 250–100 BCE sits inside Koine's band only, so it reads
  # grc:koi before any rebuild.
  def test_sync_stages_its_own_dated_documents_by_date_band
    FileUtils.cp_r(Nabu::TestSupport.fixtures("nabu-lects"), File.join(@canonical, "nabu-lects"))
    date = { "not_before" => -250, "not_after" => -100, "raw" => "250–100 BCE", "class" => "composition" }
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1 urn:cts:test:w2], doc_metadata: { "date" => date })
    runner = make_runner(registry(entry("cllg-freed", BreakerAdapter, wired: true)))
    report = runner.sync("cllg-freed", parse_only: true)

    assert_equal %w[grc:koi grc:koi], @db[:document_facets].where(facet: "lect").select_map(:value)
    assert_equal 0, report.lect_staging.unstaged
  end

  # The date staging never fails the sync it rides: a journal that cannot
  # be opened leaves the documents loaded, bare, and says so.
  def test_a_failed_date_staging_warns_and_the_sync_stands
    FileUtils.cp_r(Nabu::TestSupport.fixtures("nabu-lects"), File.join(@canonical, "nabu-lects"))
    date = { "not_before" => -250, "not_after" => -100, "raw" => "250–100 BCE", "class" => "composition" }
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1], doc_metadata: { "date" => date })
    runner = make_runner(registry(entry("cllg-freed", BreakerAdapter, wired: true)))
    def runner.open_lect_journal = raise(Sequel::DatabaseError, "journal locked")
    report = nil
    _out, err = capture_io { report = runner.sync("cllg-freed", parse_only: true) }

    assert_equal 1, report.load_report.added
    assert_match(/date staging of cllg-freed skipped: .*journal locked.*lect infer-dates --source cllg-freed/, err)
  end

  # The inline-entity slice follows a changed load the same way: a source
  # off the shipped config/entity_index.yml roster drops any stale slice.
  def test_sync_refreshes_the_entity_index_slice
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    runner.sync("breaker", parse_only: true)
    source_id = @db[:sources].where(slug: "breaker").get(:id)
    name_id = @db[:passage_entity_names].insert(source_id: source_id, type: "person", text: "stale",
                                                search_key: "stale")
    @db[:passage_entities].insert(name_id: name_id, passage_id: @db[:passages].get(:id))

    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1 urn:cts:test:w2])
    runner.sync("breaker", parse_only: true)
    assert_equal 0, @db[:passage_entity_names].count
    assert_equal 0, @db[:passage_entities].count
  end

  # So does the loans posting: a source off Store::LoanIndex's roster
  # drops any stale slice at a changed load.
  def test_sync_refreshes_the_loan_index_slice
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    runner.sync("breaker", parse_only: true)
    passage = @db[:passages].first
    @db[:passage_loans].insert(code_key: "grc", code: "grc", passage_id: passage[:id],
                               document_id: passage[:document_id],
                               source_id: @db[:sources].where(slug: "breaker").get(:id), tokens: 1)

    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1 urn:cts:test:w2])
    runner.sync("breaker", parse_only: true)
    assert_equal 0, @db[:passage_loans].count
  end

  # The catalog-lane twin of the never-started slice (live 2026-11-12,
  # cllg-freed): a first sync whose load LANDED all 6,290 documents but
  # whose process died before the post-load lanes ran left the timeline,
  # facet and kind lanes dark, and every later re-sync's no-op load
  # skipped the lane refresh — dark forever. A no-op load now still
  # refreshes the lanes when the source carries lane ore (date bounds /
  # facet metadata) its lane tables hold no rows for — the same probes
  # `nabu health`'s drift twins read.
  def test_idempotent_resync_heals_catalog_lanes_a_dead_first_sync_never_projected
    date = { "not_before" => -300, "not_after" => -201, "raw" => "c. 3 B.C.", "class" => "composition" }
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1 urn:cts:test:w2],
                          doc_metadata: { "date" => date,
                                          "facets" => { "genre" => { "value" => "epic", "raw" => "Epic." } } })
    runner = make_runner(registry(entry("cllg-freed", BreakerAdapter, wired: true)))
    runner.sync("cllg-freed", parse_only: true)
    assert_equal 2, @db[:document_axes].where(axis_source: "cllg-freed").count, "the first sync projects"

    # The dead-first-sync state: documents landed, lanes never projected.
    @db[:document_axes].delete
    @db[:document_facets].delete

    outcome = runner.sync("cllg-freed", parse_only: true)

    assert_equal 2, outcome.load_report.skipped, "the load itself is still a no-op"
    assert_equal [[-300, -201, "composition"]] * 2,
                 @db[:document_axes].where(axis_source: "cllg-freed").select_map(%i[not_before not_after date_class])
    assert_equal 2, @db[:document_facets].where(facet: "genre").count, "the facet lane healed with it"
  end

  # A facet_map.yml field added for a source whose documents are unchanged
  # (the dacon century facet, 2026-12-23): the re-parse's load is a no-op,
  # and the lane refresh used to skip — the source's facet rows were never
  # projected, so the lect rules keyed on the new facet matched nothing.
  # A mapped facet the source holds no row for, while its documents carry
  # the mapped field, now reads dark and the no-op sync projects it.
  def test_idempotent_resync_projects_a_newly_mapped_metadata_facet
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1 urn:cts:test:w2],
                          doc_metadata: { "deposit" => { "raw" => "17th century" } })
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    runner.sync("breaker", parse_only: true)
    assert_equal 0, @db[:document_facets].where(facet: "century").count

    write_facet_map("breaker" => { "fields" => { "deposit.raw" => "century" } })
    outcome = runner.sync("breaker", parse_only: true)

    assert_equal 2, outcome.load_report.skipped, "the load itself is still a no-op"
    assert_equal ["17th century"] * 2, @db[:document_facets].where(facet: "century").select_map(:value)
    assert_equal 0, counting_metadata_date_refreshes { runner.sync("breaker", parse_only: true) },
                 "once projected, the mapped facet reads lit — no standing cost"
  end

  # A mapped field no document carries is no ore: the probe never fires.
  def test_a_mapped_facet_without_ore_never_reads_dark
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1], doc_metadata: { "title_note" => "x" })
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    runner.sync("breaker", parse_only: true)
    write_facet_map("breaker" => { "fields" => { "date.raw" => "century" } })

    assert_equal(0, counting_metadata_date_refreshes { runner.sync("breaker", parse_only: true) })
  end

  # The kind-map twin (the owner's shelf, 2026-12-28): a kind_map.yml rule
  # added for a source whose documents are unchanged met a no-op load, and
  # the kind rows it rules were never projected. A source the kind map
  # rules that holds no kind row and no kind census row, while a live
  # document carries a field the rule reads, now reads dark and the no-op
  # sync projects it.
  def test_idempotent_resync_projects_a_newly_ruled_kind
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1 urn:cts:test:w2], doc_metadata: { "collection" => "grammars" })
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    runner.sync("breaker", parse_only: true)
    assert_equal 0, @db[:document_facets].where(facet: "kind").count

    write_kind_map("breaker" => { "metadata" => "collection", "map" => { "grammars" => "lexical/grammar" } })
    outcome = runner.sync("breaker", parse_only: true)

    assert_equal 2, outcome.load_report.skipped, "the load itself is still a no-op"
    assert_equal ["lexical/grammar"] * 2, @db[:document_facets].where(facet: "kind").select_map(:value)
    assert_equal 0, counting_metadata_date_refreshes { runner.sync("breaker", parse_only: true) },
                 "once projected, the ruled kind reads lit — no standing cost"
  end

  # The class-place twin: a ruled class place (MetadataDates CLASS_PLACES —
  # the Quran's Meccan / Medinan suras) added for a source whose documents
  # are unchanged met a no-op load, and its dated rows kept no place. A
  # source the rule covers whose axis rows carry no place, while a live
  # document carries the class field, now reads dark and the no-op sync
  # projects the place.
  def test_idempotent_resync_projects_a_newly_ruled_class_place
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1], doc_metadata: { "work" => "Quran", "revelation_type" => "Meccan" })
    runner = make_runner(registry(entry("tanzil", BreakerAdapter, wired: true)))
    runner.sync("tanzil", parse_only: true)
    assert_equal ["Mecca"], @db[:document_axes].select_map(:place_name)
    @db[:document_axes].update(place_name: nil, place_ref: nil) # the rows as built before the rule

    outcome = runner.sync("tanzil", parse_only: true)

    assert_equal 1, outcome.load_report.skipped, "the load itself is still a no-op"
    assert_equal ["Mecca"], @db[:document_axes].select_map(:place_name)
    assert_equal 0, counting_metadata_date_refreshes { runner.sync("tanzil", parse_only: true) },
                 "once projected, the class place reads lit — no standing cost"
  end

  # A load that changed a source drops its findspot-texts stamp, and the
  # sync's end refreshes the table (seconds), so the source reads current
  # again; a no-op load keeps the stamp and refreshes nothing.
  def test_a_changing_load_leaves_the_findspot_texts_current
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1], doc_metadata: { "findspot" => "Sparta" })
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    runner.sync("breaker", parse_only: true)
    Nabu::Store::FindspotTexts.rebuild!(catalog: @db)
    key = "source:#{@db[:sources].where(slug: 'breaker').get(:id)}"
    runner.sync("breaker", parse_only: true)
    refute_empty @db[:findspot_texts_stamps].where(key: key).all, "a no-op load keeps the stamp"

    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1 urn:cts:test:w2], doc_metadata: { "findspot" => "Sparta" })
    runner.sync("breaker", parse_only: true)
    source = @db[:sources].where(slug: "breaker").get(:id)
    assert_includes Nabu::Store::FindspotTexts.stamped(@db), source, "refreshed at the sync's end"
    assert_equal "2", @db[:findspot_texts_stamps].where(key: key).get(:value), "stamped with the new count"
  end

  def write_kind_map(sources)
    FileUtils.mkdir_p(File.join(@root, "config"))
    FileUtils.cp(File.expand_path("../config/kind_classes.yml", __dir__), File.join(@root, "config"))
    File.write(File.join(@root, "config", "kind_map.yml"), { "sources" => sources }.to_yaml)
  end

  def write_facet_map(sources)
    FileUtils.mkdir_p(File.join(@root, "config"))
    File.write(File.join(@root, "config", "facet_map.yml"), { "sources" => sources }.to_yaml)
  end

  # The chronological census rollup follows every sync (as the dictionary
  # statistics do): the synced source's rows re-derive once its date lanes
  # ran; other sources' rows stay; a never-built rollup stays empty.
  def test_sync_refreshes_the_synced_sources_date_census_rows
    date = { "not_before" => -300, "not_after" => -201, "raw" => "c. 3 B.C.", "class" => "composition" }
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1 urn:cts:test:w2], doc_metadata: { "date" => date })
    runner = make_runner(registry(entry("cllg-freed", BreakerAdapter, wired: true)))
    runner.sync("cllg-freed", parse_only: true)
    assert_equal 0, @db[:date_census].count, "a never-built rollup is left for the rebuild to fill"

    other = Nabu::Store::Source.create(slug: "other", name: "o", adapter_class: "X", license_class: "open")
    @db[:date_census].insert(source_id: other.id, century: 5, documents: 9, multi_century: 0)
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1 urn:cts:test:w2 urn:cts:test:w3],
                          doc_metadata: { "date" => date })
    runner.sync("cllg-freed", parse_only: true)
    source_id = @db[:sources].where(slug: "cllg-freed").get(:id)
    assert_equal [[-3, 3]], @db[:date_census].where(source_id: source_id).select_map(%i[century documents])
    assert_equal 9, @db[:date_census].where(source_id: other.id).get(:documents), "other sources untouched"
  end

  # A cross-source date lane re-derives its targets' dates on a witness
  # sync, so their census rows re-derive with it.
  def test_date_census_refresh_covers_the_cross_source_date_lanes
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    assert_equal ["breaker"], runner.send(:date_census_slugs, "breaker")
    assert_equal %w[glaux perseus-greek first1k-greek], runner.send(:date_census_slugs, "glaux")
    assert_equal %w[itkc-catalog okhc itkc], runner.send(:date_census_slugs, "itkc-catalog")
  end

  # The heal is a probe, never a standing cost: a no-op re-sync of a
  # source whose lanes are lit leaves the lane refresh skipped.
  def test_idempotent_resync_with_lit_lanes_skips_the_lane_refresh
    date = { "not_before" => -300, "not_after" => -201, "raw" => "c. 3 B.C." }
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1], doc_metadata: { "date" => date })
    runner = make_runner(registry(entry("cllg-freed", BreakerAdapter, wired: true)))
    runner.sync("cllg-freed", parse_only: true)

    calls = 0
    original = Nabu::Store::TimelineBuilder::MetadataDates.method(:refresh_source!)
    Nabu::Store::TimelineBuilder::MetadataDates.define_singleton_method(:refresh_source!) do |**kwargs|
      calls += 1
      original.call(**kwargs)
    end
    begin
      runner.sync("cllg-freed", parse_only: true)
    ensure
      Nabu::Store::TimelineBuilder::MetadataDates.define_singleton_method(:refresh_source!, original)
    end
    assert_equal 0, calls
  end

  # The lanes-ran marker: a sync whose load landed rows but which died
  # BEFORE its lanes finished leaves a source the ore probes cannot see
  # when its documents carry no date or facet metadata (the kind and
  # entity lanes still project from it). The run row's missing lanes_at
  # says the lanes never ran, so the next no-op re-sync refreshes them —
  # once: its own stamp reads lit from then on.
  def test_resync_heals_lanes_a_dead_sync_never_ran_even_without_lane_ore
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1 urn:cts:test:w2])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    original = Nabu::Store::KindBuilder.method(:refresh_source!)
    Nabu::Store::KindBuilder.define_singleton_method(:refresh_source!) { |**| raise "killed mid-lanes" }
    begin
      assert_raises(RuntimeError) { runner.sync("breaker", parse_only: true) }
    ensure
      Nabu::Store::KindBuilder.define_singleton_method(:refresh_source!, original)
    end
    assert_equal 2, @db[:documents].count, "the load landed"

    assert_equal [1, 0], [counting_metadata_date_refreshes { runner.sync("breaker", parse_only: true) },
                          counting_metadata_date_refreshes { runner.sync("breaker", parse_only: true) }],
                 "the dead sync reads dark once; the healing sync's own stamp reads lit"
  end

  def counting_metadata_date_refreshes
    calls = 0
    original = Nabu::Store::TimelineBuilder::MetadataDates.method(:refresh_source!)
    Nabu::Store::TimelineBuilder::MetadataDates.define_singleton_method(:refresh_source!) do |**kwargs|
      calls += 1
      original.call(**kwargs)
    end
    yield
    calls
  ensure
    Nabu::Store::TimelineBuilder::MetadataDates.define_singleton_method(:refresh_source!, original)
  end

  def test_parse_only_keeps_prior_last_sync_sha
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    BreakerAdapter.fetch_sha = "sha-abc"
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))

    runner.sync("breaker") # real fetch pins sha-abc
    assert_equal "sha-abc", source_row("breaker").last_sync_sha
    assert_equal 1, BreakerAdapter.fetch_count

    BreakerAdapter.fetch_sha = "sha-xyz" # would change the pin if fetched
    runner.sync("breaker", parse_only: true)
    assert_equal 1, BreakerAdapter.fetch_count, "parse-only must not fetch"
    assert_equal "sha-abc", source_row("breaker").last_sync_sha, "parse-only keeps the prior sha"
  end

  # --- the derived place index (P45-6) ------------------------------------

  # A pleiades sync re-derives the catalog place index from the dump it just
  # landed (here: parse-only over an already-present dump — the same seam),
  # so reads never pay the per-invocation JSON load again. The census rides
  # the Outcome for the CLI's report line; every other source stays nil.
  def test_sync_derives_the_place_index_for_a_place_index_producer_module
    dir = File.join(@canonical, "pleiades")
    FileUtils.mkdir_p(dir)
    FileUtils.cp(File.join(Nabu::TestSupport.fixtures("pleiades"), "dump.json"),
                 File.join(dir, "pleiades-places.json"))
    runner = make_runner(registry(entry("pleiades", Nabu::Adapters::Pleiades,
                                        wired: false, sync_policy: "manual", kind: "module")))

    outcome = runner.sync("pleiades", parse_only: true)

    refute outcome.aborted?
    assert_equal 2, outcome.place_index.places, "the honest census rides the Outcome"
    resolver = Nabu::Store::PlaceIndex.resolver(@db) || flunk("sync left the place index underived")
    assert_equal "Sparta", resolver.place("570685").title
  end

  # --- the module delta (module sync summaries) ---------------------------

  # nabu-lects over a local upstream repo (the house local-git pattern; no
  # network): the registry seam is real, only the clone url is redirected.
  class LocalLects < Nabu::Adapters::NabuLects
    class << self
      attr_accessor :upstream
    end

    private

    def repo_url = self.class.upstream
  end

  # A kind: module sync carries a ModuleCensus::Delta for the summary line:
  # the ref before and after the fetch, the changed paths, and the seam
  # census now + at the old blob. Rendering data only — the run row is the
  # same zero-count row as ever.
  def test_a_module_sync_carries_the_ref_movement_and_the_census_delta
    upstream = seed_lects_upstream
    runner = make_runner(registry(entry("nabu-lects", LocalLects, wired: true, sync_policy: "manual",
                                                                  kind: "module")))

    cloned = runner.sync("nabu-lects").module_delta
    assert_nil cloned.before, "a fresh clone has no prior ref"
    assert_equal lects_git(upstream, "rev-parse", "HEAD"), cloned.after
    assert_equal Nabu::TestSupport::RegistryCensus::ANCHORS, cloned.census.first.count

    old_head = lects_git(upstream, "rev-parse", "HEAD")
    path = File.join(upstream, "lects.yml")
    File.write(path, File.read(path).sub(/^scripts:/, "  zzx:\n    name: Test anchor\n\nscripts:"))
    lects_git(upstream, "add", ".")
    lects_git(upstream, "-c", "user.email=t@t", "-c", "user.name=t", "commit", "-q", "-m", "mint zzx")

    moved = runner.sync("nabu-lects")
    delta = moved.module_delta
    assert_equal old_head, delta.before
    assert_equal lects_git(upstream, "rev-parse", "HEAD"), delta.after
    assert_equal ["lects.yml"], delta.changed
    assert_equal [Nabu::TestSupport::RegistryCensus::ANCHORS + 1, Nabu::TestSupport::RegistryCensus::ANCHORS],
                 [delta.census.first.count, delta.previous_census.first.count]
    assert_equal 0, moved.load_report.added, "the load (and so the run row) is untouched"

    unchanged = runner.sync("nabu-lects").module_delta
    assert_equal unchanged.before, unchanged.after
    refute unchanged.moved?

    parse_only = runner.sync("nabu-lects", parse_only: true).module_delta
    refute parse_only.fetched
    assert_equal delta.after, parse_only.before

    fetch_only = runner.sync("nabu-lects", fetch_only: true).module_delta
    assert fetch_only.fetched
    assert_equal fetch_only.before, fetch_only.after
  end

  def test_a_non_module_sync_carries_no_module_delta
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    assert_nil runner.sync("breaker").module_delta
    assert_nil runner.sync("breaker", fetch_only: true).module_delta
  end

  # The OSL sign concordances follow the osl cone: the module mints no
  # documents, so the post-sync hook (never a load gate) re-derives them.
  def test_an_osl_parse_only_sync_re_derives_the_sign_concordances
    osl = File.join(@canonical, "osl")
    FileUtils.mkdir_p(File.join(osl, "00lib"))
    FileUtils.cp(File.join(Nabu::TestSupport.fixtures("osl"), "osl.asl"), File.join(osl, "00lib"))
    FileUtils.cp_r(File.join(Nabu::TestSupport.fixtures("osl"), "00etc"), osl)
    runner = make_runner(registry(entry("osl", Nabu::Adapters::Osl, wired: true, kind: "module")))

    runner.sync("osl", parse_only: true)
    assert_equal ["331"], @db[:sign_concordances].where(oid: "o0002834", scheme: "Labat").select_map(:value)
  end

  # The Han dictionary keys follow the unihan cone: a parse-only sync
  # re-derives them from the held members.
  def test_a_unihan_parse_only_sync_re_derives_the_han_keys
    FileUtils.cp_r(Nabu::TestSupport.fixtures("unihan"), File.join(@canonical, "unihan"))
    runner = make_runner(registry(entry("unihan", Nabu::Adapters::Unihan, wired: true)))

    runner.sync("unihan", parse_only: true)
    assert_equal ["14913"], @db[:han_keys].where(codepoint: "棄".ord, field: "kMorohashi").select_map(:value)
  end

  # The LiLa dump feeds define's Latin form table: a sync of the module
  # rebuilds that lane when the dump moved (never a load gate — the
  # module mints no documents); any other source leaves the file alone.
  def test_a_lila_sync_builds_the_latin_form_table
    lila = File.join(@canonical, "lila", "rdf")
    FileUtils.mkdir_p(lila)
    FileUtils.cp(File.join(Nabu::TestSupport.fixtures("lila"), "rdf", "lemmaBank.ttl"), lila)
    path = config.form_tables_path
    runner = make_runner(registry(entry("lila", Nabu::Adapters::Lila, wired: true, kind: "module"),
                                  entry("breaker", BreakerAdapter, wired: true)))
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner.sync("breaker")
    assert_equal :unbuilt, Nabu::Query::FormTables.status("lat", path: path, canonical_dir: @canonical),
                 "an unrelated sync builds nothing"

    runner.sync("lila", parse_only: true)
    assert_equal :fresh, Nabu::Query::FormTables.status("lat", path: path, canonical_dir: @canonical)
    refute_empty Nabu::Query::FormTables.resolver("lat", path: path, canonical_dir: @canonical).lookup("eclypsans")
  end

  def test_sync_of_an_ordinary_source_derives_no_place_index
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    outcome = runner.sync("breaker")
    assert_nil outcome.place_index
    refute Nabu::Store::PlaceIndex.populated?(@db)
  end

  # --- success bookkeeping ------------------------------------------------

  def test_success_updates_last_sync_at_and_sha
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    BreakerAdapter.fetch_sha = "sha-head"
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))

    runner.sync("breaker")
    row = source_row("breaker")
    refute_nil row.last_sync_at
    assert_equal "sha-head", row.last_sync_sha
    assert_equal "succeeded", last_run_status
  end

  # P50-r1 (owner ruling D50-a): every successful sync records the canonical
  # cone identity its load derived from — the last-INGEST record the
  # `nabu data build` stale-ingest guard compares against the cone's current
  # state. A --parse-only run re-derives from the tree on disk, so the record
  # follows the tree, not the last fetch.
  def test_success_records_the_ingest_identity_of_the_canonical_tree
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    workdir = File.join(@canonical, "breaker")
    FileUtils.mkdir_p(workdir)
    File.write(File.join(workdir, "a.txt"), "alpha\n")
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))

    runner.sync("breaker")
    assert_equal Nabu::DerivationFingerprint.canonical_identity(workdir),
                 source_row("breaker")[:last_ingest_identity]

    File.write(File.join(workdir, "a.txt"), "alpha changed\n")
    runner.sync("breaker", parse_only: true)
    assert_equal Nabu::DerivationFingerprint.canonical_identity(workdir),
                 source_row("breaker")[:last_ingest_identity],
                 "parse-only re-ingests the on-disk tree, so the record must follow it"
  end

  # --- per-repo pins in the history ledger (P6-3, moved by P7-1) ----------

  def test_multi_repo_sync_records_a_ledger_pin_per_repo
    MultiRepoAdapter.reset!(repos: {
                              "https://github.com/acme/one" => "sha-one",
                              "https://github.com/acme/two" => "sha-two"
                            })
    runner = make_runner(registry(entry("multi", MultiRepoAdapter, wired: true)))
    runner.sync("multi")

    assert_equal({ "https://github.com/acme/one" => "sha-one",
                   "https://github.com/acme/two" => "sha-two" }, ledger_pins("multi"))
  end

  def test_resync_upserts_shas_and_removes_stale_pins
    source = "multi"
    MultiRepoAdapter.reset!(repos: {
                              "https://github.com/acme/one" => "sha-one",
                              "https://github.com/acme/two" => "sha-two"
                            })
    runner = make_runner(registry(entry(source, MultiRepoAdapter, wired: true)))
    runner.sync(source)

    # A probe recorded a license baseline on the "one" pin; a sync must not wipe it.
    Nabu::Store::Pin.first(repo_url: "https://github.com/acme/one")
                    .update(license_baseline_sha256: "baseline-one")

    # Next manifest advances "one" and drops "two" entirely.
    MultiRepoAdapter.repos = { "https://github.com/acme/one" => "sha-one-v2" }
    runner.sync(source)

    assert_equal({ "https://github.com/acme/one" => "sha-one-v2" }, ledger_pins(source),
                 "the vanished repo's stale pin must be removed")
    kept = Nabu::Store::Pin.first(repo_url: "https://github.com/acme/one")
    assert_equal "baseline-one", kept.license_baseline_sha256, "upsert must preserve the license baseline"
  end

  # P7-1: single-repo sources pin their one declared repo in the ledger too
  # (pre-P7-1 they pinned only sources.last_sync_sha, which rebuild wiped).
  def test_single_repo_sync_pins_its_declared_repo
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    BreakerAdapter.fetch_sha = "sha-head"
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    runner.sync("breaker")

    assert_equal({ "https://example.invalid/breaker" => "sha-head" }, ledger_pins("breaker"),
                 "the pin is keyed by the same url the remote probe ls-remotes")
  end

  def test_parse_only_leaves_ledger_pins_untouched
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    BreakerAdapter.fetch_sha = "sha-abc"
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    runner.sync("breaker")
    assert_equal({ "https://example.invalid/breaker" => "sha-abc" }, ledger_pins("breaker"))

    BreakerAdapter.fetch_sha = "sha-xyz"
    runner.sync("breaker", parse_only: true)
    assert_equal({ "https://example.invalid/breaker" => "sha-abc" }, ledger_pins("breaker"),
                 "no fetch, no re-pin")
  end

  # The retrieval date rides the pin: a fetching sync stamps it, a
  # parse-only sync (nothing retrieved) leaves it.
  def test_a_fetching_sync_dates_its_pin_and_parse_only_keeps_the_date
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    runner.sync("breaker")
    fetched = Nabu::Store::Pin.first(source_slug: "breaker").fetched_at
    assert_match(/\A\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z\z/, fetched, "ISO 8601 UTC")

    @ledger[:pins].where(source_slug: "breaker").update(fetched_at: "2026-01-02T00:00:00Z")
    runner.sync("breaker", parse_only: true)
    assert_equal "2026-01-02T00:00:00Z", Nabu::Store::Pin.first(source_slug: "breaker").fetched_at
  end

  # Every sync ends by recording the library state in the ledger (a row
  # only when the state moved), so a citation can name it and its date.
  def test_a_sync_records_the_library_state_when_it_moves
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    runner.sync("breaker")
    assert_equal 1, @ledger[:library_states].count
    row = @ledger[:library_states].first
    assert_equal Nabu::Ops::LibraryState.compute(catalog: @db, ledger: @ledger), row[:state_id]
    assert_equal "sync breaker", row[:trigger]

    runner.sync("breaker", parse_only: true) # nothing changed
    assert_equal 1, @ledger[:library_states].count, "an unchanged state records nothing"

    BreakerAdapter.urns = %w[urn:cts:test:w1 urn:cts:test:w2]
    runner.sync("breaker", parse_only: true)
    assert_equal 2, @ledger[:library_states].count, "an added document moves the state"
  end

  # --- errors -------------------------------------------------------------

  def test_unknown_slug_raises_validation_error
    error = assert_raises(Nabu::ValidationError) { make_runner(registry).sync("nope") }
    assert_match(/unknown source/i, error.message)
  end

  def test_fetch_error_propagates_and_records_failed_run
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    BreakerAdapter.fetch_error = true
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))

    assert_raises(Nabu::FetchError) { runner.sync("breaker") }
    assert_equal "failed", last_run_status
    assert_equal 0, live_docs, "a failed fetch loads nothing"
  end

  # --- the run row closes at OPERATION end --------------------------------

  # The process dies in the index slice — after the load committed, before
  # the sync finished. The row used to read "succeeded" already (it closed
  # at load end), so the only honest instrument was a slice probe. Now the
  # row itself says so: still running, the load's counts and loaded_at
  # stamped, no finished_at.
  def test_a_sync_killed_in_the_index_slice_leaves_an_open_row
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1 urn:cts:test:w2])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))

    assert_raises(Interrupt) do
      swapping_singleton(Nabu::Store::Indexer, :refresh_source!, ->(*, **) { raise Interrupt }) do
        runner.sync("breaker")
      end
    end

    run = Nabu::Store::Run.order(:id).last
    assert_equal "running", run.status, "a sync killed mid-index never reads succeeded"
    refute_nil run.loaded_at
    assert_nil run.finished_at
    assert_equal 2, run.added, "the load's counts are on the row — it landed"
  end

  # A post-load stage that RAISES (rather than dying) closes the row failed,
  # naming the stage boundary — the load landed, the operation did not.
  def test_a_sync_whose_index_slice_raises_closes_its_row_failed
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))

    assert_raises(Nabu::Error) do
      swapping_singleton(Nabu::Store::Indexer, :refresh_source!, ->(*, **) { raise Nabu::Error, "slice boom" }) do
        runner.sync("breaker")
      end
    end

    run = Nabu::Store::Run.order(:id).last
    assert_equal "failed", run.status
    assert_match(/after the load: slice boom/, run.notes)
  end

  # A dead index step heals itself: the inline step that raises is
  # announced and re-run once over the slice it left; the sync succeeds.
  def test_an_inline_index_step_that_fails_once_heals_itself
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    original = Nabu::Store::Indexer.method(:refresh_source!)
    calls = 0
    stages = []
    reporter = Nabu::ProgressReporter.new(on_stage: ->(label, _eta) { stages << label })
    flaky = lambda do |**kwargs|
      calls += 1
      raise Nabu::Error, "slice boom" if calls == 1

      original.call(**kwargs)
    end
    outcome = swapping_singleton(Nabu::Store::Indexer, :refresh_source!, flaky) do
      runner.sync("breaker", progress: reporter)
    end

    assert_equal 2, calls, "exactly one retry"
    assert_equal 1, outcome.indexed
    healed = /\Aindex heal: breaker — the index step failed \(slice boom\); retrying it once/
    assert(stages.any? { |label| label.match?(healed) }, stages.inspect)
    assert_equal "succeeded", last_run_status
  end

  def test_an_inline_index_step_that_fails_twice_names_the_heal_command
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    calls = 0
    error = assert_raises(Nabu::SyncRunner::IndexStepFailed) do
      swapping_singleton(Nabu::Store::Indexer, :refresh_source!, lambda { |**|
        calls += 1
        raise Nabu::Error, "slice boom"
      }) { runner.sync("breaker") }
    end

    assert_equal 2, calls, "one retry, never more"
    assert_match(/\Aslice boom — the index step failed again after one heal retry; /, error.message)
    assert_match(%r{heal with: bin/nabu index refresh breaker\z}, error.message)
  end

  def test_a_healthy_sync_closes_its_row_succeeded_with_both_stamps
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    make_runner(registry(entry("breaker", BreakerAdapter, wired: true))).sync("breaker")

    run = Nabu::Store::Run.order(:id).last
    assert_equal "succeeded", run.status
    refute_nil run.loaded_at
    refute_nil run.finished_at
    assert_operator run.finished_at, :>=, run.loaded_at
  end

  # --- fulltext auto-indexing (P4-1) --------------------------------------

  # A successful sync reindexes the corpus into the fulltext db: the passages
  # just loaded are findable via FTS5 MATCH, and the count rides in the Outcome.
  def test_sync_populates_the_fulltext_index
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1 urn:cts:test:w2])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))

    outcome = runner.sync("breaker")
    assert_equal 2, outcome.indexed, "the Outcome carries the indexed count"

    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
    assert_equal 2, fulltext[:passages_fts].count
    hits = fulltext[:passages_fts].where(Sequel.lit("passages_fts MATCH ?", "α")).all
    assert_equal 2, hits.size, "the loaded passages are searchable"
  ensure
    fulltext&.disconnect
  end

  # Migration 054: the O(1) accounting row after a sync — counts moved in
  # the load's transactions, the slice's membership recorded by the reindex
  # hook, nothing behind; an idempotent resync (reindex skipped) leaves the
  # row byte-identical.
  def test_sync_maintains_the_source_aggregates_row
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1 urn:cts:test:w2])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    runner.sync("breaker")

    source_id = Nabu::Store::Source.first(slug: "breaker").id
    row = Nabu::Store::SourceAggregates.fetch(@db, source_id)
    assert_equal [2, 2, 2, false], [row.documents_count, row.passages_count, row.fts_member_count, row.fts_behind]
    refute_nil row.last_index_refresh_at
    before = @db[:source_aggregates].all

    runner.sync("breaker")

    assert_equal before, @db[:source_aggregates].all, "an idempotent resync moves nothing"
  end

  # A deferred-index source's sync lands rows and skips the slice: the row
  # reads behind (no probe needed) until `nabu index refresh` clears it.
  def test_deferred_sync_reads_behind_until_the_index_refresh
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner = make_runner(registry(deferred_entry("breaker", BreakerAdapter)))
    runner.sync("breaker")
    source_id = Nabu::Store::Source.first(slug: "breaker").id
    assert Nabu::Store::SourceAggregates.fetch(@db, source_id).fts_behind

    runner.index_entries(["breaker"])

    row = Nabu::Store::SourceAggregates.fetch(@db, source_id)
    assert_equal [1, false], [row.fts_member_count, row.fts_behind]
  end

  # The first-ever-index fallback: a sync against a fulltext file without
  # the incremental tables runs the FULL Indexer.rebuild!, which indexes
  # every source — so every aggregates row is stamped current, not just
  # the synced source's (a deferred source synced earlier stops reading
  # behind once the full build has indexed it).
  def test_the_full_rebuild_fallback_stamps_every_source_current
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1 urn:cts:test:w2])
    LiveEnabled.reset!
    runner = make_runner(registry(deferred_entry("breaker", BreakerAdapter),
                                  entry("live-enabled", LiveEnabled, wired: true)))
    runner.sync("breaker")
    deferred_id = Nabu::Store::Source.first(slug: "breaker").id
    assert Nabu::Store::SourceAggregates.fetch(@db, deferred_id).fts_behind
    refute File.exist?(config.fulltext_path), "no index yet: the next sync takes the fallback"

    runner.sync("live-enabled")

    deferred = Nabu::Store::SourceAggregates.fetch(@db, deferred_id)
    assert_equal [2, false], [deferred.fts_member_count, deferred.fts_behind],
                 "the full build indexed the deferred source too"
    synced = Nabu::Store::SourceAggregates.fetch(@db, Nabu::Store::Source.first(slug: "live-enabled").id)
    assert_equal [1, false], [synced.fts_member_count, synced.fts_behind]
  end

  # The same fallback behind `nabu index refresh` (index_entries).
  def test_the_index_refresh_fallback_stamps_every_source_current
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1 urn:cts:test:w2])
    LiveEnabled.reset!
    runner = make_runner(registry(deferred_entry("breaker", BreakerAdapter),
                                  deferred_entry("live-enabled", LiveEnabled)))
    runner.sync("breaker")
    runner.sync("live-enabled")

    runner.index_entries(["live-enabled"])

    other = Nabu::Store::SourceAggregates.fetch(@db, Nabu::Store::Source.first(slug: "breaker").id)
    assert_equal [2, false], [other.fts_member_count, other.fts_behind]
  end

  # The sync's index writer (and `nabu index refresh`, which rides the
  # same reindex!) opens the fulltext with the index-writer cache profile.
  def test_reindex_opens_the_fulltext_with_the_index_writer_profile
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    profiles = []
    original = Nabu::Store.method(:connect_fulltext)
    Nabu::Store.define_singleton_method(:connect_fulltext) do |url, **kwargs|
      profiles << kwargs[:writer_profile]
      original.call(url, **kwargs)
    end
    begin
      runner.sync("breaker")
    ensure
      Nabu::Store.define_singleton_method(:connect_fulltext, original)
    end

    assert_includes profiles, :index, "the reindex writer asks for the index-writer profile"
  end

  # --parse-only still reindexes (content may have changed).
  def test_parse_only_sync_reindexes
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))

    outcome = runner.sync("breaker", parse_only: true)
    assert_equal 1, outcome.indexed

    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
    assert_equal 1, fulltext[:passages_fts].count
  ensure
    fulltext&.disconnect
  end

  # P110-1 (the P109-5 FTS-storm root fix): a sync whose load changed
  # NOTHING passage-visible — a metadata-only reconcile, or a pure
  # idempotent re-parse — must not rewrite the source's FTS slice at all.
  # The Indexer spy proves no entry point fires; the facet/timeline lanes
  # still refresh (metadata-only counts as updated, and those lanes read
  # the metadata that just changed).
  def test_metadata_only_sync_skips_the_reindex
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    runner.sync("breaker")

    BreakerAdapter.doc_metadata = { "bu" => "史部" }
    outcome = forbidding_index_work { runner.sync("breaker") }

    refute outcome.aborted?
    assert_equal 1, outcome.load_report.updated
    assert_equal 0, outcome.load_report.revised
    assert_nil outcome.indexed, "a metadata-only sync carries no index count"

    # The metadata landed even though the index was left alone.
    row = Nabu::Store::Document.first(urn: "urn:cts:test:w1")
    assert_equal({ "bu" => "史部" }, JSON.parse(row.metadata_json))
    # The FTS slice from the first sync still serves.
    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
    assert_equal 1, fulltext[:passages_fts].count
  ensure
    fulltext&.disconnect
  end

  # --fetch-only (the --parse-only mirror): update canonical through the
  # fetch stage — breaker, attic, run row, source-state pin — then stop.
  # No parse, no load, no index work: the parse rides a later sync or
  # rebuild (the taint-before-rebuild sequencing this flag exists for).
  def test_fetch_only_updates_canonical_and_defers_the_parse
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))

    outcome = forbidding_index_work { runner.sync("breaker", fetch_only: true) }

    refute outcome.aborted?
    refute_nil outcome.fetch_report, "the fetch stage ran"
    assert_equal 1, BreakerAdapter.fetch_count
    assert_nil outcome.load_report, "parse and load are deferred"
    assert_nil outcome.indexed, "no index work on a fetch-only sync"
    assert_equal 0, Nabu::Store::Document.count, "nothing loaded"
    run = Nabu::Store::Run.order(:id).last
    assert_equal "succeeded", run.status, "the fetch is bookkept as its own run"

    # The deferred parse: a later parse-only sync loads the fetched snapshot.
    deferred = runner.sync("breaker", parse_only: true)
    assert_equal 1, deferred.load_report.added
    assert_equal 1, BreakerAdapter.fetch_count, "parse-only re-fetched nothing"
  end

  def test_fetch_only_contradicts_parse_only
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))

    assert_raises(Nabu::ValidationError) do
      runner.sync("breaker", parse_only: true, fetch_only: true)
    end
  end

  def test_fetch_only_propagates_fetch_errors_and_records_the_failed_run
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))

    BreakerAdapter.fetch_error = true
    assert_raises(Nabu::FetchError) { runner.sync("breaker", fetch_only: true) }

    run = Nabu::Store::Run.order(:id).last
    assert_equal "failed", run.status, "the fetch failure is bookkept like any sync's"
  end

  def test_idempotent_resync_skips_the_reindex
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    runner.sync("breaker")

    outcome = forbidding_index_work { runner.sync("breaker") }

    refute outcome.aborted?
    assert_equal 1, outcome.load_report.skipped
    assert_nil outcome.indexed
  end

  # The prepared sample strata: a re-sync that changed nothing keeps them
  # current; one that loads a new document stales that source alone.
  def test_only_a_changing_sync_stales_the_prepared_strata
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    runner.sync("breaker")
    db = Nabu::Store::Source.db
    Nabu::Store::PassageStrata.rebuild!(catalog: db)
    assert Nabu::Store::PassageStrata.state(db).ready

    runner.sync("breaker")
    assert_empty Nabu::Store::PassageStrata.state(db).stale

    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1 urn:cts:test:w2])
    runner.sync("breaker")
    assert_equal %w[breaker], Nabu::Store::PassageStrata.state(db).stale.map(&:last)
  end

  # Both prepared tables (the sample strata and the century terms) keep a
  # stamp per source: a sync that changes one source stales that source
  # alone, never another source the sync did not load.
  def test_a_changing_sync_of_one_source_leaves_the_other_sources_stamps
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    OkLive.reset!
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true), entry("ok-live", OkLive, wired: true)))
    runner.sync("breaker")
    runner.sync("ok-live")
    db = Nabu::Store::Source.db
    db[:documents].select_map(:id).each do |id|
      db[:document_axes].insert(document_id: id, not_before: 100, not_after: 150, precision: "x", axis_source: "hgv")
    end
    # The index refreshes of the build lie a day back, so a later refresh
    # of any source reads as a move even inside the test's one second.
    db[:source_aggregates].update(last_index_refresh_at: Time.now - 86_400)
    Nabu::Store::PassageStrata.rebuild!(catalog: db)
    Nabu::Store::CenturyWords.rebuild!(catalog: db, fulltext_path: config.fulltext_path)
    built = Nabu::Store::CenturyTermWords.rebuild!(catalog: db, fulltext_path: config.fulltext_path, floor: 1,
                                                   sample_step: 1)
    assert_nil built.problem
    assert_empty Nabu::Store::PassageStrata.state(db).stale
    assert_empty Nabu::Store::CenturyTermWords.stale_sources(db)

    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1 urn:cts:test:w2])
    runner.sync("breaker")
    runner.sync("ok-live") # a re-sync that changes nothing

    assert_equal %w[breaker], Nabu::Store::PassageStrata.state(db).stale.map(&:last)
    breaker = db[:sources].where(slug: "breaker").get(:id)
    assert_equal [breaker], Nabu::Store::CenturyTermWords.stale_sources(db).keys
  end

  # alignment_refs = f(catalog, config/alignments.yml): wiring a held
  # document as a new witness changes no passage byte, so the next sync's
  # P110-1 skip used to leave the registry edit unmaterialized forever. The
  # registry fingerprint makes that sync rebuild the alignment refs — and
  # ONLY them (the slice entry points stay forbidden).
  def test_an_idempotent_resync_materializes_a_changed_alignment_registry
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    alignments = File.join(@root, "alignments.yml")
    runner = make_runner_with_alignments(alignments)
    runner.sync("breaker")

    outcome = forbidding_index_work { runner.sync("breaker") }
    assert_nil outcome.indexed, "unchanged registry + unchanged content: the skip stands"

    File.write(alignments, <<~YAML)
      mark:
        witnesses:
          - label: breaker
            extractor: cts-verse
            documents:
              MARK: urn:cts:test:w1
    YAML
    rebuilt = 0
    outcome = forbidding_index_work(except: [Nabu::Store::AlignmentIndexer, :rebuild!]) do
      spy_alignment_rebuilds(-> { rebuilt += 1 }) { runner.sync("breaker") }
    end

    assert_nil outcome.indexed, "the FTS slice stays skipped"
    assert_equal 1, rebuilt, "the registry edit rebuilt the alignment refs once"
    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
    assert_equal ["MARK 1"], fulltext[:alignment_refs].select_map(:ref)
    fulltext.disconnect

    forbidding_index_work { runner.sync("breaker") }
  end

  # P111-1b (the SQLITE_FULL crash): a slice refresh that died mid-way
  # leaves the index behind the catalog, and the next idempotent re-sync's
  # load changes nothing — the P110-1 skip would freeze the staleness in
  # place. The fulltext file's own slice-pending marker overrides the skip,
  # and the refresh heals the partial slice.
  def test_idempotent_resync_reindexes_when_the_slice_is_pending
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    runner.sync("breaker")
    BreakerAdapter.urns = %w[urn:cts:test:w1 urn:cts:test:w2]
    runner.sync("breaker") # a real refresh — mints the slice marker

    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
    begin
      fulltext[Nabu::Store::Indexer::SLICE_REFRESHES_TABLE]
        .where(slug: "breaker").update(finished_at: nil)
    ensure
      fulltext.disconnect
    end

    outcome = runner.sync("breaker")

    assert_equal 2, outcome.load_report.skipped, "the load itself is still a no-op"
    assert_equal 2, outcome.indexed,
                 "a pending (crashed) slice must refresh despite the no-op load"
  end

  # The pending marker's blind spot (live 2026-10-14): a sync whose load
  # LANDS rows but dies BEFORE the reindex step ever starts mints no
  # slice row at all (the marker is written at refresh start), so the
  # pending check sees nothing and the P110-1 skip freezes a
  # never-indexed source out of search forever. The skip now also probes
  # the index for the source's max live passage id — absent means the
  # index is behind the catalog regardless of markers.
  def test_idempotent_resync_reindexes_when_the_slice_never_started
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    runner.sync("breaker")

    # Simulate the load-landed-reindex-never-ran state: the source's fts
    # rows gone AND no slice row (not a pending one — none at all). A
    # reindex that never ran wrote no sidecar sha either (the sidecar is
    # never ahead of the index), so the row is unrecorded too — the state
    # the heal's sidecar diff reads.
    max_id = Nabu::Store::Passage.dataset.max(:id)
    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
    begin
      fulltext[:passages_fts].where(rowid: max_id).delete
      fulltext[Nabu::Store::Indexer::ROW_SHAS_TABLE].where(rowid: max_id).delete
      if fulltext.table_exists?(Nabu::Store::Indexer::SLICE_REFRESHES_TABLE)
        fulltext[Nabu::Store::Indexer::SLICE_REFRESHES_TABLE]
          .where(slug: "breaker").delete
      end
    ensure
      fulltext.disconnect
    end

    outcome = runner.sync("breaker")

    assert_equal 1, outcome.load_report.skipped, "the load itself is still a no-op"
    assert_equal 1, outcome.indexed,
                 "a never-indexed slice must refresh despite the no-op load"
    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
    begin
      assert_equal 1, fulltext[:passages_fts].where(rowid: max_id).count,
                   "the refresh healed the missing row"
    ensure
      fulltext.disconnect
    end
  end

  # P112-1: a content-bearing resync refreshes at the DELTA grain —
  # only the rows the load changed are rewritten. The proof is a tampered
  # fts row of an UNCHANGED passage: the old slice rewrite would heal it
  # (it rewrote everything); the delta refresh must leave it alone while
  # the new passage lands and is searchable.
  def test_resync_refreshes_at_the_delta_grain
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1 urn:cts:test:w2])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    runner.sync("breaker")

    tampered = Nabu::Store::Passage.first(urn: "urn:cts:test:w1:1").id
    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
    begin
      fulltext[:passages_fts].where(rowid: tampered).delete
    ensure
      fulltext.disconnect
    end

    BreakerAdapter.urns = %w[urn:cts:test:w1 urn:cts:test:w2 urn:cts:test:w3]
    outcome = runner.sync("breaker")

    assert_equal 3, outcome.indexed, "the count stays the source's live total"
    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
    begin
      rowids = fulltext[:passages_fts].select_map(Sequel.lit("rowid"))

      refute_includes rowids, tampered,
                      "the unchanged passage's row was not rewritten — the refresh worked the delta"
      fresh = Nabu::Store::Passage.first(urn: "urn:cts:test:w3:1").id

      assert_includes rowids, fresh, "the added passage landed"
    ensure
      fulltext.disconnect
    end
  end

  # A DELETED index file (the sanctioned "drop the file and re-run"
  # recovery) must never be skipped over: the no-op load would otherwise
  # win and the fallback full rebuild never fires (the live 2026-10-01
  # recovery no-op).
  def test_idempotent_resync_rebuilds_when_the_index_file_is_missing
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    runner.sync("breaker")

    File.delete(config.fulltext_path)
    outcome = runner.sync("breaker")

    assert_equal 1, outcome.load_report.skipped, "the load itself is still a no-op"
    assert_equal 1, outcome.indexed, "a missing index serves nothing — never skip, rebuild"
    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
    begin
      assert_equal 1, fulltext[:passages_fts].count, "the fallback rebuild recreated the index"
    ensure
      fulltext.disconnect
    end
  end

  # A content change keeps the reindex, of course — the skip gate must
  # never eat a real revision.
  def test_content_change_still_reindexes
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    runner.sync("breaker")

    BreakerAdapter.urns = %w[urn:cts:test:w1 urn:cts:test:w2]
    outcome = runner.sync("breaker")

    assert_equal 2, outcome.indexed
  end

  # A tripped breaker loads nothing and its Outcome has no index count.
  def test_aborted_sync_reports_no_index_count
    urns = (1..5).map { |i| "urn:cts:test:w#{i}" }
    BreakerAdapter.reset!(urns: urns)
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    runner.sync("breaker")

    BreakerAdapter.urns = urns.first(2) # would withdraw 3 of 5 → trips
    aborted = runner.sync("breaker")
    assert aborted.aborted?
    assert_nil aborted.indexed
  end

  # --- incremental per-source indexing (P26-5) -----------------------------

  # Every Indexer entry point a sync could reach — the inert-sync spy pins
  # them ALL. (Minitest 6 ships no stub/mock, so the spy is a hand-rolled
  # singleton-method swap, restored in ensure.)
  INDEXER_ENTRY_POINTS = [
    [Nabu::Store::Indexer, :rebuild!],
    [Nabu::Store::Indexer, :refresh_source!],
    [Nabu::Store::Indexer, :rebuild_trigram!],
    [Nabu::Store::AlignmentIndexer, :rebuild!],
    [Nabu::Store::ReflexRootsIndexer, :rebuild!]
  ].freeze

  def spy_alignment_rebuilds(on_call)
    original = Nabu::Store::AlignmentIndexer.method(:rebuild!)
    Nabu::Store::AlignmentIndexer.define_singleton_method(:rebuild!) do |**kwargs|
      on_call.call
      original.call(**kwargs)
    end
    yield
  ensure
    Nabu::Store::AlignmentIndexer.define_singleton_method(:rebuild!, original)
  end

  def make_runner_with_alignments(path)
    cfg = Nabu::Config.new(canonical_dir: @canonical, db_dir: @root, sources_path: "(n/a)",
                           config_path: File.join(@root, "config", "nabu.yml"), alignments_path: path)
    Nabu::SyncRunner.new(config: cfg, registry: registry(entry("breaker", BreakerAdapter, wired: true)),
                         db: @db, ledger: @ledger)
  end

  def forbidding_index_work(except: nil)
    originals = (INDEXER_ENTRY_POINTS - [except]).map do |mod, name|
      original = mod.method(name)
      mod.define_singleton_method(name) do |*_args, **_kwargs|
        raise "#{mod}.#{name} invoked — index work is forbidden for an index-inert sync"
      end
      [mod, name, original]
    end
    yield
  ensure
    originals&.each { |mod, name, original| mod.define_singleton_method(name, original) }
  end

  # --- index_policy: deferred (P168, the ndl-kotenseki hang) -------------
  # A paced-crawl citizen's sync loads its documents and SKIPS every inline
  # index step — no slice refresh, no heal probe, no alignment-registry
  # refresh — announcing the deferral; `nabu index refresh <slug>` runs it.

  def deferred_entry(slug, klass)
    Nabu::SourceRegistry::Entry.new(slug: slug, adapter_class_name: klass.name, wired: true,
                                    sync_policy: "manual", index_policy: "deferred")
  end

  def test_deferred_index_policy_sync_skips_index_work_and_announces
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1 urn:cts:test:w2])
    runner = make_runner(registry(deferred_entry("breaker", BreakerAdapter)))
    stages = []
    reporter = Nabu::ProgressReporter.new(on_stage: ->(label, _eta) { stages << label })

    outcome = forbidding_index_work { runner.sync("breaker", progress: reporter) }

    refute outcome.aborted?
    assert_equal 2, outcome.load_report.added, "the documents still load"
    assert_equal :deferred, outcome.indexed, "the Outcome names the deferral"
    assert_includes stages, "index deferred: breaker — run bin/nabu index refresh breaker"
    refute File.exist?(config.fulltext_path), "no index file is touched — not even the heal probe"
  end

  # The wave cycle: a deferred wave's sync leaves the slice BEHIND — the
  # visible staleness the P111-1b probe (and so index doctor / health)
  # reads — and the explicit refresh catches the slice up through the
  # sync path's own announced, timed stages.
  def test_index_entry_runs_the_deferred_slice_refresh
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner = make_runner(registry(deferred_entry("breaker", BreakerAdapter)))
    runner.sync("breaker")
    assert_equal 1, runner.index_entry("breaker"), "the first refresh bootstraps the index"

    BreakerAdapter.urns = %w[urn:cts:test:w1 urn:cts:test:w2]
    assert_equal :deferred, runner.sync("breaker").indexed
    assert slice_behind?, "the deferred wave's new rows are not yet indexed — and that reads as behind"

    stages = []
    reporter = Nabu::ProgressReporter.new(on_stage: ->(label, _eta) { stages << label })
    indexed = runner.index_entry("breaker", progress: reporter)

    assert_equal 2, indexed, "the refresh reports the source's live passage count"
    assert_includes stages, "index slice: breaker (fts + lemma rows)",
                    "the explicit refresh rides the sync path's stage announcements"
    refute slice_behind?, "the refresh caught the slice up"
    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
    begin
      assert_equal 2, fulltext[:passages_fts].where(Sequel.lit("passages_fts MATCH ?", "α")).count
    ensure
      fulltext.disconnect
    end
    refute_nil Nabu::Store::StageTimings.last(@ledger, kind: "sync", scope: "breaker", stage: "index_slice"),
               "the refresh records the sync path's stage timings"
  end

  # The deferred refresh works the SIDECAR DIFF, not the whole slice: a
  # load that only added a document touches only that document's rows.
  # The proof is a tampered fts row of an UNCHANGED passage (its sidecar
  # sha left standing): a whole-slice rewrite would restore it; the diff
  # grain must leave it alone while the added passage lands.
  def tampered_deferred_refresh(whole_slice: false)
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner = make_runner(registry(deferred_entry("breaker", BreakerAdapter)))
    runner.sync("breaker")
    runner.index_entry("breaker")
    tampered = Nabu::Store::Passage.first(urn: "urn:cts:test:w1:1").id
    with_fulltext { |fulltext| fulltext[:passages_fts].where(rowid: tampered).delete }
    BreakerAdapter.urns = %w[urn:cts:test:w1 urn:cts:test:w2]
    runner.sync("breaker")
    stages = []
    reporter = Nabu::ProgressReporter.new(on_stage: ->(label, _eta) { stages << label })
    indexed = runner.index_entry("breaker", progress: reporter, whole_slice: whole_slice)
    rowids = with_fulltext { |fulltext| fulltext[:passages_fts].select_map(Sequel.lit("rowid")) }
    [indexed, tampered, rowids, stages]
  end

  def with_fulltext
    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
    yield fulltext
  ensure
    fulltext&.disconnect
  end

  def test_index_entry_works_the_sidecar_diff
    indexed, tampered, rowids, stages = tampered_deferred_refresh

    assert_equal 2, indexed, "the count stays the source's live total"
    refute_includes rowids, tampered, "the unchanged passage's row was not rewritten — the refresh diffed"
    assert_includes rowids, Nabu::Store::Passage.first(urn: "urn:cts:test:w2:1").id, "the added passage landed"
    assert_includes stages, "index diff (catalog vs the row-sha sidecar): breaker — 1 changed / 0 removed rows"
    assert_includes stages, "fts write path: breaker — append (1 written, 0 deleted; forecast n/a)"
    refute slice_behind?
  end

  # --whole-slice keeps the old contract: every row re-derived.
  def test_index_entry_whole_slice_rewrites_every_row
    _indexed, tampered, rowids, stages = tampered_deferred_refresh(whole_slice: true)

    assert_includes rowids, tampered, "the whole-slice rewrite re-derived the unchanged passage too"
    refute(stages.any? { |line| line.start_with?("index diff") }, stages.inspect)
  end

  def test_the_wave_refresh_works_the_sidecar_diff
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner = make_runner(registry(deferred_entry("breaker", BreakerAdapter)))
    runner.sync("breaker")
    runner.index_entries(["breaker"])
    tampered = Nabu::Store::Passage.first(urn: "urn:cts:test:w1:1").id
    with_fulltext { |fulltext| fulltext[:passages_fts].where(rowid: tampered).delete }
    BreakerAdapter.urns = %w[urn:cts:test:w1 urn:cts:test:w2]
    runner.sync("breaker")

    assert_equal({ "breaker" => 2 }, runner.index_entries(["breaker"]))
    refute_includes with_fulltext { |fulltext| fulltext[:passages_fts].select_map(Sequel.lit("rowid")) }, tampered
  end

  def slice_behind?
    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
    Nabu::Store::Indexer.slice_behind?(fulltext, @db, "breaker")
  ensure
    fulltext&.disconnect
  end

  def test_index_entry_refuses_an_unknown_slug
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    error = assert_raises(Nabu::ValidationError) { runner.index_entry("nope") }
    assert_match(/unknown source "nope"/, error.message)
  end

  # Part A: an index-inert grain's sync must never invoke ANY Indexer entry
  # point — the spy raises on every one of them — and reports indexed: nil
  # (the CLI omits the fragment). No fulltext file may even be created.
  def test_index_inert_shelf_syncs_perform_no_index_work
    [NotesShelf, LanguageShelfSrc, SourceShelfSrc].each do |klass|
      runner = make_runner(registry(entry(klass.slug, klass, wired: true, kind: "shelf")))
      outcome = forbidding_index_work { runner.sync(klass.slug) }
      refute outcome.aborted?
      assert_nil outcome.indexed, "#{klass.slug}: an inert sync carries no index count"
      refute File.exist?(config.fulltext_path), "#{klass.slug}: no fulltext file may be created"
    end
  end

  # Part B honesty: the Outcome's indexed count is the SOURCE's live passage
  # count, never the corpus total — and the sync refreshes only its own slice.
  def test_sync_indexed_count_is_the_sources_not_the_corpus_total
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1 urn:cts:test:w2])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    runner.sync("breaker")

    # Another source's rows land in the catalog between syncs (they enter the
    # index at THEIR OWN sync or at `nabu rebuild` — not at breaker's).
    other = Nabu::Store::Source.create(slug: "other", name: "O", adapter_class: "X", license_class: "open")
    doc = Nabu::Store::Document.create(source_id: other.id, urn: "urn:o:1", title: "t", language: "grc",
                                       content_sha256: "x", revision: 1, withdrawn: false)
    Nabu::Store::Passage.create(document_id: doc.id, urn: "urn:o:1:1", sequence: 0, language: "grc",
                                text: "β", text_normalized: "β", content_sha_raw: "x", revision: 1,
                                withdrawn: false)

    # A content-bearing re-sync (one urn added — P110-1: an idempotent one
    # would skip the reindex outright): the count stays slice-scoped.
    BreakerAdapter.urns = %w[urn:cts:test:w1 urn:cts:test:w2 urn:cts:test:w3]
    outcome = runner.sync("breaker")
    assert_equal 3, outcome.indexed, "the count is breaker's own live passages, not the corpus total"
  end

  # The withdrawn-document pin: a doc withdrawn upstream LEAVES the index at
  # the source's next sync (the incremental refresh deletes its rows).
  def test_withdrawn_document_leaves_the_index_at_its_next_sync
    urns = (1..5).map { |i| "urn:cts:test:w#{i}" }
    BreakerAdapter.reset!(urns: urns)
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    runner.sync("breaker")

    BreakerAdapter.urns = urns.first(4) # exactly at the 20% threshold — no trip
    outcome = runner.sync("breaker")
    assert_equal 1, outcome.load_report.withdrawn
    assert_equal 4, outcome.indexed

    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
    # Contentless index (P93-1): rowids (= passage ids) map back through
    # the catalog for the urn comparison.
    indexed = Nabu::Store::Passage.where(
      id: fulltext[:passages_fts].select_map(Sequel.lit("rowid"))
    ).select_map(:urn).sort
    assert_equal urns.first(4).map { |urn| "#{urn}:1" }.sort, indexed,
                 "the withdrawn document's passage must leave the index"
  ensure
    fulltext&.disconnect
  end

  # --- the parse settlement and its breaker --------------------------------

  def failing_runner(count)
    urns = (1..count).map { |i| "urn:cts:test:p#{i}" }
    FailingParseAdapter.reset!(urns: urns)
    FailingParseAdapter.failing = []
    FileUtils.mkdir_p(File.join(@canonical, "failing"))
    [make_runner(registry(entry("failing", FailingParseAdapter, wired: true))), urns]
  end

  # A held document whose file stops parsing is withdrawn, and the sync
  # names that count apart from the errored-files count.
  def test_sync_withdraws_a_newly_unparseable_held_document_and_says_so
    runner, urns = failing_runner(5)
    runner.sync("failing", parse_only: true)
    FailingParseAdapter.failing = urns.first(1)

    outcome = runner.sync("failing", parse_only: true)

    assert_equal [1, 1, 0], outcome.load_report.to_h.values_at(:withdrawn, :parse_withdrawn, :parse_held)
    assert_equal 4, live_docs
    finding = outcome.warnings.find { |w| w.kind == :parse_withdrawal }
    assert finding, "the withdrawal-by-parse count must be named"
    assert_match(/withdrew 1 held document\(s\) whose file no longer parses .*1 file\(s\) errored/, finding.message)
  end

  # A sync keeps its findings: the names behind the counts land in the
  # ledger beside the run row, one run's never doubled by the next.
  def test_sync_records_its_quarantines_and_withdrawals_beside_its_run_row
    runner, urns = failing_runner(5)
    runner.sync("failing", parse_only: true)
    first_run = @ledger[:runs].max(:id)
    assert Nabu::Store::RunFindings.for_run(@ledger, first_run).empty?, "a clean sync finds nothing"

    FailingParseAdapter.failing = urns.first(1)
    runner.sync("failing", parse_only: true)
    second_run = @ledger[:runs].max(:id)
    findings = Nabu::Store::RunFindings.for_run(@ledger, second_run)
    assert_equal [urns.first], findings.of("quarantined").map(&:subject)
    assert_equal([[urns.first, "quarantined"]], findings.of("withdrawn").map { |f| [f.subject, f.detail] })

    runner.sync("failing", parse_only: true)
    third_run = @ledger[:runs].max(:id)
    assert_equal 2, @ledger[:run_findings].where(run_id: second_run).count,
                 "a later sync never adds to the earlier run's findings"
    assert_equal ["quarantined"], Nabu::Store::RunFindings.for_run(@ledger, third_run).kinds,
                 "the still-failing file is named again; its document was already withdrawn"
  end

  def test_a_tripped_parse_breaker_is_recorded_as_a_held_stage
    runner, urns = failing_runner(60)
    runner.sync("failing", parse_only: true)
    FailingParseAdapter.failing = urns.first(13)
    runner.sync("failing", parse_only: true)

    held = Nabu::Store::RunFindings.for_run(@ledger, @ledger[:runs].max(:id)).of("held")
    assert_equal ["parse breaker"], held.map(&:subject)
    assert_match(/13 held document\(s\) no longer parse/, held.first.detail)
  end

  def test_a_deferred_index_step_is_recorded_with_its_reason
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    runner = make_runner(registry(deferred_entry("breaker", BreakerAdapter)))
    forbidding_index_work { runner.sync("breaker") }

    deferred = Nabu::Store::RunFindings.for_run(@ledger, @ledger[:runs].max(:id)).of("deferred")
    assert_equal ["index slice"], deferred.map(&:subject)
    assert_match(%r{bin/nabu index refresh breaker}, deferred.first.detail)
  end

  # Thirteen of sixty held documents newly failing exceeds the limit
  # (max(10, 20% of 60) = 12): nothing is withdrawn, the sync says so
  # loudly with the accept command, and --force accepts.
  def test_sync_parse_breaker_keeps_rows_and_force_accepts
    runner, urns = failing_runner(60)
    runner.sync("failing", parse_only: true)
    FailingParseAdapter.failing = urns.first(13)

    tripped = runner.sync("failing", parse_only: true)

    refute tripped.aborted?, "the parse breaker keeps rows; it never aborts the sync"
    assert_equal [0, 13], tripped.load_report.to_h.values_at(:withdrawn, :parse_held)
    assert_equal 60, live_docs, "the held rows stay served"
    finding = tripped.warnings.find { |w| w.kind == :parse_breaker }
    assert finding, "a tripped parse breaker must be named"
    assert_predicate finding, :loud?
    assert_match(/PARSE BREAKER: 13 held document\(s\) now fail to parse/, finding.message)
    assert_includes finding.message, "bin/nabu sync failing --parse-only --force"

    accepted = runner.sync("failing", parse_only: true, force: true)

    assert_equal [13, 13, 0], accepted.load_report.to_h.values_at(:withdrawn, :parse_withdrawn, :parse_held)
    assert_equal 47, live_docs
  end

  def test_twelve_of_sixty_newly_failing_stays_under_the_parse_breaker
    runner, urns = failing_runner(60)
    runner.sync("failing", parse_only: true)
    FailingParseAdapter.failing = urns.first(12)

    outcome = runner.sync("failing", parse_only: true)

    assert_equal [12, 0], outcome.load_report.to_h.values_at(:parse_withdrawn, :parse_held)
    assert_equal 48, live_docs
  end

  # The dictionary loader's entry-grain twin: twelve held entries whose
  # glossary file stops parsing exceed the limit (max(10, 20% of 12) = 10)
  # — nothing is withdrawn, the sync names it loudly in ENTRY terms, and
  # --force accepts.
  def test_dictionary_parse_breaker_keeps_entries_and_force_accepts
    write_glossary("glossy", 12)
    runner = make_runner(registry(entry("glossy", DictionaryTestAdapter, wired: true)))
    runner.sync("glossy", parse_only: true)
    File.write(File.join(@canonical, "glossy", "glossary.tsv"), "malformed\n", mode: "a")

    tripped = runner.sync("glossy", parse_only: true)

    refute tripped.aborted?
    assert_equal [0, 12], tripped.load_report.to_h.values_at(:withdrawn, :parse_held)
    assert_equal 12, Nabu::Store::DictionaryEntry.where(withdrawn: false).count, "the held entries stay served"
    finding = tripped.warnings.find { |w| w.kind == :parse_breaker }
    assert finding, "a tripped dictionary parse breaker must be named"
    assert_match(/PARSE BREAKER: 12 held entr\(ies\) now fail to parse/, finding.message)
    assert_includes finding.message, "bin/nabu sync glossy --parse-only --force"

    accepted = runner.sync("glossy", parse_only: true, force: true)

    assert_equal [12, 12, 0], accepted.load_report.to_h.values_at(:withdrawn, :parse_withdrawn, :parse_held)
    assert_equal 0, Nabu::Store::DictionaryEntry.where(withdrawn: false).count
  end

  # The secondary lane rides the same breaker and the same --force, and its
  # line reaches the sync's warnings beside the primary's.
  def test_dictionary_lane_parse_breaker_is_named_and_force_accepts
    write_glossary("lane-src", 12)
    File.write(File.join(@canonical, "lane-src", "one.txt"), "Iliad\nμῆνιν\n")
    runner = make_runner(registry(entry("lane-src", LaneTestAdapter, wired: true)))
    runner.sync("lane-src", parse_only: true)
    File.write(File.join(@canonical, "lane-src", "glossary.tsv"), "malformed\n", mode: "a")

    tripped = runner.sync("lane-src", parse_only: true)

    assert_equal 12, tripped.dictionary_lane.parse_held
    finding = tripped.warnings.find { |w| w.kind == :parse_breaker }
    assert_match(/PARSE BREAKER: 12 held entr\(ies\)/, finding&.message)

    accepted = runner.sync("lane-src", parse_only: true, force: true)

    assert_equal 12, accepted.dictionary_lane.parse_withdrawn
  end

  # --- inline deviation warnings (P5-5, delta-aware since P18-7) ------------

  # A sync whose errored count moved off the recorded ledger baseline emits one
  # LOUD delta warning — advisory: the sync still succeeds.
  def test_sync_emits_quarantine_delta_warning_when_off_baseline
    seed_baseline("spiky", baseline: 2, anchor: 2)
    FileUtils.mkdir_p(File.join(@canonical, "spiky"))
    runner = make_runner(registry(entry("spiky", SpikeAdapter, wired: true)))

    outcome = runner.sync("spiky", parse_only: true)
    refute outcome.aborted?, "an advisory warning must never fail the sync"
    assert_equal 90, outcome.load_report.errored
    finding = outcome.warnings.find { |w| w.kind == :quarantine_delta }
    assert finding, "expected a quarantine delta warning"
    assert_predicate finding, :loud?
    assert_match(/90 errored vs baseline 2 \(\+88\)/, finding.message)
    assert_equal "succeeded", last_run_status
  end

  # The standing-quarantine case (papyri's audited 9,312): errored equals the
  # recorded baseline → SILENT, no warning at all.
  def test_sync_is_silent_when_errored_matches_the_baseline
    seed_baseline("spiky", baseline: 90, anchor: 90)
    FileUtils.mkdir_p(File.join(@canonical, "spiky"))
    runner = make_runner(registry(entry("spiky", SpikeAdapter, wired: true)))

    outcome = runner.sync("spiky", parse_only: true)
    assert_equal 90, outcome.load_report.errored
    assert_empty outcome.warnings
  end

  # First ok run with quarantines and no baseline yet (pre-005 history): the
  # switchover is announced once (soft), never a phantom "regression".
  def test_first_sync_with_quarantines_announces_the_baseline_recording
    FileUtils.mkdir_p(File.join(@canonical, "spiky"))
    runner = make_runner(registry(entry("spiky", SpikeAdapter, wired: true)))

    outcome = runner.sync("spiky", parse_only: true)
    finding = outcome.warnings.fetch(0)
    assert_equal :quarantine_baseline_recorded, finding.kind
    refute_predicate finding, :loud?
  end

  # Every ok run records/advances the baseline in the LEDGER (it must survive
  # rebuilds); the anchor is the low-water mark and never advances upward.
  def test_ok_sync_records_and_advances_the_quarantine_baseline
    FileUtils.mkdir_p(File.join(@canonical, "spiky"))
    runner = make_runner(registry(entry("spiky", SpikeAdapter, wired: true)))

    runner.sync("spiky", parse_only: true) # errored 90
    row = @ledger[:quarantine_baselines].where(source_slug: "spiky").first
    assert_equal 90, row[:baseline]
    assert_equal 90, row[:anchor]

    seed_baseline("other", baseline: 5, anchor: 3) # untouched control
    runner.sync("spiky", parse_only: true) # errored 90 again — steady state
    row = @ledger[:quarantine_baselines].where(source_slug: "spiky").first
    assert_equal 90, row[:baseline]
    assert_equal 90, row[:anchor]
    assert_equal 1, @ledger[:quarantine_baselines].where(source_slug: "spiky").count, "upsert, not append"
  end

  # A clean sync against no history carries no warnings.
  def test_clean_sync_has_no_warnings
    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1 urn:cts:test:w2])
    runner = make_runner(registry(entry("breaker", BreakerAdapter, wired: true)))
    assert_empty runner.sync("breaker").warnings
  end

  # --- dictionary-shaped sources (P11-4) ------------------------------------

  def test_dictionary_source_routes_to_the_dictionary_loader
    FileUtils.cp_r(Nabu::TestSupport.fixtures("lexica"), File.join(@canonical, "lexica"))
    reg = registry(entry("lexica", Nabu::Adapters::Lexica, wired: true, sync_policy: "manual"))

    outcome = make_runner(reg).sync("lexica", parse_only: true)

    refute outcome.aborted?
    assert_equal 8, outcome.load_report.added # entry-grained counts
    assert_equal "succeeded", last_run_status
    assert_equal 0, Nabu::Store::Document.count, "a dictionary source must create no documents"
    assert_equal 8, Nabu::Store::DictionaryEntry.count
    assert_empty outcome.warnings
    assert_equal 0, outcome.indexed,
                 "a dictionary source indexes no passages (its index work is the reflex closure)"
  end

  # The dictionary-entry facet slice follows a dictionary load: the edrdg
  # fixture's JMdict labels project under the shipped entry_fields (no lane
  # lags a sync).
  def test_dictionary_sync_refreshes_the_entry_facet_slice
    FileUtils.cp_r(Nabu::TestSupport.fixtures("edrdg"), File.join(@canonical, "edrdg"))
    FileUtils.mkdir_p(File.join(@root, "config"))
    FileUtils.cp(File.join(Nabu::Config::PROJECT_ROOT, "config", "facet_map.yml"), File.join(@root, "config"))
    reg = registry(entry("edrdg", Nabu::Adapters::Edrdg, wired: true, sync_policy: "manual"))
    make_runner(reg).sync("edrdg", parse_only: true)

    source_id = @db[:sources].where(slug: "edrdg").get(:id)
    facets = @db[:entry_facet_values].where(source_id: source_id).distinct.select_map(:facet)
    assert_includes facets, "domain"
    assert_includes facets, "loan_source"
    refute @db[:entry_facets].empty?
  end

  # --- the secondary dictionary lane (P104-4) --------------------------

  # A passages source with a declared dictionary lane loads BOTH shapes
  # under ONE run: the primary report stays document-grained, the lane
  # report entry-grained, and the run row records their sum.
  def test_lane_bearing_source_loads_both_shapes_under_one_run
    write_lane_source
    runner = make_runner(registry(entry("lane-src", LaneTestAdapter, wired: true)))

    outcome = runner.sync("lane-src", parse_only: true)

    refute outcome.aborted?
    assert_equal 1, outcome.load_report.added, "the primary report stays document-grained"
    assert_equal 2, outcome.dictionary_lane.added, "the lane report is entry-grained"
    assert_equal 1, Nabu::Store::Document.count
    assert_equal %w[test-lexicon], Nabu::Store::Dictionary.select_map(:slug)
    assert_equal 2, Nabu::Store::DictionaryEntry.count
    run = Nabu::Store::Run.order(:id).last
    assert_equal "succeeded", run.status
    assert_equal 3, run.added, "ONE run row carries both shapes' counts (the same-run contract)"
    assert_empty outcome.warnings
  end

  def test_lane_re_sync_is_idempotent
    write_lane_source
    runner = make_runner(registry(entry("lane-src", LaneTestAdapter, wired: true)))

    runner.sync("lane-src", parse_only: true)
    outcome = runner.sync("lane-src", parse_only: true)

    assert_equal 0, outcome.dictionary_lane.added
    assert_equal 2, outcome.dictionary_lane.skipped
    assert_equal 0, outcome.dictionary_lane.withdrawn
    assert_equal 2, Nabu::Store::DictionaryEntry.count
    assert_equal [1], Nabu::Store::DictionaryEntry.select_map(:revision).uniq
  end

  # --- a lane-bearing source's index step is document-grained -----------
  #
  # MEASURED 2026-12-20: a six-document change to oracc (a source with a
  # dictionary lane) made its index step rewrite the source's WHOLE slice
  # — 1,920,693 rows, past the rewrite ceiling, the whole-index shadow.
  # The lane's entries feed no passage-keyed index row, so the step works
  # the load's delta (inline) or the sidecar diff (deferred) like every
  # other source. The proof is a tampered fts row of an UNCHANGED passage:
  # a whole-slice rewrite would restore it, the document grain leaves it.

  # +count+ two-passage documents d01.txt… beside the two-entry glossary.
  def write_lane_documents(count)
    dir = File.join(@canonical, "lane-src")
    FileUtils.mkdir_p(dir)
    (1..count).each { |i| write_lane_document(i, "line #{i}") }
    File.write(File.join(dir, "glossary.tsv"), "g1\tμῆνις\twrath\ng2\tθεά\tgoddess\n")
  end

  def write_lane_document(index, second)
    File.write(File.join(@canonical, "lane-src", format("d%02d.txt", index)),
               "Doc #{index}\nalpha #{index}\n#{second}\n")
  end

  def lane_passage_id(index, line)
    Nabu::Store::Passage.first(urn: "urn:nabu:test_adapter:d#{format('%02d', index)}:#{line}").id
  end

  def fts_rowids = with_fulltext { |fulltext| fulltext[:passages_fts].select_map(Sequel.lit("rowid")).sort }

  def tamper_fts_row(id) = with_fulltext { |fulltext| fulltext[:passages_fts].where(rowid: id).delete }

  def staged_sync(runner, slug)
    stages = []
    reporter = Nabu::ProgressReporter.new(on_stage: ->(label, _eta) { stages << label })
    [runner.sync(slug, parse_only: true, progress: reporter), stages]
  end

  def test_a_lane_bearing_six_document_change_touches_only_those_documents_rows
    write_lane_documents(8)
    runner = make_runner(registry(entry("lane-src", LaneTestAdapter, wired: true)))
    runner.sync("lane-src", parse_only: true)
    tampered = lane_passage_id(8, 1)
    tamper_fts_row(tampered)
    (1..6).each { |i| write_lane_document(i, "revised #{i}") }

    outcome, stages = staged_sync(runner, "lane-src")

    assert_equal 16, outcome.indexed, "the count stays the source's live total"
    refute_includes fts_rowids, tampered, "an unchanged document's row was not rewritten"
    assert_includes stages, "index delta: lane-src — 6 changed / 0 removed rows"
    assert(stages.any? { |line| line.start_with?("fts write path: lane-src — rewrite (6 written, 6 deleted;") },
           "only the six changed rows are written and deleted (#{stages.inspect})")
    with_fulltext do |fulltext|
      assert_equal 6, fulltext[:passages_fts].where(Sequel.lit("passages_fts MATCH ?", "revised")).count,
                   "the six changed documents' new text is searchable"
    end
  end

  # Load twice, nothing changed: no index row churns — the tampered row
  # stays absent and every other rowid stays put.
  def test_a_lane_bearing_re_sync_churns_no_index_row
    write_lane_documents(4)
    runner = make_runner(registry(entry("lane-src", LaneTestAdapter, wired: true)))
    runner.sync("lane-src", parse_only: true)
    tampered = lane_passage_id(2, 2)
    tamper_fts_row(tampered)
    before = fts_rowids

    _outcome, stages = staged_sync(runner, "lane-src")

    assert_equal before, fts_rowids, "no row written or deleted by an idempotent re-sync"
    assert_includes stages, "index delta: lane-src — 0 changed / 0 removed rows"
    refute(stages.any? { |line| line.start_with?("reflex root closure") },
           "an unchanged lane re-walks no closure (#{stages.inspect})")
  end

  def test_a_lane_bearing_withdrawn_document_leaves_the_index
    write_lane_documents(8)
    runner = make_runner(registry(entry("lane-src", LaneTestAdapter, wired: true)))
    runner.sync("lane-src", parse_only: true)
    gone = [lane_passage_id(3, 1), lane_passage_id(3, 2)]
    tampered = lane_passage_id(5, 1)
    tamper_fts_row(tampered)
    File.delete(File.join(@canonical, "lane-src", "d03.txt"))

    _outcome, stages = staged_sync(runner, "lane-src")

    rowids = fts_rowids
    assert_empty gone & rowids, "the withdrawn document's rows left the index"
    refute_includes rowids, tampered, "an unchanged document's row was not rewritten"
    assert_includes stages, "index delta: lane-src — 0 changed / 2 removed rows"
  end

  # The lane's own state (its entries) moves the reflex closure, which the
  # step re-walks when the lane load changed something — never the slice.
  def test_a_lane_only_change_re_walks_the_closure_and_rewrites_no_passage_row
    write_lane_documents(4)
    runner = make_runner(registry(entry("lane-src", LaneTestAdapter, wired: true)))
    runner.sync("lane-src", parse_only: true)
    tampered = lane_passage_id(1, 1)
    tamper_fts_row(tampered)
    File.write(File.join(@canonical, "lane-src", "glossary.tsv"), "g3\tλόγος\tword\n", mode: "a")

    outcome, stages = staged_sync(runner, "lane-src")

    assert_equal 1, outcome.dictionary_lane.added
    refute_includes fts_rowids, tampered, "a lane change rewrites no passage row"
    assert_includes stages, "index delta: lane-src — 0 changed / 0 removed rows"
    assert(stages.any? { |line| line.start_with?("reflex root closure (crosswalk changed") }, stages.inspect)
  end

  # The deferred policy: `index refresh` of a lane-bearing source works the
  # sidecar diff — only the changed documents' rows.
  def test_a_deferred_lane_bearing_refresh_works_the_sidecar_diff
    write_lane_documents(8)
    runner = make_runner(registry(deferred_entry("lane-src", LaneTestAdapter)))
    runner.sync("lane-src", parse_only: true)
    runner.index_entry("lane-src")
    tampered = lane_passage_id(8, 1)
    tamper_fts_row(tampered)
    (1..6).each { |i| write_lane_document(i, "revised #{i}") }
    File.delete(File.join(@canonical, "lane-src", "d07.txt"))
    runner.sync("lane-src", parse_only: true)
    stages = []
    reporter = Nabu::ProgressReporter.new(on_stage: ->(label, _eta) { stages << label })

    assert_equal 14, runner.index_entry("lane-src", progress: reporter)
    rowids = fts_rowids
    refute_includes rowids, tampered, "an unchanged document's row was not rewritten — the refresh diffed"
    assert_empty [lane_passage_id(7, 1), lane_passage_id(7, 2)] & rowids, "the withdrawn document left"
    assert(stages.any? { |line| line.start_with?("index diff (catalog vs the row-sha sidecar): lane-src — ") },
           stages.inspect)
  end

  # No lane files in the cone = no dictionaries, no error; and a lane-less
  # source's Outcome carries nil (the CLI tail stays silent for it).
  def test_lane_absent_cone_is_honest_and_lane_less_sources_report_nil
    dir = File.join(@canonical, "lane-src")
    FileUtils.mkdir_p(dir)
    File.write(File.join(dir, "one.txt"), "Iliad\nμῆνιν\n")
    runner = make_runner(registry(entry("lane-src", LaneTestAdapter, wired: true)))

    outcome = runner.sync("lane-src", parse_only: true)
    assert_equal 0, outcome.dictionary_lane.added, "no gloss files = an empty lane report, not an error"
    assert_equal 0, Nabu::Store::Dictionary.count

    BreakerAdapter.reset!(urns: %w[urn:cts:test:w1])
    plain = make_runner(registry(entry("breaker", BreakerAdapter, wired: true))).sync("breaker")
    assert_nil plain.dictionary_lane, "a lane-less source declares no lane report at all"
  end

  # --- sync_all policy filtering ------------------------------------------

  def test_sync_all_runs_only_enabled_auto_sources
    [LiveEnabled, LiveDisabled, ManualSrc, FrozenSrc].each(&:reset!)
    reg = registry(
      entry("auto-enabled",  LiveEnabled,  wired: true,  sync_policy: "auto"),
      entry("auto-disabled", LiveDisabled, wired: false, sync_policy: "auto"),
      entry("manual-src",    ManualSrc,    wired: true,  sync_policy: "manual"),
      entry("frozen-src",    FrozenSrc,    wired: true,  sync_policy: "frozen"),
      # P39-0: an auto-cadence SHELF/MODULE is still excluded — only kind: source sweeps.
      entry("auto-shelf",    ManualSrc,    wired: true,  sync_policy: "auto", kind: "shelf")
    )

    results = make_runner(reg).sync_all
    assert_equal %w[auto-enabled], results.keys
    assert_equal 1, LiveEnabled.fetches
    assert_equal 0, LiveDisabled.fetches, "disabled source skipped in --all"
    assert_equal 0, ManualSrc.fetches,    "manual policy (and the shelf) excluded from --all"
    assert_equal 0, FrozenSrc.fetches,    "frozen policy excluded from --all"
  end

  def test_sync_all_isolates_one_sources_failure
    [FailingLive, OkLive].each(&:reset!)
    reg = registry(
      entry("failing-live", FailingLive, wired: true, sync_policy: "auto"),
      entry("ok-live",      OkLive,      wired: true, sync_policy: "auto")
    )

    results = make_runner(reg).sync_all
    assert_kind_of Nabu::FetchError, results["failing-live"]
    assert_kind_of Nabu::SyncRunner::Outcome, results["ok-live"]
    refute results["ok-live"].aborted?
    assert_equal 1, OkLive.fetches, "one source's failure must not stop the others"
  end

  # --- grant gate in --all (P42-r1) ---------------------------------------

  def test_sync_all_skips_a_grant_required_source_without_acknowledgment
    [LiveEnabled, OkLive].each(&:reset!)
    reg = registry(
      entry("granted-src", LiveEnabled, wired: true, sync_policy: "auto", grant_required: true),
      entry("ok-live",     OkLive,      wired: true, sync_policy: "auto")
    )

    results = make_runner(reg).sync_all
    assert_instance_of Nabu::SyncRunner::GrantRequired, results["granted-src"]
    assert_equal "granted-src", results["granted-src"].slug
    assert_equal 0, LiveEnabled.fetches, "a grant-blocked source is never fetched mid-batch"
    assert_kind_of Nabu::SyncRunner::Outcome, results["ok-live"], "the batch runs the others"
  end

  # A parse-only sweep fetches nothing, so the fetch-grant gate does not skip
  # the unacknowledged source: its held text is loaded.
  def test_sync_all_parse_only_loads_an_unacknowledged_grant_source
    LiveEnabled.reset!
    reg = registry(entry("granted-src", LiveEnabled, wired: true, sync_policy: "auto", grant_required: true))

    results = make_runner(reg).sync_all(parse_only: true)
    assert_kind_of Nabu::SyncRunner::Outcome, results["granted-src"]
    assert_equal 0, LiveEnabled.fetches, "a parse-only sweep fetches nothing"
  end

  def test_sync_all_runs_a_grant_source_once_acknowledged
    LiveEnabled.reset!
    Nabu::GrantGate.new(ledger: @ledger).record!(slug: "granted-src", terms: "t", how: "flag")
    reg = registry(entry("granted-src", LiveEnabled, wired: true, sync_policy: "auto", grant_required: true))

    results = make_runner(reg).sync_all
    assert_kind_of Nabu::SyncRunner::Outcome, results["granted-src"]
    assert_equal 1, LiveEnabled.fetches, "an acknowledged grant source syncs normally"
  end

  # --- Nabu::Credentials at the sync boundary ----------------------------

  # A source whose fetch records the credential the runner handed it.
  class CredentialedSource < CountingSource
    def self.slug = "cred-src"

    class << self
      attr_accessor :seen
    end

    def fetch(workdir, **)
      self.class.seen = credentials
      super
    end
  end

  def credentialed_registry
    registry(Nabu::SourceRegistry::Entry.new(
               slug: "cred-src", adapter_class_name: CredentialedSource.name, wired: true,
               sync_policy: "manual", kind: "source", credentials: "titus"
             ))
  end

  def test_a_credentials_source_with_nothing_stored_refuses_before_any_fetch
    CredentialedSource.reset!
    error = assert_raises(Nabu::Credentials::Missing) { make_runner(credentialed_registry).sync("cred-src") }
    assert_equal "credentials required: run bin/nabu creds set titus", error.message
    assert_kind_of Nabu::FetchError, error
    assert_equal 0, CredentialedSource.fetches, "the refusal comes before any network"
    assert_equal 0, Nabu::Store::Run.count, "no run row — nothing was attempted"
  end

  def test_a_credentials_source_hands_the_stored_entry_to_the_adapter
    CredentialedSource.reset!
    CredentialedSource.seen = nil
    Nabu::Credentials.new(path: config.credentials_path).set!("titus", user: "member", password: "pw")
    outcome = make_runner(credentialed_registry).sync("cred-src")
    refute outcome.aborted?
    assert_equal 1, CredentialedSource.fetches
    assert_equal "member", CredentialedSource.seen.user
    assert_equal "pw", CredentialedSource.seen.password
  end

  def test_parse_only_needs_no_credentials
    CredentialedSource.reset!
    outcome = make_runner(credentialed_registry).sync("cred-src", parse_only: true)
    refute outcome.aborted?
    assert_equal 0, CredentialedSource.fetches
  end

  # --- reference edges (P19-4) ---------------------------------------------

  def test_sync_refreshes_reference_edges_for_a_reference_edges_source
    BreakerAdapter.reset!(urns: ["urn:cts:test:w1"])
    runner = make_runner(registry(entry("refsrc", ReferenceAdapter, wired: true, sync_policy: "manual"),
                                  entry("breaker", BreakerAdapter, wired: true)))

    outcome = runner.sync("refsrc")
    refute outcome.aborted?
    refute_nil outcome.references, "a reference_edges? source reports its refresh"
    assert_equal 1, outcome.references.edges_written
    assert_equal 1, outcome.references.skipped_codes, "the language code stays metadata"

    journal = Nabu::Store::LinksJournal.open_readonly(config.links_path)
    begin
      edge = journal[:links].first
      assert_equal %w[urn:nabu:refsrc:c:article urn:nabu:ccmh:mar:mt reference],
                   [edge[:from_urn], edge[:to_urn], edge[:kind]]
      assert_equal "manifest refsrc/c/manifest.yml", edge[:detail]
    ensure
      journal.disconnect
    end

    # A rerun supersedes rather than duplicates; an ordinary source stays nil.
    resync = runner.sync("refsrc")
    assert_equal 1, resync.references.superseded_runs
    assert_nil runner.sync("breaker").references
  end

  # --- P78-r3: sync stages persist timings and speak estimates -------------

  # The sillok first-sync lesson (owner, 2026-08-18: "doesn't look like ETA
  # printouts are working"): r2 gave sync only the whole-run banner; the
  # slow per-stage lane — fetch, parse+load, the index slices — announced
  # bare and persisted nothing. Now each records (kind "sync") and the NEXT
  # sync announces with the estimate it earned.
  def test_sync_stages_record_timings_and_the_second_sync_speaks_estimates
    CountingSource.reset!
    runner = make_runner(registry(entry("live-enabled", LiveEnabled, wired: true)))
    first_stages = []
    reporter = Nabu::ProgressReporter.new(on_stage: ->(label, eta) { first_stages << [label, eta] })
    runner.sync("live-enabled", progress: reporter)

    load_stage = first_stages.assoc("parse+load: live-enabled")
    refute_nil load_stage, "the parse+load phase announces itself"
    assert_predicate load_stage.fetch(1), :none?, "first sync — no estimate, honestly"
    row = Nabu::Store::StageTimings.last(@ledger, kind: "sync", scope: "live-enabled", stage: "load")
    refute_nil row, "the load wall time lands in the ledger under kind=sync"
    assert_equal 1, row[:rows], "the document count rides as the drift denominator"
    refute_nil Nabu::Store::StageTimings.last(@ledger, kind: "sync", scope: "live-enabled",
                                                       stage: "fetch")

    # Each re-sync changes the passage text so the load is content-bearing —
    # an idempotent re-sync would skip the index slice entirely (P110-1).
    LiveEnabled.text = "β"
    second_stages = []
    reporter = Nabu::ProgressReporter.new(on_stage: ->(label, eta) { second_stages << [label, eta] })
    runner.sync("live-enabled", progress: reporter)
    eta = second_stages.assoc("parse+load: live-enabled").fetch(1)
    refute_predicate eta, :none?, "the second sync speaks the estimate the first one earned"
    assert_equal 1, eta.basis_rows
    # The FIRST sync built the whole index from scratch (no incremental
    # tables yet); the per-source slice lane starts at the second sync —
    # so it records now and speaks its estimate from the third on.
    refute_nil Nabu::Store::StageTimings.last(@ledger, kind: "sync", scope: "live-enabled",
                                                       stage: "index_slice"),
               "the index sub-stages record too — the P77 'hang' lane"
    slice_eta = second_stages.assoc("index slice: live-enabled (fts + lemma rows)").fetch(1)
    assert_predicate slice_eta, :none?, "the slice's own first pass — honest no-estimate"

    LiveEnabled.text = "γ"
    third_stages = []
    reporter = Nabu::ProgressReporter.new(on_stage: ->(label, eta) { third_stages << [label, eta] })
    runner.sync("live-enabled", progress: reporter)
    refute_predicate third_stages.assoc("index slice: live-enabled (fts + lemma rows)").fetch(1),
                     :none?, "the third sync speaks the slice estimate the second one earned"
  end

  # --- helpers ------------------------------------------------------------

  private

  def make_runner(reg)
    Nabu::SyncRunner.new(config: config, registry: reg, db: @db, ledger: @ledger)
  end

  def config
    Nabu::Config.new(canonical_dir: @canonical, db_dir: @root, sources_path: "(n/a)",
                     config_path: File.join(@root, "config", "nabu.yml"))
  end

  def registry(*entries)
    Nabu::SourceRegistry.new(entries)
  end

  def entry(slug, klass, wired:, sync_policy: "auto", kind: "source", grant_required: false)
    Nabu::SourceRegistry::Entry.new(
      slug: slug, adapter_class_name: klass.name, wired: wired, sync_policy: sync_policy, kind: kind,
      grant_required: grant_required, grant: (grant_required ? sample_grant : nil)
    )
  end

  def sample_grant
    Nabu::SourceRegistry::Grant.new(
      terms: "any use, per-base attribution required",
      request_hint: "contact the source (example.org) for a license grant"
    )
  end

  def source_row(slug) = Nabu::Store::Source.first(slug: slug)

  def seed_lects_upstream
    upstream = File.join(@root, "lects-upstream")
    FileUtils.mkdir_p(upstream)
    fixtures = Nabu::TestSupport.fixtures("nabu-lects")
    %w[lects.yml codemap.yml].each { |name| FileUtils.cp(File.join(fixtures, name), upstream) }
    lects_git(upstream, "init", "-q")
    lects_git(upstream, "add", ".")
    lects_git(upstream, "-c", "user.email=t@t", "-c", "user.name=t", "commit", "-q", "-m", "seed")
    LocalLects.upstream = upstream
    upstream
  end

  def lects_git(dir, *)
    Nabu::Shell.run("git", "-C", dir, *).strip
  end

  # Ledger pins for +slug+ (P7-1: pins live in the history ledger, slug-keyed).
  def ledger_pins(slug)
    Nabu::Store::Pin.where(source_slug: slug).select_hash(:repo_url, :last_sync_sha)
  end

  # Hold the fetch lock for +slug+ as another process would — a second
  # exclusive flock on canonical/.locks/<slug>.lock. flock is bound to the open
  # file description, so this excludes the runner's own non-blocking acquire.
  # The caller unlocks + closes the returned handle in an ensure.
  def hold_fetch_lock(slug)
    locks = File.join(@canonical, Nabu::FetchLock::LOCKS_DIRNAME)
    FileUtils.mkdir_p(locks)
    file = File.open(File.join(locks, "#{slug}.lock"), File::RDWR | File::CREAT, 0o644) # rubocop:disable Style/FileOpen
    file.flock(File::LOCK_EX | File::LOCK_NB) or raise "could not pre-hold #{slug} lock"
    file
  end

  # Another writer holding the catalog write window: a real CatalogWriteLock
  # held on its own thread (so its open file description contends with the
  # runner's), stamping +slug+ for the waiting line. Returns [thread, release].
  def hold_catalog_write_window(slug)
    held = Queue.new
    release = Queue.new
    thread = Thread.new do
      Nabu::CatalogWriteLock.hold(db_dir: config.db_dir, slug: slug) do
        held << true
        release.pop
      end
    end
    held.pop
    [thread, release]
  end

  def release_window(holder)
    return unless holder

    thread, release = holder
    release << true
    thread.join
  end

  def window_free?
    Thread.new do
      Nabu::CatalogWriteLock.hold(db_dir: config.db_dir, slug: "probe", timeout: 0, announce: ->(_) {}) { true }
    rescue Nabu::CatalogWriteLock::Timeout
      false
    end.value
  end

  def with_catalog_lock_timeout(seconds)
    ENV[Nabu::CatalogWriteLock::TIMEOUT_ENV] = seconds
    yield
  ensure
    ENV.delete(Nabu::CatalogWriteLock::TIMEOUT_ENV)
  end

  def live_docs = Nabu::Store::Document.where(withdrawn: false).count

  def last_run_status = Nabu::Store::Run.order(:id).last&.status

  # Swap one singleton method for the block's duration (Minitest 6 ships no
  # stub), restoring the original in ensure.
  def swapping_singleton(mod, name, replacement)
    original = mod.method(name)
    mod.define_singleton_method(name, &replacement)
    yield
  ensure
    mod.define_singleton_method(name, original) if original
  end

  # One document + a two-entry glossary under canonical/lane-src (the
  # P104-4 lane rig — LaneTestAdapter reads both from the same cone).
  def write_lane_source
    dir = File.join(@canonical, "lane-src")
    FileUtils.mkdir_p(dir)
    File.write(File.join(dir, "one.txt"), "Iliad\nμῆνιν\n")
    File.write(File.join(dir, "glossary.tsv"), "g1\tμῆνις\twrath\ng2\tθεά\tgoddess\n")
  end

  # A +count+-entry glossary.tsv under canonical/<slug> (the lane format).
  def write_glossary(slug, count)
    dir = File.join(@canonical, slug)
    FileUtils.mkdir_p(dir)
    File.write(File.join(dir, "glossary.tsv"), (1..count).map { |i| "g#{i}\tλόγος#{i}\tword #{i}\n" }.join)
  end

  def seed_baseline(slug, baseline:, anchor:)
    @ledger[:quarantine_baselines].insert(
      source_slug: slug, baseline: baseline, anchor: anchor, recorded_at: Time.now
    )
  end
end
