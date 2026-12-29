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
    def run(progress: nil)
      # P70 fail-fast: a malformed hand edit to config/lect_rulings.yml must
      # refuse HERE — before the db drop and the hours of replay the late
      # lect-journal stage would otherwise waste.
      LectRulings.validate!(@config.lect_rulings_paths)
      @open_runs = []
      db_existed = File.exist?(db_path)
      ledger = Store::Ledger.open_with_lift!(history_path: history_path, catalog_path: db_path)
      # The run is machine-visible from its first act (Store::RebuildRuns):
      # a ledger row at START, completed_at stamped as the LAST act below —
      # a killed run leaves a row that says so.
      run_id = Store::RebuildRuns.start!(ledger, mode: "full", planned_stages: planned_stages)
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
      profile.measure(scope: RebuildProfile::CORPUS, stage: :code_identities) do
        warm_link_code
        @registry.each_source { |entry| fingerprints.warm(entry) }
      end
      # Warming must COMPLETE before the first replay begins; folding it into
      # the replay loop would warm the last source hours after load time,
      # recreating the lying stamp.
      @registry.each_source do |entry|
        if replayable?(entry)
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
        else
          skips << Skip.new(slug: entry.slug, reason: :no_canonical)
        end
      end
      profile.measure(scope: RebuildProfile::CORPUS, stage: :enrichments) { replay_enrichments(db) }
      profile.measure(scope: RebuildProfile::CORPUS, stage: :place_index) { replay_place_index(db) }
      profile.measure(scope: RebuildProfile::CORPUS, stage: :person_index) { replay_person_index(db) }
      # P36-2: the bulk insert is done — build the deferred secondary indexes in
      # one pass BEFORE the query-side stages (timeline/facets/indexer). Their
      # passages.document_id joins never waited on this step: the unique
      # (document_id, sequence) index serves them and is never deferred.
      profile.measure(scope: RebuildProfile::CORPUS, stage: :deferred_indexes) { Store.create_deferred_indexes!(db) }
      # The honkoku <- ndl-kotenseki catalog join writes each NDL-held
      # material's NDL record onto its honkoku row BEFORE the builders,
      # which project it (facet map + MetadataDates); absent census = the
      # honest no-op.
      progress&.stage("honkoku ndl catalog")
      profile.measure(scope: RebuildProfile::CORPUS, stage: :honkoku_ndl_catalog) do
        HonkokuNdlCatalog.new(catalog: db, canonical_dir: @config.canonical_dir).run
      end
      # The timeline (P15-2) is f(canonical): rebuild it from canonical
      # into the fresh catalog AFTER every source is back (it joins by urn), so
      # `nabu rebuild` regenerates document_axes and the invariant holds.
      progress&.stage("timeline", eta: corpus_eta(ledger, "timeline"))
      axes = profile.measure(scope: RebuildProfile::CORPUS, stage: :timeline) do
        Store::TimelineBuilder.rebuild!(catalog: db, canonical_dir: @config.canonical_dir)
      end
      # P122-1: the silver-date lane rides directly behind the timeline
      # (which just dropped every axis row) — re-projected from the
      # local-dates shelf only when the owner armed it (`nabu silver-dates
      # --project`); db/ stays f(canonical, config, local).
      progress&.stage("silver dates")
      profile.measure(scope: RebuildProfile::CORPUS, stage: :silver_dates) do
        Store::SilverDates.replay!(catalog: db, shelf: DateShelf.present(@config))
      end
      # P152: the armed silver-meter lane re-projects from the local-meter
      # shelf into the enrichments table the gold producers just re-derived
      # (it skips every gold-covered passage, so it must follow them).
      progress&.stage("silver meter")
      profile.measure(scope: RebuildProfile::CORPUS, stage: :silver_meter) do
        Store::SilverMeter.replay!(catalog: db, shelf: MeterShelf.present(@config))
      end
      # P63-7: the nabu-places registry projection re-runs AFTER the lanes
      # rebuilt document_axes (NULL-only, adapter-asserted wins) — db/ stays
      # a pure function of canonical/ incl. the registry under it. A missing
      # registry is the honest no-op.
      progress&.stage("place apply")
      profile.measure(scope: RebuildProfile::CORPUS, stage: :place_apply) do
        Nabu::PlaceApply.run(catalog: db, canonical_dir: @config.canonical_dir)
      end
      # The facet table (P17-2) projects from the documents just replayed
      # (their metadata_json is f(canonical)), so it regenerates here too.
      progress&.stage("facets", eta: corpus_eta(ledger, "facets"))
      facets = profile.measure(scope: RebuildProfile::CORPUS, stage: :facets) do
        Store::FacetBuilder.rebuild!(catalog: db, facet_map: Nabu::FacetMap.load_default(config: @config))
      end
      # The kind axis (P99-2, owner-ruled 2026-09-13) projects FROM the facet rows just
      # re-minted, so it rides directly behind FacetBuilder; nil config
      # files = lane off, zero rows.
      progress&.stage("kind axis")
      profile.measure(scope: RebuildProfile::CORPUS, stage: :kind_axis) do
        Store::KindBuilder.rebuild!(catalog: db, kinds: Nabu::Kinds.load_default(config: @config),
                                    progress: progress, canonical_dir: @config.canonical_dir)
      end
      # The passage-grain facet lane projects the replayed passages'
      # annotations under facet_map.yml's passage_fields (the same config
      # as the document lane above).
      progress&.stage("passage facets")
      profile.measure(scope: RebuildProfile::CORPUS, stage: :passage_facets) do
        Store::PassageFacetBuilder.rebuild!(catalog: db, facet_map: Nabu::FacetMap.load_default(config: @config))
      end
      # The inline-entity index projects the same replayed annotations
      # (the "entities" layer) over config/entity_index.yml's roster.
      progress&.stage("entity index")
      profile.measure(scope: RebuildProfile::CORPUS, stage: :entity_index) do
        Store::EntityIndex.rebuild!(catalog: db, sources: Store::EntityIndex.load_default(config: @config))
      end
      # The loans posting projects the same replayed annotations (the
      # "loans" layer) over Store::LoanIndex's roster.
      progress&.stage("loan index")
      profile.measure(scope: RebuildProfile::CORPUS, stage: :loan_index) do
        Store::LoanIndex.rebuild!(catalog: db)
      end
      # The dictionary-entry grain of the same config (entry_fields),
      # projected from the replayed entries' annotations.
      progress&.stage("entry facets")
      profile.measure(scope: RebuildProfile::CORPUS, stage: :entry_facets) do
        Store::EntryFacetBuilder.rebuild!(catalog: db, facet_map: Nabu::FacetMap.load_default(config: @config))
      end
      # The AED hieroglyph postings (P103-2): f(canonical/aed) — an
      # absent cone yields the honest empty table.
      progress&.stage("hiero postings")
      profile.measure(scope: RebuildProfile::CORPUS, stage: :hiero_postings) do
        Store::HieroPostingsBuilder.rebuild!(catalog: db, canonical_dir: @config.canonical_dir,
                                             progress: progress)
      end
      # The OSL 00etc sign concordances: f(canonical/osl) — an absent
      # cone yields the honest empty table.
      progress&.stage("sign concordances")
      profile.measure(scope: RebuildProfile::CORPUS, stage: :sign_concordances) do
        Store::SignConcordances.rebuild!(catalog: db, canonical_dir: @config.canonical_dir)
      end
      # The Han dictionary keys: f(canonical/unihan) — an absent cone
      # yields the honest empty table.
      progress&.stage("han keys")
      profile.measure(scope: RebuildProfile::CORPUS, stage: :han_keys) do
        Store::HanKeys.rebuild!(catalog: db, canonical_dir: @config.canonical_dir)
      end
      # P89-1 (owner ruling option c): the corpus builders just ran against the current
      # code — mint their sentinel so an incremental run can skip them
      # honestly until a builder file actually changes.
      Store::DerivationStamp.stamp_builders!(
        db, digest: DerivationFingerprint.builders_digest,
            migration_level: DerivationFingerprint.migration_level
      )
      # P70 (the derivability contract): the lect JOURNAL is derived — re-mint
      # it wholesale from the two-folder truth (config/lect_rulings.yml owner
      # rows + the compiled rules + infer-dates) BEFORE the facet reads it.
      # db/lects.sqlite3 thereby needs no backup: losing it loses nothing
      # this stage cannot restore.
      progress&.stage("lect journal", eta: corpus_eta(ledger, "lect_journal"))
      profile.measure(scope: RebuildProfile::CORPUS, stage: :lect_journal) do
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
      progress&.stage("lect facets", eta: corpus_eta(ledger, "lect_facets"))
      profile.measure(scope: RebuildProfile::CORPUS, stage: :lect_facets) do
        Store::LectFacets.rebuild!(catalog: db, registry: Nabu::Lects.load_default(config: @config),
                                   progress: progress)
      end
      # P106-1: the dictionary-group census — per-dictionary resolved-lect
      # + entry-count rows the define/card/site surfaces read (few hundred
      # rows, seconds to derive; same feature-detect as the lect facet).
      progress&.stage("dictionary stats")
      profile.measure(scope: RebuildProfile::CORPUS, stage: :dictionary_stats) do
        Store::DictionaryStats.rebuild!(catalog: db, lects: Nabu::Lects.load_default(config: @config),
                                        shelf_dates: Nabu::LectShelfDates.load_default(config: @config))
      end
      # P106-5: the 84000→Derge title crosswalk — refills the derge
      # shelves' NULL titles from canonical/e84000 headers (seconds;
      # absent tree = clean no-op).
      progress&.stage("derge titles")
      profile.measure(scope: RebuildProfile::CORPUS, stage: :derge_titles) do
        E84000DergeTitles.new(catalog: db, canonical_dir: @config.canonical_dir).run
      end
      # The AES <- AED title join: refills the aes shelf's NULL titles
      # from canonical/aed per-text headers (absent tree = clean no-op).
      progress&.stage("aes titles")
      profile.measure(scope: RebuildProfile::CORPUS, stage: :aes_titles) do
        AesAedTitles.new(catalog: db, canonical_dir: @config.canonical_dir).run
      end
      # The work registry: f(documents, config/works.yml), behind the title
      # crosswalks so a work's title can read the refilled ones.
      progress&.stage("works")
      profile.measure(scope: RebuildProfile::CORPUS, stage: :works) do
        Store::WorkRegistry.rebuild!(catalog: db)
      end
      # P61-3: the artifact-script lane — pure function of stored codes +
      # config/artifact_scripts.yml, re-derived wholesale like the stats.
      progress&.stage("artifact scripts", eta: corpus_eta(ledger, "artifact_scripts"))
      profile.measure(scope: RebuildProfile::CORPUS, stage: :artifact_scripts) do
        Store::ArtifactScripts.derive!(db, config_path: @config.artifact_scripts_path,
                                           registry: Nabu::Lects.load_default(config: @config))
      end
      # P42-0: the write-time census. The loader hooks maintained it through
      # the replay; the wholesale derivation here is the rebuildability
      # invariant made explicit — stats are exactly f(loaded catalog).
      progress&.stage("source stats", eta: corpus_eta(ledger, "stats"))
      profile.measure(scope: RebuildProfile::CORPUS, stage: :stats) do
        Store::SourceStats.derive!(db, note: "derived (rebuild)")
      end
      # Reindex ONCE after all sources are back — the index is corpus-wide.
      progress&.stage("fulltext index", eta: index_eta(ledger))
      # The alignment registry (config, not derived) rides in so alignment_refs
      # regenerates with the re-minted passage ids (architecture §10). The
      # profile threads in so the index's own sub-stages (fts+lemma / trigram /
      # alignment / reflex) are timed as corpus stages.
      indexed = Store::Indexer.rebuild!(catalog: db, fulltext: fulltext,
                                        alignments: AlignmentRegistry.load(@config.alignments_path),
                                        fuzzy_slugs: @registry.fuzzy_slugs,
                                        cjk_slugs: @registry.cjk_slugs,
                                        lemma_tiers: @registry.lemma_tiers,
                                        profile: profile,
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
      # P121-2: the lemma attestation rollups join the fresh passage_lemmas
      # (fulltext) to the fresh timeline (catalog), so they ride directly
      # behind the index — wholesale drop-and-reproject, the desk surfaces
      # of `lemma` and `language --curve/--mixing`.
      progress&.stage("lemma rollups")
      profile.measure(scope: RebuildProfile::CORPUS, stage: :lemma_rollups) do
        Store::LemmaRollup.rebuild!(catalog: db, fulltext_path: fulltext_path)
      end
      # The words of the dated library per century (Store::CenturyWords):
      # the index's size record joined to the timeline just settled — the
      # denominator of `vocab --by-century`'s rate per million.
      progress&.stage("century words")
      profile.measure(scope: RebuildProfile::CORPUS, stage: :century_words) do
        Store::CenturyWords.rebuild!(catalog: db, fulltext_path: fulltext_path)
      end
      # The prepared strata of the live passages (Store::PassageStrata):
      # each passage's sample keys over the timeline just settled — what
      # `export passages --stratum` draws from without a full scan.
      progress&.stage("passage strata")
      profile.measure(scope: RebuildProfile::CORPUS, stage: :passage_strata) do
        Store::PassageStrata.rebuild!(catalog: db)
      end
      # The frequent terms' diachrony counted ahead (Store::CenturyTermWords),
      # stamped with the century words just derived.
      progress&.stage("century terms")
      profile.measure(scope: RebuildProfile::CORPUS, stage: :century_terms) do
        Store::CenturyTermWords.rebuild!(catalog: db, fulltext_path: fulltext_path)
      end
      # The sign search index (Store::SignSearch): the replayed shelves and
      # the held sign lists, each glyph weighed by the postings just built.
      progress&.stage("sign search")
      profile.measure(scope: RebuildProfile::CORPUS, stage: :sign_search) do
        Store::SignSearch.rebuild!(catalog: db, canonical_dir: @config.canonical_dir, fulltext_path: fulltext_path)
      end
      # Each source's runs of passage ids (Store::TierRuns): what the
      # search lanes bound their index reads with to read one tier.
      progress&.stage("tier runs")
      profile.measure(scope: RebuildProfile::CORPUS, stage: :tier_runs) do
        Store::TierRuns.rebuild!(catalog: db)
      end
      # The distinct findspot texts of the id-less documents
      # (Store::FindspotTexts): what the place card's unlinked tail reads.
      progress&.stage("findspot texts")
      profile.measure(scope: RebuildProfile::CORPUS, stage: :findspot_texts) do
        Store::FindspotTexts.rebuild!(catalog: db)
      end
      # Each source's words per language and the copy runs the word
      # commands leave out (Store::SourceWords), off the tier runs just
      # built and the index.
      progress&.stage("source words")
      profile.measure(scope: RebuildProfile::CORPUS, stage: :source_words) do
        Store::SourceWords.rebuild!(catalog: db, fulltext_path: fulltext_path)
      end
      # P70-3b (the derivability contract): the links instrument is DERIVED —
      # every slug-scoped reference producer (the sync-time lane replayed
      # over the re-minted catalog) re-runs, and every CHEAP batch scope
      # recorded in config/link_scopes.yml is re-mined or — its stamp
      # unchanged — carried (LinkStamps). db/links.sqlite3 thereby needs no
      # backup. Heavy scopes (the cost law) are mined layers under local/,
      # outside this stage entirely.
      progress&.stage("links", eta: corpus_eta(ledger, "links"))
      links = profile.measure(scope: RebuildProfile::CORPUS, stage: :links) do
        rederive_links!(db, fulltext, progress: progress)
      end
      # P42-4: the fresh catalog+index have no planner statistics yet — ANALYZE
      # both so the very first query off a rebuilt db plans against real row
      # distributions (ops §10). A corpus stage in the always-on profile.
      progress&.stage("analyze", eta: corpus_eta(ledger, "analyze"))
      analyzed = profile.measure(scope: RebuildProfile::CORPUS, stage: :analyze) do
        Store::AnalyzeReport.new(scope: "catalog + index",
                                 seconds: Store.analyze!(db) + Store.analyze!(fulltext))
      end
      # The lect journal was re-minted wholesale above while the registry's
      # read-only overlay connections stayed open, so no last close folds
      # its WAL back (a full live rebuild left 125 MB of it). Fold it now.
      progress&.stage("lects wal checkpoint")
      profile.measure(scope: RebuildProfile::CORPUS, stage: :lects_checkpoint) do
        Store::IndexMaintenance.checkpoint_aux!({ "lects" => @config.lects_journal_path }, progress: progress)
      end
      # P78-r1: the profiler's facts OUTLIVE the run — each stage already
      # flushed to the ledger's stage_timings as it returned (stage_flusher);
      # what remains is the corpus stages' work-size denominator, known only
      # now. The ledger lies outside db/ (operational history, never dropped
      # here), so the derivability law holds: db/ stays f(canonical) and the
      # timings survive it by construction.
      Store::StageTimings.denominate!(ledger, flushed, rows: indexed)
      # Every stage returned: NOW the replay rows close "succeeded".
      # The corpus lane stages ran for every replayed source: stamp the
      # lanes-ran marker so the next no-op sync reads its lanes lit.
      Store::RunRecorder.stamp_lanes!(open_runs)
      Store::RunRecorder.finish(open_runs)
      # The LAST act: the run row reads completed.
      Store::RebuildRuns.complete!(ledger, run_id)
      Result.new(db_path: db_path, db_existed: db_existed, outcomes: outcomes,
                 skips: skips, indexed: indexed, axes: axes, facets: facets, profile: profile,
                 analyzed: analyzed, link_failures: links.failures, links: links)
    rescue StandardError => e
      # A stage raised: the replay rows still open close "failed after the
      # load" (a signal-kill rescues nothing and leaves them open — also true),
      # and the run row records the error while staying incomplete.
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

    # The replay run rows this run has opened and not yet closed (#replay
    # appends; #run finishes or fails them all at its end).
    def open_runs
      @open_runs ||= []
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

          flushed << Store::StageTimings.record!(ledger, kind: "rebuild", scope: "corpus",
                                                         stage: stage.to_s, seconds: seconds)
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

    # The run row's planned stage set: every replayable source's load, then
    # the corpus stages the profile knows (the full rebuild runs them all).
    def planned_stages
      loads = @registry.each_source.select { |entry| replayable?(entry) }.map { |entry| "load:#{entry.slug}" }
      loads + RebuildProfile::CORPUS_STAGE_LABELS.keys.map(&:to_s)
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
      db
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
