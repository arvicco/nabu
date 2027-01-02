# frozen_string_literal: true

require_relative "ops/library_state"

module Nabu
  # `nabu sync` — the network-facing counterpart to Rebuild (architecture §3,
  # §8). One source at a time: reconcile its row from the manifest, fetch the
  # upstream snapshot into canonical/<slug>/, guard against a mass-withdrawal,
  # then load via the shared Loader — all under a RunRecorder `runs` row.
  #
  # == sync_policy and --all
  #
  # `sync <slug>` is EXPLICIT and unconditional: an operator asking for a source
  # by name gets it, disabled or not (explicit beats config). `sync --all` is
  # the unattended path and respects the registry strictly: only ENABLED
  # kind: source rows with sync_policy "auto" run — "manual" and "frozen"
  # sources, and every shelf/module, are excluded by design (P39-0,
  # docs/maintenance-and-extension.md §2), and one source's failure never stops
  # the others.
  #
  # == The circuit breakers (architecture §8, relocated in P5-2)
  #
  # The PRIMARY mass-deletion breaker now lives in the fetch path
  # (Adapter#guard_mass_deletion!, driven by Nabu::GitFetch): it predicts from
  # the HEAD..FETCH_HEAD deletion diff and trips BEFORE the merge, so an
  # aborted sync leaves the canonical working tree byte-unchanged — a plain
  # `--force` then attics the deleted files and retires (never loses) their
  # documents.
  #
  # The load-side guard here remains as the second line of defense: before
  # loading anything it predicts the withdrawal sweep as the set-difference of
  # this source's existing non-withdrawn document urns and the ids
  # discover_with_attic() yields (cheap directory walking — no parse; attic
  # documents count as PRESENT, so retained corpora never false-trip). It
  # covers what the fetch breaker cannot see: --parse-only over a damaged
  # snapshot, discover regressions, and future non-git adapters. If it would
  # withdraw more than WITHDRAWAL_THRESHOLD of the source, we raise
  # Nabu::SyncAborted and write NOTHING. `--force` overrides both breakers,
  # and the loader's parse breaker too (Store::Loader::ParseBreaker — held
  # documents that no longer parse are kept, not withdrawn, past its limit).
  # The prediction is exact for adapters whose DocumentRef#id IS the document
  # urn (Perseus, the reference case); that identity is why discover can stand
  # in for a parse here.
  #
  # == parse-only
  #
  # `--parse-only` skips fetch entirely (Adapter#fetch is never called) and
  # re-parses whatever snapshot is already on disk — the same "no network" stance
  # as Rebuild, but scoped to one source and still under the load-side breaker.
  # The prior last_sync_sha is preserved (there was no new fetch to pin).
  class SyncRunner
    # Trip the load-side breaker when a sync would withdraw strictly more than
    # this fraction of a source's live documents. Shares the fetch-side value.
    WITHDRAWAL_THRESHOLD = Nabu::Adapter::MASS_DELETION_THRESHOLD

    # A grain whose content kind mints neither passages nor dictionary
    # entries cannot change any index — its sync performs NO index work
    # (P26-5 Part A; pinned by an every-entry-point spy test).
    INDEX_INERT_KINDS = %i[notes language source].freeze

    # Post-load ANALYZE fires only after a BULK load — a sync that
    # added/updated/withdrew strictly more than this many rows (P42-4). The
    # bounded ANALYZE is minutes-scale on the live library (measured 148 s
    # at 62.8M passages in 2026-07; ~335 s by 2026-12), so re-planning after
    # a 0-row skip-run — the common re-sync — is pure waste; a maintenance
    # touch of a few rows leaves the planner's existing distribution
    # representative. This counts the LOAD's size, not a fraction
    # of the corpus: it asks "was this a bulk change worth re-planning for",
    # which no corpus growth can make stale (a bulk load is a bulk load at any
    # scale). `nabu rebuild` re-derives everything, so it always analyzes and
    # backstops sub-threshold syncs regardless.
    # const: changed-row floor that marks a load "bulk" (load-size, not corpus-fraction)
    ANALYZE_MIN_CHANGED_ROWS = 10_000

    # A bulk load skips the pass when the last completed one (any sync's,
    # or a rebuild's — the stage ledger's "analyze" rows, stamped at
    # completion) is younger than this: planner statistics describe the
    # whole library's distribution, which one more bulk load barely moves,
    # and a run of bulk syncs (MEASURED 2026-12: seven dictionary syncs in a
    # row, seven identical ~335 s passes, 39 minutes) re-planned it each
    # time. The skip is stated with the pass's age; --reanalyze forces it.
    # const: freshness window for the planner-statistics pass (a policy, not a census)
    ANALYZE_FRESH_SECONDS = 60 * 60

    # The ledger kinds whose "analyze" rows cover the catalog AND the
    # index (a sync over an index-bearing source, a rebuild, an
    # incremental rebuild). An index-inert sync's catalog-only pass
    # records under ANALYZE_CATALOG_STAGE, which vouches for the catalog alone.
    ANALYZE_KINDS = %w[sync rebuild incremental].freeze
    ANALYZE_STAGE = "analyze"
    ANALYZE_CATALOG_STAGE = "analyze_catalog"

    # A bulk load's planner-statistics pass skipped as fresh: +age+ the
    # seconds since the last pass covering +scope+ completed.
    AnalyzeSkipped = Data.define(:age, :scope)

    # A sync whose index step was HELD before the whole-index shadow
    # (Store::Indexer::ShadowHeld): an unattended run, no --allow-whole-index.
    # The load is in; the slice is pending. +price+ is the shadow priced
    # from its own ledger stage (IndexPreflight.price_shadow) — the rows
    # it would re-derive at the last shadow's pace, or the floor, said so.
    # +write_path+ :cjk_append is the same hold over the cjk lane's arrival
    # append past the inline budget (Store::Indexer CjkAppend note): +rows+
    # the source's live passages, +price+ the append's own estimate.
    IndexHeld = Data.define(:slug, :written, :deleted, :rows, :price, :write_path) do
      def initialize(slug:, written:, deleted:, rows:, price:, write_path: :shadow) = super

      def cjk_append? = write_path == :cjk_append

      # What the held step is, in a few words (the counts line).
      def what = cjk_append? ? "cjk lane append" : "whole-index shadow"

      def price_words
        figure = Nabu::IndexPreflight.format_duration(price.seconds)
        if cjk_append?
          return "~#{Nabu::Eta.commas(rows)} live passages to append to the cjk bigram lane (flagged, absent " \
                 "from its built scope), forecast ~#{figure} (#{price.basis})"
        end

        "~#{Nabu::Eta.commas(rows)} rows to re-derive (this slice: #{Nabu::Eta.commas(written)} written, " \
          "#{Nabu::Eta.commas(deleted)} deleted), forecast ~#{figure} (#{price.basis})"
      end

      # The stop line: the measured price and the one command that runs
      # the held step (a heal over the pending marker — never refused for
      # length, IndexPreflight's heal note).
      def line
        budget = Nabu::IndexPreflight.format_duration(Nabu::IndexPreflight::BUDGET_SECONDS)
        step = if cjk_append? then "the cjk bigram lane append is past the #{budget} inline budget"
               else "the write path is the whole-index passages_fts shadow"
               end
        "#{slug}: index step HELD — #{step}: #{price_words}. " \
          "Not started (no terminal attached, no --allow-whole-index): the load is in and the slice is left " \
          "pending (index doctor lists it). " \
          "Run the index step with: #{Nabu::IndexWatcher.heal_command(slug)}"
      end
    end

    # What one source's sync did. Mirrors Rebuild::Outcome. On a tripped breaker
    # load_report is nil and #aborted? is true, with +breaker+ carrying the
    # Nabu::SyncAborted (its counts + message) for reporting; otherwise breaker
    # is nil, fetch_report is present (nil under --parse-only) and load_report
    # holds the Loader's counts. +warnings+ carries any inline deviation Findings
    # (P5-5) computed from the fresh LoadReport against the source's history —
    # advisory only, never failing the sync (empty on an aborted run).
    # +discovery+ (P11-7) is the adapter's Nabu::Adapter::DiscoverySkips census
    # of content-pattern files that never became refs (0-byte skeletons,
    # non-editions, and loud nested-root/unpack gaps); combined with load_report
    # it drives the printed discovery accounting. nil on an aborted run.
    # +references+ (P19-4) is the Nabu::LibraryReferences::Result for a
    # reference_edges? source (the manifests' related: urns refreshed into
    # the links journal after the load); nil for every other source.
    # +enrichments+ (P44-7) is the enrichment producer's census Result for an
    # enrichment_producer? source (pedecerto's meter scansions re-derived into
    # the enrichments table after the load); nil for every other source.
    # +place_index+ (P45-6) is the Store::PlaceIndex::Producer::Census for a
    # place_index_producer? source (pleiades: the gazetteer dump re-derived
    # into the catalog place index after the load); nil for every other
    # source, and nil for a pleiades parse-only sync before the first fetch.
    # +analyzed+ (P42-4) is the Store::AnalyzeReport of the post-load
    # planner-stats refresh when the load was bulk (see ANALYZE_MIN_CHANGED_ROWS);
    # nil when the load was sub-threshold (the common re-sync) or on an aborted
    # run — the CLI's report line stays silent then.
    # +dictionary_lane+ (P104-4) is the secondary dictionary lane's own
    # LoadReport for a dictionary_lane-bearing source (entry-grained,
    # loaded after the primary load under the same run); nil for every
    # lane-less source. Kept SEPARATE from load_report so document- and
    # entry-grained counts never blur in reporting — the run row records
    # their sum.
    #
    # +module_delta+ is a kind: module row's ModuleCensus::Delta — the ref
    # movement, changed paths and seam census the summary line renders in
    # place of the document counters a module holds zero of by invariant;
    # nil for every other kind. Rendering data only: the run row, stage
    # timings and pins are exactly as for any sync.
    Outcome = Data.define(:slug, :fetch_report, :load_report, :breaker, :indexed, :warnings,
                          :discovery, :references, :enrichments, :place_index, :person_index,
                          :analyzed, :lect_staging, :dictionary_lane, :module_delta) do
      def initialize(slug:, fetch_report:, load_report:, breaker:, indexed:, warnings:,
                     discovery:, references: nil, enrichments: nil, place_index: nil,
                     person_index: nil, analyzed: nil, lect_staging: nil, dictionary_lane: nil,
                     module_delta: nil)
        super
      end

      def aborted? = !breaker.nil?
    end

    # A `sync --all` result sentinel (P42-r1): a grant_required source with no
    # recorded acknowledgment was SKIPPED, never prompted mid-batch — the CLI
    # renders GrantGate.skip_line for it. Distinct from an Outcome (nothing was
    # fetched or loaded) and from a captured Error (nothing went wrong).
    GrantRequired = Data.define(:slug)

    # +db+ is the catalog; +ledger+ the history ledger (Store::Ledger, P7-1) —
    # runs, per-repo pins, and durable revisions are recorded there, keyed by
    # slug/url/urn so they survive `nabu rebuild`.
    # The loaded Nabu::Config (P44-i1: the CLI's --redownload wipe needs
    # the canonical dir without re-loading config).
    attr_reader :config

    # A sync's inline index step failed twice (#inline_reindex!).
    class IndexStepFailed < Nabu::Error; end

    def initialize(config:, registry:, db:, ledger:)
      @config = config
      @registry = registry
      @db = db
      @ledger = ledger
      @grant_gate = GrantGate.new(ledger: ledger, grants_path: config&.grants_path)
    end

    # Sync exactly the named source, disabled or not (explicit request). An
    # unknown slug is a ValidationError. Returns an Outcome; a tripped breaker
    # returns Outcome#aborted? (the `runs` row is recorded "aborted"). Any other
    # Nabu::Error (fetch failure, ...) propagates after its failure is recorded.
    #
    # +allow_whole_index+: the index step may run the whole-index shadow
    # (an attended terminal, or --allow-whole-index from a chain that
    # priced it) — announced with its price first. Without it a shadow
    # decision HOLDS the step (Outcome#indexed is an IndexHeld).
    # +reanalyze+: a bulk load's planner-statistics pass runs even when
    # the last one is fresh (ANALYZE_FRESH_SECONDS).
    def sync(slug, parse_only: false, fetch_only: false, force: false, progress: nil, allow_whole_index: false,
             reanalyze: false)
      raise ValidationError, "--fetch-only contradicts --parse-only" if parse_only && fetch_only

      entry = @registry[slug]
      raise ValidationError, "unknown source #{slug.inspect}" if entry.nil?

      sync_entry(entry, parse_only: parse_only, fetch_only: fetch_only, force: force, progress: progress,
                        allow_whole_index: allow_whole_index, reanalyze: reanalyze)
    end

    # Sync every ENABLED kind: source with sync_policy "auto". Returns { slug => Outcome |
    # Nabu::Error }: a source that raises is captured in the hash so the batch
    # runs to completion (one failure never stops the others). +enabled+
    # (P44-r3b) is the box's enabled-slug set: when given, the live-enabled
    # sweep is intersected with it (sync --all = the enabled set only); nil
    # keeps the whole registry sweep (an unconfigured box, or a --parse-only
    # repair run — the CLI decides).
    def sync_all(parse_only: false, fetch_only: false, force: false, progress: nil, enabled: nil,
                 allow_whole_index: false, reanalyze: false)
      raise ValidationError, "--fetch-only contradicts --parse-only" if parse_only && fetch_only

      sweep = live_enabled
      sweep = sweep.select { |entry| enabled.include?(entry.slug) } unless enabled.nil?
      sweep.to_h do |entry|
        result =
          if !parse_only && @grant_gate.blocked?(entry)
            # A permission-bound source with no acknowledgment is SKIPPED, never
            # prompted mid-batch (P42-r1) — the CLI renders the honest skip line.
            # The grant is the right to fetch: a parse-only sweep loads it.
            GrantRequired.new(slug: entry.slug)
          else
            begin
              sync_entry(entry, parse_only: parse_only, fetch_only: fetch_only, force: force, progress: progress,
                                allow_whole_index: allow_whole_index, reanalyze: reanalyze)
            rescue Nabu::Error => e
              e
            end
          end
        [entry.slug, result]
      end
    end

    # The explicit index refresh (`nabu index refresh <slug>`, P168): the
    # slice refresh of one registered source — the same reindex! the sync
    # path runs, with the same stage announcements and stage timings, then
    # the lemma rollups the sync path refreshes after a reindex. It holds
    # no load delta, so it works the SIDECAR DIFF (Indexer.sidecar_delta):
    # the rows whose catalog state moved against the row-sha sidecar — a
    # deferred wave's added rows append, the unchanged rows stay put, and a
    # pending slice still heals. +whole_slice+ rewrites every row of the
    # slice instead (a registry posture change the content shas cannot
    # see; a source whose sidecar cannot answer takes it anyway). Returns
    # the source's live passage count. An unknown slug is a
    # ValidationError; an index-inert grain (no passages, no dictionary
    # entries) has no slice to refresh.
    # +documents+ (document urns of this source): the document grain —
    # an exact delta over their passages (Store::Indexer.document_delta),
    # re-derived in every lane whatever the sidecar says.
    def index_entry(slug, progress: nil, whole_slice: false, documents: nil)
      entry, adapter = indexable_entry(slug)
      # The standalone refresh writes the same window a sync's index slice
      # does, so it queues behind any concurrent writer the same way.
      catalog_write_window(slug, progress) do
        delta = if documents&.any?
                  Store::Indexer.document_delta(@db, @db[:sources].where(slug: slug).get(:id), documents)
                end
        indexed = reindex!(entry, adapter, progress, delta: delta, diff: !whole_slice && delta.nil?,
                                                     reflexes_changed: lane_reflexes?(entry))
        refresh_lemma_rollups(entry, adapter, nil, indexed)
        indexed
      end
    end

    # The WAVE refresh (`nabu index refresh SLUG...` with several slugs):
    # every slug validated before any write, then ONE writer open running
    # Store::Indexer.refresh_sources! — an over-budget passages_fts write
    # is paid once for the whole wave, not once per source — and each
    # member's lemma rollups after; the members work the sidecar diff like
    # #index_entry (+whole_slice+ likewise). Returns { slug => live passage count }.
    def index_entries(slugs, progress: nil, whole_slice: false)
      members = slugs.uniq.map { |slug| indexable_entry(slug) }
      require "fileutils"
      FileUtils.mkdir_p(File.dirname(@config.fulltext_path))
      # One write window for the whole wave: against any concurrent sync
      # the wave is a single writer, exactly like a lone refresh.
      catalog_write_window(members.map { _1.first.slug }.join("+"), progress) do
        counts = nil
        fulltext = Store.connect_fulltext(@config.fulltext_path, writer_profile: :index)
        begin
          member_opts = members.to_h do |entry, adapter|
            [entry.slug, { reflexes_changed: adapter.class.content_kind == :dictionary || lane_reflexes?(entry) }]
          end
          full_build = !Store::Indexer.incremental_ready?(fulltext)
          counts = Store::Indexer.refresh_sources!(catalog: @db, fulltext: fulltext,
                                                   slugs: members.map { _1.first.slug },
                                                   member_opts: member_opts, progress: progress,
                                                   diff: !whole_slice,
                                                   **refresh_options)
          if full_build
            Store::SourceAggregates.index_rebuilt!(@db)
          else
            counts.each { |slug, members| Store::SourceAggregates.index_refreshed!(@db, slug: slug, members: members) }
          end
        ensure
          fulltext.disconnect
        end
        members.each { |entry, adapter| refresh_lemma_rollups(entry, adapter, nil, counts[entry.slug]) }
        counts
      end
    end

    private

    # Whether an explicit refresh of +entry+ re-walks the reflex closure
    # beside its slice: a source with a secondary dictionary lane, whose
    # entries the closure reads (the sync's own lane load may have moved
    # them while the index waited — index_policy: deferred). The lane
    # feeds no passage-keyed row, so the slice itself keeps its diff grain.
    def lane_reflexes?(entry) = !entry.adapter_class.dictionary_lane.nil?

    # P84-1: the local-lemmas shelf when it exists on this box — an absent
    # shelf projects nothing, honestly (the silver-lemma pass is skipped).
    def lemma_shelf
      dir = LemmaShelf.dir(@config)
      return nil unless Dir.exist?(dir)

      LemmaShelf.new(dir: dir)
    end

    # The --fetch-only half (sync_entry note): one run row around the fetch
    # stage alone. A tripped fetch breaker reports as the usual aborted
    # Outcome; a FetchError propagates after the run row records "failed"
    # (both exactly the full sync's contracts). The source-state pin still
    # advances — canonical moved, and that is what the pin records.
    def fetch_only_outcome(entry, source, adapter, workdir, force:, progress:)
      fetch_report = nil
      before = module_ref_before(entry, source, workdir)
      held_before = module_held_before?(entry, workdir)
      begin
        Store::RunRecorder.record(source_slug: entry.slug) do
          fetch_report = fetch(adapter, workdir, slug: entry.slug, force: force, progress: progress)
          nil # no load — the run row keeps zero counts
        end
      rescue Nabu::SyncAborted => e
        return Outcome.new(slug: entry.slug, fetch_report: fetch_report, load_report: nil,
                           breaker: e, indexed: nil, warnings: [], discovery: nil)
      end
      update_source_state(source, entry, fetch_report)
      progress&.stage("fetched #{entry.slug} — parse+load deferred (fetch-only)")
      Outcome.new(slug: entry.slug, fetch_report: fetch_report, load_report: nil,
                  breaker: nil, indexed: nil, warnings: [], discovery: nil,
                  module_delta: module_delta(entry, adapter, workdir, before, fetch_report, held_before: held_before))
    end

    # The module's ref BEFORE this sync's fetch (module sync summaries):
    # canonical HEAD when the tree is a git repo of its own, else the
    # catalog's last pin. nil for every non-module row — nothing is read.
    def module_ref_before(entry, source, workdir)
      return nil unless entry.feature_module?

      ModuleCensus.head(workdir) || source.last_sync_sha
    end

    # Whether the module tree already held content before this fetch — a
    # nil ref is NOT a fresh clone when the tree was on disk (the
    # resettable-pin lesson: non-git modules carry no ref at all).
    def module_held_before?(entry, workdir)
      entry.feature_module? && ModuleCensus.held?(workdir)
    end

    # The kind: module summary data (ModuleCensus::Delta); nil for every
    # other kind, so non-module rendering never changes.
    def module_delta(entry, adapter, workdir, before, fetch_report, held_before: false)
      return nil unless entry.feature_module?

      ModuleCensus.delta(adapter_class: adapter.class, dir: workdir, before: before, held_before: held_before,
                         after: fetch_report&.sha, fetched: !fetch_report.nil?)
    end

    # The stored Credentials::Entry an entry declares, nil when it declares
    # none; raises Credentials::Missing when the declared name has nothing
    # stored on this box.
    def credentials_for(entry)
      return nil if entry.credentials.nil?

      path = @config&.credentials_path
      stored = path && Credentials.new(path: path)[entry.credentials]
      raise Credentials::Missing, entry.credentials if stored.nil?

      stored
    end

    def live_enabled
      # `sync --all` sweeps only kind: source rows on the `auto` cadence
      # (P39-0): shelves are local (no network) and modules mint no catalog
      # rows, so neither belongs in the unattended batch, and `manual`/`frozen`
      # sources are owner-fired by name.
      @registry.each_source.select { |entry| entry.source? && entry.wired && entry.sync_policy == "auto" }
    end

    def sync_entry(entry, parse_only:, force:, progress:, fetch_only: false, allow_whole_index: false,
                   reanalyze: false)
      # The credentials seam: a gated upstream's stored credential resolves
      # BEFORE anything else — an absent one refuses with the gateway
      # command, before any network and before any run row.
      credentials = parse_only ? nil : credentials_for(entry)
      source = entry.sync_source!(@db)
      adapter = entry.build_adapter
      adapter.credentials = credentials if credentials
      workdir = workdir_for(entry.slug)
      # --fetch-only (the --parse-only mirror): the fetch stage with its
      # breaker, attic and run-row bookkeeping, then STOP — no parse, no
      # load, no index work. The parse rides a later sync or rebuild (the
      # taint-before-rebuild sequencing: update canonical now, let the
      # pending replay do the parsing once).
      return fetch_only_outcome(entry, source, adapter, workdir, force: force, progress: progress) if fetch_only

      fetch_report = nil
      load_report = nil
      lane_report = nil
      module_before = module_ref_before(entry, source, workdir)
      module_held_before = module_held_before?(entry, workdir)
      window = nil

      begin
        run = Store::RunRecorder.record_load(source_slug: entry.slug) do
          fetch_report = fetch(adapter, workdir, slug: entry.slug, force: force, progress: progress) unless parse_only
          # The catalog write window opens AFTER the fetch (fetches stay fully
          # parallel across sources) and stays open through the load and every
          # post-load index/lane stage below — released in the ensure.
          window = open_catalog_write_window(entry.slug, progress)
          guard_withdrawal!(adapter, source, workdir, force: force)
          load_report = load(source, adapter, workdir, progress, force: force)
          # P104-4: the secondary dictionary lane loads under the SAME run —
          # the block's return (the run row's counts) covers both shapes.
          lane_report = load_dictionary_lane(entry, source, workdir, progress, force: force)
          lane_report ? load_report + lane_report : load_report
        end
      rescue Nabu::SyncAborted => e
        # Recorded "aborted" by RunRecorder; nothing was loaded, source row
        # untouched. Report it rather than crashing the batch.
        return Outcome.new(slug: entry.slug, fetch_report: fetch_report, load_report: nil,
                           breaker: e, indexed: nil, warnings: [], discovery: nil)
      end

      # The row stays open (running, loaded_at stamped) through every
      # post-load stage below and closes only when the sync's LAST stage
      # returns — "succeeded" means the operation finished, index slice and
      # lane refreshes included; a death in any of them leaves the open row.
      outcome = Store::RunRecorder.close([run]) do
        post_load_outcome(entry: entry, source: source, adapter: adapter, workdir: workdir, run: run,
                          fetch_report: fetch_report, load_report: load_report, lane_report: lane_report,
                          progress: progress, module_before: module_before,
                          module_held_before: module_held_before,
                          gate: shadow_gate(allow_whole_index, progress), reanalyze: reanalyze)
      end
      record_library_state(entry)
      outcome
    ensure
      window&.release
    end

    # The catalog write window (Nabu::CatalogWriteLock): concurrent syncs of
    # different sources queue their catalog + fulltext writes here instead of
    # one dying on SQLite's busy_timeout behind another's long transaction.
    # A queued writer's waiting line rides the progress note seam (stderr
    # when the reporter carries none). No db_dir (a config-less runner) means
    # no window — nothing on disk to share.
    def open_catalog_write_window(slug, progress)
      return nil if @config&.db_dir.nil?

      CatalogWriteLock.acquire(db_dir: @config.db_dir, slug: slug, announce: window_announcer(progress))
    end

    def catalog_write_window(slug, progress)
      window = open_catalog_write_window(slug, progress)
      yield
    ensure
      window&.release
    end

    def window_announcer(progress)
      return ->(line) { warn(line) } if progress.nil? || progress.on_note.nil?

      ->(line) { progress.note(line) }
    end

    # Everything a sync does after its load commits, up to the Outcome — run
    # inside RunRecorder.close so the run row's terminal state is written
    # only once all of it returns.
    def post_load_outcome(entry:, source:, adapter:, workdir:, run:, fetch_report:, load_report:, lane_report:,
                          progress:, module_before:, module_held_before:, gate: nil, reanalyze: false)
      discovery = adapter.discovery_skips(workdir)
      record_discovery_notes(run, discovery)
      update_source_state(source, entry, fetch_report)
      # The prepared sample strata go stale for this source alone, and only
      # when its load changed something they read (a no-change sync keeps
      # them current).
      Store::PassageStrata.source_changed!(@db, source.id) if Store::PassageStrata.changes?(load_report)
      # So do the distinct findspot texts (the place card's unlinked tail):
      # the source is read as it stands until the next build.
      Store::FindspotTexts.source_changed!(@db, source.id) if Store::PassageStrata.changes?(load_report)
      # Warnings compare against the PREVIOUS ok run's baseline, so compute
      # them before the baseline advances (P18-7: recorded at every ok run).
      # The quarantine baseline counts FILES either grain, so a lane's
      # quarantines ride the same number (P104-4).
      combined_report = lane_report ? load_report + lane_report : load_report
      warnings = deviation_warnings(source, load_report, adapter, lane_report: lane_report)
      Health::QuarantineBaseline.record!(@ledger, entry.slug, errored: combined_report.errored)
      # Reindex AFTER the load block: the index files have their own
      # lifecycle, so index work never rides the load's transaction or its
      # counts. The run row, though, is still open here — an indexing
      # failure closes it "failed after the load", never a falsified
      # "succeeded".
      # Incremental since P26-5: an index-inert grain (notes/language/source —
      # neither passages nor dictionary entries) skips indexing entirely
      # (indexed nil; the CLI omits the fragment); everything else refreshes
      # only ITS slice via Indexer.refresh_source!, and +indexed+ is the
      # SOURCE's live passage count — never the corpus total. `nabu rebuild`
      # keeps the full Indexer.rebuild! as the from-scratch guarantee.
      # P110-1 (the P109-5 FTS-storm root fix): a passages-grain sync whose
      # load changed nothing passage-visible (metadata-only reconcile, pure
      # idempotent re-parse) skips the slice rewrite too — announced, never
      # silent. The whole-slice delete+reinsert is FTS5-pathological at big-
      # source scale and re-derives nothing when no passage byte changed.
      # P168 (the ndl-kotenseki hang): an index_policy: deferred source
      # (paced-crawl citizens) skips ALL inline index work — no slice
      # refresh, no heal probe, no alignment-registry refresh — and says so
      # loudly; `nabu index refresh <slug>` (#index_entry) runs it once per
      # wave. The slice stays visibly behind meanwhile (slice_behind? →
      # index doctor / health).
      # The held shadow (IndexHeld): +gate+ answers :hold off a terminal
      # without --allow-whole-index, and the step stops at its decision.
      indexed = begin
        if index_inert?(adapter)
          nil
        elsif entry.index_deferred?
          progress&.stage("index deferred: #{entry.slug} — run bin/nabu index refresh #{entry.slug}")
          :deferred
        elsif skip_reindex?(adapter, load_report, lane_report)
          if slice_stale?(entry)
            # The heal path: a pending (crashed) or behind (never-started)
            # slice under a no-op load — the load's empty delta covers none
            # of the missing work, so the full slice rewrite runs (delta nil).
            inline_reindex!(entry, adapter, progress, gate: gate)
          else
            progress&.stage("index slice: #{entry.slug} skipped — no passage content changed")
            refresh_alignment_registry(entry, progress)
            nil
          end
        else
          # A lane-bearing sync works the same delta grain: the lane's
          # entries feed no passage-keyed row (lane_moved? note).
          inline_reindex!(entry, adapter, progress, delta: load_report&.index_delta,
                                                    reflexes_changed: lane_moved?(lane_report), gate: gate)
        end
      rescue Store::Indexer::ShadowHeld => e
        held_index(e)
      end
      record_stage_findings(entry, run, indexed, combined_report)
      # The per-source lane refreshes open no stage (each is seconds);
      # --verbose still explains them as one step (Ops::StageGuide).
      progress&.explain("post-load lanes: #{entry.slug}")
      refresh_honkoku_ndl_catalog(entry)
      refresh_catalog_lanes(entry, load_report, run)
      # The lanes-ran marker: from here on this run's lanes are current
      # (refreshed, or probed lit) — a death before this line leaves the
      # row unstamped, which the next sync's dark probe reads.
      Store::RunRecorder.stamp_lanes!([run])
      refresh_itkc_author_dates(entry)
      refresh_hetkonk_dates(entry)
      refresh_date_stages(entry, load_report)
      refresh_date_census(entry)
      refresh_dictionary_stats(entry, combined_report)
      refresh_derge_titles(entry)
      refresh_aes_titles(entry)
      refresh_form_tables(entry)
      refresh_lemma_rollups(entry, adapter, combined_report, indexed)
      refresh_prepared_tables(entry, combined_report)
      Outcome.new(slug: entry.slug, fetch_report: fetch_report, load_report: load_report,
                  breaker: nil, indexed: indexed,
                  warnings: warnings, discovery: discovery,
                  references: refresh_references(entry),
                  enrichments: refresh_enrichments(entry),
                  place_index: refresh_place_index(entry),
                  person_index: refresh_person_index(entry),
                  analyzed: analyze_after_load(combined_report, adapter, entry.slug, force: reanalyze,
                                                                                     progress: progress),
                  lect_staging: lect_staging_census(entry),
                  dictionary_lane: lane_report,
                  module_delta: module_delta(entry, adapter, workdir, module_before, fetch_report,
                                             held_before: module_held_before))
    end

    # The stages this sync held or deferred, with their reason, beside its
    # runs row (ledger run_findings; the load's own findings — quarantines,
    # withdrawals — were written when the load closed): the index step
    # deferred by the source's index policy, the index step held at its
    # price, the parse breaker keeping documents that no longer parse.
    def record_stage_findings(entry, run, indexed, report)
      return if run.nil?

      findings = Store::RunFindings::Collector.new
      if indexed == :deferred
        findings.add("deferred", "index slice",
                     "the source's index policy is deferred — run bin/nabu index refresh #{entry.slug}")
      end
      findings.add("held", "index step (#{indexed.what})", indexed.line) if indexed.is_a?(IndexHeld)
      if report&.parse_breaker_tripped?
        findings.add("held", "parse breaker",
                     "#{report.parse_held} held document(s) no longer parse and were kept served — accept with " \
                     "bin/nabu sync #{entry.slug} --parse-only --force")
      end
      Store::RunFindings.record!(@ledger, run_id: run.id, findings: findings.list)
    end

    # P99-5 (the P59-4 front-door bullet): the synced source's
    # unstaged-share census — one report line's worth of data; nil (no
    # registry, nothing stageable held) prints nothing.
    def lect_staging_census(entry)
      LectStaging.census(catalog: @db, lects: Nabu::Lects.load_default(config: @config),
                         slug: entry.slug)
    end

    # P47-r3 (the lane-drift audit — owner: "generalize and find out what
    # else could've been impacted"): the catalog-projected lanes (facets;
    # metadata-shape timeline rows) refreshed ONLY at full rebuild, so
    # every sync since the last rebuild served stale facet/timeline lanes
    # (EDR, IIP, Elephantine, the Sefaria Rabbinic wave — all found dark
    # in the audit). Both projections are cheap catalog reads; refresh the
    # synced source's slice post-load, mirroring Indexer.refresh_source!.
    # Canonical-walking timeline extractors (HGV, EDH…) stay rebuild-scoped
    # — their sources' syncs are rare and their walks are not cheap.
    def refresh_catalog_lanes(entry, load_report, run = nil)
      # The AED hiero postings census follows the CONE, not the
      # dictionary load (P103-2): a fetch can change the per-text
      # stand-off files while the dictionary entries stay identical, so
      # this refresh runs on every aed sync, before the load-gated lanes.
      if entry.slug == Store::HieroPostingsBuilder::SOURCE_SLUG
        Store::HieroPostingsBuilder.rebuild!(catalog: @db, canonical_dir: @config.canonical_dir)
      end
      # The OSL sign concordances follow the osl CONE the same way: the
      # module mints no documents, so no load gate could ever fire.
      if entry.slug == Store::SignConcordances::SOURCE_SLUG
        Store::SignConcordances.rebuild!(catalog: @db, canonical_dir: @config.canonical_dir)
      end
      # The Han dictionary keys follow the unihan cone the same way.
      if entry.slug == Store::HanKeys::SOURCE_SLUG
        Store::HanKeys.rebuild!(catalog: @db, canonical_dir: @config.canonical_dir)
      end
      return if load_report.nil?

      # The lect slice on EVERY load, a no-op one included (FacetBuilder
      # keeps its rows, never refreshes them): new documents carry their
      # override / codemap resolution at once, and an override or registry
      # node added since the source's last load takes at its next sync —
      # the staging census below never counts as stageless documents a
      # rule already stages. Independent of the facet rows (it reads the
      # documents' codes and the registry only).
      Store::LectFacets.refresh_source!(catalog: @db, registry: Nabu::Lects.load_default(config: @config),
                                        slug: entry.slug)
      return if load_report.added.zero? && load_report.updated.zero? && !catalog_lanes_dark?(entry.slug, run)

      facet_map = Nabu::FacetMap.load_default(config: @config)
      Store::FacetBuilder.refresh_source!(catalog: @db, slug: entry.slug, facet_map: facet_map)
      # The passage-grain facet slice follows the same load (no lane lags a sync).
      Store::PassageFacetBuilder.refresh_source!(catalog: @db, slug: entry.slug, facet_map: facet_map)
      # So does the inline-entity slice (config/entity_index.yml's roster).
      Store::EntityIndex.refresh_source!(catalog: @db, slug: entry.slug,
                                         sources: Store::EntityIndex.load_default(config: @config))
      # And the loans posting (Store::LoanIndex's roster).
      Store::LoanIndex.refresh_source!(catalog: @db, slug: entry.slug)
      # Kind rows project from the facet rows just refreshed (P99-2) —
      # same lesson (P47-r3): no lane may lag a sync.
      Store::KindBuilder.refresh_source!(catalog: @db, slug: entry.slug,
                                         kinds: Nabu::Kinds.load_default(config: @config),
                                         canonical_dir: @config.canonical_dir)
      Store::TimelineBuilder::MetadataDates.refresh_source!(catalog: @db, slug: entry.slug,
                                                            canonical_dir: @config.canonical_dir)
      Store::TimelineBuilder::NikhEntryDates.refresh_source!(catalog: @db, slug: entry.slug)
      Store::TimelineBuilder::OpenmghCharterDates.refresh_source!(catalog: @db, slug: entry.slug)
      Store::TimelineBuilder::UdSentenceDates.refresh_source!(catalog: @db, slug: entry.slug)
      Store::TimelineBuilder::LitopysAnnalDates.refresh_source!(catalog: @db, slug: entry.slug)
      Store::TimelineBuilder::PassageDates.refresh_source!(catalog: @db, slug: entry.slug)
      # The TLG concordance joins the Greek CTS editions to glaux/diorisis
      # composition dates — a sync of either side re-derives it.
      Store::TimelineBuilder::TlgConcordanceDates.refresh_source!(catalog: @db, slug: entry.slug)
      # Its Latin twin joins perseus-latin to mqdq's author dates through
      # the ruled config/phi_concordance.yml.
      Store::TimelineBuilder::PhiConcordanceDates.refresh_source!(catalog: @db, slug: entry.slug)
      # The cited work-level composition dates (config/work_dates.yml):
      # a sync of any source holding CTS urns re-derives the lane.
      Store::TimelineBuilder::WorkDates.refresh_source!(catalog: @db, slug: entry.slug)
      # P122-1: a load may have minted documents an armed shelf estimates
      # (or withdrawn some) — re-project the silver-date lane wholesale (a
      # shelf-sized pass; an unarmed or absent shelf touches nothing).
      Store::SilverDates.replay!(catalog: @db, shelf: DateShelf.present(@config))
      # P152: a re-parse that moved a passage's text stales its silver
      # scansion — drop those rows now (the shelf keeps the record; the
      # next --run re-scans it, the next projection counts it stale).
      Store::SilverMeter.drop_stale!(catalog: @db, slug: entry.slug)
    end

    # The lane heal (the slice_stale? twin, live 2026-11-12 — cllg-freed):
    # a sync whose load LANDED rows but whose process died before the
    # lanes above ran leaves them dark, and every later no-op load would
    # skip the refresh forever. A no-op load still refreshes when the
    # source's live documents carry lane ore — structured date bounds or
    # facet metadata — that its lane tables hold no row for: the same two
    # probes `nabu health`'s drift twins read (Dataset#empty? — a LIMIT 1 probe).
    #
    # The ore probes are blind to a source whose documents carry no such
    # ore (its kind/entity lanes still project from the rows), so the
    # lanes-ran marker answers first: a prior load that moved rows with no
    # lane stamp at or after it (RunRecorder.lanes_pending?, ledger
    # migration 015) means the lanes never ran — dark, whatever the ore.
    # +run+ is this sync's own open row, excluded from the verdict.
    def catalog_lanes_dark?(slug, run = nil)
      source_id = @db[:sources].where(slug: slug).get(:id)
      return false if source_id.nil?
      return true if Store::RunRecorder.lanes_pending?(source_slug: slug, current: run)

      live = @db[:documents].where(source_id: source_id, withdrawn: false)
      ids = @db[:documents].where(source_id: source_id).select(:id)
      lane_dark?(live, Health::Invariants::DATE_BOUNDS_MARKER,
                 Store::SilverDates.upstream(@db[:document_axes]).where(document_id: ids)) ||
        lane_dark?(live, '"facets"', @db[:document_facets].where(document_id: ids)) ||
        mapped_facets_dark?(slug, live, ids) ||
        ruled_kinds_dark?(slug, source_id, live, ids) ||
        class_places_dark?(slug, live, ids)
    end

    # The class-place twin: a ruled class place (MetadataDates
    # CLASS_PLACES) added for a source whose documents are unchanged meets
    # a no-op load, and its rows keep no place. Dark when the rule covers
    # +slug+, none of the source's own axis rows names a place, and a live
    # document carries the class field (the LIKE ore probe).
    def class_places_dark?(slug, live, ids)
      rule = Store::TimelineBuilder::MetadataDates::CLASS_PLACES[slug] or return false
      return false unless @db[:document_axes].where(document_id: ids, axis_source: slug).exclude(place_name: nil).empty?

      !live.where(Sequel.like(:metadata_json, %(%"#{rule[:key]}"%))).empty?
    end

    # The kind-map twin of #mapped_facets_dark?: a kind_map.yml rule added
    # for a source whose documents are unchanged meets a no-op load, and
    # its kind rows were never projected. Dark when the map rules +slug+,
    # the source holds no kind row and no kind census row, and a live
    # document carries what the rule reads (a metadata rule: one of its
    # fields, the LIKE ore probe; any other rule: a live document).
    def ruled_kinds_dark?(slug, source_id, live, ids)
      kinds = Nabu::Kinds.load_default(config: @config)
      return false unless kinds&.sources&.include?(slug)
      return false unless @db[:document_facets].where(document_id: ids, facet: "kind").empty?
      return false if @db.table_exists?(:kind_stats) && !@db[:kind_stats].where(source_id: source_id).empty?

      fields = kinds.metadata_for(slug)
      return !live.empty? if fields.nil?

      fields.any? { |field| !live.where(Sequel.like(:metadata_json, %(%"#{field}"%))).empty? }
    end

    # The facet-map twin of the ore probes (the dacon century facet,
    # 2026-12-23): a field added to config/facet_map.yml for a source
    # whose documents are unchanged meets a no-op load, and the facet rows
    # it rules were never projected — so a lect rule keyed on the new
    # facet matched nothing. Dark when a facet the map rules for +slug+
    # holds no row on the source while a live document carries one of its
    # fields (the field's last key, quoted, in metadata_json — a LIKE ore
    # probe, so a mapped field no document carries never reads dark).
    def mapped_facets_dark?(slug, live, ids)
      fields = Nabu::FacetMap.load_default(config: @config)&.fields_for(slug)
      return false if fields.nil?

      fields.group_by { |_field, facet| facet }.any? do |facet, pairs|
        next false unless @db[:document_facets].where(document_id: ids, facet: facet).empty?

        pairs.any? { |field, _| !live.where(Sequel.like(:metadata_json, %(%"#{field.split('.').last}"%))).empty? }
      end
    end

    def lane_dark?(live, marker, rows)
      !live.where(Sequel.like(:metadata_json, "%#{marker}%")).empty? && rows.empty?
    end

    # P106-1: the dictionary-group census follows every dictionary-bearing
    # load (primary shelf or secondary lane — the combined report sees
    # both; withdrawals count, they change the live totals). A source
    # without dictionaries skips on the cheap existence probe; the
    # refresh itself is a per-source drop-and-reproject, seconds at most.
    def refresh_dictionary_stats(entry, combined_report)
      return if combined_report.nil?
      return if combined_report.added.zero? && combined_report.updated.zero? &&
                combined_report.withdrawn.zero?
      return unless @db[:dictionaries].join(:sources, id: :source_id)
                                      .where(Sequel[:sources][:slug] => entry.slug).any?

      Store::DictionaryStats.refresh_source!(catalog: @db, slug: entry.slug,
                                             lects: Nabu::Lects.load_default(config: @config),
                                             shelf_dates: Nabu::LectShelfDates.load_default(config: @config))
      # The dictionary-entry facet slice follows the same dictionary-bearing
      # load under the same gate (withdrawals drop pairs; no lane lags a sync).
      Store::EntryFacetBuilder.refresh_source!(catalog: @db, slug: entry.slug,
                                               facet_map: Nabu::FacetMap.load_default(config: @config))
    end

    # P121-2: the lemma attestation rollups follow every sync that moved
    # the source's slice — a reindex (lemma rows) or any load change
    # (dates, passages, languages) — so the lemma/curve/mixing desks never
    # lag a sync (the P47-r3 lesson). Per-source drop-and-reproject, run
    # after the catalog lanes re-projected this source's timeline rows.
    # The prepared reader tables a changing load leaves behind: the cheap
    # ones refreshed here (Ops::BuilderRefresh.refresh_cheap! — seconds),
    # the costly ones left marked behind, which `nabu status` and `nabu
    # health` name with `rake builders:behind`. A failure warns and never
    # fails the sync.
    def refresh_prepared_tables(entry, report)
      return unless Store::PassageStrata.changes?(report)

      Ops::BuilderRefresh.refresh_cheap!(catalog: @db, fulltext_path: @config.fulltext_path)
    rescue Nabu::Error, Sequel::Error, SystemCallError => e
      warn "warning: prepared tables not refreshed after #{entry.slug}: #{e.message} " \
           "(bundle exec rake builders:behind refreshes them)"
    end

    def refresh_lemma_rollups(entry, adapter, combined_report, indexed)
      return if index_inert?(adapter)

      changed = combined_report && (combined_report.added + combined_report.updated +
                                    combined_report.withdrawn).positive?
      return unless indexed || changed

      # Timed into the stage ledger (it reads the fulltext index — an
      # index-adjacent pass no estimate may silently omit). It announces no
      # stage of its own, so it records bare.
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      Store::LemmaRollup.refresh_source!(catalog: @db, fulltext_path: @config.fulltext_path, slug: entry.slug)
      Store::StageTimings.record!(@ledger, kind: "sync", scope: entry.slug, stage: "lemma_rollups",
                                           seconds: Process.clock_gettime(Process::CLOCK_MONOTONIC) - started)
      # The century word counts (vocab --by-century's denominator) read the
      # same index and timeline slice: re-derived for this source alike.
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      Store::CenturyWords.refresh_source!(catalog: @db, fulltext_path: @config.fulltext_path, slug: entry.slug)
      Store::StageTimings.record!(@ledger, kind: "sync", scope: entry.slug, stage: "century_words",
                                           seconds: Process.clock_gettime(Process::CLOCK_MONOTONIC) - started)
    end

    # P106-5: the 84000→Derge title crosswalk re-fills after any sync of
    # either side (a new e84000 fetch carries new titles; a derge re-parse
    # re-mints NULL titles) — seconds, exact-key joins only.
    def refresh_derge_titles(entry)
      return unless %w[e84000 derge-kangyur derge-tengyur].include?(entry.slug)

      E84000DergeTitles.new(catalog: @db, canonical_dir: @config.canonical_dir).run
    end

    # The honkoku <- NDL catalog join re-merges after a sync of either side
    # (a honkoku re-parse reconciles the record away; an ndl fetch may
    # re-derive the census) — BEFORE the catalog lanes, and the honkoku
    # facet + metadata-date slices re-project behind it so they read the
    # record just written (a sync of ndl-kotenseki never refreshes
    # honkoku's slices on its own).
    def refresh_honkoku_ndl_catalog(entry)
      slugs = [HonkokuNdlCatalog::HONKOKU_SLUG, HonkokuNdlCatalog::NDL_SLUG]
      return unless slugs.include?(entry.slug)

      HonkokuNdlCatalog.new(catalog: @db, canonical_dir: @config.canonical_dir).run
      slug = HonkokuNdlCatalog::HONKOKU_SLUG
      Store::FacetBuilder.refresh_source!(catalog: @db, slug: slug,
                                          facet_map: Nabu::FacetMap.load_default(config: @config))
      Store::TimelineBuilder::MetadataDates.refresh_source!(catalog: @db, slug: slug,
                                                            canonical_dir: @config.canonical_dir)
    end

    # The ITKC author-era join re-derives after a sync of okhc, itkc or
    # the itkc-catalog module — AFTER the catalog lanes, so a target's
    # freshly re-projected metadata dates are what it defers to. Not
    # load-gated: the catalog module mints no documents, and its fetch
    # alone changes every band.
    def refresh_itkc_author_dates(entry)
      Store::TimelineBuilder::ItkcAuthorDates.refresh_source!(catalog: @db, canonical_dir: @config.canonical_dir,
                                                              slug: entry.slug)
    end

    # The Konkordanz join (script dates and findspots of the held Hittite
    # manuscripts) re-derives after a sync of tlhdig, hittite-glossed or
    # the hetkonk module — not load-gated, like the ITKC join (the module
    # mints no documents; its fetch alone changes every row).
    def refresh_hetkonk_dates(entry)
      Store::TimelineBuilder::HetkonkDates.refresh_source!(catalog: @db, canonical_dir: @config.canonical_dir,
                                                           slug: entry.slug)
    end

    # The chronological census rollup (`list --by-date`) re-derives the
    # synced source's rows once every date lane above has run — plus the
    # rows of any source whose dates a cross-source lane derives from this
    # one (the TLG and PHI concordances, the ITKC author-era join). Not
    # load-gated, like the ITKC join (a catalog module mints no documents);
    # a per-source drop-and-reproject, a no-op until a rebuild first fills
    # the rollup.
    # Date-band staging for the synced source's own documents — what
    # `lect infer-dates --source <slug>` does, after the timeline lanes
    # above projected the dates: a first load is staged at once instead of
    # waiting for a rebuild. One source's dated documents (a grouped read
    # and a journal insert), then the source's lect slice re-read through
    # the journal. A failure never fails the sync: the documents stay bare
    # and the warning names the command that stages them.
    def refresh_date_stages(entry, load_report)
      return if load_report.nil?

      registry = Nabu::Lects.load_default(config: @config, overlay: {})
      return if registry.nil?

      journal = open_lect_journal
      begin
        LectDates.new(registry: registry).apply!(catalog: @db, journal: journal, source: entry.slug)
      ensure
        journal.disconnect
      end
      Store::LectFacets.refresh_source!(catalog: @db, registry: Nabu::Lects.load_default(config: @config),
                                        slug: entry.slug)
    rescue Nabu::Error, Sequel::Error, SystemCallError => e
      warn "warning: date staging of #{entry.slug} skipped: #{e.message} " \
           "(nabu lect infer-dates --source #{entry.slug} stages its dated documents)"
    end

    def open_lect_journal = Store::LectJournal.open!(@config.lects_journal_path)

    def refresh_date_census(entry)
      Store::DateCensus.refresh_sources!(catalog: @db, slugs: date_census_slugs(entry.slug))
    end

    def date_census_slugs(slug)
      timeline = Store::TimelineBuilder
      slugs = [slug]
      slugs |= timeline::TlgConcordanceDates::TARGETS if timeline::TlgConcordanceDates::WITNESSES.include?(slug)
      phi = Nabu::PhiConcordance.default
      slugs |= phi.targets if phi && phi.witness == slug
      slugs |= timeline::ItkcAuthorDates::TARGETS.keys if slug == timeline::ItkcAuthorDates::CATALOG_SLUG
      slugs |= timeline::HetkonkDates::TARGETS.keys if slug == timeline::HetkonkDates::MODULE_SLUG
      slugs
    end

    # The AES <- AED title join re-fills after a sync of either side (an
    # aes re-parse re-mints NULL titles; an aed fetch may carry new
    # headers) — exact text-id joins only.
    def refresh_aes_titles(entry)
      return unless [AesAedTitles::AES_SLUG, AesAedTitles::AED_SLUG].include?(entry.slug)

      AesAedTitles.new(catalog: @db, canonical_dir: @config.canonical_dir).run
    end

    # define's precompiled form tables (Query::FormTables) follow the two
    # module trees that feed them — nabu-data (the Sanskrit form→lemma
    # file) and lila (the Latin lemma bank). Not load-gated (a module
    # mints no documents); the lane rebuilds only when its file or the
    # shaping code moved, so a no-op sync costs a stat.
    def refresh_form_tables(entry)
      result = Query::FormTables.refresh_for_slug!(entry.slug, path: @config.form_tables_path,
                                                               canonical_dir: @config.canonical_dir)
      return result unless entry.slug == Query::PublishedFormLemma::SLUG

      # The published Greek, Old Norse and Old Irish form–lemma tables follow
      # the same module tree.
      (result || {}).merge(Query::PublishedFormLemma.ensure!(path: @config.form_tables_path,
                                                             canonical_dir: @config.canonical_dir))
    end

    # P42-4: after a BULK load, refresh the query-planner statistics — the
    # catalog always (it holds the passages the planner mis-estimated), and the
    # fulltext index too UNLESS the source is index-inert (its passage_lemmas
    # table carries three b-tree indexes the lemma/etym/vocab joins choose
    # between, so its stats plan too; ops §10). Returns a Store::AnalyzeReport,
    # or nil when the load was sub-threshold so the report line stays silent.
    # A pass younger than ANALYZE_FRESH_SECONDS covering this scope skips
    # it (AnalyzeSkipped, stated with its age) unless +force+.
    #
    # The pass is minutes of ONE statement per store on the live library
    # (499 s after a dictionary sync, 2026-12-20, with no line printed): it
    # opens a stage of its own, priced from the latest pass of ANY source
    # (its cost is the library's size, not the source's), and runs inside
    # the reporter's statement seam (ProgressReporter#statement — the
    # CLI's once-a-minute "still running" ticker).
    def analyze_after_load(load_report, adapter, slug, force: false, fresh_seconds: ANALYZE_FRESH_SECONDS,
                           progress: nil)
      return nil unless bulk_load?(load_report)

      inert = index_inert?(adapter)
      scope = inert ? "catalog" : "catalog + index"
      unless force
        age = last_analyze_age(catalog_only: inert)
        return AnalyzeSkipped.new(age: age, scope: scope) if age && age < fresh_seconds
      end

      stage = inert ? ANALYZE_CATALOG_STAGE : ANALYZE_STAGE
      label = "analyze: #{slug} — planner statistics (#{scope})"
      progress&.stage(label, eta: Nabu::Eta.for_any_scope(@ledger, kind: "sync", stage: stage))
      pass = lambda do
        seconds = Store.analyze!(@db)
        seconds + (inert ? 0 : analyze_fulltext!)
      end
      seconds = progress ? progress.statement(label, &pass) : pass.call
      # The ANALYZE pass grows with the catalog/index, so its wall time
      # lands in the stage ledger (the sync's estimate must not omit it);
      # its completion stamp is what the freshness window reads.
      Store::StageTimings.record!(@ledger, kind: "sync", scope: slug, stage: stage, seconds: seconds)
      Store::AnalyzeReport.new(seconds: seconds, scope: scope)
    end

    # Seconds since the latest completed planner-statistics pass that
    # covers the needed scope (ANALYZE_KINDS note), nil when the ledger
    # holds none.
    def last_analyze_age(catalog_only:)
      return nil unless Store::StageTimings.table?(@ledger)

      stages = catalog_only ? [ANALYZE_STAGE, ANALYZE_CATALOG_STAGE] : [ANALYZE_STAGE]
      finished = @ledger[Store::StageTimings::TABLE].where(kind: ANALYZE_KINDS, stage: stages)
                                                    .order(Sequel.desc(:id)).get(:finished_at)
      finished && (Time.now - finished)
    end

    # A load counts as bulk when it changed strictly more than
    # ANALYZE_MIN_CHANGED_ROWS rows (added + updated + withdrawn). A skip-run
    # (nothing changed, only skipped) is never bulk — the waste case the
    # threshold exists to avoid.
    def bulk_load?(load_report)
      return false unless load_report

      (load_report.added + load_report.updated + load_report.withdrawn) > ANALYZE_MIN_CHANGED_ROWS
    end

    # Analyze the fulltext index through its own short-lived connection (the
    # reindex! handle has already closed), mirroring reindex!'s connect/ensure.
    def analyze_fulltext!
      fulltext = Store.connect_fulltext(@config.fulltext_path)
      Store.analyze!(fulltext)
    ensure
      fulltext&.disconnect
    end

    # P19-4/P25-0: after a reference_edges? source loads, re-derive its
    # reference edges via the adapter's declared producer (the manifests'
    # related: urns for the library shelf, the token DIL ids for corph —
    # a pure function of the loaded rows, superseding the prior run).
    # +workdir+ rides along for the producer whose input is a canonical
    # file rather than catalog rows (P32-6, the suttacentral parallels
    # graph — read-only on canonical, like the loader); the catalog-derived
    # producers ignore it. Outside the load block like reindexing: the
    # journal is a third store with its own lifecycle; a journal failure
    # surfaces as its own error and closes the still-open run row "failed
    # after the load" (the load's counts stand on the row).
    def refresh_references(entry)
      return nil unless entry.adapter_class.reference_edges?

      journal = Store::LinksJournal.open!(@config.links_path)
      begin
        entry.adapter_class.reference_producer(catalog: @db, journal: journal)
             .run(entry.slug, workdir: workdir_for(entry.slug))
      ensure
        journal.disconnect
      end
    end

    # P44-7: after an enrichment_producer? source loads, re-derive its meter
    # enrichment layer via the adapter's declared producer — a pure function of
    # (canonical corpus, catalog, code) that supersedes its prior rows in the
    # enrichments table. Writes the CATALOG (@db) directly (the enrichments
    # table lives there, unlike the links journal's separate file), so no extra
    # store handle. +workdir+ is the source's canonical dir (the producer reads
    # the unpacked corpus from it); a parse-only sync before the first fetch is
    # the honest no-op that supersedes nothing.
    def refresh_enrichments(entry)
      return nil unless entry.adapter_class.enrichment_producer?

      result = entry.adapter_class.enrichment_producer(catalog: @db)
                    .run(entry.slug, workdir: workdir_for(entry.slug))
      # P152: the gold meter layer just moved — re-project an armed
      # silver-meter shelf so silver never sits on a newly gold line.
      Store::SilverMeter.replay!(catalog: @db, shelf: MeterShelf.present(@config))
      result
    end

    # P45-6: after a place_index_producer? source syncs, re-derive the catalog
    # place index from the dump it just landed — a pure function of canonical
    # bytes, superseded wholesale per run (Store::PlaceIndex.derive!), so
    # reads never pay the per-invocation dump load again. A parse-only sync
    # before the first fetch is the honest no-op (Census nil).
    def refresh_place_index(entry)
      return nil unless entry.adapter_class.place_index_producer?

      entry.adapter_class.place_index_producer(catalog: @db)
           .run(entry.slug, workdir: workdir_for(entry.slug))
    end

    # P97-2: the person_index sibling of the place seam — after a
    # person_index_producer? source syncs, re-derive its authority's
    # person-index slice from the artifact it just landed.
    def refresh_person_index(entry)
      return nil unless entry.adapter_class.person_index_producer?

      entry.adapter_class.person_index_producer(catalog: @db)
           .run(entry.slug, workdir: workdir_for(entry.slug))
    end

    # Persist the LOUD discovery notes (unrecognized ≥ 1 — a project tree with
    # no ingestible content) into the run row so a silent gap leaves a durable,
    # queryable trace, not just a console line. A clean census leaves runs.notes
    # untouched (nil on success, as before).
    def record_discovery_notes(run, discovery)
      return if run.nil? || discovery.clean?

      run.update(notes: discovery.notes.join("; "))
    end

    # P5-5/P18-7: after a successful sync, advisory deviation warnings against
    # this fresh LoadReport — returned in the Outcome for the CLI to print,
    # never failing the sync (the >20% breaker is the only thing that stops
    # one). The quarantine check is DELTA-aware (P18-7): this run's errored
    # count against the ledger's recorded baseline — silent when the standing
    # count is unchanged (papyri's audited 9,312 stops shouting), one loud
    # line carrying the delta when it moved (this replaced the P5-5
    # recent-max spike rule here: the baseline comparison is strictly more
    # sensitive, and the spike rule still guards run HISTORY in `nabu
    # health`'s trend layer).
    def deviation_warnings(source, load_report, adapter, lane_report: nil)
      return [] unless load_report

      # The quarantine delta covers the whole run (P104-4: lane quarantines
      # count too — errored is file-grained either way); the withdrawal
      # trend below stays document-grained, so it reads the PRIMARY report.
      errored = load_report.errored + (lane_report&.errored || 0)
      nouns = Store::LoadReport
      primary_noun = adapter.class.content_kind == :dictionary ? nouns::ENTRY_NOUN : nouns::DOCUMENT_NOUN
      delta = [Health::QuarantineBaseline.delta_finding(@ledger, source.slug, errored: errored)] +
              parse_withdrawal_findings(source, load_report, noun: primary_noun) +
              (lane_report ? parse_withdrawal_findings(source, lane_report, noun: nouns::ENTRY_NOUN) : [])
      # Dictionary and language sources (P11-4/P19-1): entry-/record-grained
      # counts against a document-count baseline would be apples-to-oranges —
      # the quarantine delta still applies (errored counts files either way),
      # the document-withdrawal sweep rule does not.
      return delta.compact if adapter.class.content_kind != :passages

      total = Store::Document.where(source_id: source.id).count
      (delta + [Health::TrendRules.sync_withdrawal(withdrawn: load_report.withdrawn, total: total)]).compact
    end

    # The parse settlement's lines (Store::LoadReport#parse_withdrawal_messages):
    # held documents withdrawn because their file no longer yields one —
    # named apart from the errored-files count — and, loudest, a tripped
    # parse breaker (rows KEPT, with the accept command). +noun+ is the
    # report's grain: dictionary reports (primary or lane) count entries.
    def parse_withdrawal_findings(source, load_report, noun:)
      load_report.parse_withdrawal_messages(source.slug, noun: noun).map do |message|
        kind = message.start_with?("PARSE BREAKER") ? :parse_breaker : :parse_withdrawal
        Health::Finding.new(kind: kind, severity: :loud, message: message)
      end
    end

    def index_inert?(adapter)
      INDEX_INERT_KINDS.include?(adapter.class.content_kind)
    end

    # P110-1: the reindex may be skipped only for the plain passages grain
    # with no secondary dictionary lane, and only when the load moved
    # nothing in or out of the live passage set (LoadReport#passages_changed?).
    # A lane-bearing sync always runs the step — on the load's delta, so a
    # passage-quiet one writes no slice row — because its per-source
    # dictionary lanes (clarify headwords, meanings) and the reflex closure
    # read the lane's entries.
    def skip_reindex?(adapter, load_report, lane_report)
      adapter.class.content_kind == :passages &&
        lane_report.nil? &&
        !load_report.passages_changed?
    end

    # Whether a sync's secondary dictionary lane load moved any entry —
    # then the index step re-walks the reflex closure (O(crosswalk), the
    # dictionary sync's own arrival work). The lane's entries feed NO
    # passage-keyed index row (fts, lemma, sidecar, coverage — all pure
    # functions of the passage rows), so the slice itself works the load's
    # delta like any source's: a six-document change writes six documents'
    # rows, never the whole slice (MEASURED 2026-12-20: oracc's lane made
    # every sync rewrite 1,920,693 rows, past the whole-index ceiling).
    def lane_moved?(lane_report)
      return false if lane_report.nil?

      (lane_report.added + lane_report.updated + lane_report.withdrawn).positive?
    end

    # P111-1b: a slice refresh that crashed mid-way (disk full, power loss)
    # left the index behind the catalog while the next load changes nothing
    # — the fulltext file's own pending marker overrides the skip, and the
    # refresh heals the partial slice (Indexer constants note). A MISSING
    # index file is pending by definition: the sanctioned recovery is
    # "drop the file and re-run", and the skip must never eat the re-run
    # (the fallback full rebuild lives behind reindex! — the live
    # 2026-10-01 recovery no-op).
    def slice_stale?(entry)
      return true unless File.exist?(@config.fulltext_path)

      fulltext = Store.connect_fulltext(@config.fulltext_path)
      begin
        # Pending = a refresh started and crashed; behind = a refresh never
        # started after a landed load (the marker's blind spot — Indexer
        # note). Either way the skip must not eat the heal.
        Store::Indexer.slice_pending?(fulltext, entry.slug) ||
          Store::Indexer.slice_behind?(fulltext, @db, entry.slug)
      ensure
        fulltext.disconnect
      end
    end

    # The skip's one exception: alignment_refs = f(catalog, alignments.yml),
    # so a registry edit (a newly wired witness) materializes on the
    # witness source's next sync even when no passage byte changed — the
    # stamped registry fingerprint decides; only the alignment refs are
    # rebuilt, never the slice. Announced when it fires.
    def refresh_alignment_registry(entry, progress)
      return unless File.exist?(@config.fulltext_path)

      fulltext = Store.connect_fulltext(@config.fulltext_path)
      rows = Store::Indexer.refresh_alignment_registry!(
        catalog: @db, fulltext: fulltext, slug: entry.slug,
        alignments: AlignmentRegistry.load(@config.alignments_path)
      )
      progress&.stage("alignment refs: #{entry.slug} — registry changed, rebuilt (#{rows} refs)") if rows
    ensure
      fulltext&.disconnect
    end

    # The sync's inline index step heals itself ONCE (the dead-index-step
    # rule — Ops::LongRuns::LoadRun's heal note): a step that raises
    # (an engine error, a Nabu::Error) is announced as a heal and re-run
    # over the slice it left — pending once its destructive writes began,
    # so the retry is the exact heal; the load's delta is not reused (it
    # no longer describes what the index lacks). A second failure ends
    # the sync failed, its message naming the one command that heals,
    # with no flags. A process KILLED by the index watcher cannot retry
    # in-process; the watcher's hygiene line names the same command, and
    # a detached load (LoadRun) runs it itself.
    # A held shadow (ShadowHeld) is no failure: it passes through, never
    # retried as a heal.
    def inline_reindex!(entry, adapter, progress, delta: nil, reflexes_changed: false, gate: nil)
      reindex!(entry, adapter, progress, delta: delta, reflexes_changed: reflexes_changed, shadow_gate: gate)
    rescue Store::Indexer::ShadowHeld
      raise
    rescue Nabu::Error, Sequel::Error => e
      progress&.stage("index heal: #{entry.slug} — the index step failed (#{e.message.lines.first&.chomp}); " \
                      "retrying it once as a heal over the slice it left")
      begin
        reindex!(entry, adapter, progress, reflexes_changed: reflexes_changed, shadow_gate: gate)
      rescue Store::Indexer::ShadowHeld
        raise
      rescue Nabu::Error, Sequel::Error => again
        raise IndexStepFailed, "#{again.message.lines.first&.chomp} — the index step failed again after one " \
                               "heal retry; heal with: #{IndexWatcher.heal_command(entry.slug)}"
      end
    end

    # Incrementally refresh THIS source's slice of the fulltext index from
    # the (now-updated) catalog (Store::Indexer.refresh_source!: per-source
    # FTS/lemma/trigram delete + re-insert; alignment only when the source
    # holds a registry witness; reflex closure only when its lemma rows or —
    # for a dictionary sync — the crosswalk changed). Opens its own
    # short-lived connection to config.fulltext_path so callers need not
    # thread a handle through. Returns the source's live passage count.
    # The ONE writer open behind both a sync's inline index step and
    # `nabu index refresh` (which rides index_entry here) — so the
    # index-writer cache profile threads through this single site.
    # +diff+ (default on): with no usable delta — none handed in, or the
    # load's delta overflowed its cap — the refresh works the sidecar diff
    # instead of rewriting the whole slice (Indexer.sidecar_delta); off
    # only for an explicit --whole-slice refresh.
    # +shadow_gate+: Store::Indexer's shadow gate (the sync's #shadow_gate;
    # nil — `index refresh` — lets the shadow run as decided).
    def reindex!(entry, adapter, progress = nil, delta: nil, diff: true, reflexes_changed: false, shadow_gate: nil)
      require "fileutils"
      FileUtils.mkdir_p(File.dirname(@config.fulltext_path))
      fulltext = Store.connect_fulltext(@config.fulltext_path, writer_profile: :index)
      # The first-ever-index fallback (refresh_source! runs the FULL
      # Indexer.rebuild! when the file lacks the incremental tables) indexes
      # every source, so every aggregates row is stamped — read BEFORE the
      # refresh creates the tables.
      full_build = !Store::Indexer.incremental_ready?(fulltext)
      members = Store::Indexer.refresh_source!(catalog: @db, fulltext: fulltext, slug: entry.slug,
                                               delta: delta, diff: diff,
                                               reflexes_changed: reflexes_changed ||
                                                                 adapter.class.content_kind == :dictionary,
                                               progress: progress, shadow_gate: shadow_gate,
                                               **refresh_options)
      # Migration 054: the O(1) accounting row records the finished slice
      # (the refresh's return IS its live membership) and clears fts_behind.
      if full_build
        Store::SourceAggregates.index_rebuilt!(@db)
      else
        Store::SourceAggregates.index_refreshed!(@db, slug: entry.slug, members: members)
      end
      members
    ensure
      fulltext&.disconnect
    end

    # The sync's shadow gate (Store::Indexer::ShadowHeld note): allowed,
    # the shadow's price prints before it starts and the step runs;
    # otherwise the step holds at its decision.
    def shadow_gate(allow, progress)
      lambda do |slug:, decision:, rows:|
        return :hold unless allow
        return :hold unless shadow_space?(slug, decision, progress)

        held = held_price(slug, decision, rows)
        progress&.stage("index slice: #{slug} — #{held.what} ahead: #{held.price_words}; running")
        :run
      end
    end

    def held_index(error) = held_price(error.slug, error.decision, error.rows)

    # The shadow's space preflight (Ops::SpaceForecast): a whole-index
    # shadow the disk cannot hold is held at its decision like an
    # unallowed one — a full disk mid-build loses the whole pass. A cjk
    # append writes no shadow.
    def shadow_space?(slug, decision, progress)
      return true if decision.path == :cjk_append

      Ops::SpaceForecast.check_shadow!(fulltext_path: @config.fulltext_path)
      true
    rescue Ops::SpaceForecast::Short => e
      progress&.stage("index slice: #{slug} — #{e.message}; holding the whole-index shadow")
      false
    end

    # The shadow priced from its own ledger stage — the latest fts_shadow
    # row scaled by its rows, else the conservative floor. A cjk append
    # carries its own estimate (the gate only sees it priced past budget).
    def held_price(slug, decision, rows)
      if decision.path == :cjk_append
        price = IndexPreflight::Stage.new(scope: slug, stage: "cjk_append", seconds: decision.seconds,
                                          basis: decision.basis)
        return IndexHeld.new(slug: slug, written: decision.written, deleted: decision.deleted, rows: rows,
                             price: price, write_path: :cjk_append)
      end

      forecast = Store::Indexer::ShadowForecast.new(scope: slug, slugs: [slug], rows: rows)
      IndexHeld.new(slug: slug, written: decision.written, deleted: decision.deleted, rows: rows,
                    price: IndexPreflight.price_shadow(@ledger, forecast))
    end

    # The registry/config-derived kwargs every slice refresh takes — one
    # list behind both reindex! and the wave (index_entries).
    def refresh_options
      { alignments: AlignmentRegistry.load(@config.alignments_path),
        fuzzy_slugs: @registry.fuzzy_slugs,
        cjk_slugs: @registry.cjk_slugs,
        lemma_tiers: @registry.lemma_tiers,
        sign_list: Nabu::SignList.load_default(config: @config),
        ledger: @ledger,
        lemma_shelf: lemma_shelf,
        lemma_filter_slugs: @registry.lemma_filter_slugs,
        lemma_layers: Store::LemmaLayers.load(@config.canonical_dir) }
    end

    # A registered, index-bearing source's [entry, adapter] — the
    # explicit refresh's validation (unknown slug / index-inert grain).
    def indexable_entry(slug)
      entry = @registry[slug]
      raise ValidationError, "unknown source #{slug.inspect}" if entry.nil?

      adapter = entry.build_adapter
      if index_inert?(adapter)
        raise ValidationError, "source #{slug.inspect} is index-inert (#{adapter.class.content_kind}) — " \
                               "it holds no fulltext slice"
      end
      [entry, adapter]
    end

    # The ONE seam every adapter's fetch flows through during a sync (the only
    # call site is gated `unless parse_only`, so this is already the fetch
    # phase and nothing else). P44-i1c: take the per-source acquisition lock
    # around it so two nabu processes fetching the SAME source fail fast
    # instead of racing on canonical/<slug> and its .partial staging (the glaux
    # incident). AlreadyHeld propagates like any other fetch failure — the run
    # is recorded failed for `sync <slug>`, captured per-source by `sync --all`.
    def fetch(adapter, workdir, slug:, force:, progress:)
      # P78-r3: the fetch announces with the last sync's fetch estimate and
      # records its own wall time — the downloads themselves narrate via
      # fetch_line, but the estimate says how long the whole phase ran last.
      timed_stage(slug, "fetch", "fetch: #{slug}", progress) do
        FetchLock.hold(canonical_dir: @config.canonical_dir, slug: slug) do
          adapter.fetch(workdir, progress: progress&.method(:fetch_line), force: force)
        end
      end
    rescue SystemCallError => e
      # A file-system error inside the fetch (a held file it cannot
      # replace, a full disk) is a failed fetch like any upstream refusal:
      # the one "fetch failed" line, naming the path (Errno's message
      # carries it), and the sync's non-zero exit — never a backtrace.
      raise FetchError, "#{slug} fetch failed into #{workdir}: #{e.message}"
    end

    # Route by the adapter's declared content kind (P11-4, architecture §11):
    # passage corpora load through Store::Loader, dictionary sources through
    # Store::DictionaryLoader (P19-1: with the corpus root, so its language-
    # notes accretion can reach the local-language dossier shelf), language
    # dossier shelves through Store::LanguageDossierLoader, the owner-notes
    # shelf through Store::NoteLoader (P24-1) — same call shape, same
    # LoadReport.
    # +force+ (the sync's --force) also accepts the loaders' parse breakers
    # (passage and dictionary) — the house rule that --force overrides
    # every breaker.
    def load(source, adapter, workdir, progress, force: false)
      loader = build_loader(adapter, source, force: force)
      # P78-r3: the parse+load phase announces with its estimate (the tick
      # counter then carries the label AND — once the recorded document
      # total is known — the CLI's in-stage "~Nm left" extrapolation), and
      # records its wall time WITH the document count: the honest drift
      # denominator the next sync's estimate scales by.
      progress&.stage("parse+load: #{source.slug}",
                      eta: Nabu::Eta.for(@ledger, kind: "sync", scope: source.slug, stage: "load"))
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      report = loader.load_from(adapter, workdir: workdir, full: true,
                                         on_document: progress&.method(:load_tick))
      Store::StageTimings.record!(@ledger, kind: "sync", scope: source.slug, stage: "load",
                                           seconds: Process.clock_gettime(Process::CLOCK_MONOTONIC) - started,
                                           rows: report.added + report.updated + report.skipped,
                                           written: report.added + report.updated)
      report
    end

    # P104-4 (the multi-shelf dictionary seam): a source whose adapter declares a
    # secondary dictionary lane loads it through the DictionaryLoader
    # right after the primary load, inside the same run — announced and
    # ticked like every long pass, timed under its own ledger stage. The
    # lane is a dictionary-shaped sub-adapter (discover/parse yielding
    # DictionaryDocuments), so load_from — attic rediscovery, per-file
    # quarantine, withdrawal sweep — applies unchanged. nil for every
    # lane-less source.
    def load_dictionary_lane(entry, source, workdir, progress, force: false)
      lane = entry.adapter_class.dictionary_lane
      return nil if lane.nil?

      timed_stage(entry.slug, "dictionary_lane", "dictionary lane: #{entry.slug}", progress) do
        Store::DictionaryLoader.new(db: @db, source: source, ledger: @ledger,
                                    language_shelf_dir: @config.source_workdir(Nabu::LanguageShelf::SLUG),
                                    accept_parse_withdrawals: force)
                               .load_from(lane, workdir: workdir, full: true,
                                                on_document: progress&.method(:load_tick))
      end
    end

    # P78-r3 mechanics: announce with the ledger's last estimate for this
    # (sync, scope, stage), run, record the wall time.
    def timed_stage(scope, stage, label, progress, &)
      progress&.stage(label, eta: Nabu::Eta.for(@ledger, kind: "sync", scope: scope, stage: stage))
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      result = yield
      Store::StageTimings.record!(@ledger, kind: "sync", scope: scope, stage: stage,
                                           seconds: Process.clock_gettime(Process::CLOCK_MONOTONIC) - started)
      result
    end

    def build_loader(adapter, source, force: false)
      case adapter.class.content_kind
      when :dictionary
        Store::DictionaryLoader.new(db: @db, source: source, ledger: @ledger,
                                    language_shelf_dir: @config.source_workdir(Nabu::LanguageShelf::SLUG),
                                    accept_parse_withdrawals: force)
      when :language
        Store::LanguageDossierLoader.new(db: @db, source: source, ledger: @ledger)
      when :notes
        Store::NoteLoader.new(db: @db, source: source, ledger: @ledger)
      when :lemmas
        Store::LemmaShelfLoader.new(db: @db, source: source, ledger: @ledger)
      when :source
        Store::SourceDossierLoader.new(db: @db, source: source, ledger: @ledger)
      else
        Store::Loader.new(db: @db, source: source, ledger: @ledger, accept_parse_withdrawals: force)
      end
    end

    # Predict the withdrawal sweep and refuse if it exceeds the threshold. Runs
    # before any load, so a tripped breaker loads nothing (the canonical tree
    # was already protected by the fetch-side breaker). Attic documents are
    # discovered too, so retained corpora count as present, never withdrawn.
    def guard_withdrawal!(adapter, source, workdir, force:)
      return if force

      existing = Store::Document.where(source_id: source.id, withdrawn: false).select_map(:urn)
      return if existing.empty?

      discovered = adapter.discover_with_attic(workdir).to_set(&:id)
      would_withdraw = existing.count { |urn| !discovered.include?(urn) }
      return unless would_withdraw > WITHDRAWAL_THRESHOLD * existing.size

      raise SyncAborted.new(
        existing_count: existing.size, would_withdraw_count: would_withdraw, threshold: WITHDRAWAL_THRESHOLD
      )
    end

    # On success, stamp the sync time (and mirror the fetched sha onto the
    # source row — display-only convenience; the AUTHORITATIVE pins live in
    # the ledger, below). A --parse-only run has no fetch_report, so both the
    # sources mirror and the ledger pins are preserved untouched.
    #
    # last_ingest_identity (P50-r1, owner ruling D50-a) is recorded on EVERY
    # successful sync, parse-only included: it names the canonical tree the
    # load just derived this source's rows from — the record the `nabu data
    # build` stale-ingest guard compares against the cone's current state.
    # The DERIVATION STAMP is deliberately not touched here: sync skips the
    # rebuild-scoped corpus builders, so stamping would let `rebuild
    # --incremental` under-rebuild them (the sin). A tree with no honest
    # identity (dirty embedded git) records nil — "cannot prove", which the
    # guard refuses; refusing beats misdescribing.
    def update_source_state(source, entry, fetch_report)
      attrs = { last_sync_at: Time.now,
                last_ingest_identity: DerivationFingerprint.canonical_identity(workdir_for(entry.slug)) }
      attrs[:last_sync_sha] = fetch_report.sha if fetch_report
      source.update(attrs)
      update_pins(entry, fetch_report) if fetch_report
    end

    # Upsert one ledger pin per upstream repo, keyed (source_slug, repo_url) —
    # P7-1: pins moved out of the rebuild-dropped catalog. Multi-repo fetches
    # report per-repo shas in FetchReport#repos; single-repo sources pin their
    # one declared repo (Adapter.upstream_repo_urls, the same url the remote
    # probe ls-remotes). Only last_sync_sha is touched, so a license baseline
    # the probe recorded on the pin survives the sync. Pins for repos no
    # longer in the reported set are deleted — a stale pin must never linger
    # and read as phantom drift.
    def update_pins(entry, fetch_report)
      repos = fetch_report.repos
      repos = single_repo_pin(entry, fetch_report) if repos.nil? || repos.empty?
      return if repos.empty?

      slug = entry.slug
      # The retrieval date (ledger migration 016): ISO 8601 UTC, read back
      # as a date by citations; a pre-016 ledger has no column to write.
      dated = Store::Pin.columns.include?(:fetched_at)
      fetched = (fetch_report.fetched_at.is_a?(Time) ? fetch_report.fetched_at : Time.now).utc.iso8601
      repos.each do |repo_url, sha|
        attrs = { last_sync_sha: sha }
        attrs[:fetched_at] = fetched if dated
        row = Store::Pin.first(source_slug: slug, repo_url: repo_url)
        if row
          row.update(attrs)
        else
          Store::Pin.create(source_slug: slug, repo_url: repo_url, **attrs)
        end
      end
      Store::Pin.where(source_slug: slug).exclude(repo_url: repos.keys).delete
    end

    # The citable library state (Ops::LibraryState), recorded once the
    # sync's run row has closed — a ledger row only when the state moved.
    # Cheap by construction (per-source rows, never a passage scan).
    def record_library_state(entry)
      return if @ledger.nil?

      Ops::LibraryState.record!(catalog: @db, ledger: @ledger, trigger: "sync #{entry.slug}")
    end

    def single_repo_pin(entry, fetch_report)
      url = entry.adapter_class.upstream_repo_urls.first
      url ? { url => fetch_report.sha } : {}
    end

    def workdir_for(slug) = @config.source_workdir(slug)
  end
end
