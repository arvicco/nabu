# frozen_string_literal: true

require "digest"
require "json"
require "prism"

require_relative "normalize"
require_relative "canonical_identity_cache"
require_relative "git_identity_cache"

module Nabu
  # Per-source derivation fingerprint (P36-1): the honest identity behind
  # `rebuild --incremental`. A source may be SKIPPED by an incremental rebuild
  # only when every input that could change its derived rows is provably
  # unchanged. The inputs (the four-input rule, plus the registry posture):
  #
  # 1. canonical bytes — for git-backed trees the HEAD sha per embedded repo
  #    (plus the content of the git-excluded `.attic/`, which is canonical
  #    data git cannot vouch for); for everything else (zip/file fetches,
  #    local shelves) a sha256 over every file's bytes. A git tree with
  #    non-attic local modifications has NO honest identity: HEAD no longer
  #    names the bytes on disk, so the identity is WEAK (nil) and the source
  #    is never skipped. Over-rebuilding is safe; under-rebuilding is the sin.
  # 2. parser/pipeline code — a digest of the adapter's file closure within
  #    lib/nabu/adapters/ (constant-reference BFS, see #parser_files), the
  #    core files that closure alone reaches (#scoped_core_files), its own
  #    rows in the per-source tables (PER_SOURCE_TABLES) and the shared
  #    core the full rebuild reaches (#shared_core_files; the derivation
  #    graph, note above ROWLESS).
  # 3. fold rules — LANGUAGE-SCOPED since P39-1: a token list of
  #    lib/nabu/normalize.rb (the wiring — NFC, diacritic folds,
  #    LANGUAGE_FOLDS, search_form; global on purpose, rare changes) PLUS the
  #    generated fold-table modules (hani.rb/jpn.rb) the source's derived
  #    rows actually consult, per the declared FOLD_LANGUAGES map. A source
  #    whose language set is unknowable consults ALL modules (dirty-more).
  #    Before P39-1 a single normalize.rb digest dirtied every source; then
  #    P38's Japanese-only fold change flipped all 86 registry rows dirty and
  #    turned the owner's incremental into a full 3.5 h rebuild. File digests
  #    are chosen over hand-bumped version constants: they cannot be
  #    forgotten.
  # 4. schema — the highest migration the running code carries that can
  #    change a source's rows (BUILDER_MIGRATIONS move no stamp).
  # 5. the entry's derivation-shaping registry flags (translations, classes,
  #    lemma_tier, fuzzy_index): they change derived rows with no byte or
  #    code change, so they are part of the stamp (stored as plain JSON,
  #    self-explanatory in the db) — plus the content shas of the config/
  #    DATA files the source's parser closure reads (CONFIG_DATA_READERS),
  #    present in that JSON only for the sources that read any.
  #
  # DOCUMENTED LIMITS (over-rebuild-safe by refusal elsewhere, but honest):
  # gem upgrades (nokogiri et al.) and Ruby upgrades are not fingerprinted —
  # full rebuild remains the reference after toolchain changes.
  class DerivationFingerprint
    SEPARATOR = "\x1f"
    # Each blame component's derivation_stamps column, in blame order.
    COMPONENT_COLUMNS = { migration: :migration_level, canonical: :canonical_identity, parser: :parser_digest,
                          fold: :fold_digest, config: :config_json }.freeze

    LIB_DIR = File.expand_path(__dir__)
    ADAPTERS_DIR = File.join(LIB_DIR, "adapters")
    FOLD_RULES_PATH = File.join(LIB_DIR, "normalize.rb")

    # The generated fold-table modules (P39-1). Excluded from the shared core
    # BECAUSE they are covered here per-source — the asymmetry doctrine's one
    # sanctioned exit: a module may leave the global digest only when the
    # scoped mechanism provably covers it (test-pinned: every name below is
    # in EXCLUDED_FILES, has a path, and is consulted by >= 1 language).
    FOLD_MODULE_PATHS = {
      "hani.rb" => File.join(LIB_DIR, "hani.rb"),
      "jpn.rb" => File.join(LIB_DIR, "jpn.rb"),
      "xct.rb" => File.join(LIB_DIR, "xct.rb")
    }.freeze

    # Which fold modules a language's search_form consults (primary subtag,
    # exactly like Normalize::LANGUAGE_FOLDS). Explicit, not clever: this is
    # a declared census, extended by hand when a fold module or language
    # lands. jpn lists hani.rb too because the generated jpn table composes
    # THROUGH Hani.fold at `rake fold:jpn` time — a hani change stales jpn's
    # skeletons even though Jpn.fold never calls Hani at runtime. Languages
    # not listed (grc, lat, ...) consult only the normalize.rb wiring.
    # xct/bod/otb consult xct.rb (P50-W3): the generated Tibetan→EWTS
    # transcoder shapes text_normalized for the Tibetan-script shelves via
    # Normalize::SCRIPT_NEUTRALIZATIONS, so a rule-table regeneration
    # (`rake fold:xct`) dirties exactly the Tibetan-consulting sources.
    FOLD_LANGUAGES = {
      "lzh" => %w[hani.rb],
      "och" => %w[hani.rb],
      "jpn" => %w[jpn.rb hani.rb],
      "xct" => %w[xct.rb],
      "bod" => %w[xct.rb],
      "otb" => %w[xct.rb]
    }.freeze

    # P89-1 (owner ruling option c): the corpus-wide builders — timeline + facets — are
    # carved OUT of the shared derivation core (the P39-1 pattern's second
    # application; the type specimen was P88's two-line metadata_dates.rb
    # edit landing mid-rebuild and staling all 157 stamps). The sanctioned
    # exit from the asymmetry doctrine below: they may leave the global
    # digest ONLY because a scoped mechanism provably covers them —
    # .builders_digest, stamped as the Store::DerivationStamp::BUILDERS_SLUG
    # sentinel row both rebuild flavors mint; an incremental run re-runs the
    # builders whenever that digest drifts, even with zero dirty sources.
    # Safe to carve because their output (document_axes, document_facets,
    # the passage and entry facet tables) is
    # whole-table projections re-minted per builder run, never per-source
    # rows — per-source stamps owe them nothing.
    BUILDER_DIRS = %w[store/timeline_builder].freeze
    # P121-2: the lemma rollup builder joins them — whole-table projections
    # too (wholesale at both rebuild flavors; the incremental runs it
    # whenever the builders digest drifts). P122-1: so does the silver-date
    # projection (re-run behind the timeline in every builder pass) with
    # the shelf reader whose parse rules shape its rows.
    # P136: the kind fold + its builder join them on the same footing —
    # both run only in builder passes (full/incremental rebuild,
    # builders:refresh, the post-sync per-source refresh); a kind-rule
    # edit re-runs the kind axis, never a parse. The OSL sign concordances
    # join them too: a whole-table projection of canonical/osl run in
    # both rebuild flavors' builder passes and the osl post-sync hook,
    # never per-source rows. P152: the silver-meter projection joins on
    # the silver-date footing — a whole-lane re-projection from the
    # local-meter shelf in every builder pass (plus the gold-moved and
    # text-moved sync hooks), with the shelf reader whose parse rules
    # shape its rows. The Arabic root fold (arabic_roots.rb) shapes only
    # the entry facet builder's derived root_key / root_loose_key rows.
    # The same-sentence link joins on the lemma-rollup footing: a
    # whole-table projection rebuilt at the head of every wholesale
    # lemma-rollup run, never per-source rows — with the text-identity
    # rules that decide which of its copies are one sentence. The work
    # registry joins them too: a whole-table projection of the documents'
    # own identifiers plus config/works.yml (and the LASLA code table in
    # config/same_sentence.yml), rebuilt in every builder pass. The loans
    # posting joins on the entity-index footing (a wholesale catalog
    # projection in every builder pass plus the post-sync slice refresh).
    # The Gregory-Aland reference table's reader (gregory_aland_dates.rb)
    # is read only by the timeline's metadata lane. The prepared sample
    # strata (store/passage_strata.rb) join on the century-words footing:
    # re-derived in both rebuild flavours, never per-source parse rows;
    # their own stamps refuse a build made by other code. The sign search
    # index (store/sign_search.rb) joins on the century-terms footing: a
    # whole-table projection of the shelves and sign lists, re-derived in
    # both rebuild flavours and every builder pass; its letter-descent part
    # (store/sign_search_descent.rb, with the grammar letter_descent.rb it
    # alone reads) rides with it. The tier runs
    # (store/tier_runs.rb) join on the strata's footing: a whole-table
    # projection of the passage ids, stamped with its own code. The
    # findspot texts (store/findspot_texts.rb) join on the same footing: a
    # whole-table projection of the id-less documents' findspot texts.
    # source words (store/source_words.rb) join on the century-terms
    # footing: a whole-table projection of the index's size record, the
    # tier runs and the copies' identities, re-derived in both rebuild
    # flavours and every builder pass. The century placement rule
    # (store/century_placement.rb, with its table
    # config/century_placement.yml) is read by the century words and the
    # century terms alone among the builders, and at question time.
    BUILDER_FILES = %w[
      store/timeline_builder.rb store/facet_builder.rb store/lemma_rollup.rb
      store/silver_dates.rb date_shelf.rb store/silver_meter.rb meter_shelf.rb store/passage_facet_builder.rb
      store/entry_facet_builder.rb arabic_roots.rb store/entity_index.rb store/loan_index.rb
      kinds.rb store/kind_builder.rb store/sign_concordances.rb store/same_sentence_links.rb
      store/sentence_identity.rb store/work_registry.rb store/century_words.rb store/passage_strata.rb
      store/century_term_words.rb store/sign_search.rb store/sign_lists.rb store/han_keys.rb store/tier_runs.rb
      store/findspot_texts.rb
      store/source_words.rb store/century_placement.rb
      store/sign_search_descent.rb letter_descent.rb
      store/sentence_identity.rb phi_concordance.rb gregory_aland_dates.rb work_dates.rb
    ].freeze

    # P112-4: the fulltext-index core — files that shape ONLY
    # fulltext.sqlite3 rows (read the catalog, write the index; never a
    # catalog row). The third sanctioned exit from the asymmetry doctrine:
    # carved out of the shared core because P111's three index-side
    # commits dirtied every source's parse stamp, pricing the next
    # incremental as a full CATALOG replay for edits that cannot change
    # one parsed row. Covered by .index_core_digest, stamped as the
    # Store::DerivationStamp::INDEX_SLUG sentinel both rebuild flavors
    # mint; an incremental run re-derives the fulltext index whole
    # whenever that digest drifts (the honest reference: changed index
    # code may shape ANY index row) — even with zero dirty sources.
    # Membership is conservative: a file that also writes catalog rows
    # (hiero_postings_builder — its table is a catalog migration) stays
    # IN the shared core; when in doubt, IN.
    # The translations lane (store/translation_index.rb) and its key
    # registry (translation_keys.rb — read by that lane alone) shape only
    # passages_translations rows. The token-gloss lane (store/gloss_index.rb)
    # shapes only token_glosses rows; its source registry
    # (query/token_glosses.rb) sits under an excluded dir, so it is named
    # here to stay covered by the index digest. The annotations lane
    # (store/annotation_index.rb) and its key registry (annotation_keys.rb
    # — read by that lane alone) shape only passages_annotations rows. The
    # gloss-lines lane (store/gloss_line_index.rb) and its extraction
    # contract (gloss_lines.rb) shape only passages_gloss_lines rows. The
    # lane files (store/lanes.rb) decide only WHERE the cjk/trigram lane
    # rows live, never what they hold; the engine-config intent journal
    # (store/engine_intents.rb) only restores fts5 merge settings.
    # The indexer's partials (store/indexer/) are named one by one beside
    # store/indexer.rb, so every carved file stays under the index digest.
    # The lemma-key registry and fold (lemma_keys.rb) shape only
    # passage_lemmas rows (its other readers are query and export code).
    # The lemma layers' read seams live under adapters/, which the index
    # digest otherwise never sees: the adapter files LAYER_REGISTRY
    # requires are added to it (#lemma_layer_seams), so a seam registered
    # there is covered without being named here.
    INDEX_FILES = %w[
      store/indexer.rb lemma_keys.rb
      store/indexer/refresh.rb store/indexer/shadow.rb store/indexer/lanes.rb store/indexer/census.rb
      store/indexer/bulk_slice.rb store/indexer/governor.rb store/indexer/row_shas.rb
      store/indexer/char_postings.rb store/indexer/signs.rb store/indexer/stage_stamps.rb
      store/indexer/clarify.rb
      store/alignment_indexer.rb store/lemma_frequencies.rb store/lemma_forms.rb
      store/reflex_roots_indexer.rb store/silver_lemma_indexer.rb store/lemma_layers.rb
      store/gretil_lemma_projection.rb
      store/cjk_bigrams.rb store/index_delta.rb store/lanes.rb store/engine_intents.rb
      store/stale_aggregates.rb store/index_maintenance.rb
      store/translation_index.rb translation_keys.rb
      store/gloss_index.rb query/token_glosses.rb
      store/annotation_index.rb annotation_keys.rb
      store/gloss_line_index.rb gloss_lines.rb
      store/meaning_index.rb
    ].freeze

    # Per-source tables inside index files: a Hash constant keyed by
    # source slug, one row per source (a lemma-key spec, the translation or
    # annotation keys a source carries, its token-gloss field). A row shapes
    # ONLY its source's index rows, so it counts per source: the index
    # digest reads each such file with its rows, the blank lines among
    # them and every comment line cut out, and each
    # source's parser digest carries its own row — or the row's absence —
    # per table. Adding or changing one source's row dirties that source
    # (its replay refreshes its index slice) and leaves every other source
    # and the index clean; the table's shared code (a Spec, a pattern a row
    # names, the lookup) stays in the index digest. { file => constant }.
    PER_SOURCE_TABLES = {
      "lemma_keys.rb" => "REGISTRY", "translation_keys.rb" => "REGISTRY",
      "annotation_keys.rb" => "REGISTRY", "query/token_glosses.rb" => "FIELDS"
    }.freeze

    # The lemma-layer registry (Store::LemmaLayers), whose required read
    # seams the index digest covers (#lemma_layer_seams).
    LAYER_REGISTRY = "store/lemma_layers.rb"

    # THE CORE CODE A SOURCE'S ROWS DEPEND ON (input 2's second half) is
    # computed, not listed. The derivation graph: every lib/nabu/ file is
    # parsed (Prism) for the constants its code names and the files it
    # require_relative's; a name is resolved the way Ruby resolves it (the
    # lexical scopes it is written in, then the top level), and an edge
    # runs to every file that gives that constant a body (see CodeGraph).
    #
    # - The SHARED core is what the full rebuild's own code reaches:
    #   the graph walked from DERIVATION_ROOT (rebuild.rb — the reference
    #   derivation every stamp promises to equal). Moves every source.
    # - A source's SCOPED core is what its adapter closure reaches beyond
    #   the shared core (a crosswalk, a person reader, a fetch file whose
    #   layout constants discovery reads): it joins that source's parser
    #   digest only, so an edit to it dirties the sources that read it.
    # - A file nothing on the derivation path names is in no digest, by
    #   construction: the CLI, the reader's screens, the assistant tools,
    #   the exporters, the operator machinery — unless derivation code
    #   reaches into them, when they are in (adapters/mvp_crosswalk.rb
    #   calls Query::Define at parse time, so query/define.rb and what it
    #   reaches shape that source's rows and are in its scoped core).
    #
    # The walk passes THROUGH the carved files (adapters/, the builders,
    # the index core, the fold modules, normalize.rb — each covered by its
    # own digest) so what they reach stays covered as it was, and STOPS at
    # the ROWLESS files below: code the derivation path names that cannot
    # change a derived row (it times, locks, records, gates a fetch, or
    # computes a stamp). A ROWLESS file is in no digest and what only it
    # reaches is not reached. Every entry names why; derivation_fingerprint_
    # test fails on an entry nothing reaches (dead), and on a ROWLESS file
    # an adapter's parse side reads (outside the named limit below).
    #
    # Over-reaching only over-rebuilds (a comment-free constant that names
    # the wrong file); under-reaching is the sin, and the graph cannot see
    # a file reached only by a name computed at run time (const_get on a
    # built string, send) — the one dynamic lookup on the derivation path,
    # the adapter class named by the registry, is the adapter closure's own
    # root. A constant written behind a dynamic receiver (klass::NAME)
    # reaches every file that defines a constant of that name.
    DERIVATION_ROOT = "rebuild.rb"

    # Named limit: fetch files whose layout constants (the state file's
    # name, the attic manifest, a pages directory) or pointer predicate
    # (LfsFetch.pointer?) the parse side reads, kept ROWLESS as they were
    # before the graph existed. Their edits move no stamp although a
    # renamed layout constant changes what discovery finds; moving those
    # constants into a digested layout file is the mend, and it edits the
    # adapters that name them. Pinned so the list can only shrink.
    PARSE_READ_TRANSPORT = %w[
      fetch/file_fetch.rb fetch/git_fetch.rb fetch/lfs_fetch.rb fetch/local_fetch.rb
      fetch/wiki_fetch.rb fetch/zip_fetch.rb paced_crawl.rb
    ].freeze

    ROWLESS = {
      # -- the stamp's own machinery: computes stamps, derives no row
      "derivation_fingerprint.rb" =>
        "computes stamps; a list or formula edit moves the stamps it computes by itself",
      "canonical_identity_cache.rb" => "memo of the canonical identity a stamp records; answers equal the hash",
      "git_identity_cache.rb" => "memo of a git tree's identity tokens; answers equal the git calls",
      "store/derivation_stamp.rb" => "the stamp table's read/write seam",
      # -- the history ledger and run bookkeeping (db/history.sqlite3)
      "store/rebuild_runs.rb" => "rebuild run rows in the history ledger",
      "store/run_recorder.rb" => "run rows and findings in the history ledger; the load is the caller's block",
      "store/stage_timings.rb" => "stage timings in the history ledger",
      "store/backup_runs.rb" => "a history-ledger table model",
      "store/probe.rb" => "a history-ledger table model",
      "store/pin.rb" => "a history-ledger table model",
      "store/grant_ack.rb" => "a history-ledger table model",
      "health/quarantine_baseline.rb" => "records the quarantine count a run saw, in the history ledger",
      # -- timing, progress, locks
      "rebuild_profile.rb" => "times the blocks it yields to and returns their result",
      "eta.rb" => "renders an estimate",
      "duration_format.rb" => "formats a duration",
      "byte_progress.rb" => "reports download progress",
      "catalog_write_lock.rb" => "the catalogue write window's lock",
      "ops/rebuild_preflight.rb" => "store.rb names its open-file helper for a lock diagnostic",
      # -- index-side gauges and checks over rows already derived
      "index_preflight.rb" => "sizes an index write before it runs",
      "process_probe.rb" => "reads the process table",
      "store/index_cost_classes.rb" => "classifies index stages by cost",
      "store/fts_structure.rb" => "reads the index's segment structure",
      "store/lane_coverage.rb" => "reports which search lanes a source fills",
      "store/inspected_text_scan.rb" => "checks rows already derived for inspect-shaped text",
      "export/passage_strata_check.rb" =>
        "reopens Store::PassageStrata with the exporter's freshness check; reads the strata",
      # -- the links side: producers and stamps of the links journal and the
      #    mined layer, never a catalogue row (the links stage has its own stamps)
      "link_stamps.rb" => "the links stage's per-scope stamps",
      "mined_layers.rb" => "the mined-links layer's classification and gateway",
      "store/source_content_identity.rb" => "a source's content identity for the links stamps",
      "store/links_journal_first_found.rb" => "the links journal's first-found writer",
      "store/reuse_postings.rb" => "the reuse-postings producer",
      "reuse_pool.rb" => "the reuse producer's fork pool",
      "store/fts5_tokens.rb" => "the reuse census's token reader",
      "batch_cognates.rb" => "a links producer", "batch_formulas.rb" => "a links producer",
      "batch_parallels.rb" => "a links producer", "batch_parallels_postings.rb" => "a links producer",
      "library_references.rb" => "a references producer (links journal)",
      "suttacentral_parallels.rb" => "a references producer (links journal)",
      "corph_dil_references.rb" => "a references producer (links journal)",
      "ccl_etymologies.rb" => "a references producer (links journal)",
      "scansion.rb" => "the meter scanner: writes the local-meter shelf, whose projection is a builder",
      # -- shelves and paths: the adapters read only their SLUG; the bytes
      #    they read are canonical (the shelf's canonical identity)
      "language_shelf.rb" => "the local-language shelf's write gateway",
      "source_shelf.rb" => "the local-source shelf's write gateway",
      "config.rb" => "instance paths; the files it locates are canonical or config data the stamp carries",
      "version.rb" => "the version string a fetch sends as its User-Agent",
      # -- reader-side labels reached only through reader code
      "text_quality.rb" => "a render-time label (reached through query/record_labels)",
      "ops/doc_commands.rb" => "reached only through a constant written behind a dynamic receiver",
      # -- builder-side: shape the century builders' whole-table rows, never a
      #    source's; not yet in the builders digest (query/ was wholly
      #    excluded before the graph) — joining BUILDER_FILES re-runs the
      #    builder pass once
      "query/date_basis.rb" => "builder-side (century words): no source's row",
      "query/fork_map.rb" => "builder-side (century term words): no source's row",
      # -- fetch transport: brings canonical bytes, which the canonical
      #    identity covers (PARSE_READ_TRANSPORT names the ones parse reads)
      "fetch/file_fetch.rb" => "fetch transport", "fetch/git_fetch.rb" => "fetch transport",
      "fetch/lfs_fetch.rb" => "fetch transport", "fetch/local_fetch.rb" => "fetch transport",
      "fetch/wiki_fetch.rb" => "fetch transport", "fetch/zip_fetch.rb" => "fetch transport",
      "fetch/kanripo_fetch.rb" => "fetch transport", "fetch/sefaria_fetch.rb" => "fetch transport",
      "fetch/git_edit_keeper.rb" => "keeps local edits across a fetch (the attic, canonical)",
      "fetch/wiktextract_family.rb" => "which split files the hub's fetch writes",
      "fetch/data_go_kr_fetch.rb" => "fetch transport", "fetch/derom_fetch.rb" => "fetch transport",
      "fetch/iness_fetch.rb" => "fetch transport", "fetch/titus_fetch.rb" => "fetch transport",
      "fetch/hf_rows_fetch.rb" => "fetch transport", "fetch/remote_zip.rb" => "fetch transport",
      "fetch/license_agree_fetch.rb" => "fetch transport (a licence form's agreement)",
      "url_download.rb" => "fetch transport", "redirect_follow.rb" => "fetch transport",
      "paced_crawl.rb" => "the paced crawl engine (fetch)",
      "manual_drop.rb" => "the manual-acquisition card a fetch prints",
      "robots_gate.rb" => "a fetch-time gate: allows or refuses a request"
    }.freeze

    EXCLUDED_DIRS = (%w[adapters] + BUILDER_DIRS).freeze
    EXCLUDED_FILES = (BUILDER_FILES + INDEX_FILES + %w[normalize.rb hani.rb jpn.rb xct.rb] + ROWLESS.keys).freeze

    # Migrations that only add builder or index tables (input 4): their
    # tables are written by code outside every source stamp (the builders,
    # the index), so landing one moves no source stamp; the incremental run
    # applies it itself. Classified HERE, not by a marker in each migration:
    # an applied migration's body is never edited, and the running formula
    # must classify a base tree's migrations the same way as the working
    # tree's (rebless_by_diff runs it over both). A migration not listed
    # shapes rows — the default. { number => what it adds }.
    BUILDER_MIGRATIONS = {
      72 => "century_words (Store::CenturyWords)",
      73 => "the prepared passage strata (Store::PassageStrata)",
      74 => "century_term_words and its lists (Store::CenturyTermWords)",
      75 => "han_keys (Store::HanKeys)",
      76 => "sign_search and its stamps (Store::SignSearch)",
      77 => "tier_runs and its stamps (Store::TierRuns)",
      80 => "sign_list_entries (Store::SignLists)",
      82 => "findspot_texts and its stamps (Store::FindspotTexts)",
      83 => "source_words, word_copy_runs, their stamps and century_term_words.source_id (Store::SourceWords)"
    }.freeze

    # Config DATA read at parse time (input 5's second half): project-root-
    # relative files under config/ that shape a source's derived rows with
    # no code change — the MW sigla crosswalk, the JIS X 0213 table, the
    # regnal and era tables, the Starling glyph tables. Before this map an
    # edit to one dirtied NO stamp and an incremental silently skipped the
    # sources reading it. Keyed by the READER constant: a source depends on
    # a file when that constant appears in the CODE of its parser closure
    # (the same comment-stripped scan the closure BFS uses), so a family
    # member composing the reader inherits the dependency — dharma_tamil
    # reaches south_indian_reigns.yml through SouthIndianReigns. Explicit,
    # not clever; the census guard in derivation_fingerprint_test fails
    # when an adapter grows a config/ literal this map does not name.
    #
    # Deliberately absent: config/etruscan_loans.yml and sabellic_loans.yml
    # — their adapters VENDOR the file into canonical/<slug>/ at fetch and
    # parse the canonical copy, so the canonical identity already covers
    # what parse reads (an edit takes effect through a sync, which moves
    # that identity). Builder-side config (kind_map, facet_map, period
    # bands, regnal years, …) shapes whole-table projections, not
    # per-source rows, and is out of this per-source map — it is covered
    # by the builders digest instead (BUILDER_CONFIG_READERS below).
    CONFIG_DATA_READERS = {
      "BokselskapFiles" => %w[config/bokselskap_files.yml],
      "Eras" => %w[config/eras.yml],
      "Jis0213" => %w[config/jis0213/jisx0213-2004-std.txt],
      "MwSigla" => %w[config/mw_sigla.yml],
      "SouthIndianReigns" => %w[config/south_indian_reigns.yml],
      "StarlingText" => %w[config/starling/chslav.lst config/starling/unipro.lst]
    }.freeze
    PROJECT_DIR = File.expand_path("../..", LIB_DIR)

    # The builder-side counterpart: config/ DATA the corpus builder pass
    # reads (keyed by the reader constant that loads it). Before this map
    # an edit to one ALONE — a kind_map fold, a period band, a regnal
    # row — with zero dirty sources left the builders digest unchanged,
    # and an incremental never re-projected the axis it shapes. Their
    # content shas join the builders digest tokens. Census (builder pass
    # → reader → file): the timeline's metadata/oracc/kanripo/ud dates →
    # PeriodBands; cdli dates → RegnalYears; metadata dates → WorkEras
    # (which validates against period_bands too), ArchiveAxes and
    # GregoryAlandDates; facet /
    # passage / entry facet builders → FacetMap; the kind builder → Kinds
    # (classes + per-source folds); the entity index → its scope list;
    # the artifact-script lane (re-derived in every builder pass because
    # the timeline drops its axis rows) → ArtifactScripts. The census
    # guard in derivation_fingerprint_test fails when builder code grows
    # an undeclared table reader. Read from the project config/ (the
    # builders digest is config-instance-free, like CONFIG_DATA_READERS);
    # an absent file (a stripped clone) hashes as "absent".
    BUILDER_CONFIG_READERS = {
      "ArchiveAxes" => %w[config/archive_axes.yml],
      "ArtifactScripts" => %w[config/artifact_scripts.yml],
      "CenturyPlacement" => %w[config/century_placement.yml],
      "EblKings" => %w[config/ebl_kings.yml],
      "EntityIndex" => %w[config/entity_index.yml],
      "FacetMap" => %w[config/facet_map.yml],
      "GregoryAlandDates" => %w[config/gregory_aland_dates.yml],
      "Kinds" => %w[config/kind_classes.yml config/kind_map.yml],
      "PeriodBands" => %w[config/period_bands.yml],
      "PhiConcordance" => %w[config/phi_concordance.yml],
      "RegnalYears" => %w[config/regnal_years.yml],
      "SameSentenceLinks" => %w[config/same_sentence.yml],
      "WorkDates" => %w[config/work_dates.yml],
      "WorkEras" => %w[config/work_eras.yml config/period_bands.yml],
      "WorkRegistry" => %w[config/works.yml config/same_sentence.yml]
    }.freeze

    # Namespace wrappers every adapter file opens — as "definitions" they
    # would make every file define (and reference) the same names, collapsing
    # the parser closure to the whole directory.
    NAMESPACE_NAMES = %w[Nabu Adapters].freeze

    # One source's computed fingerprint. +combined+ is the stored identity;
    # nil when the canonical identity is weak (such a source never skips).
    Fingerprint = Data.define(:canonical_identity, :parser_digest, :fold_digest,
                              :migration_level, :config_json) do
      def weak? = canonical_identity.nil?

      def combined
        return nil if weak?

        Digest::SHA256.hexdigest(
          [canonical_identity, parser_digest, fold_digest,
           migration_level.to_s, config_json].join(SEPARATOR)
        )
      end

      def short = combined&.slice(0, 12)

      # Why this fingerprint is not clean against +stamp+ (a derivation_stamps
      # row hash, or nil when unstamped): the first differing component in
      # blame order, or nil when the stamp matches. Weak identity blames
      # itself — it can never be clean.
      def drift_against(stamp) = drifts_against(stamp).first

      # EVERY differing component, in blame order (migration, canonical,
      # parser, fold, config) — [] when the stamp matches. A first-blame
      # answer alone hides code drift behind a canonical move. A combined
      # mismatch with every stored component equal (a fingerprint formula
      # change) blames config, as the first-blame rule always has.
      def drifts_against(stamp)
        return [:weak_identity] if weak?
        return [:unstamped] if stamp.nil?
        return [] if stamp[:fingerprint] == combined

        drifts = { migration: migration_level, canonical: canonical_identity, parser: parser_digest,
                   fold: fold_digest, config: config_json }.filter_map do |component, mine|
          component if stamp[COMPONENT_COLUMNS.fetch(component)] != mine
        end
        drifts.empty? ? [:config] : drifts
      end

      # The fold files whose identity drifted against +stamp+ — what the
      # owner's dirty line names (`fold(jpn.rb)` vs the old opaque `fold`).
      # A pre-P39-1 stamp carries one bare sha (no name:sha tokens): every
      # currently consulted file is blamed, and `rake stamps:rebless` — not
      # silent acceptance — migrates the stamp.
      def fold_blame(stamp)
        mine = DerivationFingerprint.fold_tokens(fold_digest)
        theirs = DerivationFingerprint.fold_tokens(stamp && stamp[:fold_digest])
        (mine.keys | theirs.keys).reject { |name| mine[name] == theirs[name] }.sort
      end
    end

    # The derivation graph over lib/nabu/ (class note above the ROWLESS
    # list): per file, the constants its code names (each with the lexical
    # scopes it is written in) and the files it require_relative's; per
    # constant, the files that give it a body. A module or class whose body
    # is only nested modules and classes (a namespace wrapper) gives its
    # constant no body, so `Store::Loader` reaches store/loader.rb and not
    # every file that opens `module Store`. Comments and strings name
    # nothing. Parsed with Prism; one graph per lib dir and file census,
    # each file's facts memoized by its path, size and mtime.
    class CodeGraph
      Facts = Data.define(:opens, :bodies, :uses, :requires)

      @graphs = {}
      @facts = {}

      class << self
        # The graph of +lib_dir+ as its files stand now.
        def for(lib_dir)
          files = Dir[File.join(lib_dir, "**", "*.rb")]
          census = files.map { |file| stat_key(file) }
          cached = @graphs[lib_dir]
          return cached if cached&.census == census

          @graphs[lib_dir] = new(files.zip(census).to_h { |file, key| [file, facts(file, key)] }, census)
        end

        private

        def stat_key(file)
          stat = File.stat(file)
          [file, stat.size, stat.mtime.to_r]
        end

        def facts(file, key)
          cached = @facts[file]
          return cached.last if cached&.first == key

          @facts[file] = [key, Scan.new(file).facts]
          @facts[file].last
        end
      end

      attr_reader :census

      def initialize(facts, census)
        @facts = facts
        @census = census
        @bodies = Hash.new { |hash, key| hash[key] = [] }
        facts.each { |file, fact| fact.bodies.each { |fqn| @bodies[fqn] << file } }
        @known = facts.values.flat_map { |fact| fact.opens + fact.bodies }.to_h { |fqn| [fqn, true] }
        @refs = {}
        @reach = {}
      end

      # Every file reachable from +starts+ (the starts included), never
      # walking on from a file in +stop+ (a Set of paths: it is listed, its
      # edges are not followed).
      def reach(starts, stop)
        @reach[[starts, stop]] ||= begin
          seen = {}
          queue = starts.dup
          until queue.empty?
            file = queue.shift
            next if seen[file]

            seen[file] = true
            queue.concat(refs(file).reject { |ref| seen[ref] }) unless stop.include?(file)
          end
          seen.keys
        end
      end

      # The files +file+'s code reaches in one step.
      def refs(file)
        @refs[file] ||= begin
          fact = @facts.fetch(file, nil)
          if fact.nil?
            []
          else
            named = fact.uses.flat_map { |chain, path| resolve(chain, path).flat_map { |fqn| @bodies.fetch(fqn, []) } }
            (named + fact.requires.select { |path| @facts.key?(path) }).uniq - [file]
          end
        end
      end

      # The files that give constant +fqn+ a body.
      def bodies_of(fqn) = @bodies.fetch(fqn, [])

      # Ruby's lookup, minus ancestors: the first segment in the innermost
      # lexical scope that knows it, then each further segment inside it. A
      # name behind a dynamic receiver ("?::NAME") is every constant of
      # that name. Returns the constants (qualified names) +path+ names.
      def resolve(chain, path)
        segments = path.delete_prefix("::").split("::")
        if segments.first == "?"
          return @known.keys.select do |fqn|
            fqn == segments.last || fqn.end_with?("::#{segments.last}")
          end
        end

        scopes = path.start_with?("::") ? [nil] : chain + [nil]
        fqn = scopes.map { |scope| [scope, segments.first].compact.join("::") }.find { |name| @known[name] }
        return [] unless fqn

        segments.drop(1).each do |segment|
          nested = "#{fqn}::#{segment}"
          return [fqn] unless @known[nested]

          fqn = nested
        end
        [fqn]
      end

      # One file's facts, read from its syntax tree.
      class Scan
        def initialize(file)
          @file = file
          @opens = []
          @bodies = []
          @uses = []
          @requires = []
        end

        def facts
          walk(Prism.parse(File.read(@file)).value, [])
          Facts.new(opens: @opens.uniq, bodies: @bodies.uniq, uses: @uses.uniq, requires: @requires.uniq)
        end

        private

        def walk(node, chain)
          case node
          when Prism::ModuleNode, Prism::ClassNode then return definition(node, chain)
          when Prism::ConstantWriteNode then @bodies << qualify(chain, node.name.to_s)
          when Prism::ConstantReadNode then return @uses << [chain, node.name.to_s]
          when Prism::ConstantPathNode
            @uses << [chain, path(node)]
            return if node.parent.nil? || path(node.parent) != "?"
          when Prism::SymbolNode
            @uses << [chain, node.unescaped] if node.unescaped.match?(/\A[A-Z]\w*\z/)
          when Prism::CallNode then required(node)
          end
          node.compact_child_nodes.each { |child| walk(child, chain) }
        end

        def definition(node, chain)
          name = path(node.constant_path)
          fqn = name.start_with?("::") ? name.delete_prefix("::") : qualify(chain, name)
          @opens << fqn
          walk(node.superclass, chain) if node.is_a?(Prism::ClassNode) && node.superclass
          statements = case node.body
                       when Prism::StatementsNode then node.body.body
                       when nil then []
                       else [node.body]
                       end
          @bodies << fqn unless statements.all? { |statement| wrapper_statement?(statement) }
          inner = [fqn] + chain
          statements.each { |statement| walk(statement, inner) }
        end

        def wrapper_statement?(node)
          node.is_a?(Prism::ModuleNode) || node.is_a?(Prism::ClassNode) ||
            (node.is_a?(Prism::CallNode) && node.receiver.nil? && %i[require require_relative].include?(node.name))
        end

        def required(node)
          return unless node.name == :require_relative && node.receiver.nil?

          argument = node.arguments&.arguments&.first
          return unless argument.is_a?(Prism::StringNode)

          @requires << File.expand_path("#{argument.unescaped.delete_suffix('.rb')}.rb", File.dirname(@file))
        end

        def qualify(chain, name) = [chain.first, name].compact.join("::")

        # "A::B", "::A" (top level), the bare name behind self / self.class
        # (the writer's own scope), or "?::B" behind any other receiver.
        def path(node)
          case node
          when Prism::ConstantReadNode then node.name.to_s
          when Prism::ConstantPathNode
            return node.name.to_s if self_receiver?(node.parent)

            node.parent.nil? ? "::#{node.name}" : "#{path(node.parent)}::#{node.name}"
          else "?"
          end
        end

        def self_receiver?(node)
          node.is_a?(Prism::SelfNode) ||
            (node.is_a?(Prism::CallNode) && node.name == :class && node.receiver.is_a?(Prism::SelfNode))
        end
      end
    end

    # +identity_cache+ (a CanonicalIdentityCache, or nil — the default: no
    # memo) serves PLAIN-tree canonical identities whose file census proves
    # them unchanged; +repo_cache+ (a GitIdentityCache, or nil) serves an
    # embedded git repo's tokens whose working-tree + git-metadata census
    # proves git's past clean vouch still holds. See those classes for the
    # keys and their safety arguments.
    def initialize(config:, identity_cache: nil, repo_cache: nil)
      @config = config
      @identity_cache = identity_cache
      @repo_cache = repo_cache
      @file_tokens = {}
      @references = {}
    end

    # P89-1: pin the entry's code identity NOW. A rebuild loads its code at
    # process start but stamps hours later from DISK bytes — a closure file
    # committed mid-run would mint a stamp describing code the run never
    # executed (rows from the loaded old code, digest from the new bytes: a
    # lying stamp the next incremental would trust). Both rebuild flavors
    # call this for every source BEFORE any replay, so the memoized tokens
    # (@file_tokens + the shared core) describe the bytes that ≈ the loaded
    # code. Residual (documented, covered by working practice, not
    # machinery): fold modules and canonical trees are digested at
    # verdict/stamp time — do not commit to lib/nabu/** or touch canonical/
    # while a rebuild runs.
    def warm(entry) = parser_digest(entry)

    # Compute the full fingerprint for one registry +entry+. +languages+ is
    # the source's derived-row language census (Store::DerivationStamp
    # .derived_languages) scoping the fold digest; nil — the default, and the
    # census's own "cannot answer" — means unknowable, which consults EVERY
    # fold module (dirty-more, never dirty-less).
    def for_source(entry, languages: nil)
      Fingerprint.new(
        canonical_identity: self.class.canonical_identity(
          @config.source_workdir(entry.slug),
          materialized: self.class.adapter_materialized_paths(entry),
          cache: @identity_cache, repo_cache: @repo_cache
        ),
        parser_digest: parser_digest(entry),
        fold_digest: self.class.fold_digest(languages),
        migration_level: self.class.stamp_migration_level,
        config_json: self.class.config_json(entry, data: config_data(entry))
      )
    end

    # The config-data files +entry+'s parser closure and scoped core read
    # (CONFIG_DATA_READERS) as { project-relative path => sha256 }, sorted —
    # {} for the many sources that read none.
    def config_data(entry)
      code = (parser_files(entry) + scoped_core_files(entry)).map { |file| code_lines(file) }.join("\n")
      CONFIG_DATA_READERS.select { |reader, _| code.match?(/\b#{reader}\b/) }
                         .values.flatten.uniq.sort
                         .to_h { |rel| [rel, self.class.config_data_file_digest(File.join(PROJECT_DIR, rel))] }
    end

    # The shared core (class note above ROWLESS): the files DERIVATION_ROOT
    # reaches, outside the carved and ROWLESS files. Sorted absolute paths.
    def shared_core_files
      @shared_core_files ||= reached([File.join(LIB_DIR, DERIVATION_ROOT)]).reject { |file| excluded?(file) }.sort
    end

    # +entry+'s scoped core: the core files its adapter closure reaches
    # beyond the shared core. Part of its parser digest only.
    def scoped_core_files(entry)
      closure = parser_files(entry)
      return [] if closure.empty?

      (@scoped_core_files ||= {})[closure] ||=
        (reached(closure).reject { |file| excluded?(file) } - shared_core_files).sort
    end

    # Every file some source's scoped core may hold: what the adapter
    # files reach beyond the shared core (stamps:digest_files' listing).
    def source_core_files
      @source_core_files ||=
        (reached(Dir[File.join(ADAPTERS_DIR, "*.rb")]).reject { |file| excluded?(file) } - shared_core_files).sort
    end

    # Snapshot of the identity memos' counters (hit/miss/racy/bypass) —
    # what the sweep's closing tally reports. Empty hashes without memos.
    def identity_cache_stats
      { trees: (@identity_cache&.stats || {}).dup, repos: (@repo_cache&.stats || {}).dup }
    end

    # The adapter's code closure within lib/nabu/adapters/: starting from the
    # file(s) defining the adapter's terminal constant, follow every
    # referenced constant that is itself defined in adapters/ (BFS). This
    # catches composition WITHOUT require_relative (Perseus references
    # EpidocParser bare — the require graph would under-count) and follows
    # subclassing (First1kGreek < Perseus). Over-approximation (a constant
    # named in a comment) only over-rebuilds; sorted absolute paths.
    def parser_files(entry)
      closure = []
      queue = definitions.fetch(terminal_constant(entry.adapter_class_name), []).dup
      until queue.empty?
        file = queue.shift
        next if closure.include?(file)

        closure << file
        queue.concat(references(file))
      end
      closure.sort
    end

    class << self
      # The canonical-bytes identity of +dir+, or nil (WEAK — never skip)
      # when the tree cannot honestly be named: missing dir, a git repo with
      # non-attic local modifications, or a git failure. +materialized:+ is
      # the adapter's DECLARED canonical materializations (owner-ruled
      # 2026-09-03) — workdir-relative paths the fetch deliberately creates
      # beside upstream's tree (digiliblt's tarball extraction, sutta-
      # central's pinned parallels graph). Declared paths are tolerated as
      # untracked AND their bytes hashed into the identity (the .attic
      # discipline: never trusted blind) — so the tree stays strong and a
      # changed materialization still moves the fingerprint. Undeclared
      # dirt keeps poisoning: weak is the honest default.
      #
      # +cache:+ (a CanonicalIdentityCache) may answer a PLAIN tree's
      # identity from its census-keyed memo instead of re-hashing every
      # byte; a git-bearing tree, a racy census, or any census drift
      # computes honestly below. +repo_cache:+ (a GitIdentityCache) may
      # answer each embedded repo's tokens without the git calls when its
      # census proves the repo untouched since git vouched for it; any
      # doubt pays the full call. The answer is identical either way.
      def canonical_identity(dir, materialized: [], cache: nil, repo_cache: nil)
        return nil unless Dir.exist?(dir)
        return cache.fetch(dir) { computed_identity(dir, materialized, repo_cache) } if cache

        computed_identity(dir, materialized, repo_cache)
      ensure
        repo_cache&.flush
      end

      # The adapter's declared canonical materializations for a registry
      # +entry+ — [] when the class is unresolvable or predates the
      # contract (older stamps just stay honestly weak).
      def adapter_materialized_paths(entry)
        klass = Object.const_get(entry.adapter_class_name)
        klass.respond_to?(:materialized_paths) ? klass.materialized_paths : []
      rescue NameError
        []
      end

      # The language-scoped fold identity (P39-1): "name:sha" tokens, the
      # normalize.rb wiring first, then the fold modules +languages+ consult
      # (sorted; nil languages = unknowable = all of them). Stored verbatim in
      # derivation_stamps.fold_digest so drift can NAME the changed file.
      def fold_digest(languages = nil)
        tokens = ["normalize.rb:#{fold_file_digest(FOLD_RULES_PATH)}"]
        fold_modules_for(languages).each do |name|
          tokens << "#{name}:#{fold_file_digest(FOLD_MODULE_PATHS.fetch(name))}"
        end
        tokens.join(" ")
      end

      # The fold-module names consulted by +languages+ (primary subtags,
      # union across the set), sorted for a stable token order.
      def fold_modules_for(languages)
        return FOLD_MODULE_PATHS.keys.sort if languages.nil?

        languages.flat_map { |tag| FOLD_LANGUAGES.fetch(Normalize.primary_subtag(tag), []) }
                 .uniq.sort
      end

      # { name => sha } out of a fold_digest value. A pre-P39-1 stamp is one
      # bare sha — no token parses, so blame falls on every current file.
      def fold_tokens(digest)
        digest.to_s.split
              .filter_map { |token| token.split(":", 2) if token.include?(":") }.to_h
      end

      # The ROWLESS files as absolute paths — where the graph walk stops.
      def rowless_paths
        @rowless_paths ||= Set.new(ROWLESS.keys.map { |rel| File.join(LIB_DIR, rel) }).freeze
      end

      # Seam (tests divert one file to simulate a fold-table change).
      def fold_file_digest(path)
        Digest::SHA256.file(path).hexdigest
      end

      # Every file the builders digest covers (P89-1): the carved
      # BUILDER_FILES plus everything under the carved BUILDER_DIRS —
      # test-pinned so nothing excluded from the core can escape coverage.
      def builder_files
        BUILDER_FILES.map { |rel| File.join(LIB_DIR, rel) } +
          BUILDER_DIRS.flat_map { |rel| Dir[File.join(LIB_DIR, rel, "**", "*.rb")] }
      end

      # The scoped identity of the corpus-builder code (P89-1, owner ruling option c) —
      # stamped as the sentinel row; drift re-runs the builders without
      # dirtying any per-source stamp. Covers the builder code AND the
      # config data the builder pass reads (BUILDER_CONFIG_READERS).
      def builders_digest
        tokens = builder_files.sort.map do |file|
          "#{file.delete_prefix("#{LIB_DIR}#{File::SEPARATOR}")}:#{builder_file_digest(file)}"
        end
        builder_config_files.each do |rel|
          path = File.join(PROJECT_DIR, rel)
          tokens << "#{rel}:#{File.file?(path) ? config_data_file_digest(path) : 'absent'}"
        end
        Digest::SHA256.hexdigest(tokens.join("\n"))
      end

      # The project-relative paths (a trailing "/" names a directory) whose
      # bytes a running rebuild reads when it STAMPS, not when it loads its
      # code: #warm pins every source's parser digest (adapter closure,
      # scoped and shared core, per-source rows) at run start, but the fold
      # modules, the config data, the migrations, and the builder and index
      # digests are read at verdict or stamp time. A commit to one of these
      # mid-run mints a stamp naming bytes the run never read — the set the
      # mid-rebuild commit hold guards (Ops::GitHooks), one source of truth.
      def stamp_time_paths
        lib = ->(abs) { "lib/nabu/#{abs.delete_prefix("#{LIB_DIR}#{File::SEPARATOR}")}" }
        (["db/migrate/", lib.call(FOLD_RULES_PATH)] + FOLD_MODULE_PATHS.values.map(&lib) +
          builder_files.map(&lib) + BUILDER_DIRS.map { |dir| "lib/nabu/#{dir}/" } + builder_config_files +
          index_files.map(&lib) + CONFIG_DATA_READERS.values.flatten).uniq.sort
      end

      # The project-relative config files the builder pass reads, sorted.
      def builder_config_files
        BUILDER_CONFIG_READERS.values.flatten.uniq.sort
      end

      # Seam (tests divert one file to simulate a builder change).
      def builder_file_digest(path)
        Digest::SHA256.file(path).hexdigest
      end

      # Every file the index digest covers (P112-4) — test-pinned against
      # INDEX_FILES so nothing carved can escape coverage — plus the lemma
      # layers' read seams.
      def index_files
        (INDEX_FILES.map { |rel| File.join(LIB_DIR, rel) } + lemma_layer_seams).uniq
      end

      # The adapter files the lemma-layer registry (LAYER_REGISTRY) reaches
      # by require_relative, followed through the adapter files they
      # require in turn: each layer's projection reads its source's tree
      # through such a seam (the Pāli layer: adapters/pali_lemma_layer.rb),
      # so the seam shapes index rows. Adapter code outside that closure is
      # the per-source closures' business.
      def lemma_layer_seams
        adapters = File.join(LIB_DIR, "adapters") + File::SEPARATOR
        seen = []
        queue = [File.join(LIB_DIR, LAYER_REGISTRY)]
        until queue.empty?
          file = queue.shift
          File.read(file).scan(/^\s*require_relative\s+["']([^"']+)["']/).flatten.each do |rel|
            path = File.expand_path("#{rel.delete_suffix('.rb')}.rb", File.dirname(file))
            next unless path.start_with?(adapters) && File.file?(path) && !seen.include?(path)

            seen << path
            queue << path
          end
        end
        seen.sort
      end

      # The scoped identity of the fulltext-index code (P112-4) —
      # stamped as the INDEX_SLUG sentinel; drift re-derives the index
      # whole without dirtying any per-source catalog stamp.
      def index_core_digest
        tokens = index_files.sort.map do |file|
          "#{file.delete_prefix("#{LIB_DIR}#{File::SEPARATOR}")}:#{index_file_digest(file)}"
        end
        Digest::SHA256.hexdigest(tokens.join("\n"))
      end

      # Seam (tests divert one file to simulate an index-code change).
      def index_file_digest(path)
        rel = path.delete_prefix("#{LIB_DIR}#{File::SEPARATOR}")
        return Digest::SHA256.file(path).hexdigest unless PER_SOURCE_TABLES.key?(rel)

        Digest::SHA256.hexdigest(per_source_table(path).first)
      end

      # +slug+'s row in each PER_SOURCE_TABLES file, as "file[slug]:sha"
      # ("absent" when the table has no row for it) — parser digest tokens.
      def per_source_row_tokens(slug)
        PER_SOURCE_TABLES.keys.map do |rel|
          row = per_source_table(File.join(LIB_DIR, rel)).last[slug]
          "#{rel}[#{slug}]:#{row ? Digest::SHA256.hexdigest(row) : 'absent'}"
        end
      end

      # [the file's text with the table's rows cut out, { slug => row text }]
      # for a PER_SOURCE_TABLES +path+ (class note there), memoized by the
      # file's size and mtime.
      def per_source_table(path)
        stat = File.stat(path)
        key = [stat.size, stat.mtime.to_r]
        @per_source_tables ||= {}
        cached = @per_source_tables[path]
        return cached.last if cached&.first == key

        constant = PER_SOURCE_TABLES.fetch(path.delete_prefix("#{LIB_DIR}#{File::SEPARATOR}"))
        @per_source_tables[path] = [key, split_table(File.read(path), constant)]
        @per_source_tables[path].last
      end

      # The pure split behind #per_source_table: +text+'s Hash constant
      # +constant+ (wherever it is written) and its string-keyed rows.
      def split_table(text, constant)
        hash = table_node(Prism.parse(text).value, constant)
        raise Nabu::Error, "per-source table #{constant} not found" unless hash

        lines = text.lines
        cut = []
        rows = {}
        hash.elements.each do |element|
          next unless element.is_a?(Prism::AssocNode) && element.key.is_a?(Prism::StringNode)

          rows[element.key.unescaped] = element.slice
          first = element.location.start_line
          first -= 1 while first > hash.location.start_line + 1 && lines[first - 2].match?(/\A\s*#/)
          cut.concat((first..element.location.end_line).to_a)
        end
        inner = ((hash.location.start_line + 1)...hash.location.end_line)
        cut.concat(inner.select { |number| lines[number - 1].strip.empty? })
        # Comment lines shape nothing: a row's documentation in the
        # file's header (the census of which source carries which key)
        # moves no digest either.
        cut.concat((1..lines.size).select { |number| lines[number - 1].match?(/\A\s*#/) })
        cut = cut.to_set
        [lines.each_with_index.reject { |_, index| cut.include?(index + 1) }.map(&:first).join, rows]
      end

      def table_node(node, constant)
        if node.is_a?(Prism::ConstantWriteNode) && node.name.to_s == constant
          value = node.value
          value = value.receiver while value.is_a?(Prism::CallNode) && value.name == :freeze && value.receiver
          return value if value.is_a?(Prism::HashNode)
        end

        node.compact_child_nodes.each do |child|
          found = table_node(child, constant)
          return found if found
        end
        nil
      end

      # Seam behind the per-instance token memo (tests divert one adapter
      # file; #warm pins values through this seam at run start).
      def code_file_digest(path)
        Digest::SHA256.file(path).hexdigest
      end

      # The latest migration number the running code carries: the schema
      # the catalog must reach (#schema_refusal) and the sentinels' level.
      def migration_level = migration_numbers.max

      # Input 4, the stamp's level: the highest migration that can change
      # a source's rows (every migration not in BUILDER_MIGRATIONS).
      def stamp_migration_level = stamp_migration_level_of(migration_numbers)

      def stamp_migration_level_of(numbers) = (numbers - BUILDER_MIGRATIONS.keys).max

      # Why a catalog at schema +applied+ cannot be brought to the code's
      # schema by an incremental run, or nil when it can: it is current, or
      # every migration still to apply only adds builder tables (the run
      # applies them; no source stamp moves).
      def schema_refusal(applied)
        latest = migration_level
        pending = migration_numbers.select { |number| number > applied }
        return nil if applied == latest
        return nil if applied < latest && (pending - BUILDER_MIGRATIONS.keys).empty?

        "catalog schema v#{applied} != code v#{latest} — a migration landed; full rebuild required"
      end

      def migration_numbers
        Dir[File.join(Store::MIGRATIONS_DIR, "*.rb")].map { |file| File.basename(file).to_i }
      end

      # The entry's derivation-shaping flags, canonically ordered, plus —
      # ONLY when non-empty — the content shas of the config-data files its
      # parser reads (#config_data). The key's absence for data-free sources
      # keeps their stored config_json byte-identical (no stamp churn).
      def config_json(entry, data: {})
        flags = {
          "classes" => entry.classes, "fuzzy_index" => entry.fuzzy_index,
          "lemma_tier" => entry.lemma_tier, "translations" => entry.translations
        }
        flags["config_data"] = data unless data.empty?
        JSON.generate(flags)
      end

      # Seam (tests divert one config-data file to simulate an edit).
      def config_data_file_digest(path)
        Digest::SHA256.file(path).hexdigest
      end

      # Seam (tests count plain-file content hashes — the sweep's cost).
      def content_file_digest(path)
        Digest::SHA256.file(path).hexdigest
      end

      private

      def computed_identity(dir, materialized, repo_cache = nil)
        tokens = identity_tokens(dir, dir, materialized: materialized, repo_cache: repo_cache)
        tokens && Digest::SHA256.hexdigest(tokens.sort.join("\n"))
      end

      # Walk +dir+: each embedded git repo contributes its HEAD (O(1) for
      # arbitrarily large corpora) plus its attic's file contents; every
      # file outside a repo contributes its content sha. nil poisons the
      # whole walk (weak identity). +materialized+ paths are root-relative
      # (class note on canonical_identity); a plain-tree walk hashes
      # everything anyway, so declarations only act inside git repos.
      def identity_tokens(dir, root, materialized: [], repo_cache: nil)
        if File.directory?(File.join(dir, ".git"))
          return cached_repo_tokens(dir, root, repo_materialized(dir, root, materialized), repo_cache)
        end

        tokens = []
        Dir.children(dir).sort.each do |name|
          full = File.join(dir, name)
          sub = if File.directory?(full)
                  identity_tokens(full, root, materialized: materialized, repo_cache: repo_cache)
                else
                  ["file:#{relative(full, root)}:#{content_file_digest(full)}"]
                end
          return nil if sub.nil?

          tokens.concat(sub)
        end
        tokens
      end

      # The declared paths that live inside THIS repo, repo-relative.
      def repo_materialized(dir, root, materialized)
        return materialized if dir == root

        prefix = "#{relative(dir, root)}/"
        materialized.filter_map { |path| path.delete_prefix(prefix) if path.start_with?(prefix) }
      end

      # One repo's tokens, through the GitIdentityCache when given. The
      # salt names everything besides the census that shapes the tokens.
      def cached_repo_tokens(dir, root, materialized, repo_cache)
        return repo_tokens(dir, root, materialized: materialized) unless repo_cache

        salt = JSON.generate([relative(dir, root), materialized.sort])
        repo_cache.fetch(dir, salt: salt) { repo_tokens(dir, root, materialized: materialized) }
      end

      def repo_tokens(dir, root, materialized: [])
        return nil unless porcelain_clean?(dir, materialized: materialized)

        head = Shell.run("git", "-C", dir, "rev-parse", "HEAD").strip
        tokens = ["git:#{relative(dir, root)}:#{head}"]
        # The attic is canonical data git is told to ignore (GitFetch
        # excludes it via .git/info/exclude) — hash its bytes explicitly.
        attic = File.join(dir, ".attic")
        tokens.concat(identity_tokens(attic, root)) if File.directory?(attic)
        # Declared materializations (the declared-materializations rule, 2026-09-03): the same discipline — the
        # bytes the fetch deliberately created participate in the identity.
        materialized.sort.each do |path|
          full = File.join(dir, path)
          if File.directory?(full)
            sub = identity_tokens(full, root)
            return nil if sub.nil?

            tokens.concat(sub)
          elsif File.file?(full)
            tokens << "file:#{relative(full, root)}:#{Digest::SHA256.file(full).hexdigest}"
          end
        end
        tokens
      rescue Shell::Error
        nil
      end

      # Clean = git can vouch that HEAD names the working tree. The attic is
      # excluded by GitFetch; anything else (edits, untracked files) means
      # HEAD is not the bytes we would parse — with ONE carve-out (P90-4):
      # a ` M <path>` whose HEAD blob is a git-LFS POINTER naming
      # exactly the working file's sha256 and size is an LfsFetch
      # materialization — the bytes ARE what HEAD says, just smudged in
      # place — so HEAD still names the tree. A `?? <path>` under a DECLARED
      # materialization (the declared-materializations rule, 2026-09-03) is the second vouched shape: tolerated here,
      # and its bytes hashed by repo_tokens so the identity never trusts it
      # blind. Every porcelain line must be one of the two vouched shapes;
      # any other dirt poisons the whole. --no-optional-locks: the identity
      # pass never refreshes .git/index — a pure reader of canonical/ (and
      # GitIdentityCache keys on the index's stat).
      def porcelain_clean?(dir, materialized: [])
        lines = Shell.run("git", "--no-optional-locks", "-C", dir, "status", "--porcelain")
                     .lines.map(&:chomp).reject(&:empty?)
        lines.all? do |line|
          (line.start_with?(" M ") && lfs_materialized?(dir, line[3..])) ||
            (line.start_with?("?? ") && declared_materialization?(line[3..], materialized))
        end
      end

      # Is the porcelain path (a file, or a collapsed `dir/`) exactly a
      # declared materialization or inside one?
      def declared_materialization?(path, materialized)
        bare = path.delete_suffix("/")
        materialized.any? { |declared| bare == declared || bare.start_with?("#{declared}/") }
      end

      # Is +path+'s working copy the exact payload its HEAD-side LFS
      # pointer names? Both gates checked: the cheap size first, then the
      # full sha256. A non-pointer HEAD blob, a size/sha mismatch, or any
      # git/file error answers false (ordinary dirt).
      def lfs_materialized?(dir, path)
        pointer = Shell.run("git", "-C", dir, "cat-file", "blob", "HEAD:#{path}")
        return false unless pointer.start_with?("version https://git-lfs.github.com/spec/v1")

        oid = pointer[/^oid sha256:(\h{64})$/, 1]
        size = pointer[/^size (\d+)$/, 1]
        return false unless oid && size

        full = File.join(dir, path)
        File.size(full) == Integer(size, 10) && Digest::SHA256.file(full).hexdigest == oid
      rescue Shell::Error, Errno::ENOENT
        false
      end

      def relative(path, root)
        path == root ? "." : path.delete_prefix("#{root}#{File::SEPARATOR}")
      end
    end

    private

    def parser_digest(entry)
      tokens = (parser_files(entry) + scoped_core_files(entry)).map { |file| file_token(file) }
      tokens += ((@row_tokens ||= {})[entry.slug] ||= self.class.per_source_row_tokens(entry.slug))
      Digest::SHA256.hexdigest((tokens + [shared_core_digest]).join("\n"))
    end

    # { terminal constant name => [defining files] } across adapters/ —
    # TOP-LEVEL classes only (indent ≤ 4: module Nabu › module Adapters ›
    # class X). Nested helper classes (Walk, Extraction, Header, …) are
    # family internals: admitting them made every generic name universal
    # glue — a comment word chained Perseus to the seal family, closures
    # collapsed toward the whole directory, and one fresh commit anywhere
    # poisoned every --trust-derivations vouch (the 2026-08-30 incident).
    # Genuine cross-family composition always references a top-level
    # class, so the real edges all survive.
    def definitions
      @definitions ||= adapter_files.each_with_object({}) do |file, map|
        names = File.read(file).scan(/^ {0,4}(?:class|module)\s+([A-Z]\w*)/).flatten.uniq
        (names - NAMESPACE_NAMES).each { |name| (map[name] ||= []) << file }
      end
    end

    def adapter_files = Dir[File.join(ADAPTERS_DIR, "*.rb")]

    # Files defining any adapters/-constant referenced in +file+ (one union
    # regex pass, cached per file). CODE LINES ONLY (2026-08-30): full-line
    # comments are stripped before the scan — doc headers naming sibling
    # families ("shared with UniversalDependencies…") had glued dozens of
    # closures together, so one commit anywhere dirtied most of the
    # registry and poisoned every --trust-derivations vouch. A class a
    # family actually composes appears in CODE; a comment mention is
    # documentation, not a dependency.
    def references(file)
      @references[file] ||= begin
        names = code_lines(file).scan(reference_pattern).flatten.uniq
        names.flat_map { |name| definitions.fetch(name) } - [file]
      end
    end

    # +file+'s code with full-line comments stripped (memoized).
    def code_lines(file)
      (@code_lines ||= {})[file] ||= File.read(file).lines.grep_v(/\A\s*#/).join
    end

    def reference_pattern
      @reference_pattern ||= /\b(#{Regexp.union(definitions.keys.sort)})\b/
    end

    def terminal_constant(class_name) = class_name.split("::").last

    def file_token(file)
      @file_tokens[file] ||=
        "#{file.delete_prefix("#{LIB_DIR}#{File::SEPARATOR}")}:#{self.class.code_file_digest(file)}"
    end

    # The shared core (class note above ROWLESS), plus the alignment
    # registry file — config whose content the Indexer derives
    # alignment_refs from.
    def shared_core_digest
      @shared_core_digest ||= begin
        tokens = shared_core_files.map { |file| file_token(file) }
        if File.exist?(@config.alignments_path.to_s)
          tokens << "alignments:#{Digest::SHA256.file(@config.alignments_path).hexdigest}"
        end
        Digest::SHA256.hexdigest(tokens.join("\n"))
      end
    end

    def reached(starts) = code_graph.reach(starts, self.class.rowless_paths)

    def code_graph
      @code_graph ||= CodeGraph.for(LIB_DIR)
    end

    # Carved (covered by a digest of its own) or ROWLESS.
    def excluded?(file)
      rel = file.delete_prefix("#{LIB_DIR}#{File::SEPARATOR}")
      EXCLUDED_DIRS.any? { |dir| rel.start_with?("#{dir}#{File::SEPARATOR}") } ||
        EXCLUDED_FILES.include?(rel)
    end
  end
end
