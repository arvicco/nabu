# frozen_string_literal: true

module Nabu
  # `nabu rebuild --incremental` (P36-1): keep the existing catalog, compare
  # each source's DerivationFingerprint against its stored stamp, skip the
  # clean ones and re-derive only the dirty ones — through the SAME replay
  # seam the full rebuild uses (Rebuild#replay: sync_source! + content-kind
  # loader with full: true, whose upsert/withdraw logic is exactly what
  # `sync --parse-only` runs against a live db) plus the Indexer's per-source
  # FTS/lemma/trigram delete+reinsert (Store::Indexer.refresh_source!, whose
  # row-identity-with-rebuild! contract is already test-pinned, P26-5).
  #
  # THE INVARIANT IS SACRED: the full rebuild remains the reference. An
  # incremental run must land content-equivalent to a fresh full rebuild of
  # the same canonical tree (counts + content shas; test-pinned). What
  # legitimately differs is bookkeeping the full rebuild re-mints: row ids,
  # revision counters (an incremental re-derive REVISES changed rows and
  # journals the change — strictly more history than a fresh insert), the
  # sources rows' last_sync_* mirrors, and withdrawn tombstones for documents
  # a dirtied source no longer yields (full rebuild has no row at all; the
  # catalog's never-hard-delete rule keeps the tombstone here).
  #
  # Refusals (loud, full rebuild required — never a silent divergence):
  # - no catalog on disk;
  # - the catalog's applied migration level differs from the code's (a
  #   migration landed: derived shapes may have changed corpus-wide);
  # - rows/stamps exist for a source with no replayable canonical tree (a
  #   full rebuild would drop them; skipping would strand them). A source
  #   row that holds no document or dictionary row (enabled, never fetched)
  #   has nothing to drop and does not refuse: it sweeps as a skip.
  #
  # Corpus-wide (non-source-scoped) builders re-run whole whenever ANY source
  # was dirty: the timeline (document_axes) and facet projections join across
  # re-minted rows and have no per-source seam — and since P70 the two
  # derived sibling dbs likewise: the lect journal re-derives (config
  # rulings + rules + infer-dates read the re-minted facets) and the links
  # instrument re-mines (producers read the changed canonical). When
  # nothing is dirty they do not run at all — the write-through CLIs keep
  # both journals live, so only a hand-edited config file awaits the next
  # full rebuild or dirty incremental. The enrichment replay hook mirrors
  # Rebuild (replaying the registered producers — the meter lanes et al.).
  class IncrementalRebuild < Rebuild
    # A source skipped because its fingerprint matched its stamp.
    Clean = Data.define(:slug, :stamp_short)

    # A source RE-STAMPED without replay under --trust-derivations (P89-1,
    # owner ruling option b): parser-only drift + the code voucher's yes.
    Trusted = Data.define(:slug, :stamp_short)

    # One source's dry-run verdict: state :clean | :dirty | :skip, +reason+
    # the FIRST drift component in blame order for :dirty (:canonical/
    # :parser/:config/:migration/:unstamped/:weak_identity, or — P39-1, a
    # String because it names files — "fold(<module>, ...)") or
    # :no_canonical for :skip. +reasons+ (additive) carries EVERY drifted
    # component in the same vocabulary, so code drift behind a canonical
    # move is named too; [] for :clean. #drift_label is the owner's line.
    Verdict = Data.define(:slug, :state, :reason, :stamp_short, :reasons) do
      def initialize(slug:, state:, reason: nil, stamp_short: nil, reasons: nil)
        reasons ||= reason.nil? ? [] : [reason]
        super(slug: slug, state: state, reason: reason || reasons.first, stamp_short: stamp_short,
              reasons: reasons.freeze)
      end

      def drift_label = reasons.join(" + ")
    end

    # What `--dry-run --incremental` reports. +refusal+ (a message or nil)
    # preempts the verdicts. +builders_dirty+ (P89-1) announces a pending
    # corpus-builders re-run — it is not a source verdict. +index_dirty+
    # (P112-4) likewise announces a pending full index re-derivation.
    Plan = Data.define(:db_path, :db_exists, :refusal, :verdicts, :builders_dirty, :index_dirty) do
      def initialize(db_path:, db_exists:, refusal:, verdicts:, builders_dirty: false, index_dirty: false)
        super
      end
    end

    # What an incremental rebuild did. +indexed+ is the passage count
    # re-indexed across dirty sources (nil when none needed index work);
    # +axes+/+facets+ are nil when the corpus-wide builders did not run.
    # +analyzed+ (P42-4) is the Store::AnalyzeReport of the post-run planner-
    # stats refresh — present when any source re-derived (the dirty replays
    # shifted the catalog/index distribution), nil when everything was clean.
    # +trusted+ (P89-1) lists the sources re-stamped without replay.
    # +links+ is the LinkStamps::Outcome when the links stage ran (nil
    # when nothing was dirty and --full-links was not given).
    Result = Data.define(:db_path, :outcomes, :cleans, :skips, :indexed, :axes, :facets, :analyzed,
                         :link_failures, :trusted, :links) do
      def initialize(db_path:, outcomes:, cleans:, skips:, indexed:, axes:, facets:, analyzed: nil,
                     link_failures: [], trusted: [], links: nil)
        super
      end

      def warnings = outcomes.select(&:warning?)
    end

    # One swept source (owner UX rule 2026-10-07): its verdict plus the
    # fingerprint/stamp a run acts on (both nil for a :skip).
    Swept = Data.define(:entry, :verdict, :fingerprint, :stamp)

    # The verdict sweep's ledger key — its wall time lands in stage_timings
    # (Store::StageTimings) so the next sweep announces a Nabu::Eta. Corpus
    # scope: one number for the whole pass, beside the rebuild's other
    # corpus stages (timeline, facets, …).
    SWEEP_TIMING = { kind: "rebuild", scope: "corpus", stage: "verdict_sweep" }.freeze

    # Every OTHER stage of a run lands in stage_timings under this kind —
    # never "rebuild": the full rebuild's rows are the reference record the
    # reconstruction plan and the full rebuild's banners read, and an
    # incremental's dirty-set-sized replays must not overwrite them. (The
    # sweep keeps its older "rebuild" key, where its history and its Eta
    # read already live.) Scope is the source slug for the per-source
    # stages (replay, index_refresh), "corpus" for the rest.
    TIMING_KIND = "incremental"

    # Describe the clean/dirty verdict per source without touching anything.
    # +progress+ hears the same warm/sweep announcements a run does (the
    # dry run pays the same sweep); the ledger is READ for the estimate but
    # never written — a dry run records nothing.
    def plan(progress: nil)
      refusal = refusal_reason
      return Plan.new(db_path: db_path, db_exists: File.exist?(db_path), refusal: refusal, verdicts: []) if refusal

      with_readonly_catalog do |db|
        warm_code_identities(progress)
        swept = with_readonly_ledger { |ledger| sweep(db, progress, ledger: ledger) }
        Plan.new(db_path: db_path, db_exists: true, refusal: nil, verdicts: swept.map(&:verdict),
                 builders_dirty: builders_dirty?(db), index_dirty: index_core_dirty?(db))
      end
    end

    # Re-derive the dirty sources into the LIVE catalog; skip the clean ones
    # entirely (one Clean per skip). Raises Nabu::Error on any refusal.
    # +trust_stages+ (P87-3): mint the fulltext stage stamps at current
    # versions WITHOUT re-deriving — the documented bridge for an index
    # known to have been built by the current code (e.g. the full rebuild
    # that shipped just before the stamps machinery landed).
    # +trust_derivations+ (P89-1, owner ruling option b): the derivation-stamp
    # counterpart — a source whose ONLY drift is the parser digest, and
    # whose own parser closure +code_voucher+ can vouch predates its stamp,
    # is re-stamped at its current fingerprint WITHOUT replay (the drift
    # was shared-core code the owner attests is content-neutral). Anything
    # the voucher cannot vouch for replays honestly — never a run refusal.
    def initialize(config:, registry:, trust_stages: false, trust_derivations: false,
                   code_voucher: nil, full_links: false, parse_workers: nil)
      super(config: config, registry: registry, full_links: full_links, parse_workers: parse_workers)
      @trust_stages = trust_stages
      @trust_derivations = trust_derivations
      @code_voucher = code_voucher || CodeVoucher.new
    end

    # +tail+ (Rebuild::TailStage list, as the full run takes): the
    # :projection group runs after the links stage and before the planner
    # statistics (which then always run — a projection moved rows); the
    # :closing group after the last own stage, before the row completes.
    # A tail stage's work returns nil when it had nothing to do.
    def run(progress: nil, tail: [])
      refusal = refusal_reason
      raise Nabu::Error, refusal if refusal

      # P70 fail-fast, mirroring the full rebuild: a malformed hand edit to
      # config/lect_rulings.yml refuses before any replay work.
      LectRulings.validate!(@config.lect_rulings_paths)
      @open_runs = []

      # The rows it replays join the rows it keeps: folded by the library's
      # own version (Store::FoldVersion), as a sync's are.
      db = Store::FoldVersion.adopt!(Store.connect(db_path))
      # Pending migrations that only add builder tables (the refusal above
      # lets nothing else through): applied here, moving no source stamp.
      if applied_migration_level(db) < DerivationFingerprint.migration_level
        progress&.note("applying builder-table migrations (no source replays for them)")
        Store.migrate!(db)
      end
      Store.setup!(db)
      ledger = Store::Ledger.open!(history_path)
      # Machine-visible from the first act (Store::RebuildRuns): the row
      # opens planning only the sweep; the sweep below narrows it to the
      # dirty set it found, and completed_at is the run's LAST act.
      run_id = Store::RebuildRuns.start!(ledger, mode: "incremental", planned_stages: %w[verdict_sweep])
      fulltext = Store.connect_fulltext(fulltext_path)
      outcomes = []
      cleans = []
      skips = []
      trusted = []
      indexed = nil
      # P89-1: pin code identities before any replay (see Rebuild#run) —
      # the last verdict of a long dirty run happens hours after load time.
      ledgered_stage(ledger, "code_identities", rows_of: :size.to_proc) do
        warm_code_identities(progress).tap { warm_link_code }
      end
      # The trust horizon (owner ruling option b): the ELDEST per-source stamp, not each
      # stamp's own time. A long run stamps late from disk bytes while its
      # rows come from code loaded at start — a closure file committed
      # mid-run beats the source's own stamped_at and would be wrongly
      # vouched (the 2026-08-29 tshet-uinh stamp is the type specimen). The
      # eldest stamp ≈ the oldest run start any surviving stamp could
      # depend on; sources whose closure moved after it simply replay
      # (over-rebuild-safe).
      trust_horizon = @trust_derivations ? Store::DerivationStamp.oldest_stamped_at(db) : nil
      # P112-4: a drifted index-core digest means EVERY index row
      # may be shaped by changed code — the honest answer is one full
      # index re-derivation at the end (per-source slice refreshes are
      # skipped as subsumed work). Catalog stamps are untouched: the carve
      # exists so an index-only edit never prices a catalog replay.
      index_dirty = index_core_dirty?(db)
      # Owner UX rule 2026-10-07: every verdict is computed UP FRONT, each
      # source announced as its tree is fingerprinted, the tally closing
      # the sweep — the minutes of hashing are no longer silent, and the
      # job's size is known before the first replay.
      swept = sweep(db, progress, ledger: ledger, record: true)
      Store::RebuildRuns.plan!(ledger, run_id, incremental_plan(swept, index_dirty))
      swept.each do |item|
        entry = item.entry
        if item.verdict.state == :skip
          skips << Skip.new(slug: entry.slug, reason: :no_canonical)
          next
        end
        # A tree an earlier replay may have WRITTEN re-verifies at its turn —
        # the verdict the pre-sweep interleaved loop computed.
        item = swept_source(db, entry) if outcomes.any? && replay_written?(entry)
        fingerprint = item.fingerprint
        stamp = item.stamp
        if item.verdict.state == :clean
          cleans << Clean.new(slug: entry.slug, stamp_short: fingerprint.short)
          next
        end
        if @trust_derivations && trustable?(entry, stamp, fingerprint, trust_horizon)
          # A one-time event the owner reads in the TRANSCRIPT (2026-08-30
          # feedback): each trusted source leaves a durable stage line as
          # it happens, not only the end-of-run summary.
          progress&.stage("#{entry.slug} — trusted (re-stamped, no replay)")
          Ops::StampRebless.restamp!(db, slug: entry.slug, fingerprint: fingerprint)
          record_ingest_identity(db, entry, fingerprint)
          trusted << Trusted.new(slug: entry.slug, stamp_short: fingerprint.short)
          next
        end
        progress&.stage(entry.slug)
        replayed = ->(outcome) { outcome.report.added + outcome.report.updated }
        outcomes << ledgered_stage(ledger, "replay", scope: entry.slug, rows_of: replayed) do
          replay(db, ledger, entry, progress)
        end
        # A tripped parse breaker KEPT rows a full rebuild would not hold:
        # this source is deliberately NOT f(canonical) until the operator
        # accepts, so it gets no stamp — it stays dirty, and every
        # incremental run replays it and repeats the warning. Its index
        # still refreshes (the rest of the load may have moved rows).
        unless outcomes.last.report.parse_breaker_tripped?
          # P39-1: re-scope the fold digest AGAINST THE POST-REPLAY CENSUS
          # before stamping. The pre-replay fingerprint's fold set describes
          # the rows a dirty canonical/parser just replaced — stamping it could
          # miss a language the replay introduced (silent under-rebuild).
          fingerprint = fingerprint.with(
            fold_digest: DerivationFingerprint.fold_digest(Store::DerivationStamp.derived_languages(db, entry.slug))
          )
          Store::DerivationStamp.stamp!(db, slug: entry.slug, fingerprint: fingerprint)
          record_ingest_identity(db, entry, fingerprint)
        end
        unless index_inert?(entry) || index_dirty
          indexed = (indexed || 0) + refresh_index(db, fulltext, entry, progress, ledger)
        end
      end
      # The producer replays record whether or not a producer found its
      # source clean (a skip is the stage's honest near-zero cost).
      ledgered_stage(ledger, "enrichments") { replay_enrichments(db) }
      # P45-6: re-derive the place index only when its source was dirty (the
      # dump changed) or the index is still unpopulated (self-heal after
      # migration 021) — a clean stamped dump with a populated index skips
      # the ~3 s / ~3.9 GB dump load, keeping clean incremental runs cheap
      # while staying content-equivalent to a full rebuild (derive! is a
      # pure function of the unchanged canonical bytes).
      ledgered_stage(ledger, "place_index") { replay_place_index(db, dirty: outcomes.map(&:slug)) }
      ledgered_stage(ledger, "person_index") { replay_person_index(db, dirty: outcomes.map(&:slug)) }
      # P42-0: the loader hooks maintained source_stats through each dirty
      # replay; re-deriving wholesale keeps the incremental run's stats
      # content-equivalent to a full rebuild's (the sacred invariant). A
      # skipped-everything run touched no rows, so stats need nothing.
      if outcomes.any?
        progress&.stage("source stats")
        ledgered_stage(ledger, "stats") { Store::SourceStats.derive!(db, note: "derived (incremental rebuild)") }
      end
      # P89-1 (owner ruling option c): the builders' own covering mechanism — a drifted
      # builders digest re-runs the corpus builders even when every source
      # is clean; the sentinel then records the code they just ran as.
      builders_ran = outcomes.any? || builders_dirty?(db)
      if builders_ran
        # The honkoku <- NDL catalog join re-merges onto replayed honkoku
        # rows (or a re-derived census) BEFORE the builders project it.
        progress&.stage("honkoku ndl catalog")
        ledgered_stage(ledger, "honkoku_ndl_catalog") do
          HonkokuNdlCatalog.new(catalog: db, canonical_dir: @config.canonical_dir).run
        end
      end
      axes, facets = corpus_builders(db, progress, ledger) if builders_ran
      if builders_ran
        Store::DerivationStamp.stamp_builders!(
          db, digest: DerivationFingerprint.builders_digest,
              migration_level: DerivationFingerprint.migration_level
        )
      end
      # P70/P71-6 (the derivability law): the lect journal re-derives on
      # EVERY incremental run — it is seconds-scale, and always-running
      # closes the hand-edit gap (an edited rulings file, facet rule, or
      # local/config overlay propagates immediately, dirty or clean).
      # Facet re-materialization rides only when something could have
      # changed (dirty replay or a journal delta). The links stage
      # stays DIRTY-ONLY (or --full-links): its member identities cost a
      # catalog pass against the cheap-clean-run design goal, and its
      # config lane (link_scopes.yml) is written by the batch CLIs live —
      # only a hand edit diverges, and that waits for the next full
      # rebuild or dirty incremental (stated in §1 and restore.md). When
      # it runs, clean scopes carry on their stamps (LinkStamps).
      progress&.stage("lect journal")
      journal_changed = ledgered_stage(ledger, "lect_journal") do
        journal = Store::LectJournal.open!(@config.lects_journal_path)
        begin
          before = journal_digest(journal)
          Store::LectJournal.rederive!(journal, catalog: db, config: @config)
          journal_digest(journal) != before
        ensure
          journal.disconnect
        end
      end
      link_failures = []
      if outcomes.any? || journal_changed
        progress&.stage("lect facets")
        ledgered_stage(ledger, "lect_facets") do
          Store::LectFacets.rebuild!(catalog: db, registry: Nabu::Lects.load_default(config: @config),
                                     progress: progress)
        end
        # P106-1: the dictionary-group census re-derives with the facet —
        # wholesale (few hundred rows, seconds), so replayed dictionary
        # sources and registry changes both land.
        progress&.stage("dictionary stats")
        ledgered_stage(ledger, "dictionary_stats") do
          Store::DictionaryStats.rebuild!(catalog: db, lects: Nabu::Lects.load_default(config: @config),
                                          shelf_dates: Nabu::LectShelfDates.load_default(config: @config))
        end
        # P106-5: replayed e84000/derge sources re-mint NULL titles — the
        # crosswalk re-fills in the same breath (seconds, no-op sans tree).
        progress&.stage("derge titles")
        ledgered_stage(ledger, "derge_titles") do
          E84000DergeTitles.new(catalog: db, canonical_dir: @config.canonical_dir).run
        end
        # A replayed aes source re-mints NULL titles the same way — the
        # AES <- AED header join re-fills them.
        progress&.stage("aes titles")
        ledgered_stage(ledger, "aes_titles") { AesAedTitles.new(catalog: db, canonical_dir: @config.canonical_dir).run }
      end
      # The work registry re-derives wholesale whenever a replay moved
      # documents or the builder code / config/works.yml drifted.
      if builders_ran
        progress&.stage("works")
        ledgered_stage(ledger, "works") { Store::WorkRegistry.rebuild!(catalog: db) }
      end
      healed = false
      if index_dirty
        # P112-4: the covering mechanism — index-core drift re-derives the
        # fulltext index whole, then the sentinel records the code it ran as.
        progress&.stage("fulltext index — index-core drift: full re-derivation")
        indexed = heal_index(db, fulltext, progress, ledger)
        healed = true
        Store::DerivationStamp.stamp_index!(
          db, digest: DerivationFingerprint.index_core_digest,
              migration_level: DerivationFingerprint.migration_level
        )
      elsif outcomes.empty? && !Store::Indexer.incremental_ready?(fulltext)
        indexed = heal_index(db, fulltext, progress, ledger)
        healed = true
      end
      reconcile_started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      # P87-3 (Q52a): reconcile the fulltext STAGE stamps — a derivation
      # version bump (the P86-3 postings widening is the type specimen)
      # surgically re-derives exactly its own stage against the kept
      # catalog; unreconcilable stages refuse loudly; a pre-P87 index
      # no-ops with the honest note.
      redone_stages, stage_refusal, stage_note = Store::Indexer.reconcile_stages!(
        catalog: db, fulltext: fulltext,
        sign_list: Nabu::SignList.load_default(config: @config),
        alignments: AlignmentRegistry.load(@config.alignments_path),
        cjk_slugs: @registry.cjk_slugs,
        trust: @trust_stages, progress: progress
      )
      raise Nabu::Error, stage_refusal if stage_refusal

      # Recorded only when a stage re-derived: a reconcile with nothing
      # stale is a stamp-table read whose ~0 s must not price the next one.
      if redone_stages.any?
        reconcile_seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - reconcile_started
        Store::StageTimings.record!(ledger, kind: TIMING_KIND, scope: "corpus", stage: "stage_reconcile",
                                            seconds: reconcile_seconds)
      end
      progress&.stage(stage_note) if stage_note
      indexed = (indexed || 0) + 1 if redone_stages.any? && indexed.nil?
      # The cjk bigram lane is REBUILD-CADENCE (2026-11-11 ruling): syncs
      # never write it, so the rebuild is where it catches up — rebuilt
      # whole when a flagged source replayed or the config flags drifted
      # from the built scope. A full index heal or a cjk stage re-derive
      # above already built it current.
      unless healed || redone_stages.include?("cjk")
        # Recorded only when the lane was rebuilt (rows = passages indexed);
        # an untouched lane returns nil and records nothing.
        ledgered_stage(ledger, "cjk_lane", rows_of: :itself.to_proc, skip_nil: true) do
          Store::Indexer.refresh_cjk_lane!(
            catalog: db, fulltext: fulltext, cjk_slugs: @registry.cjk_slugs,
            replayed_slugs: outcomes.map(&:slug), progress: progress
          )
        end
      end
      # P121-2: the lemma attestation rollups read the index AND the
      # timeline, so they re-derive (wholesale, after both settled) whenever
      # either could have moved: a dirty replay, a builders-digest drift
      # (the rollup builder is a carved builder file), or an index
      # re-derivation.
      if builders_ran || index_dirty || redone_stages.any?
        progress&.stage("lemma rollups")
        rollup_rows = Store::LemmaRollup.input_rows(db, fulltext_path)
        ledgered_stage(ledger, "lemma_rollups", rows_of: ->(_) { rollup_rows }) do
          Store::LemmaRollup.rebuild!(catalog: db, fulltext_path: fulltext_path,
                                      progress: ->(line) { progress&.note(line) })
        end
        # The century word counts read the same two inputs (the index's
        # size record, the timeline), so they re-derive on the same trigger.
        progress&.stage("century words")
        ledgered_stage(ledger, "century_words") { Store::CenturyWords.rebuild!(catalog: db, fulltext_path: fulltext_path) }
        # The prepared sample strata read the replayed passages and the
        # timeline: re-read for the sources whose stamps moved (wholesale
        # when the timeline's dates or the passage high-water mark moved).
        progress&.stage("passage strata")
        ledgered_stage(ledger, "passage_strata") { Store::PassageStrata.refresh!(catalog: db) }
        # The frequent terms' diachrony counted ahead reads both too, and
        # is stamped with the century words just derived.
        progress&.stage("century terms")
        ledgered_stage(ledger, "century_terms") do
          Store::CenturyTermWords.rebuild!(catalog: db, fulltext_path: fulltext_path)
        end
        # The sign search index reads the replayed shelves and the postings.
        progress&.stage("sign search")
        ledgered_stage(ledger, "sign_search") do
          Store::SignSearch.rebuild!(catalog: db, canonical_dir: @config.canonical_dir, fulltext_path: fulltext_path)
        end
        # Each source's runs of passage ids: the replay's new passages
        # (above the last build's mark) filed onto the runs.
        progress&.stage("tier runs")
        ledgered_stage(ledger, "tier_runs") { Store::TierRuns.refresh!(catalog: db) }
        # The distinct findspot texts of the id-less documents: the
        # replayed documents' texts, re-read whole (about a second).
        progress&.stage("findspot texts")
        ledgered_stage(ledger, "findspot_texts") { Store::FindspotTexts.refresh!(catalog: db) }
        # Each source's words and the copy runs (Store::SourceWords), off
        # the tier runs just filed.
        progress&.stage("source words")
        ledgered_stage(ledger, "source_words") do
          Store::SourceWords.rebuild!(catalog: db, fulltext_path: fulltext_path)
        end
      end
      # The links stage rides AFTER the index has settled (heal + stage
      # reconciliation), exactly as in the full rebuild: parallels mines
      # the fulltext index, and its scope stamp names the index code it
      # ran against — mining before an index-core re-derivation would mint
      # edges from the old index under a stamp claiming the new one.
      # --full-links runs it even when nothing was dirty (the owner's
      # forced self-check).
      links = nil
      if outcomes.any? || @full_links
        progress&.stage("links")
        links = ledgered_stage(ledger, "links") { rederive_links!(db, fulltext, progress: progress) }
        link_failures = links.failures
      end
      # P42-4: refresh the planner stats when dirty sources re-derived — their
      # replays revised the catalog and (per source) the index, so the
      # sqlite_stat1 both carry may no longer match (ops §10). A clean-swept run
      # touched no rows, so the existing stats still describe them.
      context = TailContext.new(progress: progress, outcomes: outcomes, run_id: run_id)
      projected = run_tail(tail, :projection, ledger, context)
      if builders_ran || projected.positive?
        analyzed = ledgered_stage(ledger, "analyze") { analyze_after_incremental(db, fulltext) }
      end
      # The journal re-minted above (every run) while the registry's
      # read-only overlay connections stayed open: fold its WAL back, as
      # the full rebuild's last stage does.
      progress&.stage("lects wal checkpoint")
      ledgered_stage(ledger, "lects_checkpoint") do
        Store::IndexMaintenance.checkpoint_aux!({ "lects" => @config.lects_journal_path }, progress: progress)
      end
      run_tail(tail, :closing, ledger, context)
      # Every stage returned: NOW the dirty replays' rows close "succeeded"
      # (Rebuild#replay leaves them open past the load).
      # The corpus lane stages ran for every replayed source: stamp the
      # lanes-ran marker so the next no-op sync reads its lanes lit.
      Store::RunRecorder.stamp_lanes!(open_runs)
      Store::RunRecorder.finish(open_runs)
      # The LAST act: the run row reads completed.
      Store::RebuildRuns.complete!(ledger, run_id)
      Result.new(db_path: db_path, outcomes: outcomes, cleans: cleans, skips: skips,
                 indexed: indexed, axes: axes, facets: facets, analyzed: analyzed,
                 link_failures: link_failures, trusted: trusted, links: links)
    rescue StandardError => e
      if ledger
        Store::RunRecorder.fail_open(open_runs, e)
        Store::RebuildRuns.fail!(ledger, run_id, e)
      end
      raise
    ensure
      db&.disconnect
      fulltext&.disconnect
      ledger&.disconnect
    end

    private

    # The incremental run's planned stage set, once the sweep has named
    # the dirty sources: their replays, the index re-derivation when the
    # index core drifted, and the tail stages every run reconciles.
    def incremental_plan(swept, index_dirty)
      replays = swept.reject { |item| %i[skip clean].include?(item.verdict.state) }
                     .map { |item| "replay:#{item.entry.slug}" }
      replays + (index_dirty ? %w[fulltext_index] : []) + %w[stage_reconcile cjk_lane lect_journal lects_checkpoint]
    end

    # A content digest of the journal's resolution-relevant columns —
    # the facet re-materialization trigger (order-independent via sum of
    # per-row hashes; a full scan, ~seconds on a 500k-row journal).
    def journal_digest(journal)
      journal[:lect_assignments].select_map(%i[urn code lect_id basis]).sum(&:hash)
    end

    # nil when incremental may proceed; otherwise the loud reason it may not.
    def refusal_reason
      return "no catalog at #{db_path} — full rebuild required (`nabu rebuild`)" unless File.exist?(db_path)

      with_readonly_catalog do |db|
        schema = DerivationFingerprint.schema_refusal(applied_migration_level(db))
        next schema if schema

        orphans = orphan_slugs(db)
        next nil if orphans.empty?

        "catalog rows/stamps exist for #{orphans.join(', ')} but no replayable canonical tree does — " \
          "a full rebuild would drop them; full rebuild required"
      end
    end

    # P89-1 + the owner UX rule (2026-10-07): pin every source's code
    # identity, announced — the warm pass was a silent prelude.
    def warm_code_identities(progress)
      sources = @registry.each_source.to_a
      progress&.stage("pinning code identities (#{sources.size} sources)")
      sources.each { |entry| fingerprints.warm(entry) }
    end

    # The sweep reads AND writes the plain-tree identity memo
    # (CanonicalIdentityCache, db/canonical_identities.json): an untouched
    # non-git tree answers from its census-keyed memo instead of being
    # re-hashed byte by byte; any census drift re-hashes it honestly. The
    # dry run warms the memo too — derived data, never a ledger record.
    def identity_cache_mode = :use

    # The verdict sweep, announced (owner UX rule 2026-10-07): a header
    # carrying the ETA (Nabu::Eta — the honest "first run — no estimate"
    # until a run has recorded one), one stage per fingerprinted tree (a
    # non-git tree is hashed file by file unless its identity memo is
    # census-fresh — the owner must see which tree the minutes go into;
    # the CLI closes each with its elapsed), and
    # a closing tally. +record+ appends the sweep's wall time to the
    # ledger's stage_timings (a real run; a dry run only reads). Verdicts
    # are exactly #verdict_from's — the announcing changes none.
    def sweep(db, progress, ledger:, record: false)
      entries = @registry.each_source.to_a
      total = entries.count { |entry| replayable?(entry) }
      progress&.note("verdict sweep: fingerprinting #{total} canonical trees — " \
                     "#{Nabu::Eta.for(ledger, **SWEEP_TIMING).render}")
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      memo_before = fingerprints.identity_cache_stats
      done = 0
      swept = entries.map do |entry|
        next skipped(entry) unless replayable?(entry)

        done += 1
        progress&.stage("verdict #{entry.slug} (#{done}/#{total})")
        swept_source(db, entry)
      end
      seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
      Store::StageTimings.record!(ledger, **SWEEP_TIMING, seconds: seconds, rows: total) if record
      progress&.note(tally(swept, seconds, memo_before))
      swept
    end

    def skipped(entry)
      Swept.new(entry: entry, verdict: Verdict.new(slug: entry.slug, state: :skip, reason: :no_canonical),
                fingerprint: nil, stamp: nil)
    end

    def swept_source(db, entry)
      fingerprint = fingerprint_for(db, entry)
      stamp = Store::DerivationStamp.fetch(db, entry.slug)
      Swept.new(entry: entry, verdict: verdict_from(entry, fingerprint, stamp),
                fingerprint: fingerprint, stamp: stamp)
    end

    # "verdicts: 150 clean · 40 dirty · 8 skipped (3m12s) ·
    #  memo: trees 140 hit 3 miss, repos 5160 hit 2 miss" — the memo
    # counts are THIS sweep's (deltas over +memo_before+): plain trees
    # answered by CanonicalIdentityCache, embedded git repos by
    # GitIdentityCache. A miss paid the full hash / full git call (racy
    # censuses included); bypasses (git-bearing trees at the plain memo,
    # uncensusable repos) are neither.
    def tally(swept, seconds, memo_before)
      counts = swept.map { |item| item.verdict.state }.tally
      "verdicts: #{counts.fetch(:clean, 0)} clean · #{counts.fetch(:dirty, 0)} dirty · " \
        "#{counts.fetch(:skip, 0)} skipped (#{Nabu::Eta.format_seconds(seconds)}) · " \
        "memo: #{memo_tally(memo_before)}"
    end

    def memo_tally(before)
      after = fingerprints.identity_cache_stats
      %i[trees repos].map do |memo|
        hit, miss = %i[hit miss].map { |key| after[memo].fetch(key, 0) - before[memo].fetch(key, 0) }
        "#{memo} #{hit} hit #{miss} miss"
      end.join(", ")
    end

    # The one tree a replay may WRITE: a dictionary's language-notes
    # accretion lands in the local-language shelf (Rebuild's sanctioned
    # P19-1 exception). The sweep runs before any replay, so this shelf
    # re-verifies once a replay has run (see #run).
    def replay_written?(entry) = entry.slug == LanguageShelf::SLUG

    def verdict_from(entry, fingerprint, stamp)
      drifts = fingerprint.drifts_against(stamp)
      return Verdict.new(slug: entry.slug, state: :clean, stamp_short: fingerprint.short) if drifts.empty?

      # A fold drift names the changed file(s) — the owner reads these lines.
      drifts = drifts.map do |drift|
        drift == :fold ? "fold(#{fingerprint.fold_blame(stamp).join(', ')})" : drift
      end
      Verdict.new(slug: entry.slug, state: :dirty, reasons: drifts)
    end

    # The current fingerprint, its fold digest scoped by the catalog's own
    # language census for the source (P39-1). Honest at verdict time because
    # a clean canonical+parser implies re-derivation would mint the same
    # language set the census reads; when they are NOT clean the source is
    # dirty through those components regardless of the fold set.
    def fingerprint_for(db, entry)
      fingerprints.for_source(entry, languages: Store::DerivationStamp.derived_languages(db, entry.slug))
    end

    def builders_dirty?(db)
      Store::DerivationStamp.builders_digest(db) != DerivationFingerprint.builders_digest
    end

    # P112-4: an absent sentinel reads dirty (self-heals with one index
    # rebuild — the safe direction).
    def index_core_dirty?(db)
      Store::DerivationStamp.index_digest(db) != DerivationFingerprint.index_core_digest
    end

    # May +entry+ be re-stamped without replay (P89-1, owner ruling option b)? Only
    # when every NON-parser component matches its stamp DIRECTLY (the
    # drift_against blame order reports the first drift only — a parser
    # drift could mask a fold or config one) AND the code voucher confirms
    # the source's own parser closure predates the trust +horizon+ (the
    # eldest stamp — see #run for why never the source's own stamped_at).
    # Then the drift can only live in shared-core code, which the owner's
    # flag attests is content-neutral for existing rows.
    def trustable?(entry, stamp, fingerprint, horizon)
      return false if stamp.nil? || fingerprint.weak? || horizon.nil?
      return false unless stamp[:migration_level] == fingerprint.migration_level &&
                          stamp[:canonical_identity] == fingerprint.canonical_identity &&
                          stamp[:fold_digest] == fingerprint.fold_digest &&
                          stamp[:config_json] == fingerprint.config_json

      @code_voucher.vouches?(files: fingerprints.parser_files(entry), since: horizon)
    end

    def with_readonly_catalog
      db = Store.connect(db_path, readonly: true)
      yield db
    ensure
      db&.disconnect
    end

    # The ledger, read-only, for the dry run's estimate — nil when the file
    # is absent (Eta reads nil as "first run — no estimate").
    def with_readonly_ledger
      return yield(nil) unless File.exist?(history_path)

      ledger = Store.connect(history_path, readonly: true)
      yield ledger
    ensure
      ledger&.disconnect
    end

    def applied_migration_level(db)
      return 0 unless db.table_exists?(:schema_info)

      db[:schema_info].get(:version).to_i
    end

    # Catalog slugs (source rows or stamps) with no replayable canonical
    # tree behind them: a full rebuild would drop their rows; incremental
    # must refuse rather than strand them (class doc). Only a slug that HOLDS
    # something counts: a source enabled and attempted but never fetched
    # (its host refused) leaves a bare sources row and no document or
    # dictionary row — a full rebuild has nothing of it to drop, so the
    # sweep sizes the rest and names it "skip (no canonical data)".
    def orphan_slugs(db)
      replayable = @registry.each_source.select { |entry| replayable?(entry) }.map(&:slug)
      known = db.table_exists?(:sources) ? db[:sources].select_map(:slug) : []
      ((known | Store::DerivationStamp.slugs(db)).sort - replayable).select { |slug| holds_rows?(db, slug) }
    end

    # Does +slug+ hold any document or dictionary row (withdrawn ones
    # included — a tombstone is a row a full rebuild would drop too)?
    def holds_rows?(db, slug)
      source_id = db[:sources].where(slug: slug).get(:id) if db.table_exists?(:sources)
      return false if source_id.nil?

      %i[documents dictionaries].any? do |table|
        db.table_exists?(table) && !db[table].where(source_id: source_id).empty?
      end
    end

    # Notes/language/source grains mint neither passages nor dictionary
    # entries — no index work (the SyncRunner rule, P26-5).
    def index_inert?(entry)
      SyncRunner::INDEX_INERT_KINDS.include?(entry.adapter_class.content_kind)
    end

    # The per-source FTS/lemma/trigram delete+reinsert (P26-5). Falls back to
    # the full Indexer.rebuild! internally if the index file predates the
    # incremental tables (self-healing, still ≡ full).
    # Ledgered as stage "index_refresh" (rows = the slice's live members) —
    # except when the fulltext is not incremental-ready: refresh_source!
    # then takes the FULL index fallback, deliberately unrecorded (a whole-
    # index wall time under one source's slice stage would inflate every
    # estimate reading it; heal_index prices the whole index instead).
    def refresh_index(db, fulltext, entry, progress = nil, ledger = nil)
      return refresh_slice(db, fulltext, entry, progress) unless Store::Indexer.incremental_ready?(fulltext)

      ledgered_stage(ledger, "index_refresh", scope: entry.slug, rows_of: :itself.to_proc) do
        refresh_slice(db, fulltext, entry, progress)
      end
    end

    def refresh_slice(db, fulltext, entry, progress)
      members = Store::Indexer.refresh_source!(
        catalog: db, fulltext: fulltext, slug: entry.slug,
        alignments: alignments, fuzzy_slugs: @registry.fuzzy_slugs,
        cjk_slugs: @registry.cjk_slugs,
        lemma_tiers: @registry.lemma_tiers,
        reflexes_changed: entry.adapter_class.content_kind == :dictionary,
        sign_list: Nabu::SignList.load_default(config: @config),
        progress: progress,
        lemma_layers: Store::LemmaLayers.load(@config.canonical_dir),
        # The cjk lane refresh after the replays rebuilds a flagged
        # replayed source's lane whole — an append here would be paid twice.
        cjk_append: false
      )
      # Migration 054: the finished slice's membership, fts_behind cleared.
      Store::SourceAggregates.index_refreshed!(db, slug: entry.slug, members: members)
      members
    end

    # Timeline + facets have no per-source seam (class doc): whole-table
    # projections, re-run whenever anything re-derived. Each builder is a
    # ledgered stage named as the full rebuild names it; rows nil — the
    # full rebuild's corpus denominator (the indexed passage count) is not
    # in hand here, so these rows read verbatim.
    def corpus_builders(db, progress, ledger = nil)
      progress&.stage("timeline")
      axes = ledgered_stage(ledger, "timeline") do
        Store::TimelineBuilder.rebuild!(catalog: db, canonical_dir: @config.canonical_dir)
      end
      # P122-1: the armed silver-date lane re-projects behind the timeline.
      progress&.stage("silver dates")
      ledgered_stage(ledger, "silver_dates") { Store::SilverDates.replay!(catalog: db, shelf: DateShelf.present(@config)) }
      # P152: the armed silver-meter lane re-projects behind the gold
      # meter producers (replay_enrichments ran before the builders).
      progress&.stage("silver meter")
      ledgered_stage(ledger, "silver_meter") { Store::SilverMeter.replay!(catalog: db, shelf: MeterShelf.present(@config)) }
      # The timeline rebuild just dropped every document_axes row, the
      # nabu-places registry matches included — re-project them here like
      # the full path does, or they stay silently absent until the next
      # full rebuild or builders:refresh.
      progress&.stage("place apply")
      ledgered_stage(ledger, "place_apply") { Nabu::PlaceApply.run(catalog: db, canonical_dir: @config.canonical_dir) }
      # The timeline rebuild drops EVERY axis row, this lane included —
      # before 2026-10-13 only a full rebuild restored it.
      progress&.stage("artifact scripts")
      ledgered_stage(ledger, "artifact_scripts") do
        Store::ArtifactScripts.derive!(db, config_path: @config.artifact_scripts_path,
                                           registry: Nabu::Lects.load_default(config: @config))
      end
      progress&.stage("facets")
      facets = ledgered_stage(ledger, "facets") do
        Store::FacetBuilder.rebuild!(catalog: db, facet_map: Nabu::FacetMap.load_default(config: @config))
      end
      # The kind axis (P99-2) projects FROM the facet rows just re-minted,
      # so it always rides directly behind FacetBuilder.
      progress&.stage("kind axis")
      ledgered_stage(ledger, "kind_axis") do
        Store::KindBuilder.rebuild!(catalog: db, kinds: Nabu::Kinds.load_default(config: @config),
                                    progress: progress, canonical_dir: @config.canonical_dir)
      end
      progress&.stage("passage facets")
      ledgered_stage(ledger, "passage_facets") do
        Store::PassageFacetBuilder.rebuild!(catalog: db, facet_map: Nabu::FacetMap.load_default(config: @config))
      end
      progress&.stage("entity index")
      ledgered_stage(ledger, "entity_index") do
        Store::EntityIndex.rebuild!(catalog: db, sources: Store::EntityIndex.load_default(config: @config))
      end
      progress&.stage("loan index")
      ledgered_stage(ledger, "loan_index") { Store::LoanIndex.rebuild!(catalog: db) }
      progress&.stage("entry facets")
      ledgered_stage(ledger, "entry_facets") do
        Store::EntryFacetBuilder.rebuild!(catalog: db, facet_map: Nabu::FacetMap.load_default(config: @config))
      end
      progress&.stage("hiero postings")
      ledgered_stage(ledger, "hiero_postings") do
        Store::HieroPostingsBuilder.rebuild!(catalog: db, canonical_dir: @config.canonical_dir,
                                             progress: progress)
      end
      progress&.stage("sign concordances")
      ledgered_stage(ledger, "sign_concordances") do
        Store::SignConcordances.rebuild!(catalog: db, canonical_dir: @config.canonical_dir)
      end
      progress&.stage("han keys")
      ledgered_stage(ledger, "han_keys") do
        Store::HanKeys.rebuild!(catalog: db, canonical_dir: @config.canonical_dir)
      end
      [axes, facets]
    end

    # Nothing was dirty but the index file is missing/pre-incremental: a
    # skipped-everything run must still leave the state ≡ full rebuild.
    # Ledgered as stage "fulltext_index" with rows = the passages indexed
    # (the whole index — the same work the full rebuild's index sub-stages
    # price).
    def heal_index(db, fulltext, progress, ledger = nil)
      progress&.stage("fulltext index")
      ledgered_stage(ledger, "fulltext_index", rows_of: :itself.to_proc) do
        Store::Indexer.rebuild!(catalog: db, fulltext: fulltext, alignments: alignments,
                                fuzzy_slugs: @registry.fuzzy_slugs, cjk_slugs: @registry.cjk_slugs,
                                lemma_tiers: @registry.lemma_tiers,
                                sign_list: Nabu::SignList.load_default(config: @config),
                                lemma_layers: Store::LemmaLayers.load(@config.canonical_dir),
                                progress: progress, narrate: true).tap { Store::SourceAggregates.index_rebuilt!(db) }
      end
    end

    # Run the block and append its wall time to stage_timings (kind
    # TIMING_KIND); +rows_of+ maps the block's value to the stage's work
    # size (nil = no honest denominator in hand), +skip_nil+ records
    # nothing for a nil value (the stage found nothing to do). A raise
    # propagates and records nothing — a half-run stage would be a lie
    # (RebuildProfile#measure's rule). Recording never alters the value.
    # The caller's tail stages of +group+, each announced (when labelled),
    # timed into the ledger when it did work, and on failure named on the
    # run row. Returns how many of them did work.
    def run_tail(tail, group, ledger, context)
      tail.select { |stage| stage.group == group }.count do |stage|
        label = stage.label
        context.progress&.stage(label) if label
        !ledgered_stage(ledger, stage.key.to_s, skip_nil: true) { stage.work.call(context) }.nil?
      end
    end

    def ledgered_stage(ledger, stage, scope: "corpus", rows_of: nil, skip_nil: false)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      result = yield
      unless skip_nil && result.nil?
        Store::StageTimings.record!(ledger, kind: TIMING_KIND, scope: scope, stage: stage,
                                            seconds: Process.clock_gettime(Process::CLOCK_MONOTONIC) - started,
                                            rows: rows_of&.call(result))
      end
      result
    end

    def alignments
      @alignments ||= AlignmentRegistry.load(@config.alignments_path)
    end

    # P42-4: bounded ANALYZE of the catalog and the fulltext index after the
    # dirty replays, mirroring the full rebuild's post-index refresh.
    def analyze_after_incremental(db, fulltext)
      Store::AnalyzeReport.new(scope: "catalog + index",
                               seconds: Store.analyze!(db) + Store.analyze!(fulltext))
    end
  end
end
