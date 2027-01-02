# frozen_string_literal: true

module Nabu
  # Per-source / per-stage wall-time capture for `nabu rebuild` (P36-0, the
  # profiler that must precede any optimization — dev-loop §6b, "numbers before
  # optimization"). It holds monotonic-clock deltas in memory for the length of
  # one rebuild; NOT derived data — since P78-r1 the run-end facts are appended
  # to the history ledger's stage_timings (Store::StageTimings, the ETA record),
  # which is operational history outside db/, so rebuild-safety still holds by construction
  # (nothing under db/ to regenerate).
  #
  # == The two levels
  #
  # - A per-source +:load+ roll-up (measured around the whole replay) is the
  #   authoritative per-source number — it includes adapter build, the run
  #   recorder and the quarantine-baseline bookkeeping, not just parse+insert.
  #   The corpus "load" total sums these.
  # - +:parse+ / +:insert+ are COMPONENTS of a source's :load (the parse call vs
  #   the db-write transaction, sampled per document — coarse, never per
  #   passage). They are diagnostic sub-numbers: parse+insert ≲ :load for an
  #   instrumented loader, and they are never re-summed into the grand total.
  #   NOTE :parse INCLUDES text-normalization/fold: search_form (the per-
  #   language fold, e.g. the hani trad↔simp collapse for lzh/cbeta) runs at
  #   Passage construction, which happens inside the adapter's parse call.
  #   Splitting fold out would need a per-passage timer, which the always-on
  #   budget forbids (same reason fts_lemma stays one stage) — fold-cost
  #   attribution is a benchmark-harness job, not an always-on stage.
  #   A source whose loader is not instrumented (a dossier/note shelf) still
  #   carries its :load roll-up, just no parse/insert split.
  #
  # == Corpus stages
  #
  # timeline / facets (the post-load builders) and, inside the corpus-wide
  # reindex, fts_lemma / trigram / alignment / reflex. NOTE fts_lemma is ONE
  # stage on purpose: the FTS tokenize and the lemma-index build share a single
  # streaming row scan (Indexer#insert_passage_batches feeds passages_fts and
  # passage_lemmas together), so separating "tokenize seconds" from "lemma
  # seconds" would need a per-passage timer, which the always-on budget forbids.
  #
  # Every sample is one +Process.clock_gettime(CLOCK_MONOTONIC)+ pair per stage
  # boundary (per document for parse/insert), cheap enough to keep ON always.
  class RebuildProfile
    # The scope key for a corpus-wide stage (vs a source slug).
    CORPUS = :corpus

    # Stages that are components of a source's :load and so are NOT summed into
    # the grand total (they double-count against :load).
    COMPONENT_STAGES = %i[parse insert].freeze

    # Human-facing labels for the corpus stages in the table, in the order
    # a full rebuild runs them (the preflight prints its plan in this order).
    # EVERY corpus stage measured anywhere (rebuild.rb + indexer.rb) must
    # have an entry — a stage missing here silently vanishes from
    # corpus_stages, grand_total, and the P78-r1 durable timings (which is
    # exactly what happened to six stages between P58 and P77; the census
    # test in rebuild_profile_test pins the two lists together now).
    CORPUS_STAGE_LABELS = {
      code_identities: "code identities", # every source's parser-closure digest, pinned up front
      enrichments: "enrichment replay",   # the enrichment producers' layers
      place_index: "place index",         # the place_index producers' dumps
      person_index: "person index",       # the person_index producers' slices
      deferred_indexes: "deferred indexes", # the catalog's secondary indexes, built once
      honkoku_ndl_catalog: "honkoku ndl catalog", # the honkoku <- NDL catalog-record join
      timeline: "timeline",
      silver_dates: "silver dates",       # the armed silver-date projection
      silver_meter: "silver meter",       # the armed silver-meter projection
      place_apply: "place apply",         # the nabu-places registry projection
      facets: "facets",
      kind_axis: "kind axis",             # P99: the kind projection + stats
      passage_facets: "passage facets",   # the passage-grain facet projection
      entity_index: "entity index",       # the inline-entity name index
      loan_index: "loan index",           # the loans posting (loan-origin codes per passage)
      entry_facets: "entry facets",       # the dictionary-entry facet projection
      hiero_postings: "hiero postings",   # P103: the AED per-text glyph census
      sign_concordances: "sign concordances", # the OSL 00etc concordances on the sign ids
      han_keys: "han keys", # the Unihan dictionary positions and structure keys
      lect_journal: "lect journal",       # P70: the re-minted lect journal
      lect_facets: "lect facets",         # P58-4: the flattened lect axis
      dictionary_stats: "dictionary stats", # P106-1: the dictionary-group census
      derge_titles: "derge titles", # P106-5: the 84000→Derge title crosswalk
      aes_titles: "aes titles", # the AES <- AED per-text header titles
      works: "works", # the work registry: one work across its holdings
      artifact_scripts: "artifact scripts", # P61-3: the artifact-script lane
      stats: "source stats",
      fts_lemma: "fts+lemma reindex",
      trigram: "trigram",
      cjk: "cjk bigrams",                 # P93-3: the CJK substring lane
      passage_chars: "char coverage",     # P72-1: the char coverage index
      passage_signs: "sign index",        # P77-r16: the OSL sign postings
      alignment: "alignment refs",
      reflex: "reflex roots",
      clarify: "clarify lane",            # the names lane (nabu_clarify)
      translations: "translations lane",  # annotation-held translations
      glosses: "token-gloss lane",        # the token-gloss word rows
      annotations: "annotations lane",    # declared searchable annotation layers
      gloss_lines: "gloss-lines lane",    # passage-grain token-gloss lines
      meaning: "meaning lane",            # dictionary glosses + leading senses
      lemma_rollups: "lemma rollups",     # P121-2: lemma/curve/mix rollups
      century_words: "century words",     # the dated words per century (vocab --by-century)
      passage_strata: "passage strata",   # the prepared sample strata (export passages --stratum)
      century_terms: "century terms",     # the frequent terms' diachrony counted ahead (vocab --by-century)
      sign_search: "sign search",         # every sign filed by component, sense and reading (char --as)
      tier_runs: "tier runs",             # each source's runs of passage ids (search by tier)
      findspot_texts: "findspot texts",   # the distinct findspot texts of id-less documents (place card)
      source_words: "source words",       # each source's words and the copies (word commands)
      links: "links re-mine",             # P70-3b: the re-derived links instrument
      # (the lemma shelf's lanes run here, one stage each — Ops::SilverLemmaStages)
      form_tables: "form tables", # define's form tables + the lemma form index (the tail)
      analyze: "analyze", # P42-4: the bounded post-rebuild ANALYZE (catalog + index)
      lects_checkpoint: "lects wal checkpoint", # the re-minted lect journal's WAL folded back
      replay_findings: "replay findings", # what the replays quarantined, named in the ledger (the tail)
      embed_census: "embed census",       # the per-source vector coverage re-counted (the tail)
      library_state: "library state",     # the citable library state recorded (the tail)
      verify: "verify",                   # the rebuild's proof against its census (the tail)
      backup: "backup"                    # the permanent set copied to the backup volume (the tail)
    }.freeze

    # The labelled stages the caller's tail runs (Rebuild#run +tail+,
    # Ops::RebuildTail), not the rebuild itself: a bare Rebuild#run
    # records none of them.
    TAIL_STAGES = %i[form_tables replay_findings embed_census library_state verify backup].freeze

    # +on_measure+ (the machine-visible runs packet): a callable invoked
    # the moment each #measure'd stage RETURNS, with (scope, stage,
    # accumulated seconds, the block's value). The rebuild hands one in
    # that flushes the stage to the ledger at once — the profile used to
    # hold every fact until a successful run end, so a killed run (the
    # 2026-11-09 rebuild) left no timing at all. Component samples (#add)
    # never fire it: they are not stages.
    def initialize(clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }, on_measure: nil)
      @clock = clock
      @on_measure = on_measure
      @seconds = Hash.new(0.0) # [scope, stage] => accumulated wall seconds
    end

    # Time a block, accumulate its wall seconds under (scope, stage), and return
    # the block's own value (so it can wrap a builder that returns a summary).
    # A raise propagates and records nothing — a rebuild aborts on real trouble
    # and a half-run stage would be a lie.
    def measure(scope:, stage:)
      started = @clock.call
      result = yield
      add(scope: scope, stage: stage, seconds: @clock.call - started)
      @on_measure&.call(scope, stage, @seconds[[scope, stage]], result)
      result
    end

    # Fold a raw delta in (for the per-document parse/insert accumulators, which
    # time the call themselves and add the delta here).
    def add(scope:, stage:, seconds:)
      @seconds[[scope, stage]] += seconds
      self
    end

    # Seconds recorded for one (scope, stage), 0.0 if never sampled.
    def seconds(scope:, stage:) = @seconds[[scope, stage]]

    # Source slugs that recorded a :load roll-up, sorted by that roll-up desc
    # (the hotspot order — heaviest source first).
    def source_scopes
      @seconds.keys
              .select { |scope, stage| scope != CORPUS && stage == :load }
              .map { |scope, _| scope }
              .sort_by { |scope| -@seconds[[scope, :load]] }
    end

    # Corpus stages that recorded time, sorted desc.
    def corpus_stages
      CORPUS_STAGE_LABELS.keys
                         .select { |stage| @seconds.key?([CORPUS, stage]) }
                         .sort_by { |stage| -@seconds[[CORPUS, stage]] }
    end

    # Total load seconds across every source (the :load roll-ups summed).
    def load_total = source_scopes.sum { |scope| @seconds[[scope, :load]] }

    # Total for one corpus stage.
    def corpus_total(stage) = @seconds[[CORPUS, stage]]

    # The grand total: source loads + every corpus stage. Component stages
    # (parse/insert) are deliberately excluded — they are inside :load.
    def grand_total
      load_total + CORPUS_STAGE_LABELS.keys.sum { |stage| @seconds[[CORPUS, stage]] }
    end

    # Nothing measured at all (an empty rebuild) — the report suppresses itself.
    def empty? = @seconds.empty?

    # A flat, ordered list of [label, seconds, share] rows for the whole
    # rebuild, heaviest first: every source's :load, then the corpus stages.
    # +share+ is the fraction of grand_total (0.0 when the total is zero).
    def rows
      total = grand_total
      share = ->(secs) { total.zero? ? 0.0 : secs / total }
      source_rows = source_scopes.map do |scope|
        [scope, @seconds[[scope, :load]], share.call(@seconds[[scope, :load]])]
      end
      corpus_rows = corpus_stages.map do |stage|
        secs = @seconds[[CORPUS, stage]]
        [CORPUS_STAGE_LABELS[stage], secs, share.call(secs)]
      end
      (source_rows + corpus_rows).sort_by { |_, secs, _| -secs }
    end

    # The parse/insert split for a source, or nil when that loader was not
    # instrumented (no component was ever sampled for it).
    def breakdown(scope)
      parse = @seconds[[scope, :parse]]
      insert = @seconds[[scope, :insert]]
      return nil if parse.zero? && insert.zero?

      { parse: parse, insert: insert }
    end

    # The corpus-wide parse / insert / index totals — the numbers that tier the
    # P36-2 (bulk-load) vs P36-3 (parallel parse) dispatch. index_total folds
    # every corpus stage; parse/insert sum the per-source components.
    def parse_total = component_total(:parse)
    def insert_total = component_total(:insert)

    def index_total
      CORPUS_STAGE_LABELS.keys.sum { |stage| @seconds[[CORPUS, stage]] }
    end

    private

    def component_total(stage)
      @seconds.sum { |(scope, kind), secs| scope != CORPUS && kind == stage ? secs : 0.0 }
    end
  end
end
