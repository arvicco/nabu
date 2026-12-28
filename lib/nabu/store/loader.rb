# frozen_string_literal: true

require "json"
require_relative "content_hash"
require_relative "source_stats"
require_relative "source_aggregates"
require_relative "run_findings"
require_relative "passage_lengths"

module Nabu
  module Store
    # What one load did, in document-level counts (passages are an
    # implementation detail of their document). A Data value: frozen,
    # compared by content.
    #
    # +skipped_by_rule+ (P11-7) counts discovered refs the adapter's parse
    # DELIBERATELY declined as non-documents (Nabu::DocumentSkipped — e.g. an
    # ORACC catalog-only skeleton with no transcribed lines): honest catalog-
    # only skips, NOT quarantines (+errored+). Defaults to 0 so every existing
    # construction and stored count stays valid.
    # +collided+ (P39-4) counts documents REJECTED by the within-pass collision
    # seam: a urn re-encountered in the SAME load pass with DIFFERENT content
    # than the file that first minted it that pass. Deterministic keep-first
    # (never last-writer), journaled "collision" and surfaced loudly (`!N
    # collision`). Distinct from +errored+ (a parse quarantine) and from a
    # legitimate across-run revision (a urn seen for the FIRST time this pass
    # whose stored row simply changed). Defaults to 0 so every existing
    # construction and stored count stays valid.
    # +revised+ (P110-1) counts the subset of +updated+ whose PASSAGE-VISIBLE
    # state changed: content-sha revisions and restores. Metadata, license
    # and retirement reconciles stay outside it — none of them move a row in
    # or out of the live passage set the fulltext index serves. Defaults to 0
    # so every existing construction and stored count stays valid.
    # +index_delta+ (P112-1) carries the load's changed-passage id/urn sets
    # (Store::IndexDelta, frozen) so the index refresh can work the delta
    # grain; nil for constructions that never collected one (defaulted, so
    # every existing construction stays valid).
    # +parse_withdrawn+ counts the subset of +withdrawn+ that were HELD
    # documents whose file no longer yields a document (a parse quarantine,
    # a rule skip, a constraint quarantine) — distinct from +errored+, which
    # counts failing FILES whether or not anything was held. +parse_held+
    # counts such documents the parse breaker KEPT serving instead (the
    # breaker tripped; Loader::ParseBreaker): non-zero IS the tripped flag.
    # Both default to 0.
    # +findings+ (Store::RunFindings::List) names what the counts count:
    # each quarantined file with its error, each withdrawn document with
    # its reason, each within-pass collision — bounded per kind. A sync
    # records it beside its runs row (ledger run_findings). Defaults empty.
    LoadReport = Data.define(:added, :updated, :skipped, :withdrawn, :errored, :skipped_by_rule, :collided,
                             :revised, :index_delta, :parse_withdrawn, :parse_held, :findings) do
      def initialize(added:, updated:, skipped:, withdrawn:, errored:, skipped_by_rule: 0, collided: 0,
                     revised: 0, index_delta: nil, parse_withdrawn: 0, parse_held: 0,
                     findings: RunFindings::List.empty)
        super
      end

      # Did this load change the LIVE PASSAGE SET at all? False for a load
      # that only reconciled metadata/license/retirement flags (and for the
      # pure idempotent no-op) — the P109-5 lesson: such a load must never
      # trigger the whole-slice FTS delete+reinsert.
      def passages_changed? = (added + revised + withdrawn).positive?

      # The parse breaker tripped: held documents that no longer parse were
      # KEPT live, pending the operator's acceptance.
      def parse_breaker_tripped? = parse_held.positive?

      # The operator-facing lines for the withdrawals a failing parse caused
      # (empty when there were none) — sync and rebuild print them beside
      # the quarantine delta. +slug+ names the source in the accept command;
      # +noun+ names the grain the counts are in (a dictionary report counts
      # entries — Store::DictionaryLoader's entry-grain breaker).
      def parse_withdrawal_messages(slug, noun: LoadReport::DOCUMENT_NOUN)
        lines = []
        if parse_withdrawn.positive?
          lines << "withdrew #{parse_withdrawn} held #{noun} whose file no longer parses " \
                   "(quarantined or skipped by rule; #{errored} file(s) errored this run)"
        end
        if parse_breaker_tripped?
          lines << "PARSE BREAKER: #{parse_held} held #{noun} now fail to parse — this looks like a " \
                   "parser regression; their rows were KEPT (still served). If the change is intended, " \
                   "accept the withdrawals with: bin/nabu sync #{slug} --parse-only --force"
        end
        lines
      end

      # Field-wise sum (P104-4): a source with a secondary dictionary lane
      # records ONE run whose counts cover both loads — document- and
      # entry-grained fates merge here for the run row, never for the
      # per-shape reports the Outcome keeps separate.
      def +(other)
        # index_delta: nil on a merged report — the sum exists for run-row
        # counts only; the per-shape reports keep their own deltas.
        self.class.new(
          added: added + other.added, updated: updated + other.updated,
          skipped: skipped + other.skipped, withdrawn: withdrawn + other.withdrawn,
          errored: errored + other.errored, skipped_by_rule: skipped_by_rule + other.skipped_by_rule,
          collided: collided + other.collided, revised: revised + other.revised,
          parse_withdrawn: parse_withdrawn + other.parse_withdrawn, parse_held: parse_held + other.parse_held,
          findings: findings + other.findings
        )
      end
    end

    # The grains #parse_withdrawal_messages names its counts in.
    class LoadReport
      DOCUMENT_NOUN = "document(s)"
      ENTRY_NOUN = "entr(ies)"
      # A combined report (a passages source plus its dictionary lane).
      MIXED_NOUN = "document(s)/entr(ies)"
    end

    # Persists adapter output into the catalog with the idempotency /
    # revision / withdrawal semantics of architecture §3. `nabu rebuild`
    # rests on these rules:
    #
    # - Upsert on urn, for documents and passages alike. New urn → insert at
    #   revision 1 (+ provenance "loaded" at DOCUMENT grain only — P112-2:
    #   the per-passage breadcrumb was 95% of the provenance table and is
    #   retired; a passage's existence is its own witness). Same urn, same
    #   content_sha256 → skipped entirely (no writes at all, so loading a
    #   corpus twice leaves rows byte-identical). Same urn, different sha →
    #   fields updated, revision += 1, provenance "revised" journaling
    #   {old_sha, new_sha}.
    # - Within-pass collision seam (P39-4): the "different sha → revise" rule
    #   above means a legitimate ACROSS-RUN update. When TWO files in a SINGLE
    #   load pass claim one urn with different content, revising would be
    #   silent last-writer-wins (glob-order-dependent, revision inflation). So a
    #   urn re-encountered in the same pass is kept-first: identical content is
    #   an idempotent skip, different content is a COLLISION — journaled loudly
    #   and counted (LoadReport#collided), the first file's content preserved.
    # - Nothing is ever hard-deleted. A full load (full: true) asserts batch
    #   completeness: this source's documents absent from the batch are marked
    #   withdrawn (+ provenance), and so is a held document whose file now
    #   quarantines or is skipped by rule (reasons QUARANTINED /
    #   SKIPPED_BY_RULE — a full rebuild would not mint it), unless the
    #   ParseBreaker trips; partial loads never infer deletions. Within
    #   a revised document, passages missing from the new parse are withdrawn
    #   the same way. Withdrawn rows that reappear are restored (+ provenance
    #   "restored"), bumping revision only if content also changed.
    # - Retention (P5-2): a document discovered from the attic (its canonical
    #   file was scrapped upstream; Adapter#discover_with_attic flags the ref
    #   retained) loads LIVE with retired_upstream=true + provenance "retired"
    #   (params carry the upstream sha it vanished at when the attic manifest
    #   knows it; otherwise the event is journaled without params). Retired ≠
    #   withdrawn: the urn is present, so the withdrawal sweep never touches
    #   it and its passages index/search/export normally. A retired urn later
    #   discovered live again flips back (+ provenance "unretired"), and its
    #   now-stale attic duplicate is journaled "superseded" — once, not per
    #   load (steady state stays silent, like re-withdrawals).
    # - One transaction per document: a quarantined or constraint-violating
    #   document never rolls back its batch siblings. The withdrawal sweep
    #   runs in its own transaction at the end.
    #
    # Documents are looked up scoped to this loader's source: one source's
    # load can never mutate (or withdraw) another source's rows; a cross-source
    # urn collision surfaces as a unique-constraint error on that document.
    #
    # == The durable revisions ledger (P7-1)
    #
    # The provenance journal above lives in the CATALOG and therefore resets
    # with it on rebuild — it is derived-run journaling, honest but ephemeral.
    # Content TRANSITIONS of existing rows (revised, withdrawn, restored,
    # retired, unretired) are additionally journaled urn-keyed into the history
    # ledger's revisions table (Store::Ledger), which rebuild never drops.
    # Fresh INSERTS write nothing durable on purpose: a rebuild replays the
    # whole corpus as inserts into an empty catalog, so insert-path journaling
    # would spam the ledger with 60k "loaded"/"retired" rows per rebuild; the
    # transitions that matter were journaled by the sync that first saw them.
    # One extra insert per transition is loader-hot-path cheap. +ledger+ may be
    # nil (no durable journal — tests without one); every production caller
    # (SyncRunner, Rebuild) passes the open ledger.
    class Loader
      TOOL = "nabu-loader"

      # P93-2: the two withdrawal reasons the loader can mint —
      # the full-load completeness sweep (document grain: the urn vanished
      # from upstream's output) and revision pruning (passage grain: the
      # document was revised and the passage vanished from the new parse).
      # A third kind of "gone" — upstream deletion retained by the GitFetch
      # attic — never withdraws at all: those docs load LIVE flagged
      # retired_upstream (architecture §8).
      UPSTREAM_GONE = "upstream-gone"
      REVISION_PRUNED = "revision-pruned"
      # Two more document-grain reasons for a held (live) document whose file
      # is still present upstream but no longer yields a document: its parse
      # raises Nabu::ParseError (or its write hits a constraint) —
      # QUARANTINED — or the adapter now declines it by rule
      # (Nabu::DocumentSkipped) — SKIPPED_BY_RULE. A fresh full rebuild
      # never mints such a document, so a full load takes it out of the live
      # set too: incremental ≡ full (architecture §3, §8). Withdrawn, never
      # deleted: the first load that yields it again restores it.
      QUARANTINED = "quarantined"
      SKIPPED_BY_RULE = "skipped-by-rule"

      # The parse breaker: the loud stop that replaces the old quarantine
      # shield. A parser (or skip-rule) regression would otherwise withdraw
      # a mass of held texts on one sync — the failure mode the shield once
      # guarded silently. When one full load's NEWLY failing held documents
      # exceed #limit, the loader withdraws NONE of them, keeps serving
      # them, and says so (LoadReport#parse_held / #parse_breaker_tripped?);
      # the operator accepts with `sync <slug> --parse-only --force`. Until
      # then the catalog deliberately differs from a full rebuild (which
      # would hold none of them) — the one sanctioned exception to
      # incremental ≡ full, and a loud one. A fresh full rebuild holds no
      # rows, so the breaker is inert there by construction.
      #
      # The limit follows the mass-deletion breaker's philosophy (a share of
      # the source, Adapter::MASS_DELETION_THRESHOLD = 20%) with two bounds:
      # - +floor+ 10: a share alone would trip a 4-document source on one
      #   genuinely broken upstream file. Up to ten newly failing documents
      #   is the scale of ordinary upstream churn; past it, it is a pattern.
      # - +cap+ 50: a share alone lets a regression of a hundred-odd texts
      #   through on a source of tens of thousands (1% — far under 20%),
      #   which is exactly the incident class the shield was minted for.
      #   Fifty held texts newly unparseable in ONE load is a stop at any
      #   source size.
      # So limit = min(cap, max(floor, share × held)), and the breaker trips
      # when the newly failing count is STRICTLY above it.
      ParseBreaker = Data.define(:floor, :share, :cap) do
        def limit(held) = (share * held).clamp(floor, cap)

        def trips?(failing, held:) = failing > limit(held)
      end
      PARSE_BREAKER = ParseBreaker.new(floor: 10, share: Nabu::Adapter::MASS_DELETION_THRESHOLD, cap: 50)

      # What a document withdrawal needs of its row, in #withdraw_document's
      # positional order.
      WITHDRAWAL_COLUMNS = %i[id urn content_sha256 language license_override retired_upstream].freeze

      # The outcomes that move a row in or out of the live passage set the
      # fulltext index serves — LoadReport#passages_changed?'s grain (the
      # sweep's withdrawals mark in #sweep_withdrawn).
      INDEX_VISIBLE_OUTCOMES = %i[added updated_content].freeze

      # The row-aware batch cap (P37-7): in tx_batch mode a batch also flushes
      # once its buffered documents carry this many PASSAGES, so the grain is
      # bounded in rows, not just documents. Why: the P36-2 doc-count grain
      # let mega-document sources (kanripo/cbeta/diorisis/ud — thousands of
      # passages per document) pile hundreds of MBs into ONE transaction, and
      # the per-document savepoints' statement journal — held in RAM under the
      # rebuild pragmas' temp_store=MEMORY — grows with the whole transaction
      # (measured ×1.8 at fixture scale, ×1.6–3.4 live: the mega-source load
      # regression). 10k rows keeps a transaction's dirty set tens-of-MBs; the
      # extra commits are near-free under the rebuild profile's
      # synchronous=OFF, and many-docs-few-passages sources still batch by
      # document count exactly as before.
      TX_BATCH_ROWS = 10_000

      # The bulk passage write: a document's new passages land as multi-row
      # INSERT ... RETURNING statements rather than one model create per
      # row (measured ~10x on a 20k-row batch). Each statement carries at
      # most INSERT_SLICE_ROWS rows (Sequel's own SQLite import slice) and,
      # once a slice's text passes INSERT_SLICE_BYTES, closes early — so a
      # source of book-sized passages never builds one giant statement.
      INSERT_SLICE_ROWS = 500
      INSERT_SLICE_BYTES = 4 * 1024 * 1024

      # The passage columns the bulk insert writes, in VALUES order.
      # The hash lands in content_sha_raw as 32 raw bytes (ContentHash.stored,
      # migration 056); content_sha256 is the virtual hex read seam.
      PASSAGE_COLUMNS = %i[document_id urn sequence language text text_normalized annotations_json
                           content_sha_raw revision withdrawn].freeze

      # The stored text_normalized sentinels (#stored_normalized; the read
      # seam is passages.text_search, migrations 037 + 055): "" = the
      # search form IS text; "\u0001" = it is SQLite's lower(text).
      EMPTY_SENTINEL = ""
      LOWER_SENTINEL = "\u0001"

      # What revising a document needs to know about its existing passages
      # — text and annotations stay on disk (a mega-document's text would
      # otherwise be read back wholesale just to be compared by sha).
      EXISTING_PASSAGE_COLUMNS = %i[id urn sequence content_sha256 revision withdrawn].freeze

      # db: the Sequel database (Store.setup! already applied);
      # source: the Store::Source row this load belongs to;
      # ledger: the history ledger db (Ledger.setup! applied) or nil.
      # profile: a Nabu::RebuildProfile (P36-0) or nil — when present, the
      #   parse call and the per-document insert transaction each fold their
      #   wall time into the source's :parse / :insert component buckets. nil on
      #   the sync path, so only `nabu rebuild` pays the (per-document) sampling.
      # tx_batch: nil (default, the sync path) keeps ONE top-level transaction
      #   per document. An Integer (rebuild only) batches up to that many parsed
      #   documents into a SINGLE transaction, each under a per-document
      #   SAVEPOINT — so a constraint-violating document still rolls back only
      #   itself while the batch's siblings commit together (P36-2). Collapsing
      #   ~N per-document commits into N/batch is the bulk-load win; the fixed
      #   batch (rather than one transaction for a whole mega-source) bounds the
      #   uncommitted WAL frames a 353k-document source would otherwise pile up.
      # tx_batch_rows (P37-7, batch mode only): the companion PASSAGE-row cap —
      #   a batch flushes when either bound fills, so mega-document sources
      #   cannot turn the document grain into a multi-GB transaction (see
      #   TX_BATCH_ROWS for the measured why).
      # index_delta_cap (P112-1): entries past which the load's IndexDelta
      # overflows to the slice-rewrite fallback (tests shrink it; production
      # keeps IndexDelta::CAP).
      # parse_workers: 1 (default) parses in-process — the serial path,
      #   unchanged. More forks that many Nabu::ParsePool workers for
      #   #load_from: adapter parses run in the children while this process
      #   stays the single writer, consuming documents in parse order (see
      #   #load_from_pool). Rebuild passes it for adapters that declare
      #   parallel_parse?.
      # parse_breaker: the ParseBreaker limits (tests shrink them; production
      #   keeps PARSE_BREAKER).
      # accept_parse_withdrawals: true overrides the parse breaker — every
      #   newly failing held document is withdrawn whatever the count (the
      #   sync path passes its --force).
      def initialize(db:, source:, ledger: nil, profile: nil, tx_batch: nil, tx_batch_rows: TX_BATCH_ROWS,
                     index_delta_cap: IndexDelta::CAP, parse_workers: 1, parse_breaker: PARSE_BREAKER,
                     accept_parse_withdrawals: false)
        @parse_breaker = parse_breaker
        @accept_parse_withdrawals = accept_parse_withdrawals
        @db = db
        @source = source
        @ledger = ledger
        @profile = profile
        @tx_batch = tx_batch
        @tx_batch_rows = tx_batch_rows
        @index_delta_cap = index_delta_cap
        @parse_workers = parse_workers
        # P42-0: the write-time census. Each document mutation applies its
        # contribution delta to source_stats INSIDE the same transaction, so
        # the read surfaces stop aggregating the corpus per invocation. nil on
        # a catalog predating migration 019 — every hook is then a no-op.
        @stats = SourceStats.maintainer(db: db, source: source)
        # Migration 054: the O(1) accounting's fts_behind flag, set inside
        # the transaction that moves an index-visible row (once per load);
        # nil on a catalog predating the table.
        @aggregates = SourceAggregates.tracker(db: db, source: source)
      end

      # Load an enumerable of Nabu::Document. Streams: only urns are retained
      # across documents (for withdrawal detection). +on_document+, when given,
      # is called after each processed document with (processed_count,
      # errored_count) — a live-progress hook, nil-safe (no behaviour change).
      def load(documents, full: true, on_document: nil)
        @rule_skipped = nil
        run(full: full, on_document: on_document) do |process, _quarantine|
          documents.each { |document| process.call(document) }
        end
      end

      # discover → parse → load straight off an adapter, attic included
      # (Adapter#discover_with_attic): retained refs load as retired
      # documents, attic duplicates of live urns are journaled "superseded".
      # Nabu::ParseError quarantines that document (journaled, counted as
      # errored) and the batch continues; any other Nabu::Error (fetch-level
      # trouble) propagates and aborts. +on_document+ ticks after every
      # processed OR quarantined document (see #load).
      def load_from(adapter, workdir:, full: true, on_document: nil)
        return load_from_pool(adapter, workdir: workdir, full: full, on_document: on_document) if @parse_workers > 1

        @rule_skipped = full ? -> { adapter.rule_skipped_urns(workdir) } : nil

        run(full: full, on_document: on_document) do |process, quarantine, skip|
          adapter.discover_with_attic(workdir, on_superseded: method(:journal_superseded)).each do |ref|
            document =
              begin
                time_parse { adapter.parse(ref) }
              rescue Nabu::DocumentSkipped => e
                skip.call(ref, e)
                next
              rescue Nabu::ParseError => e
                quarantine.call(ref, e)
                next
              end
            process.call(document, retained_params(ref))
          end
        end
      end

      private

      # The parallel twin of #load_from: the SAME sequence of process /
      # quarantine / skip / superseded calls the serial walk makes, in the
      # same order, with the parses done by forked ParsePool workers.
      # Discovery runs here first, in full, so the workers inherit the
      # adapter exactly as discovery left it; an attic duplicate's
      # "superseded" journal stays a SLOT in that sequence and is written
      # at the position the serial walk writes it (between the documents
      # around it), never at discovery time. Each parse outcome then meets
      # the serial path's own rescue discipline at its slot: ParseError
      # quarantines, DocumentSkipped skips, anything else — a worker's
      # adapter bug, a dead worker (ParseWorkerError) — aborts the load
      # right there, leaving exactly what a serial abort at that document
      # leaves. The writer-side cost (waiting on workers + un-Marshal-ing
      # their documents) is this source's :parse bucket.
      def load_from_pool(adapter, workdir:, full:, on_document:)
        @rule_skipped = full ? -> { adapter.rule_skipped_urns(workdir) } : nil
        slots = []
        adapter.discover_with_attic(workdir, on_superseded: ->(ref) { slots << [:superseded, ref] })
               .each { |ref| slots << [:parse, ref] }
        refs = slots.filter_map { |kind, ref| ref if kind == :parse }
        pool = ParsePool.new(adapter: adapter, workers: @parse_workers)
        cursor = 0
        run(full: full, on_document: on_document) do |process, quarantine, skip|
          pool.each(refs) do |result|
            cursor = journal_superseded_slots(slots, cursor) + 1
            document =
              begin
                result.value!
              rescue Nabu::DocumentSkipped => e
                skip.call(result.ref, e)
                next
              rescue Nabu::ParseError => e
                quarantine.call(result.ref, e)
                next
              end
            process.call(document, retained_params(result.ref))
          end
          journal_superseded_slots(slots, cursor)
        end
      ensure
        @profile&.add(scope: @source.slug, stage: :parse, seconds: pool.wait_seconds + pool.decode_seconds) if pool
      end

      # Journal the superseded slots from +cursor+ up to the next parse
      # slot; returns that parse slot's index (slots.size when none is left).
      def journal_superseded_slots(slots, cursor)
        while cursor < slots.size && slots[cursor].first == :superseded
          journal_superseded(slots[cursor].last)
          cursor += 1
        end
        cursor
      end

      # P36-0 stage timers: no-op (just yield) without a profile, so the sync
      # path is untouched; under `nabu rebuild` they fold the call's wall time
      # into this source's parse / insert component buckets. Per DOCUMENT, not
      # per passage — the always-on granularity the profiler budget allows.
      def time_parse(&) = @profile ? @profile.measure(scope: @source.slug, stage: :parse, &) : yield

      def time_insert(&) = @profile ? @profile.measure(scope: @source.slug, stage: :insert, &) : yield

      def run(full:, on_document: nil)
        counts = Hash.new(0)
        # P112-1: one fresh delta per load — the report describes this pass,
        # never an accumulation across a reused loader.
        @index_delta = IndexDelta.new(cap: @index_delta_cap)
        @aggregates&.reset!
        # The parse-failure settlement's inputs: urns whose file yielded no
        # document (urn => [reason, quarantine provenance or nil]) and urns
        # whose document landed this pass (a landed urn is never settled).
        @failing = {}
        @landed = Set.new
        # The names behind the counts (LoadReport#findings), bounded per kind.
        @findings = RunFindings::Collector.new
        seen_urns = Set.new
        # P39-4: urns this pass has already PERSISTED a document for (insert,
        # revise or skip). A re-encounter of one is a within-pass collision, not
        # an across-run revision — the sole discriminator between the two.
        pass_urns = Set.new
        processed = 0
        tick = lambda do
          processed += 1
          on_document&.call(processed, counts[:errored])
        end
        # P36-2 batch buffer: in tx_batch mode, parsed documents accumulate here
        # and #flush_batch persists up to tx_batch of them in one transaction
        # (each a savepoint). nil tx_batch never buffers — the sync path keeps
        # its per-document transaction exactly. #flush ticks per document AFTER
        # it lands, preserving the P2-6 "one running-count tick per document"
        # contract; quarantine/skip flush first so ticks stay in input order.
        buffer = []
        buffered_rows = 0
        flush = lambda do
          flush_batch(buffer, counts, tick, pass_urns)
          buffered_rows = 0
        end
        process = lambda do |document, retained = nil|
          # Even a document that fails to persist was present upstream, so its
          # urn still shields the existing row from the withdrawal sweep.
          seen_urns.add(document.urn)
          if @tx_batch
            buffer << [document, retained]
            buffered_rows += document.size
            flush.call if buffer.size >= @tx_batch || buffered_rows >= @tx_batch_rows
          else
            load_document(document, counts, retained, pass_urns: pass_urns)
            tick.call
          end
        end
        # A quarantined ref's document is still PRESENT upstream — only its
        # parse failed — so its urn is never swept as "upstream-gone". But a
        # fresh full rebuild would never mint it: a FULL load settles it at
        # its end (#settle_parse_failures — withdrawn as "quarantined" if
        # its row is held live, under the parse breaker). ref.id is the
        # document urn by the adapter contract (Adapter#discover_with_attic).
        quarantine = lambda do |ref, error|
          flush.call
          counts[:errored] += 1
          seen_urns.add(ref.id)
          @findings.add("quarantined", ref.id, error.message)
          note_failing(ref.id, QUARANTINED,
                       journal(event: "quarantined", params: { "ref_id" => ref.id, "error" => error.message }))
          tick.call
        end
        # A discovered ref the parser declined by rule (Nabu::DocumentSkipped):
        # counted honestly, never quarantined and never journaled per-file — the
        # steady-state catalog-only skeletons must not spam provenance every sync
        # (the 0-byte case's stance). Never "upstream-gone" either; a HELD row
        # it no longer yields settles like a quarantine, reason
        # "skipped-by-rule" (only that transition journals).
        skip = lambda do |ref, _reason|
          flush.call
          counts[:skipped_by_rule] += 1
          seen_urns.add(ref.id)
          note_failing(ref.id, SKIPPED_BY_RULE, nil)
          tick.call
        end
        yield(process, quarantine, skip)
        flush.call
        if full
          settle_parse_failures(counts)
          sweep_withdrawn(seen_urns, counts)
        end
        LoadReport.new(
          added: counts[:added], updated: counts[:updated], skipped: counts[:skipped],
          withdrawn: counts[:withdrawn], errored: counts[:errored],
          skipped_by_rule: counts[:skipped_by_rule], collided: counts[:collided],
          revised: counts[:revised], index_delta: @index_delta.freeze,
          parse_withdrawn: counts[:parse_withdrawn], parse_held: counts[:parse_held],
          findings: @findings.list
        )
      end

      # Remember a urn whose file yielded no document this pass (first
      # failure wins), with its quarantine provenance row when one was
      # journaled — the settlement annotates it with what became of the row.
      def note_failing(urn, reason, provenance)
        @failing[urn] ||= [reason, provenance]
      end

      # Persist one buffered batch (P36-2) inside a SINGLE transaction, each
      # document under a savepoint, ticking after each lands. The whole flush
      # is timed as this source's :insert (one measure, not per document — the
      # savepoint path deliberately does not re-time, so nothing double-counts).
      # A no-op when the buffer is empty; clears it either way.
      def flush_batch(buffer, counts, tick, pass_urns)
        return if buffer.empty?

        time_insert do
          @db.transaction do
            buffer.each do |document, retained|
              load_document(document, counts, retained, savepoint: true, pass_urns: pass_urns)
              tick.call
            end
          end
        end
        buffer.clear
      end

      # Persist one document in its own transaction (sync path) or, when
      # +savepoint+ (rebuild batch), in a SAVEPOINT nested in the caller's batch
      # transaction. Either way a constraint violation rolls back only this
      # document (savepoint release for the batch), is journaled, and the batch
      # moves on. Only the top-level (sync) path times itself as :insert — in a
      # batch the enclosing #flush_batch already does. +retained+ is nil for live
      # documents, or the "retired" provenance params for attic rediscoveries.
      def load_document(document, counts, retained = nil, pass_urns:, savepoint: false)
        note_oversized(document)
        txn = lambda do
          @db.transaction(savepoint: savepoint) do
            mark_index_behind(upsert_document(document, retained, pass_urns))
          end
        end
        outcome = savepoint ? txn.call : time_insert(&txn)
        # P112-1: the document landed (its transaction/savepoint committed or
        # will commit with the batch) — its staged delta entries are real.
        @index_delta.commit!
        @aggregates&.commit!
        @landed.add(document.urn)
        note_renumbered(document)
        # Both update flavors count as :updated; only the content-bearing one
        # also feeds the revised counter (see LoadReport#revised).
        if %i[updated_content updated_metadata].include?(outcome)
          counts[:updated] += 1
          counts[:revised] += 1 if outcome == :updated_content
        else
          counts[outcome] += 1
        end
      rescue Sequel::ConstraintViolation => e
        # Only constraint-shaped failures are the DOCUMENT's fault: unique
        # (a cross-source urn collision), NOT NULL, foreign key and CHECK —
        # everything a bad parse can legitimately make SQLite refuse. Every
        # other Sequel::DatabaseError (busy timeout, disk full, I/O error,
        # corruption, a read-only catalog) is the environment's, says
        # nothing about this document, and propagates to abort the load:
        # quarantining it would advance the quarantine baseline and let the
        # sync report success over a catalog it did not finish writing.
        # The rolled-back document's staged rows never happened (P112-1).
        @index_delta.discard!
        @aggregates&.discard!
        counts[:errored] += 1
        @findings&.add("quarantined", document.urn, e.message)
        # The rolled-back document left its held row (if any) at the OLD
        # revision; a fresh full rebuild would hold nothing for it, so it
        # settles like a parse quarantine.
        note_failing(document.urn, QUARANTINED,
                     journal(event: "quarantined", params: { "urn" => document.urn, "error" => e.message }))
      end

      # A passage over PassageLengths::THRESHOLD is named in the run's
      # findings ("oversized") and stored whole: the guard reports, it
      # never cuts canonical text — the remedy is the adapter reading the
      # edition's own divisions.
      def note_oversized(document)
        return unless @findings

        document.passages.each do |passage|
          characters = PassageLengths.oversized(passage) or next
          @findings.add("oversized", passage.urn,
                        "#{characters} characters in one passage (reported from #{PassageLengths::THRESHOLD}); " \
                        "stored whole")
        end
      end

      # The numbering rule's renumberings (Nabu::Document) named in the
      # run's findings: upstream's repeated id, and the id the repeat kept.
      def note_renumbered(document)
        return unless @findings

        document.renumbered_passages.each do |pair|
          @findings.add("renumbered", document.urn,
                        "upstream repeats passage id #{pair['id']}; the repeat is kept as #{pair['kept_as']}")
        end
      end

      # Migration 054: flag the source's slice behind, in the document's own
      # transaction, when its outcome is index-visible. Returns +outcome+.
      def mark_index_behind(outcome)
        @aggregates&.mark_behind! if INDEX_VISIBLE_OUTCOMES.include?(outcome)
        outcome
      end

      def upsert_document(document, retained, pass_urns)
        passage_shas, annotations = encode_passages(document.passages)
        doc_sha = ContentHash.document(document, passage_shas.values)

        row = Document.first(source_id: @source.id, urn: document.urn)

        # P39-4 within-pass collision seam. A urn ALREADY persisted this pass and
        # re-encountered is two canonical files claiming one urn: identical
        # content is a harmless duplicate (idempotent skip); DIFFERENT content is
        # a collision — keep the first file's content deterministically, reject
        # this one loudly, NEVER last-writer-wins (which the plain upsert below
        # would silently do, minting a spurious revision). A urn seen for the
        # first time this pass falls through to the normal revise/insert path, so
        # a legitimate across-run update is untouched.
        if pass_urns.include?(document.urn)
          return :skipped if row && row.content_sha256 == doc_sha

          return collide(document, row, doc_sha)
        end
        pass_urns.add(document.urn)

        return insert_document(document, passage_shas, annotations, doc_sha, retained) if row.nil?

        if row.content_sha256 == doc_sha
          # Unchanged content: no revision bump, no passage work — only the
          # visibility flags, the license override (metadata, P10-4) and the
          # document metadata (P17-2) may need reconciling. The need is judged
          # READ-ONLY first (P42-0) so the idempotent-skip hot path never pays
          # the stats snapshot; the reconcilers below re-check and so stay
          # individually idempotent.
          return :skipped unless reconcile_needed?(row, document, retained)

          # A restore moves the row back into the live passage set, so it is
          # content-bearing for the index even though the sha is unchanged;
          # the pure reconciles are not (P110-1).
          restored = row.withdrawn
          tracking_stats(row) do
            restore(row) if row.withdrawn
            reconcile_license_override?(row, document)
            reconcile_metadata?(row, document)
            reconcile_retirement?(row, retained)
          end
          restored ? :updated_content : :updated_metadata
        else
          tracking_stats(row) { revise_document(row, document, passage_shas, annotations, doc_sha, retained) }
          :updated_content
        end
      end

      # Each passage's annotations serialized to canonical JSON ONCE, the
      # same string feeding both its content sha and its stored column.
      # Returns [urn => sha, urn => annotations_json]; keyed exactly as the
      # sha map always was (a duplicate urn keeps its last occurrence), so
      # the document sha is unchanged byte for byte.
      def encode_passages(passages)
        shas = {}
        annotations = {}
        passages.each do |passage|
          json = ContentHash.canonical_json(passage.annotations)
          shas[passage.urn] = ContentHash.passage(passage, annotations_json: json)
          annotations[passage.urn] = json
        end
        [shas, annotations]
      end

      # Read-only twin of the same-content reconcile block: does anything
      # about this row disagree with what the adapter just emitted?
      def reconcile_needed?(row, document, retained)
        row.withdrawn ||
          row.license_override != document.license_override ||
          row.metadata_json != ContentHash.canonical_json(document.metadata) ||
          row.retired_upstream != !retained.nil?
      end

      # P42-0: snapshot the row's stats contribution around a mutation and
      # apply the delta (same transaction). Pass-through without stats.
      def tracking_stats(row, &)
        @stats ? @stats.around(row, &) : yield
      end

      # P39-4: journal a within-pass collision loudly and keep the first writer.
      # The stored row (which the first file wrote this pass, or a pre-existing
      # row it matched) is LEFT UNTOUCHED; only a provenance breadcrumb is
      # written, naming both shas so the rejected duplicate is auditable. Catalog
      # provenance, not the durable ledger — like a quarantine, it is a
      # rebuild-visible event, not a content transition of a served row.
      def collide(document, row, rejected_sha)
        @findings&.add("collided", document.urn, "a second file claimed this urn with different content; " \
                                                 "the first was kept")
        journal(
          event: "collision", document_id: row&.id,
          params: { "urn" => document.urn, "kept_sha" => row&.content_sha256, "rejected_sha" => rejected_sha }
        )
        :collided
      end

      # Same-content path: bring documents.license_override into line with what
      # the adapter now declares (P10-4). A pure metadata update — no revision
      # bump, content_sha256 untouched — so a license relabel (or an override
      # removed upstream, reverting to NULL) never fakes a content change.
      # Returns whether it changed anything.
      def reconcile_license_override?(row, document)
        return false if row.license_override == document.license_override

        row.update(license_override: document.license_override)
        true
      end

      # Same-content path, P17-2: bring documents.metadata_json into line with
      # the adapter-emitted Document#metadata. Like the license override it is
      # METADATA, never content — no revision bump, content_sha256 untouched —
      # so a persons/crosswalk refresh (a corrected pers CSV) never fakes a
      # content revision. Returns whether it changed anything.
      def reconcile_metadata?(row, document)
        json = ContentHash.canonical_json(document.metadata)
        return false if row.metadata_json == json

        row.update(metadata_json: json)
        true
      end

      def insert_document(document, passage_shas, annotations, doc_sha, retained)
        row = Document.create(
          source_id: @source.id, urn: document.urn, title: document.title,
          language: document.language, canonical_path: document.canonical_path,
          license_override: document.license_override,
          metadata_json: ContentHash.canonical_json(document.metadata),
          content_sha256: doc_sha, revision: 1, withdrawn: false, retired_upstream: !retained.nil?
        )
        journal(event: "loaded", document_id: row.id)
        # durable: false — an insert is not a transition (see class comment).
        journal_retirement_flip(row, false, retained, durable: false)
        insert_passages(row.id, document.passages, passage_shas, annotations)
        # P42-0: the insert contribution comes from the in-memory document —
        # no extra query on the rebuild's bulk-insert path.
        @stats&.added(document, retained: retained)
        :added
      end

      def revise_document(row, document, passage_shas, annotations, doc_sha, retained)
        old_sha = row.content_sha256
        was_withdrawn = row.withdrawn
        was_retired = row.retired_upstream
        row.update(
          title: document.title, language: document.language, canonical_path: document.canonical_path,
          license_override: document.license_override,
          metadata_json: ContentHash.canonical_json(document.metadata),
          content_sha256: doc_sha, revision: row.revision + 1, withdrawn: false,
          retired_upstream: !retained.nil?
        )
        journal(event: "revised", document_id: row.id, params: { "old_sha" => old_sha, "new_sha" => doc_sha })
        durable(event: "revised", urn: row.urn, old_sha: old_sha, new_sha: doc_sha)
        if was_withdrawn
          journal(event: "restored", document_id: row.id)
          durable(event: "restored", urn: row.urn, new_sha: doc_sha)
        end
        journal_retirement_flip(row, was_retired, retained)
        upsert_passages(row, document, passage_shas, annotations)
        # P112-1: a revision arriving over a WITHDRAWN document is a re-entry
        # — its unchanged passages (untouched above) also return to the live
        # set. Staged after the upserts so the passage states are final.
        stage_document_reentry(row.id) if was_withdrawn
      end

      # -- retention (P5-2) ----------------------------------------------------

      # The "retired" provenance params for an attic ref, or nil for a live
      # one. The upstream sha the file vanished at rides in the ref metadata
      # when the fetch layer's attic manifest recorded it (GitFetch); without
      # it the retirement is journaled without params — a documented decision:
      # the loader stays fetch-independent, so rebuilds replay identically.
      def retained_params(ref)
        return nil unless ref.metadata[Nabu::Adapter::RETAINED_KEY]

        sha = ref.metadata[Nabu::Adapter::RETIRED_SHA_KEY]
        sha ? { "upstream_sha" => sha } : {}
      end

      # Same-content path: flip retired_upstream when where-we-found-it
      # (attic vs live) disagrees with the row. Returns whether it changed.
      def reconcile_retirement?(row, retained)
        return false if row.retired_upstream == !retained.nil?

        was_retired = row.retired_upstream
        row.update(retired_upstream: !retained.nil?)
        journal_retirement_flip(row, was_retired, retained)
        true
      end

      def journal_retirement_flip(row, was_retired, retained, durable: true)
        return if was_retired == !retained.nil?

        if retained
          journal(event: "retired", document_id: row.id, params: retained.empty? ? nil : retained)
          durable(event: "retired", urn: row.urn) if durable
        else
          journal(event: "unretired", document_id: row.id)
          durable(event: "unretired", urn: row.urn) if durable
        end
      end

      # An attic duplicate of a urn that is also live (Adapter's live-wins
      # dedup): journal it once so restructures are visible, then stay silent
      # — a steady live+attic pair must not grow provenance every sync.
      def journal_superseded(ref)
        row = Document.first(source_id: @source.id, urn: ref.id)
        params = { "ref_id" => ref.id, "attic_path" => ref.path }
        return if row && already_superseded?(row.id, params)

        journal(event: "superseded", document_id: row&.id, params: params)
      end

      def already_superseded?(document_id, params)
        !Provenance.where(document_id: document_id, event: "superseded",
                          params_json: JSON.generate(params)).empty?
      end

      def upsert_passages(doc_row, document, passage_shas, annotations)
        existing = Passage.where(document_id: doc_row.id).select(*EXISTING_PASSAGE_COLUMNS).all
                          .to_h { |passage| [passage.urn, passage] }
        withdraw_vanished_passages(existing, document)
        park_resequenced_passages(existing, document)

        document.passages.each do |passage|
          upsert_passage(doc_row, passage, existing[passage.urn],
                         passage_shas.fetch(passage.urn), annotations.fetch(passage.urn))
        end
      end

      # A revision's new passages insert one at a time, in parse order, so
      # the index delta stages exactly as it always did (the revision path
      # is not the bulk path — a fresh document's passages are).
      def upsert_passage(doc_row, passage, row, sha, annotations_json)
        if row.nil?
          return insert_passages(doc_row.id, [passage], { passage.urn => sha }, { passage.urn => annotations_json })
        end

        if row.content_sha256 == sha
          restore(row) if row.withdrawn # identical content: restore only
        else
          revise_passage(row, passage, sha, annotations_json)
        end
      end

      def revise_passage(row, passage, sha, annotations_json)
        old_sha = row.content_sha256
        was_withdrawn = row.withdrawn
        @index_delta.stage_upsert(row.id, row.urn)
        # A dataset update, not row.update: model typecasting would turn the
        # stored blob into a text string (the raw column is declared String).
        row.this.update(
          sequence: passage.sequence, language: passage.language,
          text: passage.text, text_normalized: stored_normalized(passage),
          annotations_json: annotations_json,
          content_sha_raw: ContentHash.stored(sha), revision: row.revision + 1, withdrawn: false
        )
        journal(event: "revised", passage_id: row.id, params: { "old_sha" => old_sha, "new_sha" => sha })
        durable(event: "revised", urn: row.urn, old_sha: old_sha, new_sha: sha)
        return unless was_withdrawn

        journal(event: "restored", passage_id: row.id)
        durable(event: "restored", urn: row.urn, new_sha: sha)
      end

      # Passages whose urns vanished from the new parse: withdraw (journaled;
      # already-withdrawn rows stay silent). If a vanished row still occupies
      # a (document_id, sequence) slot the new layout needs, park it at a
      # unique negative sequence so upserts can't collide with a ghost.
      # Membership is Set-probed: a mega-document revision would otherwise
      # compare every existing row against every parsed passage.
      def withdraw_vanished_passages(existing, document)
        live_urns = document.passages.to_set(&:urn)
        occupied = document.passages.to_set(&:sequence)
        existing.each_value do |row|
          next if live_urns.include?(row.urn)

          updates = {}
          updates[:sequence] = -row.id if occupied.include?(row.sequence)
          if row.withdrawn
            row.update(updates) unless updates.empty?
          else
            @index_delta.stage_remove(row.id, row.urn)
            row.update(updates.merge(withdrawn: true))
            journal(event: "withdrawn", passage_id: row.id, params: { "reason" => REVISION_PRUNED })
            durable(event: "withdrawn", urn: row.urn, old_sha: row.content_sha256,
                    reason: REVISION_PRUNED)
          end
        end
      end

      # Surviving passages that are moving to a different sequence get parked
      # at a unique negative sequence first, so reorders (e.g. two passages
      # swapping places) can't trip the (document_id, sequence) unique index
      # mid-update. Their real sequence lands with the content update.
      def park_resequenced_passages(existing, document)
        document.passages.each do |passage|
          row = existing[passage.urn]
          row.update(sequence: -row.id) if row && row.sequence != passage.sequence
        end
      end

      # Persist passages in parse order through multi-row INSERT ...
      # RETURNING (INSERT_SLICE_ROWS / INSERT_SLICE_BYTES per statement):
      # the model layer adds nothing here (no hooks, no validations), and a
      # failed statement raises inside the document's transaction or
      # savepoint exactly as a single-row create did. SQLite assigns rowids
      # in VALUES order, so ids match what one-at-a-time inserts minted; the
      # RETURNING rows are matched back by urn (their order is unspecified).
      def insert_passages(document_id, passages, passage_shas, annotations)
        each_insert_slice(passages) do |slice|
          values = slice.map do |passage|
            [document_id, passage.urn, passage.sequence, passage.language, passage.text,
             stored_normalized(passage), annotations.fetch(passage.urn),
             ContentHash.stored(passage_shas.fetch(passage.urn)), 1, false]
          end
          ids = insert_returning_ids(values)
          slice.each { |passage| @index_delta.stage_upsert(ids.fetch(passage.urn), passage.urn) }
        end
        # P112-2: no per-passage "loaded" event — at 107.8M rows the
        # constant breadcrumb was 95% of the provenance table (~11 GB with
        # its indexes) duplicating what the row's existence already says.
        # Document- and dictionary-entry-grain "loaded" stay: real lineage
        # at a few hundred thousand rows, and the witness the health
        # partial-load probe reads. Passage transitions (revised/withdrawn/
        # restored) keep journaling exactly as before.
      end

      def each_insert_slice(passages)
        slice = []
        bytes = 0
        passages.each do |passage|
          slice << passage
          bytes += passage.text.bytesize + passage.text_normalized.bytesize
          next if slice.size < INSERT_SLICE_ROWS && bytes < INSERT_SLICE_BYTES

          yield slice
          slice = []
          bytes = 0
        end
        yield slice unless slice.empty?
      end

      # urn => id for one multi-row insert.
      def insert_returning_ids(values)
        dataset = @db[:passages].returning(:id, :urn)
        dataset.multi_insert_sql(PASSAGE_COLUMNS, values).each_with_object({}) do |sql, ids|
          dataset.with_sql(sql).each { |row| ids[row[:urn]] = row[:id] }
        end
      end

      # P112-2: text_normalized measured byte-identical to text on
      # the vast majority of rows (the CJK-dominated corpus folds to
      # itself) — store the EMPTY STRING when equal ("" because the column
      # is NOT NULL on the standing table generation; same zero bytes) and
      # let every reader coalesce through the passages.text_search
      # generated column (migration 037, edge case documented there).
      # ~12–18 GB reclaimed at the next rebuild; the in-memory Passage (and
      # therefore every content sha) is untouched.
      #
      # The text_normalized diet widens it by one class: a search
      # form equal to SQLite's OWN lower(text) stores the one-byte
      # LOWER_SENTINEL, and text_search recomputes lower(text) on read
      # (migration 055). The check reproduces lower()'s semantics exactly —
      # ASCII-only, byte for byte (tr A-Z, never Ruby's Unicode downcase) —
      # because the virtual column must serve the true form bit-identically;
      # an ASCII lower preserves bytesize, so a length mismatch rejects
      # without allocating. Order matters: equal-to-text wins first ("" is
      # zero bytes, the sentinel one).
      #
      # What stays STORED, deliberately: every row whose true fold differs
      # from both text and ASCII-lower(text) — the Unicode folds (Greek
      # accents and case, Cyrillic, É, ſ, the Han variant folds… ~53% of
      # rows at the November 2026 measurement). That is the fold's real content, not
      # duplication; no sentinel can recompute it in SQL.
      def stored_normalized(passage)
        normalized = passage.text_normalized
        text = passage.text
        return EMPTY_SENTINEL if normalized == text
        return LOWER_SENTINEL if normalized.bytesize == text.bytesize && normalized == text.tr("A-Z", "a-z")

        normalized
      end

      # Withdrawn row present again with unchanged content: clear the flag,
      # journal "restored", leave revision alone. Works for documents and
      # passages (the model tells us which id column to journal).
      def restore(row)
        # P93-2: a restore clears the reason with the flag — the row is no
        # longer gone, so "why it was gone" belongs to the ledger history
        # alone.
        updates = { withdrawn: false }
        updates.merge!(withdrawn_reason: nil, withdrawn_at: nil) if row.is_a?(Document)
        row.update(updates)
        if row.is_a?(Document)
          # P112-1: the whole document re-enters the live set — every one of
          # its live passages left the index at withdrawal and must return,
          # byte-identical or not.
          stage_document_reentry(row.id)
        else
          @index_delta.stage_upsert(row.id, row.urn)
        end
        id_column = row.is_a?(Document) ? :document_id : :passage_id
        journal(event: "restored", id_column => row.id)
        durable(event: "restored", urn: row.urn, new_sha: row.content_sha256)
      end

      # Stage every live passage of a document moving back into the live set
      # (restore, or a revision arriving over a withdrawn row): their index
      # rows were removed with the document, so the unchanged-sibling rule
      # yields to re-entry (P112-1). Individually-withdrawn passages stay out.
      def stage_document_reentry(document_id)
        Passage.where(document_id: document_id, withdrawn: false)
               .select_map(%i[id urn])
               .each { |id, urn| @index_delta.stage_upsert(id, urn) }
      end

      # Full loads assert completeness: this source's active documents whose
      # urns the batch never produced are withdrawn (never hard-deleted), in
      # one final transaction of their own.
      def sweep_withdrawn(seen_urns, counts)
        rule_skipped = @rule_skipped&.call.to_a.to_set
        @db.transaction do
          live_documents.select_map(WITHDRAWAL_COLUMNS).each do |document|
            next if seen_urns.include?(document[1])

            # P93-2: the sweep is the "upstream-gone" reason — the
            # urn vanished from a FULL load's output — unless the adapter
            # names the urn as declined at discovery by rule (its file is
            # still there: Adapter#rule_skipped_urns).
            reason = rule_skipped.include?(document[1]) ? SKIPPED_BY_RULE : UPSTREAM_GONE
            withdraw_document(*document, reason: reason, counts: counts)
          end
          reword_rule_skipped(rule_skipped)
        end
        @aggregates&.commit!
      end

      # An "upstream-gone" withdrawal of a document the adapter now names as
      # declined by rule was never upstream-gone: its reason is re-worded
      # (the row and its journal; the durable ledger keeps the withdrawal
      # event as minted — its event vocabulary is closed), the withdrawal
      # itself untouched.
      def reword_rule_skipped(rule_skipped)
        return if rule_skipped.empty?

        Document.where(source_id: @source.id, withdrawn: true, withdrawn_reason: UPSTREAM_GONE,
                       urn: rule_skipped.to_a).select_map(:id).each do |id|
          Document.where(id: id).update(withdrawn_reason: SKIPPED_BY_RULE)
          journal(event: "withdrawal-reworded", document_id: id,
                  params: { "from" => UPSTREAM_GONE, "to" => SKIPPED_BY_RULE })
        end
      end

      # A full load's end: the held (live) documents whose file yielded no
      # document this pass are NEWLY failing — a never-loaded or
      # long-failing one has no live row and needs nothing. Below the parse
      # breaker's limit (or with the operator's acceptance) each is
      # withdrawn under its reason; above it NONE is, they stay served, and
      # the report carries the count (parse_held). Either way a quarantine's
      # provenance row records the fate ("withdrawn" / "kept"). One
      # transaction, like the sweep.
      def settle_parse_failures(counts)
        failing = @failing.except(*@landed)
        return if failing.empty?

        @db.transaction do
          held = live_documents.where(urn: failing.keys).order(:id).select_map(WITHDRAWAL_COLUMNS)
          next if held.empty?

          if !@accept_parse_withdrawals && @parse_breaker.trips?(held.size, held: live_documents.count)
            counts[:parse_held] += held.size
            held.each { |row| annotate_failure(failing.fetch(row[1]).last, "kept" => "parse-breaker") }
          else
            held.each do |row|
              reason, provenance = failing.fetch(row[1])
              withdraw_document(*row, reason: reason, counts: counts)
              counts[:parse_withdrawn] += 1
              annotate_failure(provenance, "withdrawn" => true)
            end
          end
        end
        @aggregates&.commit!
      end

      def annotate_failure(provenance, fate)
        provenance&.update(params_json: JSON.generate(JSON.parse(provenance.params_json).merge(fate)))
      end

      def live_documents = Document.where(source_id: @source.id, withdrawn: false)

      # Withdraw one live document (inside the caller's transaction): the
      # reason is stamped on the row (queryable projection) and the durable
      # event (the record that survives rebuild).
      def withdraw_document(id, urn, sha, language, license_override, retired, reason:, counts:)
        Document.where(id: id).update(withdrawn: true, withdrawn_reason: reason, withdrawn_at: Time.now)
        # P112-1: the document's live passages leave the live set with it
        # (their own flags stay false — the document flag hides them).
        # Direct, not staged: the withdrawal is its own transaction, and a
        # failure here aborts the load before any report escapes.
        Passage.where(document_id: id, withdrawn: false)
               .select_map(%i[id urn])
               .each { |pid, purn| @index_delta.remove(pid, purn) }
        journal(event: "withdrawn", document_id: id, params: { "reason" => reason })
        durable(event: "withdrawn", urn: urn, old_sha: sha, reason: reason)
        @findings&.add("withdrawn", urn, reason)
        # P42-0: the withdrawn doc's live contribution leaves the stats.
        @stats&.swept(id: id, language: language, license_override: license_override, retired: retired)
        @aggregates&.mark_behind!
        counts[:withdrawn] += 1
      end

      def journal(event:, document_id: nil, passage_id: nil, params: nil)
        Provenance.create(
          event: event, document_id: document_id, passage_id: passage_id,
          tool: TOOL, tool_version: Nabu::VERSION,
          params_json: params && JSON.generate(params),
          at: Time.now
        )
      end

      # One urn-keyed row in the history ledger's revisions table (see class
      # comment). No-op without a ledger.
      def durable(event:, urn:, old_sha: nil, new_sha: nil, reason: nil)
        return unless @ledger

        Revision.create(urn: urn, event: event, old_sha: old_sha, new_sha: new_sha,
                        reason: reason, at: Time.now)
      end
    end
  end
end
