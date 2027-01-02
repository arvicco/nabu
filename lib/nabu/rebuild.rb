# frozen_string_literal: true

require "fileutils"

module Nabu
  # `nabu rebuild` — the proof of the one-way data-flow invariant (architecture
  # §1): drop the derived catalog db and regenerate it from canonical/ alone.
  #
  # PARSE-ONLY. Rebuild NEVER calls Adapter#fetch — there is no network here. It
  # replays the canonical snapshot each source already fetched, so `db/` is a
  # pure function of `canonical/` (plus, eventually, the enrichment journal).
  # Consequences of that stance:
  #
  # - A source whose canonical dir is missing or empty was never synced, so
  #   there is nothing local to replay: it is SKIPPED (a note, not an error, and
  #   no run row) rather than fetched.
  # - sync_policy (auto/manual/frozen) is irrelevant to rebuild: policies gate
  #   network syncs, and rebuild does no network. We replay whatever is local.
  # - Disabled sources ARE replayed when their canonical dir exists: the data is
  #   already local and licensed, and `enabled` gates *future* syncs, not replay
  #   of data on disk.
  # - A fresh rebuild should quarantine nothing; LoadReport.errored > 0 means a
  #   parser regression (P1-4), so it is surfaced as a warning (collected, never
  #   aborting the rebuild).
  class Rebuild
    # How many parsed documents the plain Loader batches into one transaction
    # during rebuild (P36-2). Rebuild replays each source as pure inserts, so
    # ~one commit per document is wasteful; batching collapses them while a
    # per-document savepoint keeps a bad document from rolling back its batch.
    # A FIXED batch (not one transaction per whole source) bounds the
    # uncommitted WAL frames a 353k-document source (cdli) would otherwise pile
    # up — the memory/disk ceiling the single-mega-transaction alternative
    # lacked (measured: the fixed batch matches its speed without the ceiling).
    # The loader additionally caps a batch at Loader::TX_BATCH_ROWS buffered
    # passages (P37-7): a document count alone let mega-document sources
    # (kanripo/cbeta shape) turn one batch into a multi-GB transaction whose
    # savepoint statement journal — in RAM under the rebuild pragmas'
    # temp_store=MEMORY — caused the measured ×1.6–3.4 load regression.
    LOAD_TX_BATCH = 1_000

    # P78-r2: the indexer's timed sub-stages — what the "fulltext index"
    # umbrella estimate sums over (see index_eta): every corpus stage
    # Indexer.rebuild! times, the cjk lane and the six tail lanes included.
    INDEX_ETA_STAGES = %w[fts_lemma trigram cjk passage_chars passage_signs alignment reflex
                          clarify translations glosses annotations gloss_lines meaning].freeze

    # A source that was replayed, carrying its LoadReport. +quarantine+
    # (P18-7) is the DELTA-aware quarantine finding for this replay — nil when
    # the errored count matches the recorded ledger baseline, so a standing
    # (audited) quarantine population no longer shouts "parser regression?" at
    # every rebuild while a CHANGE still does, loudly, with the delta.
    # #warning_lines adds the loader's parse-settlement lines
    # (LoadReport#parse_withdrawal_messages): the held documents a failing
    # parse withdrew, and a tripped parse breaker — never folded into the
    # errored count. An incremental replay can meet both; a fresh full
    # rebuild holds no rows, so there they stay empty. +noun+ names the
    # report's grain in those lines (entries for a dictionary source, both
    # for a passages source with a dictionary lane).
    Outcome = Data.define(:slug, :report, :quarantine, :noun) do
      def initialize(slug:, report:, quarantine: nil, noun: Store::LoadReport::DOCUMENT_NOUN)
        super
      end

      def warning_lines
        [quarantine&.message, *report&.parse_withdrawal_messages(slug, noun: noun)].compact
      end

      def warning? = warning_lines.any?
    end

    # A source left untouched because it has no local canonical data yet.
    Skip = Data.define(:slug, :reason)

    # What a rebuild did. +indexed+ is the passage count in the freshly rebuilt
    # fulltext index (architecture §2): a fresh index is part of "loaded".
    Result = Data.define(:db_path, :db_existed, :outcomes, :skips, :indexed, :axes, :facets, :profile,
                         :analyzed, :link_failures, :links) do
      # +axes+ (P15-2) is the TimelineBuilder::Summary of the timeline
      # regenerated from canonical after replay; +facets+ (P17-2) the
      # FacetBuilder::Summary of the genre-facet table projected from the
      # replayed documents' metadata. +profile+ (P36-0) is the always-on
      # RebuildProfile of per-source/per-stage wall times (nil only for the
      # pre-P36 construction paths). All default nil so every existing
      # construction stays valid.
      # +analyzed+ (P42-4) is the Store::AnalyzeReport of the post-rebuild
      # planner-stats refresh — a full rebuild re-derives the whole catalog and
      # index, so it ALWAYS analyzes both (the freshly-loaded db had no
      # sqlite_stat1 at all). nil only for the pre-P42-4 construction paths.
      # +link_failures+ (P70-3b) — the links stage's contained per-producer
      # failures ("slug: message" strings): the summary must name the gaps a
      # partial links re-mine left, never claim a clean rebuild over them.
      # +links+ is the LinkStamps::Outcome of the links stage (carried /
      # mined / self-check verdicts — its #summary is the result line).
      def initialize(db_path:, db_existed:, outcomes:, skips:, indexed:, axes: nil, facets: nil,
                     profile: nil, analyzed: nil, link_failures: [], links: nil)
        super
      end

      # Outcomes that quarantined at least one document (parser regressions).
      def warnings = outcomes.select(&:warning?)
    end

    # What a rebuild WOULD do, for --dry-run. +items+ is a list of
    # [slug, :replay | :skip_no_canonical] pairs in registration order.
    Plan = Data.define(:db_path, :db_exists, :items)

    # How many forked parse workers (Nabu::ParsePool) a parallel_parse?
    # source's replay fans out to; 1 is the serial path exactly. Sources
    # whose adapter does not opt in always replay in-process.
    attr_reader :parse_workers

    # +full_links+ (`--full-links`): the links stage carries nothing this
    # run — every scope re-mines and the would-be-carried ones are compared
    # against their stamps (the self-check, forced now).
    # +parse_workers+: nil takes ParsePool.default_workers (cores − 1,
    # capped); the CLI passes `--parse-workers` / the rebuild.parse_workers
    # setting.
    def initialize(config:, registry:, full_links: false, parse_workers: nil)
      @config = config
      @registry = registry
      @full_links = full_links
      @parse_workers = parse_workers || ParsePool.default_workers
    end

    # Describe a would-be rebuild without changing anything on disk.
    def plan
      Plan.new(
        db_path: db_path,
        db_exists: File.exist?(db_path),
        items: @registry.each_source.map do |entry|
          [entry.slug, replayable?(entry) ? :replay : :skip_no_canonical]
        end
      )
    end

    # Delete the catalog db file, re-migrate a fresh one, and replay every
    # source that has local canonical data. Returns a Result. Never touches
    # canonical/ (one sanctioned exception, P19-1: a replayed dictionary
    # source's language-notes accretion writes the local-language dossier
    # shelf through Nabu::LanguageShelf — deterministic and idempotent, a
    # byte-level no-op when the sections already exist) — and NEVER touches
    # the history ledger (P7-1): the ledger is
    # opened (created on a fresh machine; a pre-P7-1 catalog's history is
    # lifted into it first, BEFORE the file is deleted) but only appended to,
    # via the per-source "rebuild"-kind run rows. Runs/pins/revisions recorded
    # before the rebuild survive it by construction. +progress+ (a
    # Nabu::ProgressReporter or nil) is threaded into each source's loader for
    # live per-document ticks; the runner stays print-free.
    #
    # +tail+ (TailStage list): the stages a caller adds on the built
    # library — the CLI's lemma-shelf projection, the form tables, the
    # verification, the backup (Ops::RebuildTail). The :projection group
    # runs after the links stage and BEFORE the planner statistics (so
    # ANALYZE reads what the projection wrote); the :closing group runs
    # after the run's own last stage and before the run row completes, so
    # a failing verification is the run's failure.
    # +code_digest+: the content digest of the derivation code this run
    # starts on (the caller reads it — Ops::StampTouch#content_digest),
    # recorded on the run row for a later resume to be judged by.
    def run(progress: nil, tail: [], code_digest: nil)
      # P70 fail-fast: a malformed hand edit to config/lect_rulings.yml must
      # refuse HERE — before the db drop and the hours of replay the late
      # lect-journal stage would otherwise waste.
      LectRulings.validate!(@config.lect_rulings_paths)
      @open_runs = []
      @current_stage = nil
      db_existed = File.exist?(db_path)
      ledger = Store::Ledger.open_with_lift!(history_path: history_path, catalog_path: db_path)
      # The run is machine-visible from its first act (Store::RebuildRuns):
      # a ledger row at START, completed_at stamped as the LAST act below —
      # a killed run leaves a row that says so.
      run_id = Store::RebuildRuns.start!(ledger, mode: "full", planned_stages: stage_names(tail),
                                                 code_digest: code_digest)
      # P36-0: the always-on stage profiler. Cheap (a monotonic sample per stage
      # boundary; per document for parse/insert), so it runs on every rebuild.
      # Since P78-r1 its facts persist to the LEDGER (stage_timings —
      # operational history outside db/, so still rebuild-safe: db/ stays
      # f(canonical)), and each stage now flushes the moment it RETURNS
      # (stage_flusher), never only at a successful run end.
      flushed = []
      profile = RebuildProfile.new(on_measure: stage_flusher(ledger, flushed))
      # Sidecars go WITH each db (Store.drop_database_files! — the 2026-08-02
      # incident: a held -shm surviving the drop poisons the fresh file).
      Store.drop_database_files!(db_path)
      Store.drop_fulltext_files!(fulltext_path) # the index (and its lane files) is derived-of-derived; drop it too
      db = fresh_db
      # P36-2: bulk-load with the non-unique secondary indexes DROPPED, then
      # build them in one pass at the end (Store.create_deferred_indexes!). A
      # crashed rebuild is simply re-run, so a transiently index-less db is safe.
      Store.drop_deferred_indexes!(db)
      fulltext = Store.connect_fulltext(fulltext_path, rebuild: true)
      outcomes = []
      skips = []
      # P89-1: pin every source's code identity BEFORE any replay — a stamp
      # minted hours into the run must describe the code the run loaded, not
      # whatever sits on disk by then (DerivationFingerprint#warm). The
      # links producers' code identity is pinned for the same reason.
      @current_stage = "code_identities"
      profile.measure(scope: RebuildProfile::CORPUS, stage: :code_identities) do
        warm_link_code
        @registry.each_source { |entry| fingerprints.warm(entry) }
      end
      # Warming must COMPLETE before the first replay begins; folding it into
      # the replay loop would warm the last source hours after load time,
      # recreating the lying stamp.
      @registry.each_source do |entry|
        if replayable?(entry)
          @current_stage = "load:#{entry.slug}"
          progress&.stage(entry.slug, eta: load_eta(ledger, entry.slug))
          # The :load roll-up is the authoritative per-source number (parse +
          # insert + adapter build + run-recorder); parse/insert split rides
          # inside it via the loader's component timers.
          outcomes << profile.measure(scope: entry.slug, stage: :load) do
            replay(db, ledger, entry, progress, profile)
          end
          # The stamp hashes the source's canonical tree (the full rebuild
          # never reads the identity memo) — its own per-source stage.
          profile.measure(scope: entry.slug, stage: :stamp) { stamp!(db, entry) }
          Store::RebuildRuns.done!(ledger, run_id, @current_stage)
        else
          skips << Skip.new(slug: entry.slug, reason: :no_canonical)
        end
      end
      # Every source is back: from here on a failed stage leaves a library
      # whose done stages stand, and `nabu rebuild --resume` runs the rest.
      Store::RebuildRuns.replay_runs!(ledger, run_id, open_runs.map(&:id))
      Store::RebuildRuns.done!(ledger, run_id, Store::RebuildRuns::LOADS_DONE)
      values = run_stages(db, fulltext, ledger, run_id, profile, flushed, progress, tail,
                          done: [], outcomes: outcomes)
      result(values, profile, db_existed: db_existed, outcomes: outcomes, skips: skips)
    rescue StandardError => e
      fail_run(ledger, run_id, e)
      raise
    ensure
      db&.disconnect
      fulltext&.disconnect
      ledger&.disconnect
    end

    # `nabu rebuild --resume`: continue the latest full run that failed
    # AFTER its loads (Store::RebuildRuns.resumable — else a Nabu::Error
    # with the one-line reason). Nothing is dropped: the catalog the run
    # built stays, the stages it finished are skipped, the rest run in
    # order under the same run row; the fulltext index is built afresh
    # only when its stage never returned. The replay rows the first
    # process left failed are reopened and close with the run.
    # +code_digest+: the derivation code's content digest now, compared
    # with the one the run started on (nil: judged by the commit).
    def resume(progress: nil, tail: [], code_digest: nil)
      LectRulings.validate!(@config.lect_rulings_paths)
      @current_stage = nil
      ledger = Store::Ledger.open!(history_path)
      resumable = Store::RebuildRuns.resumable(ledger, code_digest: code_digest)
      raise Nabu::Error, "rebuild --resume: #{resumable.refusal}" if resumable.refusal
      raise Nabu::Error, "rebuild --resume: no catalog at #{db_path} — run `nabu rebuild`" unless File.file?(db_path)

      run_id = resumable.id
      Store::RebuildRuns.resume!(ledger, run_id)
      @open_runs = Store::RunRecorder.reopen(Store::RebuildRuns.replay_runs(ledger, run_id))
      flushed = []
      profile = RebuildProfile.new(on_measure: stage_flusher(ledger, flushed))
      db = Store.connect_catalog(db_path, rebuild: true)
      Store.drop_fulltext_files!(fulltext_path) unless resumable.done.include?(INDEX_STAGE.to_s)
      fulltext = Store.connect_fulltext(fulltext_path, rebuild: true)
      warm_link_code
      values = run_stages(db, fulltext, ledger, run_id, profile, flushed, progress, tail,
                          done: resumable.done, outcomes: [])
      result(values, profile, db_existed: true, outcomes: [], skips: [])
    rescue StandardError => e
      fail_run(ledger, run_id, e)
      raise
    ensure
      db&.disconnect
      fulltext&.disconnect
      ledger&.disconnect
    end

    # The done-stage name of the fulltext index (its sub-stages are timed
    # by the indexer itself).
    INDEX_STAGE = :fulltext_index

    # One stage of the run after the loads: +key+ names it in the ledger
    # (done_stages, stage_timings), +label+ announces it (nil: silent),
    # +eta+ the ledger stage its estimate reads (:index: the indexer's
    # sub-stages summed), +measure+ whether the profile times it, +work+
    # the block (its value is kept under +key+).
    Step = Data.define(:key, :label, :eta, :measure, :work)

    # A stage a caller adds on the built library (#run's +tail+). +group+
    # :projection runs after the links stage and before the planner
    # statistics; :closing after the run's own last stage. +label+ nil:
    # the work announces itself. +work+ is called with a TailContext.
    TailStage = Data.define(:key, :label, :group, :work) do
      def initialize(key:, work:, label: nil, group: :closing) = super
    end

    # What a tail stage is handed: the progress reporter, the replayed
    # sources' outcomes (empty on a resume) and the run row's id.
    TailContext = Data.define(:progress, :outcomes, :run_id)

    # The ordered stages after the loads — declared once, run by #run and
    # by #resume (which skips the done ones).
    class StagePlan
      def initialize
        @steps = []
      end

      # An announced stage; +label+ is the literal the progress line and
      # the stage guide read.
      def stage(label, key:, eta: nil, measure: true, &work)
        @steps << Step.new(key: key, label: label, eta: eta, measure: measure, work: work)
      end

      # A timed stage with no announcement of its own.
      def quiet(key, measure: true, &work)
        @steps << Step.new(key: key, label: nil, eta: nil, measure: measure, work: work)
      end

      def add(step) = @steps << step

      def steps = @steps.dup
    end

    # The stage names a full run plans, in run order: every replayable
    # source's load, the loads marker, then every stage after the loads
    # (the caller's tail included).
    def stage_names(tail = [])
      loads = @registry.each_source.select { |entry| replayable?(entry) }.map { |entry| "load:#{entry.slug}" }
      loads + [Store::RebuildRuns::LOADS_DONE] + corpus_plan(nil, nil, nil, {}, tail, nil).steps.map { _1.key.to_s }
    end

    private

    def result(values, profile, db_existed:, outcomes:, skips:)
      Result.new(db_path: db_path, db_existed: db_existed, outcomes: outcomes, skips: skips,
                 indexed: values[:indexed], axes: values[:timeline], facets: values[:facets], profile: profile,
                 analyzed: values[:analyze], link_failures: values[:links]&.failures || [], links: values[:links])
    end

    # Run every step of the corpus plan not in +done+, in order: each
    # announced, timed, its value kept, and recorded done as it returns.
    # Then the run closes: the replay rows succeed and the row completes.
    def run_stages(db, fulltext, ledger, run_id, profile, flushed, progress, tail, done:, outcomes:)
      @profile = profile
      values = {}
      context = TailContext.new(progress: progress, outcomes: outcomes, run_id: run_id)
      corpus_plan(db, fulltext, progress, values, tail, context).steps.each do |step|
        next if done.include?(step.key.to_s)

        @current_stage = step.key.to_s
        label = step.label
        progress&.stage(label, eta: stage_eta(ledger, step.eta)) if label
        values[step.key] = if step.measure
                             profile.measure(scope: RebuildProfile::CORPUS, stage: step.key) { step.work.call }
                           else
                             step.work.call
                           end
        # The corpus stages' work-size denominator (the indexed passage
        # count) is stamped as soon as it is known, so a run that fails
        # later leaves it on the rows a resume reads.
        Store::StageTimings.denominate!(ledger, flushed, rows: values[:indexed]) if values[:indexed]
        Store::RebuildRuns.done!(ledger, run_id, step.key)
      end
      values[:indexed] ||= indexed_before(ledger)
      # P78-r1: the profiler's facts OUTLIVE the run — each stage already
      # flushed to the ledger's stage_timings as it returned (stage_flusher);
      # what remains is the corpus stages' work-size denominator, known once
      # the index stage returned. The ledger lies outside db/ (operational
      # history, never dropped here), so the derivability law holds: db/
      # stays f(canonical) and the timings survive it by construction.
      Store::StageTimings.denominate!(ledger, flushed, rows: values[:indexed])
      # Every stage returned: NOW the replay rows close "succeeded".
      # The corpus lane stages ran for every replayed source: stamp the
      # lanes-ran marker so the next no-op sync reads its lanes lit.
      Store::RunRecorder.stamp_lanes!(open_runs)
      Store::RunRecorder.finish(open_runs)
      # The LAST act: the run row reads completed.
      @current_stage = nil
      Store::RebuildRuns.complete!(ledger, run_id)
      values
    end

    # A stage raised: the replay rows still open close "failed after the
    # load" (a signal-kill rescues nothing and leaves them open — also
    # true), and the run row records the error and the stage while staying
    # incomplete.
    def fail_run(ledger, run_id, error)
      return unless ledger

      Store::RunRecorder.fail_open(open_runs, error)
      Store::RebuildRuns.fail!(ledger, run_id, error, stage: @current_stage)
    end

    # The indexed passage count a resume did not re-derive: the index
    # stage's own ledger row.
    def indexed_before(ledger)
      Store::StageTimings.last(ledger, kind: "rebuild", scope: "corpus", stage: "fts_lemma")&.dig(:rows)
    end

    def stage_eta(ledger, eta)
      case eta
      when nil then nil
      when :index then index_eta(ledger)
      else corpus_eta(ledger, eta)
      end
    end

    # Every stage after the loads, in run order. +values+ collects each
    # stage's value. Called with nil handles only to name the stages
    # (#stage_names): no block runs then.
    def corpus_plan(db, fulltext, progress, values, tail, context)
      plan = StagePlan.new
      plan.quiet(:enrichments) { replay_enrichments(db) }
      plan.quiet(:place_index) { replay_place_index(db) }
      plan.quiet(:person_index) { replay_person_index(db) }
      # P36-2: the bulk insert is done — build the deferred secondary indexes in
      # one pass BEFORE the query-side stages (timeline/facets/indexer). Their
      # passages.document_id joins never waited on this step: the unique
      # (document_id, sequence) index serves them and is never deferred.
      plan.quiet(:deferred_indexes) { Store.create_deferred_indexes!(db) }
      # The honkoku <- ndl-kotenseki catalog join writes each NDL-held
      # material's NDL record onto its honkoku row BEFORE the builders,
      # which project it (facet map + MetadataDates); absent census = the
      # honest no-op.
      plan.stage("honkoku ndl catalog", key: :honkoku_ndl_catalog) do
        HonkokuNdlCatalog.new(catalog: db, canonical_dir: @config.canonical_dir).run
      end
      # The timeline (P15-2) is f(canonical): rebuild it from canonical
      # into the fresh catalog AFTER every source is back (it joins by urn), so
      # `nabu rebuild` regenerates document_axes and the invariant holds.
      plan.stage("timeline", key: :timeline, eta: "timeline") do
        Store::TimelineBuilder.rebuild!(catalog: db, canonical_dir: @config.canonical_dir)
      end
      # P122-1: the silver-date lane rides directly behind the timeline
      # (which just dropped every axis row) — re-projected from the
      # local-dates shelf only when the owner armed it (`nabu silver-dates
      # --project`); db/ stays f(canonical, config, local).
      plan.stage("silver dates", key: :silver_dates) do
        Store::SilverDates.replay!(catalog: db, shelf: DateShelf.present(@config))
      end
      # P152: the armed silver-meter lane re-projects from the local-meter
      # shelf into the enrichments table the gold producers just re-derived
      # (it skips every gold-covered passage, so it must follow them).
      plan.stage("silver meter", key: :silver_meter) do
        Store::SilverMeter.replay!(catalog: db, shelf: MeterShelf.present(@config))
      end
      # P63-7: the nabu-places registry projection re-runs AFTER the lanes
      # rebuilt document_axes (NULL-only, adapter-asserted wins) — db/ stays
      # a pure function of canonical/ incl. the registry under it. A missing
      # registry is the honest no-op.
      plan.stage("place apply", key: :place_apply) do
        Nabu::PlaceApply.run(catalog: db, canonical_dir: @config.canonical_dir)
      end
      # The facet table (P17-2) projects from the documents just replayed
      # (their metadata_json is f(canonical)), so it regenerates here too.
      plan.stage("facets", key: :facets, eta: "facets") do
        Store::FacetBuilder.rebuild!(catalog: db, facet_map: Nabu::FacetMap.load_default(config: @config))
      end
      # The kind axis (P99-2, owner-ruled 2026-09-13) projects FROM the facet rows just
      # re-minted, so it rides directly behind FacetBuilder; nil config
      # files = lane off, zero rows.
      plan.stage("kind axis", key: :kind_axis) do
        Store::KindBuilder.rebuild!(catalog: db, kinds: Nabu::Kinds.load_default(config: @config),
                                    progress: progress, canonical_dir: @config.canonical_dir)
      end
      # The passage-grain facet lane projects the replayed passages'
      # annotations under facet_map.yml's passage_fields (the same config
      # as the document lane above).
      plan.stage("passage facets", key: :passage_facets) do
        Store::PassageFacetBuilder.rebuild!(catalog: db, facet_map: Nabu::FacetMap.load_default(config: @config))
      end
      # The inline-entity index projects the same replayed annotations
      # (the "entities" layer) over config/entity_index.yml's roster.
      plan.stage("entity index", key: :entity_index) do
        Store::EntityIndex.rebuild!(catalog: db, sources: Store::EntityIndex.load_default(config: @config))
      end
      # The loans posting projects the same replayed annotations (the
      # "loans" layer) over Store::LoanIndex's roster.
      plan.stage("loan index", key: :loan_index) { Store::LoanIndex.rebuild!(catalog: db) }
      # The dictionary-entry grain of the same config (entry_fields),
      # projected from the replayed entries' annotations.
      plan.stage("entry facets", key: :entry_facets) do
        Store::EntryFacetBuilder.rebuild!(catalog: db, facet_map: Nabu::FacetMap.load_default(config: @config))
      end
      # The AED hieroglyph postings (P103-2): f(canonical/aed) — an
      # absent cone yields the honest empty table.
      plan.stage("hiero postings", key: :hiero_postings) do
        Store::HieroPostingsBuilder.rebuild!(catalog: db, canonical_dir: @config.canonical_dir, progress: progress)
      end
      # The OSL 00etc sign concordances: f(canonical/osl) — an absent
      # cone yields the honest empty table.
      plan.stage("sign concordances", key: :sign_concordances) do
        Store::SignConcordances.rebuild!(catalog: db, canonical_dir: @config.canonical_dir)
      end
      # The Han dictionary keys: f(canonical/unihan) — an absent cone
      # yields the honest empty table.
      plan.stage("han keys", key: :han_keys) do
        Store::HanKeys.rebuild!(catalog: db, canonical_dir: @config.canonical_dir)
      end
      # P89-1 (owner ruling option c): the corpus builders just ran against the current
      # code — mint their sentinel so an incremental run can skip them
      # honestly until a builder file actually changes.
      plan.quiet(:builders_sentinel, measure: false) do
        Store::DerivationStamp.stamp_builders!(
          db, digest: DerivationFingerprint.builders_digest,
              migration_level: DerivationFingerprint.migration_level
        )
      end
      # P70 (the derivability contract): the lect JOURNAL is derived — re-mint
      # it wholesale from the two-folder truth (config/lect_rulings.yml owner
      # rows + the compiled rules + infer-dates) BEFORE the facet reads it.
      # db/lects.sqlite3 thereby needs no backup: losing it loses nothing
      # this stage cannot restore.
      plan.stage("lect journal", key: :lect_journal, eta: "lect_journal") do
        journal = Store::LectJournal.open!(@config.lects_journal_path)
        begin
          Store::LectJournal.rederive!(journal, catalog: db, config: @config)
        ensure
          journal.disconnect
        end
      end
      # The lect facet (P58-4) flattens the whole lect resolution — journal
      # rulings, source overrides, codemap defaults — into one indexed axis.
      # Feature-detected: no nabu-lects module -> zero rows, clean skip (the
      # registry carries the journal overlay via load_default's :auto).
      plan.stage("lect facets", key: :lect_facets, eta: "lect_facets") do
        Store::LectFacets.rebuild!(catalog: db, registry: Nabu::Lects.load_default(config: @config),
                                   progress: progress)
      end
      # P106-1: the dictionary-group census — per-dictionary resolved-lect
      # + entry-count rows the define/card/site surfaces read (few hundred
      # rows, seconds to derive; same feature-detect as the lect facet).
      plan.stage("dictionary stats", key: :dictionary_stats) do
        Store::DictionaryStats.rebuild!(catalog: db, lects: Nabu::Lects.load_default(config: @config),
                                        shelf_dates: Nabu::LectShelfDates.load_default(config: @config))
      end
      # P106-5: the 84000→Derge title crosswalk — refills the derge
      # shelves' NULL titles from canonical/e84000 headers (seconds;
      # absent tree = clean no-op).
      plan.stage("derge titles", key: :derge_titles) do
        E84000DergeTitles.new(catalog: db, canonical_dir: @config.canonical_dir).run
      end
      # The AES <- AED title join: refills the aes shelf's NULL titles
      # from canonical/aed per-text headers (absent tree = clean no-op).
      plan.stage("aes titles", key: :aes_titles) do
        AesAedTitles.new(catalog: db, canonical_dir: @config.canonical_dir).run
      end
      # The work registry: f(documents, config/works.yml), behind the title
      # crosswalks so a work's title can read the refilled ones.
      plan.stage("works", key: :works) { Store::WorkRegistry.rebuild!(catalog: db) }
      # P61-3: the artifact-script lane — pure function of stored codes +
      # config/artifact_scripts.yml, re-derived wholesale like the stats.
      plan.stage("artifact scripts", key: :artifact_scripts, eta: "artifact_scripts") do
        Store::ArtifactScripts.derive!(db, config_path: @config.artifact_scripts_path,
                                           registry: Nabu::Lects.load_default(config: @config))
      end
      # P42-0: the write-time census. The loader hooks maintained it through
      # the replay; the wholesale derivation here is the rebuildability
      # invariant made explicit — stats are exactly f(loaded catalog).
      plan.stage("source stats", key: :stats, eta: "stats") do
        Store::SourceStats.derive!(db, note: "derived (rebuild)")
      end
      # Reindex ONCE after all sources are back — the index is corpus-wide.
      plan.stage("fulltext index", key: INDEX_STAGE, eta: :index, measure: false) do
        values[:indexed] = reindex!(db, fulltext, progress)
      end
      # P121-2: the lemma attestation rollups join the fresh passage_lemmas
      # (fulltext) to the fresh timeline (catalog), so they ride directly
      # behind the index — wholesale drop-and-reproject, the desk surfaces
      # of `lemma` and `language --curve/--mixing`.
      # Its price scales with the lemma index it reads (its own rows).
      plan.stage("lemma rollups", key: :lemma_rollups) do
        stage_rows[:lemma_rollups] = Store::LemmaRollup.input_rows(db, fulltext_path)
        Store::LemmaRollup.rebuild!(catalog: db, fulltext_path: fulltext_path,
                                    progress: ->(line) { progress&.note(line) })
      end
      # The words of the dated library per century (Store::CenturyWords):
      # the index's size record joined to the timeline just settled — the
      # denominator of `vocab --by-century`'s rate per million.
      plan.stage("century words", key: :century_words) do
        Store::CenturyWords.rebuild!(catalog: db, fulltext_path: fulltext_path)
      end
      # The prepared strata of the live passages (Store::PassageStrata):
      # each passage's sample keys over the timeline just settled — what
      # `export passages --stratum` draws from without a full scan.
      plan.stage("passage strata", key: :passage_strata) { Store::PassageStrata.rebuild!(catalog: db) }
      # The frequent terms' diachrony counted ahead (Store::CenturyTermWords),
      # stamped with the century words just derived.
      plan.stage("century terms", key: :century_terms) do
        Store::CenturyTermWords.rebuild!(catalog: db, fulltext_path: fulltext_path)
      end
      # The sign search index (Store::SignSearch): the replayed shelves and
      # the held sign lists, each glyph weighed by the postings just built.
      plan.stage("sign search", key: :sign_search) do
        Store::SignSearch.rebuild!(catalog: db, canonical_dir: @config.canonical_dir, fulltext_path: fulltext_path)
      end
      # Each source's runs of passage ids (Store::TierRuns): what the
      # search lanes bound their index reads with to read one tier.
      plan.stage("tier runs", key: :tier_runs) { Store::TierRuns.rebuild!(catalog: db) }
      # The distinct findspot texts of the id-less documents
      # (Store::FindspotTexts): what the place card's unlinked tail reads.
      plan.stage("findspot texts", key: :findspot_texts) { Store::FindspotTexts.rebuild!(catalog: db) }
      # Each source's words per language and the copy runs the word
      # commands leave out (Store::SourceWords), off the tier runs just
      # built and the index.
      plan.stage("source words", key: :source_words) do
        Store::SourceWords.rebuild!(catalog: db, fulltext_path: fulltext_path)
      end
      # P70-3b (the derivability contract): the links instrument is DERIVED —
      # every slug-scoped reference producer (the sync-time lane replayed
      # over the re-minted catalog) re-runs, and every CHEAP batch scope
      # recorded in config/link_scopes.yml is re-mined or — its stamp
      # unchanged — carried (LinkStamps). db/links.sqlite3 thereby needs no
      # backup. Heavy scopes (the cost law) are mined layers under local/,
      # outside this stage entirely.
      plan.stage("links", key: :links, eta: "links") { rederive_links!(db, fulltext, progress: progress) }
      # The caller's projections onto the built index (the lemma shelf's
      # lanes, the form tables) — BEFORE the planner statistics read it.
      add_tail(plan, tail, :projection, context)
      # P42-4: the fresh catalog+index have no planner statistics yet — ANALYZE
      # both so the very first query off a rebuilt db plans against real row
      # distributions (ops §10), the projections above included.
      plan.stage("analyze", key: :analyze, eta: "analyze") do
        Store::AnalyzeReport.new(scope: "catalog + index", seconds: Store.analyze!(db) + Store.analyze!(fulltext))
      end
      # The lect journal was re-minted wholesale above while the registry's
      # read-only overlay connections stayed open, so no last close folds
      # its WAL back (a full live rebuild left 125 MB of it). Fold it now.
      plan.stage("lects wal checkpoint", key: :lects_checkpoint) do
        Store::IndexMaintenance.checkpoint_aux!({ "lects" => @config.lects_journal_path }, progress: progress)
      end
      # The caller's closing stages (the verification, the backup): the
      # run completes only once they return.
      add_tail(plan, tail, :closing, context)
      plan
    end

    # A tail stage is timed and ledgered like the run's own when the
    # profile knows its key; the others (the lemma-shelf lanes) record
    # their own timings.
    def add_tail(plan, tail, group, context)
      tail.select { |stage| stage.group == group }.each do |stage|
        plan.add(Step.new(key: stage.key.to_sym, label: stage.label, eta: stage.key.to_s,
                          measure: RebuildProfile::CORPUS_STAGE_LABELS.key?(stage.key.to_sym),
                          work: -> { stage.work.call(context) }))
      end
    end

    # The index stage's work: the whole fulltext index over the built
    # catalog, then its accounting and its sentinel. Returns the indexed
    # passage count. The alignment registry (config, not derived) rides
    # in so alignment_refs regenerates with the re-minted passage ids
    # (architecture §10); the profile threads in so the index's own
    # sub-stages (fts+lemma / trigram / alignment / reflex) are timed as
    # corpus stages.
    def reindex!(db, fulltext, progress)
      indexed = Store::Indexer.rebuild!(catalog: db, fulltext: fulltext,
                                        alignments: AlignmentRegistry.load(@config.alignments_path),
                                        fuzzy_slugs: @registry.fuzzy_slugs,
                                        cjk_slugs: @registry.cjk_slugs,
                                        lemma_tiers: @registry.lemma_tiers,
                                        profile: @profile,
                                        sign_list: Nabu::SignList.load_default(config: @config),
                                        progress: progress,
                                        lemma_shelf: lemma_shelf,
                                        lemma_filter_slugs: @registry.lemma_filter_slugs,
                                        lemma_layers: Store::LemmaLayers.load(@config.canonical_dir),
                                        narrate: true)
      # Migration 054: every live passage is indexed now — the O(1)
      # accounting rows take their fulltext membership from the counts the
      # replay + SourceStats.derive! just settled, and nothing is behind.
      Store::SourceAggregates.index_rebuilt!(db)
      # P112-4: the index just rebuilt under the current index-core
      # code — mint its sentinel so an incremental run can skip the whole
      # index honestly until an index file actually changes.
      Store::DerivationStamp.stamp_index!(
        db, digest: DerivationFingerprint.index_core_digest,
            migration_level: DerivationFingerprint.migration_level
      )
      indexed
    end

    # The replay run rows this run has opened and not yet closed (#replay
    # appends; #run finishes or fails them all at its end).
    def open_runs
      @open_runs ||= []
    end

    # { stage => its own work size } a step sets before it returns (the
    # stage flusher records it in place of the indexed passage count).
    def stage_rows
      @stage_rows ||= {}
    end

    # P84-1: the local-lemmas shelf when it exists on this box — an absent
    # shelf projects nothing, honestly (the silver-lemma pass is skipped).
    def lemma_shelf
      dir = LemmaShelf.dir(@config)
      return nil unless Dir.exist?(dir)

      LemmaShelf.new(dir: dir)
    end

    # Reconcile the source row from the manifest, then replay its canonical
    # snapshot under a "rebuild"-kind ledger run row (slug-keyed; health
    # trends read kind=sync only, so replay counts never poison them). The
    # RunRecorder block returns the LoadReport (feeding the run counts); we
    # keep it for the Outcome too. The loader gets the ledger for durable
    # revision journaling — a replay into a fresh catalog only INSERTS, so it
    # writes no revisions (tested), but the seam stays uniform.
    def replay(db, ledger, entry, progress, profile = nil)
      source = entry.sync_source!(db)
      adapter = entry.build_adapter
      report = nil
      # The row stays OPEN past the replay (running, loaded_at stamped): the
      # rebuild is not done until its corpus stages are, so #run closes every
      # replay row together at the very end (RunRecorder.finish) — a rebuild
      # that dies in the index leaves open rows, never a ledger of
      # "succeeded" over a half-built library.
      open_runs << Store::RunRecorder.record_load(source_slug: entry.slug, kind: "rebuild") do
        report = build_loader(adapter, db, ledger, source, profile).load_from(
          adapter,
          workdir: workdir_for(entry.slug), full: true,
          on_document: progress&.method(:load_tick)
        )
        # P104-4: the declared secondary dictionary lane replays under the
        # same run, exactly as it syncs — db/ stays f(canonical) with the
        # glossary shelf included. The Outcome's report covers both shapes
        # (the run row and the quarantine baseline see one combined count,
        # matching what a sync of the same source records).
        lane_report = replay_dictionary_lane(entry, db, ledger, source, progress, profile)
        report += lane_report if lane_report
        report
      end
      # Quarantine delta vs the ledger baseline, then advance it (P18-7: the
      # baseline is recorded at every ok sync/rebuild; the finding compares
      # against the PREVIOUS level, so each change announces exactly once).
      finding = Health::QuarantineBaseline.delta_finding(ledger, entry.slug, errored: report.errored)
      Health::QuarantineBaseline.record!(ledger, entry.slug, errored: report.errored)
      Outcome.new(slug: entry.slug, report: report, quarantine: finding, noun: report_noun(adapter, entry))
    end

    def report_noun(adapter, entry)
      return Store::LoadReport::ENTRY_NOUN if adapter.class.content_kind == :dictionary
      return Store::LoadReport::MIXED_NOUN if entry.adapter_class.dictionary_lane

      Store::LoadReport::DOCUMENT_NOUN
    end

    # P78-r2: the estimates the stage announcements carry, read from
    # the P78-r1 history. "fulltext index" is an umbrella over the indexer's
    # six timed sub-stages, so its estimate sums them. No current-rows
    # denominator here — a rebuild doesn't know its document counts until it
    # parses, so the estimate is the last run verbatim (the CLI's in-stage
    # extrapolation takes over once ticks flow).
    def load_eta(ledger, slug)
      Nabu::Eta.for(ledger, kind: "rebuild", scope: slug, stage: "load")
    end

    def corpus_eta(ledger, stage)
      Nabu::Eta.for(ledger, kind: "rebuild", scope: "corpus", stage: stage)
    end

    def index_eta(ledger)
      Nabu::Eta.for_stages(ledger, kind: "rebuild", scope: "corpus", stages: INDEX_ETA_STAGES)
    end

    # P78-r1: the profiler's facts land in the ledger's stage_timings
    # (append-only; the latest row governs the next run's ETA) — PER STAGE,
    # the moment each returns (RebuildProfile on_measure), so a killed run
    # keeps every stage it finished. +rows+ is the honest work-size
    # denominator so the estimate can scale by drift: the replayed document
    # count for a source's :load (known as its replay returns), the indexed
    # passage count for corpus stages (they all scan the corpus — known only
    # after the index stage, so their ids collect in +flushed+ and the run
    # end stamps it via StageTimings.denominate!). A killed run's corpus
    # rows keep rows nil: no honest denominator, and the ETA renderer reads
    # nil as "no drift scaling". Only stages the profile knows record —
    # source :load roll-ups, each source's :stamp, and the labelled corpus
    # stages.
    def stage_flusher(ledger, flushed)
      lambda do |scope, stage, seconds, result|
        if scope == RebuildProfile::CORPUS
          next unless RebuildProfile::CORPUS_STAGE_LABELS.key?(stage)

          # A stage whose work size is its own input (the lemma rollup's:
          # the lemma index's rows) keeps it; the others take the indexed
          # passage count at the run's end.
          own = stage_rows.delete(stage)
          row = Store::StageTimings.record!(ledger, kind: "rebuild", scope: "corpus",
                                                    stage: stage.to_s, seconds: seconds, rows: own)
          flushed << row if own.nil?
        elsif stage == :load
          report = result.respond_to?(:report) ? result.report : nil
          Store::StageTimings.record!(ledger, kind: "rebuild", scope: scope.to_s, stage: "load",
                                              seconds: seconds, rows: report && (report.added + report.updated))
        elsif stage == :stamp
          # The tree hash's work size (files/bytes hashed) is not in hand:
          # rows nil, the estimate reads it verbatim.
          Store::StageTimings.record!(ledger, kind: "rebuild", scope: scope.to_s, stage: "stamp", seconds: seconds)
        end
      end
    end

    # P104-4: the rebuild half of the secondary dictionary lane — the
    # same DictionaryLoader#load_from the sync path runs, with the
    # rebuild's profile threaded in so the lane's parse/insert wall time
    # folds into this source's component buckets. nil for every
    # lane-less source.
    def replay_dictionary_lane(entry, db, ledger, source, progress, profile)
      lane = entry.adapter_class.dictionary_lane
      return nil if lane.nil?

      Store::DictionaryLoader.new(db: db, source: source, ledger: ledger,
                                  language_shelf_dir: @config.source_workdir(Nabu::LanguageShelf::SLUG),
                                  profile: profile)
                             .load_from(lane, workdir: workdir_for(entry.slug), full: true,
                                              on_document: progress&.method(:load_tick))
    end

    # Same content-kind routing as SyncRunner (P11-4/P19-1/P24-1,
    # architecture §11/§16): dictionary sources replay through the
    # DictionaryLoader (with the corpus root — its language-notes accretion
    # is idempotent, so a replay re-derives the same dossier sections and
    # touches nothing), language dossier shelves through the
    # LanguageDossierLoader, the owner-notes shelf through the NoteLoader.
    # +profile+ (P36-0) is threaded into the two loaders that carry the corpus
    # mass — the plain text Loader and the DictionaryLoader — so their parse /
    # insert split is captured. The three dossier/note shelf loaders handle a
    # handful of tiny administrative documents; they take no profile, so those
    # sources show only their :load roll-up (measured by the caller), no split.
    def build_loader(adapter, db, ledger, source, profile = nil)
      case adapter.class.content_kind
      when :dictionary
        Store::DictionaryLoader.new(db: db, source: source, ledger: ledger,
                                    language_shelf_dir: @config.source_workdir(Nabu::LanguageShelf::SLUG),
                                    profile: profile)
      when :language
        Store::LanguageDossierLoader.new(db: db, source: source, ledger: ledger)
      when :notes
        Store::NoteLoader.new(db: db, source: source, ledger: ledger)
      when :lemmas
        Store::LemmaShelfLoader.new(db: db, source: source, ledger: ledger)
      when :source
        Store::SourceDossierLoader.new(db: db, source: source, ledger: ledger)
      else
        # Parallel replay: an audited adapter's parses fan out to forked
        # workers; the loader stays the single writer, in parse order, on
        # the same transaction grain.
        Store::Loader.new(db: db, source: source, ledger: ledger, profile: profile,
                          tx_batch: LOAD_TX_BATCH,
                          parse_workers: adapter.class.parallel_parse? ? @parse_workers : 1)
      end
    end

    # P36-1: record the derivation fingerprint this replay just satisfied —
    # the identity `rebuild --incremental` compares to skip clean sources. A
    # full rebuild re-derives everything, so stamping here is correct by
    # construction; a weak fingerprint writes no stamp (absent = dirty).
    # P39-1: the fold digest is scoped by the source's language census, read
    # AFTER the replay (this call site runs post-replay) so it describes
    # exactly the derived rows the stamp vouches for.
    def stamp!(db, entry)
      languages = Store::DerivationStamp.derived_languages(db, entry.slug)
      fingerprint = fingerprints.for_source(entry, languages: languages)
      Store::DerivationStamp.stamp!(db, slug: entry.slug, fingerprint: fingerprint)
      record_ingest_identity(db, entry, fingerprint)
    end

    # P50-r1 (owner ruling D50-a): mirror the replay's canonical identity
    # onto the sources row — the last-INGEST record the `nabu data build`
    # stale-ingest guard compares against the cone's current state (sync
    # writes the same column; migration 022). A weak identity records nil:
    # "cannot prove", which the guard refuses. Shared with IncrementalRebuild.
    def record_ingest_identity(db, entry, fingerprint)
      db[:sources].where(slug: entry.slug).update(last_ingest_identity: fingerprint.canonical_identity)
    end

    # Shared with IncrementalRebuild (subclass): one computer per run so the
    # code/fold digests are hashed once, not per source. The plain-tree
    # identity memo (CanonicalIdentityCache) and the git-repo identity memo
    # (GitIdentityCache) — both db/, both derived — ride along in
    # #identity_cache_mode.
    def fingerprints
      @fingerprints ||= DerivationFingerprint.new(
        config: @config,
        identity_cache: CanonicalIdentityCache.for_config(@config, mode: identity_cache_mode),
        repo_cache: GitIdentityCache.for_config(@config, mode: identity_cache_mode)
      )
    end

    # The full rebuild is the uncached REFERENCE: it never reads the memo,
    # but stores every identity it computes, so the next incremental sweep
    # starts warm. IncrementalRebuild overrides with :use.
    def identity_cache_mode = :refresh

    # Re-derive every enrichment_producer? source's layer into the fresh
    # catalog (P44-7 — the first enricher to land here). The enrichments table
    # lives in catalog.sqlite3 (dropped by this rebuild) and keys on the
    # re-minted passage_id, so unlike the urn-keyed links journal it does NOT
    # survive passively — it is RE-DERIVED from canonical + the just-replayed
    # text tables, which is exactly the db = f(canonical) invariant. Each
    # producer supersedes its own rows (idempotent), so a re-run yields
    # byte-identical enrichments; a source with no local corpus is the honest
    # no-op. Runs AFTER replay (the passages the producer resolves against are
    # in place) and BEFORE the query-side index/facets stages.
    def replay_enrichments(db)
      @registry.each_source do |entry|
        next unless entry.adapter_class.enrichment_producer?
        next unless replayable?(entry)

        entry.adapter_class.enrichment_producer(catalog: db)
             .run(entry.slug, workdir: workdir_for(entry.slug))
      end
    end

    # Re-derive the place index from every place_index_producer? source's
    # canonical dump (P45-6 — pleiades). Like source_stats and the
    # enrichments replay, the index lives in the dropped catalog and is a
    # pure function of canonical bytes, so a full rebuild always re-derives
    # it. +dirty+ (IncrementalRebuild) restricts the re-derive to sources it
    # names — an incremental run whose dump is stamped clean AND whose index
    # is already populated skips the ~3 s / ~3.9 GB dump load; an EMPTY index
    # (the just-migrated catalog) still derives, the self-heal path.
    def replay_place_index(db, dirty: nil)
      @registry.each_source do |entry|
        next unless entry.adapter_class.place_index_producer?
        next unless replayable?(entry)
        next if dirty && !dirty.include?(entry.slug) && Store::PlaceIndex.populated?(db)

        entry.adapter_class.place_index_producer(catalog: db)
             .run(entry.slug, workdir: workdir_for(entry.slug))
      end
    end

    # P97-2: the person_index replay — same contract as places, except
    # the index holds one slice PER AUTHORITY: a clean producer skips only
    # when its own authority's slice is populated — an empty edh slice
    # still derives beside a populated cbdb one.
    def replay_person_index(db, dirty: nil)
      @registry.each_source do |entry|
        next unless entry.adapter_class.person_index_producer?
        next unless replayable?(entry)

        producer = entry.adapter_class.person_index_producer(catalog: db)
        authority = producer.respond_to?(:authority) ? producer.authority : Store::PersonIndex::DEFAULT_AUTHORITY
        # A producer that reads OTHER sources' held documents (pna's
        # crosswalk over oracc/cdli) re-derives when any of them is dirty.
        inputs = [entry.slug, *(producer.respond_to?(:reads_sources) ? producer.reads_sources : [])]
        next if dirty && !inputs.intersect?(dirty) && Store::PersonIndex.populated?(db, authority: authority)

        producer.run(entry.slug, workdir: workdir_for(entry.slug))
      end
    end

    # Replayable iff there is local canonical data to parse. Deliberately
    # ignores `enabled` and `sync_policy` (see class comment).
    def replayable?(entry)
      dir = workdir_for(entry.slug)
      Dir.exist?(dir) && !Dir.empty?(dir)
    end

    def fresh_db
      FileUtils.mkdir_p(File.dirname(db_path))
      # rebuild: true — the fast-and-unsafe rebuild-mode connection profile
      # (Store.rebuild_pragmas!): synchronous=OFF + big cache, sound only
      # because this db is regenerated from canonical/ (a crashed rebuild is
      # re-run, never recovered). connect_catalog: this is the catalog's
      # from-scratch generation, minted at CATALOG_PAGE_SIZE.
      db = Store.connect_catalog(db_path, rebuild: true)
      Store.migrate!(db)
      Store.setup!(db)
      # The new file carries the current fold version (Store::FoldVersion);
      # every row the rebuild writes is folded by it.
      Store::FoldVersion.adopt!(db)
    end

    def workdir_for(slug) = @config.source_workdir(slug)

    # The links stage (P70-3b; per-scope stamps since LinkStamps): plan
    # which recorded batch scopes carry on an unchanged stamp, drop every
    # run NOT carried (the old whole-journal wipe, minus the carried
    # scopes), replay every slug-scoped reference producer, then re-mine
    # every batch scope the plan does not carry, stamping each. Every Nth
    # stage (or --full-links) carries nothing and compares instead — the
    # self-check. A producer's Nabu::Error-class failure is contained (the
    # Result carries it into the summary — a partial links re-mine names
    # its gaps); infrastructure errors (I/O, Sequel) abort the rebuild
    # loudly, by design. Returns the LinkStamps::Outcome.
    #
    # The cost law (owner ruling 2026-10-20; config/mined_layers.yml):
    # HEAVY producers' scopes are not this stage's work at all — never
    # mined, re-mined, dropped or stamped here (their journal runs, if
    # any are still waiting for `nabu links migrate-mined`, are preserved).
    # Their layers live in local/mined-links.sqlite3; the outcome only
    # reports their presence and age.
    def rederive_links!(db, fulltext, progress: nil)
      journal = Store::LinksJournal.open!(@config.links_path)
      heavy, scopes = LinkScopeReplay.order(LinkScopes.load(@config.link_scopes_path))
                                     .partition { |scope| MinedLayers.heavy?(scope["producer"]) }
      stamps = LinkStamps.new(catalog: db, config: @config, registry: @registry, code_digests: @link_code_digests)
      progress&.stage("links: stamping #{scopes.size} recorded scope(s) (member content identities)") if scopes.any?
      plan = stamps.plan(scopes, journal: journal, force_full: @full_links, preserve: MinedLayers.heavy_producers)
      expected = stamps.prepare!(plan, journal: journal)
      failures = []
      @registry.each_source do |entry|
        next unless entry.adapter_class.reference_edges?

        entry.adapter_class.reference_producer(catalog: db, journal: journal)
             .run(entry.slug, workdir: workdir_for(entry.slug))
      rescue Nabu::Error => e
        failures << "#{entry.slug}: #{e.message}"
      end
      outcome = stamps.mine!(plan, scopes, journal: journal, expected: expected, failures: failures,
                                           progress: progress) do |scope|
        LinkScopeReplay.replay!(scope, db: db, fulltext: fulltext, journal: journal, config: @config)
      end
      warn "links rederive: #{failures.size} producer(s) failed — #{failures.join(' · ')}" unless failures.empty?
      outcome.with(layers: MinedLayers.presence_line(@config.mined_links_path, heavy_scopes: heavy, journal: journal))
    ensure
      journal&.disconnect
    end

    # Pin the links producers' code identity at run start (see #run).
    def warm_link_code
      @link_code_digests = LinkStamps.code_digests
    end

    def db_path = @config.catalog_path

    def fulltext_path = @config.fulltext_path

    def history_path = @config.history_path
  end
end
