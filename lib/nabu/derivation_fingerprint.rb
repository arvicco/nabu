# frozen_string_literal: true

require "digest"
require "json"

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
  #    lib/nabu/adapters/ (constant-reference BFS, see #parser_files) plus the
  #    shared derivation core (loaders, indexers, models, script helpers).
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
  # 4. schema — the latest migration number the running code carries.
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

    # The lemma-layer registry (Store::LemmaLayers), whose required read
    # seams the index digest covers (#lemma_layer_seams).
    LAYER_REGISTRY = "store/lemma_layers.rb"

    # The shared derivation core is EVERYTHING under lib/nabu/ except
    # adapters/ (covered per-source by the closure), normalize.rb (input 3),
    # hani.rb/jpn.rb (the fold-table modules — covered per-source by the
    # language-scoped fold digest, FOLD_MODULE_PATHS above; P39-1), the
    # corpus builders (covered by the builders digest, BUILDER_DIRS/FILES
    # above; P89-1), and this exclusion list of provably read-only /
    # non-derivation code. The failure modes are asymmetric: forgetting to
    # exclude a file only over-rebuilds (safe); an include-list that missed
    # one would silently under-rebuild (the sin). When in doubt, a file
    # stays IN.
    #
    # data_build (the dir + its data_build.rb manifest) is out per owner
    # ruling D50-b: producer-only code — reads the catalog, writes CSV
    # datasets to the external nabu-data clone, influences nothing Nabu
    # stores — guarded by the purity test (no derivation code may reference
    # DataBuild; derivation_fingerprint_test). The research exporter (export
    # dir + export.rb, P121-1) is out on the same footing: it reads the
    # catalog and links journal and writes files under exports/, with its
    # own purity scan in the same test. The CLI's area files (cli/, carved
    # out of cli.rb) are out on cli.rb's own footing: the operator surface
    # drives derivation but is not derivation code. The scansion lane
    # (P152: scansion/ + scansion.rb, and its campaign meter_scan.rb) is
    # out on the mined-layers footing: a HEAVY producer run only by `nabu
    # scan-meter --run`, writing the local-meter shelf, never a db/ row —
    # what reaches db/ is the shelf's projection (store/silver_meter.rb,
    # a builder file above), which reads shelf records, not scanner code.
    # The reuse-postings engine (the census, its local/reuse/ gateway, the
    # fork pool, the postings producer and its bulk first-found writer) is
    # out on the same footing: heavy producer code run only by `nabu reuse
    # build` / `parallels --batch --engine postings`, writing local/ and
    # the mined-links layer, never a db/ row. The fetch transport
    # (fetch/, url_download.rb, redirect_follow.rb, the paced engine and
    # dropped_wire.rb — the one rule for a dropped wire, which decides only
    # whether a fetch asks again) brings canonical bytes, which the
    # canonical identity covers; it shapes no parsed row
    # (derivation_fingerprint_test pins that no core file names the rule).
    #
    # This file itself is out: it computes stamps and derives no row. Every
    # edit to its lists that changes what is digested (a file carved out, a
    # file let back in) changes the token list and so moves the digest by
    # itself, and a formula change moves the stamps it computes; digesting
    # its own bytes on top only made every list edit — a builder file named,
    # a reason written down — dirty every source in the library (the
    # December 2026 specimen: one builder-side entry priced the next
    # incremental as a full replay).
    #
    # The text-quality label (text_quality.rb) and the tier list
    # (tier_list.rb) are reader-side: the label is read from the registry
    # at render time and in a search's source filter, the tier list by the
    # search lanes; no parser, loader, indexer or model names either
    # (derivation_fingerprint_test pins it). The registry's text_quality
    # key never enters a stamp (it is not a derivation-shaping flag of
    # #config_json), so a label changes no stamp and no row.
    #
    # The reader's screens (ui/, `nabu server`) are out on mcp/'s footing:
    # they read the catalogue through the assistant tools and write only
    # the saved-set shelf under local/ through its gateway, never a db/
    # row; no core file names Nabu::UI or requires a ui/ path (pinned).
    #
    # The inspected-text detector (inspected_text.rb) and its catalogue
    # scan (store/inspected_text_scan.rb) check rows already derived — the
    # adapter conformance invariant, the rebuild verify pass, the scrub
    # tool; no parser, loader or indexer calls them, so a sharper pattern
    # changes what a check reports, never a row (pinned: no core code
    # names either constant).
    #
    # The run recorder (store/run_recorder.rb) is out on the footing of
    # store/rebuild_runs.rb and sync_runner.rb: it writes run rows and
    # their findings to the history ledger (db/history.sqlite3), never a
    # catalogue row, and the load it wraps is the caller's block — the
    # rebuild and sync drivers call it, no loader does. Its findings table
    # (store/run_findings.rb) stays IN: both loaders run its collector
    # while they load.
    #
    # The wiktextract family's code list (fetch/wiktextract_family.rb) is
    # fetch-side: it decides only which split files the hub's fetch
    # writes, and each shelf parses its own split file, which the shelf's
    # canonical identity covers. Out of the core, and outside adapters/
    # so no shelf's closure reaches it: a code added for a new shelf
    # dirties no held shelf (pinned in derivation_fingerprint_test).
    EXCLUDED_DIRS = (%w[adapters mcp query health ops data_build export cli scansion ui] + BUILDER_DIRS).freeze
    EXCLUDED_FILES = (BUILDER_FILES + INDEX_FILES + %w[
      store/fts_structure.rb store/lane_coverage.rb store/rebuild_runs.rb
      index_watcher.rb index_preflight.rb process_probe.rb store/index_cost_classes.rb
      cli.rb display.rb status_report.rb progress_reporter.rb version.rb
      backup.rb review_hook.rb verify.rb fixture_sentinel.rb
      batch_cognates.rb batch_formulas.rb batch_parallels.rb
      link_stamps.rb store/source_content_identity.rb
      mined_layers.rb store/mined_links.rb store/link_layers.rb links_mine_commands.rb
      batch_parallels_postings.rb reuse_census.rb reuse_pool.rb store/reuse_postings.rb store/fts5_tokens.rb
      store/links_journal_first_found.rb
      scansion.rb meter_scan.rb
      suttacentral_parallels.rb library_references.rb corph_dil_references.rb
      ccl_etymologies.rb
      fetch/git_fetch.rb fetch/zip_fetch.rb fetch/file_fetch.rb fetch/lfs_fetch.rb fetch/wiki_fetch.rb
      fetch/kanripo_fetch.rb fetch/sefaria_fetch.rb fetch/local_fetch.rb url_download.rb
      redirect_follow.rb dropped_wire.rb paced_crawl.rb paced_crawl_chain.rb
      sync_runner.rb source_registry.rb axis_registry.rb config.rb
      ingest.rb language_shelf.rb library_shelf.rb source_shelf.rb
      note_shelf.rb
      data_build.rb export.rb
      normalize.rb
      hani.rb jpn.rb xct.rb
      derivation_fingerprint.rb
      text_quality.rb tier_list.rb
      inspected_text.rb store/inspected_text_scan.rb
      store/run_recorder.rb
      fetch/wiktextract_family.rb
    ]).freeze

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
        migration_level: self.class.migration_level,
        config_json: self.class.config_json(entry, data: config_data(entry))
      )
    end

    # The config-data files +entry+'s parser closure reads (CONFIG_DATA_READERS)
    # as { project-relative path => sha256 }, sorted — {} for the many
    # sources that read none.
    def config_data(entry)
      code = parser_files(entry).map { |file| code_lines(file) }.join("\n")
      CONFIG_DATA_READERS.select { |reader, _| code.match?(/\b#{reader}\b/) }
                         .values.flatten.uniq.sort
                         .to_h { |rel| [rel, self.class.config_data_file_digest(File.join(PROJECT_DIR, rel))] }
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
        Digest::SHA256.file(path).hexdigest
      end

      # Seam behind the per-instance token memo (tests divert one adapter
      # file; #warm pins values through this seam at run start).
      def code_file_digest(path)
        Digest::SHA256.file(path).hexdigest
      end

      # The latest migration number the running code carries (the catalog's
      # applied schema_info version must equal it for --incremental to run).
      def migration_level
        Dir[File.join(Store::MIGRATIONS_DIR, "*.rb")]
          .map { |file| File.basename(file).to_i }.max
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
      tokens = parser_files(entry).map { |file| file_token(file) }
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

    # Everything under lib/nabu/ that shapes derived rows (class doc), plus
    # the alignment registry file — config whose content the Indexer derives
    # alignment_refs from.
    def shared_core_digest
      @shared_core_digest ||= begin
        files = Dir[File.join(LIB_DIR, "**", "*.rb")].reject { |file| excluded?(file) }.sort
        tokens = files.map { |file| file_token(file) }
        if File.exist?(@config.alignments_path.to_s)
          tokens << "alignments:#{Digest::SHA256.file(@config.alignments_path).hexdigest}"
        end
        Digest::SHA256.hexdigest(tokens.join("\n"))
      end
    end

    def excluded?(file)
      rel = file.delete_prefix("#{LIB_DIR}#{File::SEPARATOR}")
      EXCLUDED_DIRS.any? { |dir| rel.start_with?("#{dir}#{File::SEPARATOR}") } ||
        EXCLUDED_FILES.include?(rel)
    end
  end
end
