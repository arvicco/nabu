# Architecture

Ruby CLI application, modular adapter core, file-based canonical layer, SQLite derived layer. macOS-first (Apple Silicon), self-hosted, no required cloud services.

## 1. Layer model

```
┌─────────────────────────────────────────────────────────────┐
│  CLI (Thor)          nabu sync|adhoc|search|enrich|rebuild │
├─────────────────────────────────────────────────────────────┤
│  Application services                                        │
│   SyncRunner · AdhocPipeline · EnrichmentRunner · Query      │
├──────────────────┬──────────────────────┬───────────────────┤
│  Adapters        │  Normalization core  │  Enrichers        │
│  (per source)    │  (shared, invariant) │  (lemma/embed/    │
│                  │                      │   gloss/HTR)      │
├──────────────────┴──────────────────────┴───────────────────┤
│  Storage                                                     │
│   canonical/  (files, git)   ·   db/  (SQLite: Sequel)      │
└─────────────────────────────────────────────────────────────┘
```

(Diagram partly aspirational: `nabu adhoc`/`nabu enrich`, AdhocPipeline/EnrichmentRunner, and the gloss/HTR half of the enricher column are design-stage — not yet built; the lemma and embed lanes shipped as `nabu lemma-enrich` and `nabu embed`. §4 and §6 mark what shipped.)

**Invariant:** data flows one way. Adapters produce canonical files; the loader derives SQLite from canonical files; enrichment producers write only to derived tables. db/ = f(canonical, config, local) — the three permanent folders: `nabu rebuild` proves it by regenerating every derived store from them byte-for-byte-equivalently. **local/history.sqlite3 is an operational LOG** (P7-1, reclassified P70): an append-only ledger (run history, per-repo sync pins, license baselines, durable revision events) that is *never* derived and *never* dropped by rebuild. Every owner DECISION it once held now lives in local/config/ (grants.yml, creep_acceptances.yml; lect rulings in lect_rulings.yml with the journal re-derived at rebuild). It is keyed by durable identity (source slug, repo url, passage/document urn), never by catalog row ids, which every rebuild re-mints.

**The derivability law (owner-ruled 2026-08-11; the `local/` elevation lands as its own phase).** Every byte of project state is one of five kinds: **asset** (`canonical/`, attic included — the universal library matter), **project definition** (`config/`, git-shared), **local instance** (`local/` — owner shelves and rulings, grants, the operational ledger, acquisitions: everything that makes this instance THIS instance, never in the public repo), **derived** (`db/` — all of it), or **staging** (`incoming/`, locks, sidecars). The backup contract is exactly the three permanent folders, and `nabu rebuild` regenerates every derived store from them, offline. *Derived* is an economic claim — a store counts as derived only if code alone re-creates it for free; anything non-derivable (paid model enrichment, HTR, any output costing money, network, or human review) is an **acquisition** and lands in a local shelf through a sanctioned gateway before it may influence db/. No db is ever backup-required. The repo itself is backed by its git remote — the contract's silent fourth leg. A new db table or top-level directory declares its kind at birth; a derived store without a rebuild stage is a bug, not a posture. Landed by P71: owner rulings and grants live under `local/config/`, the owner shelves under `local/shelves/`, the ledger at `local/history.sqlite3` (a pre-P71 box's legacy locations are honored loudly until `nabu migrate-local`).

**The proportionality law (the incrementality review, 2026-11) — online index work is O(Δ).** Adding or changing Δ rows costs O(Δ) online work, and any work beyond O(Δ) is scheduled, amortized and durable — never silently re-done on the next Δ. Concretely: every online sync/refresh index stage is O(Δ) (or bounded by a curated registry's size, declared as such); O(source)/O(corpus) work is either an ARRIVAL event by construction — it fires only on the size of the write that triggers it, once, announced and ticked — or it lives on the MAINTENANCE RAIL (`nabu index maintain`, owner-/cron-fired between phases). What shipped under it: passages_fts writes are classified by the rows they DELETE from the built structure (`Indexer::REWRITE_CEILING`, 1M) — none is a capless tail append, up to the ceiling an in-place delete + append, each followed by an eager governor-bounded consolidation — and past the ceiling (or past the ledger-priced shadow forecast) the table is built as an append-only shadow and swapped in whole (the arrival event); the trigram lane keeps its rows-written budget (`Indexer::IN_PLACE_ROW_BUDGET`, 100k); char postings and the reflex closure move by exact delta arithmetic, and where the delta grain cannot vouch for a row's old contribution the aggregate is flagged stale (`Store::StaleAggregates`) for the rail rather than recomputed inline; a heal's lemma census is bounded to the healed source by the crashed run's recorded transaction shape; the sync path probes merge debt with one bounded chunk and reports the rest to the rail (§5, index lifecycle). Enforcement is two-sided. In the tool: `sync <slug>` and `index refresh <slug>` print their stage plan BEFORE opening any db — `index refresh` pricing its passages_fts write by the rows it will write and delete, a sync each stage's last run labeled as such and its index write unit priced from the rows the source's last row-counted writes wrote (a sync's changed rows are not countable before its fetch and parse, so the unit is priced by the fitted unit price over those rows — a range when they differ, the plan carrying its high end — and says so; a source with no row-counted write on record plans its slice timing at zero, an older write grain, never a refusal) — and refuse a predicted inline run past 15 minutes unless `--accept-long` — off a terminal; a command a person typed at a terminal prints the price and one "longer than the inline budget — running; Ctrl-C stops it and `bin/nabu index refresh SLUG` continues" line and proceeds (`Nabu::IndexPreflight`); a load's price scales both its parse and its index step to what it will add, or says it cannot (`LongRuns.load_price`, §20). After the parse, at the moment the write path is decided, a sync that is NOT attended (no terminal) and was not given `--allow-whole-index` HOLDS a whole-index shadow instead of starting it: the slice is marked pending (the heal marker `index doctor` lists), and the sync exits 0 with one line stating the rows the shadow would re-derive, its price from the shadow's own ledger stage, and the one command that runs it, `bin/nabu index refresh SLUG` (a heal, never refused for length); an attended sync prints the same price and runs (`Indexer::ShadowHeld`, `SyncRunner::IndexHeld`). In code and suite: every timed index stage DECLARES its cost class in `Store::IndexCostClasses` (delta / registry / arrival / rail / source — the last an O(source) lane with no delta grain, declared so the exemption is visible) and the stage timers refuse an undeclared name; `test/index_proportionality_test.rb` checks the declarations against the stages the indexer actually times, and times every declared-O(Δ) stage through the stage ledger on two sources 60× apart in size under the same delta — a stage whose time follows the source fails the suite (a control proves an O(source) read trips the same line). Known residue, not yet under the law: the per-source clarify and token-gloss lane refreshes (the clarify lane re-derives the source's documents and headwords; the token-gloss lane its registered sources' whole slice — both now declared `source`-class and ledgered as `clarify_slice` / `glosses_slice`, so their cost is measured, not yet bounded) and the trigram lane's contentful delete scan still do source- or lane-scale reads on every refresh, and the refresh's closing freshness stamp counts the source's live rows.

**The cost law (owner ruling 2026-10-20) — derived data classifies by regeneration cost.** *Cheap-derived* (seconds to minutes full-corpus) lives in `db/`, dropped and regenerated (or carried on a provable stamp) by every rebuild. *Heavy-derived* — time-heavy derivation products, the rarely-updated heavy pieces (projected beyond ~15 min full-corpus) — is treated as an ENRICHMENT: it sits outside the rebuild's drop zone as local instance data, is produced only by its own separate command (never by `nabu rebuild`, in any flavor), carries its provenance stamped (input identities at mine time, date, code version), and keeps its staleness visible (`nabu health` and the rebuild summary name each layer's age and whether its inputs moved since). Its regeneration is free in money but not in time, so it is re-run when the owner chooses, and every reader shows its date beside it. The first application is the links instrument (§15): the heavy mined layers (`config/mined_layers.yml` — today the parallels scopes) live in `local/mined-links.sqlite3`, written only through `Nabu::Store::MinedLinks` by `nabu links mine SCOPE` / `parallels --batch`; the cheap lanes stay in `db/links.sqlite3`. The semantic vectors are the second: `local/vectors.sqlite3`, maintained only by `nabu embed` (half a day to regenerate). They lived in `db/` before the law reached them — its one exception there, which the backup (shipping nothing under `db/`) therefore missed; a box with the old layout has the file and its `-wal`/`-shm` renamed home on the store's first use (`Nabu::VectorsHome`; `nabu migrate-local` does the same on demand). A future hour-class producer is born heavy — the rebuild pipeline never inherits a new hour-class stage. No exception remains: nothing a rebuild preserves lives under `db/` (guarded by `test/db_derived_only_test.rb`).

`nabu rebuild --incremental` (P36-1) is an optimization OVER this invariant, never a relaxation of it: the full rebuild remains the reference semantics, and an incremental run must land content-equivalent to a fresh full rebuild of the same canonical tree (test-pinned: counts + content shas). Each replay stamps the source with its derivation fingerprint (`derivation_stamps`, in the catalog — dropped and re-stamped by every full rebuild, correct by construction); `--incremental` keeps the catalog, skips fingerprint-clean sources (a non-git tree's canonical identity answered from a census-keyed memo in `db/canonical_identities.json` when no file in it has drifted, and each embedded git repo's tokens from `db/git_identities.json` when neither its working tree nor its HEAD/index/refs metadata has — §5), and re-derives dirty ones through the same replay seam + per-source index refresh. A dirty incremental also re-derives the two P70 sibling dbs (the lect journal and the links instrument) exactly as the full rebuild does; a clean sweep skips them — the write-through CLIs keep both live, so only a hand-edited `lect_rulings.yml`/`link_scopes.yml` waits for the next full rebuild or dirty incremental (or `--full-links`, which runs the links stage regardless; its clean scopes carry on their per-scope stamps, §15). See §5 (derivation stamps bullet) for the fingerprint inputs and refusal rules. **Stage stamps (P87-3):** the per-source fingerprint is blind to *indexer-side* derivation changes, so each heavy fulltext-side stage additionally stamps its own derivation-version token (`stage_stamps`, minted by every full rebuild); `--incremental` compares and surgically re-derives exactly the stage a version bump dirtied against the kept catalog (a stale stage with no standalone corpus re-run — the composite fts/lemma pass — refuses loudly instead), `--trust-stages` mints stamps without re-deriving for an index known built by current code, and carrying stages through a TRUE full rebuild stays deliberately unsupported: a dropped catalog re-mints the row ids the carried tables would dangle on. **Trust-derivations (P89-1):** the derivation-stamp counterpart — `--trust-derivations` re-stamps a source whose ONLY drift is the parser digest without replaying it, but only when a git-backed `Nabu::CodeVoucher` confirms the source's own parser closure predates the run's ELDEST stamp (never each stamp's own time: a long run stamps late from disk bytes while its rows come from code loaded at start, so a mid-run commit can beat a per-stamp horizon — the 2026-08-29 lying-stamp specimen); anything unvouchable replays honestly, never a run refusal. The same hazard is closed at the root for future stamps: both rebuild flavors WARM every source's code tokens before any replay (`DerivationFingerprint#warm`), so stamps describe the code the run loaded. **Builder carve-out (P89-1):** the corpus-wide timeline/facet builders live OUTSIDE the shared-core digest (the P39-1 carve-out pattern), covered by their own `builders_digest` stamped as the `__corpus-builders__` sentinel row; a builder-only edit re-runs the builders on the next incremental (even with zero dirty sources) instead of dirtying every per-source stamp. The digest also hashes the config DATA the builder pass reads (`DerivationFingerprint::BUILDER_CONFIG_READERS`: kind_classes/kind_map, facet_map, period_bands, regnal_years, archive_axes, work_eras, entity_index, artifact_scripts, works + same_sentence), so a ruled-table edit alone re-projects its axis on the next incremental too. The silver-lemma projection is NOT a rebuild stage at all since the owner's 2026-08-29 ruling: it applies only on the owner's word (`nabu lemma-enrich --index-only`, cache-backed, bare-table window when unarmed), and routine syncs maintain only an already-armed index. **Index carve-out (P112-4):** the fulltext-index core — files that shape only fulltext.sqlite3 rows (`DerivationFingerprint::INDEX_FILES`: indexer, alignment/silver/reflex indexers, lemma frequencies, cjk bigrams, the index delta) — also lives outside the shared-core digest, covered by its own `index_core_digest` stamped as the `__fulltext-index__` sentinel; an index-only edit re-derives the fulltext index WHOLE on the next incremental (the honest reference: changed index code may shape any index row — announced, and with per-source slice refreshes skipped as subsumed) instead of dirtying every per-source parse stamp and pricing a full catalog replay (the P111 lesson: three index-side commits made the next incremental a full replay). Membership is conservative — a file that also writes catalog rows stays in the shared core; read-only gauge code (fts_structure.rb) is plainly excluded with no covering digest owed. The fingerprint does not digest itself: a membership edit already moves the digest through its token list, and digesting its own bytes made every list edit dirty the whole library. Reader-side and check code is plainly excluded too — the text-quality label and the tier list, the `nabu server` screens (ui/), the inspected-text detector and its scan, the run recorder (a ledger writer; the loaders' findings collector stays in) — each pinned by a purity scan in `test/derivation_fingerprint_test.rb`. The wiktextract family's code list is held fetch-side (`fetch/wiktextract_family.rb`), outside every wiktionary shelf's parser closure, so a code added for a new shelf dirties no held shelf.
`nabu rebuild --incremental` (P36-1) is an optimization OVER this invariant, never a relaxation of it: the full rebuild remains the reference semantics, and an incremental run must land content-equivalent to a fresh full rebuild of the same canonical tree (test-pinned: counts + content shas). Each replay stamps the source with its derivation fingerprint (`derivation_stamps`, in the catalog — dropped and re-stamped by every full rebuild, correct by construction); `--incremental` keeps the catalog, skips fingerprint-clean sources (a non-git tree's canonical identity answered from a census-keyed memo in `db/canonical_identities.json` when no file in it has drifted, and each embedded git repo's tokens from `db/git_identities.json` when neither its working tree nor its HEAD/index/refs metadata has — §5), and re-derives dirty ones through the same replay seam + per-source index refresh. A dirty incremental also re-derives the two P70 sibling dbs (the lect journal and the links instrument) exactly as the full rebuild does; a clean sweep skips them — the write-through CLIs keep both live, so only a hand-edited `lect_rulings.yml`/`link_scopes.yml` waits for the next full rebuild or dirty incremental (or `--full-links`, which runs the links stage regardless; its clean scopes carry on their per-scope stamps, §15). See §5 (derivation stamps bullet) for the fingerprint inputs and refusal rules. **Stage stamps (P87-3):** the per-source fingerprint is blind to *indexer-side* derivation changes, so each heavy fulltext-side stage additionally stamps its own derivation-version token (`stage_stamps`, minted by every full rebuild); `--incremental` compares and surgically re-derives exactly the stage a version bump dirtied against the kept catalog (a stale stage with no standalone corpus re-run — the composite fts/lemma pass — refuses loudly instead), `--trust-stages` mints stamps without re-deriving for an index known built by current code, and carrying stages through a TRUE full rebuild stays deliberately unsupported: a dropped catalog re-mints the row ids the carried tables would dangle on. **Trust-derivations (P89-1):** the derivation-stamp counterpart — `--trust-derivations` re-stamps a source whose ONLY drift is the parser digest without replaying it, but only when a git-backed `Nabu::CodeVoucher` confirms the source's own parser closure predates the run's ELDEST stamp (never each stamp's own time: a long run stamps late from disk bytes while its rows come from code loaded at start, so a mid-run commit can beat a per-stamp horizon — the 2026-08-29 lying-stamp specimen); anything unvouchable replays honestly, never a run refusal. The same hazard is closed at the root for future stamps: both rebuild flavors WARM every source's code tokens before any replay (`DerivationFingerprint#warm`), so stamps describe the code the run loaded. **Builder carve-out (P89-1):** the corpus-wide timeline/facet builders live OUTSIDE the shared-core digest (the P39-1 carve-out pattern), covered by their own `builders_digest` stamped as the `__corpus-builders__` sentinel row; a builder-only edit re-runs the builders on the next incremental (even with zero dirty sources) instead of dirtying every per-source stamp. The digest also hashes the config DATA the builder pass reads (`DerivationFingerprint::BUILDER_CONFIG_READERS`: kind_classes/kind_map, facet_map, period_bands, regnal_years, archive_axes, work_eras, phi_concordance, entity_index, artifact_scripts), so a ruled-table edit alone re-projects its axis on the next incremental too. The silver-lemma projection is NOT a rebuild stage at all since the owner's 2026-08-29 ruling: it applies only on the owner's word (`nabu lemma-enrich --index-only`, cache-backed, bare-table window when unarmed), and routine syncs maintain only an already-armed index. **Index carve-out (P112-4):** the fulltext-index core — files that shape only fulltext.sqlite3 rows (`DerivationFingerprint::INDEX_FILES`: indexer, alignment/silver/reflex indexers, lemma frequencies, cjk bigrams, the index delta) — also lives outside the shared-core digest, covered by its own `index_core_digest` stamped as the `__fulltext-index__` sentinel; an index-only edit re-derives the fulltext index WHOLE on the next incremental (the honest reference: changed index code may shape any index row — announced, and with per-source slice refreshes skipped as subsumed) instead of dirtying every per-source parse stamp and pricing a full catalog replay (the P111 lesson: three index-side commits made the next incremental a full replay). Membership is conservative — a file that also writes catalog rows stays in the shared core; read-only gauge code (fts_structure.rb) is plainly excluded with no covering digest owed. The fingerprint does not digest itself: a membership edit already moves the digest through its token list, and digesting its own bytes made every list edit dirty the whole library. Reader-side and check code is plainly excluded too — the text-quality label and the tier list, the `nabu server` screens (ui/), the inspected-text detector and its scan, the run recorder (a ledger writer; the loaders' findings collector stays in) — each pinned by a purity scan in `test/derivation_fingerprint_test.rb`. The wiktextract family's code list is held fetch-side (`fetch/wiktextract_family.rb`), outside every wiktionary shelf's parser closure, so a code added for a new shelf dirties no held shelf.

## 2. Directory layout

```
nabu/
├── CLAUDE.md
├── docs/                        # this doc set (index: docs/README.md)
├── bin/nabu                   # Thor entrypoint
├── lib/nabu/
│   ├── adapter.rb               # base class + contract
│   ├── adapters/                # one file per source
│   │   ├── perseus.rb
│   │   ├── proiel.rb
│   │   ├── conllu_parser.rb     # parser families are mixins/components,
│   │   ├── epidoc_parser.rb     #   adapters compose them
│   │   └── ...
│   ├── model/                   # Passage, Document, Source, Provenance
│   ├── store/                   # Sequel models, loader, indexer, schema migrations
│   ├── query/                   # FTS, concordance, alignment, etym, links
│   ├── mcp/                     # MCP read-only surface: protocol core + tool table (P8-1)
│   ├── ui/                      # Nabu Server: the reader's pages over the same tools (§9a)
│   ├── health/                  # invariants, trend rules, remote probes
│   ├── ops/                     # backup, drill, site-data projection
│   ├── data_build/              # the nabu-data production rail (§17)
│   ├── export/                  # the research exporter: tables + manifest frame (§18)
│   ├── paced_crawl.rb           # the paced-crawl engine for multi-segment sources (§19)
│   ├── cli.rb                   # the CLI registry: root class, subcommand registrations, area requires
│   ├── cli/                     # the CLI by area — one file per command area or subcommand family,
│   │                            #   each reopening Nabu::CLI; outside the derivation fingerprint, like cli.rb
│   └── *.rb                     # normalization, fetch arms, gateways, runners (flat files)
├── config/
│   ├── sources/                 # registry, ONE FILE PER SOURCE: <slug>.yml (adapter class, upstream,
│   │                            #   license, wired, translations opt-in) + a comment-only _header.yml;
│   │                            #   read in sorted slug order by Nabu::RegistryTree, which refuses a
│   │                            #   slug defined twice or a key mismatching its filename (P185)
│   ├── postures/                # core-layer postures, same split: <slug>.yml keeping the `sources:`
│   │                            #   wrapper (the local/config/postures.yml overlay stays one file)
│   ├── capabilities.yml         # capability registry: every CLI/MCP/skill/site capability → the data
│   │                            #   layers it reads → each layer's producer and cost class
│   │                            #   (suite-guarded complete: test/capability_registry_test.rb)
│   └── nabu.yml               # paths, models, API settings
├── canonical/                   # the asset — a plain directory, NOT itself a git repo:
│   ├── perseus-greek/           #   one clone/tree per source (git clones carry their own .git)
│   └── ...
├── local/                       # the instance — never in the public repo (P71)
│   ├── config/                  # settings.yml, profile.yml, grants.yml, creep_acceptances.yml,
│   │                            #   link_scopes.yml, lect_rulings.yml (see lib/nabu/config.rb),
│   │                            #   credentials.yml (mode 600; written only by `nabu creds set`),
│   │                            #   run_requests/<name>.yml + gate.yml (§20; written only by Ops::RunApprovals)
│   ├── shelves/<slug>/          # the owner shelves (§16)
│   ├── history.sqlite3          # LEDGER (P7-1): runs, pins, revisions — never derived, never dropped
│   ├── mined-links.sqlite3      # (the cost law, §1/§15): HEAVY mined link layers — written only by their
│   │                            #   mine command through Store::MinedLinks; rebuild never touches it
│   ├── vectors.sqlite3          # (P93-4, the cost law §1, §5/§6): semantic vectors — TIME-HEAVY: `nabu embed`
│   │                            #   alone maintains it, rebuild never touches it (rows keyed by model+urn+text sha)
│   ├── reuse/<build>/           # (§15, the postings engine): per-scope gram-postings stores — written only
│   │                            #   by `nabu reuse build` through Store::ReusePostings; rebuild never touches it
│   ├── runs/                    # (§20, run cards): <id>.json — one card per long run, written only by
│   │                            #   Ops::RunCards, read by `nabu runs`; never library state (+ read.mark,
│   │                            #   the `nabu runs changed --mark` marker)
│   └── trickle/                 # (§19, the trickle runner): <slug>.pid / .log / .stop — a standing crawl's
│                                #   run-state, written only by Ops::Trickle; never library state
├── db/                          # DERIVED — all of it; `nabu rebuild` re-mints every file
│   ├── catalog.sqlite3          # sources, documents, passages, provenance, licenses
│   ├── fulltext.sqlite3         # FTS5 + passage_lemmas + aggregates (all keyed by passage id)
│   ├── fulltext-cjk.sqlite3     # the cjk bigram lane (Store::Lanes) — ATTACHed onto every fulltext connect
│   ├── fulltext-trigram.sqlite3 # the trigram fragment lane — same; absent file = lane not built
│   ├── links.sqlite3            # (P16-1/P70-3b, §15): the CHEAP batch-mined edges — rebuild's links stage
│   │                            #   re-mints it (heavy layers: local/mined-links.sqlite3)
│   ├── lects.sqlite3            # (P58-1, §15a): per-document lect rulings — DERIVED since P70-2,
│   │                            #   re-derived wholesale from local/config/lect_rulings.yml + rules; needs no backup
│   ├── migrate/                 # catalog migration track (forward-only)
│   ├── ledger_migrate/          # ledger migration track (own schema_info per file)
│   ├── links_migrate/           # links journal migration track (also the mined store's edge tables)
│   ├── mined_migrate/           # the mined-layers store's own track (mined_layers provenance table)
│   └── lects_migrate/           # lect journal migration track
├── exports/                     # gitignored output of `nabu export` (§18) — neither permanent nor derived
├── test/
│   ├── fixtures/<source>/       # small real upstream samples, checked in
│   └── ...
└── Rakefile
```

Canonical layer on the big disk; the derived dbs rebuildable anywhere; the history ledger (local/history.sqlite3) small, precious, and backed up inside local/. One SQLite file per concern; cross-db reads thread separate connections (the established catalog/fulltext pattern — status and health take catalog + ledger handles the same way; ATTACH remains available if a real cross-db join ever appears).

**One db root for both index tiers.** The core and the print tier (§5, "Index tiers") share this one `db/` root today: a tier is a declaration on the source (`tier:` in `config/sources/<slug>.yml`) and a scope at read time (`Query::TierScope` over the catalogue and the `tier_runs` id ranges), never a separate file. A second root for the print tier (`db/print/`, its own catalogue and full-text files, rebuilt apart from the core) is designed and not built; until it is, every file above holds both tiers, and the site census sums each tier from `source_stats` by declaration (`Nabu::Ops::SiteData#tier_census`).

## 3. The adapter contract

Every adapter is one class implementing four methods. This contract is the extensibility point of the entire system and must stay small.

**Loading.** Adapter files are required explicitly, in order, by one manifest, `lib/nabu/adapters/all.rb`; the rest of the library is required by `lib/nabu_core.rb`, and the library root `lib/nabu.rb` is the two together (rake, the suite, the MCP and browser servers and every operator command load it). `bin/nabu` boots a READER command (`Nabu::CLI::READER_COMMANDS` — search, show, define, char and the other desk cards, without a writing flag) from `lib/nabu_core.rb` alone, so a reader does not pay for loading over a thousand adapter files; a registry entry that resolves its adapter class by name (`SourceRegistry::Entry#adapter_class`) loads the tree on demand (`Nabu::Adapters.load_all!`). Core code naming an adapter class requires that adapter's file itself, or is code only an operator command runs (`test/reader_boot_test.rb` pins both, and the set of adapter files a reader boot loads).

```ruby
class Nabu::Adapter
  # Bring upstream to local canonical/<source>/ (git fetch+merge, rsync,
  # HTTP crawl with cache). Must be resumable, rate-limit polite, and
  # NON-DESTRUCTIVE (see §8: upstream deletions land in the attic; a mass
  # deletion trips the breaker before the tree changes unless force).
  def fetch(workdir, progress: nil, force: false) -> FetchReport

  # Enumerate ingestible documents found in workdir.
  def discover(workdir) -> Enumerator<DocumentRef>

  # Parse one document into the neutral in-memory model.
  def parse(document_ref) -> Document   # Document has_many Passages

  # Static metadata: id, name, license, upstream URL, parser family.
  def self.manifest -> SourceManifest
end
```

Key decisions:

- **Neutral model, not neutral file format.** Adapters emit `Document`/`Passage` Ruby objects; the shared loader handles all persistence. Adapters never touch SQL.
- **Passage = the citable unit.** For CTS sources, the smallest citation level (line, section). For treebanks, the sentence. For ad-hoc, the page or editor-defined chunk. Fields: `urn`, `language` (BCP-47 with ISO-639-3, e.g. `grc`, `chu`, `hit`), `text` (NFC Unicode), `text_normalized` (the TRUE search form, minted once at the adapter boundary: `Passage.new` defaults it to `Normalize.search_form` — marks stripped, downcased, plus per-language rules (grc final-sigma ς→σ; lat v→u, j→i; conventions.md §9) — and then joins a word an inscription's line stroke or an editor's bracket splits (`Normalize.join_split_words`: ὑπογραμ/ματεύς, δατ[α]ϲ index as one token; the stroke stays a reading mark in cuneiform transliteration and the Tibetan and Devanagari transcodes), over an adapter's documented derivation alike (`Normalize.passage_form`; a query typed with the stroke is read both ways). The generic fold is read through a per-character table (`Normalize.generic_fold`, byte-identical to the whole-string fold and pinned so). A passage of `Store::PassageLengths::THRESHOLD` characters or more is named in the run's findings at load (kind `oversized`, stored whole), and `rake "passages:lengths[threshold]"` censuses them read-only; the remedy is the adapter reading the edition's own finer division — a unit of that length that runs over a whole printed volume is cited page by page at the edition's page breaks (`Adapters::TeiPageSplit`, opt-in per adapter with a census-set page limit beside the length gate: First1K and CLLG-freed `<unit>.p<page>`, the TCP prints `<unit>.pg<N>` or `.im<REF>` for an unnumbered page image, BFM `<block>.pg<n>`, Corpus Corporum's Migne columns `<unit>.c<column>`), a unit within the limit keeping its citation. The FTS index stores it as-is; queries carry no language, so `Query::Search` matches the union of per-language query folds via `Normalize.query_forms` — script-scoped since P79-1 (P81-2 for the script neutralizations): a rule only touches queries whose dominant script it declares, unless `--lang` asserts its language; conventions.md §9; beside the union, two SOURCE-SCOPED query-side readings, `Query::ColonialSpelling`, add variants without touching the index: a search confined to the Parra-letter shelves (popolwuj, brinton; `--lang quc/cak`) also reads tz/tzʼ/qʼ/kʼ as Ꜩ ꜯ ꜫ ꜭ (and the modern alphabet's j and w as the colonial h and v/u) — a search with no scope named tries only those readings the index holds that carry a Parra letter, which by the character census reach only text written in the letters — and one confined to LANGAS (`--lang qwc`) also reads colonial Quechua spelling as the editors' transliteration, keeping only candidate spellings the index's own vocabulary holds; and two query-side readings for Ugaritic: a word typed in the Ugaritic alphabet is read as the transliteration the texts are held in (`Nabu::UgariticScript`, the CUC's own letter values, in search, concord and define), and `Query::ConsonantExact` keeps the consonants as typed where a transliteration's marks are phonemes (Ugaritic, Hurrian in the Ugaritic alphabet, Phoenician, Punic, Ancient North and Old South Arabian, every CUC line): a hit there that holds the word only under the fold is set aside and counted in a note, `--fold` restores it, and with nothing held as typed the folded page is served — the index's fold is untouched), `annotations` (JSON: lemmas, morphology if source provides), `sequence`, `document_id`.
- **The NFC invariant, and its one named exception (P26-3, owner ruling 2026-07-18).** `text` is NFC Unicode, normalized once at the adapter boundary (`Nabu::Normalize.nfc`) and *refused* non-NFC by `Passage` construction — for every language **except Biblical Hebrew and Biblical Aramaic** (`Normalize::NFC_EXEMPT_LANGUAGES = ["hbo", "arc"]`). NFC canonical ordering *reorders* Hebrew combining marks (dagesh/shin-dot ccc 21/24 vs vowel points ccc 10–19), silently rewriting the Masoretic mark order the Westminster Leningrad Codex ships; upstream OSHB warns against NFC outright, and the warning is measured-true (Ruth 1:1 is not NFC-stable — the pinned regression fixture). So `hbo`/`arc` text is stored **byte-verbatim exactly as upstream ships it**: `Passage` validates UTF-8 well-formedness only, and the adapter conformance suite asserts the same seam, keyed on the central exemption list so no adapter can quietly opt another language out. Find-ability is unaffected — `text_normalized` and query folding pass through NFC + mark strip on the search side regardless (an unpointed `בראשית` finds the pointed verse). Content hashing still works: the WLC is internally mark-order-consistent, so one text remains one byte sequence within the shelf. See conventions §1. The exemption extends to the dictionary shelf (P30-1): `DictionaryEntry` headword/gloss/body in an exempt language are validated verbatim-UTF-8, not NFC (measured on the OSHB lexicon: 4,053 LexicalIndex / 3,796 HebrewStrong / 4,720 BDB headwords are not NFC-stable), while `headword_folded` — the minted search form — stays NFC for every language.
- **The per-source NFC exemption (owner ruling 2026-11-28).** The Hebrew precedent, narrowed to a SOURCE: a text whose licence forbids any change to it is stored byte-verbatim whatever its language — `Normalize::NFC_EXEMPT_SOURCES = ["tanzil"]` (the Tanzil Quran Text: "Permission is granted to copy and distribute verbatim copies of this text, but CHANGING IT IS NOT ALLOWED"; NFC would reorder shadda before its vowel in 5,748 of its 6,236 verses). It is deliberately NOT a language exemption: every other Arabic source (the OpenITI prose corpus, the Cairo text of Corpus Coranicum) keeps the NFC invariant. The list also holds `madras-lexicon` (owner ruling 2026-12-30): the Madras Tamil Lexicon (CC BY-NC-ND 2.0) is held unaltered, and its transliteration writes combining marks (n + U+0323 beside a precomposed ō) that NFC would compose, in 91,028 of its 107,450 entry files; the rest of the Tamil library keeps NFC. A passage names its source by the `urn:nabu:<slug>:` namespace it carries, so `Normalize.nfc_exempt_passage?(language:, urn:)` — the language list OR the source list — is the one predicate `Passage` construction and the conformance suite's NFC check consult, and `SourceRead.nfc(text, language:, source:)` honors the source list at the adapter boundary. A dictionary entry carries no URN, so the parser of an exempt source names it (`DictionaryEntry.new(…, source:)`, not a member and never stored; `#with` keeps it): the entry's display text (headword, gloss, body) is then validated verbatim, while the parser's readings of it — senses, reflexes, cross-references, annotations and `headword_folded` — keep the NFC contract. Find-ability is unaffected for the same reason as hbo/arc: `text_normalized` and the query folds pass through NFC + mark strip (a bare-letter `قل هو الله احد` finds the verbatim pointed verse).
- **The fold version — a library folds queries the way it was built.** The search fold's rules (`Normalize.search_form`/`query_forms`, the main index's tokenizer) are versioned (`Normalize::FOLD_VERSION`, 2 since the Brahmic marks and the Quechua kept letters were kept and the tokenizer took combining marks as word characters). Each database file records the version it was built with in its SQLite header (`Store::FoldVersion`: `PRAGMA user_version`, written when the file is created — a full rebuild deletes and recreates the catalog and the index, so it writes the current version; a file with tables and no record is version 1). The library openers adopt the version of the store they open, for readers and for syncs alike, and `Query::Search`/`LemmaSearch`/`Define` fold each call by the version of the store they read; the previous version's rules are kept as a frozen, tested copy (`Normalize.legacy_fold?`), and `Indexer.create_table_sql` gives the index DDL of the file's version. So the fold change reaches a library at the owner's full rebuild and not before, and nothing a reader found before it is lost in between: a sync into an old library writes old-fold rows beside old-fold rows (conventions §9).
- **Parser families as components.** `EpidocParser`, `ProielParser`, `ConlluParser`, `AtfParser` are standalone, individually tested classes; adapters are thin compositions (Perseus ≈ EpidocParser + repo layout knowledge + URN extraction). New source in a known family ≈ 100 lines. The one-pass `Nokogiri::XML::Reader` TEI families share their boilerplate through `Adapters::StreamingTeiParser` (canonical-path resolution, the extraction seam, the positional `:b<k>` collision tolerance, Document assembly) and its `Walker` (the Reader dispatch scaffold); header mining, citation grammar and unit shaping stay in each family. The base sits in every composing family's derivation closure, so a skeleton edit deliberately re-derives all of them — the reason nothing source-specific belongs in it.
- **Idempotency via content hashing.** Loader upserts on `urn`; a passage row stores `content_sha256`. Unchanged content is skipped; changed content bumps `revision` and journals the old hash. Deletions upstream mark rows `withdrawn`, never hard-delete. **The within-pass collision seam (P39-4):** "changed content bumps revision" means a legitimate update *across runs*; two files claiming one `urn` *within a single load pass* would instead make revision inflation glob-order-dependent (the last file parsed silently wins — the diorisis rebuild's `~3 updated` on a clean db, from an adapter minting the same urn thrice). So a urn re-encountered in the same pass is **kept-first**: identical content is an idempotent skip, different content is a `collision` — journaled loudly, counted (`LoadReport#collided`, surfaced as `!N collision`), the first file's content preserved deterministically. The discriminator is purely "already persisted this pass"; a urn seen for the first time this pass revises exactly as before. Adapters should mint unique urns so the seam never fires (diorisis disambiguates upstream's reused `tlgAuthor:tlgId` by a title slug); the seam is the loader-side invariant that no future adapter bug can silently last-writer-wins.
- **Upstream deletions never destroy local data.** Git-based fetch attics the deleted file (§8); the adapter base rediscovers attic documents generically (`Adapter#discover_with_attic` — subclasses implement only `discover`, a urn found both live and in the attic resolves live-wins) and the loader marks them `retired_upstream` — live, searchable, exportable. A retired CTS edition whose live successor (same source, language and work — or the merged work, Livy's per-book `phi00131` into `phi001` — at the same citation) holds a passage leaves search at that citation and stays readable by its urn: a query-side conjunct of the shared visibility rule (`CatalogJoin#succeeded_retired_passage`), no index rebuild. `withdrawn` keeps meaning "absent from canonical entirely".
- **The encoding/bounds belt at the read seam.** Bad upstream bytes are a quarantine, never an abort: `Nabu::Adapters::SourceRead` turns invalid UTF-8 (`utf8_file` / `utf8`, with the opt-in `:severed_tags` repair for TITUS-style multibyte characters cut by a tag), non-NFC text in a non-exempt language (`nfc`, honoring `NFC_EXEMPT_LANGUAGES` and, given the caller's `source:`, `NFC_EXEMPT_SOURCES`) and a byte pointer past its buffer (`slice` — never a short read decoded as if whole) into `Nabu::ParseError`, the loader's per-document net. Two more readers keep big or archived sources on the belt: `utf8_lines` streams a file line by line (each line UTF-8-checked, never slurped — the multi-hundred-MB JSONL case), and `zip_file` + `utf8_member` read a held ZIP and check each member's text under the member's name. It lives under `adapters/`, so the per-source parser closure covers it (an edit re-derives only the adapters that read through it). `test/adapters/source_read_conventions_test.rb` is a ratchet over every adapter file's bare reads, hand-rolled `valid_encoding?` guards and `byteslice` calls (`test/adapters/source_read_baseline.yml`): counts may only fall, so new adapter code reads through the belt and each migration lowers the allowance in the same change.
- **Fetch is separated from parse** so tests never need network and `nabu sync --parse-only` can re-run after parser fixes without re-downloading.
- **Parallel replay: forked parse workers, one writer.** Because parse never touches SQL, `nabu rebuild` (full and incremental) fans an adapter's `#parse` out to a pool of forked workers (`Nabu::ParsePool`) while the loader stays the single writer. Opt-in per adapter (`self.parallel_parse? = true`, declared only after auditing `#parse` as pure per ref — no cross-ref state beyond pure memo caches, no discovery-time handle used at parse time); every other source replays in-process. The loader discovers in full first (workers inherit the adapter as discovery left it), then consumes results **in parse order** through a bounded reorder window, replaying the serial walk's exact call sequence — documents, quarantines, rule skips and attic "superseded" journals at their own slots — so the persisted catalog is byte-identical at any worker count (pinned by `test/store/loader_equivalence_test.rb`). A parse exception crosses the fork as itself and meets the serial rescue discipline at its slot; a worker that dies aborts the load (`Nabu::ParseWorkerError`), never a quarantine. Worker count: `nabu rebuild --parse-workers N`, else `rebuild.parse_workers` in the settings overlay, else cores − 1 capped at 8; `1` is the serial path exactly. Sync stays serial.
- **Parallel translations are a per-source opt-in (P7-4).** `translations: true` in `sources.yml` reaches the adapter through `SourceRegistry::Entry#build_adapter` — the one construction seam sync/rebuild/verify share; no-arg `.new` stays every adapter's contract and the default. A translations-on Perseus additionally ingests the highest `perseus-eng<n>` edition per work as an ordinary document (originals and translations alike, a lower version loads beside the highest when it holds books the loaded editions lack — the coverage rule of `Perseus#kept_editions`: same citation depth, at least half its passages in the new books, at least half their text not already held) (language `eng`, its own edition urn, same license); the shared CTS citation scheme makes passage alignment a pure query (`Query::Parallel`, `nabu show <urn> --parallel [lang]` — suffix-equality pairing, unmatched suffixes shown one-sided). With no language named the view takes the other side of the passage's own pairing, never its own language (among several counterparts English first unless the passage is English, else the original); a cross-source translation link pairs page by page at the translation's own folio marks (`Query::FolioParallel`: a paragraph straddling a page break is shown beside both pages and never chains pages into one run), and a pair known only as whole works says so and opens the other side at a proportional position, marked approximate. A PARALLEL a source states (SuttaCentral's parallels graph, kind=reference edges with a `parallels` clause, read through `Nabu::LinkAliases`: SN 56.11 ↔ d337 → Toh 337) is the last arm (`Query::StatedParallel`, alignment `stated`, role `parallel`): offered after translations and editions, one per language (a stated place first, then not marked resembling, then urn order; the rest named in the note), paired at the statement's own grain — the far side's locator when it names held passages (Derge folio lines `sa275a6` → `:275a.6`, SuttaCentral segment ids), else the whole other text, labelled so — never sentence to sentence; a within-mapping (a sūtra somewhere inside a whole Āgama) states no place and is not offered. ORACC is the second sibling family (P13-4): a translations-on Oracc crawls the official per-text HTML fragments (project-scoped: `Oracc::TRANSLATION_PROJECTS` — SAA-first staging; stage 2 = the full project list since P14-4, the tr-en metadata gate keeping translation-less projects inert) and mints `-en` sibling documents whose passage suffixes are the tablet's own line labels; `Query::Parallel`'s work notion covers both shapes (CTS work prefix + edition slug; ORACC tablet urn + `-<variant>`), and the translation prose carries `license_override: "attribution"` (CC BY-SA project content) while the source stays CC0/open. **The work notion is a registry declaration, not a code chain (P34-0):** what counts as a sibling is the source row's `siblings:` key — `cts` (the dotted-version form) or a list of `"-"`-leading variant-tail patterns (`["-en"]`, `["-(eng|ita|dipl)"]`, the ORACC `["-[a-z]+"]` open run) — compiled by `Query::SiblingFamilies` into the ONE generic matcher `Query::Parallel` consults. The ten per-source frozen regex constants that used to live in `Parallel` (CTS, ORACC, Freising, Damaskini, SuttaCentral, TLA-HF, AES, RIIG, OpenEtruscan+ItAnt, ETCSL — each new sibling shape an owner repro + a code rider through P29/P30/P32) retired into declarations; a declared tail is a **census claim** (no upstream id ends in it — exactly what each constant's comment used to freeze). The live registry holds 18 sibling declarations (as of P78); I.Sicily shows the shape: `["-en", "-it", "-translit"]` — the `-translit` layer sibling (the Latin-script rendering of a Greek-script carving, suffix-equal to the primary, reachable by explicit `--parallel <lang>`, the ItAnt `-dipl` stance) plus the `-en`/`-it` prose translations (whole-text coarse blocks anchored at the primary's first line via a synthesized `corresp`, the ETCSL loose-alignment mechanism). The sibling grammar is a **global installation fact** (`SiblingFamilies.default` reads the installation's own `sources.yml`, not a redirected-catalog config). A tail list compiles under the urn namespace `urn:nabu:<slug>:` unless the row names its namespaces with `sibling_namespaces:` — papyri-ddbdp's translation siblings (`<edition urn>-trans-<translation id>`, `siblings: ["-trans-[0-9A-Za-z.-]+"]`) live under `ddbdp` and `dclp`, so the row declares `sibling_namespaces: [ddbdp, dclp]`.

## 4. Ad-hoc pipeline (design-stage — not yet built)

None of this section exists in code yet — no `nabu adhoc`, no `AdhocPipeline`, no HTR drivers; the shipped intake front door for owner material is `nabu ingest` onto the local shelves (§16). The design stands for the HTR era:

State machine per intake item, manifest-driven (`manifest.yml` tracks state, provenance, model versions):

```
new → pages_added → transcribed → reviewed → committed
                       ↑    ↓ (re-run with different model/params)
                       └────┘
```

- **Intake:** `nabu adhoc new` creates `canonical/adhoc/<slug>/` with `pages/`, `transcription/`, `manifest.yml`. PDFs are exploded to page images (mutool/pdftoppm via shelling out — both fine on macOS).
- **HTR drivers** behind one interface: `ClaudeVision` (API, page image → text, with a second *verification* call that diffs transcription against image and flags low-confidence spans), `KrakenDriver` (local, for trained models e.g. polytonic Greek), `LocalVLM` (OpenAI-compatible endpoint → the DGX Sparks over Tailscale). Driver choice per-item in the manifest. Every transcription file records driver, model id, prompt version.
- **Review:** `nabu adhoc review` generates a static HTML page (image left, editable text right) served from a local port; saved edits write back to `transcription/`. Human sign-off flips state to `reviewed`.
- **Commit:** transcription becomes a canonical document (minted URN `urn:nabu:adhoc:<slug>:<page>`), enters the store through the standard loader. Source images stay forever — they are the actual primary source.

## 5. Storage schema (conceptual)

The DERIVED catalog (catalog.sqlite3 — dropped and regenerated by `nabu rebuild`):

```
sources(id, name, adapter_class, license, license_class, upstream_url,
        enabled, credit, last_ingest_identity,
        last_sync_at, last_sync_sha)   -- enabled is a frozen mirror of the registry's
                                       -- `wired:` flag (the P44-r3b rename; channel-
                                       -- verification semantics per the 2026-08-18
                                       -- ruling — ops.md §1 is the ratified vocabulary
                                       -- table; box enablement lives in
                                       -- local/config/profile.yml via `nabu enable`).
                                       -- last_sync_* are display mirrors — the ledger
                                       -- owns the authoritative pins. credit (020) is
                                       -- the per-source attribution line a grant may
                                       -- require; last_ingest_identity (022) the
                                       -- canonical-cone identity the rows were last
                                       -- ingested from (the nabu-data stale-ingest guard)
documents(id, source_id, urn, title, language, edition, license_override,
          canonical_path, content_sha256, revision, withdrawn, retired_upstream)
passages(id, document_id, urn, sequence, language, text, text_normalized,
         annotations_json, content_sha_raw, revision)
   -- + VIRTUAL generated text_search and content_sha256 (below)
   -- text_normalized stores "" when byte-identical to text (P112-2: the
   -- CJK-majority corpus folds to itself — ~12-18 GB of duplication);
   -- readers use the text_search VIRTUAL generated column
   -- (coalesce(nullif(text_normalized,''), text), migration 037) —
   -- usually selected AS text_normalized so row consumers are unchanged.
   -- The text_normalized diet widens the rule by one class: the one-byte
   -- sentinel "\u0001" when the search form equals SQLite's lower(text)
   -- (ASCII-only, byte-exact); migration 055 re-adds text_search as
   -- CASE '' → text, char(1) → lower(text), else the stored form. The
   -- stored form narrows, the SERVED form is bit-identical, so the
   -- derivability law is untouched; genuine Unicode folds (~53% of rows)
   -- stay stored. Older rows slim in place via the owner-fired
   -- `rake "diet:text_normalized"` (ops.md §8b)
   -- content_sha256 is a VIRTUAL generated column too (migration 056):
   -- the hash is STORED in content_sha_raw as 32 raw bytes (~3.3 GiB
   -- saved against 64 hex chars at ~107M rows) and served as
   -- CASE typeof(raw)='blob' → lower(hex(raw)), else the stored text —
   -- so every reader sees the same lower-case hex, and rows still
   -- holding the older hex TEXT keep serving it unchanged (mixed rows
   -- are legal; the next full rebuild lands the file all-blob). The
   -- loader writes content_sha_raw (Store::ContentHash.stored); a write
   -- through the old name is refused by the engine. documents and
   -- dictionary_entries keep their plain hex content_sha256 columns
provenance(id, passage_id, event, tool, tool_version, model, params_json, at)
   -- "loaded" is journaled at DOCUMENT and dictionary-entry grain only
   -- (P112-2): the per-passage breadcrumb was 95% of the table (~11 GB
   -- with indexes) and is retired — show renders it implicitly; passage
   -- TRANSITIONS (revised/withdrawn/restored) journal exactly as before
enrichments(id, passage_id, kind, model, model_version, payload_json, at)
   -- meter scansions today (P44-7, §6); embeddings live in
   -- vectors.sqlite3 keyed by (model, urn) (P93-4)
language_names(id, dictionary_id, lang_code, name, occurrences)
   -- P18-4: the derived language-name census — what kaikki's descendants
   -- nodes call each lang_code, counted RAW per reflex-bearing dictionary
   -- (written wholesale by DictionaryLoader; the read side filters wrapper/
   -- placeholder names and takes the mode). Feeds `nabu language`.
language_records(id, lang_code, kind, body, source)
   -- P19-1: the derived index of the local/shelves/local-language dossier shelf
   -- (§16) — one row per (code, kind) lane as the dossier currently states
   -- it (curated name/family/context + front-matter extras + accretion
   -- sections), `source` the per-record provenance ("dossier", "iecor",
   -- "liv"). Replaced per code by LanguageDossierLoader at every
   -- local-language sync/rebuild (and incrementally by the LanguageShelf
   -- accretion path). Feeds `nabu language` ahead of the transitional
   -- ledger notes below.
source_stats(id, source_id, live_documents, live_passages, withdrawn_documents,
             retired_documents, license_overrides_json, updated_at, note,
             license_override_passages_json)
source_stats_languages(id, source_id, language, documents, passages)
   -- P42-0: the write-time census behind status/list/axis/language. The
   -- loader applies each document's delta in the SAME transaction as the
   -- document write; rebuild re-derives wholesale; `nabu health` (D42-a)
   -- holds a rotating source against its true counts — a write path that
   -- bypasses the loader is a bug the drift probe catches. No stored
   -- global row: the roll-up is SUM over per-source rows. Readers
   -- feature-detect the table (pre-019 catalogs fall back to live
   -- aggregates unchanged). Migration 065: license_override_passages_json
   -- is the passage grain of the override mix — sorted [override class,
   -- passage language or null, count] triples over the live passages of
   -- live overridden docs; NULL = not derived yet (added empty; the loader
   -- leaves NULL alone, derive! and `rake builders:override_passages` fill
   -- it). The status readers sum it instead of walking those passages per
   -- call (44 s at 1.29M overridden docs), keeping the live walk only for
   -- a source whose row is still NULL.
source_aggregates(id, source_id, documents_count, passages_count,
                  fts_member_count, fts_behind, last_index_refresh_at,
                  vector_coverage_count, updated_at)
   -- Migration 054 (Store::SourceAggregates): O(1) per-source accounting.
   -- Counts move by the source_stats maintainer's own delta in the same
   -- document transaction (and re-derive with SourceStats.derive!);
   -- fts_behind is set by the Loader inside the transaction that moves an
   -- index-visible row and cleared, with fts_member_count, by the index
   -- refresh CALL SITES (sync reindex, the wave, incremental refresh, and
   -- after every full Indexer.rebuild!) — never inside the index-core
   -- files, which write no catalog row. Derived: rebuild re-derives every
   -- column; `rake aggregates:backfill` populates a pre-054 catalog.
   -- vector_coverage_count is written ONLY by the explicit embed census
   -- (`rake aggregates:embed_census`: live passages holding a vector for
   -- the model, presence only) — never by sync or rebuild, since
   -- vectors.sqlite3 outlives rebuild; NULL after a rebuild until the
   -- census runs again. `rake boards:check` carries the embed-staleness
   -- probe (newest embed stamp vs the newest source addition).
place_index(gazetteer, place_id PK, title, lat, lon, place_types_json,
            time_periods_json, position, accuracy)
place_index_names(gazetteer, place_id, name_key)
   -- P45-6: the derived place index (migration 021, Store::PlaceIndex) —
   -- a gazetteer dump projected wholesale at sync/rebuild time (the
   -- adapter-declared place_index_producer seam, the P44-7
   -- enrichment-producer shape) so `nabu place` / the show findspot line
   -- / MCP nabu_place stop re-parsing the 129 MB Pleiades dump per
   -- invocation (measured: 4.7 s + 3.7 GB RSS → 4 ms). MULTI-GAZETTEER
   -- since P63-3 (migration 025): keyed (gazetteer, place_id) —
   -- `pleiades:912855`, `tm:2788`, `cigs:…` — and each gazetteer's
   -- derive supersedes ONLY its own rows. accuracy (028, P76 U-4) is the
   -- CIGS 0–3 coordinate-accuracy grade, nullable, cigs-slice only.
   -- An exact-NAME lookup on the place card searches Pleiades and the
   -- slices in Query::Place::NAME_GAZETTEERS (the `syriaca` slice — the
   -- Syriac Gazetteer's Syriac/Arabic/English toponyms), each only where
   -- derived; every other slice answers by ref (`tm:2788`) or by its
   -- place URI (http://syriaca.org/place/78) only.
   -- name_key rows are the exact-match keys (whole title + "/"-variant
   -- segments, Unicode-case-folded IN RUBY at derive time — SQLite
   -- lower() is ASCII-only; Nabu::Pleiades.title_keys is the one shared
   -- relation, so the index and the in-memory dump path cannot diverge).
   -- Deliberately surrogate-key-free: re-deriving the same dump is
   -- row-identical (test-pinned). Readers feature-detect a POPULATED
   -- index (Pleiades.load_default(catalog:)) and fall back to the direct
   -- dump load while it is underived — an empty table never reads as an
   -- empty gazetteer.
   -- The card's three holdings lanes read partial indexes (migration
   -- 060), never the documents table: documents_place_pleiades_index
   -- (the captured $.place.pleiades), documents_findspot_text_index (the
   -- lowercased findspot texts of id-less documents — the unlinked tail's
   -- substring match scans this narrow index, ~30 MB) and
   -- document_axes_place_ref_index (place_ref, document_id). Each lane
   -- reads its table alone and resolves source slugs after: joined to
   -- sources, the planner walked every document source by source.
place_crosswalk(source, gazetteer_a, id_a, gazetteer_b, id_b, ...)
   -- P63-5 (migration 026): asserted equivalences BETWEEN gazetteer
   -- namespaces, as DATA with provenance — never inferred; each
   -- asserting shelf's derive owns its slice wholesale (the place_index
   -- per-gazetteer contract). Read by `--place` identity expansion and
   -- the place card's "= tm:…" lines (§14). The tm→pleiades slices
   -- `edh` + `pleiades` are DERIVED by Nabu::TmPleiadesCrosswalk from
   -- two held files — EDH's geography sidecar (canonical/edh/geography/,
   -- CC BY-SA 4.0: a public export of `edh` rows carries BY-SA +
   -- attribution) and the Pleiades dump's Trismegistos backlinks — one
   -- row per TM place: EDH's per-feature plurality, EDH winning
   -- disagreements, the dump filling the rest, ambiguous claims
   -- withheld (censused). Run by the edh and pleiades place-index
   -- producers (sync + rebuild replay); each finds the other input as a
   -- canonical/ sibling.
document_facets(document_id, facet, value, ...)
   -- P17-2 (migration 009): categorical document facts — genre,
   -- province, material, object type — an OPEN facet vocabulary (a new
   -- facet is new rows, never a migration), behind
   -- `search --type/--province/--material`. The `kind` facet (P99,
   -- owner-ruled 2026-09-13) rides the same rows: Store::KindBuilder normalizes each
   -- ruled source's genre-shaped facet (or applies its whole-source
   -- declaration) onto the ruled cross-corpus class list
   -- (config/kind_classes.yml + kind_map.yml), multi-label, raw
   -- upstream value preserved per row. Three catalog-only walkers serve
   -- sources with no genre field: `tlg-concordance` (a Greek CTS
   -- edition takes the genre glaux, diorisis or cllg-freed records for
   -- its TLG author.work id, folded by the witness's own rule; a
   -- witness sync re-projects its targets), `document-title` (the
   -- title is the label — Corpus Corporum) and `cdli-related` (a tablet
   -- takes the genre of the CDLI record its metadata "related" links,
   -- folded by CDLI's rule; a CDLI sync re-projects it — the MTAAC
   -- gold corpus); behind `search --kind` (family
   -- prefix matching) and the show card's kind line. Rows arrive by
   -- TWO lanes (both Store::FacetBuilder, both drop-and-reproject):
   -- the adapter-emitted metadata_json "facets" key, and — P104-1,
   -- under the aggressive-mining ruling (2026-09-26) — the config/facet_map.yml
   -- metadata-field projections (Nabu::FacetMap: per-source
   -- declarations of which plain metadata_json fields project as which
   -- facet, values verbatim, arrays one row per element), so a source
   -- whose axis-shaped fields already ride the catalog facets without
   -- an adapter change or a canonical re-parse (okhc's 1.2M corpus
   -- labels, seal, rsti, coptic-scriptorium). The drop half never
   -- touches the `lect` facet (Store::LectFacets' own rows, with
   -- lect_stats derived beside them — FacetBuilder::FOREIGN_FACETS).
   -- A sync's post-load lanes refresh the synced source's lect slice
   -- right after, on every load, a no-op one included
   -- (LectFacets.refresh_source!, its census keys re-counted exactly), so
   -- the sync's staging line reads new documents — and documents an
   -- override added since the last load stages — staged. That line counts
   -- documents on stage-bearing codes that carry no stage.
passage_facet_values(id, source_id, facet, value, ref)
passage_facets(value_id, passage_id)          -- WITHOUT ROWID, PK (value_id, passage_id)
   -- Migration 045: the passage-grain facet surface — claims upstream
   -- makes per ARTICLE (sillok's 분류 subject classes, ITKC's 문체분류
   -- genre classes; designed for per-passage entity tags — person/place/
   -- book names with authority refs — at tens of millions of rows).
   -- Dictionary-encoded: passage_facet_values holds each distinct
   -- (source, facet, value, ref) once (sillok's 899,669 pairs fold to
   -- 216 values); passage_facets is two integers per tag, its primary
   -- key the filter index. Written by Store::PassageFacetBuilder from the
   -- loaded passages' annotations_json under config/facet_map.yml's
   -- per-source passage_fields (same FacetMap, sibling key to fields):
   -- strings, numbers, arrays, and {"value", "ref"} entity objects,
   -- verbatim. Wholesale per source (values are source-scoped, so a
   -- slice drops by value range), riding both rebuild flavors,
   -- builders:refresh and the post-load sync refresh. Read by the shared
   -- facet filter: a facet NAME is one axis across both grains, so
   -- `search --facet NAME=PATTERN` (and --type for genre) admits the
   -- document facet rows OR the passage pairs carrying it — the pattern
   -- scans only the value dictionary (value or ref), the pairs answer by
   -- primary key.
   -- First entity producer: the NIKH index markup (NikhXmlParser,
   -- opt-in entities: per adapter — sillok/sjw/goryeosa/goryeosa-jeoryo/
   -- bibyeonsa): each typed <index> tag in a leaf's paragraphs becomes a
   -- compact {"value", "ref"?, "surface"?} record under its kind
   -- key (persons/places/books/eras/offices/orgs — the DTD's closed
   -- p.index vocabulary mapped whole), refs "nikh:" + upstream's own id;
   -- one record per distinct record per passage (repeats live in the
   -- text); sjw persons and books are valued by upstream's normalized @name. Leaf
   -- text stays byte-identical. The id-bearing sources also derive
   -- person-index slices from those records (Nabu::NikhPersons: authority
   -- = source slug; `nabu person nikh:<id>` fans out across them).
   -- The TOKEN lane (facet_map token_fields, same tables): a CoNLL-U MISC
   -- key on the stored tokens ("tokens"[]."misc") projects each of its
   -- comma-separated values as a passage facet value — first producer
   -- DCS's WordSem sense ids (531,573 gold tokens, 20,158 ids, census of
   -- the box's tree 2026-10-22), facet "sense", ref the dcs-senses entry
   -- urn (urn:nabu:dict:dcs-senses:<id> — upstream's readme: WordSem ids
   -- are word-senses.csv's first column). Multi-id tokens keep every id.
   -- GRAIN, deliberately: the pair says which PASSAGE cites a sense; the
   -- surface has no token slot, so `nabu sense` (Query::Senses: id, or a
   -- name/gloss resolved to entry urns in the shelf, then the pair
   -- ranges) and `show --senses` read WHICH token from the listed
   -- passages' own stored tokens — at most --limit passages parsed, never
   -- a scan. `concord --sense` (Query::SenseConcord) does the same for its
   -- lines, the keyword cut at the citing token's own written occurrence;
   -- with --lemma it parses the sense's passages up to the concordance's
   -- pool (2,000) to count the lemma's, a floor past it. A token-grain
   -- table (position, sense) would be a new migration; nothing needs it
   -- yet.
passage_entity_names(id, source_id, type, text, identity, key, ref, subtype, search_key)
passage_entities(name_id, passage_id)         -- WITHOUT ROWID, PK (name_id, passage_id)
   -- Migration 049: the inline-entity index — the "entities" passage
   -- annotation (names marked INSIDE the text: EpidocParser::InlineLayer's
   -- persName/placeName/name spans on the Perseus editions, CopticTtParser's
   -- entity spans with Wikification identities, the DHARMA Deccan
   -- person/place tags; okhc's <ner_TYPE> spans from the deposit's
   -- parallel body_xml/title_xml, at LINE grain — no offsets), whose
   -- typed record shape the facet lane's
   -- {"value","ref"} rule does not carry. Same dictionary encoding: one
   -- name row per distinct verbatim record per source, plus search_key —
   -- text/identity/key/ref each folded (Normalize.fold_diacritics +
   -- Unicode case fold, language-neutral) and joined by U+001F, so a
   -- folded-query LIKE over the small dictionary meets the index on both
   -- sides. Written by Store::EntityIndex over the explicit roster in
   -- config/entity_index.yml (a rebuild probes only those slices — ~5 s
   -- for the 2026-10-21 census of 75,974 passages / 318,542 pairs /
   -- 108,939 names), riding both rebuild flavors, builders:refresh and the
   -- post-load sync refresh; a builder file (builders digest). Read by
   -- `nabu entity NAME` (Query::Entities: absent/unbuilt index = an honest
   -- hint, never a scan). For a name written as a word, `nabu entity` and
   -- the MCP nabu_entity answer through Query::NameForms instead: this
   -- index (the marked lane, looked up by the name and every listed form)
   -- unioned with the lemma lane (passage_lemmas by lemma_folded) and the
   -- form lane (one FTS5 MATCH over the asked form plus every form
   -- lemma_forms attests for the name), counted exactly through the
   -- catalog's visibility rule — index reads only, no new table.
   -- `nabu show --entities` reads the shown rows' annotations directly and
   -- needs no index.
passage_loans(code_key, passage_id, code, document_id, source_id, tokens)
                                              -- WITHOUT ROWID, PK (code_key, passage_id, code); index (source_id)
   -- Migration 062: the loans posting — the per-passage "loans"
   -- annotation ({code => token count}, CopticTtParser) at one row per
   -- (code, passage): code verbatim, code_key its downcase (the facet's
   -- case-insensitive rule), so a code's passages are one sorted key
   -- range. Written by Store::LoanIndex over its explicit roster
   -- (LoanIndex::SOURCES — coptic-scriptorium, the only source carrying
   -- the layer), riding both rebuild flavors, builders:refresh and the
   -- post-load sync refresh; a builder file (builders digest). Read by
   -- the term-less `search --loans CODE` browse library-wide and by
   -- `list SOURCE --loans [CODE]`; an absent or empty table keeps the
   -- read-in-place path (below, "The loans facet").
entry_facet_values(id, source_id, facet, value, ref)
entry_facets(value_id, entry_id)              -- WITHOUT ROWID, PK (value_id, entry_id); index (entry_id) (049)
   -- Migration 046: the same mold at DICTIONARY-ENTRY grain — the
   -- categorical claims upstream makes per entry (JMdict's <field>
   -- domains, <misc> usage marks, <dial> dialects and <lsource> donor
   -- codes; WOLD's Semantic_field / Semantic_category / Borrowed status;
   -- TLS's word→concept assignments, ref = the concept uuid). The
   -- adapter emits them as DictionaryEntry#annotations; the loader stores
   -- them in dictionary_entries.annotations_json (canonical JSON, NULL
   -- when none — the common case, never fetched by the builder; part of
   -- the entry's content sha only when present, so annotation-less
   -- shelves keep every stored sha). Store::EntryFacetBuilder projects
   -- them under facet_map.yml's per-source entry_fields (third sibling
   -- key; PassageFacetBuilder's value rules, shared), reading annotated
   -- entry ids then their JSON in primary-key slices (million-entry
   -- shelves never load whole). Lifecycle: both rebuild flavors,
   -- builders:refresh, and the post-load sync refresh under the
   -- dictionary-stats gate (withdrawals included). Read by `nabu define
   -- --facet NAME=PATTERN` (Query::Define#run facets:): entries whose
   -- value or ref matches, AND across facets. Migration 049 adds the
   -- (entry_id) index for the reverse probe: every define card (and
   -- `show` on an entry urn) prints the entry's own "facets: name=value
   -- · …" line; a catalog without the index never scans the pairs — an
   -- annotated entry's card says the facets are not indexed yet.
   -- A KEYED rule (entry_fields {facet, keys: SCHEME}) also mints
   -- derived comparison keys beside the verbatim value, under
   -- <facet>_key (strict) and <facet>_loose_key (fallback tier) — today
   -- Lane's root heading under Nabu::ArabicRoots (§11, the root link),
   -- and every Wiktionary shelf's headword romanization under
   -- Nabu::RomanizationKeys (the parser keeps kaikki's `forms` tagged
   -- exactly "romanization" as the entry's "romanization" annotation),
   -- which `define` probes so a word in Latin letters reaches a headword
   -- in another script (matar → ματαρ), the card naming the match.
   -- A fold, not an upstream claim: the card hides them.
   -- A source key carrying "*" is a slug PATTERN ("wiktionary-*"),
   -- entry grain only: it rules every catalog source it matches, merged
   -- under the source's own rules.
kind_stats(source_id, head, documents)
   -- P99 (migration 032): the kind axis' precomputed census — per
   -- (source, class head) distinct documents + a NULL-head per-source
   -- total, written by KindBuilder in the projection pass (the P42-0
   -- write-time-census stance), read by `nabu kind census`. An OPEN
   -- vocabulary (kind_map `vocabulary: open` — eebo-tcp's LCSH subject
   -- headings) folds an uncovered value to NO kind row instead of the
   -- `unmapped` bucket; the miss is censused here instead, under the
   -- reserved `uncovered:` head prefix: `uncovered:<raw>` per uncovered
   -- value (distinct docs) + the bare `uncovered:` per-source total
   -- (docs carrying any). No class name may carry a colon (load-time
   -- guard); Query::KindCensus counts these apart from every head and
   -- serves `nabu kind census --uncovered` from them (no facet scan).
lect_stats(kind, key, documents, ...)
   -- P58 rider (migration 023): the precomputed lect census behind the
   -- language card's stage ladder — derived by Store::LectFacets in the
   -- same breath that writes the lect facet rows (the P42-0
   -- write-time-census stance), so the numbers can never drift from the
   -- facet they summarize.
lemma_rollup(lemma, language, century, basis, grade, source_id, occurrences, documents,
             occurrences_once, documents_once, stage, tokens, layer_source_id)
language_curve(language, century, basis, source_id, documents, passages)
language_mix(document_id, source_id, urn, languages, language_count, switches)
   -- P121-2 (migration 038): the lemma attestation instrument, written by
   -- Store::LemmaRollup. lemma_rollup counts passage attestations of each
   -- FOLDED lemma (passage_lemmas grain) per passage language, century,
   -- date basis, grade (gold | silver — the passage_lemmas tier) and
   -- source; language_curve counts documents + passages per language and
   -- century; language_mix is one row per live document (sorted passage-
   -- language inventory, adjacent-passage switch count). century = the
   -- signed century index of the document's date-envelope MIDPOINT
   -- (astronomical-year arithmetic, so the missing year 0 cannot skew a
   -- BCE/CE straddle), NULL when undated; basis = the envelope's
   -- date_class (artifact | attributed | composition | lifetime | edition | silver — a silver
   -- estimate dates only documents no upstream row dates). The lemma rows join the
   -- fulltext file's passage_lemmas to the catalog through a scoped
   -- ATTACH — grouped INSERT-SELECTs, no per-row Ruby. A wholesale build
   -- reads in PIECES (runs of whole sources, or one big source's document
   -- ranges; about 4 million lemma rows each, driven in passage order)
   -- into a connection-scoped shadow table outside the write window,
   -- printing one line a piece, then swaps the shadow in with one
   -- transaction in the window; a stop before the swap leaves the last
   -- build's rows, and a source written meanwhile is read again inside
   -- the swap. The one-statement form read in lemma order and ran past
   -- 54 minutes on the library of 2027-01-02. Built
   -- wholesale behind the index in both rebuild flavors and last in
   -- `builders:refresh`, per source after every sync, lemma rows again
   -- after `lemma-enrich --index-only` and after the rebuild's own
   -- silver projection stages; read by `nabu lemma` and
   -- `nabu language --curve/--mixing`, which answer an absent or unbuilt
   -- rollup with the refresh hint, never a scan. occurrences_once /
   -- documents_once (migration 057) leave out the passages the
   -- same-sentence link discounts (below) — what library-wide gold
   -- figures read; occurrences / documents stay every copy (the
   -- per-source desk view). NULL = built before 057; the data builders
   -- reading them refuse with the refresh hint.
   -- stage (migration 067): the attesting document's lect stage, the
   -- anchor:stage head of its materialized lect resolution (grc:koi,
   -- lat:cla; variety/script/ortho dropped), carried only when the
   -- passage language is the document's own code or the stage's anchor;
   -- NULL = unstaged. Part of the natural key.
   -- tokens (migration 068): the running words — every token carrying
   -- the lemma, a repeat inside a passage counted each time — the sum of
   -- the fulltext passage_lemmas.tokens column (each index row keeps the
   -- count of its lemma's tokens in the passage; a token whose lemma
   -- carries no letter or digit, punctuation, counts 0). NULL when any
   -- index row of the cell lacks the count (an index built before the
   -- column; it arrives with the next full rebuild).
   -- layer_source_id (migration 069): the source that ASSERTED the cell's
   -- attestations when it is not the passage's own — a lemma layer
   -- (Store::LemmaLayers, the passage_lemmas note in this section); NULL
   -- = the passage's own source. Part of the natural key, so a layer's
   -- attestations never merge into the passage source's cell; source_id
   -- stays the passage's source (the documents are there). Every reader
   -- that screens or labels by licence (the mul/lemma-frequencies and
   -- reflex-chains builders, `export lemmas`) takes the cell's class as
   -- the stricter of its source's and its layer's
   -- (Query::LemmaLayers.class_expression) and credits the layer; the
   -- `nabu lemma` card credits the layer in its top sources.
lemma_denominators(language, century, basis, stage, grade, source_id, attestations,
                   attestations_once, tokens, layer_source_id)   -- index (language, grade, century)
   -- Migration 067: the per-million denominators of `nabu lemma`,
   -- nabu_lemma and `export lemmas` (century_words) — lemma_rollup's
   -- occurrences (and occurrences_once) summed over every lemma of a
   -- cell, written right after the rollup by the same builder (wholesale
   -- and per source), so numerator and denominator share one grain: a
   -- word is one lemma attestation, one distinct lemma in one passage.
   -- A few thousand rows; the card reads them by index, never by summing
   -- the rollup at question time. tokens (migration 068) sums the
   -- rollup's tokens the same way (NULL unless every row counted): the
   -- running-word denominator. The card divides tokens by tokens when
   -- every row in scope carries them, and otherwise stays on the passage
   -- unit for the whole card and says so.
century_words(century, document_language, language, license_class, source_id,
              documents, passages, words)   -- index (language, century)
   -- Migration 072, written by Store::CenturyWords: the words of the
   -- dated library per century, the denominator of `vocab --by-century`'s
   -- rate per million (and nabu_concord's by_century). A word is a token
   -- of the full-text index: the text column's count in the index's
   -- document-size record (passages_fts_docsize, first varint of sz,
   -- decoded in SQL), joined by passage id (contentless identity; a
   -- legacy index builds nothing). The numerator is the same index's
   -- per-token record (fts5vocab, instance grain) for one word or one
   -- prefix, so both sides share one tokenizer. The century is the
   -- command's own bucket — the earliest year of each upstream
   -- document-grain date row, an edition's print year only when nothing
   -- else dates the text, silver never — read from the one dataset both
   -- use (CenturyWords.dated_dataset); century 0 holds the documents
   -- Store::CenturyPlacement places in no century (a range over two
   -- centuries, a work dated only by its author's era, a document
   -- config/century_placement.yml names), the command's "not placed" row. language is the passage's code,
   -- document_language the document's (--lang keeps rows where both are
   -- the code, as the numerator does). Re-derived wholesale behind the
   -- lemma rollups in both rebuild flavours and every builder refresh
   -- (`rake builders:century_words` alone), per source after a sync; an
   -- empty table is said plainly by the command, which then scans
   -- nothing for a rate.
passage_strata_cells(id, source_id, language, century, script, ocr, license_class,
                     unproofread_document, unproofread_page, population, pooled)
passage_strata(cell_id, pool_rank, urn)   -- index (cell_id, pool_rank)
passage_strata_documents(source_id, license_class, ocr, unproofread)
passage_strata_stamps(key, value)
   -- Migration 073, written by Store::PassageStrata: the prepared strata
   -- `export passages --stratum` draws from. Every live passage falls in
   -- one fine cell keyed by everything the sample's strata and filters
   -- read (source, language, envelope-midpoint century, dominant script,
   -- raw-OCR flag, effective licence, the two ProofreadPage flags), so any
   -- cell the command forms is a union of fine cells. Each fine cell keeps
   -- its population and a pool: the passages of lowest seed-independent
   -- pool rank (sha256("pool:<urn>"), 60 bits), at most 2,000 per cell.
   -- A draw takes the 2,000 lowest pool ranks over the union (the bottom-k
   -- sketch merge: exactly the union's own bottom-2,000, a uniform subset)
   -- and from them the quota lowest by sha256(seed:urn) — uniform, so the
   -- rows' weights stay exact; a cell under the cap is held whole and
   -- draws exactly what the full scan draws. passage_strata_documents
   -- holds the document counts of the manifest notes. The stamps (per
   -- source what it holds — live document and passage counts from
   -- source_aggregates and its last replay, never its sync time; the
   -- passage high-water mark, a checksum of the document-grain dates, the
   -- builder's code digest, the cap) are compared before every draw. A
   -- sync whose load changed anything the strata read drops that source's
   -- stamp (the sync runner calls PassageStrata.source_changed!); a sync
   -- that changed nothing leaves the build current. Any difference, an
   -- absent build, or a quota above the cap sends the command to its full
   -- scan, and it says why, naming the stale sources and how many of all.
   -- Wholesale in the full rebuild behind the century words; per moved
   -- source in the incremental (on the century words' trigger) and in
   -- `rake builders:passage_strata` (FULL=1 wholesale, WORKERS=n). The
   -- sources are read in forked workers (Nabu::ReusePool, cores − 1, at
   -- most 8), largest first, with this process the one writer.
same_sentence_links(passage_id, source_id, language, group_key, words, gold_lemmas,
                    linked, counted)   -- index (language, group_key)
   -- Migration 057, written by Store::SameSentenceLinks: the "same
   -- sentence" link between sources. The same hand-annotated sentence
   -- is held in more than one source (GLAUx absorbed PROIEL, AGDT,
   -- Gorman, Pedalion and Harrington trees; ud's PROIEL treebanks are
   -- conversions of proiel). Nothing is deduplicated across sources —
   -- every source keeps and shows its own copy, search and per-source
   -- counts read every copy — but LIBRARY-WIDE gold totals and the
   -- published gold-lemma frequency tables count a linked sentence ONCE.
   -- A gold sentence = a live passage with >= 1 gold passage_lemmas row
   -- (the per-passage tier, so GLAUx's manual sentences count and its
   -- automatic ones never link). Group = (passage language falling back
   -- to the document's, sha256 head of the KEY TEXT): the stored search
   -- fold (passages.text_search — the language's own fold) with every
   -- \p{P}/\p{S} character (and the U+02BC elision apostrophe) turned to
   -- a space and whitespace collapsed. Only cross-source groups get rows.
   -- An identical key is necessary, never sufficient: within a group,
   -- copies link only when they are one TEXT — one work in one witness
   -- (Store::SentenceIdentity). Each copy carries identity tokens from
   -- the held data (the PROIEL sentence id proiel and ud's Greek/Gothic
   -- PROIEL conversions share; the CTS work of glaux urns, ud's Perseus
   -- sentence ids and LASLA codes; birch-bark letter numbers; Rigveda
   -- hymns; Pyramid Text spell + pyramid; Sumerian composite titles;
   -- the CDLI P-number of one cuneiform tablet, which an Oracc
   -- single-tablet edition and the MTAAC annotation of it share) or
   -- declared in config/same_sentence.yml `identity: texts:` where the
   -- data cannot say it (aes/tla-hf as one TLA export, dcs/ud Vedic,
   -- rem/ipchg, the Bibles' editions, the St Gall Priscian glosses, the
   -- Íslendinga sögur editions); copies sharing a token, transitively,
   -- form one component, decided alone. The critical editions of a work
   -- are one text; a manuscript is its own witness (Marianus vs
   -- Zographensis, a Qumran scroll vs the Leningrad codex), and one
   -- formula in two works (Iliad/Odyssey, two charters) is two
   -- sentences — recorded linked = false, every copy counted.
   -- linked = the component spans sources and its key holds >= 5
   -- whitespace words (MIN_WORDS: one- to four-word formulas recur
   -- independently; shorter matches are recorded linked = false, every
   -- copy counted, so the floor's residue is measurable; unspaced
   -- scripts measure one word and never link — declared coarseness).
   -- One exemption: a component whose copies share a TABLET token links
   -- at any length (SentenceIdentity.exemplar?) — the match is made
   -- inside one witness read twice, where an identical short line is the
   -- same line, and an Ur III account is mostly lines of one to four
   -- words. counted = false marks a
   -- discounted copy: config/same_sentence.yml declares the source
   -- precedence (origin treebank > republication > collector: proiel,
   -- torot, llct1, then ud, then glaux; then etcsl, oracc, mtaac; unlisted
   -- sources below, slug order); the top source's copies count, a lower source's copies are
   -- discounted up to the largest copy count already counted (lowest
   -- passage ids first), so a component counts max(copies per source).
   -- A source listed under the config's `editions` (ud, oracc) holds one
   -- text in several collections of its own and counts per EDITION (the
   -- document urn less its last segment: ud's treebank, Oracc's project),
   -- each edition a holder of its own — Herodotus in both of ud's Greek
   -- treebanks counts once; an unlisted source's copies count together
   -- (a Bible's parallel verses stay two sentences).
   -- words / gold_lemmas are the copy's key length and gold
   -- passage_lemmas rows at build time. Cost: one keyset-paged pass over
   -- the gold passage_lemmas rows (passage_id index), a primary-key hop
   -- per gold passage, one fold + sha256 each into a temp table, one
   -- grouped query — linear, no pairwise compare. Rebuilt wholesale at
   -- the head of every wholesale lemma-rollup run (both rebuild flavors,
   -- builders:refresh, `rake builders:same_sentence`, which also prints
   -- the per-language measure — groups, linked sentences, discounted
   -- copies with their words and gold lemma rows, short matches, matches
   -- that are not one text); a sync
   -- re-derives its source's rollup rows against the standing links.
   -- Readers: lemma_rollup's *_once columns → mul/lemma-frequencies
   -- (Occurrences/Documents, census `same_sentence_occurrences_not_counted`)
   -- and mul/reflex-chains (Attested), both stating the rule in their
   -- README; the site census's gold_lemmas (less the discounted copies'
   -- gold rows, `gold_lemmas_copies_not_counted` beside it). Not
   -- deduplicated (per-source or single-source by design): search,
   -- `nabu lemma` per-source rows, the research lemma export,
   -- grc/form-lemma (glaux alone). The fulltext lemma_frequencies table
   -- (vocab denominators, etym attested_count, language-card gold
   -- totals) still counts every copy.
sign_concordances(oid, scheme, key, value, asset, via)   -- index (oid)
   -- Migration 051: the concordance assets riding in the held OSL repo's
   -- 00etc (Wikidata printed-list concordances — Labat, AKS, ATU1 and
   -- twenty more — the oid-keyed AKS table, MZL↔KWU, PGSL, eBL sign
   -- names, Wikidata item ids, the Attinger / short-form / ŋ-less value
   -- maps) joined onto the OSL @oid ids. Written by Store::SignConcordances
   -- (f(canonical/osl), drop-and-reproject; both rebuild flavors + the osl
   -- post-sync hook — the hiero_postings mold; a builder file). Every
   -- source row joins or is censused with a reason in the builder's
   -- summary. Read by the cuneiform sign card (`nabu char`, MCP
   -- nabu_char) as one indexed lookup per card — the additive
   -- `concordances` key of the frozen sign-card contract.
sign_search(script, kind, key, sign, glyph, field, text, depth, weight)   -- index (kind, key)
sign_search_stamps(key, value)
   -- Migration 076: every held sign filed under what it is made of
   -- (kind component: the BabelStone description sequences followed
   -- through component-of-a-component with KRADFILE beside them; the
   -- atoms of every OSL compound name; the hieroglyph codes a Unikemet
   -- description names), what it means (kind sense: one row per folded
   -- gloss word — Unihan, KANJIDIC2, Baxter–Sagart, TLS concepts, the
   -- CDLI reading glosses, the Sumerian Wiktionary shelf, Unikemet's
   -- function and the head of its description) and how a Han character
   -- is read (kind reading, field = cantonese | korean | vietnamese |
   -- middle-chinese | old-chinese — Cantonese from canonical/unihan's
   -- Readings file, which the unihan shelf does not carry). Script
   -- "letter" holds a letter's descent across scripts (kind descent-up,
   -- key = the child, sign = the parent; kind descent-down, the reverse;
   -- field = descendants | prose; text = the edge as JSON with the shelf,
   -- entry and urn it was read from) — every step an English Wiktionary
   -- character entry states (Translingual and every held language
   -- section), read by Store::SignSearchDescent from each wiktionary-*
   -- shelf's held file (the shelves keep descendants flattened) with the
   -- grammar of Nabu::LetterDescent; no table and no migration of its
   -- own. weight = the
   -- glyph's character postings when built (the order of a long list).
   -- Written by Store::SignSearch wholesale (both rebuild flavours after
   -- the index, builders:refresh, `rake builders:sign_search`; a builder
   -- file): staged in a temporary table, counted, and only a non-empty
   -- stage replaces the index, in one transaction inside the catalogue
   -- write window. Read by Query::SignSearch through the sign lookup's
   -- lenses (`nabu char --as component|sense|<language>`, MCP nabu_char,
   -- the sign screen) — one indexed read per search.
sign_list_entries(list, script, number, number_key, codepoint, name, value, fields, attestations, position)
   -- index (codepoint), (number_key)
   -- Migration 080: every sign of every held per-system sign list
   -- (Nabu::SignLists — SigLA's Linear A list read from
   -- canonical/sigla/database.js, the Raetic and Lepontic Character
   -- pages of the tir-characters and lexlep-characters modules), one row
   -- per (list, sign): its number as the list writes it and folded for
   -- lookup, the Unicode code point it is encoded at (by the held UCD's
   -- names), its name, value, the list's other facts (a JSON array of
   -- [label, value]) and its count in the list's own corpus. Written by
   -- Store::SignLists through Store::BuilderWrite as one step of the sign
   -- search build (so `rake builders:sign_search` and every builder pass
   -- pick a new list up; a builder file). Read by Query::SignListFacts —
   -- the Unicode card's additive `sign_lists` key and the sign lookup's
   -- sign-list lens (a list number no Unicode character encodes).
   -- the sign screen) — one indexed read per search; the letter rows by
   -- Query::LetterDescent (`nabu char --descent`, the tool's `descent`,
   -- the Descent screen) — one indexed read per step of the walk.
han_keys(codepoint, field, value, key)   -- index (field, key), (codepoint)
   -- Migration 075: the Unihan fields the dictionary shelf leaves out —
   -- kKangXi, kHanYu, kMorohashi, kSBGY, kGSR (dictionary positions),
   -- kPhonetic, kCangjie, kFourCornerCode (structure keys), kCantonese —
   -- one row per item, with the item folded for lookup. Written by
   -- Store::HanKeys (f(canonical/unihan), drop-and-reproject; both
   -- rebuild flavors + the unihan post-sync hook; a builder file). Read
   -- by the Han card (the additive `unihan_keys` key) and by the sign
   -- lookup's han-index lens ("Morohashi 14913", "GSR 535a").
tier_runs(lo, hi, source_id, slug, passages)   -- pk lo
tier_runs_stamps(key, value)
   -- Migration 077: each source's runs of passage ids — the full-text
   -- index's rowid — up to the build's high-water mark: a run [lo, hi]
   -- holds passages of one source and of no other (a document a revision
   -- extended at the tail is cut passage by passage, so the runs are
   -- exact); the stamps hold the mark, the row format (TierRuns::FORMAT,
   -- raised only when what a row means changes — an edit to the builder
   -- leaves a build usable) and the date.
   -- No tier column: a reader looks each run's slug up in the registry.
   -- Written by Store::TierRuns (rebuild! wholesale in the full rebuild;
   -- refresh! — the passages above the mark filed onto the runs — in the
   -- incremental rebuild, builders:refresh and `rake builders:tier_runs`;
   -- a builder file). Read by every search lane through
   -- Query::TierScope.bounded (§5, "Index tiers").
findspot_texts(source_id, folded, documents)
findspot_texts_stamps(key, value)
   -- Migration 082: the distinct findspot texts of the live documents
   -- without a captured Pleiades id — per source, the four captured texts
   -- lowered and joined by the unit separator, and how many documents
   -- carry them (about 87,000 rows for 811,000 documents, 2026-12-28).
   -- The stamps hold the builder's code and each source's live document
   -- count at the build; a sync that changed a source drops its stamp.
   -- Written by Store::FindspotTexts (wholesale, about 4 s, in both
   -- rebuild flavours, builders:refresh and `rake
   -- builders:findspot_texts`; a builder file). Read by the place card's
   -- unlinked tail (Query::Place#unlinked) for the current sources, the
   -- others walked from documents_findspot_text_index as before.
source_words(source_id, language, passages, words)   -- pk (source_id, language)
source_word_stamps(source_id, refreshed_at, members, high_water)
word_copy_runs(lo, hi, source_id, primary_source_id, language, passages, words)   -- pk lo
   -- Migration 083: each source's live indexed passages and index tokens
   -- per passage language (an unset language as ""), read off the
   -- index's size record by the tier runs' id ranges (the language
   -- index for a mixed source's minor languages), never the passage
   -- rows; each source's index state at the build; and the copies the
   -- word commands count once — runs of passage ids of one source, one
   -- language and one copied source: the work registry's other EDITIONS
   -- of a work beside its fullest edition in that language (and an
   -- EXCERPT of it held in another source), the same-sentence copies
   -- that are not the counted one. Written by Store::SourceWords
   -- (wholesale after the tier runs in both rebuild flavours,
   -- builders:refresh and `rake builders:source_words`; a builder file).
   -- Read by Query::WordScope (a language scope's exact size; the copies
   -- left out of `freq`, `collocates --words` and `keywords` counts) and
   -- Query::NameForms (the `entity` tally counted once). A source whose
   -- index state moved since the build is read as it stands; nothing
   -- built = the answers as before. century_term_words gains source_id
   -- here: the frequent terms' rows per source, so `vocab --by-century`
   -- counts a moved source alone and reads every other source's rows.
works(id, key, title, language, identifiers, names, documents)  -- unique key
work_documents(work_id, document_id, role, basis)  -- pk (work_id, document_id), index (document_id)
   -- Migration 058: the work registry (§10, "The work registry") — one
   -- row per work two or more live documents hold, one row per holding
   -- with its role (edition / witness / translation / excerpt /
   -- commentary) and the
   -- identifier that put it there ("declared" for config/works.yml).
   -- Written by Store::WorkRegistry, wholesale (both rebuild flavors,
   -- builders:refresh, `rake builders:works`; a builder file, its config
   -- readers works.yml + same_sentence.yml in the builders digest). Read
   -- by `nabu align` (Query::WorkAlign), the passage copies
   -- (Query::PassageCopies: `search --by-work`, `parallels`), the
   -- precedence dates (Query::Precedence) and the `nabu show` work line.
```

**The write-time doctrine (P42-0):** anything O(corpus) runs at write time;
read time is for probes. Measured at 62.8M passages, every read surface that
re-aggregated the passages join per invocation (status, list, the axis and
language cards) took minutes for numbers that change only at load/rebuild
time. `source_stats` is the first instance: maintained-at-write, exact, no
caches and no TTLs — a derived table with the same rebuildability contract
as every other one. New read surfaces follow it: an O(corpus) aggregate
belongs in a loader/rebuild-maintained projection, not in a query.
`lemma_frequencies` (P42-1) is the second instance — passage counts per
(lemma_folded, language, tier), built by the Indexer beside passage_lemmas in
fulltext.sqlite3 (so it is index-maintained, not migrated), read by `vocab`'s
log-odds denominator (17.9s → ms) and `etym`'s per-reflex attestation counts
(9.0s: the per-language passage_lemmas scan the planner picked, gone).
`lemma_forms` follows the same pattern — per folded lemma its folded surface
forms with passage counts per language (primary key (lemma_folded,
form_folded, language), WITHOUT ROWID; a file built before the language key
keeps (lemma_folded, form_folded) and every write collapses the language for
it until its rebuild), derived by `Indexer.rebuild!` beside `lemma_frequencies`, moved by the
sync slice's before/after delta at the same passage-keyed grain (flagged stale
in `stale_aggregates` on the whole-contribution grain, re-derived by `nabu
index maintain`), incremented by the silver projection. It serves the
`search --lemma X --near Y` anchor expansion, which otherwise read every
passage_lemmas row of the lemma (λέγω: 175,000 rows). Readers fall back to
that live read while the table is absent; a stale table is still read, the
answer noting that it lags; it is not an incremental-readiness prerequisite. A covering secondary index
`(form_folded, lemma_folded, language, passage_count)` (`Query::LemmaFormIndex`;
without the language on an older file)
serves the reverse question — which lemmas a spelling belongs to — for
`nabu lemma FORM`, `search --lemma`'s miss and the MCP `form_of` key
(`Query::FormOf`, which joins the catalog lemma rollup for per-language
attestations and, under a language, counts the spelling's passages in it). It shapes no row, so it sits outside the index derivation
(an edit there would re-derive the whole fulltext index): both rebuild
flavors ensure it at their close (`Ops::RebuildEntry.lemma_form_index!`),
`nabu index maintain` after a recompute that re-created the table bare,
and `rake index:lemma_form_index` on an older file (about 3 s); SQLite
keeps it through every incremental upsert. Without it the reader answers
with the build hint, never a walk of the table. The lemma table's search key is the
postings index `(lemma_folded, tier, passage_id, language)`
(`Indexer::LEMMA_POSTINGS_INDEX`, built with the table at the full rebuild,
replacing the single-column `lemma_folded` index): `search --lemma` reads
one range per (tier, folded variant), each already in passage order, so a
page reads only its own rows and the candidate reads (passage id + tier,
the language conjunct) are index-only. A file still carrying the old index
is served by the old single ordered query (`Indexer.lemma_postings_index?`).
The key is `LemmaKeys.fold` — the lemma's search form after the spelling
around the word is taken off (a Tibetan lemma's closing tsheg: འགྲོ་ is
keyed as འགྲོ; and the Classical Tibetan Corpus's √-tag on a grammatical
morpheme's lemma: དུ་√case is keyed as དུ, the raw lemma keeping the
tag) — and every lemma reader folds the query through
`LemmaKeys.query_variants`, the typed form, the key form and (for Tibetan)
the tsheg-closed form, so a query reaches an index built before the fold
and one built after it alike.
`place_index` (P45-6) is the third — the Pleiades gazetteer dump derived into
catalog tables at sync/rebuild time, retiring the P44-2 per-invocation dump
load (4.7 s / 3.7 GB RSS → 4 ms per place lookup).

The HISTORY LEDGER (local/history.sqlite3 — append-only, never derived, never dropped; P7-1):

```
runs(id, source_slug, kind[sync|rebuild], started_at, finished_at,
     added, updated, withdrawn_count, errored, status, notes, loaded_at,
     pid, lanes_at)
pins(id, source_slug, repo_url, last_sync_sha, license_baseline_sha256, fetched_at)
   -- one row per upstream repo (single- and multi-repo sources alike);
   -- written by sync (sha) and the remote probe (baseline). fetched_at
   -- (ledger 016, ISO 8601 UTC) is the retrieval date, set by every sync
   -- that fetched; a pin older than the column carries none, and readers
   -- fall back to the source's last sync date, labeled as such
revisions(id, urn, event[revised|withdrawn|restored|retired|unretired],
          old_sha, new_sha, at)
   -- the durable revision history: content transitions of existing rows only
source_probes(source_slug, checked_at, drift, license, detail)
   -- P14-12 (ledger 002; verdicts widened by 003/006): the upstream-probe
   -- CACHE — one row per source, upserted every `health --remote` run, so
   -- `status` renders the up= column with no live network call
quarantine_baselines(source_slug, baseline, anchor, recorded_at)
   -- P18-7 (ledger 005): the delta-aware quarantine warning's memory —
   -- baseline auto-advances at every ok run, anchor is the low-water mark
grant_acknowledgments(source_slug, terms, how, created_at)
creep_acceptances(source_slug, accepted_baseline, note, recorded_at)
   -- ledger 007/008: historical MIRRORS — the source of truth for grants
   -- and creep acceptances is local/config/ (grants.yml,
   -- creep_acceptances.yml, written FIRST by their gateways); the ledger
   -- rows record when each decision happened
stage_timings(kind[sync|rebuild|incremental|maintain|embed|drill], scope,
              stage, seconds, rows, finished_at)
   -- P78-r1 (ledger 009): durable per-stage wall times, keyed
   -- (kind, scope, stage) — append-only, the LATEST row governs the ETA
   -- estimate, and the rows column is the drift denominator that lets an
   -- estimate scale by work size instead of silently aging. Rebuilds
   -- flush each stage the moment it returns (a killed run keeps every
   -- stage it finished; corpus rows get their denominator at run end).
   -- The recorded stages, per kind, are listed below the block
rebuild_runs(id, mode[full|incremental], started_at, completed_at, git_sha,
             planned_stages, pid, notes)
   -- ledger 014: one row per rebuild run, written at START, completed_at
   -- stamped as the run's LAST act; a row without it is a run that never
   -- completed — `nabu status` and `nabu index doctor` print it loudly
   -- (a live pid reads RUNNING instead). runs.pid (ledger 013) feeds the
   -- dead-row sweep those same reads run: a "running" row whose process
   -- is gone closes "abandoned"; a pre-pid row closes only when a newer
   -- run of its source started and finished after it
library_states(id, state_id, recorded_at, trigger)
   -- ledger 016: the citable library state. state_id is the first 16 hex
   -- digits of a sha256 over one line per catalog source (slug, licence
   -- class, last ingest identity, derivation stamp fingerprint, and every
   -- content-changing sync since that stamp) — per-source rows only,
   -- never a passage scan (Ops::LibraryState). Recomputed at the end of
   -- every rebuild and after every sync; a row is written only when the
   -- id changes, so recorded_at (ISO 8601 UTC) is the date the state was
   -- first seen. `nabu cite` prints it with the urn, content hash, the
   -- source's licence and credit, the upstream pin and retrieval date and
   -- the Nabu version (text, BibTeX, CSL-JSON — dates only, never a time
   -- of day) and, for the Perseus family, the printed edition (the TEI
   -- header's editors and biblStruct imprint: title, place, publisher,
   -- series; else the __cts__.xml description verbatim) — BibTeX and
   -- CSL-JSON then describe the print, the digital source in the note
   -- and "source"; every MCP tool result carries it in _meta
   -- ("nabu/library_state": id + recorded date). Builder output (facets,
   -- axes, links, the fulltext index) is deliberately outside the id: it
   -- names the text a urn resolves to. `nabu changelog SOURCE` lists the
   -- runs rows of that source's successful syncs (added/revised/withdrawn)
   -- and its rebuild replays (re-read/quarantined, labelled "rebuild
   -- replay") with the newest row's findings under it (run_findings below)
run_findings(id, run_id, kind[quarantined|collided|held|deferred|withdrawn],
             subject, detail, omitted)
   -- ledger 018: what a SYNC found, by name, beside its runs row — each
   -- quarantined file (reference + error) and withdrawn document (urn +
   -- reason) from the loaders (LoadReport#findings, written when the load
   -- closes), each within-pass collision, and each stage held or deferred
   -- with its reason (the index step held at its price or deferred by the
   -- source's policy, the parse breaker keeping documents). Bounded: 100
   -- per run and kind (Store::RunFindings::CAP), details cut at 300
   -- characters; the rest is one tally row (subject NULL, omitted = N)
   -- read as "… and N more". Writing a run's kind again replaces it,
   -- never doubles it. Rebuild replays record theirs as a sync does (they
   -- recorded none before 2026-12-30; `rake rebuild:replay_findings`
   -- names the latest rebuild's quarantines from its catalogue's journal,
   -- written only where the journal holds the row's exact count). The
   -- catalogue's provenance journal holds the same quarantines, but it is derived and
   -- resets at every rebuild; this is the durable copy, and the only one
   -- `nabu changelog` reads (`--last N`, `--run ID`, and `--batch`: the
   -- newest batch — the sync rows sharing one process id, started within
   -- 48 h of the newest — failures first). A failed run records no
   -- findings; under it the changelog names the error's class and the run
   -- log that holds it, read from the load/sync run card (§20) whose run
   -- spans the row's start (the ledger keeps only the message)
language_notes(id, lang_code, kind[name|family|context|…], body, source,
               created_at)
   -- P18-4, TRANSITIONAL since P19-1: the accumulated per-language layer's
   -- retiring first home. The canonical-memory migration (§16) rehomes
   -- authored language knowledge into local/shelves/local-language/ dossier
   -- FILES; this table is read only as the per-(code, kind) FALLBACK where
   -- no derived language_record exists (a library whose owner has not yet
   -- fired `nabu language --export-dossiers` serves exactly what it served
   -- before), and is written by NOTHING anymore (the P18-5/6 accretion
   -- writers redirect to dossier sections via Nabu::LanguageShelf; the
   -- config/languages.yml seed and `--seed` are retired). A later packet
   -- drops the table once export parity is verified — the drop cannot ride
   -- P19-1 because every write path auto-migrates the ledger on open, which
   -- would destroy the notes before the owner ever exported.
```

- **The recorded stages** (`stage_timings`; every row's seconds are wall time, `rows` the work size the stage already held — never an extra scan to count it; nil where no honest denominator is in hand):
  - kind `rebuild` (the full rebuild, flushed through `RebuildProfile`): per source, `load` (rows = documents replayed) and `stamp` (the derivation stamp's canonical-tree hash; rows nil); scope `corpus`, every `RebuildProfile::CORPUS_STAGE_LABELS` stage — `code_identities`, `enrichments`, `place_index`, `person_index`, `deferred_indexes`, `timeline`, `silver_dates`, `silver_meter`, `place_apply`, `facets`, `kind_axis`, `passage_facets`, `entity_index`, `entry_facets`, `hiero_postings`, `sign_concordances`, `han_keys`, `lect_journal`, `lect_facets`, `dictionary_stats`, `derge_titles`, `aes_titles`, `honkoku_ndl_catalog`, `artifact_scripts`, `stats`, the index sub-stages (`fts_lemma`, `trigram`, `cjk`, `passage_chars`, `passage_signs`, `alignment`, `reflex`, `clarify`, `translations`, `glosses`, `annotations`, `gloss_lines` — `Rebuild::INDEX_ETA_STAGES`, the sum the "fulltext index" banner and the index-fallback forecasts read), `lemma_rollups`, `links`, `analyze`, `lects_checkpoint` (the closing TRUNCATE checkpoint of the re-minted lect journal's WAL — the registry's read-only overlay connections stay open across the run, so no last close ever folds it back) — all denominated by the indexed passage count at run end. `rebuild --incremental`'s verdict sweep also records here (`verdict_sweep`, rows = trees fingerprinted), where its estimate has always lived.
  - kind `incremental` (`rebuild --incremental`, `IncrementalRebuild::TIMING_KIND` — its own kind so a dirty-set-sized run never overwrites the full rebuild's reference rows): per dirty source, `replay` (rows = documents added + updated) and `index_refresh` (rows = the slice's live members); scope `corpus`, `code_identities` (rows = sources pinned), `enrichments`, `place_index`, `person_index`, `lect_journal` and `lects_checkpoint` (every run); `stats`, `honkoku_ndl_catalog`, the corpus builders under the full rebuild's names (`timeline` … `sign_concordances`), `lect_facets`, `dictionary_stats`, `derge_titles`, `aes_titles`, `lemma_rollups`, `links`, `analyze` (when they run; rows nil — the full rebuild's corpus denominator is not in hand); `fulltext_index` (an index-core re-derivation or heal; rows = passages indexed); `stage_reconcile` and `cjk_lane` (rows = passages indexed) only when they re-derived something.
  - kind `sync` (SyncRunner and the slice refresh): per source, `fetch`, `load`, `dictionary_lane`, `analyze` (catalog + index; an index-inert source's catalog-only pass records `analyze_catalog`), `lemma_rollups`; the declared index stages (`Store::IndexCostClasses::SYNC`) — `index_slice`, `fts_append` / `fts_rewrite`, `fts_shadow` / `trigram_shadow`, `fts_merge`, `postings_swaps`, `reflex_closure` / `reflex_rewalk`, `fts_relief` (scope the table), the bulk slice's final `wal_checkpoint` (rows = frames checkpointed), and the tail lanes `clarify_slice`, `translations_slice`, `glosses_slice`, `annotations_slice`, `gloss_lines_slice` (unannounced; rows = the count each lane returned; recorded only when the lane did work).
  - kind `maintain` (`nabu index maintain`): `recompute_<aggregate>` per stale flag, `fts_merge` per table, `wal_checkpoint` (scope `corpus`, rows = frames checkpointed).
  - kind `embed` (`nabu embed`, `Ops::EmbedTimings` — the key the reconstruction plan's enrichment line reads): `census` (rows = live passages walked) and `encode` (seconds = the campaign's own elapsed, rows = passages embedded; recorded only when something embedded). `--status` records nothing.
  - Deliberately unrecorded: the first-ever-index fallback (`refresh_source!` on a fulltext that is not incremental-ready runs the whole `Indexer.rebuild!`) — a whole-index wall time under a slice stage would inflate every estimate that sums it; its price is the full rebuild's own index rows. Likewise the incremental's per-source `index_refresh` when it takes that fallback, and stages that only read or stamp (the trust re-stamp, a reconcile with nothing stale, an untouched cjk lane, a hands-off tail lane) — a no-op's ~0 s must never govern the next estimate.
- Why the split: everything in the ledger is runtime HISTORY, not a function of canonical/ — pre-P7-1 it lived in the catalog and every rebuild amnesia'd health trends, license-drift baselines, and repo pins. Keying is by slug/url/urn because rebuilds re-mint all catalog ids.
- Provenance is deliberately NOT durable (decision, P7-1): it journals per-load noise ("loaded" × 60k docs per rebuild replay, "quarantined", "superseded") that describes the *derivation*, so it honestly resets with the derivation. The compact `revisions` ledger carries the part with lasting value — which passages changed when, old/new shas. The loader writes both: catalog provenance for everything, one ledger row per content transition of an *existing* row (inserts — including every rebuild replay — write nothing durable, so rebuilds leave the ledger byte-identical).
- Runs carry `kind`: rebuild replays are honest history but re-add the whole corpus, so trend queries (health, sync deviation warnings) read `kind=sync` only; `status` shows the latest run of any kind.
- Phase 8 (enrichments — paid API output that must survive rebuilds): under the derivability law (owner ruling) paid model output is an ACQUISITION, not a derivation — the enrichment journal lives in a `local/enrichments/` shelf (urn-keyed files + model identity, entering through a sanctioned gateway), and a rebuild stage replays it into the catalog. Never in the ledger (an operational log), never bare in db/ (derived only). The identity scheme above is the contract; the shelf lands with Phase 8.
- Migration tracks are per-db and forward-only: `db/migrate/` for the catalog, `db/ledger_migrate/` for the ledger — each SQLite file keeps its own `schema_info`, so the counters cannot collide. One-shot lift-and-shift: every write path opens the ledger via `Ledger.open_with_lift!`, which copies a pre-P7-1 catalog's runs/pins/baselines into the ledger (re-keyed by slug/url) and only then migrates the catalog forward (005 drops the moved tables). A fresh machine with no ledger bootstraps clean: read paths treat the absent file as empty history ("no run history", never an error); the first sync creates it.
- FTS5 external-content table over `text_normalized` + trigram tokenizer option for scripts where word segmentation is unreliable.
- `passage_lemmas` (P7-5, alongside the FTS table in fulltext.sqlite3, same drop-and-rebuild lifecycle): the lemma index — one row per (passage, folded lemma), keyed by catalog `passage_id` only (no stored urn since fts_lemma v2), extracted from the catalog's stored `annotations_json` (never by re-parsing canonical), with the distinct surface forms aggregated for display. Lemmas fold per language exactly like `text_normalized` (conventions §9); `search --lemma` matches the query-forms union. The pattern for future annotation-derived indexes (Phase 8 enrichment output). Each row carries a `tier` (P26-0; declared per source via `lemma_tier:` in sources.yml, validated against `SourceRegistry::LEMMA_TIERS`, and overridable per passage — below): **gold** — verified annotation, the default, the only tier that ever counts as attestation (`attested_count` everywhere means gold); **silver** — upstream-automatic lemmatization (Diorisis/TLHdig/CDLI/eBL), labeled at every render, `--gold-only` excludes; **equivalence** (P34-3, owner-decided as DISTINCT from silver) — scholar-curated cross-language equivalence: CEIPoM's `Classical_Latin_equivalent` values mint LATIN keys (folded and labeled `lat`, read from the `latin_equivalent` token key, never from `lemma`) on the non-Latin passages, so `search --lemma precor` reaches the Iguvine Tables' `pesnimu`. Curated but never attestation in the key's language and never automatic — a different honesty, so its own label at every tier-rendering surface: per-hit `[equivalence]` tags + footer totals in `search --lemma`/`concord` (CLI and MCP), an `equivalence_count` beside — never inside — `attested_count` in ReflexViews/define/etym, and the gold-scoped consumers (cognate closure, language cards, vocab reference corpus) exclude it via their existing gold filters. **The source tier is a default, decidable below the source grain:** a passage whose stored annotations carry `"lemma_tier"` (`Indexer::PASSAGE_TIER_KEY`; only `gold` or `silver` are declarable — any other value, and any passage of an equivalence source, keeps the source tier) indexes on that tier. The adapter writes the declaration at parse time from upstream's own per-sentence signal, so a mixed document counts each sentence on its own tier and never promotes a whole document: GLAUx (`lemma_tier: silver`) marks its hand-annotated sentences (`analysis="manual"` — the Perseus AGDT, Gorman, Pedalion, PROIEL and Harrington trees it absorbed) gold, its automatic ones stay silver. Every tier consumer reads the row's tier (search `--gold-only`, the lemma-frequency census and vocab's gold reference corpus, `attested_count`, the lemma rollups' grade, the site census), so they follow the passage rule with no code of their own; vocab's own-scope label reads all the scope's rows and labels a mixed scope by its non-gold tier. The tier never touches licence: an nc annotation stays the adapter's document-level `license_override` — or, where the lemmas are a different source's than the text, a lemma layer (below). All tier rows re-derive from stored annotations at every rebuild/refresh. **The per-source lemma-key registry** (P118-R4, `Nabu::LemmaKeys`): sources that keep their gold lexemes under their own upstream token names read those keys instead of `lemma` — bhsa `lex_utf8` (consonantal lexeme), dss Abegg's `lex` (homograph `_N` stripped, `#`-placeholder partials minting nothing) plus the BHSA crosswalk `lex_utf8_etcbc`; a registered source never reads `lemma`. etcbc-syrnt reads its hand-checked SEDRA `lexeme` (gold). etcbc-syriac is NOT registered: its ETCBC `lex` comes in the ETCBC transcription only, so the adapter writes each token's `lemma` at parse time — the same lexeme in Syriac script (`Adapters::EtcbcSyriac::ETCBC_SYRIAC`, upstream's own letter correspondence) with the `=` homograph mark stripped, the bare consonantal lexeme (ܐܠܗ, not the emphatic ܐܠܗܐ) — and the default spec reads it. Kept in the source's own code so an edit to the rule re-derives that source alone, not the whole index. extrabiblical reads `lex_utf8` like bhsa (gold), except the pronominal suffixes this encoding writes as words of their own (`LemmaKeys::BOUND_PRONOUNS`, sp `prps`): they mint no key (a spec's `skip` predicate), so the suffix ו/כ/י never poses as the conjunction or a preposition; its gloss is borrowed from BHSA at read time (conventions, the token-gloss crosswalk). bomm reads `lemma` with the DOM's homograph numbers stripped (`que2` → `que`) and the numeral placeholder `@num@` minting nothing (gold).
- **Lemma layers** (`Store::LemmaLayers`; fts_lemma stage v3): one source's lemmas laid on ANOTHER source's passages — the first, the lemmatized Pāli canon (`pali-canon-lemmas`, a module minting no documents, nc) on the held SuttaCentral root text (open), joined by SuttaCentral's own segment ids (`urn:nabu:suttacentral:<segment>`, pli). Every `passage_lemmas` row records the source that asserted it in `layer_source_id`: NULL for the passage's own annotations — every row the annotation pass writes, byte for byte what it wrote before the column — the layer source's catalog id for a layer row. The layers an index holds are listed in `passage_lemma_layers` (one row per layer source), so a reader knows in one read whether any row needs screening; the postings index carries the column last, so the screen stays an index-only read. **A row's licence is its own**: the passage's class for an own row, the stricter of the passage's and the layer's (`Model::Validation::LICENSE_CLASSES` order) for a layer row. Every reader that filters or publishes lemma rows by licence decides by it (`Query::LemmaLayers`): `search --lemma` and its counts, the concordance, the assistant's lemma search (its withholding of research_private/restricted reads the hit's class), `parallels` lemma echoes, `cognates`' held-out classes, the lemma rollup (above) and everything that reads it. `--license K` keeps the hits whose licence IS K: a passage of class K, by its own rows or by layer rows no stricter than K (a stricter layer row is screened out at the index), and a passage of a less restricted class that a layer of class K lemmatizes with the lemma (`Query::LemmaLayers#lift`; such a hit is labelled K) — so the nc Pāli layer's lemma on the open SuttaCentral text is reached by `--license nc` and by the unfiltered view, never by `--license open`, and a layer never loosens a passage stricter than K. The date order and the counts read the same view; a `--morph`/`--gloss` page does not (a layer's lemma is not in the passage's tokens). The assistant's default view holds research_private/restricted out at the index too (`LemmaSearch` `exclude:`), so its page and its count show a passage by a row they may show. The Pāli projection (`Adapters::PaliLemmaLayer` the read seam): each segment's upstream words must equal the held segment's words in order (ṃ/ṁ and case folded) or the segment lands no rows and is counted; one row per folded DPD headword per passage, surface forms the HELD words; per token, DPD's editor's located judgments are gold and replace the automatic lemma of what they judge (the whole token, or the sandhi component a judgment names), every other automatic lemma — the token's and each sandhi component's — is silver; a lemma asserted gold anywhere in the passage is a gold row. Root, part of speech and alternatives do not reach the index. **The second layer, DPD's form lookup on tipitaka-lk** (`Store::DpdFormLayer`, registered with its own projection — a registry row naming a Store module answers `apply!` in place of the Pāli projection): every word of the held tipitaka-lk Pāli (Sinhala script; the Sinhala translation untouched) matched exactly against the Digital Pāḷi Dictionary's form table (`Nabu::DpdForms`: 1,183,996 forms with their headwords or compound splits, cut by the dpd fetch from the release database pinned to one release and its sha256 into `canonical/dpd/forms/`, a declared materialization); every candidate lemma of an ambiguous form kept, a form listed only as a compound laying every part of every split, homonym numbers dropped; tier silver, `layer_source_id` = dpd (nc). No context is read and the rows carry no ambiguity mark. Without the table the layer lays nothing. **The third layer, the GRETIL projection** (`Store::GretilLemmaProjection`, its own file, registered by its `projection:` on the registry row; `Adapters::GretilLemmaLayer` the read seam): Oliver Hellwig's automatic lemmas (`gretil-lemmas`, nc) on the held `gretil` passages. Upstream gives one lemma list per line of its own reformatted text and no surface forms, so the join is two steps: the text lines and lemma lines are aligned as a whole (dynamic programming over a per-pair reading score — the share of lemma heads found in the line in order), and each aligned line's text is then located in the held document's folded text (citations, spacing and punctuation dropped; verbatim, or between its own first and last sixteen letters within 1.2 times its length); a line lands on the passage it lies wholly inside, and a line unconfirmed, not found or straddling two passages lands nothing and is counted. One silver row per folded lemma per passage, `surface_forms` empty. **The fourth layer, BOMM's Flamenca** (`Store::BommFlamencaProjection`, its own file, registered on the `bomm` row — a source that also mints documents of its own): the lemmatised opening of Flamenca in BOMM's `xml/Flamenca.xml` (15,030 tokens) on the held Carcassonne manuscript (`urn:nabu:cometa:bmc-34`, one verse a passage). Both sides are reduced to their folded letters (u/v, i/j merged) and walked together; at a difference the walk resumes at the cheapest point where twelve letters agree again, within 400 letters; a token lands on the line holding all its letters, a token with a letter unmatched or straddling two lines lands nothing and is counted. Silver (a lemmatiser's training table), surface forms BOMM's words. Written by the full index rebuild after the annotation pass (before the lemma indexes and every census), and re-laid on a target source's slice by every slice refresh of that source (the slice delete strips every row of its passages, the layer's included). A sync of the layer source itself touches only its own slice (a module holds no passages): its new tree reaches the index at the next full rebuild or the next slice refresh of the target. Derivable by construction — f(catalog, the layer's canonical tree). `store/lemma_layers.rb`, `lemma_keys.rb` (the key registry and fold) and the layers' read seams — every adapter file `store/lemma_layers.rb` reaches by require, followed through the adapter files those require (today `adapters/pali_lemma_layer.rb` and `adapters/source_read.rb`; `DerivationFingerprint.lemma_layer_seams`) — sit in the index-core carve-out, so an edit to any of them re-derives the fulltext index and dirties no parse stamp.
- The loans facet (P34-2, honoring P17-1's "a future `--loans` facet reads them without reparse"): `search --loans CODE` / `list SOURCE --loans [CODE]` read the per-passage loan-token counts a language-contact source stores in its OWN `annotations_json` (`"loans": {code => token count}`, tallied from per-token `lang` — Coptic Scriptorium today). Under a term it is deliberately NOT an index: a correlated `json_each` EXISTS in the shared catalog join (`CatalogJoin#loans_exists`), passage-grained, code matched case-insensitively as a bound value. Because it is one more `visible_passages` conjunct it composes with every search path (text, `--fuzzy`, `--lemma`/`--morph`, `--near`, and all catalog filters), reading the loader's `annotations_json` as the facet store — the complement of the `passage_lemmas` pattern: extract-into-an-index when the query needs its own access path, read-in-place when one JSON probe per candidate row suffices. The read-in-place half has a bound: with no term to anchor the candidates, a term-less `search --loans CODE` browse would probe every live passage in the library (and sort them) before its first line — measured past two minutes, 2026-12-21 — so the term-less browse reads the precompiled loans posting instead (`passage_loans`, migration 062, Store::LoanIndex): the code's passage ids in passage order, a slice at a time, each slice intersected with the browse's other filters until the page fills. `list SOURCE --loans [CODE]` reads the same table once it holds the source's rows. Until a rebuild builds the posting, the browse is served on one shelf only (`--source`, ~3.5 s on Coptic Scriptorium, read in place) and the unscoped form is refused at once with the forms that answer. Term-anchored searches keep the in-place conjunct — the term already bounds the candidates.
- The `spans` annotations contract (P30-4, beside the P7-5 `tokens` contract): a syntax-bearing source stores constituent extents in the SAME per-passage `annotations_json` that carries its tokens — an ordered `"spans"` array beside `"tokens"`, one hash per constituent intersecting the passage: `{"type": "clause"|"phrase"|…, "node": <upstream stable id>, "ranges": [[from, to], …]}` where ranges are 0-based inclusive INDEX PAIRS INTO THAT PASSAGE'S OWN tokens array (passage-relative — no global token table needed to consume them; a discontinuous constituent is a list of ranges, never flattened), plus `"partial": true` on every passage-clipped piece of a constituent that crosses passage boundaries (the shared upstream `node` id joins the pieces), plus the constituent's own features verbatim (BHSA: every clause/phrase-grain scalar under its upstream name — clause `kind` `typ` `txt` `domain` `rela` `dist` `dist_unit` `mother_object_type`, phrase `function` `typ` `det` `rela` `dist` `dist_unit` — and the `mother` dependency edge as the target's node id, the same id space as span `node` and token `n`). No new table: spans survive storage, rebuild, display and MCP exactly as tokens do, and any future span-derived index follows the passage_lemmas pattern (extracted from stored annotations, never by re-parsing canonical). First registrant bhsa; extrabiblical (the ETCBC's non-Masoretic corpus, same feature vocabulary) emits the identical clause/phrase shape. dss (P30-5) reuses the shape under the key `"clusters"` for upstream's text-critical cluster nodes (cor/cor2/cor3, rem/rem2, rec, alt, unc2, vac — degrees verbatim; a vacat covers no token and rides with empty `ranges` as a positioned gap), and deliberately does NOT emit its ML-derived clause/phrase boundaries (silver — 125/315 nodes, all in 1Qisaa; the goo300k/imp discipline, journaled in 02-sources row 88).
- The feature-MODULE lane (P34-1): a Text-Fabric sibling repo that ships extra node features over a registrant's frozen slot space (ETCBC/bridging over BHSA tf/2021) gets its own registry row for the sanctioned GitFetch path into `canonical/<module>` — but mints NO documents (discover empty by design, `wired: false` permanently, conformance suite inapplicable) and surfaces exclusively as extra token keys on the core adapter's passages: the bhsa Corpus reads `canonical/bridging/tf/2021` when present and rides `"osm"`/`"osm_sf"` (OSHB's OSM morph tag of each word's first/second aligned morpheme, verbatim incl. upstream's `*` problem marker) beside lex/gloss/qere; absent module = lane off, byte-identical output. A module whose nodes exceed the core dataset's slot space is a ParseError (version misalignment — module data off its own slot numbering is noise). NOT a links-journal producer: word slots have no urns, and verse-grain OSHB↔BHSA edges would only duplicate the ot alignment hub (§10) — the hub joins the verses, the lane joins the words.
- **Research axes (P35-0, D35 rulings 2026-07-20)**: the grown source list grouped by the owner's research desks — 24 owner-ratified axes as of P78 (korean minted P78-1), each an explicit definition in `config/axes.yml` (`Nabu::AxisRegistry`: name, persona one-liner, desc; file order = render order; the persona is FIRST-CLASS RENDER DATA — the hat in the house voice, printed verbatim by the axis surfaces) plus a REQUIRED list-valued `axes:` key on every source row in sources.yml. Axes are TAGS, not a partition — multi-membership deliberate (tlhdig = cuneiform+hittite by ruling D35-d; the hebrew/syriac language desks coexist with the cross-language biblical hat by design) and membership is whole-source (no per-document axes in v1 — where only part of a shelf fits, the honest note rides the axis desc, never a fake partition). Three load-time invariants in `SourceRegistry`: every source declares ≥ 1 axis once definitions exist; every declared axis is defined; an axis name never equals a source slug — the RESOLUTION GUARANTEE that lets the `nabu sync <axis>` / `list --axis` surfaces (P35-1/2, shipped) resolve one bare token unambiguously. Placement decision: definitions live BESIDE, not inside, sources.yml — the sources file keeps its pure slug ⇒ entry mapping contract (a reserved top-level block would need a magic-key carve-out in the loader and would make a source slug named "axes" silently impossible instead of loudly colliding), while membership stays on the source row like `enabled`/`translations`/`siblings` (the P34-0 owner-posture precedent; a missing axes.yml is bootstrap/test mode — no axes required, a redirected registry brings its own axes file or none). Consumption seam: `SourceRegistry#axes` (the definitions) + `#axis_members(name)` (slugs in registration order). NB "axis" unqualified always means research axis; the §14 date/place mechanism renames to "timeline" (P35-4).
- **Source dependencies — `requires:` (P77-r3/r4)**: a source row may declare `requires: [slug, …]`, the registry rows it FUNCTIONALLY depends on — the package-manager rule. Declared for HARD dependencies only: the dependent is blind, broken, or (bhsa → bridging, the first parse-time cross-source canonical read) silently lane-dark without the requirement; corpus-coranicum-manuscripts and corpus-coranicum-variants → corpus-coranicum (the second parse-time cross-source canonical read, and the shared-clone shape: one repository cloned ONCE by its primary source, the siblings reading their own directories of that tree through `Adapters::CorpusCoranicumClone` — their own canonical dir holds only the pin record a network-free fetch writes after verifying the clone's HEAD, a declared `materialized_paths` file); digital-mishnah-tosefta → digital-mishnah (the same shared-clone shape over an unpinned clone: the network-free fetch records whatever HEAD the clone is at, so a moved clone re-pins at the sibling's next sync); dbbe-gold → dbbe (the reverse read: the module's one sha256-pinned file is read by its HOST, dbbe, at parse time and laid on the occurrence verses as gold tokens — `Adapters::DbbeGold`/`DbbeGoldLayer`; the pin is code, so a re-pin moves dbbe's stamp, and the module's first fetch is followed by a parse-only sync of dbbe); nabu-places → its gazetteer slices, pedecerto → perseus-latin, hypotactic → both Greek holders (the list is CONJUNCTIVE), edubba-overlay → unikemet. Soft render-compose edges (a card that merely enriches when a sibling shelf is present) stay undeclared, recorded as a comment on the consumer's sources.yml row (`# soft edge, not requires:` — kanripo, clics, wold, iecor, mw, edh, iip) so the considered-and-skipped decision stays greppable; a `recommends:` key does not yet earn its machinery, and the signs group already is the capability-set concept (groups are undirected peer sets; `requires:` is directional need — kept separate). Two LOAD-TIME invariants in `SourceRegistry` (`validate_requires!`): every requirement names a REGISTERED slug, and the graph is acyclic (a cycle is refused with its path spelled out); a self-reference is refused too. Because a dangling requirement fails the registry load — every command — retiring a source starts with `required_by` (`nabu status <slug>` shows requires / needed-by): drop the dependents' `requires:` entries, then the row. Consumption: `Focus.resolve` CLOSES the enabled set over `requires_closure` (enabling a dependent enables its chain; `nabu enable` prints the delta it pulled in with each requirement's nature — module, manual drop, grant-gated; disabling a still-required source says it stays enabled and names who requires it); `nabu sync <slug>`, group and axis sweeps sync never-synced requirements first ("synced" = a completed sync, `last_sync_at`, so a failed or awaiting-drop attempt retries), while a grant-gated or blocked requirement never rides the implicit pre-request sweep — acknowledging terms is an explicit act. Rebuild replays in registration order and deliberately ignores `requires:`: no loader reads another source's rows at load time (every cross-source read is a post-replay stage), and bhsa's, the Corpus Coranicum siblings', the Tosefta's and dbbe's parse-time reads hit canonical bytes, which a rebuild never reorders.
- **Index tiers — `tier:` + `tier_reason:`**: the library is one library in two tiers. The **print** tier holds the printed books of 1500–1800 — EEBO-TCP, ECCO-TCP, Evans-TCP, the mass-digitization crawls of early print (Wellcome, e-rara, the Gallica, British Library, Norwegian and MDZ OCR shelves, the NDL rare-books crawl) and the other early-modern print sources; the **core** is everything else, nineteenth- and twentieth-century text included. A source is print when all three tests hold: (1) at least 90% of its dated passages fall at or after 1500 (read from `language_curve`); (2) it is held as the printed book itself (books, pamphlets, plays, newspapers contemporary with their printing), not as a modern edition or annotated corpus; (3) no exemption applies — (a) record (documentary and manuscript material, letters, registers, fieldwork and folklore records), (b) an edition of an older work or a canon in continuous transmission from before 1500, (c) the oldest written stage of its language. Every corpus source declares the pair in `config/sources/<slug>.yml`; `SourceRegistry` validates it (`TIERS`; the reason opens with a ground from `TIER_GROUNDS` — `early-modern print:` for print; `date line:`, `undated:`, `edition:`, `modern:`, `record:`, `older work:` or `first record:` for core — whose tier must agree), and `test/source_tiers_test.rb` fails on a corpus source without a reasoned key and pins the print list (a source changes tier only on a ruling). Absent both keys = core with no reason (dictionaries, shelves, modules, test registries). The health invariant `Health::TierBand` reads the language curve at every `nabu health`: a print source under the 90% line, a core source over it whose ground is a measurement (`date line`, `undated`) rather than an exemption, and a `modern` reason with under 40% of its dated passages from 1800 on are findings. `nabu status` carries a tier column while any shown row is print and names the tier in words on `status SOURCE`; `nabu list` marks a print row `tier=print` and closes the census with the print tier's size; both take `--tier core|print`. **Search by tier, in the single store.** Plain text search (`nabu search`, the assistant's `nabu_search` and the pages built on it) reads the core by default; `--tier print` (tool `tier: "print"`) reads the printed books alone, `--tier all` both as one ranked list (one fts5 table, one bm25 — no blocks needed until the tiers live in separate stores); `--source` reads its own source's tier. The filter is CATALOG-side (`Query::TierScope` → `CatalogJoin#visible_passages` `exclude_sources:` / `only_sources:`): the plain ranked window (or the guarded sample) is fetched as always, each hit's source is looked up by key, and the existing filtered walk fills a thinned page — over-fetch. The footer names the tier searched; "no matches" says where it looked; a short page makes ONE corpus-order probe of the other tier (limit 1, `Search::TIER_PROBE_CEILING` postings) and prints a one-line pointer. Measured 2026-12-27 on the live index, `Search#run`, page of 20, warm: "arma virumque cano" 0.14–0.27 s (both tiers 0.30 s), "virumque" 0.02–0.07 s, "quidditas" 0.06–0.08 s, "love" 0.75–0.84 s (0.92 s), "deus" 0.58–0.64 s (0.62–1.31 s); "Of Mans First Disobedience" is 6.4 s over both tiers and 6.1–7.6 s in the core (an empty core page, its whole match list walked) plus a 0.3 s probe. An fts5 negative `source :` conjunct over the print sources' sentinel tokens was set aside (rare terms 3.5–5.3 s, `love` 39–45 s — the excluded posting lists, EEBO's 25 M rows, are read whole on every query). **Every other lane reads the tier too, by rowid ranges.** The passage id is the full-text index's rowid and is AUTOINCREMENT — never reused, a passage never changes document nor a document its source — so the runs of each source's ids, once found, stay true up to the build's high-water mark (`tier_runs`, migration 077; `Store::TierRuns`; on the live library 484 runs that join into 35 stretches, 18 core and 17 print, every print source in one). `Query::TierScope.bounded` turns a scope and the table's snapshot into `segments`: the tier's stretches (read without any filter: every id in them is the tier's) and the live tail above the mark (the passages filed since the build, read through the catalogue's tier filter — a source changed since the build is filtered live for its new passages only). FTS5 seeks a rowid range without reading the postings outside it, so a lane bounded to the core never reads EEBO's postings. The snapshot is checked at every question in milliseconds (its rows of the format this code reads — `TierRuns::FORMAT`, not a digest of the builder's code, so an edit to the builder leaves a build usable; each run's first passage still its source's — a rebuilt or restored catalogue reads as not built). How each lane takes it: `--count` sums one bounded FTS count per stretch (the copy check and the catalogue walks inside each), so the core and print counts add up to the `all` count exactly; `--scan` and the filtered walk walk the stretches in corpus order, one `seen` and one ceiling across them; `--near` ranks each stretch (bm25 reads the whole index's statistics, so the scores of separate reads compare) and merges by score, a lemma anchor walks them; `--lemma` screens every postings read by the stretches' passage ids (`passage_lemmas.passage_id`) and the catalogue judges the tail; the term-less browse reads the catalogue stretch by stretch in id order; `concord` reads through those searchers, its exact total per tier; the scoped lanes (`--fuzzy`, `--translations` with the sibling editions, `--annotations`, `--gloss-lines`, `--gloss`) need no ranges — their own index covers a listed set of sources and answers a `source :` set, so the tier is the lane's sources in the tier (`TierScope.scoped_read`; nothing to narrow when all its sources are core, an empty answer said in words when none is in the tier asked; a core read of a lane whose sources include print ones leaves those few out — `NOT source : (…)` inside the index MATCH, a NOT IN on the fuzzy lane's catalogue side — rather than naming every core source in an OR, which grows with the lane: 0.01 s against 0.18 s on the annotations lane, 2026-12-28); `--similar` keeps the neighbours whose source is in the tier (the scan orders the whole same-language subpool whatever the limit, so it over-reads eight to one, once more 2,000 deep when short); `vocab --by-century` (and the concordance tool's `by_century`) counts the tier's dated documents and divides by the tier's words (`century_words` carries the source) — the terms counted ahead (`century_term_words`) are kept per source but read whole, so under core or print the word is counted at question time. Without a usable table the bounded lanes read the whole library and the footer (the tool's note) says so in a sentence; plain text search keeps its catalogue filter either way. The lanes the tier does not reach — `--charset`, `--signset`, `--sign`, `--withdrawn`, the character filters, `--morph` without `--lemma`, the sense lane — refuse `--tier` (tool `tier`) in a sentence. A short page probes the other tier once on every lane (one hit, one bounded read) and prints the pointer. Measured 2026-12-28 on the live index (the command in process, warm, page of 20; before → core): `--count love` 0.57 → 0.33 s (41,836 core + 966,943 print = the 1,008,779 counted over both), `--near` love/god 1.26 → 0.33 s, `concord love` 0.80 → 0.61 s, `--scan` 0.28–0.41 → 0.06–0.31 s, `--similar` 1.6–3.6 → 0.9–1.8 s, the browse `--from 1600 --to 1650 --lang eng` 74 → 0.12 s; the tier list and the runs are read once per process (the runs kept on the database handle while their stamps stand), and a rare term (2,000 matches or fewer) is counted and walked in one read kept to the stretches by an OR of rowid ranges, so a lane that answers in under 0.05 s answers as fast as before at the measurement's 10 ms grain. `Nabu::TierList` reads each source's tier off the split registry as text (about 17 ms against 70 ms for the full parse), pinned to the full parse by `test/tier_list_test.rb`. **The tiers on the site.** `Ops::SiteData#census` carries a `tiers` block (per tier: its label, live public sources, documents and passages summed from `source_stats` by declaration, and the print tier's slugs) and the flat `core_*`/`print_*` documents and passages fields; the front page states the core figure and the print tier in one sentence, the library page's "The two tiers" section renders the rule and each tier's sizes, the desk pages mark a print source's row, and the Sources page's holdings cell names its tier — all through Liquid, never a typed figure.
- **Text quality — `text_quality:`**: how the words a reader sees came to be, declared per source in `config/sources/<slug>.yml` from a closed set (`Nabu::TextQuality::VALUES`, best first): `edited` (established by an editor or project — an edition, a curated database, an annotated corpus, a born-digital reference work such as Wiktionary), `transcribed` (keyed by hand from the print or manuscript without an editor's establishment — TCP, proofread Wikisource, volunteer e-texts), `corrected-ocr` (OCR or HTR whose correction the upstream states), `machine-read` (read from the scans by a language or vision model — admissible, stated as what it is), `raw-ocr` (OCR or HTR as the engine read it; correction unstated counts as none) and `machine-translated`. The order is the ladder `--min-quality` reads; a model's reading sits above raw OCR because it reads the page as a reader would. Whole-source grain: a mixed source takes its DOMINANT class and its comment says so (openiti: keyed texts with some flagged uncorrected OCR; madurai: keyed with some proofread OCR), each value carrying its evidence in the comment beside it (the adapter's class note, the dossier, docs/02-sources.md). REQUIRED on every row holding text a reader reads — every `kind: source` row (corpora and dictionaries) and the `local-library` shelf (PDF text layers, labelled raw-ocr: read as they are, never proofread); modules hold no catalogue rows and the notes/dossier shelves hold the owner's own writing, so those carry none (`TextQuality::EXEMPT_KINDS`/`EXEMPT_SHELVES`). `SourceRegistry` validates the value; `test/source_text_quality_test.rb` fails on a row without the key, naming every missing slug, or with an unknown value. NO catalogue column and NO rebuild: the label is read from the registry at render time (`Nabu::TierList` reads it as text beside the tier) and joined to hits by source slug — `Query::RecordLabels` reads a page's document → source slug once and adds `text_quality` to the hit facts for every label but `edited` (ordinary output does not grow): the search hit line (`· raw-ocr`), concordance lines (`[raw-ocr]`), the tools' hit and row fields, the server's label strip; the `show` header and `nabu_show`, `status SOURCE` and `list SOURCE` state every label, and the `list` census marks a row not edited `text=raw-ocr`. **The filter.** `search`/`concord` `--quality edited,transcribed` and `--min-quality QUALITY` (tools `quality`/`min_quality`, the screens' Text choice) are a source-set restriction: `TextQuality.filter` turns the wanted values into the labelled sources NOT wanted (`exclude_quality:`), which the tier scope carries beside — never inside — its own filter (`TierScope::Scope#quality`), so it is neither dropped inside a bounded tier stretch nor makes a scope "narrowing"; `CatalogJoin#visible_passages`/`visible_documents` leave those sources out by key like the tier's own filter. Every lane reading the catalogue through Search, LemmaSearch or Proximity honours it — plain text, `--count`, `--scan`, `--near`, `--lemma`, the browse, `concord`; the lanes reading an index of their own (`--fuzzy`, `--translations`, `--annotations`, `--gloss-lines`, `--gloss` alone, `--similar`, the sign and character walks, the century count) refuse it in a sentence. A source with no label is never left out by the list (it makes no claim). Ranking raw OCR below edited text at equal score is NOT done: the ranked lane carries only passage ids in bm25 order, a contentless full-text index (`Store::Indexer.fts_contentless?`) cannot read its `source` column back to break a tie in the ORDER BY, and a post-join re-sort would need the score carried through every page assembly (precedence, by-work folding, the CJK merge) — the filter is the reader's tool until then.
- `passages_trigram` + `passages_trigram_scope` (P16-4, intertext design §4, same file and lifecycle): the fragment-search index behind `search --fuzzy` — a second FTS5 table over the SAME folded `text_normalized`, tokenized into character trigrams for infix/mid-word matching (`]μηνιν αει[` on a damaged papyrus). DOCUMENTARY SCOPE ONLY: sources flagged `fuzzy_index: true` in config/sources/ (papyri-ddbdp + oracc; an owner posture like `enabled`/`translations` — the whole corpus would cost 3.6–4.1 GB, the documentary shelves 257 MB measured at 6.43 B/char, 8.6 s build). The scope table records the slugs each build actually indexed, so the query surface reports real coverage instead of trusting config. Query semantics are two-phase: trigram candidates (implicit-AND MATCH of the fragment's trigrams — co-occurrence, not contiguity), then substring verification against the stored folded text (Query::Fuzzy). Sub-ms to ~10 ms measured live. Wildcard patterns (`Query::Pattern`): a `*` anchors the fragment in the verify phase (`*λογια` = at a word END, `λογ*` = at a word START, `*λογ*` = anywhere) and the surface prints how a starred fragment was read. This is the ONLY suffix/infix lane: the word index (`passages_fts`) answers whole words and trailing-`*` prefixes, and no index of distinct word forms exists that could expand a suffix library-wide without reading the whole term dictionary — so plain search REFUSES a leading/inner `*`, a `?` wildcard or a dot between letters in plain words naming what works, instead of letting the literal-quoting retry turn `*λογια` into the whole word λογια. A library-wide suffix lane would need a new derived index (e.g. a reversed-form vocabulary) — not built.
- `passages_translations` + `passages_translations_scope` (same file; the clarify-lane lifecycle): the annotation-held translations lane behind `search --translations`. Translation SIBLING documents are passages and need nothing here — `search --translations` reaches them through the main `passages_fts` (`Query::SiblingTranslationSearch`: the registry's `translations: true` sources as the in-MATCH source filter, each matching line paired with the original passage at its citation or `corresp` anchor through `Query::SiblingEdition`, the work-edition resolution `show --parallel` shares, read as a urn range on the documents' unique index; the coverage span is a bounded look-ahead for the next anchoring line; the scope line reads `source_stats_languages`); this lane covers the other shape — a source that keeps its rendering INSIDE the original passage's `annotations_json` under its own upstream key. `Nabu::TranslationKeys` is the per-source key registry (the `LemmaKeys` pattern; 17 sources since 2026-12-13, ~317k layer-bearing live passages censused 2026-10-22 across the first 14: coptic-scriptorium translation/_ar/_de/_horner, cdli + ebl ATF `tr.<code>` minus the `tr.ts` normalized transcription, hittite-glossed `trans_de`, corph, ud/old-nubian-ud sentence-comment `translations.*`, tamilex, corpus-oudnederlands, stgall-priscian, aclt `gloss`, diccas `gloss_en`, guaman-poma, ko-wikisource-mk `modern`, and tr-wikisource `translation` (the Orkhon lines' modern Turkish, 212 passages, joined 2026-11-27), wurzburg-glosses `translation` (the Thesaurus Palaeohibernicus English of the Würzburg glosses, joined 2026-12-13) and dfhg `translation` (Müller's Latin of the Greek historians' fragments, 8,274 passages by the dry parse, joined 2026-12-13); letterless values and declared to-do placeholders mint nothing), pinned against each adapter's real fixture output. The table is CONTENTLESS FTS5 with rowid = the ORIGINAL passage id (a hit names the passage to open — `nabu show <urn>`), one row per passage with every layer folded into one `translation` column by the generic fold (`Normalize.search_form` with no language — the query folds the same one way), plus the main table's `language`/`source` sentinel columns so --lang (the original's language) and --source/--axis filter inside the MATCH; the scope table records each source's indexed passage count — the render's coverage line. The query side (`Query::TranslationSearch`) re-extracts the matched layer from the catalog for the displayed hits only (the text lives once). Lifecycle: the reference rebuild derives it and stamps the `translations` stage; a sync refreshes the synced source's slice (delta grain when the refresh has one; never bootstraps a missing lane); `reconcile_stages!` and `rake index:translations` re-derive it standalone over a live catalog; an absent lane answers with that build hint, never a scan. `store/translation_index.rb` and `translation_keys.rb` sit in the index-core carve-out (they shape only fulltext rows).
- `passages_annotations` + `passages_annotations_scope` (same file; the translations-lane lifecycle): the declared annotation-layers lane behind `search --annotations` — the second search surface for passage-grain TEXT a source keeps in its own `annotations_json` that is neither a translation nor a token layer. `Nabu::AnnotationKeys` is the per-source declaration registry (the `TranslationKeys` pattern — declared, never sniffed): cantus `standardized` (Cantus' normalized spelling beside the manuscript's) and korpus16 `notes` (the print's marginal notes) first, then a second tranche — the spelling layers (ticha/grand-tour/emmo `regularized`, ninjal-textdb `normalized`, memis `diplomatic`) and the notes (cbeta `notes`, sefaria `footnotes`, suda-translations `notes`, statutes-realm `marginal_notes` + `heading`, senie `marginalia`, suttacentral `comments` + `variants`, socinian-letters `notes`, corph `textual_notes`, litopys `variants` + `notes`, comenius `notes` + `marginalia`, coptic-scriptorium/oshb/osta `notes`) — and a third: the reading aids (ninjal-textdb `kanji_kana`, ja-wikisource `kundoku` + `kana`, aozora `ruby` readings, ko-wikisource-mk `reading`, corph `latin_text`, stgall-priscian `priscian`, lotsawa-house `phonetics`) and the object-shaped notes (perseus-greek/perseus-latin/first1k-greek/pta `notes` apparatus, evans-tcp/ecco-tcp prints' marginalia, grand-tour `marginalia` + `editorial_notes`; eebo-tcp's held for its own sizing) — and tr-wikisource `transcription` (the Orkhon lines' vocalized reading, 212 passages, joined 2026-11-27) and belgu `transcription` (the editions' Latin transcription of each runic line, 3,247 passages, joined 2026-12-12), wurzburg-glosses `latin_text` (the glossed Latin of the Pauline epistles, `lat` fold) and dfhg `witness` + `commentary` (each fragment's source-author citation and Müller's Latin commentary, generic fold, 8,032 passages by the dry parse; both joined 2026-12-13): 35 sources; 2,336,455 layer-bearing live passages, 228.5 MB folded layer text, a 194.7 MB lane, censused 2026-11-07 across the first 31 (the per-source table lives on the registry). A value is a string, an array of strings (one layer per item), or — declared with `field:` — an array of OBJECTS each holding its text under that key (one layer per object; sibling keys never index); `markup: :html` strips inline tags first (suttacentral's comments); letterless values and declared placeholders (Cantus' `LACUNA`) mint nothing. Each key declares its FOLD: `:passage` — the passage's OWN language's `search_form` (Latin j/v, Slovene ſ), never the generic fold the translations lane uses for metalanguage renderings — or, for a layer plainly in a metalanguage, that DECLARED language (`eng` for the editors' English notes, `deu` for the Socinian letters' German commentary, `orv` for litopys' pre-reform Russian notes — a findability choice, its Cyrillic neutralization meeting both ѣ and modern spellings; `:generic` where the metalanguage varies) — and the query side folds the main search's way, the `Normalize.query_forms` union ORed (so `jam` reaches the Latin-folded `iam`). Same table shape as the translations lane (contentless FTS5, rowid = the passage id, one `annotation` column plus the `language`/`source` sentinels; scope table = the render's coverage line), same read side (`Query::AnnotationSearch` re-extracts the matched layer — the matching korpus16 note, not the page's first — for the displayed hits only), same lifecycle (stage `annotations`; sync slice refresh at delta grain; `reconcile_stages!`; `rake index:annotations`), plus a targeted builder: `rake "index:annotations[slug,…]"` (`AnnotationIndex.build_source!`) derives the named declared sources' slices alone, creating the lane if absent and leaving the stage stamp to a whole-lane pass. `store/annotation_index.rb` and `annotation_keys.rb` sit in the index-core carve-out. MCP: `nabu_search` `annotations: true`, the translations lane's shape (docs/mcp.md).
- `token_glosses` + `token_glosses_scope` (same file; the translations-lane lifecycle): the token-gloss lane behind `search --gloss WORD` with no query (MCP: `gloss` without `lemma`) — every WORD some source glosses WORD, across lemmas. The sources are `Query::TokenGlosses`' registry (bhsa/achemenet/ceipom English, aes/tlhdig German upstream lexical glosses; ceipom is the equivalence tier — the lemma-anchored filter reads its Latin-equivalent key, while the word rows here key its tokens by surface form, `LemmaKeys` carrying no equivalence key). Grain: one CONTENTFUL FTS5 row per distinct (source, passage language, lemma, gloss) among the live tokens — the lemma read through `LemmaKeys` exactly as the lemma index reads it, a lemma-less token keyed by its surface form — so a hit is a word ("מלך ‘king’, N tokens in M passages"), never a page of identical verses; contentful because the aggregate has no single catalog home to re-extract from. The folded `gloss` column (generic fold, both sides) plus the `language`/`source` sentinel columns are indexed; `lemma`/`display`/`form`/`passage_id`/`token`/`tokens`/`passages` are UNINDEXED payload, `passage_id` + `token` (the index into the passage's `tokens` array) pointing at the word's FIRST attestation (lowest passage id). The scope table records each source's word and glossed-token counts. Every attestation is one hop away through the lemma-anchored filter (`search --lemma X --gloss Y`). Lifecycle: the reference rebuild derives it and stamps the `glosses` stage; a sync re-derives the synced source's whole slice (a word row aggregates across passages — no delta grain; never bootstraps a missing lane); `reconcile_stages!` and `rake index:glosses` re-derive it standalone. `store/gloss_index.rb` and `query/token_glosses.rb` (the registry it reads) sit in the index-core carve-out.
- `passages_gloss_lines` + `passages_gloss_lines_scope` (same file; the annotations-lane lifecycle): the gloss-lines lane behind `search --gloss-lines QUERY` — the CONTENT search of the same upstream token glosses, at PASSAGE grain. The word-grain `token_glosses` lane answers which WORDS are glossed king; it cannot answer a question about a passage — a word row holds one gloss, so two glosses never meet in one match, a phrase cannot run from one token's gloss into the next ("to the king" is three BHSA tokens), and a hit is a word, not the verse that says it. Here each live passage whose tokens carry a gloss is ONE contentless FTS5 row (rowid = the passage id): its glosses in token order, one space apart — the interlinear gloss line (`Nabu::GlossLines`) — in one `gloss` column, plus the `language` (the PASSAGE's language, so `--lang arc` means Aramaic text) and `source` sentinels. Token grain was rejected: one row per token (~1.86M live) buys nothing a passage row lacks and loses co-occurrence and cross-token phrases. The sources are `Query::TokenGlosses`' declarations — ONE registry for both lanes, never a restatement; each `Field` declares the gloss's own language and that is the FOLD language (bhsa/achemenet `en`, aes/tlhdig `de`), never the passage's (Akkadian's sign-join fold would split an English "son-in-law"); the query folds once per declared gloss language, ORed (`GlossLines.query_forms`). Census 2026-11-07 (gloss-bearing live passages / glossed tokens / gloss text): bhsa 23,213 / 426,590 / 2.1 MB; aes 101,542 / 783,161 / 12.8 MB; achemenet 2,774 / 218,568 / 1.3 MB; tlhdig 188,121 / 432,413 / 3.3 MB — 315,650 passages, 1.86M tokens, 19.5 MB. The read side (`Query::GlossLineSearch`) re-extracts the displayed hits' tokens from the catalog and names the ones realizing a term (a phrase names every token it spans), plus a stored-text snippet of the gloss line. Same lifecycle as the annotations lane (stage `gloss_lines`; sync slice refresh at delta grain; `reconcile_stages!`; `rake index:gloss_lines`; the targeted builder `rake "index:gloss_lines[slug,…]"` / `GlossLineIndex.build_source!` creates the lane if absent and leaves the stamp to a whole-lane pass). `store/gloss_line_index.rb` and `gloss_lines.rb` sit in the index-core carve-out. MCP exposure is pending (docs/mcp.md parity table).
- `dictionary_meanings` + `dictionary_meanings_scope` (same file; the token-gloss lane lifecycle, stage `meaning`): the meaning lane behind `define --meaning WORD` with or without `--lang` (MCP: `nabu_define` `meaning`) — one contentless FTS5 row per live dictionary entry (rowid = the catalog entry id) over its short gloss and the leading lines of its body (first six non-blank lines, each cut at 240 characters), generic-folded, with `language` (the dictionary's) and `source` sentinels; the scope table holds each source's dictionaries and entries indexed. Sync slice refresh at whole-slice grain for dictionary-bearing sources; `reconcile_stages!`; `rake index:meaning`. `store/meaning_index.rb` sits in the index-core carve-out. Design and measurements: §11, lookup by meaning.
- Index lifecycle (P26-5): `nabu rebuild` keeps the pure-function guarantee — `Indexer.rebuild!` drops every fulltext-side table and regenerates the lot from the catalog, and it is the ONLY full-reindex surface (owner decision: no separate `nabu index` command). Syncs now maintain the index INCREMENTALLY: `Indexer.refresh_source!` deletes the synced source's rows from the FTS/lemma/trigram tables (the FTS tables are regular contentful FTS5, so per-row DELETE is real deletion; one streaming rowid scan stands in for the missing passage_id index) and re-inserts them from the current catalog, rebuilds `alignment_refs` only when the source holds a registry witness document, and moves the reflex closure at the delta grain (below) — re-walking it only when the crosswalk itself changed. The contract is ROW IDENTITY — after a refresh, the fulltext state equals what a from-scratch `rebuild!` would produce (test-pinned) — and the sync line's "indexed N passages (slug)" is the SOURCE's count, never the corpus total. Index-inert grains (`:notes`, `:language`, `:source` — no passages, no dictionary entries) skip index work entirely. Since P110-1 a passages-grain sync with no secondary dictionary lane ALSO skips the slice refresh when its load moved nothing in or out of the live passage set (`LoadReport#passages_changed?` — metadata/license/retirement reconciles and pure idempotent re-parses; the skip is announced, and row identity holds because the passage rows the index serves did not change); a lane-bearing sync still runs the step for its lane's sake, on its load's delta, so a passage-quiet one writes no slice row. This is the root fix for the P109-5 pathology: a metadata-only re-parse of a big source used to pay a whole-slice FTS delete+reinsert that re-derived nothing. Since P111-1 the delete+reinsert path is hardened for big CONTENT-BEARING slices too: at/above `Indexer::BULK_SLICE_THRESHOLD` ids (500k; contentless shape only) the slice runs in bulk write mode — `deletemerge=0` for the pass, so the contentless-delete tombstone storm appends merge-free instead of repeatedly rewriting multi-GB segments as their tombstone ratio climbs (the measured 6h18m pathology); the default is ensure-restored (persisted config), and an announced bounded loop of incremental `('merge', N)` commands consolidates afterwards. automerge and crisismerge are deliberately NOT touched: fts5 hard-caps TOTAL segments at 2000 (`fts5AllocateSegid` → SQLITE_FULL, which reads as "database or disk is full") and clamps crisismerge to 1999 per level, so disabling automerge lets a big insert flood hit the total cap before any crisis merge can fire and leaves the index write-WEDGED — even merge commands need a segment allocation (the 2026-10-01 at-scale lesson, confirmed from fts5_index.c and by structure-record census: the live index stood at exactly 2000/2000). A bulk slice also runs with no wrapping transaction (statement batches autocommit so WAL auto-checkpoints stay effective; TRUNCATE checkpoints at completion and through the merge loop), trading atomicity for completability — safe because delete+reinsert is re-entrant, and honest because the fulltext file records unfinished slices (`slice_refreshes`: pending at start, finished at end, cleared by full rebuild). The sync skip-gate defers to that marker, so a crashed refresh — which leaves the index behind the catalog while the next idempotent load changes nothing — is healed by the next sync rather than skipped over. The heal's lemma census is bounded to the healed source: `slice_refreshes` records each run's transaction SHAPE — an "atomic" run's crash rolled the lemma writes and the census delta back together, so the heal's own before/after delta is exact; a "bulk" run journals the source's whole contribution to lemma_frequencies and the reflex stats (`lemma_census_baselines`) before its first destructive write and moves the census by baseline → the source's current contribution, clearing the baseline in the same transaction, so a crash leaves the baseline for the next run to finish the move exactly; a marker of unrecorded shape applies its own delta and flags the census stale (`lemma_census`) for the maintenance rail — no corpus re-census runs inline. Heals are EXACT where the row-sha sidecar answers: `fts_row_shas` records, per indexed rowid (= passage id), its source and the first 8 bytes of the catalog `content_sha256` it was indexed from — removed before any of the row's fts/lemma rows go, upserted as the last statement of each insert batch, so a current sha means fully indexed at the fts+lemma grain and a crash only ever leaves the sidecar behind. A pending slice whose source has sidecar rows diffs catalog-live (id, sha8) against the sidecar (plus a rowid probe for unrecorded non-live ids) and re-does exactly the drifted rows on the fts+lemma grain; every other lane (trigram, coverage, annotation lanes) keeps its whole-slice heal, and the lemma census heals by the run-shape rule above. A fulltext predating the sidecar keeps the full-slice heal; the table arrives at the next full rebuild or full-slice rewrite and is never an incremental-readiness prerequisite. The ordinary small slice keeps its single-transaction atomic swap. Since P168 the deletemerge deferral and its consolidation loop govern EVERY slice write against the contentless shape, whatever its size: a 17,505-row ndl-kotenseki delta hung 5h+ inside `fts5IndexMerge → fts5DataDelete` against a 57 GB index carrying the tombstone debt of many earlier incremental syncs — the old gate measured the delta while the hazard is the index's accumulated debt. `BULK_SLICE_THRESHOLD` now decides only the transaction shape (atomic swap below it, autocommit + checkpoint at/above it); on a debt-free index the consolidation probe exits after one no-op merge chunk per table. Since the incrementality review the sync path never consolidates beyond that one bounded probe chunk per table (`Indexer::SYNC_PROBE_CHUNKS`): an index's standing merge debt is O(index), not O(Δ), so debt the probe leaves (a level still holding ≥4 segments — fts5's usermerge line, `IndexMaintenance::DEBT_LEVEL_SEGMENTS`) is REPORTED as a durable note naming `nabu index maintain`, never paid inline. The insert side gained the same ownership after the 2026-11-11 crisis-merge stall (a 3.77M-row refresh ran its insert loop in ~10 min, then one statement ground a single merge for 3h+ with 26 GB of WAL: an insert flood that outruns automerge's per-write budget lets a level reach crisismerge = 16, and fts5 then merges that level to completion inside the triggering statement). Every governed batch loop — the rebuild's streaming fts+lemma pass, the cjk passes, and the slice/delta insert and delete loops — now runs the merge governor (`Indexer::FtsGovernor`): every 25 batches it reads the live structure record and, when any level holds more than 8 segments (half of crisismerge — the crisis-distance invariant) or the total passes `FtsStructure::SEGMENT_WARN`, advances bounded `('merge', N)` chunks until both limits hold, then checkpoints when no transaction is open. The engine's automerge/crisismerge settings stay untouched; the governor keeps the structure so far from both triggers that they are never reached. A fulltext file that is missing tables (first sync) or predates the tier column falls back to the full rebuild. Since P112-1 the slice rewrite is itself the FALLBACK: the loader emits the load's changed-passage id/urn sets (`Store::IndexDelta` on `LoadReport` — per-document staging so a quarantined document contributes nothing; a document re-entering the live set carries ALL its live passages, because its unchanged rows left the index at withdrawal), and `refresh_source!` with a usable delta refreshes at the DELTA GRAIN: exactly the changed rowids are deleted and exactly the upserted rows re-derived across fts/trigram/lemma/coverage, with lemma-frequency and silver scopes narrowed to the changed urns (char_postings, a decomposable per-source aggregate, moves by exact decrements + increments: a changed row's old contribution is read before the slice's first write — nothing for a row the sidecar never recorded, the catalog text for a recorded row whose sha still matches, the old Han set from passage_chars for a revised row of a Han-pure source — and where the grain cannot recover it (a mixed-script revision, a slice predating the sidecar) the source's postings are flagged stale in `stale_aggregates` (`Store::StaleAggregates`) for the maintenance rail to recompute, never re-read whole inline; a delta never applies arithmetic over a stale base, a whole-slice refresh re-derives the source outright and clears its flag, and a full rebuild drops the table). Sync index cost is thereby proportional to what the load changed, bulk mode binds to the delta's write volume, and tombstone volume stays proportional to churn — retiring the segment-pressure class at its source. The CJK bigram lane is deliberately absent from the whole-slice grain since 2026-11-11: it is REBUILD-CADENCE for slices — rewritten whole only by the rebuild paths (the full rebuild's corpus stage, and the incremental rebuild's `Indexer.refresh_cjk_lane!` after its replays, which rebuilds the lane WHOLE as a linear announced append — no tombstones — whenever a flagged source replayed or the config flags drifted from the built scope), so between rebuilds the lane serves the last rebuild's rows, at most one rebuild-cadence stale; the in-place multi-million-row slice rewrites this replaces were the measured multi-hour engine-grind class of 2026-11. The one slice-side write is the ARRIVAL append (`Indexer.cjk_append_plan` / `append_cjk_source!`, cost class `cjk_append` = arrival): a source flagged `cjk_index: true` after the lane's last build is absent from its built scope, so the slice refresh (`index refresh SLUG`, a sync's index step) appends THAT source's live passages to the standing lane — the build's own announced, batch-ticked linear insert, no delete — and writes its scope row, both in one transaction on the lane file (a crash rolls back both: the source reads "flagged but absent from the built scope" in `index doctor`, which names `bin/nabu index refresh SLUG`); never the whole-lane rebuild, never another source's rows; once in scope the rebuild cadence owns its slices again. Since 2026-12-30 the lane also takes the DELTA grain within `Indexer::CJK_DELTA_ROW_BUDGET` (10,000 changed rows): a source in the lane's built scope and still flagged, refreshed on a load delta or a sidecar diff, deletes exactly the changed rowids from the lane and re-inserts the upserted live rows with their current text and language, in the slice's own unit under the merge governor — tombstones proportional to the churn, never the source's slice (MEASURED 2026-12-30: a parse-only sync restaged 71 lines of the Samguk yusa from Literary Chinese to Old Korean, text unchanged; the lane's language column, minted at write time, kept them under `lzh` until the next rebuild, so every mid-run substring search missed them under `--lang oko` and found them under `--lang lzh`). A delta past the budget is left to the next rebuild with an announced line; the whole-slice grain, a heal and the incremental rebuild (`cjk_append: false`) keep the rebuild cadence. It runs after the slice's finish stamp, announced with the row count and priced from the last append's rate or the lane build's corpus `cjk` row over the lane's own row count; past the 15-minute inline budget an unattended sync HOLDS it under the shadow's rule (decided before the first write; the slice pending, `SyncRunner::IndexHeld` with `write_path: :cjk_append`, the one command named). The incremental rebuild switches it off (`cjk_append: false`) — its lane refresh rebuilds a flagged replayed source's lane anyway. With no usable delta — the deferred `index refresh` (it holds none), an overflowed delta (>250k entries — the sets are freed), the behind-slice heal of an idempotent sync — the refresh works the SIDECAR DIFF (`Indexer.sidecar_delta`, `slice_plan`'s `diff:` grain), not the whole slice: the exact heal's merge-walk of the catalog's live (id, sha8) set against the row-sha sidecar, outside a crash, turned into an uncapped `IndexDelta`, so every lane runs the delta grain and a load that only added documents APPENDS (MEASURED 2026-12-08, the root cause: the deferred refresh of a +21,242-volume wellcome load had no delta, so it rewrote the whole slice — 1,130,632 unchanged rows deleted, past the 1M ceiling, the whole 144M-row index rebuilt as a shadow, 75 minutes for a tail append). The diff's "deleted" count is exact from the walk (the changed ids the sidecar records); unrecorded LIVE ids below the source's recorded tail — the only rows a finished run can leave in the index unrecorded (a slice predating the sidecar, later topped up by delta writes; ids only grow, so an add-only load's new ids are never probed) — are probed against the index, the ones it holds counted deleted (so nothing is indexed twice) and the source's char postings flagged stale (their old contribution is unknowable). A source with a secondary dictionary lane takes the same grains — the load's delta inline, the sidecar diff on `index refresh` — because the lane's entries feed no passage-keyed row (fts, lemma, sidecar, coverage and annotation rows are functions of the passage rows alone); what the lane does move is read by the per-source clarify and meaning lanes, which every refresh re-derives anyway, and by the reflex closure, which the step re-walks (`reflexes_changed`, O(crosswalk), ~20 s live) when the sync's lane load moved an entry and on every `index refresh` of such a source (MEASURED 2026-12-20: oracc, whose lane had kept it on the whole-slice grain, rewrote 1,920,693 rows for a six-document change, past the ceiling into the whole-index shadow). The whole-slice rewrite remains for: a source whose sidecar records nothing (no diff to take), a HEALING refresh (its own exact heal diff, above), the incremental rebuild's replay (it re-derives a CODE change, which the shas cannot see either), and `index refresh --whole-slice` (a registry posture change — a lemma tier, a fuzzy flag — likewise). Row identity against a from-scratch rebuild is test-pinned at the delta grain and at the diff grain (`test/store/indexer_sidecar_diff_test.rb`: add-only past a lowered ceiling appends and never shadows; a minority revision rewrites only its rows; a withdrawn document leaves; a second refresh changes nothing), and so is the grain itself (an out-of-delta row is never rewritten). P112-3 adds the operations surface: a finished slice STAMPS the catalog state it serves (live rows + max passage id on `slice_refreshes`), and `nabu health` cross-checks stamp vs live catalog — any future skip-gate hole surfaces as a loud `index_slice_stale`/`index_slice_pending` finding instead of silent staleness; `Store::FtsStructure` parses the fts5 structure record (segments against the hard cap of 2000, pages, tombstone share) and health warns at ≥1200 segments / calls anomaly at ≥1600; `nabu index doctor` prints both and `--consolidate` runs the bounded merge loop standalone. The doctor compares each stamp with RECORDED state — the write-time live-passage count in `source_aggregates` and the index-only newest live passage id (`Indexer.source_max_live_passage_id`) — never a count of every stamped source's passages (that walk cost about 75 s on the live library); a catalog without the aggregates row counts live. P168 adds a per-source index cadence: `index_policy: deferred` in `config/sources/` (default `inline`) makes a sync load its documents and skip ALL inline index work — no slice refresh, no heal probe, no alignment-registry refresh — announcing the deferral and carrying `indexed: :deferred` on the Outcome (the sync line prints "index DEFERRED — run bin/nabu index refresh <slug>"); `nabu index refresh <slug>` runs the slice refresh for one source — on the sidecar-diff grain above unless `--whole-slice` — through the sync path's own `reindex!` (`SyncRunner#index_entry`), same stages and stage timings; `nabu index refresh A B …` refreshes several as ONE WAVE (`SyncRunner#index_entries` → `Indexer.refresh_sources!`, below). The paced-crawl citizens (ndl-kotenseki, wellcome, pleias-french-books) declare it, so their index runs once per wave rather than once per slice; `test/index_policy_conformance_test.rb` fails any source whose adapter declares a `PacedCrawl::Schedule` yet sits inline without a stated reason on its row (`index_policy: inline   # inline because: <reason>` — damos, korpus16 and mdz-protestant carry one: complete, slice-sized corpora far under the in-place row budget). Meanwhile the slice reads BEHIND (the max-live-id probe), and `index doctor` lists every deferred source as BEHIND or current — a deferred wave with no freshness stamp would otherwise read as fresh. Lane files (the incrementality review's split): the cjk bigram lane and the trigram lane live in their own files, `db/fulltext-cjk.sqlite3` and `db/fulltext-trigram.sqlite3` (`Store::Lanes`), so a lane's merge debt, WAL and page cache never touch the 57 GB search core and a lane drop is a file delete. `Store.connect_fulltext` ATTACHes each lane file that exists (schemas `lane_cjk`/`lane_trigram`, the connection riders applied per schema); SQLite's unqualified-name resolution keeps every reader unchanged, and no statement joins a lane to another table (verified at the split — lanes are MATCHed alone and bridged by id lists). A connect never mints a lane file: absence reads exactly like the old missing table. Only a lane build creates the file (drop a pre-split main-schema copy first, so it cannot shadow the file), and every build is crash-honest (the Nov 2026 crash-loss incident: a rebuild that died mid-reindex left the cjk lane empty with an empty scope, because the build dropped its tables first): `Lanes.build!` writes a fresh `<lane>.building` file attached under the lane's own schema name, seals it (checkpoint, rollback journal), removes the serving file's sidecars and renames the new file over it — a raise re-attaches the untouched old file, a kill leaves it serving and the orphan for the next build to clear. `nabu index doctor` prints a lane-coverage check (`Store::LaneCoverage`): config flags vs the built scope vs per-source row presence (an exact sentinel-token MATCH on the cjk lane, a LIMIT-1 passage-id span probe on the trigram lane, the span's ends read off the indexes — the newest live passage, the oldest live document's first passage — never a walk of the source's passages), every disagreement — absent lane, unbuilt flag, de-flagged scope row, zero rows — a loud ⚠ line; `nabu rebuild` drops the lane files with the main file (`Store.drop_fulltext_files!` — a regenerated catalog re-mints the passage ids lane rows name). Index writers supervise themselves (the incrementality review's R6): `sync`, `index refresh`, `index doctor --consolidate` and both `rebuild` flavors run under `Nabu::IndexWatcher`, a forked watcher SUBPROCESS — the sqlite3 gem holds the GVL through a whole `sqlite3_step`, so no in-process watchdog can fire inside the statements that ground for hours. (Where the platform has no fork — Windows Ruby — the writer runs unsupervised and the arming line says so; the command itself is unchanged.) The writer's progress events are teed into a transient heartbeat file (`db/.index-writer-<pid>.heartbeat`); the watcher samples its age and the writer's ps state, prints a heartbeat line once ticks stall for 10 min ("no progress tick for 12m — inside one statement …; last stage marker: index slice: …; fts5 merge suspected" — the heartbeat keeps the last stage marker beneath the last event, and the merge suspicion is voiced only when that marker is an index stage, so a quiet fetch reads as a fetch), and KILLS ONLY A STALLED WRITER: the default kill is the stall kill (`IndexWatcher::STALL_KILL_SECONDS`, 30 min) — it fires only after a window in which the writer showed NO progress of any kind: no heartbeat tick, no change in the size or mtime of the fulltext file or its WAL/journal (an fts5 merge, a shadow build — a table inside the same file — and a checkpoint write there while ticking nothing), and no CPU spent by the writer's process tree (read-only phases inside one statement — a sidecar diff walk, a census snapshot, a sort spilling to the temp dir), and while it was not queued at the catalog write window. A writer past its ledger estimate is never killed: the estimate is one past run (MEASURED 2026-12-08: a 15-minute kill armed at 2.5× an estimate taken when the source was a seventh of its size killed the writer at 3,446,000 of 3,446,025 rows; the same wall clock killed a near-finished consolidation twice on 2026-11-21), so past 2× the run's estimate (floored at 5 min) it prints an `OVERRUN` line, repeated every 30 min, and keeps watching. `--deadline MINUTES` typed by the operator adds a wall-clock kill (their choice); `--deadline 0` disables every kill; the rebuild flavors arm no kill unless asked. A kill SIGTERMs then SIGKILLs the writer and runs the hygiene an ensure-block cannot: a read-write connect (replaying the engine-config intent journal), a TRUNCATE checkpoint, and the refreshed source's slice marker left pending — the hygiene line naming the one command that heals it, `bin/nabu index refresh SLUG`, with no flags (an `index refresh` over slices that are all pending is a HEAL: its preflight prints the price but never refuses it for length; only an operator's typed `--deadline` that cannot cover the forecast still refuses). A writer that dies on its own without a clean finish earns the same hygiene. A dead index step heals itself: a detached load (`Ops::LongRuns::LoadRun` — `runs start load`, a crawl's follow-up and periodic loads) whose `index refresh` step fails, or whose sync step fails after the watcher reported its slice left pending, announces one `HEAL` line and runs the index refresh once more; only a second failure ends it failed, its result naming the heal command; a sync's inline index step that RAISES is retried once in-process the same way (`SyncRunner#inline_reindex!`); a sync started by hand on one source that the watcher kills on a stall cannot retry itself, so the watcher starts the heal once itself after its hygiene — `bin/nabu index refresh SLUG --accept-long`, detached in its own process group, its output in `local/runs/heal-SLUG-<stamp>.log`, the `HEAL` line naming its pid and log (`IndexWatcher::Heal`); a run's own sync heals in its run, a sweep names no one slice, and a deadline kill — the operator's own limit — never heals. A stage opened with a ledger estimate also carries its budget in the heartbeat (`budget <open epoch> <seconds>`, cleared by the next stage); once that stage is still open at 2× its estimate (floored at 5 min) the watcher prints an `OVERRUN` line (again every 30 min while it stays open) — informational, never a kill. Given a run log (the full rebuild's `Ops::RunLog` file) the watcher writes every line there as well as to the terminal. The intent journal (`engine_intents`, `Store::EngineIntents`) is the partner piece: every bulk merge-setting application (deletemerge=0) is journaled with its restore and the writer's pid BEFORE it applies, cleared by the ensure arm, and replayed-to-restore by the next read-write `connect_fulltext` for any writer that is gone — a kill can no longer leave deletemerge=0 persisted (it did, twice). The aggregates (char postings, coverage, sign twins) deliberately stay in the main file: they are written inside the slice transaction beside passages_fts and read back by the very pass that writes them. Connection profile (P112-3): every connect applies a 64 MiB page cache + mmap (engine-clamped), and fresh database files are minted at page_size 8192 — except the catalog, minted at 32768 through `Store.connect_catalog` (the full rebuild's fresh file and a bare clone's first sync; measured on a 500k-passage sample: file −9.1% against 8192 as table-leaf unused space falls 14.0% → 5.0%, urn lookups unchanged, scattered single-row update WAL ×3.2 — acceptable for a bulk-loaded file; cache sizes are KiB budgets, so memory is unchanged). The pragma is a documented no-op on existing files, so each file generation adopts its size at its next from-scratch creation; `db:snapshot`'s VACUUM INTO keeps the source's size. Every read-write fulltext connect also pins `synchronous=NORMAL` under WAL (the index is derived-of-derived and re-runnable; this SQLite build already defaults WAL connections to NORMAL via `DEFAULT_WAL_SYNCHRONOUS=1`, so the pin makes the posture explicit and build-independent — the catalog connect sets nothing), the sync/index-refresh writer (`SyncRunner#reindex!`, `writer_profile: :index`) raises its page cache to 512 MiB, and `Indexer.checkpoint_wal!` returns the `wal_checkpoint(TRUNCATE)` row and announces a reader-pinned refusal instead of degrading silently.
- The maintenance rail (the incrementality review, R4): `nabu index maintain` (`Store::IndexMaintenance`) owns ALL corpus-scale index work the proportionality law keeps off the write path — every flagged stale aggregate recomputed and its flag cleared (char postings per source, the reflex closure re-walk, the corpus lemma census via the frequency rebuild plus the reflex corpus pass), every fts5 table (main and both lanes) consolidated in bounded chunks to the engine's no-op probe, the WAL truncated (its own announced stage, `maintain: wal checkpoint (TRUNCATE)`, ledgered as `wal_checkpoint`), and the structure gauges reported before and after. It is announced stage by stage with the ledger's estimate, ledgered under its own kind (`maintain`), and runs under the index watcher, which kills it only when stalled (no progress of any kind for 30 min — never for running past the ledger estimate; `--deadline` adds a wall-clock kill, 0 disables every kill). Resumable by construction: each flag clears with the recompute that settles it (a flag a sibling recompute already settled is re-checked and skipped) and every merge chunk is its own committed statement, so a killed run leaves exactly its unfinished work. An unknown flag refuses loudly rather than clear what it never settled. Owner- or cron-fired between phases; `nabu index doctor` lists the stale flags it owes.
- The reflex closure at the delta grain (the incrementality review): the closure depends on passage_lemmas ONLY through the gold language set (every crosswalk key of a gold language is emitted, attested or not), and `reflex_root_stats` is a sum over passages — so a lemma-bearing refresh no longer runs the corpus pass (a grouped distinct count over the whole gold lemma table plus a full crosswalk walk). It moves the stats by its own rows' before/after gold languages inside the slice transaction (`ReflexRootsIndexer.stats_snapshot`/`apply_stats_delta!`), deletes the closure rows of a language that left the gold set, and flags the closure stale (`reflex_closure`) when a language the crosswalk names ENTERS it (its rows need the whole walk — the maintenance rail's job). A crosswalk change (a dictionary sync) re-walks the closure alone (`rebuild_closure!`, the gold set read from the stats) and keeps the stats, which no crosswalk edit moves. The corpus pass stays the reference — the full rebuild and the rail run it; the delta grain is test-pinned row-identical to it.
- Big rewrites become shadow builds (the incrementality review), classified by rows DELETED (the mid-delta design, 2026-11-23): the pathology the shadow guards against — tombstones plus merge debt the engine repays inside one later statement (the 2026-11-11 stalls, kanripo's 6h18m) — is caused by rows deleted into a built structure, not rows written; a 580k-row NEW source deleting nothing once paid a ~135M-row shadow for a pure tail append. So each passages_fts write counts the doomed rowids the index actually holds (the row-sha sidecar's membership; conservative — every doomed id — where the sidecar cannot vouch: a source slice predating it, a heal's whole-slice rewrite; a heal's exact diff also probes its unrecorded ids against the index, since a bulk run killed between a batch's fts insert and its sidecar upsert leaves the index ahead) and takes one of three paths: deleted = 0 → APPEND with no row cap (the batch-ticked governed writer, no delete statement); 0 < deleted ≤ `Indexer::REWRITE_CEILING` (1M, deliberately conservative) → REWRITE in place (delete + append); either followed by an EAGER consolidation — the merge governor's own bounded positive `('merge', N)` chunks and stall detection, outside the write's transaction, until every level is back under the governor's limit (automerge/crisismerge untouched) — so the debt is repaid on our clock, ticked (every governor relief on the sync path is ledgered as stage `fts_relief`, kind `sync`, scope the table, its rows the over-limit level's page count read from the O(1) structure record before relief starts — a seconds-per-page rate that prices a big write's relief debt; recording only, the relief unchanged); past the ceiling, or when the ledger-priced rewrite forecast exceeds the shadow's (latest rated `fts_shadow` row's pace × the index's O(1) row total from the fts5 averages record, less the deletions, plus the writes) → the SHADOW, unchanged. The rewrite side is the fitted unit price (`StageTimings.unit_price`): a least-squares line, a fixed part plus a per-row part, over every rated `fts_rewrite` run of any scope, and past the biggest measured run never less than that run's pace scaled — MEASURED 2026-12-26: the earlier price, the latest rated run's seconds per row, read a 4-row run's ~27 s fixed tail as 7 s a row and priced a 7,697-row rewrite at ~919 minutes against a ~100-minute shadow, holding an index step the rewrite then did in 99 s. The decision logs one line at choice time (`fts write path: <slug> — <path> (N written, N deleted; forecast …)`) and the in-place unit is ledgered under `fts_append` / `fts_rewrite` with the rows it touched, so the ceiling is raised from measured timings. A unit that printed a forecast ledgers it beside its measurement (kind `forecast`, the measurement's scope, stage, rows and finish time), and `nabu index doctor` flags every forecast that missed its measured time by more than 5× either way (`StageTimings.forecast_lines`). Bucket-sharded fts5 tables were rejected: bm25 statistics are per table, so ranked results would reorder. The trigram lane (no sidecar) keeps the rows-written budget (`Indexer::IN_PLACE_ROW_BUDGET`, 100k). A shadow's new content is built APPEND-ONLY and swapped in whole, the old structure dropped — zero tombstones, zero merge debt, linear announced batch-ticked cost. passages_fts takes the in-main-file shadow-table grain (`passages_fts_shadow`): filled from the catalog with exactly the old table's membership — every row the row-sha sidecar records for the other sources (so a deferred source's behind slice stays behind) plus the refreshing source's live rows — then one transaction drops the old table and renames the shadow over it; the lemma table, sidecar and aggregates keep their in-place B-tree slice writes with the fts half of each batch skipped. The shadow needs a complete sidecar — complete per source, row for row: every other source's indexed rows (counted through the index by its source sentinel token) must be recorded, so a slice predating the sidecar, or one recorded only in part (pre-sidecar rows topped up by recorded deltas, a killed bulk run's unrecorded tail), blocks it — and such a file stays in place, announced, until a full rebuild backfills it. ("Any recorded row" once vouched for the whole slice, and the shadow silently dropped the unrecorded rest; the per-source count costs one doclist walk per source, ~26 s over the whole live index, once per shadow decision.) The trigram lane takes the lane-file grain: an over-budget write runs `rebuild_trigram!` through `Lanes.build!`'s crash-honest swap. The shadow is built under the pending marker before any destructive slice write; a killed build leaves the old table serving and an orphan the next refresh drops at entry. A WAVE refresh (`Indexer.refresh_sources!`, `nabu index refresh A B …`) pays that pass at most ONCE for many sources: every member's entry state is planned first, the members' summed write counts go through the same classifier (individually small rewrites whose deletions sum past the ceiling still take the shadow), and one shadow holding every non-member's recorded rows plus every member's live rows is built and swapped (stage `fts_shadow`, scope `corpus`); each member then runs its lemma/sidecar/aggregate/lane stages in place, per source, with the fts half done. Members not already pending are marked pending before the build (a member already pending keeps its recorded shape), so a death after the swap leaves the index ahead of every unrun member's sidecar, never behind; an incomplete sidecar outside the wave is announced and each member falls back to its own path. The preflight gate (`Nabu::IndexPreflight`) is the law's tool-side enforcement: `sync <slug>` and `index refresh <slug>` print their index stage plan BEFORE opening any db and refuse a predicted inline total past 15 min unless `--accept-long` — when the command runs off a terminal (a detached run, a script, an agent: an unattended long pass must be asked for). Typed at a terminal (stdin and stderr both a tty — `IndexPreflight.attended?`) it prints the price and "longer than the inline budget — running; Ctrl-C stops it and `bin/nabu index refresh SLUG` continues" and proceeds; a heal over pending slices proceeds either way. A sync (its load not yet parsed) plans each stage's latest ledger time, labeled "last run, not scaled", and its write unit at the fitted price over the rows its last row-counted writes wrote, labeled as such; `index refresh` knows its write (`Indexer.fts_forecasts` → `fts_write_forecasts`, the classifier's decision per member on the grain the run takes) and prices the unit BY ITS ROWS (`IndexPreflight.price_write`: `fts_append` over the rows written, `fts_rewrite` over written + deleted, at the fitted unit price of that stage — `StageTimings.unit_price`, the fixed part plus the per-row part over every rated run, never below the biggest run's pace past it, since a small run's fixed ~27 s tail would otherwise be multiplied by the rows — in place of the `index_slice` last run it contains; no rated row = "UNPRICED … cannot be scaled", the shadow's conservative floor over the rows), and its watcher estimate (the OVERRUN basis and the run card's price — never a kill basis) reads that priced plan (`IndexPreflight.refresh_estimate`) — MEASURED 2026-12-08: e-rara's refresh priced its slice at the last run's 4m06s while writing 3,446,025 and deleting 798,687 rows, and the 15-minute deadline then armed from estimates killed it inside the stage (priced now: ~16m14s; the watcher now kills only a stalled writer) (a source with no history plans nothing and passes; `--all`/`--axis` batches and `index_policy: deferred` sources are not gated at sync time — each member still runs under the index watcher). `index refresh` also FORECASTS its passages_fts shadow build (`Indexer.fts_shadow_forecasts`, read-only, from the same write counts, ceiling, ledger forecast and sidecar completeness the run decides on — its load has already landed, unlike a sync's): the refreshed slices are the delta but the shadow is the whole index (measured 2026-11-21: slices priced ~13m, an hour-long ~95M-row shadow the slice-priced watcher deadline killed three times, each kill discarding the whole build). The forecast is priced as its own stage `fts_shadow` — the latest such ledger row of any scope, scaled by its recorded row count (shadow builds now ledger the rows they wrote), else a conservative floor from the forecast's size — and its seconds join the watcher's estimate; the gate refuses up front when a TYPED positive `--deadline` is under 1.25× the priced slices + shadow (`IndexPreflight::COVER_MARGIN` — a 75m deadline against a 73m33s run still died under contention; `--accept-long` does not bypass it), or under the ordinary budget rule above when the total passes the budget, naming the stage and its price. No refusal ever suggests a `--deadline` (a typed deadline is a wall-clock kill, the hazard the stall kill removed): it says "Proceed without --deadline" and/or "with --accept-long". An unpriced shadow is no refusal of its own — its line says UNPRICED and its conservative floor joins the total. A refresh against a fulltext that is not incremental-ready (a table missing or predating its shape) takes the FULL index rebuild fallback instead of a slice: `index refresh` prices it before the writer opens as its own stage `index_rebuild` — the summed latest `rebuild`/`corpus` rows of the rebuild's index stages (`Rebuild::INDEX_ETA_STAGES`, the read the rebuild's own banner carries), its seconds joining the watcher's estimate — and refuses it on the shadow's terms (past the budget without `--accept-long` off a terminal, or a typed `--deadline` under the margined cover); an unledgered fallback announces a first run and proceeds. The fallback also announces itself inside every refresh (sync included) with that same estimate whenever a measured rebuild prices it (a fresh box's unmeasured bootstrap stays quiet — the non-tty no-estimate rule).
- Derivation stamps + `rebuild --incremental` (P36-1): `derivation_stamps` (catalog, migration 017) records, per replayed source, the fingerprint its derivation satisfied — `Nabu::DerivationFingerprint`'s four-input rule plus registry posture: (1) canonical bytes (git-backed trees: HEAD sha per embedded repo + the git-excluded `.attic/` content hashed explicitly; everything else: sha256 over every file's bytes; a git tree with non-attic local modifications has a WEAK identity: no stamp, never skipped — with two vouched carve-outs: (P90-4) a ` M` entry whose HEAD blob is a git-LFS pointer naming exactly the working file's sha256+size is an LfsFetch materialization, so HEAD still names the bytes; and (the declared-materializations rule, 2026-09-03) a `??` entry under a path the adapter DECLARES via `Adapter.materialized_paths` — the fetch's own deliberate artifacts beside upstream's tree (digiliblt's tarball extraction into `texts/`, suttacentral's pinned `parallels/parallels.json`) — is tolerated and its bytes are hashed into the identity like the attic's, vouched never trusted blind; any other dirt beside these poisons the whole tree. THE PATTERN: a fetch that materializes anything into canonical/<slug>/ must declare it, or the source pays a full re-parse on every incremental rebuild; **plain-tree identity memo (P116):** a non-git tree's identity is memoized in `db/canonical_identities.json` (`Nabu::CanonicalIdentityCache` — DERIVED, deletable at any time at zero correctness cost; never tracked, as `.gitignore` ignores everything under `db/` except the migration folders), each entry named by the tree's path RELATIVE TO THE CANONICAL ROOT (memo format 2: the file carries no machine path and a relocated checkout keeps its entries; a format-1 file with absolute keys reads as empty and the next sweep rewrites it), keyed per tree on a census digest over the identity code's own sha (this file + `derivation_fingerprint.rb`) and the FULL file census walked exactly as the identity walk walks it — every file's relative path, size, mtime_ns, ctime_ns, inode and device; any drift (add, remove, rename, resize, retime, in-place rewrite) misses and re-hashes that tree whole. ctime closes the restored-mtime hazard (the kernel stamps it on every change; no user call sets it), and a census with any file changed within 2 s of the census start is never STORED (the racy-git rule), so no later same-tick change can share a stored key. Trees with a `.git` anywhere bypass the memo (git vouches for them); **git-repo identity memo:** each embedded repo's tokens (HEAD sha + attic + declared materializations) are memoized in `db/git_identities.json` (`Nabu::GitIdentityCache` — DERIVED, deletable, untracked, entries named relative to the canonical root as for the plain-tree memo) so a warm sweep pays no `git status`/`rev-parse` for an untouched repo (kanripo's 5,162 repos: ~80 s → ~5 s). The key is the same census discipline over the repo's whole working tree (every file except its own `.git/`, ignored and attic files included) PLUS every `.git/` file except `objects/` (content-addressed, immutable), `logs/` and `hooks/` (consulted by neither answer) — HEAD, index, packed-refs, loose refs, config, info/ — salted with the repo's root-relative path, its declared materializations and the identity code's sha. Only STRONG answers are stored, so an entry is a past clean vouch by git that is re-served only while the census proves the vouched bytes and HEAD unchanged; a commit, checkout, reset, fetch, `git add`, index touch or any working-tree edit misses and pays the full git call, and a dirty repo pays it every sweep. The identity pass runs `git --no-optional-locks status`, so it never rewrites `.git/index` (a pure reader of canonical/). Git's global config/environment/binary are unkeyed by design: they can change git's opinion of a tree, never the census-proven bytes or HEAD a stored entry names. The sweep's closing tally reports both memos' per-sweep hit/miss counts; the full rebuild never READS the memo (it stays the uncached reference) but writes it, warming the next sweep; incremental runs and dry runs read and write it); (2) parser/pipeline code (a constant-reference closure of the adapter's files within `lib/nabu/adapters/` — per-family granularity, catching bare composition like Perseus→EpidocParser that the require graph misses — plus the core code it depends on, computed from the derivation graph: every lib/nabu file is parsed (Prism) for the constants its code names, resolved the way Ruby resolves them, and the files it require_relative's. The SHARED core is what the full rebuild's own code (`rebuild.rb`, the reference derivation) reaches and moves every source; a source's SCOPED core is what its adapter closure reaches beyond that (a crosswalk, a person reader, a fetch file whose layout constants discovery reads, or reader code a parser calls — the Monier-Williams crosswalk folds headwords through `Query::Define`) and moves only its readers; a file nothing on the derivation path names (the CLI, the screens, the assistant tools, the exporters, operator machinery) is in no digest by construction. The walk passes through the carved files (adapters, builders, index core, fold modules) and stops at `DerivationFingerprint::ROWLESS`, the short explicit list of reached files that cannot shape a row, each with its reason; the suite fails on a dead entry and on a ROWLESS file an adapter's parse side reads outside the pinned named limit `PARSE_READ_TRANSPORT` (fetch files whose layout constants discovery reads). The graph cannot see a file reached only by a name built at run time; a constant behind a dynamic receiver reaches every file defining that name. Per-source tables inside index files (`PER_SOURCE_TABLES`: the lemma-key, translation-key and annotation-key registries and the token-gloss fields) count per source: the index digest reads each with its rows and comments cut out, and each source's parser digest carries its own row or its absence, so one source's row dirties that source alone); (3) fold rules — LANGUAGE-SCOPED since P39-1: `name:sha` tokens over `normalize.rb` (the wiring, deliberately global — its rare edits dirty everything) plus the generated fold-table modules (`hani.rb`/`jpn.rb`) the source's derived rows consult, per the declared consultation map (`FOLD_LANGUAGES`: lzh/och → hani.rb; jpn → jpn.rb + hani.rb, because the generated jpn table composes THROUGH `Hani.fold` at `rake fold:jpn` time). The source's language set is the catalog's own derived-row census (`Store::DerivationStamp.derived_languages` — documents/passages/dictionaries/reflexes; there is no static registry/manifest language declaration to read), taken post-replay at stamping so it describes exactly the rows the stamp vouches for; an unanswerable census consults ALL fold modules (dirty-more, never dirty-less). A fold-dirty verdict names the changed file (`fold(jpn.rb)`), and every dirty verdict names ALL its drifted components in blame order (`canonical + parser` — the dry-run line and the rebuild verify's stamps check both print the full list; the verdict's first-blame `reason` is kept beside the additive `reasons` list), so code drift behind a canonical move is never hidden; (4) the migration level — the highest migration that can change a source's rows (`DerivationFingerprint::BUILDER_MIGRATIONS` lists the ones that only add builder or index tables; they move no stamp, and an incremental run applies a pending one itself); (5) the entry's derivation-shaping flags (`translations`/`classes`/`lemma_tier`/`fuzzy_index`, stored as plain JSON) — plus, under a `config_data` key present only for sources that read any, the content shas of the config/ DATA files the source's parser closure reads at parse time (`DerivationFingerprint::CONFIG_DATA_READERS`, keyed by reader constant found in the closure's code: mw_sigla.yml, the JIS X 0213 table, eras.yml, south_indian_reigns.yml, the Starling glyph tables), so a data-table edit dirties exactly its readers; fetch-vendored files (etruscan/sabellic loans) are covered by the canonical identity instead, and a suite census fails on an adapter config/ literal the map does not name. Full rebuild stamps as it replays; `--incremental` skips clean sources (row-identity untouched), re-derives dirty ones via the shared replay seam (loader upsert/withdraw, the `sync --parse-only` machinery) + `Indexer.refresh_source!`, and re-runs the corpus-wide timeline/facet builders only when something was dirty. An absent stamp = dirty. REFUSALS are loud (full rebuild required): no catalog, a catalog schema behind the code's with a row-shaping migration pending (or ahead of it), or catalog rows/stamps for a source with no replayable canonical tree that still holds a document or dictionary row (a bare sources row of a source enabled but never fetched holds nothing a full rebuild could drop: it sweeps as a skip and is named in the plan). Honest divergences from a fresh full rebuild, by design: row ids, revision counters (incremental REVISES and journals changes — more history, not less), `sources.last_sync_*` mirrors on clean sources, and withdrawn tombstones where full rebuild has no row (never-hard-delete). Syncs do not stamp: a synced source's stale stamp reads dirty and re-derives once (over-rebuild-safe). Not fingerprinted (documented limit): gem/Ruby toolchain upgrades — full rebuild after those. A fingerprint FORMULA change (new digest scheme, same derivation semantics) reads every stamp dirty; the owner-only `rake "stamps:rebless[i-verified-current-full-rebuild]"` escape hatch rewrites stamps against current code without re-deriving — valid ONLY immediately after a verified full rebuild on unchanged canonical (misuse = silent under-derivation; see ops runbook). Its by-proof sibling `rake "stamps:rebless_by_proof[i-verified-canonical-unchanged-since-stamping,<sample>]"` (`Nabu::Ops::StampProof`, for no-op refactors that dirty every stamp) reblesses only dirty sources whose drift is code-only AND whose deterministic stratified re-parse sample (Adapter#parse over discover_with_attic refs, nothing written) byte-matches the catalog's rows; a divergent source stays dirty, named by its first diverging urn. `rake stamps:rebless_by_diff[<base>]` (`Nabu::Ops::StampDiff`, for fingerprint-bookkeeping changes) is the exact sibling and parses nothing: a stamp is rewritten only when the base commit's own fingerprint code, run over the base tree taken from git objects (`git archive` of lib/, db/migrate/, config/; the probe `ops/stamp_diff_probe.rb` runs it in a process of its own), reproduces the stored stamp. It must also hold that the running formula gives the same fingerprint over the base tree as over the working tree, and that the fulltext-index digest is unchanged between them (a conservative gate). The base defaults to the code revision the last completed full rebuild recorded; `DRY_RUN=1` writes nothing, and the real run refuses beside any other library writer and records a `stamp-diff` row in `rebuild_runs`. The two sentinels (index, builders) are re-stamped by the same proof when the formula alone moved their digest. Every re-stamp without a replay (rebless in each flavour, the trusted re-stamp) keeps the row's `stamped_at`, which says when the source's rows were last derived: the prepared sample strata key freshness on it and the trust horizon reads its eldest value.
- `vectors.sqlite3` (P93-4): the semantic-vector store `nabu embed` builds and `search --similar` reads — one `vectors` table keyed `(model, urn)` with each row carrying the sha of the exact text embedded (int8-quantized blobs — the trial's smallest tier, and the encoding sqlite-vec scans natively; `embed_meta` records dim/encoding per model). Time-heavy (half a day to regenerate), so it is instance data under the cost law (§1): it lives at `local/vectors.sqlite3`, beside the mined layers, outside the rebuild's reach and inside the backup's `local/` section — a box still holding the old `db/vectors.sqlite3` has it (and its `-wal`/`-shm`) renamed home on the store's first use, `Nabu::VectorsHome`. Its rows stay VALID across rebuilds by construction (urn + text-sha keys, never passage ids — the owner's incremental-first ruling). Every `nabu embed` run is a delta; only a deliberate model change re-embeds, beside the old rows. Scope is the registry's `embed_index: true` posture (the literary core — 17 slugs / 4.94M passages measured 2026-09-02; the P79-5 trial priced full-library as a NO). Both the census and the encode pass walk the scope as a per-source keyset over (document id, passage sequence) — the order the documents-by-source and passages-by-document indexes already hold, so every page is a bounded index range read with no sort (the earlier passage-id keyset over the joined scope temp-sorted the whole remaining scope per page: quadratic, hours at core scale). The encoder runs in an owner-bootstrapped venv (docs/manual/embed-venv.md); NFC-exempt languages embed a marks-stripped variant (P79-5: pointed Hebrew carries no signal for this model class).
- `license_class` enum (`open`, `attribution`, `nc`, `odbl`, `research_private`, `restricted`) drives query/export filters. `odbl` (P40-6, D40-c): ODbL 1.0 + DbCL 1.0 open data — attribution/share-alike obligations attaching to the *database* (name it + link it; share-alike on derived databases), a distinct compliance posture from the per-work CC `attribution` class; first occupant Rundata (SRDB). Not MCP-excluded (open data); the required attribution statement rides the manifest license string (the credit line).
- The honesty invariants of the query/render surfaces (P35-6, dev-loop §6b): every literal in query/render/fetch code is a census claim about the corpus at authoring time, so (a) **era-bound literals carry their justification in place** — a `# census: <number>, <YYYY-MM-DD>[, basis]` comment recording what was measured against the live corpus and when, or `# const: <reason>` for values no corpus growth can falsify; `rake census:check` (also enforced inside the suite) fails on any unstamped literal in `lib/nabu/{query,mcp}/` + `*_fetch.rb`, and each phase gate re-diffs the recorded numbers against the live catalog. (b) **Every truncating surface announces what it hid and every empty result under active filters explains itself** — the shared exhausted-inner-window hint (`CatalogJoin::INCOMPLETE_PAGE_HINT`: a full `limit × INNER_LIMIT_FACTOR` index window + active catalog-side filters + a short page means matches may exist beyond the window, said at all four search surfaces, CLI and MCP), proximity's announced lemma-expansion clip, the render-cap tails (define/list/links/etym), and the fuzzy scope line — all pinned data-driven in `test/render_conformance_test.rb`, where a new surface joins by adding a row. (c) **A corrupt annotation lane never poses as an unannotated passage**: `Query::Show#parse_annotations` marks unparseable `annotations_json` (`ANNOTATIONS_UNREADABLE`) and show/`--tokens`/export announce the skip (export JSONL carries `annotations_error` on the affected line); concord's hyphen-tail lookup alone stays a silent nil (adjudicated: a highlight-span micro-feature whose no-highlight fallback is itself the documented degrade).
- Lock tolerance (P17-7): every SQLite file runs `journal_mode=WAL`, set idempotently on each read-write connect (the pragma persists in the file, so existing dbs self-heal on first open — no migration; readonly connects inherit what the file says). WAL is the fit for the real usage pattern — N readers (MCP, agents, CLI) + 1 writer (sync/rebuild/batch producers) without mutual blocking; pre-WAL, a reader's shared lock crashed a running rebuild's commit (`SQLite3::BusyException`, owner defect 2026-07-13). Every connect, readonly included, also carries `busy_timeout` = 10 s (`Store::BUSY_TIMEOUT_MS`: longest legitimate lock holder is seconds-scale — batch links readbacks, loader/indexer commits — plus margin), which covers writer-vs-writer overlap and not-yet-flipped rollback-mode files. Above it sits the catalog write window (`Nabu::CatalogWriteLock`, 2026-11-13, after two deliberately parallel syncs collided — one source's FTS shadow build died "locked by another process" behind the other's long load transaction): an exclusive flock on `db/catalog.write-lock` held across a sync's load + post-load index/lane stages and an `index refresh`'s slice write, so concurrent writers of different sources QUEUE (announcing the holder's slug, pid and hold time while waiting) instead of dying on the busy_timeout; fetch stays outside it and fully parallel. A rebuild is NOT one of the queueing peers: it does not hold the window for its whole run, so a catalog-writing sync (any flavour, `--parse-only`/`--fetch-only` included, plus quickstart and ingest's shelf sync) started while a rebuild runs REFUSES at once — one line naming the rebuild (`Ops::DbSnapshot.rebuild_in_progress`, the commit hook's and db:snapshot's detector: the ledger's rebuild row RUNNING with its pid alive, or a live `nabu rebuild` process), exit 1, no wait — rather than loading into the half-built catalog; the trickle runner writes canonical/ only and is unaffected. No wait bound by default (`NABU_CATALOG_LOCK_TIMEOUT_S` sets one). The write commands' pre-flight (`Store.assert_writable!`: a quarter-second BEGIN IMMEDIATE probe, re-taken inside the window) answers a NON-cooperating holder by failing at once at a terminal, but off a terminal (`sync`, `ingest` in a queued chain) it waits that holder out up to a bound — 15 minutes by default, `NABU_CATALOG_LOCK_WAIT` / `--lock-wait` in minutes, 0 = fail at once — re-probing outside the window, with one line when the wait starts (naming the catalog's other open handles) and one when it ends; a wait that runs out is the same one lock sentence. Flock frees on holder death, so a crash never wedges the queue; the busy_timeout remains the inner backstop. Cost: `-wal`/`-shm` sidecars sit next to each db while connections are open — the ledger's ride inside the backup's local/ directory copy, which carries live sidecars and prunes stale ones; the derived dbs are not backed up at all, and a pre-P71 box is refused until `nabu migrate-local` moves its ledger home (ops §9/§10).
- The builders' write (2026-12-27): every builder of a derived table — the corpus passes of both rebuild flavours and `builders:refresh`, the standalone `builders:*` tasks, the strata, the index aggregates `nabu index maintain` recomputes — replaces its rows through ONE step, `Store::BuilderWrite`: it builds (or at least knows it has something to write) first, then clears and writes in one IMMEDIATE transaction inside the catalog write window (`CatalogWriteLock`, queued behind a sync's load), retrying a busy file for up to an hour; a build that comes out empty where the last build held rows rolls back and raises `EmptyBuild`, a non-zero exit. A builder for which empty is an honest answer (a lane-off posture with no config, one source's slice, an index read that finds nothing) says so at its call. A join that only fills columns (titles, place refs) takes the window and the retry without the empty check. The shared test law `test/support/builder_write_law.rb` is included by each builder's test.

## 6. Enrichment

**The shipped lane: sync-driven enrichment producers (P44-7).** An adapter may declare `Adapter.enrichment_producer?`; after every load (and every rebuild replay) of such a source, SyncRunner/Rebuild run its declared producer to re-derive enrichment rows from the just-loaded catalog — today the pedecerto and hypotactic meter scansions filling the `enrichments` table, served by `search --meter`. Fully derived, zero cost to regenerate, so the derivability law holds with no journal: the producer replays at rebuild like any other derivation stage. (The same producer shape drives the place index, §5.)

**The shipped model-driven lanes (P84-1, P93-4).** Two local-model lanes landed after this section was first designed, and both settled the bridge question the same way: ONE Python subprocess per campaign inside an owner-bootstrapped venv (`rake tools:stanza[<lang>]` / `rake tools:embed`), spoken to over a line protocol through `Shell.duplex` — no HTTP sidecar, no per-call spawning, Ruby stays the orchestrator, and the suite drives a fake worker over the identical protocol.

- **Silver lemmatization** (`nabu lemma-enrich`, P84-1; [lemma-enrichment.md](lemma-enrichment.md)): a Stanza tagger fills the passages no gold annotation covers, wave 1 Latin; Classical Syriac's lane runs the SEDRA form resolver instead of a model, Classical Tibetan's lays ACTib's tags on the Kangyur with a lookup lemma (§16 shelf five). Its output is an ACQUISITION — JSONL shards on the `local-lemmas` shelf through `Nabu::LemmaShelf` (§16) — projected into `passage_lemmas` as tier `silver` only on request (`--index`/`--index-only`), never by a rebuild. A shelf record carrying a licence class (the SEDRA lane: nc; the ACTib lane: attribution) projects as a lemma-layer row of its asserting source (`layer_source_id`; §16, shelf five), so its licence is the row's own.
- **Silver scansion** (`nabu scan-meter`, P152; §16 shelf eight): a rule-based syllabifier + quantitative scanner (`Nabu::Scansion`, no model, no lexicon) for Greek and Latin dactylic verse — hexameter and elegiac pentameter only — over the lines no gold meter covers. Its verdicts are HEAVY-derived under the cost law — JSONL shards on the `local-meter` shelf through `Nabu::MeterShelf` — and reach the meter layer (`enrichments`, kind `meter`, model `nabu-scan`, payload grade `silver`) only through the owner-armed projection, which then replays in every builder pass. Validated against the held pedecerto/hypotactic gold (§16).
- **Semantic embeddings** (`nabu embed`, P93-4; [embed.md](embed.md)): `multilingual-e5-base` run locally over the `embed_index: true` literary core into `local/vectors.sqlite3` — the time-heavy instance store whose lifecycle §5 describes (keyed `(model, urn)` + text sha, rebuild-proof, delta-only). Same-language retrieval only; the gloss-vector half of the original design was not built.

**Still design-stage — not yet built** (no `nabu enrich`, no `EnrichmentRunner`; paid model output, when it lands, is an ACQUISITION under the derivability law — a local shelf through a sanctioned gateway, §5's Phase-8 note):

- **Glossing:** Claude API, batched, always stored as `enrichments(kind: 'machine_gloss')`, never presented as translation without the flag.
- All paid enrichment is journaled and replayable: `nabu rebuild` restores derived text tables, then a replay stage re-applies from the acquisition shelf.

## 7. Technology choices

| Concern | Choice | Rationale |
|---|---|---|
| Ruby | 3.3+ (rbenv) | New project — no reason to inherit 2.5; modern YJIT, pattern matching for parser code. |
| CLI | Thor | Subcommand ergonomics, ubiquitous. |
| DB | Sequel + sqlite3 | Existing house expertise; Sequel's dataset model fits reporting queries. |
| XML | Nokogiri (SAX for big TEI files) | Perseus files can be large; stream, don't DOM, in hot paths. |
| HTTP | Faraday + faraday-retry, disk cache middleware | Uniform caching/politeness across scraping adapters. |
| Vectors | sqlite-vec extension | Single-file, no service. |
| Tests | Minitest + WebMock/VCR | See CLAUDE.md. |
| Lint | RuboCop (standard-ish config) | CC needs an objective style oracle. |

## 8. Failure & integrity

- **The retention contract (the attic).** If upstream scraps a document — deletion, license change, disagreement — local storage marks it and KEEPS it usable. Git-based fetch is non-destructive (`Nabu::GitFetch`): `git fetch` first (objects only, working tree untouched), then each file the `HEAD..FETCH_HEAD` diff deletes is copied to `canonical/<slug>/.attic/<same relative path>` before the ff-only merge. First copy wins — an attic file is never overwritten — and a per-attic `.attic.json` manifest records the upstream sha each file vanished at. The attic lives *inside* canonical/, so `db = f(canonical)` holds unchanged: every rebuild replays attic documents (as `retired_upstream` rows with "retired" provenance carrying that sha). Renames are not scrapping (`--find-renames` is explicit): content surviving at a new path is not atticked. **A document can also vanish inside a file that stays** (an edit that loses the edition wrapper, or one of a file's texts): an adapter that declares an identity check (`Adapter#edit_keeper`, a `GitFetch::EditKeeper` — the papyri reader so far) has the fetch compare, for each watched file the merge modifies in place, the document ids its old and new versions yield, and keep the OLD version in the attic at the same path when the edit drops an id and mints none (an edit that mints a new id beside the dropped one is a re-identification and keeps nothing; first copy wins; the manifest sha is the fetched head); the attic rediscovery replays the dropped document as retained while live wins for every id the new version still yields. `rake "attic:keep_edits[SLUG,DATE]"` is the one-time backfill of that rule over the edits a clone already merged since its last commit before DATE (under the source's fetch lock; the documents return at the next load). Retired documents stay fully live — indexed, searchable, exportable — and `status`/`show` label them; only intra-document edition changes stay revision-journaled (an upstream typo fix is not scrapping). **A diverged upstream (history rewrite, force-push) is a hard stop by default** — the ff-only merge refuses and the tree stays put; a caller may opt into **attic-and-reset** (`reset_on_divergence:`, owner ruling 2026-11-12; the kanripo wave opts in): when `merge-base --is-ancestor HEAD FETCH_HEAD` says no, identical trees (`HEAD^{tree}` vs `FETCH_HEAD^{tree}`, one rev-parse) take a zero-file fast path (`reset --soft` — no diff, no attic, no working-tree write); otherwise the tracked tree must be clean (local edits refuse the reset, never get clobbered), the guard sees the same deletion list an ff would (the breaker stays in front), every file the reset deletes OR changes in place is atticked (same path, first copy wins, manifest sha = FETCH_HEAD; renames stay non-scrapping), and only then `reset --hard FETCH_HEAD`. Each reset appends an event (UTC time, abandoned head, new head, zero_delta, atticked count) to the attic's `.attic-resets.json` — the one place the abandoned sha survives git gc. Out of scope, deliberately: a revised passage's *old text* is journaled by sha only (not stored), and the attic protects against upstream loss, not local disk loss — backups remain the answer there.
- **Subtree projection and the declared relocation (`subtree:`, `relocation:` on `GitFetch` / `Adapter#git_fetch!`).** A release repository that carries several corpora side by side (the Syntacticus release: `proiel/`, `torot/`, `iswoc/`, `menotec/`) is held one subtree per source, at the root of `canonical/<slug>/`: after the fetch (shallow — upstream history is never needed), `FETCH_HEAD:<subtree>` is committed locally on top of HEAD with a fixed identity and the upstream commit's own date (one subtree always projects to one commit; an identical tree commits nothing), and the deletion diff, guard, attic and ff-only merge run against that projection exactly as against FETCH_HEAD; fresh clones project the same way inside the atomic staging dir. The pin a projected sync reports is the upstream commit, never the local projection. A **relocation** is the declared one-time move of an existing canonical tree from the upstream it was cloned from (`Relocation#from`) to a new, history-unrelated upstream. The clone's origin decides: origin = the declared upstream → already moved, an ordinary projected pull; origin = `from` → pending; anything else → `FetchError`. A pending move fetches the new upstream by URL with origin untouched, projects it on top of the held HEAD, hands its deletions to the guard, attics the files the new tree lacks, never rewrites byte-identical files (the merge touches only changed paths), and only after the merge re-points origin and appends the event (UTC time, both URLs, ref, subtree, abandoned and new head, upstream commit, atticked count) to the attic's `.attic-relocations.json`. A second run is a no-op. While the move is pending the breaker applies the declaration's own allowance (`accept_doomed`, default 0 ingestible documents) instead of the 20% fraction — a move passes the breaker only by declaring what it removes, and the FetchReport notes always name it; `--force` overrides as ever.
- **The HTTP-zip fetch path (`Nabu::ZipFetch`, P10-1) honors the same contract.** ORACC ships per-project zips over plain HTTP (no upstream git repo), so a second fetch implementation exists — with attic parity, deliberately mirrored phase for phase: download + unpack to a private staging dir first (live tree untouched), doomed files = live files absent from the fresh unpack, guard between the phases (raising aborts byte-unchanged), then attic-before-delete with the SAME `.attic.json` manifest format (rel path → the sha256 of the zip build the file vanished at — the FETCH_HEAD analog, and the sha `FetchReport` pins), first copy and first record win — a held NON-EMPTY file the new build ships as a 0-byte file is kept the same way (`ZipFetch#emptied`: the live copy turns empty like upstream's, the last good copy goes to the attic with the build's sha, and the attic rediscovery replays it as a retained document; Oracc's sync notes name the count per project — the lexical build of 2026-10-28 shipped 716 empty tablet files; five of them were emptied before this rule existed, and since no byte copy survives anywhere they are kept in a second form, the catalogue's own rows as held on 2026-12-21, at `.attic/<slug>/kept/<id>.json` (`Adapters::OraccKeptCopy`, format `nabu-oracc-kept-copy/1`: the header names the origin, the document and passages are the rows verbatim, addresses unchanged, and the origin rides on the document's metadata as `kept_copy`); attic rediscovery reads it as a retained document, a non-empty byte copy of the same text wins over it and a live file over both, and an English page aligns against it by its printed line labels, since the rows carry no line refs) — then the staged tree swaps in and the directories the attic move emptied are removed (deepest first; never the attic or a declared keep path, never a non-empty directory — a zip that renames its top directory would otherwise leave the old one standing empty beside the new; the sweep runs on a 304 too, since the staged copy writes files only and an empty directory carries no content or tree identity). Change detection is `Last-Modified`/`If-Modified-Since` (a `.zip-fetch.json` state file per project dir; 304 = tree current, nothing touched). Zip handling shells out to the system `unzip` via `Nabu::Shell` — no zip gem. Two opt-in archive kinds: `:tar_gz` (the system `tar`) and `:zip_bsdtar` (P160, bsdtar/libarchive — honors the Info-ZIP Unicode Path extra field that `unzip` ignores, so a zip whose member names are CP437 bytes with the UTF-8 name in the extra field lands whole instead of exit-50 + salvage-drop on APFS; the noscemus deposit, 183 such members). The remote health probe is strategy-keyed per source (P11-2, `Adapter.remote_probe_strategy`): git sources `ls-remote`, HTTP-zip sources (ORACC) HEAD each project zip for reachability + `Last-Modified` drift vs the stored `.zip-fetch.json` pin and GET each `metadata.json` for license drift, both through ZipFetch's vendored-cert path — so ORACC reads honestly (reachable / never-synced / drift), not gone.
- **A transient server answer is asked again, a bounded number of times.** The shared plain-HTTP fetchers — `FileFetch` (single file), `ZipFetch` (zip / tarball), `RemoteZip` (ranged reads of a remote zip) and `UrlDownload` — pass `tries: 3` to `RedirectFollow.get`: an answer of 502, 503 or 504, or a dropped or stalled wire (`Nabu::DroppedWire`: a connection reset or timed out, a stream that ended early), is asked again after 3 s and then 6 s (a Retry-After of up to 30 s is honoured instead; a longer one stops at once), and the third failure raises the fetcher's error naming the tries — no tree is touched before a body lands. Never retried: 401, 403, 404, 429 (which keeps its own single Retry-After back-off), any other status, a challenge page whatever its status (the CDN's `cf-mitigated` header or a challenge body), a refused connection, an unresolvable name or a certificate that fails verification. A refusal is never worked around. The paced engine (`PacedCrawl`) and the adapters that call `RedirectFollow` directly pass no `tries` and keep their own rules; `ZipRangeFetch` keeps its own retry.
- **A leaf-only TLS chain is closed by a vendored public intermediate, never by weaker verification.** Some hosts send their leaf certificate without the intermediate that issued it; browsers and macOS curl fetch it from the leaf's Authority Information Access address, Ruby's OpenSSL does not, so the request (the robots read first of all) fails with "unable to get local issuer certificate". The shared connection (`ZipFetch.default_http`, also used by `FileFetch`, `ZipRangeFetch` and the robots read) verifies the peer against a store of the system roots plus the PEMs in `config/certs/`, each a public intermediate fetched from its CA's own address, with a README row naming subject, issuer, serial, SHA-256 fingerprint, expiry, origin URL and the hosts that need it. An intermediate in an `X509::Store` is chain material, not an anchor: OpenSSL ends a path only at a self-signed certificate unless `X509_V_FLAG_PARTIAL_CHAIN` is set, which the library never sets. The suite checks that every vendored PEM verifies against the system roots, verifies nothing on its own, is more than 30 days from expiry and matches its README fingerprint, and that no code path sets `VERIFY_NONE`, `verify: false` or a verify mode. How to add one: `config/certs/README.md`.
- **No fetch reads a robots file.** A fetch asks for what its adapter names — the documented API, the deposited file, the page — at the pace the adapter declares for its host, under the library's User-Agent; a source's stated terms and a login, CAPTCHA or challenge still bind, and are never worked around.
- **The MediaWiki fetch path (`Nabu::WikiFetch`, P29-3) honors the same contract.** The Vienna wiki pair (lexlep/tir) is a living Semantic-MediaWiki site with no dump endpoint, so a fourth fetch arm exists, phase-mirrored: stage 1 fetches every configured category's member map via `generator=categorymembers&prop=info` (500 per request, pagination) — doomed = local page files upstream no longer lists, computed with the live tree untouched; guard between the phases; then attic-before-delete (same manifest format, sha = the member-map pin) and a page crawl in the API's own 50-title `prop=revisions` batches, split into per-page envelope files `pages/<Category>/<percent-encoded title>.json` (wikitext byte-verbatim inside; a title whose escaped name would pass the 255-byte file-name limit is named `=<sha256 of the title>.json` instead and its title is read back from the envelope — every name that fits keeps the held layout). Change detection is REVID-driven (api.php serves no useful `Last-Modified`): a page refetches iff its stored revid differs from upstream's lastrevid — resumable at the page grain. Requests are throttled and carry a nabu-identifying User-Agent; the remote probe HEADs api.php via the `:http_zip` strategy against the `.wiki-fetch.json` state pin.
- **The Git-LFS materialization arm (`Nabu::LfsFetch`, P31-2) rides the git path, not beside it.** The cdli data repo stores its two payloads (155 MB csv + 87 MB atf) as Git LFS objects, and a plain GitFetch clone on a machine without the `git lfs` extension leaves 134-byte pointer stubs. Rather than depend on an uninstalled binary, LfsFetch speaks the standard LFS Batch API directly (`<repo>.git/info/lfs/objects/batch` — anonymous on GitHub, verified live): POST each pointer's oid+size, GET the returned href, **sha256-verify against the pointer's own oid**, rename into place. The pull cycle preserves GitFetch's ff-merge contract: a materialized payload dirties the tree in git's eyes, so before a pull each recorded payload steps aside into an oid-keyed cache (`.lfs-cache/<oid>`, in `.git/info/exclude` like the attic) and its pointer is restored via `git checkout --`; after the merge, re-materialization is a cache rename on an oid hit — an unchanged upstream never re-downloads. A machine WITH git-lfs smudges at clone time; materialization then finds no pointers and reports the files present — both worlds behave identically downstream. Discovery treats an unmaterialized pointer as an absent-but-loud state (`discovery_skips` unrecognized note), never as an empty corpus.
- **The many-repo git fetch arm (`Nabu::KanripoFetch`, P33-0) composes GitFetch across an org of repos.** Kanripo is one GitHub repo per text (9,355 repos censused 2026-07-20) — neither clonable wholesale nor scoped by any single repo's layout. The wave: (1) the KR-Catalog repo (org-mode catalogs, 3.4 MB) is synced through ordinary GitFetch as the *discovery index*, and the scope is the `:KR_ID:` entries of the catalog files for the registry's `classes:` list (a class with no catalog file is a loud error, never a silent empty wave); (2) each in-scope text is its own shallow GitFetch of master only (editions live as git *branches*; master carries the BASEEDITION text), processed **sequentially to completion** — prepare → per-text guard → merge → ledger pin — deliberately NOT the UD all-prepare-then-merge choreography: at ~3,000 repos, holding every repo hostage to the last would mean an interrupted wave pins nothing, so the guard protects at text grain (each repo's doomed paths against its own files — stricter than a source-wide fraction) and interruption loses at most the text in flight; (2b) every kanripo repo (catalog and texts) opts into GitFetch's attic-and-reset, so a rewritten upstream history — ~17% of the text repos at the 2026-11-12 census, almost all with an identical tree — resets in place instead of parking the wave (the wave result lists the reset texts); (3) every network operation is followed by a configurable delay (`KanripoFetch::DEFAULT_DELAY`, 2 s — conservative, owner-adjustable through the adapter's `fetch_delay` seam); (4) the **fetch ledger** (`<workdir>/.kanripo-fetch.json`, the Sefaria index-pin discipline git-flavored) records per text the fetched HEAD sha and the *catalog* sha it was fetched under, rewritten after every text — a text pinned under the current catalog sha is skipped without touching the network, so an interrupted wave resumes refetching nothing, and a catalog advance (catalog commit = wave identity) re-pulls each text exactly once. Catalog ids with no repo are real (61 of 2,989 wave-1 ids): a clone failing with git's not-found signature is recorded `absent` in the ledger — censused, reported, retried once per catalog advance — while any other failure aborts the wave loudly. (5) **Declared edition refs** (the registry's optional `edition_refs:` list, e.g. `[SBCK]`; default none) are acquired as objects only: ref R's membership is the `:KR_ID:` lines of the synced catalog's `general/<r>.org` (a declared ref without that file is a loud error raised right after the catalog sync, before any text is touched — never a trial fetch per repo), and after the per-text pass each in-scope member with a local clone gets one shallow `git fetch <repo> +refs/heads/R:refs/remotes/origin/R` — HEAD and the master working tree never move, so neither guard nor attic is involved and the derivation identity (HEAD + tree) is unchanged; a remote lacking the branch is recorded `absent`, members without a clone are counted and never cloned by this pass, and per-(text, ref) pins ride the same ledger under `editions`, keyed by the catalog sha like the text pins (a fetched pin is current only while the clone still carries the pinned ref). `edition_refs` is acquisition-only and deliberately not a derivation-shaping registry flag; minting edition-qualified documents from those refs is future work. The attic contract holds per repo (`<workdir>/.attic/<KR-id>/…`, plus the catalog's own attic); the FetchReport pin is the catalog sha, per-text pins stay in the ledger file, and the remote probe targets the catalog repo (the org URL is not ls-remote-able).
- **The Manual Adapter arm (`Nabu::ManualDrop`, P63-1) covers upstreams only a HUMAN can fetch** — captcha interstitials, POST-form dumps, account walls (the automation-bar parkings made ingestible; Trismegistos Geo is the first implementation, odt the named next candidate). The adapter declares a `ManualDrop::Spec` (upstream URL, acquisition steps, expected files each with a one-sentence sniff, refresh hint); `nabu sync <slug>` then behaves in one of three honest ways: nothing held and nothing dropped → the sync aborts with the **instruction card as the message** (`AwaitingAcquisition < FetchError` — where to click, what to tick, the exact `incoming/<slug>/` drop path; a clean state, never a stack); a drop present under `incoming/<slug>/` (top-level, gitignored — the owner's browser downloads land there, never in canonical/ directly) → each file sniff-validated (a saved captcha page is refused in one plain sentence, the drop never consumed), the previous holding atticked (`.attic/manual-<stamp>/`), files MOVED into `canonical/<slug>/`, and `.manual-fetch.json` stamped (per-file sha256, acquisition mtime, ingest time, upstream URL — the `.zip-fetch.json` analogue); a held ingest with an empty or byte-identical drop → a no-op repeating the stored pin, canonical untouched, identical drop copies left in incoming/ (the owner's file is never deleted). Provenance and idempotency thereby match fetched sources exactly; health reports the held dump's AGE against the spec's refresh hint rather than probing a remote that would only serve a captcha.
- **The licence-agree click-through arm (`Nabu::LicenseAgreeFetch`, P80-7) automates the ONE POST-form case that is consent, not a wall.** PORTULAN CLARIN serves its artifact only to a Django form POST (GET the download URL → CSRF token + a licence-agree checkbox → the agreed POST streams the zip; no account, no captcha). An owner ruling (2026-08-19) sanctions representing the owner's licence acceptance, and the mechanism's guardrail keeps that grant verbatim: the adapter DECLARES the licence string being accepted, the form's own hidden licence field must match it exactly, and any drift raises before a POST leaves the machine — it can never silently agree to terms nobody recorded. Shaped like the Faraday connection ZipFetch expects, so the whole staging/attic/state choreography above rides unchanged; upstreams that are still walls (captcha, accounts) stay on the ManualDrop arm.
- **The credentials seam (`Nabu::Credentials`) serves gated areas** (HTTP Basic auth; passwords rotate upstream). One home, `local/config/credentials.yml` (per entry `user`, `password` or `token`, `updated_at`), written ONLY by the `nabu creds set NAME` gateway (hidden prompt, or `--stdin` reading `user\npassword\n`), born and kept mode 600; `nabu creds list` shows names and ages only, and there is no `show`. A source opts in with `credentials: NAME` on its sources.yml row; the sync refuses BEFORE any network (and before the grant prompt) with `credentials required: run bin/nabu creds set NAME` when nothing is stored, and SyncRunner hands the stored entry to the adapter (`Adapter#credentials`) for its fetch arm. TitusFetch sends it as Basic auth on each request, never follows a redirect while carrying it (a 3xx aborts naming its target), and turns a 401 to sent credentials into `NAME credentials rejected (rotated?) — run bin/nabu creds set NAME`. Redaction is structural: the entry's inspect/to_s/pretty_print carry `[REDACTED]`, and no message names a value. The file is instance state like grants.yml — inside local/, so it rides backups — and never touches db/.
- **The mass-deletion breaker runs BEFORE the merge.** The fetch layer predicts from the deletion diff: the fraction of the source's currently ingestible files (what `discover` yields from the untouched tree) among the doomed paths. Above 20%, `Nabu::SyncAborted` — with the canonical tree byte-unchanged (no merge, no attic writes). `--force` proceeds: files are atticked, documents retired, nothing is lost. A second, load-side guard in SyncRunner (same threshold, urns in the catalog vs `discover_with_attic` ids) still covers `--parse-only` runs and non-git adapters; attic documents count as present there, never as pending withdrawals.
- Every sync (and every rebuild replay, kind-tagged) writes a `FetchReport` + `LoadReport` (counts: added/updated/withdrawn/errored) to the ledger's `runs` table, slug-keyed; `nabu status` and `nabu health` read it — continuously across rebuilds, because the ledger survives them (P7-1). The remote probe's license baselines and per-repo pins live on the ledger's `pins` rows for the same reason: a rebuild must not open a license-drift blindspot. The row closes at OPERATION end, never at load end: `RunRecorder.record_load` stamps the load's counts and `loaded_at` but leaves the row `running`; the terminal status and `finished_at` are written only when the sync's last post-load stage (index slice, lane refreshes) returns, or — for a rebuild — when the corpus stages after ALL replays return (every replay row closes together). A post-load exception closes the open rows `failed` ("failed after the load: …"); a killed process leaves `running` + `loaded_at` + no `finished_at`, the ledger's own signature of a run that died after its load (ledger migration 011). `nabu health` reports rows still `running` 48 h+ after start (`Health::Invariants::STALE_OPEN_RUN_SECONDS`); `nabu runs close-stale` (`--dry-run` first) settles exactly those rows `abandoned` through `RunRecorder.close_stale` — finished_at stamped, the reason in notes — so the finding clears while the row stays distinguishable from a genuine failure (ledger migration 012 widens the status check; its explicit table rebuild keeps both CHECKs, which Sequel's drop/add emulation does not). The lanes-ran marker (ledger migration 015): `runs.lanes_at` is stamped the moment a sync's catalog-lane step returns (refreshed, or probed lit) and on a rebuild's replay rows once its corpus lane stages ran; a prior load that moved rows (added/updated) with no lane stamp at or after it (`RunRecorder.lanes_pending?`) reads the source's lanes dark, so the next no-op sync refreshes them even when its documents carry no date/facet ore for the catalog probes to see. Fetch-only and no-op rows move nothing and never flip the verdict; the migration backfills completed row-moving loads at their `finished_at`.
- **Every long stage says how long it expects to run (P78-r1/r2/r3).** SyncRunner times fetch and load (plus the Indexer's refresh sub-stages) into the ledger's `stage_timings` and announces `Nabu::Eta` estimates at stage start; Rebuild flushes each profiler stage as it returns, and `rebuild --incremental`, `nabu index maintain` and `nabu embed` ledger theirs too (the full per-kind list: §5, "The recorded stages"). `rebuild --incremental` (and its `--dry-run`) announces its pre-replay prelude too (owner UX rule 2026-10-07): a `pinning code identities (N sources)` stage, then the verdict sweep — every source's fingerprint is computed UP FRONT, before any replay — as a header carrying the sweep's estimate (`stage_timings` kind `rebuild`, scope `corpus`, stage `verdict_sweep`; recorded by real runs only, a dry run just reads it), one `verdict <slug> (i/N)` stage per fingerprinted tree (non-git trees are sha256-hashed file by file unless their identity memo is census-fresh — see the derivation-stamps bullet in §5 — and the owner sees which tree the minutes go into), and a closing `verdicts: N clean · M dirty · K skipped (elapsed) · memo: trees H hit M miss, repos H hit M miss` tally (the identity memos' counts for this sweep: plain trees, then embedded git repos). The one tree a replay can write — the local-language shelf, via dictionary language-notes accretion — re-verifies at its turn once a replay has run, so the up-front sweep yields exactly the verdicts the former interleaved loop did. An estimate renders "~6m (last run 5m48s over N rows)" — the latest recorded row governs, scaled by row-count drift when a cheap current denominator exists — and the no-history answer is the honest "first run — no estimate", never a guess. A sync's load row also records the documents the load WROTE (`stage_timings.written` = added + updated, ledger migration 019, backfilled from the run row stamped beside it), and a load's price — the crawl's own load and a re-load whose backlog is measured — is fitted over the source's latest loads as seconds per document read plus seconds per document written (`Ops::LoadCost`; two loads of different mix at least, a rate the data drives negative dropped), so a load that writes many documents is not priced as one that writes few over the same held count; without a fit the earlier rule stands (the last load scaled by the documents read, a re-load with no measurement scaled by its last count plus the backlog).
- **`--verbose` explains the run as it goes.** The composite commands (`rebuild` in both flavors, `sync`, `rake builders:refresh[verbose]`, `lect materialize`/`apply-rules`/`infer-dates`, `place apply`, `data build`) take `--verbose`: before any work, one sentence on what the command is about to do to the library; before each stage, one sentence on what that stage derives and which surfaces read it. The texts live in ONE registry, `Nabu::Ops::StageGuide`, matched against the labels the orchestrators already pass to `ProgressReporter#stage` (exact, or a pattern for per-source labels; a bare registered slug is the source-replay stage). They are deliberately not inlined at the call sites: Rebuild, IncrementalRebuild and the lect facet sit in the shared derivation core, where a UX string would dirty every source stamp. Drift is a red suite instead — `test/ops/stage_guide_test.rb` parses every stage call in the orchestrators and fails on a label with no entry or an entry no call site matches. The seam is `ProgressReporter#on_explain` (called just before each stage; `#explain` for a step that opens no stage, such as the sync's post-load lanes), nil on a plain run so verbosity costs nothing when off; each stage explains once per invocation. Output goes to stderr beside the stage lines, green through `Display.paint` when `Display.color?` allows — NO_COLOR or a non-tty stream drops the color, never the text — so stdout stays byte-identical to a plain run.
- **One repeated passage id need not cost a document (the numbering rule).** A reader whose upstream repeats a citation id inside one edition builds its document with `number_duplicate_passages: true` (`Nabu::Document`; the TAMILEX reader so far): the first passage keeps the id, each repeat keeps its text and takes the id with `.2` appended (`.3` for the next, the first number the document does not already hold), every renumbering is stated on the document's metadata (`renumbered_passages`: the upstream id and the id kept), and the loader names each in the run's findings (kind `renumbered`, `nabu changelog SOURCE` — loaded, never a failure). Without the opt-in a repeated id still raises, so a reader's own bug still quarantines and the EpiDoc structural retry still sees its trigger.
- Parse errors quarantine the document (recorded, skipped), never abort the batch. A quarantined ref's document is still present in canonical, so it is never swept as `upstream-gone`; but a fresh full rebuild never mints a document whose parse raises, so serving its prior revision from an incremental pass (`sync`, `rebuild --incremental`) would break incremental ≡ full for exactly the content judged bad. The same holds for a document the adapter now declines by rule (`Nabu::DocumentSkipped`) and for a held document whose revision trips a constraint (it rolls back to the old revision; a full rebuild's insert fails the same way). A FULL load therefore SETTLES these at its end, where the sweep runs: every such document whose held row is still live is NEWLY failing and is withdrawn — `withdrawn_reason` `quarantined` (parse error or constraint) or `skipped-by-rule` — with its passages leaving the index through the load's delta, stats/aggregates moving like any withdrawal, the durable ledger recording the reason, and a quarantine's provenance row annotated `withdrawn: true`. Long-failing (already withdrawn) and never-loaded documents are no-ops; partial loads never withdraw. Withdrawn, never deleted: the row keeps its revision and content and revives through the normal restore/revise path when the file yields a document again. `LoadReport#parse_withdrawn` counts these withdrawals apart from `errored` (failing FILES), and sync and rebuild print them on their own WARNING line whenever non-zero.
- A document declined by rule AT DISCOVERY (never yielded — the file is present, a rule of the adapter skips it, counted in its discovery skips) is not upstream-gone either. An adapter names those urns (`Adapter#rule_skipped_urns`, nil by default); the full load's sweep withdraws a held one as `skipped-by-rule`, and re-words an earlier `upstream-gone` withdrawal of one (the row and a `withdrawal-reworded` provenance event; the durable ledger keeps the event as first minted).
- **The parse breaker** (`Store::Loader::ParseBreaker`) keeps that settlement from silently unserving a mass of held texts when a parser or skip rule regresses — the concern the earlier quarantine shield answered silently (and only until the next full rebuild). When one source's full load finds more newly failing held documents than `min(50, max(10, 20% × held live documents))` — the mass-deletion breaker's 20% share, a floor of 10 so one broken file never trips a small source, a cap of 50 so a hundred-text regression cannot hide under the share of a very large source — it withdraws NONE of them: the rows stay served, the quarantine provenance rows are annotated `kept: parse-breaker`, `LoadReport#parse_held` carries the count (`parse_breaker_tripped?`), and sync and rebuild print a `PARSE BREAKER` line naming the count, the likely parser regression, that the rows were KEPT, and the accept command (`bin/nabu sync <slug> --parse-only --force` — `--force` overrides every breaker, this one included; the loader option is `accept_parse_withdrawals:`). Under a tripped breaker the catalog DELIBERATELY differs from a full rebuild until the operator decides — the one sanctioned exception to incremental ≡ full — so `rebuild --incremental` leaves that source UNSTAMPED: it stays dirty, and every incremental run replays it and repeats the warning. A fresh full rebuild holds no rows, so the breaker is inert there.
- Database errors quarantine ONLY when constraint-shaped (`Sequel::ConstraintViolation`: unique, NOT NULL, foreign key, CHECK — what a bad document can make SQLite refuse); the document (or dictionary file) rolls back alone and the batch continues. A rolled-back dictionary file shields none of its entries from the full load's sweep (a full rebuild would hold none of them), and contributes nothing to the load's added/updated/skipped counts (its fates join the run's counts only once its transaction commits); a dictionary file whose parse fails is likewise swept — under the dictionary loader's own parse breaker at ENTRY grain (`Store::DictionaryLoader`, the same `ParseBreaker` limits over held live entries, the same `accept_parse_withdrawals:` / `--force` override, the same `PARSE BREAKER` line naming entries, the same unstamped source under `rebuild --incremental`). An entry records no file, so in a pass where any file failed the loader treats every entry the sweep would withdraw as parse-caused (the conservative side; a clean pass is the plain upstream-gone sweep, outside the breaker). Every other database error — busy timeout, full disk, I/O error, corruption — is the environment's, not the document's, and aborts the load loudly rather than being laundered into a quarantine over a half-written catalog (the CLI turns the busy shape into its resumable "catalog busy" sentence).
- **Postcondition invariants (P18-7).** Beside the trend rules, `nabu health` holds STATE against PROMISES (`Health::Invariants`, findings-only — a green library prints nothing new): a source whose most recent ledger run FAILED is loud with the error detail (and, when provenance shows rows written during that run, a named "partial load"); a source whose latest run succeeded yet which holds zero rows in its grain (docs/entries/language records) is the half-loaded-catalog / synced-to-nothing signature — `enabled` deliberately not consulted (P23-3); flag-vs-artifact pairs (`fuzzy_index` vs the trigram index + scope table, timeline extractor families vs `document_axes` rows, `Adapter.reflex_bearing?` vs `dictionary_reflexes` rows, reflexes vs the `language_names` census); pending catalog/ledger migrations (soft). The sync/rebuild quarantine WARNING is DELTA-aware against the ledger's `quarantine_baselines` (ledger migration 005): `baseline` auto-advances at every ok run, so each change announces exactly once and a standing audited count is silent; `anchor` is the low-water mark (advances downward only), so health's creep check catches the slow bleed the advancing baseline absorbs — the withdrawal-creep precedent. The optional `sync SLUG --review CMD` hook pipes a JSON brief to a subprocess and reports its exit honestly without ever failing the sync (ops.md §11) — no cloud dependency enters the core.
- `nabu verify` re-hashes canonical files (attic included) against the catalog — bitrot/tamper check, cronnable. Verify's reparse map is **first-wins per urn, mirroring the loader's collision seam** — and a urn claimed by more than one canonical parse is reported as its own issue kind (`:duplicate_urn`), never as opaque sha noise (P77-r10).
- **The determinism contract (P77-r11 — the drill_pure lesson made law).** `db/` is a pure function of the three permanent folders ONLY if two adapter properties hold: **discover mints unique, stable ids** (no two canonical inputs may claim one urn — collisions make stored content an artifact of encounter order) and **parse is pure** (same ref, same content hash, every run). Enforcement is layered, because no single layer sees everything: (1) the **conformance suite** asserts uniqueness AND urn+content stability across two independent passes — every adapter, every `rake test`, but fixture-bound; (2) the **loader** counts within-pass collisions first-class (`LoadReport#collided`, journaled as provenance `collision` events, rendered in every sync/rebuild line) — live data, but only per run; (3) **verify** reports `:duplicate_urn` on its full reparse — cronnable over the whole library; (4) the **drill** gates on `rebuild_collided.zero?` and fails NOT RESTORABLE on any verify issue — the end-to-end proof, with evidence retained in its workspace; (5) the **determinism census** (`test/determinism_census_test.rb`) denies the code the constructs that make order or chance an input at all: `Dir.children`/`Dir.entries` must sort within their own statement, `Dir.glob sort: false` is banned, and randomness in lib/ is allowlisted-with-reason or absent. New allowlist entries are deliberate decisions, never drive-bys.
- Backups: the three permanent folders — canonical/ + config/ + local/ (P71; `nabu backup`, P7-2, makes it operational) — and NOTHING derived (owner ruling 2026-08-16, closing the earlier convenience tier of derived-db backups: the tier hauled ~120 GB of disposable db into every backup and drill workspace). The ledger (local/history.sqlite3) rides inside local/: the only copy of run history, pins, baselines, and durable revisions. The derived dbs (catalog/fulltext/lects/links) are disposable — `nabu rebuild` re-mints them all, and rebuild IS the restore path for db/. `nabu backup` also ships a FOURTH default section, `.docs/` (owner-ruled 2026-08-11): the steering record — decision register, plan docs, surveys — owner input with no other home; non-contract (an absent dir is a clean skip). Each run writes a dated GENERATION on the target (`TARGET/generations/<UTC stamp>/`) whose unchanged files are hard links into the previous one (`rsync --link-dest`), so one bad night never overwrites the last good copy; the run measures first and refuses when the volume lacks room for the new bytes, verifies the copy against the live tree (every file present when the copy began, by size and modification time), prunes to the newest seven verified generations, and records itself in the ledger (`backup_runs`: when, target, generation, sections and instance homes with sizes, verified or not; refusals included — `Store::BackupRuns`). The second copy is the whole-library export of the two-box plan (`reconstruct backupset --whole --export DIR`, received on the other box): it records itself in the same table as a `transfer` run, checked the same way; the command its alarm prints runs as printed — the transport drive's folder from `backup.transfer` in the settings overlay, else the last recorded export's folder, else a line saying the drive is not recorded (never a placeholder path). Each copy has an age threshold — 7 days for the backup, 30 for the second copy — and `nabu status`, `nabu index doctor`, `nabu health` (ANOMALY) and `rake boards:check` (STALE) all read it; `nabu backup --status` prints the record and exits 1 while a copy is overdue. Beside it sits the space forecast (`Ops::SpaceForecast`): free disk against the largest whole-library pass — the whole-index shadow (priced at the fulltext file's size) and the drop-first full rebuild (its headroom share) — read by `nabu health` and the doctor, and enforced as a preflight on every whole-index shadow (`index refresh` refuses; an allowed sync holds the step); the rebuild's own preflight already blocks on disk. The restore drill is single-mode since P77-r12: `rake ops:drill` proves db/ fully derives from the permanent folders (`ops:drill_pure` remains as an alias); its rebuild is built through the rebuild command's own entry (`Ops::RebuildEntry`) and closes the same way, recording the restored library's citable state in the restored ledger (trigger `rebuild (drill)`), named in the drill report. Its cadence is recorded, not remembered: a successful drill — like a clean full-library `rake fixtures:check` — stamps `local/proofs/<proof>.yml` (last-success time, UTC; loop-written instance state on the `local/trickle/` pattern, `Nabu::Ops::ProofCadence`), and `rake boards:check` flags either proof unstamped or older than 60 days (no `local/proofs/` = an announced skip).
- **The full rebuild is priced, watched and proven (ops §9a).** BEFORE: the full `nabu rebuild` and its `--dry-run` announce `Ops::RebuildPreflight` before anything is dropped — the per-stage price from the ledger's latest `stage_timings` rows (every replayable load + every profiled corpus stage; a load is priced from the source's latest FULL load — its rebuild row, or a later sync that loaded at least as many documents, labelled; a source never rebuilt is priced from its heaviest sync load row, labelled as that estimate; unpriced stages listed, never guessed; each load's stage announces that same figure to the log and the watcher) beside the last completed full run's wall time (`rebuild_runs`); the drop-first disk arithmetic (the rebuild deletes the catalog and fulltext family, then writes fresh files: need ≈ what it replaces — on a box with no database, the fresh-box estimate of §21 — × a declared 1.25 margin vs free space + the freed bytes, minus files a live process holds open — probed only when the run depends on them); and the writers (the catalog write window's holder, any held fetch lock — a sync or trickle runner — and sync/rebuild/index writer processes of this library — the process table is the whole machine's, so a writer whose bin/nabu runs from another checkout, whose db/ is not this one, is named without blocking, and one whose checkout cannot be told blocks). A writer, or a shortfall before the margin, refuses before the drop. DURING: the run first takes its own census (`Ops::RebuildCensus`, before the drop), then writes its own flushed log (`Ops::RunLog`, the drill's log home) — the full preflight, every stage open with its estimate and close with its elapsed, the fulltext stage told source by source (the indexer names each source as its passage pass reaches it, each merge by its lane and each sub-stage after the passages by name and position; `Ops::FulltextNarration`, a reporter decorator, adds the totals and positions from the source statistics, mapping the passage count onto the sources' document-id blocks where no source line came, and names merges by where the pass stands), the watcher's quiet ticks (a named line a minute through one long statement), stall and overrun lines, and a last line saying COMPLETED or that the run did NOT complete. The stages after the loads are one ordered plan (`Rebuild::StagePlan`, the same list the preflight prices) followed by the caller's tail (`Ops::RebuildTail`: the lemma shelf's lanes and the form tables before the planner statistics; replay findings, embed census, library state, the verification and the backup after them), each recorded on the run's ledger row as it returns (`rebuild_runs.done_stages`, ledger 020); a run that fails after its loads is continued by `nabu rebuild --resume` (nothing dropped, the done stages skipped, the same row completed), one that fails in its loads only by the drop-first re-run. The verification's FAIL fails the run; its verdict is kept on the row. AFTER: the census (the run's own, or `rake rebuild:census` taken before the run) writes the per-source counts, file sizes and quarantine baselines to `local/rebuild/` (`Ops::RebuildCensus`, its one writer, never overwriting); `rake rebuild:verify` (`Ops::RebuildVerify`, also the run's own `verify` stage) is the one read-only proof against the newest census captured before the run — run, counts, aggregates, fulltext coverage, stamps, fold storage, sizes, deleted-file readers, integrity, inspect-shaped text — exit 1 on any FAIL. The snapshot's restore is one command too (`rake "db:restore[DIR]"`, `DbSnapshot.restore!`).

## 9. The MCP read-only surface

`lib/nabu/mcp/` exposes the corpus conversationally — to Claude Code and any
MCP client — and rehearses the eventual `nabu.ac` read-only endpoint
(concept §"eventual read-only query endpoint"). Hand-rolled, no gem (owner
decision: the field moves fast, we keep control; the conformant core is
~150 lines).

- **Second transport** (`mcp/http_transport.rb` + `mcp/http_server.rb`,
  `bin/nabu mcp --http`): the MCP streamable-HTTP transport for hosted /
  container deployments — POST `/mcp` → one `application/json` response
  (notifications 202), sessions via `Mcp-Session-Id` (one `Server` per
  session over the SAME tool layer, so read-only and license behaviour are
  identical to stdio), Origin validation, GET 405 (no server-initiated
  stream). Stdlib `TCPServer`, one request per connection; the subset and
  its omissions are in the `HttpTransport` class comment. Stdio stays the
  default.
- **Protocol** (`mcp/server.rb`): JSON-RPC 2.0 over stdio per MCP spec
  revision **2025-11-25** (pinned as `Server::PROTOCOL_VERSION`; researched
  2026-07 against the spec and the Claude Code 2.1.x client). Framing is
  newline-delimited JSON — one UTF-8 object per line, no Content-Length
  headers, no batching (removed in spec 2025-06-18). Handles `initialize`
  (version negotiation by counter-offer), `notifications/initialized` (all
  notifications swallowed silently), `ping`, `tools/list`, `tools/call`;
  `-32601` for everything else; malformed lines answer `-32700` without
  killing the loop. Unknown tool → `-32602` protocol error; semantically bad
  tool arguments → a tool result with `isError: true` (spec SEP-1303: models
  self-correct from tool errors, not protocol errors). The core is driven by
  injected IO/lines; the real stdin/stdout wiring (and stderr logging) is the
  `bin/nabu mcp` entrypoint's job (P8-2). stdout carries protocol messages
  ONLY.
- **Tools** (`mcp/tools.rb`, the explicit registry, plus one partial per
  tool under `mcp/tools/`): the read-only tools (docs/mcp.md §2 lists them) — the
  founding trio `nabu_search` (full-text XOR lemma, lang/license/limit),
  `nabu_show` (passage/document/range urn, `parallel`), `nabu_status`
  (coverage: sources, counts, languages, license classes, last-sync
  recency — what makes "no results" interpretable), then `nabu_concord`
  (P8-3), `nabu_define` (§11), `nabu_etym` and `nabu_cognates` (§12),
  `nabu_parallels` (§13), `nabu_links` (§15), `nabu_align` (§10), and the
  place/character/sign cards `nabu_place`, `nabu_char`, `nabu_signs`, and
  `nabu_clarify`, the reference normalizer
  (`Query::Clarify`: urn input through the catalog's urn indexes, names
  through the fulltext index's **clarify lane** — `clarify_entries` /
  `clarify_names` (B-tree prefix lane over folded names) / `clarify_fts`
  (FTS5 token lane) / `clarify_trigram` (+ its fts5vocab view, the
  misspelling lane, joined by bounded transposition-neighbour prefix
  probes on `clarify_names` and scored by restricted Damerau–Levenshtein
  distance, so a swapped letter pair is one edit) — derived by `Indexer.rebuild!` as stage `clarify`,
  refreshed per source by `refresh_source!` when present (never
  bootstrapped by a sync), re-derived standalone by the stage reconcile or
  `rake index:clarify`), `nabu_entity` (passages naming a person), `nabu_collocates` (a lemma's collocates by logDice over passage co-occurrence, `Query::Collocates`: the lemma index's postings and passage indexes and the precompiled `lemma_frequencies`, a common lemma read through an evenly spread sample of 10,000 of its passages, said so in the answer; `window` narrows to words of the passage's annotation; word forms through `Query::WordCollocates` over `Query::WordScope` — the full-text index's tokens, a seeded scope sample kept per process for reuse, the scope's passages from `source_stats_languages`, and `Query::Deadline`: past the reader's budget the answer stands on what was read and says so, a count past the ceiling is stopped by SQLite's statement timeout), `nabu_keywords` (keywords of one subcorpus against another; documents against documents through `Query::DocumentKeywords`, a document without lemmas read in the same book of a lemmatized edition the alignment registry holds, `Query::LemmaWitness`; else `Query::Keywords` over `lemma_rollup` + `lemma_denominators`: compared like for like by lemmatizing source, B's rates re-weighted to A's mix; a log-ratio and a frequency floor; closed-class words left out by form and, for Latin, by LiLa part of speech; ranked by G²; every rule stated in the answer), `nabu_freq` (the commonest word forms or lemmas of a language, source or document, `Query::WordFreq`: word forms in the full-text index's tokens through `Query::WordScope`, read whole up to 4,000 passages and through a seeded sample past that; lemmas from `lemma_rollup` or a document's `passage_lemmas`), and `nabu_lemma`, the lemma card (`Query::LemmaProfile`: the per-century and per-stage curve with rates per million lemmatized words and their denominators, read from `lemma_rollup` + `lemma_denominators`). Translation only: all query logic stays in
  `lib/nabu/query/`. The tool table is a hash; a new surface is one entry
  (with its display `title`) + handler. Every `tools/list` entry carries the
  MCP tool metadata: `title` and `annotations: {title, readOnlyHint: true}`
  (contract bump 2026-10-22, pinned in `test/mcp/tools_lanes_test.rb`).
- **The contract**: every returned passage carries urn + language +
  license_class + source; reference data (gazetteer facts, sign cards)
  carries its own license envelope read from the adapter manifests
  (`MCP::Envelope`); outputs are bounded with honest "N total, showing
  k" notes; no-match searches carry a one-line coverage hint;
  `research_private`/`restricted` classes are excluded from every tool unless
  `include_restricted: true` is passed explicitly (forward-looking: nothing
  synced carries them yet, but the ad-hoc pipeline will — a conversational
  surface must never leak that material casually).
- **Read-only, positively**: connections are opened with
  `Store.connect(..., readonly: true)` (SQLITE_OPEN_READONLY — the engine
  refuses writes, not just our code). Corpus states degrade to normal tool
  responses, never crashes: missing catalog → "no corpus", missing FTS table
  (the mid-reindex window) → "index rebuilding — retry shortly", SQLITE_BUSY
  → brief retry then the same graceful shape. No write tools exist in this
  phase, deliberately.

## 9a. Nabu Server — the reader's pages (`nabu server`)

`bin/nabu server` serves a small set of pages, titled "Nabu Server", from the
reader's own machine and opens them in the browser: search, read a passage
with its source, licence and date (the translation beside it, the document
around it, a ready citation), define a word, the sign card, and the
concordance. It is the
reader-side twin of §9 and adds no engine of its own.

- **Same server, same tools.** `lib/nabu/ui/app.rb` (`UI::App`) is a second
  handler beside `MCP::HttpTransport` for the same standard-library
  `MCP::HttpServer`; it calls the assistants' tool table (`MCP::Tools#call`,
  built by the one `mcp_tools` builder) in the same process, so the pages
  get exactly what an assistant gets: read-only handles, restricted classes
  withheld, bounded answers, corpus states as notes. Endpoints: `POST
  /api/search|show|define|char|concord` (a JSON object of arguments; only the
  reader's filters pass — `include_restricted` and every other argument are
  a 400, so the browser can never ask for withheld text) and `GET
  /api/about`. Each answer wraps the tool result as `{ok, data, note,
  library, version}`. A tool table keeps per-call working state in itself
  (the search tool's counter and total note), so each table serves one call
  at a time behind its own lock; the read handles under it are shared
  safely (Sequel's pool gives each thread its own SQLite connection). The
  parallels lookup runs on a second table built with its own read handles
  (`UI::App` `slow_tools:`), so the other screens answer while it runs.
- **The desk: answers no tool gives.** The Vocabulary and Saved sets
  screens ask `UI::Desk` (`lib/nabu/ui/desk.rb`, `UI::App` `desk:`) on read
  handles of its own: `/api/vocab` (`Query::Vocab`), `/api/formulas`
  (`Query::Formulas`, up to `FORMULAS_MAX_PASSAGES` passages; a larger
  slice is answered with its size and the command), `/api/notes`
  (`Query::Notes#list`) and `/api/sets` (`SavedSetShelf#list`), each under
  its own argument allowlist and each withholding a held-out licence class
  as the tools do; the word senses ride the search tool (`/api/sense`).
  The person records and the kind census have routes of their own over
  their tools (`/api/person` → `nabu_person`, drawn on the People screen;
  `/api/kind` → `nabu_kind`, the Kinds of text screen `#kinds` under
  Holdings), and the dated library by century has its own over the
  vocabulary tool (`/api/dated` → `nabu_vocab` with `by_century`, the
  Vocabulary screen's By century tab); every tool argument a reader can
  ask is on its route's allowlist; the Vocabulary screen keeps its desk
  read (`/api/vocab`), whose record the screen draws under names of its
  own. The screens are held level with the reader commands by the
  screens' column of the parity file (`config/mcp_parity.yml`
  `screens:`, `Nabu::UI::ScreenParity`): every reader command names its
  screen and routes, or the reason it has none; every reader option is
  offered or carries its reason; and every route is called by a screen
  (test/ui/screen_parity_test.rb fails otherwise).
  The one write a page can ask for is a saved result set
  (`/api/set_save`): the desk builds the command the page showed
  (`MCP::EquivalentCommand`, from the screen's allowlisted request) and
  runs it with `--save NAME` in a process of its own (`Shell.run`), so the
  set is written by the command line through its gateway
  (`SavedSetShelf`, §16) exactly as in a terminal; `/api/set_rerun` runs
  `nabu rerun NAME`. Both answer only a server bound to a loopback
  address.
- **Pages.** `lib/nabu/ui/public/` holds `index.html`, `app.css`, `app.js` —
  plain files, no build step, served by exact name (no path is joined onto
  the folder). Screens are routed by the address after `#`, so a passage or
  a search can be bookmarked. Library text is set as text, never as markup;
  every passage carries `lang` and `dir="auto"` (right-to-left scripts run
  their own way), the read screen has a vertical-writing switch, and the
  sign card prints the code point and catalogue codes beside the glyph. No
  font is bundled; the sign screen names the fonts that help.
- **Guards.** Binds 127.0.0.1 by default (`UI::Launch`); `NABU_MCP_HOST` is
  not read; another address needs `--bind` AND `--open-to-network`, and then
  the first line states the risk. On a loopback bind the Host header must
  be a loopback name (the DNS-rebinding guard); on every bind an Origin,
  when sent, must be the server's own (loopback name and port). Only GET
  and POST are answered. Every response carries `Content-Security-Policy:
  default-src 'self'`, so the pages fetch nothing from the network.
- **Staleness said, not hidden.** The server reads the library state
  (`Ops::LibraryState`) when it starts; every tool answer carries the
  current state in its `_meta`, and the page shows a line when the two
  differ (a sync or rebuild under a running server). `/api/about` also
  compares the running `Nabu::VERSION` with the version file on disk.
- **The read screen reads what the tools return.** It asks nabu_show for a
  passage with `context` (allowed on `/api/show` beside urn, parallel,
  parallel_lang and max_passages) and draws the tool's `window`: the asked
  line marked among the lines around it, with "Earlier lines" / "Later
  lines" asking again around the first or last line shown. The citation is
  the tool's `citation` — the text `nabu cite` prints, one renderer
  (`Query::CiteFormat.text`) — with a copy button; the page builds none of
  its own. A document's own page upstream shows where the tool returns
  `document_url` (`config/document_addresses.yml` names the metadata field
  per source; never a pattern). Search cards show each hit's `date` (the
  document's primary dated row, one read per page). `test/ui/page_keys_test.rb`
  pins each key on both sides: in a real tool answer and in `app.js`.
- **The sign screen takes what nabu_char takes.** A cuneiform glyph, a
  hieroglyph, one Han character (by the Unicode script property, `\p{Han}`)
  or a name/code. One Han character draws the Han card (`hanCard`) from the
  payload `nabu char --json` prints, built by the same `Query::Char` code,
  with `kind: "han"` and the dictionaries' licences added beside its keys.
  Anything else is a name — a single non-Han letter too — and a name the
  sign lists do not hold answers a miss: the empty sign-card keys plus
  `note` ("No sign is held under …"), `nearest` (the sign names spelled
  closest to it, `SignList#nearest`, empty when none) and `takes` (what the
  screen takes), built once by `Query::SignCard.miss_payload` — the
  command line's `nabu char` prints the same miss (and `--json` the same
  keys). A miss, and any corpus state the tool says in words, is a
  plain note; the failure colour is kept for a request that failed. The
  tool's notes carry no phase code, no tool name and no talk of contracts
  (`test/mcp/tools_wording_test.rb`).
- **One sign lookup, every lens.** `Query::SignLookup` is the dispatch
  behind `nabu char`, nabu_char and the sign screen: an ordered list of
  lenses (`LENSES` — cuneiform sign/name/value/list number, hieroglyph,
  Han character, Han reading, identity; the registration point for a new
  writing system's card), each asked when the qualifier names it (the
  closed vocabulary `QUALIFIERS`, the command line's `--as`, the tool's
  `as`, the page's control). With `any`, every lens that answers is a
  group; the record is the first lens's own payload, keys unchanged, plus
  `groups` when two or more answer. The Han reading lens pages (limit,
  offset), counts its pinyin tones and filters by one, and orders a long
  list by the precompiled char postings. The page keeps the qualifier,
  tone and page in the address (`#sign?q=qi&as=han-reading&tone=4`). On
  the command line a single glyph outside the sign blocks keeps its
  identity-first card with panels; multi-character input and sign glyphs
  go through the lookup.
- **The concordance screen** (`#concord`) asks nabu_concord on
  `/api/concord`, which passes the reader's arguments only — `query` or
  `lemma`, `lang`, `source`, `from`/`to`/`century`, `place`, `kind`,
  `tier`, `sort`, `limit`, `offset`, and `by_century` for the Search
  screen's count by century (never `include_restricted`, `sample`,
  `format`, `license`).
  The lines are one CSS grid of four columns (before · keyword · after ·
  label), so the keyword column lines up down the page; each context is a
  flex cell anchored on the keyword's side and clipped on its far side. A
  right-to-left line (its first strong letter decides) puts its words
  before the keyword in the right column and its words after in the left,
  each cell `dir="auto"`, so it aligns on the same keyword column. Above
  the lines: the tool's `counts` — the matches read by language, century
  and source (Query::Concord#tally, one metadata read over the pool; the
  tool's record, so an assistant gets it too); a language or source
  narrows the concordance. The "Before"/"After" headers order by the word
  before/after (`left1`/`right1`); the form offers every order the tool
  has. Pages of 25 lines ride the tool's `offset` (within the matches
  read). The keyword and "Read" open the passage in the read screen,
  centred in its window. "Save these lines" builds a tab-separated file of
  the shown lines in the page (a Blob download; the server writes
  nothing). Each line carries the label strip (`labelStrip`) from the row's label
  fields — the search hit's: date, names, family, lect, kind, place.
- **The search screen's controls** (`#search`): `/api/search` passes
  `query` or `lemma`, `lang`, `source`, `from`/`to`/`century`, `place`,
  `kind`, `tier`, `limit`, `offset`, `total` and `count`. *How many* asks
  `count`; *how many, by century* asks nabu_concord's `by_century` on
  `/api/concord` (a text query only — a lemma's centuries are the lemma
  screen's). On a search hit and a concordance line, `labelStrip(record,
  narrow)` makes the language, date, kind and place labels links to the
  same screen with that filter set (`lang` the lect or language, the date
  as its one `century` or its `from`/`to` span, `kind` the first kind,
  `place` the provenance name — a role place stays plain); a small arrow
  beside the language and the place opens its card. The `works` route
  (nabu_list's works browse, `author` given) lists an author's works on
  the People card; the `status` route (nabu_status, `source` only) gives
  a source's status line on its Holdings card — last read, and the last
  upstream check's verdict.
- **The lemma screen** (`#lemma`) asks nabu_lemma on `/api/lemma`, which
  passes `lemma`, `language` and `earliest` only. The card draws first
  (rollup reads, milliseconds); the earliest passages come in a second
  call with `earliest` (Query::LemmaSearch's date order, the same as
  `lemma --earliest`; about half a second on a common lemma, since the
  document-date read takes the documents at hand at its root). A typed
  form that is no lemma answers `form_of` and the page asks again with
  the first lemma. The chart by century is the page's own SVG, hidden
  from a screen reader; a captioned table carries the same numbers.
- **The one box** (in the header of every screen; `#go?q=`) asks
  nabu_clarify on `/api/route`, which passes `query` only, and follows the
  record's `route` — `{screen, args, took_as, rule, command, also}`, decided
  once by `Query::Route` (ordered rules over Clarify's address and citation
  reading and bounded indexed probes: source slugs, the clarify lane's
  exact-name B-tree, the lemma rollup's lemma index, the reflex index under
  the headword's languages, the alignment index per work; registry and sign
  list in memory) and given its command lines by `MCP::RouteCommands`. A
  chosen screen replaces `#go` in the history and carries the "Took … as …"
  line; with no choice (`screen` null) `#go` lists every reading. The page
  decides nothing; `nabu clarify` prints the same decision first.
- **The statistics screen** (`#stats?panel=…`) draws one panel at a time
  from one tool each: `/api/collocates` → nabu_collocates, `/api/keywords`
  → nabu_keywords, `/api/freq` → nabu_freq, and `/api/century` →
  nabu_concord with `by_century` set by the route (the table of `vocab
  --by-century`; the route passes `query lang tier from to century place`
  only). Each route passes the reader's arguments of its tool and never
  `include_restricted`; the counts come from the precompiled lemma
  rollups, the lemma index and the word-form scope samples the commands
  read, inside the commands' own time budgets. A text's vocabulary
  profile (`vocab URN`) has no tool and so no panel.
- **The sign-by-sign screen** (`#signs?q=`) asks nabu_signs on
  `/api/signs` (`urn` or `text`, `lang`, `dialect`, `max_lines`): the
  frozen sign-desk record, each token drawn from its code points, each
  sign name a link to the sign screen. The record gains `command`
  (`nabu signs …`) like every reading tool's. The one box offers
  transliteration (a determinative in braces, or hyphen-joined syllables
  with a sign index) sign by sign when a sign list is held.
- **Every text and entry is labelled.** One component, `labelStrip(record)`
  in `app.js`, draws the same strip on the search hit, the head of the read
  screen, the other copies of a work, a document's head, both sides of the
  translation view, the dictionary entry card and each overview row: the
  language or lect · date · kind · place · licence class, the parts the
  record holds, in that order (nothing held, nothing shown — never
  "unknown"). The record side is one code path for the pages, the
  assistants and the command line, `Query::RecordLabels`: names from the
  lect registry (`Nabu::Lects` — an anchor's or a stage's name; a stage
  named only by period and dialect, such as "Old Babylonian", reads with
  its language added, "Old Babylonian Akkadian"), else the library's own
  language names (`Nabu::Languages`); a search or concordance with no
  hits takes its coverage line from the per-source census, never from a
  scan of the passages; `family` is the top
  anchor of the lect's line of descent (the registry's parent walk), and
  `branch` the first-level branch below it on the same walk (the anchor
  whose parent edge reaches the root — Italic, Hellenic, Germanic,
  Semitic, Egyptian, Sinitic, Finnic…), given only in a family of at
  least `BRANCHING_FAMILY_SIZE` (20) registry anchors; every record that
  carries `family` carries `branch` beside it where one is given. A
  search hit gains `language_name`, `lect`, `lect_name`, `family`, `kind`
  (the house taxonomy's values, " · "-joined) and `place` (the place named
  on the document's primary axis row), and `lect_certainty` below certain,
  read for the whole page with the date (four keyed reads; under a
  millisecond a page of twenty hits on the full library once warm). The
  passage and document records gain `language_name`, `lect_name`, `family`
  (a passage also its document's `kind` rows, a document its `lect`); the
  translation view's sides and a work's other holdings gain the names and
  family; a dictionary entry and an overview row gain `lect` (the shelf's
  own lect from the dictionary census, where it names more than the code —
  a reconstruction shelf's proto-language), `lect_name`, `language_name`,
  `family`. Existing keys are unchanged. The command line's search hit
  line appends the same parts (`RecordLabels.line`). On the page the
  language label is filled with the hue of its branch, else its family —
  forty fills per theme in `app.css`, the branches and families held most
  fixed to distinct hues in `app.js` (`FAMILY_HUE`), any other taking one
  from its code, an isolate or an unplaced language the neutral fill, so
  Greek, Latin and English part on a mixed page — a lect placed with
  less than full certainty has a dashed outline, and the code and tier are
  in its tooltip; date, kind and place are outlined in one neutral colour,
  so a filled label always means language, and every label has its words.
  `test/ui/label_hues_test.rb` checks each fill against the label's ink at
  WCAG AA in both themes; `test/ui/label_strip_test.rb` runs `app.js`
  under a minimal stand-in document (Node, when installed) over real tool
  answers and fails any card of text or entry drawn without a language
  label.
- **Documented where a reader looks.** The README's "Prefer a browser?"
  section, the site's own page (`site/server.md`, in the navigation,
  linked from the home and Quickstart pages; screenshots under
  `site/assets/img/server/`, shared with the README), the Examples'
  browser route beside each rendered command, and the how-to
  (`docs/manual/nabu-server.md`). `test/site/server_page_test.rb` reads
  the screen list from the navigation of `public/index.html` and fails
  when a screen has no section of its own on the site page and in the
  manual — a screen ships with its documentation.
- **Not yet.** No setup screens (choosing, fetching, progress): they write
  to the library and get their own design.

## 10. The alignment hub — one work across sources (P11-3)

`nabu align "MARK 2.3"` renders the same verse in every witness the corpus
holds — the flagship is the five-way parallel New Testament (PROIEL greek-nt
grc · latin-nt lat · gothic-nt got · armenian-nt xcl · TOROT-family marianus
chu, all under the proiel source). This section records the design decisions
and the upstream reality they answer to.

**The citation reality (verified against the live catalog, 2026-07-09).**
PROIEL passage urns are *sentence ids* (`urn:nabu:proiel:greek-nt:6563`),
not verses — suffix-equality alignment (§3, Query::Parallel) is structurally
impossible across these witnesses. Verse identity lives in the stored
annotations: every token carries `citation_part` ("MARK 2.3"), lifted by
ProielParser into `annotations_json`; the passage-level `citation` field is
only the *first* token's part. Sentence↔verse is honestly many-to-many (846
greek-nt sentences span a verse boundary; a verse is often several
sentences). The five witnesses share one book vocabulary (MATT, MARK, …),
but refs are meaningful only *within* a work — PROIEL's Cicero cites a
bookless "1.1" — and not every ref is numeric (Gothic carries
"MARK Incipit.0"). Coverage is fragmentary per witness (Armenian holds only
sampled chapters; John 1:1 is absent from Gothic and Marianus), so absence
must render honestly, never fuzzed.

**Registry + derived ref index, not materialized pairs.** The declarative
side is `config/alignments.yml` (Nabu::AlignmentRegistry, validated loudly
on load like sources.yml): works keyed by id (`nt`, `ot`), each listing its
witnesses — one document urn (`document:`) or, since P11-5, a per-book
document map (`documents:`, work-vocabulary book token → urn: the shape of
an edition minted one-document-per-book), plus citation `extractor`,
optional `books:` alias map and display `label`. Adding a witness is a
registry entry, never code. The
materialized side is ONE derived table, `alignment_refs` in
fulltext.sqlite3: one row per (work, normalized ref, passage) — (work, ref,
document_urn, passage_id, passage_urn, seq) — built by the Indexer from the
catalog's stored `annotations_json` (never by re-parsing canonical), exactly
the P7-5 passage_lemmas pattern: same drop-and-rebuild lifecycle, same
"not a migration" stance, same file. Materialized passage *pairs* were
rejected: pairs are O(witnesses²) rows that go stale the day a sixth
witness lands, while ref rows are O(passages) and the N-way pairing is a
query-time GROUP BY ref. The catalog schema is untouched.

**Citation normalization.** A ref is an opaque string scoped to its work,
folded identically on both sides (the §9/P6-4 contract again):
whitespace-collapsed, uppercased, `:` → `.` — so a query spelled
"Mark 2:3" finds rows indexed "MARK 2.3". A witness whose book tokens
differ maps them in its registry `books:` alias table at index time;
non-verse refs (Incipit.0) fold and index like any other and stay
addressable. Extractors are a CLOSED, registry-validated set of three:
`proiel-citation` (P11-3: the distinct per-token citation_part values of a
sentence; multi-verse sentences index one row per verse covered) and
`cts-verse` (P11-5: the witness's registry book token + the passage urn's
citation tail — `…tlg0527.tlg001.1st1K-grc1:1.2` under `GEN:` indexes
"GEN 1.2" — for verse-grain editions whose verse identity IS the passage
urn; no annotations read). cts-verse requires the `documents:` witness form
(the book token comes from the registry, since a per-book document's urn
tails are bookless); a single-chapter book's flat tail folds to "LJE 5" and
stays addressable, the Incipit stance again. The third, `geldner-stanza`,
puts the Avesta's two editions on Geldner's stanza numbering (the `avesta`
work): a passage's "geldner" annotation list when it has one (the CAB
Linguistic Corpus names its Geldner stanzas in `@corresp` — "#GY28.1" →
"Y 28.1", sometimes several per stanza), else "<book> <chapter>.<paragraph>"
from its section keys (titus-avestan's line anchors: Y.29.1.a → "Y 29.1");
a rubric with no paragraph aligns nothing. It reads only annotations, so
it takes either witness form — a `documents:` map's keys then merely label
the documents (TITUS's 248 pages, CAB's books).

**Rebuild-safety.** The registry is config — canonical-adjacent, in git, in
the backup set, untouched by rebuild. The index is a pure function of
(catalog, registry) and is rebuilt whole inside `Indexer.rebuild!` (`nabu
rebuild`) — so a rebuild regenerates alignment for free, id re-minting and
all (the index carries re-minted passage_ids precisely because it is
dropped and rebuilt with them). Since P26-5, a sync regenerates it only
when the synced source actually holds a registry witness document
(`Indexer.refresh_source!`'s relevance gate — the index is registry-scoped,
157k rows live, so the full regeneration is cheap when it fires and skipped
entirely when it cannot matter). Every alignment build stamps the
registry's semantic fingerprint (sha256 over its parsed works — a
comment-only edit is no change) in
`alignment_registry_stamp`, because a registry edit alone — wiring an
already-held document as a new witness — changes no passage byte, and the
P110-1 skip would otherwise leave it unmaterialized: a skipped sync whose
registry fingerprint differs from the stamp rebuilds `alignment_refs` (and
only it, never the slice) when the source holds a witness of the new
registry or documents the standing refs index (so a dropped witness clears
on its own source's sync). No hand-curated rows exist anywhere in db/.

**Query surface: a new `align` subcommand.** `nabu align REF [--work ID]`
(REF may also be a passage urn, pivoting from a show/search hit into its
verse). A new subcommand rather than `show --align` or an extension of
`--parallel`, deliberately: show/--parallel take a *urn* and resolve
CTS-sibling editions by suffix equality — a different mechanism with
document-lookup semantics — while align takes a *citation* and resolves the
registry; forcing one onto the other would conflate the two lookup models.
Query::Parallel stays what it is (within-source translation pairing);
Query::Align is its cross-source sibling. Output: the witnesses in registry
order, each with title, language, EFFECTIVE license class (override ∘
source class, resolved at query time — never stored in the index), and its
sentences in sequence order, labeled with the full ref span when a sentence
covers more verses than the one asked for. A registered witness absent from
the catalog renders as "not synced" (the day-one state of the OE Mark
entry); a synced witness lacking the verse renders "not attested".

**MCP surface: `nabu_align`.** One more entry in the §9 tool table, same
contract: every sentence row carries urn + language + license_class +
source (the five NT witnesses are all `nc` — the labels are the point),
bounded output, research_private/restricted witnesses withheld unless
`include_restricted`, corpus states degrade gracefully (missing
alignment_refs table → "alignment index not built — run nabu sync or nabu
rebuild").

**How later witnesses plug in.** ISWOC's OE Gospel of Mark (P11-1: PROIEL
XML 2.1, native `citation-part="MARK 1.1"`) is one registry entry under
`nt` with the same `proiel-citation` extractor — zero code, and the hub
renders for Mark the day the adapter syncs. The P11-5 biblical trio landed
exactly as forecast — entries plus the one `cts-verse` extractor: `nt`
gained SBLGNT (CC BY, 27 per-book documents) and the Clementine Vulgate's
NT books (public domain), and a new `ot` work pairs the LXX (Swete —
ALREADY in the catalog as First1KGreek tlg0527, verse-grain CTS urns; the
registry-only witness) with the Vulgate's OT books. A multi-document
witness renders as ONE column: the hit book's document heads it
(title/urn), a miss shows the label alone (no arbitrary book title), and
"not synced" appears only when none of its documents are live. GRETIL
commentary layers are a *new work* with its own ref scheme (works are
independent namespaces; nothing NT-shaped is hardcoded). Versification
swamps (LXX-vs-Masoretic) stayed out of scope through P11-8 by the same
scoping: a work's witnesses must share a citation scheme, and whoever
registers a witness owns that claim — the `ot` registrar's claim rests on
both witnesses following the Greek tradition (Vulgate Psalms are numbered
after the LXX, so "PSA 22.1" is the shepherd psalm in both).

**Facing versification: the `numbering:` remap (P13-5).** The `psalms` work
finally faces the divergence the `ot` work sidestepped by omitting the WEB
psalter. Its vocabulary is the Greek/LXX numbering the Septuagint and
Vulgate share (so "PSA 22.1" is the shepherd psalm); the World English Bible
is Hebrew/Masoretic-numbered (its "23.1" is that same verse). A new
OPTIONAL per-witness key, `numbering:`, carries a `system:` provenance label
plus a `ranges:` list of piecewise-linear rules — each `{from, to, shift}`
maps a span of the witness's leading citation segment (the psalm number)
into the work vocabulary. It is a second witness-local transform in
`Witness#normalize_ref`, applied AFTER the `books:` alias, and — like
`books:` — INDEX-SIDE only (the query already speaks the work vocabulary).
The one genuinely new power: a psalm NO rule covers returns nil, which
DROPS the ref (the indexer's compact/filter_map skip it). This is the
honesty the divergence demands — the psalms the LXX joins or splits (Hebrew
9, 10, 114, 115, 116, 147) map onto no single Greek number, so rather than
false-align onto a Greek psalm they do not equal, the witness simply renders
"not attested" there (verified: querying Greek 113, the Hebrew 114+115 join,
shows the two Greek-tradition witnesses and an honest WEB miss). The
extractor set stays closed at two — `numbering:` is orthogonal to how a ref
is EXTRACTED. The remapped witness's OWN ref is recovered at query time from
the passage urn (never stored) and surfaced on the aligned row ("WEB … ·
Hebrew (Masoretic) numbering" / "[Hebrew (Masoretic): PSA 23.1]"), so the
divergence is visible, not silently corrected. The mapping table's
provenance is the standard LXX↔Masoretic psalm concordance (Rahlfs'
Septuaginta front-matter, NETS, the Douay/Vulgate-vs-Hebrew tables — all in
agreement, cross-checked live against the corpus). SCOPE HONESTY: the remap
corrects the PSALM number only; verse numbering WITHIN a psalm can also
differ (LXX/Vulgate fold a Hebrew superscription into verse 1, the English
does not), a disclosed residual left uncorrected rather than fabricated
away. The OE Paris Psalter (ASPR A5.51–A5.150) was a candidate fourth
witness but is DEFERRED with evidence: the ASPR adapter numbers passages by
the printed POETIC LINE (the psalm number lives in the per-psalm document
id, not the passage tail), and one Latin verse becomes several Old English
metrical lines, so its citations do not support verse alignment without a
hand-built line→verse concordance the corpus does not have — registering it
would either fabricate pairings or add a column that never co-renders. The
shipped-registry pin test (`test/alignment_registry_test.rb`) grew a `psalms`
case openly as the schema gained `numbering:`.

**The CCMH gospels — the Old Church Slavonic manuscript comparison (P14-2).**
The `nt` work grows from nine witnesses to thirteen: the four CCMH gospel
manuscripts (Corpus Cyrillo-Methodianum Helsingiense — Codex Assemanianus,
Codex Marianus, Savvina kniga, Codex Zographensis) join as `documents:`
cts-verse witnesses, one document per gospel, the work-vocabulary book token
(MATT/MARK/LUKE/JOHN) keying the CCMH per-book urn
(`urn:nabu:ccmh:marianus:mar`), their verse identity the passage-urn tail —
pure registry entries, no new extractor, the P11-5 shape exactly. All four
manuscripts hold all four gospels (verified read-only against the live
catalog), so `align "MARK 2.3"` renders up to thirteen witnesses and the
flagship five-way parallel becomes a thirteen-way one; verse coverage stays
honestly fragmentary per witness (the lectionaries Assemanianus and Savvina are
sparse — "not attested" per the P11-9 machinery). Two of the four are
ALTERNATIVE EDITIONS of witnesses the corpus already holds — CCMH Marianus
beside PROIEL `marianus` (the fifth witness), CCMH Zographensis beside TOROT's
— so each CCMH label carries the "CCMH" prefix to render distinguishably: one
`align` command puts the two Marianus editions (the PROIEL treebank's Cyrillic
beside CCMH's Helsinki transliteration) side by side, the alt-edition showcase
(two editions are two versions, never a dedupe, conventions §3). One empirical
wrinkle drove the ONE code change to the otherwise-closed cts-verse extractor:
the continuous-text codices (Marianus, Zographensis) mint CHAPTER-0 refs
(`…:0.N`) for the kephalaia — the chapter-title lists and gospel incipits —
which are manuscript APPARATUS, not running gospel text, and which cross-align
spuriously between manuscripts (Marianus and Zographensis both number their
Luke kephalaia `0.N`). So `cts_verse_refs` now DROPS a leading chapter-0
segment: Bible chapters are 1-indexed, no verse-grain witness legitimately
cites a chapter 0 (verified — LXX/Vulgate carry none), and a verse-0
superscription (`…:3.0`) keeps its non-zero chapter and stays. The drop is
INDEX-side only — the kephalaia remain canonical, addressable passages via
`nabu show`/`search`; only the verse-alignment index excludes them. The
`:b2`/`:b3` duplicate-verse suffixes CCMH mints for lectionary parallels need
NO handling: the generic `:` → `.` fold turns `13.11:b2` into a distinct
`13.11.B2` ref, so a duplicate never false-aligns onto the primary verse (it
renders only under its own explicit ref). The pin test grew the four CCMH cases
openly.

A second wrinkle, from Coptic Scriptorium (P145): its Bohairic biblical
corpora zero-pad the chapter (`…nt.mark.bohairic:01.1`), so the Bohairic NT
witness indexed `MARK 01.1`. Its chapters 1-9 (3,894 refs) never co-aligned
with any other witness. `cts_verse_refs` now folds every all-digit tail
segment to its integer spelling (`01.1` → `1.1`, `00.1` → `0.1`, which then
drops as chapter-0 apparatus) BEFORE the chapter-0 check. Non-numeric
segments and `:b2` suffixes pass untouched. The fold is index-side only:
passage urns keep upstream's spelling, and query refs arrive unpadded. The
same fold carries the Bohairic OT column of the `ot` work.

A third: a witness that writes letters before its numbers. kokubunken cites
the Kokinshū's poems `n2` (its kana preface `kana1-1`), hachidaishu cites the
same Shinpen kokka taikan numbers bare (`2`). The optional per-witness
`cite_prefix:` (cts-verse) is stripped from the tail before the ref is built,
and a tail without it yields no ref, so the `kokinshu` work aligns the two by
poem number (`nabu align "KOKIN 2"`) and the preface stays out.

**The work registry — any held work, not only the curated ones.** The
alignment registry above is curated: three works, every witness declared.
The library itself holds far more works several times over — the Iliad in
Perseus' Greek, the CLLG Thesaurus edition, GLAUx and Diorisis, beside
Perseus' English — with nothing in a document row connecting the copies.
`Store::WorkRegistry` (migration 058: `works`, `work_documents`) is the
DERIVED answer: f(catalog documents, config/works.yml), rebuilt wholesale
in every builder pass (both rebuild flavors, `builders:refresh`) and alone
by `rake builders:works`, which prints one line — works, holdings, works
per identifier family, declared holders, seconds.

Identity comes only from identifiers the held data carries, never from a
title match: CTS works (`urn:cts:…:<group>.<work>.<edition>` →
"cts:<group>.<work>"), the TLG numbers GLAUx's urn, Diorisis'
tlg_author/tlg_id and PTA's `tlg` state, LASLA's code through the
same-sentence table (config/same_sentence.yml `lasla_works`), the CPG and
Pinakes numbers PTA and the Sources Chrétiennes volumes carry, Tohoku
numbers (the Degé text and 84000's translation), Trismegistos numbers
(EDH, EDR, the papyri, I.Sicily, the other EpiDoc corpora), the record
cross-references a source states as the SAME text in another database
(I.Sicily → EDCS/EDR/EDH, IRT → EDH, eBL/Achemenet/Oracc → CDLI — an
explicit per-source list; ETCSL's cross-references to other compositions
are references and join nothing), CDLI P-numbers (an Oracc edition of
a tablet and CDLI's record are one tablet), Cameron numbers for Old
English (the DOE corpus's idno, ASPR's poem id with its Waldere pair mapped
onto the DOE numbering, a YCOE record naming one number; a YCOE file
bundling several texts and ASPR's per-piece Paris Psalter, Meters and psalm
fragments join nothing — part and whole, declared coarse), the Syriaca.org work
numbers the Digital Syriac Corpus carries ("syriaca:<n>": a document's
own work joins like any identifier; its nearest parent work — the series
it belongs to — takes it as an EXCERPT, joined without union through the
witness mechanism and titled by the parent title the documents carry;
the outer ladder rungs file nothing), the Jonas numbers of the Old
French Geste corpus (each TEI file's @corresp "jns<n>", key
`jonas:<n>`: the editions and manuscript transcriptions of one chanson de
geste are one work, titled by the poem name before the " — " of their
"<poem> — <witness>" titles), and the Mishnah's tractates
(Sefaria's per-version tractate documents by their urn's work segment,
`urn:nabu:sefaria:mishnah-berakhot:…` / `pirkei-avot`, and every Digital
Mishnah witness document by the same segment in its `mishnah_work` — key
`mishnah:<segment>`, language hbo by rule so the English versions file as
translations; the witnesses are editions cited `<chapter>.<mishnah>` like
Sefaria's, so `nabu align` lines them up), and the Tosefta's the same way (Sefaria's `tosefta-*` urns by
their segment — the Lieberman and the Vilna editions separate segments,
separately numbered — and the Digital Mishnah Tosefta witness by its
`tosefta_work`, named only where its numbering is Lieberman's — key
`tosefta:<segment>`, hbo by rule). Documents sharing an identifier
are one work, transitively; a work one document holds is not registered.
A CDLI tablet naming a Q-number composite is that composite's WITNESS: it
joins the composite's work without being unioned with it, so a school
tablet carrying two compositions never merges them. config/works.yml is the
small ruled-exception file: holders the data cannot place, each under a
work key with a role and the evidence read from the held record (the DCLP
papyri of the Iliad, the Arabic and Polish Iliads; the thirteen witnesses
of the Primary Chronicle's interlinear collation under "pvl", each an
edition because each cites the collation's own column.line, so `nabu
align pvl 0.1` lines them up); a declared urn the catalog lacks is
reported, never an error.

A declared COMMENTARY (role commentary in config/works.yml — Michael of
Ephesus on the Nicomachean Ethics) joins the commented work without union,
like a witness: it keeps its own work, where it is an edition, and holds
the commented work as its commentary.

Roles: declared > witness (a composite's tablet) > excerpt (GLAUx's split
documents, LASLA's one-book documents) > translation (a holding whose
language is not the work's — the CTS text group's, tlg/pta → grc,
phi/stoa → lat, else the commonest language outside the translation-only
sources) > edition. Census on the live catalog (read-only dry run,
2026-12-13): 141,511 works over 309,066 documents (316,097 holdings: 273,252
editions, 31,360 witnesses, 11,462 translations, 23 excerpts) — 2,266 CTS
works (2,033 held in more than one source; the Iliad 11 holdings with the
declared six), 387 Tohoku pairs, 18,854 Trismegistos-keyed texts, 4,677
CDLI composites, 115,313 record-keyed tablets and inscriptions; one work
carries two canonical CTS works (Athanasius' Contra gentes and De
incarnatione, joined through PTA's identifiers) and is counted in the
build line. CBETA's Taishō numbers have no second holder, so no CBETA work
registers — declared coarseness. Cost: one temp table of identifier rows
(SQL json_extract and GLOB over the declared sources, one pass over their
related lists), a grouped query for the identifiers two documents share, a
union, a keyed read of the linked documents and a wholesale rewrite; no
passage is read — 24 s and ~0.8 GB peak on the live catalog.

Three readers (`Query::Works`). `nabu align` falls back to the registry
when the curated hub cannot answer (`Query::WorkAlign`): REF "<work>
<citation>" names the work by any folded title or identifier its holdings
carry (or `--work KEY`), and every edition, translation and excerpt answers
— its passage cited exactly there (CTS line urns; GLAUx's first-token line,
Diorisis' "location": `Works::CITATION_PATHS`), else the passage whose
citation starts before it in the same parent with a later one after it
(an English prose card, a treebank sentence, labeled "1.1 ff."), else "not
attested". Witnesses cite their own lines and are not aligned; ranges are
refused for now. The MCP `nabu_align` shares the path. `search --by-work`
(plain text search) fetches five ranked hits per requested one and folds
them one per passage held, the first ranked hit standing for its group
with the others named under it. `nabu show`
prints a work line under a document or passage: the work, this document's
role, and the other holdings (capped, "… and N more"). The per-book New
Testament editions (SBLGNT, Nestle 1904, OpenGNT, the TAGNT) file under
tlg0031.tlgNNN by their shared book code (`WorkRegistry::NT_BOOKS`).

**Copies of one passage and the source before its quotations.**
`Query::PassageCopies` joins, transitively, three derived identities — the
registry's work and citation, the alignment hub's verse (`alignment_refs`),
and the same-sentence link (group key AND a shared `SentenceIdentity`
token) — into "the same passage held elsewhere". `parallels` (CLI and MCP)
folds the anchor's copies onto one "also held in" line and each hit's copies
under it; `search --by-work` / `nabu_search by_work` fold the same way.
`Query::Precedence` holds the one ordering rule, with its reasoning: a text
cannot quote what was written after it, so in `parallels` the hits composed
before the anchor lead, and in a search of two or more plain words —
quoted as a phrase or not, the quotes only binding the words — the
earliest-composed holder of the phrase leads (composition date — else
artifact, else silver — never an edition year; an undated document takes
its registry work's composition date, and a verse the alignment hub places
takes the earliest date of the library's copies of that verse, so the
undated Leningrad Genesis 1:1 dates by the Septuagint's). A work's own
date (the work-date lane) is the better claim than an author-era
composition span that overlaps it — MQDQ's era code for the Aeneid,
44 BCE – 37 CE, is not earlier than the poem's 29–19 BCE — so such a span
sorts after the earliest work date, while a span that ends before it
still leads (the older author the later work quotes); copies of one
passage take the work's date when any member carries it. Punctuation
inside the quotes is part of the phrase, and any fold of the query the
index read counts. The holders are not only the ranked page's: the page's
own match is read again as ids (at most `Precedence::HOLDER_CAP`), dated
by key, and the earliest holders are built as hits, so a work's line that
ranks below a page of its quotations (Aeneid 1.1, 44th for "arma virumque
cano") still leads. Within the earliest tier the work's own line goes
first — a registry edition, then a verse the hub places — then rank.
Both are read-time, query-layer only:
the batch parallels miner's code closure (`query/parallels.rb`, `search.rb`)
is untouched, so mined stamps stay valid.

## 11. The dictionary shelf — lexica as data (P11-4)

`nabu define μῆνις` prints the LSJ entry — gloss, sense tree as structured
plain text, and every citation the entry makes, resolved to in-catalog
passage urns where the cited work is here (`Il. 1.1 →
urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1` — one `nabu show` away).
Two dictionaries ship: LSJ (grc) and Lewis & Short (lat), both from
PerseusDL/lexica (CC BY-SA 4.0 → attribution class). This section records
the design decisions.

**Dictionaries ARE sources — with a declared content kind.** The lexica are
a registry source like any other (`lexica` in sources.yml): canonical data
under `canonical/lexica/`, fetched by GitFetch with the attic and the
mass-deletion breaker, reconciled/pinned/journaled through the same ledger
machinery, probed by health like every git source. What differs is only the
load shape, declared once on the adapter — `Adapter.content_kind`, default
`:passages`, overridden to `:dictionary` — and routed on in exactly two
places (SyncRunner#load, Rebuild#replay): dictionary sources load through
`Store::DictionaryLoader` instead of the passage Loader. A parallel
fetch/sync mechanism was rejected: it would duplicate retention, breakers,
run recording, pins and probes to avoid one routing conditional. The
adapter's parse returns `Nabu::DictionaryDocument` (one FILE's entries —
LSJ ships 27 letter-split files) — never passages, so dictionary entries
can never flood full-text search. The passage-shaped conformance suite
cannot apply; the lexica adapter test mirrors its checks for the dictionary
shape (manifest, round-trip, id uniqueness/stability, NFC).

**The secondary dictionary lane (P104-4).** `content_kind` is a closed
single-valued enum and stays the PRIMARY routing — but a passages source
whose canonical tree ALSO carries dictionary-shaped content (ORACC's
per-project `gloss-<lang>.json` glossaries, the pilot) declares
`Adapter.dictionary_lane` beside the other capability flags
(`reflex_bearing?`, `reference_edges?`, …). The lane is a
dictionary-shaped sub-adapter — an `Adapter` subclass implementing only
`#discover` (one `DocumentRef` per dictionary file) and `#parse`
(→ `DictionaryDocument`) — so `Store::DictionaryLoader#load_from` drives
it unchanged: attic rediscovery, per-file quarantine, the withdrawal
sweep, entry upsert semantics. SyncRunner and Rebuild both run it right
AFTER the primary load, inside the same run row (the run's counts are the
field-wise sum of both reports; the sync Outcome keeps them separate so
document- and entry-grained counts never blur), and the shared
conformance suite checks a lane-bearing adapter for BOTH shapes. Widening
`content_kind` to a set was rejected: every existing routing conditional
(index inertness, deviation rules, loader construction) reads a single
kind, and a second primary kind would fork all of them; the lane instead
adds one post-load step at the two existing routing points. Second lane
(P106-4): 84000's back-matter glossary entities — one shared xct-headed
shelf (`e84000-glossary`), discovery delegated to the primary adapter's
cone and duplicate-winner rule, filtered to gloss-bearing files. DCS's
lookup tables ride the same seam (`DcsLexiconLane`) as TWO shelves from
one lane — `dcs-lexicon` (dictionary.csv, keyed by the gold tokens'
LemmaIds) and `dcs-senses` (the WordNet-shaped sense bank, its relation
edges as id-keyed crossrefs within the shelf and its sense→lemma
attestation bridge as crossrefs INTO `dcs-lexicon`, resolved by the
loader's ordinary end-of-load pass).

**The dictionary-group census (P106, an owner-ruled generalization).**
Dictionary shelves group by LECT: `dictionary_stats` (migration 036) is
the precompiled one-row-per-dictionary census — shipped language code,
the lect node it resolves to through the nabu-lects ladder (per-source
overrides included; NULL = the registry defines no such node, the
censused-unresolved posture), live entry count. Derived wholesale in
both rebuild flavors and in `builders:refresh`, per source after any
dictionary-bearing sync. `define`'s header, the language card's
dictionary-group block (`Query::LanguageInfo#dictionary_group` — every
shelf at or under the code's node, prefix semantics), and the site
census fields (`dictionary_lects`, `dictionary_unresolved_codes`) all
read it instead of scanning entries (the desk-commands law), as do the
entry cells of `nabu status` and `nabu list`, the status totals line
and `nabu_status`'s per-source `entries` and `dictionary_entries` total
(a source whose dictionaries carry no row yet is counted live). Recorded
v1 limit: one language code per dictionary; mixed dictionaries group
under their primary.

**The shelf grain of lect staging (`Nabu::LectShelfDates`, migration
053).** The ladder above resolves at (shelf language, source) grain, so
one source holding shelves from several centuries cannot be staged by a
source-wide override (LEME's 1500–1699 and 1702–1755 English lexicons).
The `dictionary_date_bands:` rules in `config/lect_facet_rules.yml` name
a source set, the shelf codes a year may stage (opt-in — a dictionary's
year dates its compiler's own language, never the described language of
a Latin or Greek dictionary) and the entry annotation carrying the
shelf's own year. A covered shelf is staged by the DOCUMENT grain's law,
shared code (`LectDates#infer`): its code resolves to a bare anchor, its
year values (over live entries) hull into a closed interval, and that
interval sits inside exactly one attested banded stage. The census row
then carries the stage as `lect`, `lect_basis` `rule:date-band` and the
dating as `lect_note`; a covered shelf that cannot stage keeps the bare
node with the reason declared in `lect_note` (`bare: undated`, `bare:
outside bands — dated 1477..1477 (lexicon_year)`, a shared band-edge
year → `bare: spans bands`); uncovered shelves leave both stamp columns
NULL. A rule may opt in to the **parent-anchor fallback**
(`parent_anchor_fallback: true`, default off; shelf grain only — the
document grain never climbs): a shelf whose hull ends below its own
anchor's lowest band floor walks the registry's `parent:` edges to the
nearest ancestor whose band contains it (its attested banded stages, else
its anchor-level band), stopping bare at the first ancestor with no
attested band — so LEME's 1477–1499 English shelves stage `enm` and its
pre-1600 French ones `frm`, while nothing crosses a family node into
another language's ladder (`fro` → `roa` → `lat`). The note then reads
`dated 1480..1480 (lexicon_year) — parent-anchor fallback from fr`.
Compiled wherever `dictionary_stats` derives (both rebuild
flavors, `builders:refresh`, the post-sync refresh), never into the lect
journal — shelves are not documents. `nabu lect stage-dictionaries
[--source SLUG] [--dry-run]` prints the census and re-derives the
covered sources' rows on demand.

**Storage: catalog tables, by migration.** Entries are first-class
derived-from-canonical data with the same idempotency/revision/withdrawal
semantics as documents — upsert on (dictionary, entry_id), skip on equal
content sha, revise+bump on change, withdraw on full-load absence, journal
to provenance (new nullable `dictionary_entry_id`) and to the durable
ledger under urn `urn:nabu:dict:<slug>:<entry_id>`. That is
catalog-shaped, so migration 006 puts `dictionaries`, `dictionary_entries`
and `dictionary_citations` in catalog.sqlite3. NOT fulltext.sqlite3: that
file holds disposable derived-of-derived indexes (drop-and-rebuild, no
revision history); parking the primary copy of entry bodies there would
invert the layering. NOT a new db file: "one file per concern" cuts at
real concerns, and entries are the same concern as documents — a fourth
file would add connection plumbing through every CLI/MCP entry point for
no boundary. Rebuild-safety is free: `nabu rebuild` drops the catalog and
replays `canonical/lexica/` through the same loader (pinned by test:
byte-identical entries and citations across two rebuilds).

**Betacode at the boundary.** LSJ's Greek — keys, orths, quotes — is TLG
betacode ("mh=nis"); Lewis & Short's Unicode variant (eng2) is ingested and
its betacode twin (eng1) skipped. `Nabu::Betacode` (table-driven, no gem)
decodes at the adapter boundary like every other text normalization:
canonical mark ordering, NFC output, positional sigma. Headwords key the
shelf FOLDED — `headword_folded = Normalize.search_form(decoded key,
dictionary language)`, hyphens and homograph digits stripped — the same
both-sides contract as lemma search (conventions §9), which is exactly what
lets a treebank lemma hit carry its dictionary gloss (`search --lemma
officium` shows "a service" — Query::Define#glosses, one batched lookup,
dictionary language must match the lemma's).

**Citation resolution — query time, best effort, honest misses.** The 2014
upstream revision put CTS urns in `bibl/@n`; the parser keeps each verbatim
(`urn_raw`) and derives the resolution keys: a work-level prefix
(`urn:cts:greekLit:tlg0012.tlg001` — upstream EDITION tokens are dropped,
because LSJ cites perseus-grc1 while the catalog holds grc2) and a
dot-joined citation ("1.1"). Resolution happens at QUERY time, never at
load: works sync after dictionaries and vice versa, rebuilds re-mint ids,
and nothing stale may be stored (the §10 stance again). A citation resolves
iff an in-catalog edition of the work has that passage urn — original
language preferred over translations, then urn order for determinism; a
3+-part citation that matches nothing retries once as (first, last), the
classical chapter/section double citation ("Cic. Off. 1, 2, 4" is book 1,
chapter 2, CONTINUOUS section 4, while Perseus editions cite book.section —
the fallback lands on the exact quoted passage, verified against the real
text; a genuinely 3-level edition always wins with the exact form first).
Everything else — URN-less bibls (inscriptions, AP), non-CTS values
("Dig. 33.6.9"), malformed upstream urns (`…:Orat::2:27:120`), works not
ingested — stays as display text with a nil resolution: a lexicon's
citations are best-effort by upstream reality, and the miss-rate is honest,
never fuzzed.

**Senses (migration 071).** The lexicon-tei family reads each entry's
`<sense>` elements — LSJ and Lewis & Short write them as flat siblings
carrying `@level`, the path ("VI.a") rebuilt from the levels — into
`dictionary_senses` (numeral, path, level, opening words), and each
citation records the sense it stands in (`dictionary_citations.sense_seq`).
Both are entry content (appended to the content hash only when present, so
every sense-less shelf keeps its stored sha) and re-mint on rebuild.
`define`, the assistant's define tool and the Dictionary page read the
held citations sense by sense through one selection
(`Query::Define.held_senses`): the attestations of one sense of a word,
resolved by the same query-time resolution. `define --senses`, the define
tool's `attest` and an entry opened by its urn (`nabu_show`, what the
Dictionary page draws) carry the fuller report, `Query::SenseAttestations`:
per sense the citations it makes, how many resolve, the earliest resolved
passage by the midpoint of its document's primary date (an edition's print
year never orders), the first passages oldest first with a snippet, and the
entry's coverage with each miss classed at resolution time
(`CitationView#miss`: work not held, reference not parsed, passage not in
the held edition). It reads only the resolved passages' documents, their
dates and the shown passages' text, for all the entries of one answer at
once — nothing is stored: resolution stays at query time, so no table was
added. A `cts_work` may also be an in-catalog DOCUMENT urn
(`urn:nabu:…` — P17-4, MW→GRETIL: a bare "Mn." or an "ib." inheriting a
held work cites at document grain; Manu and Pāṇini themselves resolve at
verse/sūtra grain since their GRETIL re-split, the sigla and crosswalk
data-driven from `config/mw_sigla.yml`), where the held document is
itself the resolution when the citation is nil — and, since P34-4, also
when a passage-grain probe MISSES on a held document: TLS attestations cite Kanripo texts by
`<juan>:<page>` (the mandoku passage key), and the held edition's
pagination only sometimes agrees with TLS's, so the page probe hits where
it honestly can and falls back to the text — never to nothing — while
unheld texts keep nil. The TLS attestation crosswalk (P34-4) is the
volume case of this machinery: one `dictionary_citations` row per
distinct (sense uuid, seg id) pair in tls-data's notes/doc + notes/swl
(~190K attestations; sense uuids join the tls-words bodies, KR-shaped
text ids claim `urn:nabu:kanripo:<KR-id>`, TLS-side/Taishō ids mint
display-only rows), re-derived at every parse from canonical — resolution
coverage grows as kanripo sync waves land, with zero stored state. The
CLI caps the resolved-citation print (first 12, `--long` expands); MCP
was already capped.

**Print citations → held reference scans (the define → scan bridges).**
Some shelves cite a PRINT dictionary by page: the BDB outline its 1906
page (`BDB p. 135`), the AED the Wörterbuch by volume, page and line
(`Wb 1, 2.8`). Those rows carry no `cts_work` and never resolve above;
instead `Query::ScanAnchors` reads `config/scan_anchors.yml` — per cited
work a siglum pattern over the citation label (named captures `page`,
optional `line`, and `volume` for multi-volume works), the shelf item
(the local-library document urn of the scan, §16) per volume, and a
`leaf_offset` calibration: printed page N sits on PDF page N + k, the
library adapter's `<item>:p<N+k>` passage. Volumes route by the cited
volume string; two volumes bound in one PDF share an item with their own
offsets. A `breaks` list (`from_page` → offset) shifts the offset
mid-volume (bound-in inserts, rescanned runs). A column-numbered work
(`unit: column` — Holder's `AcS II: 1779`, two printed columns per page,
mined from lexlep-words' commentary prose) captures `column` instead:
printed column C sits on leaf ceil(C/2) + k, its breaks keyed
`from_column`. Resolution is query-time and read-only (one memoized document
probe per item, one passage probe per citation — the desk law), stores
nothing, and degrades by status rather than error: anchored (the page
passage), held (document + leaf — a scan without a text layer),
uncalibrated (offset still null), out_of_range, not_held (configured but
not ingested), unconfigured (no item for the work or volume yet). A label
no pattern claims stays plain text. `define` and the `show` card of a
dictionary urn print a "reference scans" block; `nabu_define`/`nabu_show`
add a present-only `scan` object to the citation. Filling a row after an
ingest — the item urn, then the offset read off one known page — is a
one-line config edit; the next lookup shows it.

**Query surface: `nabu define` + MCP `nabu_define`.** The CLI prints
entries whole (the λόγος entry is ~300 KB of text — the CLI is the
unbounded surface) with the license label on every entry header and
resolved citations listed for the `nabu show` handoff. `nabu_define` is the
sixth MCP tool, same contract as the rest: license fields on every entry,
bounded body (6 000 chars, honest truncation note pointing at the CLI),
bounded citations (resolved first), research_private/restricted shelves
withheld unless `include_restricted`, and graceful states (no catalog / no
shelf yet → "run nabu sync lexica").

**The presentation order is declared data (`config/define_ranking.yml`,
`Query::DefineRanking`).** Both surfaces rank EVERY matching entry before
any cap cuts: dictionaries by the per-language declared order (the
standard dictionary first — LSJ, Lewis & Short, Bosworth-Toller, MW…),
a dictionary holding only proper names after the rest, then best
spelling match; within one dictionary, common nouns before names
(markers per dictionary: Wiktionary's `:name` entry ids, Bailly's
capitalised gloss, LSJ/L&S capitalised headwords), exact case and
accent before folded matches, on reconstruction shelves the homograph
with more recorded descendants first, then load order. Every line of
the file carries its reason; an unimplemented key is a load error.
Supplement entries (Toller's "Add:" / "Dele" articles) join the main
entry of the same headword and never supply the short gloss — which
also fixes the lemma-search gloss (`Query::Define#glosses` picks the
ranked main entry). The CLI prints an overview first (one line per
dictionary: headword, short gloss, entry count) and caps each
dictionary's homographs (`homograph_cap`, lifted by `--long` or
`--dictionary`); `nabu_define` serves the same `overview`, `total`, the
`name` flag and `supplements`, and takes `dictionary`.

**Dictionary names are what readers type (`Query::ShelfNames`,
`config/dictionary_aliases.yml`).** A dictionary is addressed in its urns
by its dictionary slug (`lsj`) while the shelf holding it has a source
slug (`lexica`). `nabu list NAME`, `define --dictionary NAME` and
`nabu_define`'s `dictionary` resolve a name as a source slug, then a
dictionary slug, then either up to case, accents and punctuation (LSJ,
Lewis & Short), then a declared alias whose target is held (L&S,
Monier-Williams — one reasoned line each; an alias never shadows a real
slug). `list` answers a dictionary name from its source, narrowed to that
dictionary, under a header naming both. An unknown name — here and on
every `--source` filter (`Query::SourceScope`) — is answered with its
three nearest real names, never the library's whole list.

**How a third dictionary plugs in — done (P12-3, Bosworth-Toller).** The
schema is deliberately language-agnostic (dictionaries.language is a
column, entries fold by it), and the plug-in went exactly as designed:
Bosworth-Toller (Old English; .docs/surveys/oe-survey.md — gitignored
planning material: official CC BY 4.0 LINDAT
dump, CSV `id;headword;body` with project-XML bodies) is its own registry
source with a small CSV adapter (`BosworthToller` + the `bosworth-csv`
parser family — the first non-TEI dictionary) — same `content_kind
:dictionary`, same DictionaryDocument/Entry model, dictionary slug
`bosworth-toller`, language `ang`, betacode off — and `define`/glosses
worked unchanged (the only edits outside the adapter were widening the
CLI/MCP `lang` gates to `ang` and the conventions §9 ang fold: æ→ae,
þ/ð→th, so `define aethele` reaches æðele from an ASCII keyboard). Entry
ids are the dump's CSV ids (`urn:nabu:dict:bosworth-toller:940` ↔
`bosworthtoller.com/940`). Its bodies cite OE works by short title without
urns; since P123-1 every reference unit of a `<references>` block mints a
verbatim citation row, and the curated `BosworthAsprRefs` crosswalk
resolves the Grein/Thorpe sigla whose numbering a quotation-validated
census proved to match the held ASPR edition (passage grain inside the
validated line range, the poem document beyond it; the Paris Psalter at
psalm-document grain — ASPR numbers metrical lines, not verses).
Everything else (Riddles, Thorpe's page editions, prose) carries verbatim
with no `cts_work`; the resolution layer needed nothing new. Fetch is
the ASPR FileFetch path (one ~84 MB CSV, DSpace bitstream `/content` URL).
A second dictionary from the SAME repo (Middle Liddell lives beside LSJ
upstream) is one entry in the lexica adapter's DICTIONARIES map.

**The fourth occupant brought the third format (P13-10, Wiktionary-OCS).**
kaikki.org's wiktextract JSONL (one JSON object per line, one record per
word × POS × etymology; dual "CC-BY-SA and GFDL" → attribution) plugs in
as `WiktionaryCu` + the `wiktionary-jsonl` parser family: slug
`wiktionary-cu`, language `chu`, FileFetch single-file path (~44 MB), same
Entry model, `define`/glosses again unchanged (only the CLI/MCP `lang`
gates widened to `chu`; the fold is the generic rule — no §9 entry needed,
Cyrillic combining marks are `\p{Mn}`). Two format-specific decisions:
kaikki records carry NO stable upstream id, so entry ids are minted
`<word>:<pos>[:<etymology_number>]` with a positional `:n` suffix for the
handful of residual collisions (stable while upstream file order is; a
reorder is an ordinary revision); and `etymology_text` is deliberately
KEPT at the head of every entry body — those Proto-Slavic/PIE chains are
the seed data for a future reconstruction/etymology shelf (see the
improvements register). Citations start empty (Wiktionary quotations are
unanchored — the B-T precedent).

**The wiktionary family's fetch route: one shared download, split by
language.** kaikki labels the per-language JSONL files the family first
read "DEPRECATED, will be removed in the near future" and points to its
raw extraction (one JSONL of every language, ~3 GB gzipped, ~27 GB
plain, refreshed about weekly), to be filtered by `lang_code`. The
`wiktextract` row (`kind: module`, zero catalog rows) downloads that file
resumably (a `.part` file and Range/If-Range against the ETag) and cuts
`canonical/wiktextract/split/<lang_code>.jsonl` for every code the
family reads in ONE streaming pass (gzip decoded on the fly, a regex
prefilter, the top-level `lang_code` decides; lines byte-verbatim in dump
order; byte progress on the compressed stream). Every `wiktionary-*` row
`requires: [wiktextract]`; its fetch makes no request: it hard-links its
language's split into its own canonical dir under the file name it always
read (a copy across file systems) and writes a pin beside it (the dump's
url and Last-Modified for the remote probe, the file's sha256). A code the
split lacks is cut on demand; a new dump re-cuts every code in one pass;
one pass at a time (an flock). The split carries the same records in the
same order as the per-language files (ranged samples, 2026-12-12), so the
positional collision suffixes — and with them every entry URN — survive
the switch; only the post-processing's regrouped relation lists differ,
which surface as ordinary revisions.

**The Sefaria lexicons: one dump, five shelves (the `sefaria-lexicon`
family).** Sefaria serves its lexicons in bulk only inside its public
MongoDB dump (`dump_small.tar.gz`, ~2.7 GB, re-cut daily; the API gives
one entry per request, the Sefaria-Export bucket none). The
`sefaria-lexicons` row (`kind: module`, zero catalog rows;
`Nabu::SefariaLexiconFetch`) downloads it once, extracts the two lexicon
members — `lexicon_entry.bson`, every entry of every lexicon (~197 MB),
and `lexicon.bson`, the lexicon records — and keeps them verbatim in
`canonical/sefaria-lexicons/` with a pin (Last-Modified, content sha256,
entry count per lexicon); an unchanged content sha leaves the tree alone,
and a lexicon falling under half its held count aborts the fetch
(`--force` accepts). The BSON is read by a small stdlib decoder
(`Nabu::BsonReader`). Each shelf — `bdb-full`, `bdb-aramaic`, `jastrow`,
`klein`, `sefer-hashorashim`, one Sefaria lexicon each, source slug =
dictionary slug — `requires: [sefaria-lexicons]`; its fetch is offline
(it refuses, naming `bin/nabu sync sefaria-lexicons`, until the module
holds its lexicon, and otherwise writes a pin of the module's content sha
into its own dir so its canonical identity follows the module), and its
discover/parse stream the module's file, keeping its own lexicon's
documents (Sefaria's `rid` is the entry id). `SefariaLexiconParser`
renders the sense tree as body lines; every `<a data-ref>` is a Sefaria
ref: a ref into a sibling lexicon is a crossref (headword-keyed,
`to_dictionary` naming the sibling shelf), a Tanakh ref a citation onto
the held Masoretic text (`urn:nabu:oshb:<book>` + chapter.verse, the
`SefariaLinks` book map), and every other ref (Talmud, Mishnah, Targum,
Midrash) a citation row with no work key — those texts are held per
version on the sefaria shelves, so a version is never guessed at parse
time. BDB's Strong numbers point id-keyed at the OSHB Strong's shelf
(`hebrew-lexicon`). Display text follows the hbo/arc law (verbatim for
those languages, NFC otherwise); Jastrow's "ch." entries are arc on a
heb shelf, recorded as the entry's `language` annotation.

**Entry↔entry cross-references (P123-1, migration 039).** Citations point
OUT of the shelf at corpus passages; `dictionary_crossrefs` holds the
pointers an entry makes to ANOTHER headword of the SAME dictionary — only
where upstream marks them up (LSJ `<xr><lbl/><ref/></xr>`, JMdict
`<xref>`/`<ant>`, the kaikki `synonyms`/`antonyms`/`related` lists of the
wiktionary-recon extracts; prose "cf." mentions are not mined). The parser
mints a `DictionaryCrossref` (kind, verbatim label, target, folded target);
the rows are entry content (part of the content hash, appended only when
present, so pointer-less entries keep their stored shas) and are replaced
wholesale on revision. Resolution is the loader's job, not the parser's:
after every load of a source a pass sets `to_entry_id` to the ONE live
entry of the same dictionary whose `headword_folded` equals the target's
fold (self excluded) — zero or several candidates leave it NULL, so an
ambiguous homograph pointer is never guessed, and a target loaded from a
later letter file still resolves. `define` (CLI and MCP) renders a resolved
pointer with its target urn and an unresolved one as its verbatim text,
never a dead link. The Wiktionary Chinese extract opts out: its `synonyms`
are dialectal-synonym tables (1.7M rows), a thesaurus rather than pointers.

**Id-keyed pointers (P124-3, migration 040).** Some dictionaries point by
upstream entry id, not headword — the AED's `<xr type="root"><ref
target="tla866216"/></xr>` carries no surface form at all. Such a pointer
sets `target_id`; the resolution pass then matches it against the target
entry's `entry_id` (unique per dictionary) instead of a folded headword,
and `target_folded` stays NULL. The field enters the content hash only
when set, so headword-keyed rows keep their shas.

Monier-Williams (P124-3) marks its pointers only as prose abbreviations,
so just the two mechanically-safe shapes are mined: `<ab>cf.</ab>`
whitespace-adjacent to an `<s>`, and `<ab>q.v.</ab>` right after an `<s>`
(past at most a comma or an opening bracket) — kinds `cf.` / `q.v.`,
headword-keyed. Looser prose ("cf. also …", "cf. √ …", a q.v. after a
proper name) stays unextracted; the census sits in the parser. Two
structural, id-keyed families ride beside them (`Adapters::MwEntryLinks`,
a second pass once every record id is known): Cologne's phw ties between
a parenthetically printed headword and its parent entry (kinds
`contains` / `partOf`, both ways), and root families — member → root
pointers (kind `root`) for the H2 derivatives MW prints under an H1 root
and for prefixed verbs, matched among root entries only (the √ mark's
homonym number disambiguates; an unmatched one stays display-only).

**Cross-dictionary pointers (P124-3, migration 041).** `to_dictionary`
names the target dictionary's slug when a pointer leaves its own
dictionary (NULL = same dictionary). The OSHB LexicalIndex `<xref>` gives
each Strong entry its BDB and TWOT ids: BDB is held (the `bdb` shelf of
the same source, entry ids = BDB ids), so those pointers resolve there by
`target_id`; TWOT is not held, so its pointers keep `to_dictionary: twot`
and stay unresolved (rendered verbatim) — they would resolve the day a
`twot` dictionary is loaded and the pointing source re-loads. The xref's
strong/aug ids are the entry's own identity and mint nothing.

Further id-keyed sets (P124-3): Unihan `kSemanticVariant` items (the
codepoint is the entry id; kind `kSemanticVariant`, source tags verbatim
in the label); Dillmann's `<ref type="external"
target="…/Dillmann/lemma/<id>">` links (kind `see`) — its `ref
target="#c…"` elements name no entry (dangling sigla) and are not mined.
The CCL's `<xr type="cf|syn|ant"><ref target="#<headword>">` pointers are
headword-keyed (folded through the shelf's own fold); its homograph grain
leaves most of them verbatim. TLS concept pointer lists (hypernymy,
taxonymy, see, antonymy, mereonymy) are id-keyed by concept uuid; the
tree's many other `ref target="#uuid…"` elements name bibliography
records, not entries, and are not mined.

**The Quranic root link (token root → Lane).** The Quranic Arabic Corpus
stores each stem token's ROOT in Buckwalter ASCII (`rHm`), Corpus
Coranicum each word's root in DMG Latin (`rḥm`), and Lane's Lexicon files
its entries under Arabic-script root headings (`رحم`, some vocalized,
geminates as `ربّ` or `رب`). The seam is the dictionary-entry facet
surface, no new store: Lane's `root` heading is an entry facet, and its
facet_map rule is KEYED (`{facet: root, keys: arabic-root}`), so
`Store::EntryFacetBuilder` mints `Nabu::ArabicRoots`' comparison keys
beside it as the `root_key` / `root_loose_key` facets — derived in every
builder pass, rebuild-safe. `ArabicRoots` holds the one-to-one Buckwalter
and DMG letter tables (an unmapped character is a clean miss, never a
guessed letter) and the key's named rules, applied identically to both
sides: (1) vowel signs stripped, hamza seats and alif folded to one
hamza, alif maqsura to ya; (2) shadda expanded and a doubled final radical
collapsed — together the STRICT key; (3) weak radicals w/y/hamza
interchanged and (4) a reduplicated C1C2C1C2 collapsed to C1C2 (Lane files
زلزل under زل) — the LOOSE key, a fallback tier tried only on a strict
miss, because it over-merges (قول/قيل). A Lane heading listing several
unvocalized roots keys each. `Query::RootLink` folds a token's root the
same way and probes the key rows by their (facet, value) index and the
pairs by value_id (the desk law: precompiled rows only), naming the tier
that answered; per-source token schemes are its `TOKEN_SCHEMES` registry.
Surfaces: `nabu define --root ROOT [--scheme]` (and `nabu_define` `root`),
`nabu show URN --roots` (each stored token's root → Lane heading, count,
first entry urn). Live census at build time (2026-11-27): QAC 1,621 of
1,642 distinct roots join (1,579 strict + 42 loose), 99.69% of 49,968
root-bearing tokens; Corpus Coranicum 1,636 of 1,697 (1,580 + 56), 99.03%
of 46,079 — its residue is mostly upstream non-root analyses (pronoun
"roots", vowel-bearing forms) and roots the digitized Lane lacks.

**Lookup by meaning.** `nabu define --meaning WORD --lang L` runs the shelf
in reverse: the headwords of L whose definition carries WORD ("which
Akkadian words mean king" → šarru, malku). `Query::MeaningLookup` reads
two catalog columns per entry — the stored short `gloss` and the HEAD of
the `body` (its first six lines, each cut at 240 characters: the leading
senses, never an article's citation run) — and ranks each entry into one
of three tiers: DEFINED (the gloss's first sense, or the body's first
numbered sense line, IS the word, articles dropped), SENSE (one whole
sense of either; a verb's "to anger" lands here) and MENTION (the word
inside a sense). Matching is whole-word over the generic fold
(`Normalize.search_form` with no language — the defining language is a
metalanguage); entries group by folded headword across dictionaries (and,
without `--lang`, by base language too — two languages' homographs never
share a line; each line names its language).

The candidates come from the MEANING LANE when it is built
(`Store::MeaningIndex`, `dictionary_meanings` in fulltext.sqlite3): one
contentless FTS5 row per live entry, rowid = the catalog entry id, over
the same gloss and leading lines folded the same way (the lane owns the
extraction constants; the reader judges exactly what was indexed), with
the dictionary language and the source as sentinel-token columns. The
reader MATCHes the folded word as a phrase (narrowed to `--lang`'s
languages inside the MATCH), fetches the candidates back from the catalog
by id, and ranks them as above — so `--lang` is optional and the whole
library is one lookup. A word in more than `CANDIDATE_CAP` (35,000)
entries is refused as too common to rank inside the reader budget
("of" alone sits in 245,000 Sanskrit entries), never half-answered.
Measured 2026-12-21 against the live catalog with the whole lane built in
a scratch file (7,191,137 entries of 1,107 dictionaries from 178 sources,
680 MB, 11 minutes on a shared machine): the index read is milliseconds
("of", 1.58 million hits, 0.4 s to read — never judged); the catalog
fetch by id is a tenth of the rest; tier judgement dominates (the generic
fold of each carrying line — ASCII text skips the Unicode
normalizations). In-process, warm to cold: san "king" (6,411 candidates)
0.2–0.5 s, down from 2.6 s for the shelf scan; across every language
"king" (23,199 candidates, 523 dictionaries matched) 0.65–1.9 s, "water"
(31,046) 0.8–2.1 s, "go" (34,503) 1.6–1.9 s; "man" (66,353) is refused.
The cap sits where a cold read still meets the 3-second reader budget
with the CLI's start-up.
The lane covers every dictionary shelf, the ORACC glossaries included —
their guide words are the entries' glosses, their senses the leading
lines; the guide words ORACC sets on corpus TOKENS are another grain (the
token-gloss lane's, `search --gloss`) and are not in this lane.

Lifecycle, the token-gloss lane's contract: the reference rebuild derives
it whole (stage `meaning`, one transaction per source with its
`dictionary_meanings_scope` row); a sync of a dictionary-bearing source
re-derives that source's slice when the lane exists (whole-slice grain,
cost class SOURCE); an incremental rebuild over an index stamped before
the lane builds it standalone through `reconcile_stages!`, as does `rake
index:meaning`; `index doctor` prints the lane's scope and names any
dictionary source outside it.

Without the lane (a library indexed before it arrived) the lookup falls
back to the QUERY-TIME scan: scoped to one language's dictionaries (its
alias codes and its `-x-` stage tags — akk reaches the ORACC stage
glossaries), pre-filtered by an SQL LIKE on gloss and body head, bounded
by that shelf (under 0.2 s for akk's 207 glossaries, 2.6 s in-process for
san's 970k entries and "king"); without `--lang` it refuses in one line
naming the index build — never a scan of every shelf. The coverage line
names every dictionary searched and how many matched — a dictionary
defining in French or German honestly misses an English word — and, on an
index read, any in-scope dictionary whose source the lane does not hold.
`search --gloss WORD --lang L` closes with the same lookup's leading
headwords; without `--lang` it closes with the leading headwords of every
language, read through the lane on a BOUNDED path — the 2,000
best-ranked candidates (FTS5 bm25, so a short senses text that is the
word comes first), never refused as too common, and said to be a sample
when more entries carry the word (the full read of "king", 23,408
candidates, cost 1.4–1.85 s on the search; the bounded one adds about
0.1–0.2 s warm, 2026-12-23). Without the lane it prints the pointer to
`define --meaning`. The MCP twin is `nabu_define` `meaning` (headwords, not entry
bodies; restricted sources' dictionaries out of scope unless
`include_restricted`).

## 12. The reconstruction shelf — the comparativist's crosswalk (P14-1)

`nabu etym богъ --lang chu` walks from an attested lemma to its
reconstructed ancestors and out to the cognates: богъ (725 gold passages)
→ Proto-Slavic \*bogъ (gloss, senses, the Iranian-loan discussion) → PIE
\*bʰeh₂g- with ITS reflexes (grc ἔφᾰγον…), each cognate carrying the
count of gold-lemma passages attesting it in THIS catalog. The data is
English Wiktionary's reconstruction pseudo-languages via kaikki.org's
wiktextract extracts (same dual "CC-BY-SA and GFDL" grant as
wiktionary-cu → attribution): Proto-Slavic (`sla-pro`, ~5,195 words),
Proto-Indo-European (`ine-pro`, ~1,781), Proto-Germanic (`gem-pro`,
~5,552). This section records the design decisions.

**Reconstructions ARE dictionary entries — one source, three
dictionaries.** The records are byte-for-byte the OCS record shape (the
`wiktionary-jsonl` family parses them unchanged), so the shelf reuses
everything §11 built: `WiktionaryRecon` is ONE registry source
(`wiktionary-recon`, `content_kind :dictionary`) shipping three
dictionaries (`wiktionary-sla-pro` / `wiktionary-ine-pro` /
`wiktionary-gem-pro`), urns `urn:nabu:dict:wiktionary-sla-pro:<entry_id>`,
same entry-id recipe, same revision/withdraw semantics. Fetch is three
FileFetch single-file syncs — each extract in ITS OWN subdir (FileFetch is
one-file-per-dir by design), attics under the shared top-level
`<workdir>/.attic/<subdir>/`, the UD two-phase choreography (all prepare,
the breaker sees the whole set, all complete), three probe targets. The
upstream `word` field carries NO asterisk; display puts it back (a
headword whose dictionary language ends `-pro` prints starred), and
`define *bogъ` strips a leading asterisk and scopes to the reconstruction
shelves — the comparativist's notation IS the query convention. The
scope also takes the comparative sets a lexibank shelf heads with a
reconstruction (the ACD files Proto-Austronesian *maCa bare under `map`,
its level on the body's `reconstruction:` line), and a starred lookup
under a proto `--lang` (`map-pro`) reaches its family's sets.

**Language codes: Wiktionary's, verbatim.** `sla-pro`/`ine-pro`/`gem-pro`
are not ISO 639-3 — they are Wiktionary's etymology-language codes, and
the registry adopts them unchanged because the whole crosswalk speaks
them (inventing our own would break the join with every descendants
node). They pass the existing shape-only tag validation (conventions §4)
with zero code changes; folding is the generic rule (ě/ř lose their
hačeks under the Mn strip, jers stay — `*cěsařь` folds `cesarь`; the PIE
laryngeal subscripts survive, an accepted typability gap since `etym`
enters from an attested, typeable lemma).

**The crosswalk: `dictionary_reflexes` (migration 007), stored edges,
query-time resolution.** ~89% of reconstruction records carry a
`descendants` tree; its WORDED nodes flatten depth-first into
`DictionaryReflex` values (the citation pattern exactly: parser mints,
loader persists, revision replaces wholesale, reflexes are part of the
content sha). Each row keeps the upstream `lang_code` VERBATIM plus a
catalog-side `language` (the parser's map where codes differ — cu→chu,
la→lat, sa→san — identity for shape-valid codes, NULL for the lone
malformed "ML." in the wild: display-only, never a join candidate), the
reflex `word` and its `roman`, and their conventions-§9 folds (leading
asterisk stripped — proto-to-proto edges arrive as "*bogъ"). Resolution
happens at QUERY time only, against whatever `passage_lemmas` currently
holds — the §10/§11 no-stale-links stance; a rebuild or reindex changes
nothing here. The `roman` fold is load-bearing: the catalog's got/san/xcl
gold lemmas are romanized, so Gothic 𐌲𐌿𐌸 counts via "guþ" (measured in
the P14-1 scout: roman rescues got from 0% to 59% reflex-level).
ContentHash appends reflexes ONLY when non-empty, so every reflex-less
entry on every pre-P14-1 shelf keeps its stored sha (pinned by test) —
no revision storm. The wiktionary-cu records also carry descendants;
their backfill is a deliberately deferred decision (improvements
register), so the parser's `reflexes:` option defaults off.

**Query surface: two directions of one table.** `define *bogъ` (and
`--lang sla-pro|ine-pro|gem-pro`) reads the shelf as entries — body plus
the reflex list, attested-in-catalog cognates first with counts.
`Query::Etym` (`nabu etym`, MCP `nabu_etym`) walks the reverse edge:
folded query → reflex match → proto entries (each with MatchedVia, the
reflex that let it in), then ONE proto-to-proto hop up (reflex rows of
OTHER `-pro` dictionaries naming this entry's language + folded headword)
with the ancestors' own cognates — bounded by design, a report not a
graph crawl. Counts come from `passage_lemmas` grouped per language
(ReflexViews, shared by both surfaces); nil is an honest absence, never a
zero claim. The MCP tool is the seventh, same contract as the rest:
license fields on every entry, cognate lists bounded attested-first with
honest totals, research_private/restricted withheld unless
`include_restricted`, graceful pre-007 degradation ("run nabu sync
wiktionary-recon").

**Addendum (P15-3): cognates-in-parallel — the crosswalk × the hub.**
`nabu cognates <work-or-ref> [--langs got,chu]` (MCP `nabu_cognates`, the
ninth tool) answers the question the crosswalk and the alignment hub (§10)
can only answer together: verses where witnesses in ≥2 languages use
reflexes of the SAME reconstruction root — got salt ~ chu соль under PIE
*sḗh₂l at LUKE 14.34, found blind; the Gothic × OCS NT yields ~300 verses /
30 roots in under a second (design doc `intertext-design.md` §6). The join
is staged through `reflex_roots(language, lemma_folded, root_urn)` — a
derived closure table built by `Store::ReflexRootsIndexer` from
`Indexer.rebuild!` (and, since P26-5, from a sync's incremental
`refresh_source!` whenever the synced source's lemma rows or reflex edges
changed — a lemma-less source's sync skips it),
living in fulltext.sqlite3 beside `passage_lemmas` (~50k rows / ~4 MB /
~4 s live). The closure is the etym walk, precomputed and bounded the same
way: direct reflex edges (word AND roman folds — the script bridge) plus
ONE proto-to-proto ascent hop with the same-language exclusion (intra-PIE
derivational edges are sub-tree structure, not ancestry); rows are scoped
to gold languages, since only they can ever join `passage_lemmas`. Design
decisions from the fable closure review (2026-07-12, backlog P15-3): roots
are stored as URNs, never row ids (ids re-mint on shelf reload; the query
resolves urns against the live catalog with the withdrawn filter, so stale
roots vanish rather than serve); the meet SHELF is displayed on every hit
(descendant trees include unflagged borrowings — hlaifs ~ хлѣбъ meets at
gem-pro, and saying "gem-pro" is the minimum honesty until a `borrowed`
flag lands on the crosswalk); common-word suppression is per-language
relative (df ≥ max(50, 10% of the language's gold passages) — an absolute
threshold is percentile-incoherent across gold corpora spanning 125 to
113k passages, and frequency cannot separate богъ from нъ at all, said
plainly in the help; the df is read from the precompiled
`lemma_frequencies` table, one point lookup per lemma, never counted over
the postings — a verse's function words carry half a million posting
rows). Recall is bounded by Wiktionary coverage (~34% got /
~21% chu gold lemma types reach any proto entry): absence of a hit is
absence of evidence.

**Addendum (P16-5): the attested-OCS descendants feed the crosswalk too.**
The wiktionary-cu records carry the same `descendants` trees the recon
extracts do; the P14-1 deferral is closed — the cu adapter now parses them
(`reflexes: true`), so attested-OCS entries mint `dictionary_reflexes`
edges through the identical parser → DictionaryLoader → ReflexRootsIndexer
choke points (census over the live extract, 2026-07-13: 589 of 4,615
entries carry worded descendants → 2,210 edges, ~244 of them gold-joinable,
mostly orv and sl). The walk semantics stay bounded: a cu-owned edge is
direct-only (chu is not `-pro`, so the closure takes no ascent hop from
it — the OCS → Proto-Slavic step remains Etym's live one-hop ascent), and
etym renders attested entries WITHOUT the reconstruction asterisk, which
only the `-pro` shelves earn. Reflexes ride the entry content sha, so the
backfill lands in the live db at the next owner-fired
`bin/nabu sync wiktionary-cu --parse-only` (re-mints the shelf's
revisions — expected, journaled).

**Addendum (P17-3): four more shelves, the multi-hop closure, and the
`borrowed` flag.** The survey (`.docs/surveys/recon2-survey.md`) landed all four
served on-axis kaikki extracts as EXTRACTS rows on the SAME
`wiktionary-recon` source (registry untouched): Proto-Balto-Slavic
(`ine-bsl-pro`, 491 records — near-zero direct gold value, stated
plainly; it earns its place as the STRUCTURAL chain link, 88.4% of its
sla-pro descendant nodes fold-join the sla-pro shelf), Proto-West
Germanic (`gmw-pro`, 5,551 — the OE axis's proto desk and the second
intermediate shelf), Proto-Italic (`itc-pro`, 745 — best record-level
join, 76.9%), Proto-Indo-Iranian (`iir-pro`, 799 — largest new-key
contributor, san via roman). ~60 MB across the four owner-fired GETs,
+7,586 entries (13,053 → 20,639). Folding gains ˢ→s, ᶻ→z, ˀ→(dropped)
on the shared proto rule, keys `itc`/`iir` added (`gmw` measured clean —
no key; conventions §9). Two structural consequences:

- **The closure's one-hop bound died with PBS** — it was argued from "no
  intermediate shelf exists", and `ine-bsl-pro`/`gmw-pro` ARE that shelf.
  `Store::ReflexRootsIndexer` now runs a shelf-visited worklist walk:
  from each direct target, breadth-first rounds over "entries of an
  UNVISITED shelf whose reflexes name (shelf, headword_folded)", each
  dictionary language enterable once per walk (the same-language
  exclusion generalized). Termination is structural (every non-final
  round visits a new shelf ⇒ ≤ shelves−1 rounds; a malformed
  proto-to-proto cycle's return edge re-enters a visited shelf and dies),
  determinism is round-grain (shelves are marked visited per round, so
  membership never depends on iteration order), and with no intermediate
  shelf the walk degenerates to EXACTLY the old one-hop set (pinned by
  test). Attested reflex-owning shelves (wiktionary-cu) now ascend like
  the -pro shelves — descent through an attested intermediary is the same
  descent relation (supersedes P16-5's direct-only closure stance;
  display asterisks stay -pro-only). The verified live chain: PIE *per- →
  ine-bsl-pro *pírštan → sla-pro *pь̃rstъ → chu прьстъ / orv пьрстъ.
  `Query::Etym` walks the same bound and renders the chain indented, one
  step per hop; MCP `nabu_etym` nests `ancestors` recursively.
- **The `borrowed` flag (P15-3 review finding 4)**: migration 010 adds a
  NULLABLE boolean to `dictionary_reflexes`; the parser mints true/false
  from the upstream loan markers in `raw_tags`/`tags` (`/borrow/i`:
  "borrowed" ×92,120 across the eight extracts, "learned borrowing"
  ×405, a hedged free-text tail; "reshaped by analogy…" never matches),
  and NULL remains the honest "row predates the reparse" — the flag rides
  ContentHash's reflex fields, so the next owner-fired
  `sync <shelf> --parse-only` re-mints reflex-carrying revisions and
  backfills (the P16-5 recovery pattern). The flag **ORs along the
  closure path** (the *hlaibaz golden: the marker sits on the gem→sla-pro
  proto edge, not the chu leaf — a direct-only flag would never fire for
  hlaifs ~ хлѣбъ), three-valued (true > false > NULL) across duplicate
  edges and paths, and lands in `reflex_roots.borrowed`. Consumers state
  the loan PER EDGE: cognates witness words read "(loan)"
  (`chu хлѣбъ (loan) ~ got hlaifs` at JOHN 13.18 — previously the reader
  had to apply the meet-shelf heuristic, which stays the caption for
  unflagged/NULL edges), etym ancestor arrows read "←(loan)", batch
  cognate details append "(loan: chu)", MCP payloads carry the boolean
  with the NULL-honesty note. Projected closure growth ~50,395 → 56–60k
  rows (survey §2), realized at the owner-fired sync + reindex.
- **Typed relations and first attestations (migration 046)**: three
  nullable columns on `dictionary_reflexes`. `relation` is a closed
  vocabulary (`DictionaryReflex::RELATIONS`); NULL is every row that
  states none (descendants trees, MW, DÉRom, WOLD). The ETYMON relations
  — `inherited` / `derived` / `borrowed` / `learned-borrowing`, minted
  from the kaikki `etymology_templates` (inh/der/bor/lbor) — point UP:
  the named word is the owning entry's OWN ancestor or donor, the reverse
  of a descendants row. Every descent walk (etym's reflex match and
  ascent, the `reflex_roots` closure, an entry's cognate list, the
  nabu-data reflex-chains export) scopes through `Store::ReflexDescent`,
  so an UP edge never reads as a descendant. Their ascending surface is
  `Query::EtymonAscent`: an entry's own etymon rows in stated order,
  then UP through the shelf — an etymon held as exactly ONE live entry
  (dictionary language + folded headword, the crosswalk keys) resolves
  to that entry's urn and that entry's own etymon rows continue the
  chain (a (language, folded word) never repeats, an entry is entered
  once, capped at 4 climbs / 16 steps). `nabu define` and `nabu etym`
  print it as one compact "etymon: ←(inherited) *śaukāˀ [ine-bsl-pro]
  ←(inherited) …" line (`--long`: one step per line, held urns
  beside). The same rows, read SIDEWAYS through the
  `(language, word_folded)` index, join one word to the dictionaries of
  its other attested stages (`Query::WordStages`, the `define` card's
  "the same word in its other stages" section and `nabu_define`'s
  `stages`): an entry's own `inherited` row names an EARLIER stage and,
  read backward, makes the owner a LATER stage of the named word; a
  descendants row (NULL relation, not borrowed) the reverse. An edge
  joins only along the lect registry's `parent:` line of descent (enm →
  ang, en → enm), never a reconstruction, never reversing direction
  mid-walk (an earlier word's other later words are siblings); three
  hops, three indexed reads per hop, entries capped per stage language.
  A stage's language is matched under the registry's codemap (a
  descendant named de joins a shelf filed under deu); the stages print
  in the line's order (earlier nearest first, later by depth of
  descent), and a language STATED between the word and a held stage
  that the shelf holds no entry for (Middle High German künec between
  Old High German kuning and German König) prints as an entryless rung,
  said plainly to have no entry — the line's order comes from the
  registry, so the flattened descendant lists need no stored depth.
  No spelling is guessed: a stated continuation whose spelling the
  later shelf files differently stays unjoined (a fold table's job). `cognate` (the Lewis & Short
  cognate chains) is direction-free and walks like MW's cognate rows.
  `attested` / `attested_year` carry the verbatim first-attestation date
  upstream prints per reflex (DÉRom's "dp. 1220") and its parsed
  lower-bound year (NULL when the shape does not parse). All three join
  ContentHash's reflex encoding only when set (no revision storm on
  shelves that mint none).

## 13. Passage-anchored intertext — the corpus reads itself (P15-1)

`parallels <urn>` answers the classicist's "who quotes THIS line? where
does it echo?" — reception discovery, the inverse of the alignment hub
(§10, which renders one verse across its *registered* translation
witnesses; this DISCOVERS quotation across the whole corpus from surface
text alone). The full design, priced against measured live probes (per-gram
FTS 1–111 ms/passage; the elision-strip finding; rarity scoring; document
dedupe), is `docs/intertext-design.md` §1 — this is the short standing
record of what shipped.

**Zero new schema — a query surface, not an index.** The design's measured
verdict: the materialized corpus-wide n-gram table the register imagined is
not needed. `Query::Parallels` folds the anchor to its stored search form
(`text_normalized`, already minted at the adapter boundary), cuts it into
overlapping 4-word grams, and probes each as a quoted FTS5 phrase MATCH
against the SAME `passages_fts` index Search and Proximity use. Candidates
are scored by shared-gram count **weighted by rarity** (1/document-frequency,
the df free from each probe's own hit count), so a rare shared phrase — a
real quotation — outweighs a pile of common function-word grams. Grams in
≥ `COMMON_GRAM_DF` passages are dropped (no evidence, and a cost bound).
P122-2: the gram size, an all-function-token gram drop and the candidate
pool are run knobs (defaults unchanged — 4-grams, no stop list, the
page-fill overfetch) that the batch producer's reuse profiles turn (§15);
all-Han char grams also probe the CJK bigram lane (P93-3), because the
main lane indexes an unbroken Han run as one token and cannot answer them.

**Two measured correctness riders (design §1).** (i) *Elision fold at
gram-build.* The elision apostrophe splits editions — SBLGNT writes it
U+02BC (a LETTER to unicode61: `ἐπʼ` is one token) while First1K/Swete
writes U+2019 (punctuation: bare `ἐπ`) — so a surface gram misses its twin
until the apostrophe is stripped. `Parallels` strips every elision
apostrophe in its gram builder (the cheapest fix, local to the query;
folding U+02BC in `text_normalized` is the deeper fix but re-mints shas, a
fable decision). Measured payoff: Matthew 4:4 finds LXX Deuteronomy 8:3.
(ii) *Duplicate witnesses.* The corpus deliberately holds texts more than
once, so candidates group to **document grain** — one hit per document, its
best passage the representative, sibling loci counted; cross-source
identical texts stay two hits (two documents; no cross-source work
identity). The only explicit exclusion is the anchor's own document —
translations self-exclude (no shared folded tokens across languages), and a
same-language other edition of the anchor's work is a wanted corroborating
hit, not excluded.

**Bounds of the interactive engine (`Query::ParallelsBounded`).** The
interactive surfaces (CLI, the tool, the Read panel) run the engine under
bounds; the batch miner keeps the unbounded engine (the bounds live in
their own file, outside the miner's stamped code closure). A passage of up
to 64 distinct grams is compared in full, its answer the unbounded
engine's byte for byte; a longer one has its grams ranked by rarity (each
word's frequency counted up to 20,000 passages, the gram ranked by its
rarest word) and probed rarest first — at most 320, stopping once enough
passages share eight grams to fill the page, or after about four seconds.
The lemma echoes read only (passage, lemma) pairs from the postings index,
rank their candidates before joining them to the catalogue and join them
best first in batches until no candidate left can enter the page (the same
answer as joining all — this was most of the time, 10–45 s on a Latin
sentence), count each lemma's frequency only up to the cutoff, and past
800,000 lemma rows compare the rarest lemmas only. Whatever was cut short
is said: the result's `coverage` (`compared` and `partial: true` on the
tool, a "note: partial —" line on the command line, a note under the
panel's list).

**The page's order and a hit's other places.** The interactive page
orders the folded hit groups in three date tiers (`PassageCopies#fold_parallels`):
the texts composed before the passage, then those the catalogue dates to
its own date — its contemporaries, sibling witnesses of a shared
tradition, never its later reception (without the tier Luke 22:30 stood
58th for Matthew 19:28, behind 57 patristic quotations) — then the rest,
each tier by score; an undated passage reorders nothing. The page is
cut by score before the fold, so the bounded engine then looks below the
cut once for the passage's contemporaries (`ParallelsContemporaries`): a
scored passage whose document the catalogue dates inside the anchor's
own date (its point to the end of its era) enters when it shares a run of
at least six words with the anchor (three consecutive four-word runs) or
scores at least half the page's weakest hit, at most a page's worth of
documents; the note states the rule when one shows. Nothing dated before
the anchor enters (it would lead as a possible source), nor anything
later than its era: returning every document of the pool let one shared
common run lead John 1:1's page with Plato and Septuagint verses. The
strength test runs in memory; only the strong passages (at most 2,000)
are read from the catalogue and dated — measured 2026-12-28, 4–8 ms of a
0.1–0.5 s answer for Matthew 4:4, 19:28 and John 1:1. A hit also names its document's other matching passages
(`ParallelsBounds::Locus`: urn, runs, the longest shared words; the
`also` list), merged over the group's copies, one per passage held.

**Second signal — rare-lemma co-occurrence (design §1 option c).** For the
gold-lemmatized slice, `lemma_echoes` lists passages sharing ≥2 of the
anchor's RARE lemmas (global df ≤ `RARE_LEMMA_DF`), rarity-weighted — the
re-inflected/reordered allusion verbatim grams miss. It fires only when the
anchor carries gold lemmas (else one cheap query returns empty and it
skips), and depends on the **passage-key index on `passage_lemmas`** this
packet added to `Store::Indexer#create_lemma_table` (the anchor-lemma lookup;
also needed by cognate-in-parallel, design §6). It began as `passage_lemmas(urn)`;
the fts_lemma v2 narrowing (2026-10) dropped the stored urn column — derivable
from `passage_id` through the catalog, ~4.5 GB of column + B-tree at 56M rows —
and keys the lookup by `passage_id` instead. The v1 shape is retired: its
dual-shape paths are gone, and a live v1 file meets `Indexer.require_v2_lemmas!`
at every entry point that once branched on it — one actionable error naming the
full rebuild, never a silent second path. Like the rest of the fulltext db
the index is derived-of-derived — created imperatively in the Indexer,
rebuilt with the table, never a numbered migration (§5; migrations own the
catalog only).

**Surfaces.** CLI `nabu parallels <urn> [--lang/--license/--limit]
[--long]` (compact by default; `--long` expands any truncated evidence-span
or shared-lemma list, per the owner rule that `--long` be available wherever
output is elided). MCP `nabu_parallels` is the eighth tool, same contract as
the rest: license fields + source on every hit, bounded with an honest note,
research_private/restricted withheld unless `include_restricted`, graceful
degradation when the index is rebuilding.

**What it is not.** Cross-language allusion without alignment (a Father
paraphrasing LXX in another language, an OCS homily echoing a Greek
original) shares no surface or lemma vocabulary to shingle — that is the
embeddings/cluster line (design §"what waits"), gated on the golden set the
symbolic packets like this one produce as a side effect. Batch/corpus-wide
mining and its persisted `links` edges (design §7) are a later rider on this
same gram machinery, not this packet.

**Measuring the engine — the recall@K harness.** Engine borrowings
(fuzzy positional grams, a contiguous-run bonus, hub demotion, novelty
weighting, a damage-token filter — each measured elsewhere) are admitted
only when they measurably help, so the measuring stick ships first:
`Nabu::Ops::ParallelsBench`, driven by `rake bench:parallels` (read-only
on every store). A GOLD set is ground truth the library already holds as
upstream- or curator-asserted edges in the links union (§15), declared as
a recipe (producer, kind, an optional detail/target filter, `:pair` or
`:hub` mode — a hub groups co-members sharing one target, capped so an
O(n²) series cannot swamp the set — and an optional same-language filter,
since surface grams cannot cross languages): `edh-edr` (two editions of
one stone, 10,420 pairs on the 2026-10-22 catalog), `tm-same-text` (the
Trismegistos same-text concordance, 488), `cdli-composite` (exemplars of
one CDLI composite — witnesses of a composition, not physical joins: CDLI
join_information is prose and eBL's joins field is empty; 46,775 pairs
from 3,692 hubs of 2–25 members), `suttacentral` (curated parallels, the
4,320 same-language pairs of 195,287 edges), `kitab-passages` (96 passim
alignments at milestone grain) and `kitab-books` (931,847 book pairs —
upstream machine-computed, sample it). A PRODUCER answers ranked
candidate documents for a query: the live engine (surface grams only,
any reuse-profile knob; a document query probes each live passage up to
`MAX_ANCHORS` and SUMS per-document scores across anchors) or a persisted
layer (`journal:<producer>:<kind>`; grading a gold set by its own producer
is refused). Comparison is at DOCUMENT grain — the engine ranks documents
— so passage-grain gold earns document credit, said in every report. The
report is one table (recall@K micro and per-query macro, hit@K, and
precision@K against gold as a declared LOWER BOUND — gold sets are
incomplete — plus the census: sampled/evaluated queries, unheld queries
and targets, zero-candidate queries) and a JSON sidecar
(`nabu.parallels-bench/1`, default `db/bench/` — derived, deletable).
Sampling is deterministic: sorted gold urns drawn with `Random.new(SEED)`.
The suite pins a baseline over the real edh/edr fixture editions: their
one- to three-token lines yield no 4-gram, so the default engine finds 0
of 6 partner slots and gram size 1 finds 2 — the short-epigraphy blind
spot the harness exists to expose.

**The first measured borrowing — fuzzy 2-of-3 positional grams**
(`Query::ParallelsFuzzy`, bench knob `FUZZY=off|fallback|all`). The
anchor is read as three-token windows; a candidate holding a window in
which any two of the three slots agree is a match, one mismatched or lost
slot tolerated: an adjacent pair (a b _ / _ b c) probes as the FTS phrase,
a gap pair (a _ c) as a `NEAR(a c, 1)` superset VERIFIED positionally
against the candidate's stored search form; a two-token anchor is a window
with one lost slot, a one-token anchor stays out of reach. A matched pair
scores half the exact tier's rarity weight, so a whole window (all three
masks) outranks two of its slots. Scope `fallback` (the measured default)
fires only for an anchor the exact tier scored nothing for — every answer
the exact engine already gives is byte-identical. Measured on the
2026-10-22 catalog (tier off → fallback, recall@1 / recall@15 micro):
edh-edr (n 2,000) 41.5% → 71.2% / 48.1% → 81.5%, zero-candidate queries
865 → 104; tm-same-text (all 869) 10.1% → 22.1% / 16.8% → 39.0%;
suttacentral (n 100) 15.1% → 19.6% / 48.1% → 61.9%; cdli-composite
(n 500) 5.2% → 5.4% / 18.2% → 19.2%; kitab-passages (all 96) unchanged;
kitab-books (n 20) unchanged at K 1/10/15 and one partner slot of 5,860
lower at K 5 (74 → 73: a fuzzy-scored anchor re-ordering a document sum)
— the one trade-off measured, and a rounding error beside the gains. Scope `all` (every anchor) adds ≤ 0.4 points on
edh-edr at four times fallback's cost and is not proposed. Cost, timed
back to back (300 queries each): a document query over the short-epigraphy
sets goes from ~0.03 s to ~0.33 s (edh-edr) and ~0.44 s (tm-same-text),
14–16× — over half of it the gap-pair verification read of candidate
search forms from the catalog. Like `ParallelsExplain` it is
a subclass outside the batch miner's links-stamp closure, reachable only
through the bench, so wiring it into the live surfaces (CLI, MCP, batch
mining — and the explain decomposition, which must learn fuzzy rows) is
its own later change. The fixture pin carries both states: the tier
moves nothing on the fixture editions, whose misses are character-level
damage and inflection on one-token lines, below its token grain.

**The second measured borrowing — hub demotion** (`Query::HubDemotion`,
`ParallelsHub` / `ParallelsFuzzyHub`, bench knobs `HUB=off|on` and
`HUB_DF=<n>`). A stock formula is many moderately common grams, and
every passage carrying it piles them up; the technique splits a
candidate's score into distinctive mass and hub mass (shared grams whose
df reaches the hub cutoff) and saturates the hub mass at c·h/(h+c), c =
1/hub_df — monotone among formula-only candidates, and strictly below the
weight of any distinctive gram, so one distinctive overlap outranks any
pile of formula. Candidates are demoted, never dropped; evidence spans
are untouched. The cutoff is corpus-relative (D36-a shape), floor 10.
Measured on the 2026-10-22 catalog, cutoffs 5/10/20/50 swept (off → on
at 10, recall@1 / recall@15 micro): edh-edr (n 2,000) 41.5% → 41.5% /
48.1% → 48.1%; tm-same-text (all 869) 10.1% → 10.1% / 16.8% → 17.0%;
suttacentral (n 500) 11.2% → 11.4% / 39.4% → 39.6% (macro @15 56.5% →
57.3%); cdli-composite (n 500) 5.2% → 5.2% / 18.2% → 18.0%;
kitab-passages (all 96) unchanged; kitab-books (n 20) 0.3% → 0.3% / 3.3% → 3.2%,
the one visible loss (macro @5 14.5% → 11.9%, about one query of 20).
NOT ADMITTED: every set moves by at most a few partner slots either way
— the exact tier's 1/df weight already does most of the demoting, and
the sets' misses lie elsewhere (short or damaged epigraphy, which the
fuzzy tier answers, and gold incompleteness — SuttaCentral's
neighbouring suttas share whole passages without being listed). Beside
the fuzzy fallback the two compose without interference (fallback fires
only where no exact mass exists to demote): fuzzy → fuzzy+hub moves
edh-edr, tm-same-text and suttacentral by ≤ 2 slots. Cost, timed back
to back warm (off/on/on/off): none measurable — edh-edr n 300 5.9 s vs
6.0/5.9 s, suttacentral n 100 16.3 s vs 16.9/16.7 s, tm-same-text n 300
6.9 s vs 7.0/6.9 s (the hub mass re-reads the recorded probe rows, no
second FTS read).
It stays a bench-only module outside the links-stamp closure (no
persisted scope re-mines); the fixture pin carries the on-state, equal
to the off-state by construction (no fixture gram reaches df 10).

**The third borrowing — the contiguity bonus** (`Query::ContiguityBonus`,
`ParallelsContiguous` and its fuzzy/hub compositions, bench knobs
`CONTIGUITY=off|on` and `CONTIGUITY_WEIGHT=<W>`). The exact tier scores a
bag of shared grams, so a candidate holding two anchor grams as ONE
continuous phrase ties one holding them scattered. Anchor gram i
CONTINUES its predecessor when both are matched and the candidate's stored
search form holds the anchor's (gram_size + 1)-token phrase at i−1
verbatim (verified on the candidate side — two phrase hits prove
presence, never adjacency); each continuing gram earns W × its own 1/df
on top, so score' = score + W·Σ 1/df(continuing grams): linear in the
run's rarity mass, contiguous strictly above scattered at equal count and
rarity, bounded by (1 + W)·score, nothing manufactured from common grams.
W defaults to 1; W = 0 reports the figures with scoring byte-identical
to the exact engine's. Every hit carries two figures, in anchor tokens,
never conflated: `longest_run` (the longest anchor phrase the candidate
holds verbatim through matched grams) and `bridged_span` (the longest
chain of such runs joined across at most one damaged, lost or intruded
token on each side, verified in both texts — reported, never scored).
Like its predecessors it sits outside the links-stamp closure, reachable
only through the bench; the fixture pin carries the on-state, equal to
the off-state (no fixture line yields a run). Measured on the live gold
sets (2026-10-28, 24 runs, both states): the gain is real exactly where
order information is otherwise absent — at gram size 1, recall@1 rises
0.544 → 0.574 on edh-edr (+2.9 pp, and +1.8–2.6 pp at every k) and
0.232 → 0.240 on tm-same-text (+0.8–1.1 pp across k) — while at the
default gram size 4 every set is flat to marginally negative (edh-edr
−0.3 pp @1, suttacentral −0.4 to −0.9 pp, kitab unchanged) and the
fuzzy composition is noise. Cost at gram 1 is ~10–12× the off-state
probe time (the candidate-text reads dominate). VERDICT: admitted as an
off-default switch, the fuzzy tier's shape — worth turning on for
small-gram searches over short epigraphy, never at the default gram
size; sidecars under db/bench/contiguity/.

**The fourth borrowing — novelty weighting** (`Query::NoveltyWeighting`,
`ParallelsNovel` and its seven compositions, bench knobs
`NOVELTY=off|on` and `NOVELTY_WEIGHT=<W>`). 1/df weighs every gram of
equal corpus rarity alike, whether the anchor says it once or its own
document repeats it passage after passage (a framing narrative, a
refrain). Novelty discounts the second kind: with s(g) the number of
OTHER passages of the anchor's document holding gram g, the gram weighs
(1/df)·1/(1 + W·s) — unchanged at s = 0, demoted (never dropped) as the
document repeats it, anchor-relative (a formula pervasive only in other
documents is left to 1/df and hub demotion). It needs no index: every
scored gram's probe rows are complete (a gram at the df cap is dropped
unscored) and carry catalog passage ids, and the anchor document's
passage ids are one read on the (document_id, sequence) index prefix,
cached per document. Composed with the other tiers it acts last, as the
candidate's novelty ratio (novel share of its exact rarity mass)
multiplying the final score; a candidate holding no self-recurrent gram
is untouched. W defaults to 1; W = 0 scores byte-identically (pinned).
Bench-only, outside the links-stamp closure; the fixture pin carries the
on-state, equal to the off-state (the epigraphic editions repeat no
scored gram within a document). Measured 2026-10-30 on all five live
gold sets (±novelty at W ∈ {0.5, 1, 3} on suttacentral, W = 1
elsewhere; sidecars under db/bench/novelty/): **never a gain.**
Suttacentral — the set the technique was built for — LOSES at every k
and every W, monotonically in W (recall@15 micro .3937 off → .3923 /
.3893 / .3834; hit@15 .718 → .694): the framing formulas it demotes
evidently carry the curated-parallel signal rather than obscuring it.
kitab-books and cdli-composite lose a hair (194→192, 619→618 found
@15), kitab-passages and edh-edr are byte-identical (s ≈ 0 shapes),
and the hub composition loses too (809→797 @15). Verdict: NOT
admitted — novelty stays a bench-only switch like hub demotion, kept
for future gold sets whose formulas are noise rather than signal.

## 14. The timeline — when and where a document is from (P15-2)

The historical linguist and documentary historian ask "only 2nd-century
texts", "only Oxyrhynchus", "plot this word across centuries". The full
design — five dating sources measured, the schema priced (≤ ~100k rows,
< 20 MB) — is `docs/intertext-design.md` §3; this is the standing record of
Part 1 (HGV papyri + Slovene goo300k/IMP, P15-2) and Part 2 (ORACC catalogue
dates + TOROT chronicle annals, P16-3).

**The aggressive-mining law (owner-ruled 2026-09-26) governs every axis
lane in this section and §15's facet lanes alike: ALL fetched metadata
and content is mined for the library axes — dates, places, genre, kind,
lects — as a matter of course.** A posture of `undatable`/`unplaced` is
honest only when the asset truly carries nothing; an adapter that
fetches axis-shaped fields and drops them is a *defect*, not a scope
choice. Deliberate coarseness is allowed but must be DECLARED — in the
adapter comment, the posture note, or the health checker's declared
exemption ledger (`Invariants::MINING_EXEMPT`, each entry with its
reason) — never silent. Both dating grades count: typed upstream dates
and attributed composition-era dates as their own labeled class
(`date_class` on the axis row; P109-4 added `"edition"` — a source
EDITION's print year, projected so it can never masquerade as
composition or artifact dating; era attributions wear `precision`
"era"; P122-1 added `"silver"` — a model/tool estimate from the
local-dates shelf, §16, never an upstream claim; `"attributed"` is a
third-party reference work's date of the object — the Gregory–Aland
reference table `config/gregory_aland_dates.yml`, Wikipedia's lists of
New Testament manuscripts under CC BY-SA, dating the IGNTP and CNTR
witnesses, the list named in `date_raw`; and Košak's Konkordanz der
hethitischen Keilschrifttafeln (the `hetkonk` module, CC BY-SA), dating
the tlhdig and hittite-glossed manuscripts by their fragment's script
class on the nabu-lects Hittite grid and placing them by its findspot
(the timeline's `HetkonkDates` lane, axis_source `<slug>-hetkonk`) —
never the holding source's claim nor the library's; `"lifetime"` is an author's life span — the
birth-to-death band a reference or the source states (MQDQ's life dates
through the PHI concordance, the ITKC 서지 records, the Ganjoor poets'
list, ADL's and DiCCAS' author years, Corpus Corporum's author bands,
Thomas Aquinas' years at Corpus Thomisticum, UD_Latin-CIRCSE's authors):
it bounds every work the author wrote but is not the work's date, so it
is never labelled composition; readers show it as "author's lifetime").
The class is a stored word, so a new class needs no migration: the
lifetime rows appear wherever their lane re-runs (the builder lanes at
`rake builders:refresh`, the adapter-classed ones at the source's next
re-parse). Since migration 059
every row carries a class: the column is `NOT NULL ON CONFLICT REPLACE
DEFAULT 'artifact'`, so a writer that omits the class stores
`"artifact"`. A document's PRIMARY dated row ranks by class first —
composition, lifetime, artifact, attributed, edition, silver, with the cited
work-date lane (axis_source `work-dates`, below) ahead of every other
composition row — then by earliest date; the
`--from`/`--to` window reads every upstream dated row except an
edition-class one, which answers only for a document with no other
upstream date (a print year never dates a work its composition date
places elsewhere). `search --date-basis
CLASS[,CLASS...]` filters on the class of a document's PRIMARY dated row,
the holdout discipline as a flag. The self-enforcing half is the
`unmined_axis_metadata` health invariant: axis-shaped metadata keys with
zero corresponding facet/axis rows stay loud until extracted or
declared. It reads both grains — document metadata and passage
annotations (sampled across each source's documents; a passage key is
mined when its values reach the document's axis rows, passage-grain
included, or the source's passage facet values), with the passage
ledger `Invariants::PASSAGE_MINING_EXEMPT` beside the document one.

**A catalog-side `document_axes` table (migration 008), NOT columns on
documents.** A document may carry zero, one, or (Part 2's chronicle annals)
several timeline rows, and most of the corpus is *undated* — an absence, never a
row. Columns: `(document_id, not_before, not_after, precision, date_raw,
place_name, place_ref, axis_source, passage_seq_from, passage_seq_to,
artifact_script, artifact_script_note)` — the last pair is the P61-3
artifact-script lane (migration 024, D60-b): the ORIGINAL artifact's
writing system where it differs from the held surface, minted wholesale
from `config/artifact_scripts.yml` by `Store::ArtifactScripts.derive!`
under its own `axis_source` "artifact-script" (a lane carrying only
those columns; date/place readers filter on their own columns and never
meet it). The
date model is signed historical years with no year 0 (conventions §11); the
nullable `passage_seq_*` pair rides for Part 2's passage-grain, document-grain
rows leaving them NULL.

**timelines = f(canonical), regenerated on rebuild.** `Store::TimelineBuilder` is a
post-load pass — like the Indexer, but writing the CATALOG rather than the
fulltext index — wired into `Rebuild#run` after every source is replayed. The
HGV extractor reads the `HGV_meta_EpiDoc` XML and joins its `ddb-hybrid` idno
to the DDbDP urn (`bgu;3;994` → `urn:nabu:ddbdp:bgu:3:994`, the same transform
the papyri adapter mints with — verified); goo300k/IMP take the CE year off
the urn suffix (`…:sigil-1584`, urn = f(canonical)). The Indexer is unchanged
and never re-parses canonical. Live coverage (2026-07-12 sanctioned build):
66,261 HGV files → 60,923 papyri joined (99.2% of the DDbDP shelf) + 89
goo300k + 658 IMP = 61,670 dated/placed documents in 46.6 s; `document_axes`
is 10.7 MB.

**The lane census (as of P81).** The builder grew into a family: a
per-source extractor per dating shape under `timeline_builder/`
(OraccDates, ChronicleAnnals, EdhDates, CdliDates, …) plus the shared
`MetadataDates` lane, which reads date shapes off stored document metadata
rather than walking canonical — its shapes now include the Korean trio
sillok/sjw/itkc (P78), ref (the ENHG century-half grid) and
corpus-corporum (the fetch checkpoint's work_composition/author-life
years with the teiHeader author_date ladder as fallback, P81-1); its ebl
shape carries the era ladder (exact Seleucid conversion + king-reign
bands above the ruled period table, P81-1). Ruled tables also serve
sources whose metadata carries a LABEL rather than a date: ociana's script
tradition and dcs's composition time slot band through period_bands rows
(precision `era`); classical-modern's works through the per-work
`config/work_eras.yml` (attributed composition era, keyed on the work);
achemenet's archives through `config/archive_axes.yml` (reign volume →
the regnal table's whole-reign span, else the volume's stated span, else
the corpus band, plus the archive's findspot). Parse-time tables convert
typed dating claims into the stored date envelope before the lane reads
it: `config/eras.yml` for era-typed years (Śaka, Kollam, Gupta, nengō)
and `config/south_indian_reigns.yml` for the DHARMA Tamil titles'
regnal years (candidate reigns per title spelling, accession ranges
kept, regnal year N → [earliest accession + N − 1, latest accession + N],
a declared unconvertible list and a maximum envelope width). The P81-1 `NikhEntryDates`
lane projects the NIKH chronicle family's per-entry machine dates from
CATALOG annotations (load-verified f(canonical) — no re-parse):
passage-grain year runs (axis_source `<slug>-entries`) plus document
envelopes where the metadata lane makes no claim. The `TlgConcordanceDates`
lane is an in-library JOIN: glaux and diorisis key per-work composition
dates by TLG author.work ids, which the Perseus/First1K CTS urns also
carry, so each original-language Greek CTS edition joins a composition
envelope by urn (axis_source `tlg-concordance`, date_class `composition`,
date_raw naming the witness and key — glaux first, diorisis, then
cllg-freed's TLG canon century dating);
a sync of any target or witness re-derives the lane. Its Latin twin,
`PhiConcordanceDates`, joins the perseus-latin editions' PHI/Stoa author
numbers to Musisque Deoque author codes through the ruled
`config/phi_concordance.yml` (one row per textgroup, a reason on each,
unjoined rows declared) and dates each Latin edition by the author's
life span as MQDQ's header states it (date_class `lifetime`), else by
MQDQ's own era codes for that author (date_class `composition`;
axis_source `phi-concordance` for both).
Both concordances date the AUTHOR (a life span, a century), not the
work, so the `WorkDates` lane states the work's own year — the speech
delivered, the play produced, the poem composed — from the cited table
`config/work_dates.yml` (`Nabu::WorkDates`: one row per CTS work urn,
signed not_before/not_after, a basis word and a citation, a row without a
citation refused at load). Every original-language document whose urn
names a tabled work, in any source (perseus-latin, perseus-greek,
first1k-greek, the treebanks, cllg) — and the same work under another
source's own id: the table's `siblings` lists (MQDQ file codes, LASLA's
book documents as a "*" prefix, PROIEL text ids) and, for every Greek
work, GLAUx's and Diorisis' documents of the same TLG numbers — gains
axis_source `work-dates`,
date_class `composition`, date_raw naming basis, span and citation;
`Query::DateBasis` ranks it ahead of the other composition rows and
`Query::Precedence` reads it as its own tier, so a hit's date, the date
sort and the earliest-composed ordering read the work's year while the
author and edition rows stay beside it (a hit's `date` carries the print
year as `edition`). A hit whose own document is dated only by its print,
or not at all — a treebank's edition, a second edition — takes its WORK's
date where another edition or excerpt of the same registry work carries a
composition or lifetime row (`Query::RecordLabels#work_rows`, ranked as
`DateBasis` ranks a document's own rows; the hit's `date` then carries
`by_work: true` and the print year as `edition`; a translation keeps its
own date). A sync of any CTS source or of a source the
siblings name re-derives the lane;
`nabu layer work-dates` re-mints it on a loaded catalog without a
re-parse. No open bulk table joins composition dates to CTS work numbers
(Wikidata carries TLG and Perseus author ids, no work-level property), so
the table is curated from the standard handbooks. The
`ItkcAuthorDates` lane is the same in-library JOIN shape against a
reference module: the itkc-catalog module holds the ITKC OpenAPI 서지
records (MO/GO/KP — author, birth/death years, original print year;
read by `ItkcCatalogRecords`, which lives with the builders so the
builders digest covers its band rules), and every okhc klc record and
itkc fascicle whose urn carries an ITKC work id gains the author-era
band (axis_source `okhc-authors` / `itkc-authors`, date_class
`lifetime` when the death closes it, `composition` when the original
print year does, precision `era`, date_raw naming author, years and
record) — runs LAST in the timeline rebuild and fills only documents no
other upstream lane dates (a silver estimate blocks nothing); a sync of
okhc, itkc or the module re-derives it. The
`OpenmghCharterDates` lane is the same catalog-annotation stance for the
openMGH Diplomata: each charter's German dating line is read at parse
(the adapter's conservative `OpenmghCharterDate` reader — hedged lines
stay verbatim-only) into `not_before`/`not_after`/`place` annotations,
projected here as one passage-grain row per bounded charter (its issuing
place as `place_name`, date_class NULL — the charter's own date) plus a
per-volume envelope (axis_source `openmgh-charters`, beside the volume's
`edition`-class print year). The `PassageDates` lane generalizes that
stance to a declared registry (`PassageDates::REGISTRY`: slug →
annotation key, date shape, axis_source) of sources whose passages carry
a typed date of their own: Gai's Kannada inscriptions (`kannada-texts`,
the `date` bounds + verbatim `place`, axis_source
`kannada-texts-inscriptions`) and the Manbun rōtō's records (`manroto`,
`entry_date`, axis_source `manroto-records` — a record stating its year
rows that year; one stating only a month or day lies between the year in
force and the next year a record states, the fascicle's own envelope
bounding either end). One passage-grain row per dated passage, date_class
NULL, no document envelope (both sources' documents carry their own
metadata-lane row); raw-only dates are counted, never rowed. `rake
builders:passage_dates[SLUG]` re-projects one source. The `UdSentenceDates`
lane is the NikhEntryDates mold for the UD treebanks: ConlluParser's
newdoc-scoped metadata whitelist carries each sentence's date/created/
date_created and place comments into passage annotations, and the lane
projects passage-grain runs (one per stretch sharing upstream document id
+ claim) plus a document envelope (axis_source `ud-sentences`; dynasty
labels band through `config/period_bands.yml`). Treebanks whose sentences carry
no date comment but whose upstream ids or README state one date through
treebank-level rules (`UdSentenceDates::DERIVED`: a year in the newdoc
id, a reign band placed by sent_id site prefix, or the year a sentence's
own sent_id opens with). The `LitopysAnnalDates`
lane is the ChronicleAnnals mold read from the catalog: the Ipatiev
chronicle's per-column annal-year keys (the site's "[6360 (852)]"
markers, the `annal_years` annotation) become one passage-grain row per
annal (axis_source `litopys-annals`, AM → CE through `Timeline.am_to_ce`,
spanning the key's column to the next key's), a page opening mid-annal
carrying its contiguous predecessor's last annal; no envelope — the
document grain stays the svod's attributed era band. The coordinates lane
(migration 027, P69-1) added `place_lat`/`place_lon` to `document_axes`,
feeding `search --within`. Since P47-r3 a sync refreshes the synced
source's facet and metadata-timeline slices post-load
(`FacetBuilder.refresh_source!` + `MetadataDates.refresh_source!` +
`NikhEntryDates.refresh_source!` + `TlgConcordanceDates.refresh_source!` +
`OpenmghCharterDates.refresh_source!` + `UdSentenceDates.refresh_source!` +
`LitopysAnnalDates.refresh_source!` + `PassageDates.refresh_source!`,
then `ItkcAuthorDates.refresh_source!`, not load-gated since its module
mints no documents — mirroring the Indexer's per-source
refresh) — only the canonical-walking extractors stay rebuild-scoped.
The refresh is load-gated (a no-op load skips it) with one heal exception,
the twin of the index slice's never-started probe: when the source's live
documents carry structured date bounds or facet metadata that
`document_axes` / `document_facets` hold no row for (a sync that died
after its load landed, before the lanes ran — cllg-freed, 2026-11-12),
the no-op re-sync refreshes the lanes anyway.
The whole-library chronological views over this table are `nabu list
--by-date` (century census, earliest-bound buckets with the announced
multi-century count) and the generated `/dates/` site page (P81-1, C-6).
Both read the precompiled `date_census` rollup (migration 064,
`Store::DateCensus`): one row per (source, century) — dated live
documents bucketed by earliest bound, and how many span more than one
century (upstream document-grain rows only, a document's rows enveloped
first; about 1,600 rows against millions of axis rows). It is written
wholesale at the end of `TimelineBuilder.rebuild!` (so both rebuild
flavours and `builders:refresh` carry it) and re-derived per source after
every sync, behind the date lanes — the synced source plus any source a
cross-source date lane derives from it (the TLG and PHI concordances'
targets, the ITKC join's targets). An EMPTY table means never built
(migration 064 creates it empty on an existing catalog): the readers then
tally live from the axis rows (seconds; `list --by-date` says so in one
line) and the per-source refresh does nothing, since one source's rows
alone would read as the library's census.

**Part 2a — ORACC catalogue dates (`TimelineBuilder::OraccDates`, P16-3).** Every
ORACC project ships a `catalogue.json`; the 2026-07-13 census (33 catalogues,
25,502 members) found `period` on 25,330 members and `date_of_origin` on
7,343 (SAA regnal formulas `Sargon2.000.00.00` / eponym `Esarhaddon.limu
Dananu.07.21`; RIAO/RIBO/RINAP absolute BCE ranges `704-681`, `ca. 1233-1197`;
century phrases `9th-8th century`). Extraction is census-backed, never
guessed: `date_of_origin` first — a regnal formula resolves through a
12-king Neo-Assyrian reign table (standard eponym-canon chronology, absolute
via the 763 BCE Bur-Saggilê eclipse; regnal dates after Grayson — the census
found NO nonzero regnal years, so reign-range grain is the honest maximum);
an absolute value must DESCEND (BCE) or it is unparseable. Unresolved values
fall back to `period` through a documented period table (ORACC/CDLI period
names → middle-chronology year ranges after CDLI's conventional dates,
Brinkman's chronology; Neo-Assyrian → −911..−612, Old Babylonian →
−1900..−1600, "First Millennium" honestly −1000..−1). "Uncertain"/"Unknown"
are deliberately unmapped: skipped and counted (`oracc_undated`). Place =
`provenience` verbatim (minus unclear/uncertain/unknown) + a Pleiades URL
from `pleiades_id`. A translation document (`…-en`, P13-4) carries its
tablet's timeline row — the artifact's date, so the English witness inherits the
time filter. Scratch-measured coverage: 21,558 of 21,692 oracc documents
(99.4%) carry a row — 21,517 dated (99.2%), 41 place-only, 172 undated
members counted, 3 documents absent from any catalogue (upstream drift).
Since 2026-10-18 a member whose `date_of_origin` yields nothing is banded by
its `regnal_dates` (absolute BCE reign spans, precision "reign") before the
period, and the SAA letters' SENDER location (`sender_loc` +
`pleiades_sender_loc` + `sender_loc_coordinates`, lon,lat upstream) rides a
SEPARATE place-only row under `axis_source` "oracc-sender" — a labeled place
class beside the provenience row: where a letter was written is never
conflated with where it was found.

**The cuneiform concordance hubs (2026-10-18).** CDLI, ORACC and ETCSL meet
in the links journal at reference-edge HUBS — targets every witness of one
thing points at, so `nabu links <hub>` lists them all (the CDLI composite_id
mold, `urn:nabu:cdli:q…`, dangling-but-stable). ORACC's catalogue Q-numbers
(producer "oracc") target the same Q hubs; CDLI seal_id S-numbers mint
`urn:nabu:cdli:s…` seal hubs; an ETCSL composite and the CDLI witnesses
whose subgenre names it both assert the padding-folded `etcsl:<n>` hub
(ETCSL urns stay frozen as minted); and ETCSL witness-list fragments and
CDLI literary rows' museum/excavation numbers both assert
`object:<KEY>` hubs. The fold rules (zero padding, the Istanbul prefix,
segment padding) live in `Adapters::CuneiformConcordance`, under adapters/
so they ride only the cdli/etcsl derivation closures.

**The PTS page concordance (2026-10-20).** The Pali Text Society
volume.page citation is a PASSAGE annotation in one shared notation,
never a journal edge: CBETA's N canon carries it per line as `cref`
(`PTS.S.3.1`, upstream's own `<ref cRef>`), and SuttaCentral's reference
sidecars fold into a `pts` key list in the identical spelling
(`PTS.S.4.16`; `Adapters::PtsConcordance` — book siglum from the root
path, the Apadāna's continuous pagination folded; in the two-edition
books the first edition — the one CBETA N's anchors follow, checked
page-for-page — takes the plain spelling and the second stays explicit
as `PTS-ed2.…`), with the VRI tokens beside
it as `vri`. A Pali segment and its Japanese translation meet on equal
strings — pairing is a read-time join (the 84000 folio precedent), so
nothing is minted into the links journal.

**Part 2b — TOROT chronicle annals (`TimelineBuilder::ChronicleAnnals`, P16-3):
the first PASSAGE-GRAIN rows**, using migration 008's `passage_seq_*` columns
as designed. Census: the annal year is structural — chronicle `<div>` titles
carry the anno-mundi year (`6360: Mikhail …`, bare `6361`, ranges
`6369–6370`); exactly five TOROT sources are annalistic (lav 89 AM divs of
91, pvl-hyp 24/24, kiev-hyp 4/4, nov-sin 163/163, suz-lav 76/76 — 356 divs;
no other source has one, so a shape + AM-plausibility gate (5500..7300)
replaces any allowlist). AM → CE via `Timeline.am_to_ce`: the Byzantine
epoch is 1 Sep 5509 BCE, so AM Y is stored as the honest span
[Y−5509, Y−5508] — the full September-style year; the Rus chronicles' mixed
March/ultra-March styles make a ±1 residue (Jan–Feb of a March-style year)
that is documented, not guessed per annal; precision "am" marks every row.
The conversion crosses the era boundary without a year 0 (AM 5509 → [-1, 1]).
Each annal div becomes one row anchored by `passage_seq_from/to` (min/max
catalog sequence of its sentences, joined by the ProielParser's
`<doc-urn>:<sentence-id>` passage urns); one document-grain ENVELOPE row
(min..max, passage_seq NULL) is inserted first so document-grain consumers
see the chronicle once. Scratch-measured: 5 chronicles, 345 annal rows —
11 nov-sin annal divs are EMPTY upstream (year heading, no text) and anchor
nothing. Grand total after Part 2: 83,233 dated/placed documents, 83,578
timeline rows, `document_axes` = 13.9 MB (design budget < 20 MB holds).
`vocab --by-century` counts document-grain rows only (`passage_seq_from IS
NULL`) — a histogram labelled "documents" must not tally a 163-annal
chronicle 163 times; `search --from/--to/--century/--place` EXISTS over all
rows, so annal grain sharpens nothing there yet (the envelope spans it) but
stands ready for passage-grain queries.

**Query surface.** `search --from/--to/--century/--place` compose through the
shared `CatalogJoin` as one correlated EXISTS on `document_axes`
(document-grained, so a multi-row document never multiplies passages). The
window rule is `CatalogJoin.window_match` (conventions §11): a range answers
by overlap, a one-bound date only when the window reaches that bound, and
the reader commands' footers count the documents a window left out by that
bound (`Query::OpenBounds` — the same count rides the assistant's search and
concord payloads as `window_left_out`, and the documents export's manifest
notes; under `--date-basis` it reads the primary row the window reads,
silver estimates included, and `--lect` takes the page's own dispatch). `show`
prints the timeline line ("date: 292 CE · Oxyrhynchos") when present. `vocab
--by-century` (`Query::Century`) is the diachronic payoff: the dated corpus
bucketed by century, or — with a text query — a word plotted across the
centuries. A one-word query is counted per document in grouped SQL
(`Query::CenturyCounts`): the index's per-token record grouped by passage
and joined to the covering passage → document index and the language index,
so no passage row (which holds the text) is read — only while
`source_aggregates` records every source's index slice current (a current
slice holds live passages only) and the word is a token the index stores as
typed; otherwise the matching passages are read as before. For a very
frequent word the passage-id range is cut into shares counted in forked
workers (`Query::ForkMap`); καί over Greek fell from about 20 s to 2.5 s,
the answer unchanged. A source whose slice is behind is still counted
this way, its own matching passages checked live on their rows. The most
frequent terms (about two million indexed passages and up, found in a fixed
sample of the index) are counted ahead by a builder
(`Store::CenturyTermWords`, migration 074: per term, scope, document
language, licence class and century, the documents and words, with each
scope's totals) and read in milliseconds while every source's index state and
century words match the build's stamp; a word not counted ahead, a date
window, a place or a library changed since is counted at question time.
`nabu_search` gains the same `from`/`to`/`century`/`place` args.
Since 2026-12-23 they compose with `--lemma` and `--near` too (the dated
literary corpus is lemmatized — GLAUx, Diorisis and the rest carry dated
documents). A lemma under a document filter is read document-first
(`Query::LemmaDocuments`): the lemma index holds passage ids and no
document, and mapping attestations to documents one passage row at a time
is a primary-key read of the 181 GB passages table (0.7–1.0 s warm, up to
2.8 s cold, for the 53,000–70,000 Greek attestations of a common noun,
measured 2026-12-23); instead the lemma rollup names the few sources
holding the lemma, their documents pass the document-grain conjuncts
(`CatalogJoin#visible_documents`, the same helpers as `visible_passages`),
and the survivors' passage ids come off the covering `(document_id,
sequence)` index — 0.15–0.3 s for the same lemmas under a 500–300 BCE
window, the count included; only the page's passages are then read
through the full filter. Every catalog probe of the lemma lane keeps the
passage-language conjunct out of the plan (`CatalogJoin::IdListProbes`):
the language index's statistics made a 5,000-id probe walk the language
index instead of the primary key (3.5 s for λόγος, 8 s for λέγω). Text
search does the same on its id probes only (`Search#id_probe`: the window,
the filtered walk, `--count`, `--scan`, `--exact`/`--word`) wherever
`--lang` reaches the catalog: always for `--exact`/`--word`, whose bm25
pages keep the language catalog-side, and on every path when the index
lacks the language column (otherwise `--lang` rides in the MATCH).
Term-less browse has no id list and keeps the plain conjunct. The rollup is trusted only when its attestation
sum equals the lemma index's row count for the same forms and tiers;
otherwise the passage walk answers. The same read gives `--sort date`
(and `lemma --earliest`): documents in the rollup's own century order
(`LemmaRollup.document_dates`, the card's buckets), then by the primary
dated row.

**The composition pass (P75).** `--place` is identity-aware
(`Query::PlaceFilter`): a namespaced mint (`cigs:GIR`, `pleiades:912855`)
filters on `place_ref` identity claims — GLOB spellings owned by
`Nabu::PlaceRefs.ref_globs`, matched inside the same correlated EXISTS; a
place NAME resolves through the derived place index and the nabu-places
registry's matched decisions (one `place_crosswalk` hop, both directions)
while KEEPING its name-LIKE recall; unresolved input stays the honest LIKE
fallback. `Search#place_note` names the lane that answered, on the CLI page
and the MCP note alike. `--script TAG` cuts by the resolved lect id's
`~script` segment OR the artifact-script axis; `--within LAT,LON,KM` is an
equirectangular radius over the coordinates lane (pure SQL arithmetic, no
math functions); `search --sign 𒀝` expands an OSL sign's reading values
into the existing fold-union OR (`Search#run_sign`) — the inverse of `nabu
signs`, advertised on the sign card. The place card renders its crosswalk
equivalences ("= tm:2810") from the same `PlaceFilter.expand` derivation
the search filter reads.

Filter-first search is its OWN MODE (owner-ruled at the P75 gate): plain
search answers "where does this term rank corpus-wide?", and under the
P42-2 ubiquity guard its page is a corpus-wide sample that a selective
filter can thin to nothing — different every run, honestly noted.
A sampled query of two or more plain words is first read as a PHRASE
(`Query::PhraseLead`, inside a 1.5 s budget): when 5,000 or fewer
passages hold the words in order, the holders the page's filters keep
are ranked by bm25 (the holders alone are scored) and ordered by the
precedence rule, they lead the page, and the sample is drawn for the
slots left with the holders kept out of it; the note gives the count,
or says none holds the phrase, the phrase is too common to rank, or
the pass ran out of time (the page then is the sample as before).
On the live library 1,332 core passages hold "in principio erat
verbum" (2,244 in all), and the Vulgate's John 1:1 stands second, after
PROIEL's Latin New Testament copy of the same verse.
`search TERM --place … --scan` answers the other question — "which of
THESE documents carry the term?" — by streaming the term's postings in
corpus order (keyset rowid seeks, the P42-r3 sampler's own trick) and
intersecting each posting page with the catalog filters: deterministic,
never sampled, and unbounded (the reader asked for the whole walk).

Plain search borrows that walk so a filtered page never answers a false
"no matches": when the catalog-side filters (place, date, facet, license —
lang/source/axis ride in the MATCH and cannot thin) leave a ranked window
or a guard sample short, the page is completed by the same corpus-order
posting walk, bounded at `Search::WALK_CEILING` postings. A walk that
reaches the end of the match list makes the short page the truth; a walk
the ceiling cuts says so and names `--scan`. The cost is linear in the
postings read (one rowid-seek MATCH page plus one primary-key catalog probe
per 10⁴ postings) and stops as soon as the page fills. Resolving the
filtered document set first was rejected: the place/date/facet filters are
correlated EXISTS with no driving index (place names are ILIKE, place refs
a glob — no index by design), so the set costs a scan of the documents
table on every query, where the walk costs only the term's own postings.
`search --lemma` does the same over the lemma's attesting passage ids (an
index-only read of the lemma postings index, one range per tier and folded
variant, probed through the catalog filters a slice at a time), and `--lemma … --scan` lifts its ceiling. "Corpus order" is passage
order — the order each source was loaded — which for an edition minted one
document per book is the alphabetical order of the books' sigla. So
`--lemma … --scan` scoped by `--source`/`--axis` to such an edition reads
its books in the order the verse hub registers them for that edition
(`Query::BookOrder` over config/alignments.yml: Old Testament, the psalms
work, New Testament), books the hub does not name after them in passage
order — query-side, nothing stored. Text `--scan` keeps passage order.
`search --count` totals
the matches under the filters exactly: one FTS count when nothing
catalog-side is active, the full walk otherwise.

## 15. The links journal — batch-mined edges that outlive rebuilds (P16-1)

`db/links.sqlite3` holds the corpus's mined cross-reference graph:
`links(from_urn, to_urn, kind, score, detail, run_id, created_at)` with
`kind` ∈ {parallel, formula, cognate, reference, etymology, …} and `detail`
the per-edge evidence
(nil for parallels; the gram for formulas, the meet for cognates — added by
journal migration 002; the headword ← ancestor line for etymology, P28-3),
plus a `link_runs` companion
`(producer, scope, params_json, code_version, created_at)` so every edge is
honest about the run that minted it (P122-2, migration 003: chunked runs add
`status`/`chunk_size`/`cursor_urn`/`chunks_done`/`anchors_done`/`finished_at`
on the run, a `chunk` on each edge, and a `link_run_chunks` row per
committed chunk — see "Reuse profiles and resumable chunks" below). The `links` reader resolves
counterparts at passage grain first, document grain second, and — P28-3 —
dictionary-entry grain third (an ingested shelf's `urn:nabu:dict:` urns
read "headword — dictionary title"; a not-ingested shelf's forward edges
still render "(not in catalog)", honestly). A counterpart no grain
resolves is then read through the declared id mappings
(`Nabu::LinkAliases`, query side — the journal keeps the producer's own
spelling, nothing is re-mined): SuttaCentral's Derge uid `d<N>` reads as
the held `urn:nabu:derge-kangyur:toh<N>`, its Taishō uid `t<N>` as the
held CBETA text, and a Taishō section or one Chinese Āgama sūtra
(`t1450.6`, `ma204`) as the held CBETA text it stands within; the edge
shows the held urn and names the uid it came from. An identity mapping
also answers backwards (`links` of Toh 337 reads the edges kept under
d337). The full design is
`docs/intertext-design.md` §7; this is the standing record of what shipped
and where it lives.

**The host argument (the §5 pattern, applied).** The corpus now has three
data temperatures. The catalog/fulltext are pure functions of `canonical/` —
dropped and regenerated by `nabu rebuild`. The history ledger (§5, P7-1) is
runtime HISTORY — append-only, never regenerable, never pruned. Batch links
are NEITHER: they are a function of *(canonical, params, code version)* —
minutes to recompute, so they must survive a rebuild journal-style (the
Phase-8 enrichment stance: derived-but-expensive output lives outside the
drop-and-rebuild dbs, keyed by urn because rebuilds re-mint every catalog
id) — but a rerun of the same scope legitimately REPLACES its edges, which
an append-only ledger must never do. So the journal is a third SQLite file
with the ledger's *mechanics* (its own forward-only migration track in
`db/links_migrate/`, its own `schema_info`, absent-file = empty state,
urn keying). DERIVED since P70-3b: `nabu rebuild`'s links stage re-mints
it (slug-scoped producers from the registry + the CHEAP batch scopes
recorded in local/config/link_scopes.yml), so losing it costs nothing a
rebuild cannot restore — backups may skip it. The HEAVY scopes left it
under the cost law (below).

**The cost-law split (owner ruling 2026-10-20; §1).** Of the 6h50m the
2026-10-20 links stage took, 6h47m was two heavy mined layers; the cheap
lanes (references, formulas, cognates, concordances) total ~2 min. The
classification is declared in `config/mined_layers.yml`, one line per
PRODUCER with its reasoning (the grain is the producer because edges
dedupe per pair per kind across runs and stamps group scopes by shared
kind — one producer's scopes cannot straddle two stores; producers sharing
a kind must share a class, test-pinned). Shipped: **parallels HEAVY**
(perseus-latin ~2h42m, 466,266 edges; the Matthew scope, 5,315 edges and
seconds to mine, moves with its family by that grain rule); formulas,
cognates and the place pair **cheap**. The kanripo place mine
(2,976,355 candidate edges) runs ~5 min since its single-scan rewrite —
under the threshold, so it stays a rebuild lane, with a flagged note in
the config that the owner may move it categorically. The heavy layers
live in **`local/mined-links.sqlite3`** — instance data, carried by the
backup's local/ section — whose edge tables are the journal's own
(`db/links_migrate` applied first, so every `LinksJournal` verb, the
chunked-run cursor included, works unchanged) plus a `mined_layers`
provenance table on its own track (`db/mined_migrate`, counter table
`mined_schema_info`): per layer its runs, edge count, `mined_at` (the
runs' finish time), engine marker, the `LinkStamps` preimage at mine time
(code digest, resolved params, member content identities, index
identity), the members' `sources.last_ingest_identity` (the cheap
identity health compares), the language-slice identity of the text the
run consumed (`slice_json`, mined migration 002: the scope's language
lane — its `lang` param or reuse profile's language, every language when
neither — as one `[count, max revision]` pair per member source holding
any lane passage), its measured elapsed seconds, and its origin (mine |
migrated). The ONE
write gateway is `Nabu::Store::MinedLinks` (`#mine!`, `#migrate!`; the
writable opener is private), reached only through `Nabu::MinedLayers`
(guard-tested). **Triggers:** `nabu links mine SCOPE` re-mines a recorded
heavy scope with its recorded params (the same `LinkScopeReplay` engine
call, same profiles, per-chunk progress on stderr) and runs the
SELF-CHECK against the layer it replaces — inputs unchanged and digests
equal is *verified*, unequal is DRIFT (loud); a code-only move is
*reproduced*/*changed*; anything else names what moved. `parallels
--batch SCOPE` writes there too (and records the scope); `--db PATH`
keeps writing a plain scratch journal. **Rebuild:** the links stage
partitions heavy scopes out before planning — never mined, re-mined,
dropped or stamped; a heavy producer's runs and stamps still sitting in
`db/links.sqlite3` are PRESERVED (`LinkStamps#plan(preserve:)`) until
`nabu links migrate-mined` moves them, so their stamps leave the dirt
calculus entirely; the stage summary instead reports the layers'
presence and age (`mined layers: 2 present, oldest 2026-10-20`, plus any
recorded heavy scope not yet mined and any heavy runs still waiting).
**The one-time move:** `nabu links migrate-mined [--dry-run]` copies each
heavy run (run row, chunk rows, edges, via ATTACH + INSERT…SELECT) and
its scope stamp's preimage into the store, verifies every run's edge
count, then drops them from the journal in one transaction; idempotent
(a second call finds nothing), resumable (a crash between copy and drop
finds the layer already current and only drops the journal copy); a
layer whose journal stamp still matches the live catalog also records
its ingest identities. **Health:** one `mined_layer` finding per layer —
its age, member sources whose content moved since, producer code moved
since, and an orphaned-edge estimate from a 200-edge sample (info when
current, soft when stale; a stale line carries `re-mine ≈ <duration>,
measured` when the layer recorded its mine time) — plus
`mined_layers_unmigrated` while heavy runs wait. Member staleness is
two-step: the members whose ingest identity moved are PROBED for their
language slice, and only a moved slice stales the layer — a reference
source's or another language's re-ingest reads "current (N re-ingested
member source(s), lat slice unchanged)". A layer mined before the slice
was recorded keeps the coarse per-source verdict and says so ("identity
unrecorded at slice grain, precise from its next mine"). `nabu links mine
--stale` (owner-fired) grades every recorded heavy scope this way and
re-mines the stale ones serially through the same `links mine SCOPE`
path, announcing each; current and never-mined scopes are skipped with a
line.

**Per-scope stamps (`Nabu::LinkStamps`, owner ruling 2026-10-19).** The
links stage is the heaviest corpus stage of a replay (3h46m of the
2026-10-15 full rebuild), so a recorded batch scope whose inputs are
provably unchanged is CARRIED — its runs and edges kept — instead of
re-mined. Its stamp (`link_scope_stamps`, links migration 004) is a sha256
over the producer's code closure digest (require_relative closure +
shared replay code; TracePoint-pinned to cover every file a replay
executes), the resolved params (parallels: plus the re-resolved reuse
profile), the member sources' CONTENT identities
(`Store::SourceContentIdentity` — live documents' and dictionary entries'
content shas, so a content-neutral loader edit carries while any content
change re-mines), and producer extras (parallels: index-core digest +
stage versions + registry index flags — since the cost-law split this is
the heavy layers' PROVENANCE, never a rebuild stamp; place-mine: the
gazetteer's name keys + the hand stop list + the registry's
region/rejected names for the scope; place-link: the nabu-places tree).
The code closure honors declared CARVE-OUTS (the BUILDER_FILES
precedent, per producer): a file the require closure reaches but the
producer's replay provably never executes — formulas' place/date filter
stack behind `Query::Scope`, plus `errors.rb`; the place pair's
`pleiades.rb` behind `places.rb` — leaves the digest, and a TracePoint
test fails if a carved file ever runs, so a carve cannot hide an
output-moving change (formulas' closure: 14 files → 7). Membership is
declared per producer: formulas and the place pair read only their slice;
parallels scores by corpus-wide gram document frequency, so every source
is a member. Carrying is per COMPONENT (scopes sharing an edge kind,
written or read — write_edge! refreshes across runs and place-link
promotes place-mine's edges): a dirty scope re-mines its whole component in
replay order, and a component carries only when the journal holds exactly
the runs its stamps name. Cognates and the slug-scoped reference lane are
volatile — re-run every stage (seconds to ~2 min). Every 4th links stage
(`SELF_CHECK_EVERY`; or `nabu rebuild --full-links`) is the SELF-CHECK:
nothing carries, and each would-be-carried scope's fresh edges are
digested against its stamped ones — a difference is DRIFT (a stamp that
lied), announced on stderr and in the rebuild summary, and logged in
`link_stage_runs`; the fresh mine is kept either way. On ANY stage, a
scope re-mined because only its producer code moved (blame exactly
producer_code, or dragged by such a component-mate with its own stamp
unchanged) is compared the same way — the CODE-CHANGE RECHECK: equal
digests are "reproduced" (a performance-only rewrite proves itself on its
first live stage), a difference is "changed" — reported in the summary,
never drift, since a code change may legitimately move output. In the incremental
flavor the links stage now runs after the index heal/stage
reconciliation, as in the full rebuild (parallels mines the index its
stamp names).

**Write discipline.** Edges are minted ONLY by batch producers. Producer #1
is `nabu parallels --batch SCOPE` (`Nabu::BatchParallels`): the interactive
intertext engine (§13) looped over every anchor passage of a scope (source
slug or urn prefix — the formulas scope grammar, now shared via
`Query::Scope`), persisting hits as kind=parallel edges. Pruning is named,
never silent: top `--per-anchor` (5) hits clearing `--min-score` (0.05)
persist, and the summary line states both. One edge per unordered pair per
kind (unique-indexed; the direction is the direction the probe found);
a rerun of the same (producer, scope) supersedes the prior run atomically —
edges and run row replaced in one transaction, so reruns are idempotent.
Interactive output is NEVER persisted (design §7: recomputing
costs milliseconds; a stored copy is caching with staleness obligations),
and no flag blurs that line. The same discipline holds for every producer.

**Reuse profiles and resumable chunks (P122-2).** What the batch matches
on: SURFACE grams only — the anchor's search form cut into overlapping
shingles, each probed as an exact FTS5 phrase, candidates scored Σ 1/df
(§13); all-Han grams (the Grams char grain for unspaced CJK) also probe
the CJK bigram lane, since the main lane's one-token-per-run index cannot
answer a character n-gram (before this, Classical Chinese parallels were
empty), the two row sets unioned. The lemma-echo signal is never
persisted; lemma-grain reuse is future work. Tuning is DECLARED in
`config/reuse_profiles.yml` (`Nabu::ReuseProfiles`, strict: unknown keys
and mistyped knobs refuse at load): per profile the lang, the scopes it
serves, `gram_size`, `min_score`, `per_anchor`, `candidate_pool`,
`stop_tokens` (a gram made entirely of them is never probed) and a
required rationale. Two ship, each with its census: `latin` (Patrologia ×
the classical shelf — trigrams, floor 0.1, a 75-form function-word drop)
and `chinese` (Kanripo/CBETA commentary chains — character 4-grams on the
lane, floor 0.1, 10 hits per anchor). `parallels --batch --profile NAME`
loads one; explicit flags override knob by knob
(`BatchParallels::Settings.resolve`), and the run's `params_json` records
the profile name plus every EFFECTIVE parameter, engine defaults
resolved; the code marker is `parallels-batch/2` (the CJK lane; gram size
left the marker for the params). `--chunk-size N` mines the scope in
urn-ordered chunks keyset-paged from the catalog, each chunk's edges, its
`link_run_chunks` row (anchor span, engine candidates, edges minted/
refreshed, seconds) and the run cursor committing in ONE journal
transaction — the chunk state lives in the journal beside the edges it
describes (one lifecycle, atomic by construction), not in a sidecar
file. A killed run loses at most the chunk in flight; rerunning the same
scope under the same effective params and code version resumes at the
cursor (finished chunks never re-mined), anything else is refused unless
`--restart` supersedes it. The within-run first-found rule rides the
journal (`write_edge!` `first_in_run`), so resume yields exactly the
uninterrupted run's edges, never a duplicate. Progress is one stderr line
per chunk (`chunk N/M · anchors · candidates · edges minted · refreshed ·
elapsed · run elapsed`), readable live under `2> log`. Without
`--chunk-size` a run stays one atomic transaction (the P16-1 contract).
The recorded link scope keeps the profile NAME and chunk size; the
rebuild replay re-resolves the profile from `config/`.

**The postings engine (the reuse-batch redesign).** The probe loop above
is O(anchors × grams) FTS round-trips — measured at ~7 weeks for the
Kanripo + CBETA legs (the run was killed). A profiling spike found the FTS
probes at 92% of engine time and proved the flip, with exact parity on a
1,000-anchor slice. So the batch has a second, opt-in engine
(`parallels --batch SCOPE --engine postings [--workers N]`,
`Nabu::BatchParallelsPostings`); the probe engine stays the default and
the two mint IDENTICAL edges (parity-tested: pair, direction, score,
chunk rows, per-anchor hits). Its input is a per-scope GRAM-POSTINGS
STORE — heavy derived data under the cost law: `local/reuse/<build>/`
(a manifest plus gram-hash-partitioned SQLite shards: `grams(gram, df)`
for every wanted key, `postings(gram, passage_id, lanes)` for the keys
under the build's common-gram cap), written ONLY by `nabu reuse build
SCOPE` through its one gateway (`Store::ReusePostings`), never by a
rebuild or sync. The census (`Nabu::ReuseCensus`) is fold-both-sides
against the index: pass 1 grams the scope's anchors with the engine's own
code and keys each gram as a phrase MATCH folds it (SQLite's own
unicode61 tokenizer, read back through an fts5vocab table —
`Store::Fts5Tokens`); pass 2 windows every live passage's indexed token
stream (the main lane) and, for the CJK lane's sources, every Han run's
character windows (the lane's bigram phrase matches a run substring),
pruned exactly by the anchor vocabulary and its scripts; finalize keeps
the wanted keys, sums per-worker distinct counts into df, and drops the
postings of common keys (their df stays, so they read as common, not
absent). The store keeps FULL postings below the cap — the spike measured
that scoring from rare grams only is not exact. Scoring reuses
Query::Parallels' code through a subclass (`Query::ParallelsPostings`)
that swaps two seams only: the per-gram probe (now a lookup returning the
FTS probe's exact rows and order — lane matches, then main) and the
per-anchor catalog join (now one CatalogJoin query per chunk over the
union of pool candidates). Fork workers (`Nabu::ReusePool`) score
urn-ordered slices of each chunk; ONE committer assembles hits and writes
the chunk's edges, chunk row and cursor in one transaction through the
bulk first-found writer (`LinksJournal.write_edges_first_found!` —
`write_edge!`'s `first_in_run` rule keyed on the sorted pair), so
supersede, resume and refusal are the base contract. The build stamps
its inputs (scope, lang, gram size, cap, census and index code digests,
SQLite version, the CJK lane's sources, every source's content slice);
`nabu reuse status` reads staleness against them, and the engine refuses
a missing or stale store rather than fall back to probes. The run row
records `engine: postings` and the store build it read; a recorded scope
carrying `engine: postings` replays on it (`LinkScopeReplay`).

**Producers #2/#3 (P16-2).** `nabu formulas --batch SCOPE`
(`Nabu::BatchFormulas`): the whole-tradition formula sweep (§13's miner, one
full-loci pass) persisting kind=formula edges. A formula is a REFRAIN across
N loci, not a pair, so it maps onto the pair-shaped table as a STAR: hub =
the formula's first locus in urn order (deterministic, rebuild-stable),
one edge hub → every other locus, score = the slice count, `detail` = the
folded gram — a reader at any locus sees which refrain ties the line to the
tradition, and `links <hub>` fans out every locus (all-pairs would be O(N²):
2,556 edges for the 72-locus ὣς ἔφαθ' οἵ δ' alone; chains would only show
neighbors). Top `--max-formulas` by rank persist (200); overlapping formulas
sharing a pair coalesce onto the best-ranked gram, counted in the summary.
`nabu cognates --batch WORK` (`Nabu::BatchCognates`): the whole-work cognate
map (§12's join) persisting kind=cognate edges between cross-language witness
passages meeting at a reconstruction root — never within one language;
direction normalized (smaller urn first — the join has no probe direction).
The meet is per-edge meaning, so it rides `detail` (migration 002, the
journal's own forward-only track: nullable, in-place, zero data loss):
"MARK 2.1 · *kaisaraz [gem-pro]" — ref, root, and SHELF, because a gem-pro
meet under a Slavic witness reads as a borrowing (§12). Scope = the work id;
common-word suppression stays on (`--all` lifts it, recorded in params_json).

**Reference producers (#4–#10).** The sync-driven lane (each documented in
its class comment): #4 `LibraryReferences` (P19-4, the
manifests' `related:` urns — also instantiated under a source's own
producer name for the concordance adapters, P25-1), #5
`CorphDilReferences` (P25-0, token DIL ids), #6 `CclEtymologies` (P28-3,
kind=etymology), #7 `SuttacentralParallels` (P32-6, the sc-data
parallels graph — 195,287 document-grain edges expanded per upstream's own
loader semantics), #8 `KyotoKanripoCrosswalk` (P33-3, the UD Kyoto
treebank's own `# newdoc id` Kanripo ids — document-grain edges treebank
split-file ↔ `urn:nabu:kanripo:<KR-id>`, minted dangling-but-stable until
each Kanripo wave syncs) and `TrismegistosCrosswalk` (P43-3, the
TexRelations concordance), #9 `KitabTextReuse` (P43-4, kind=reuse), and
#10 `E84000Translations` (P48-6, kind=translation — each 84000
publication's part-suffix-stripped Toh keys, the parser-pinned `toh_base`
metadata, joined to the derge shelves' Toh-slug documents,
shelf routed by the publication's own `collection` cone; deliberately
DOCUMENT grain: the edges assert "X translates Y", nothing finer.
CORRECTION (P48-r2, superseding the P48-6 wording "no shared citation
vocabulary"): the 84000 TEI embeds INLINE Degé folio anchors —
`<ref cRef="F.3.b" type="folio"/>` (~33k across the 396 published Kangyur
files) plus `V<n>` volume refs carrying actual eKangyur volume numbers —
which ARE a shared vocabulary with the Esukhia shelves' page.line refs at
PAGE grain. The parser captures them as per-chunk `folios` /
`folios_by_toh` annotations and `show --parallel` derives the pairing at
read time over these very edges (Query::FolioParallel), so the edges
STAY document grain — page pairing is derivation, not minting. The
alignment-hub verdict stands: the CBETA witnesses cite Taishō
page-register-line, a genuinely disjoint scheme, so no multi-canon
Buddhist work earns a §10 hub entry.)
#13 `EdhEdrSameArtifact` (kind=same-artifact): an EDH record and an EDR
record carrying the same Trismegistos text number (`tm_nr` metadata on
both sides — 10,238 shared numbers, 10,420 document pairs on the
2026-10-20 catalog) are two EDITIONS of one stone; one document-grain
edge edh → edr per pair, documents never merged. Each edge's detail
carries the per-field preferred-witness hint ("Trismegistos N · prefer
text=… date=… findspot=…": lower supplied share, then fuller text;
narrower date range; a Pleiades-bearing, else longer, findspot; every
tie → edh). Both adapters declare it under ONE fixed scope (`edh+edr`),
so a sync of either side supersedes the same run; it reads
document_axes, which the links stage replays after.
#14 `CopticWitnesses` (kind=parallel-witness): Coptic Scriptorium's
header `witness` field names the OTHER manuscript of the same text as a
CTS urn (MONB.GL vs MONB.XJ of Shenoute, Budge's two Encomium codices);
each named urn becomes one document-grain edge, one per unordered pair
(a mutual assertion is one edge), documents never merged. Prose notes
(unpublished MONB sigla, "none", "unique") mint nothing and are counted;
a same-codex continuation note is counted, never an edge; a named urn
the catalog does not hold still mints and is counted unresolved. It
EXTENDS the source's existing LibraryReferences producer (the "tm:<n>"
reference edges) so both families ride one run under the producer name
`coptic-scriptorium` — a source has one reference producer.
#15 `Adapters::MvpCrosswalk` (kind=equivalent): the Mahāvyutpatti's
Sanskrit = Tibetan equations as entry-grain edges from each Mvy. entry
onto the lemma nodes the held corpora carry — the DCS lexicon (exact
NFC-lowercase IAST headword, plus the D48-a nominative↔stem candidates
validated by existence; NEVER the diacritic-stripped search fold, which
merges ānanda with ananda) and the 84000 per-publication glossaries of
the Derge canon (the Wylie lane through the Xct bod fold = the
glossary's headword_folded). The basis ("exact"/"stem") and the Mvy.
number ride the detail. GRETIL, SARIT, CBETA and the Derge text carry no
lemma index, so they get no leg: a token hit in running text is
attestation, not a lemma bridge. Lives under adapters/ (the lane-helper
placement) so its edits dirty only the mvp stamp; a dcs or e84000 sync
does not re-run it — `sync mvp --parse-only` does.
#16 `Adapters::CllgTlgAlignment` (kind=reference + parallel-witness):
the CLLG Sources Chrétiennes corpus's own `sc_tlg.csv` (SC volume ↔ TLG
work, agent-checked upstream) re-derived on every cllg-sc sync — a text
source's canonical crosswalk file, the KyotoKanripo shape. Each held SC
edition gets a reference edge to the `tlg:<NNNN.NNN>` work identity (the
compact external-id hub, like `tm:<id>`; the only bridge for TLG-online-only
works and for SC urns whose work id is not a TLG id) and a parallel-witness
edge to the cllg-freed edition the row names; rows sharing an edge pair
merge their alignment lines into one detail. Here-less rows and upstream's
`urn-clash` verdicts are counted, never guessed.
#17 `Adapters::CorpusMasoreticumNotes` (kind=masorah + reference): the
notes-on-a-text shape. Corpus Masoreticum's Masorah notes are another
manuscript's margins, so they are held as their own source (one
document per manuscript, one passage per note), never as a layer on the
held Leningrad text; each note's annotations carry the verses it is
written on ("on", from the deposit's word-link audit, or the verse its
transcribers wrote into its label) and the verses its readings cite
("cites"). The producer turns them into passage-grain edges from the
note to the held `oshb` verse — kind `masorah` for the verse the note is
on (detail: note type · lemma · word index · the match verdict), kind
`reference` for each cited verse (detail: the reference as written ·
word index) — one edge per note and verse, word indexes merged. No new
store machinery: a kind is an open string, and `links <verse>` reads
both directions, so the notes on a verse are listed from the verse.
Catalog-derived (the loaded annotations), so a parse-only sync
re-derives it; targets the catalogue does not hold still mint and are
counted.
SyncRunner re-runs the adapter's declared producer
(`Adapter.reference_producer`) after every load of a `reference_edges?`
source, passing the source's canonical workdir — the seam for the
producers whose input is a canonical FILE (read-only, like the loader)
rather than catalog rows; #7 without its fetched graph file (#8
without the kyoto treebank on disk, #10 without loaded e84000 catalog
rows) is a no-op that supersedes nothing,
so standing edges survive parse-only syncs.

**The place-mining pair (#11/#12).** `nabu place mine SOURCE [GAZETTEER]`
(`Nabu::PlaceMine`, P96-3): the gazetteer's Han name keys matched against a
source's passage text, emitting kind=place-candidate edges — REVIEW FUEL,
never place_ref (precision rules censused: length floor, ambiguity cap, a
derived frequency stop plus the hand stop list in
config/place_stop_names.yml). One scan per run: an Aho-Corasick walk
(`Nabu::NameMatcher`) over rowid windows of the source's passages tallies
the census and retains each passage's hits as compact integer arrays; the
write then bulk-inserts the surviving names' edges from those hits
(`LinksJournal.write_edges!`, write_edge!'s exact semantics), so output is
identical to the original census-then-rescan miner. The registry's rulings
bind the mine (owner ruling 2026-10-20): a name nabu-places rules
`region` or `rejected` for the source mints no candidate — still scanned
(the census and derived stop ceiling are unchanged), censused as RULED
OUT with its hits, and recorded in the run row's `params.ruled_out`
(the evidence health's registry-orphan probe accepts once those edges
are gone). Its review surfaces are `place mine report`
(per-place, document-spread ranked) and `place mine report --board`
(per-NAME, the verdict grain: candidates with their index discriminators,
attestations in context, decided names censused off). `nabu place link
SOURCE [GAZETTEER]` (`Nabu::PlaceLink`, P105-4) closes the loop: the
nabu-places registry's MATCHED decisions promote their candidate edges to
kind=place attestation edges (producer place-link, ruled identity only,
supersede on rerun). Both stay passage-grain in the journal by design — a
text MENTIONING a place is not FROM it, so document_axes.place_ref (the
provenance ladder: adapter-asserted refs, then PlaceApply's place_name
projections) is never touched by either.

**The person lanes.** `nabu person mine SOURCE [AUTHORITY]`
(`Nabu::PersonMine`) stays CENSUS-ONLY — no write path, the person apply
gate closed by owner ruling — but its scope is explicit and no longer
Han-bound: SOURCE's passages against any derived person-index authority
(cbdb by default; edh, elephantine, …). The lane follows the authority's
own keys: Han keys match as substrings; alphabetic keys (EDH's inscribed
and nominative Roman names, Elephantine's Greek/Coptic/Egyptian/English
forms) match as whole-word sequences under the shared fold
(`Nabu::NameWords`: Leiden sigla inside a word fold out on both sides,
spelling stays verbatim). `nabu person candidates SOURCE [--dry-run]`
(`Nabu::PersonCandidates`, links producer person-candidates, a cheap
rebuild lane per config/mined_layers.yml) is the mechanical candidate
recipe over the source's OWN case-preserving text — a word occurring ≥3
times, ≥90% of its occurrences capitalized (well-formed Roman numerals,
digit-bearing, sub-2-letter and caseless words censused out) — emitting
kind=person-name-candidate edges from each passage holding the form
capitalized to `urn:nabu:person-candidate:<folded form>`. Candidates are
NAME FORMS, never person records: their own kind and urn namespace, no
authority, no person card, and the edge detail says so. Both lanes walk
the source in rowid windows (`Nabu::SourcePassageWalk`, the PlaceMine
walk).

**Catalogue mentions on the person card.** A `nabu person NAME` lookup
also reads the person-shaped DOCUMENT FACETS (`Query::Person::PERSON_FACETS`
— oracc/cdli ruler, the oracc recipient/eponym/legal parties, the text
sources' author/translator/editor/commentator) and lists each matching
value with the sources cataloguing it and their live document counts. A
catalogue string carries no stable person id, so it never becomes a card
and never enters person_index (the oracc_catalogue stance); the lookup is
a prefix range per facet over the existing (facet, value) index, kept at
a word boundary — no new table, no derivation step, nothing for rebuild
to replay.

**Attestations and attributes on a person (migration 052).** An authority
whose persons are defined by their texts (PNA, `Nabu::PnaPersons`) fills
two optional lanes of its slice: `person_index_texts` — each person's
texts in the authority's order, the publication as cited plus the urn of
the HELD document the derivation's crosswalk resolved (NULL = a bare
citation) — and `person_index.attributes_json`, the authority's own
per-person fields verbatim. Both are derived wholesale with the slice.
Because PNA's crosswalk reads the catalog's held oracc/cdli documents, its
producer declares `reads_sources`, and an incremental rebuild re-derives
the slice whenever one of those sources is dirty. The Syriaca.org slice
(`Nabu::SyriacaPersons`) uses the same lane for an author's WORKS: each
work the authority attributes to the person, resolved to the held
syriac-corpus document that holds it (its own work, else its parent
series) — the card's "texts: N (k held)" shows which works the library
holds — and declares `reads_sources` syriac-corpus (a full rebuild replays
the person index after every source has loaded). A plain sync of oracc,
cdli or syriac-corpus does not re-resolve the links — they wait for the
next pna/syriaca sync or rebuild.

**Read surface.** Every reader opens the links UNION (`Store::LinkLayers`):
the journal with the mined store ATTACHed read-only and two temp views
(`links`, `link_runs`) shadowing the tables — mined rows carry negated
ids (the two files mint ids independently) and a `mined_at` column, NULL
on rebuild-lane rows; per-urn probes stay indexed in both arms. An absent
store is an honest state (fewer links, no error). `nabu links` footers a
mined run as "mined layer run N … · mined DATE"; `nabu export links`
gains a trailing `mined_at` column; MCP `nabu_links` adds `mined_at` to a
mined edge and its run row only (additive — a rebuild-lane payload is
unchanged). `nabu links <urn>` — edges BOTH directions grouped by
kind, each counterpart re-resolved against the *current* catalog by urn
(title/language/license; a counterpart a rebuild dropped reads "(not in
catalog)", honestly), with the producer run(s) cited in the footer and each
kind's evidence rendered natively (a parallel's score, a formula's
“gram” ×count, a cognate's meet). `show <urn>` gains a one-line
`linked: N formula, M parallel` footer counting each kind present, ONLY when
edges exist (zero-signal silence, absent kinds suppressed). MCP adds
`nabu_links`, the tenth read-only tool — same bounded/license-labeled
contract as the rest; it reads persisted edges only (the `detail` field rides
the payload) and never mines (batch runs are owner-fired).

## 15a. The lect journal — per-document rulings that outlive rebuilds (P58-1)

`db/lects.sqlite3` persists the per-document tier of lect resolution
(`Nabu::Lects#resolve`'s highest-precedence overlay, a constructor-only seam
since P57-3): `lect_assignments(urn, code, lect_id, basis, note,
created_at)`, one CURRENT row per (urn, code), grammar-checked at write.
`basis` separates authorship — `owner` for hand rulings (`nabu lect
assign/withdraw/list`), `rule:<id>` for compiled batches (the P58-2/3
facet-rule and date×band compilers), and a rule re-run supersedes exactly
its own basis, never a hand ruling. LinksJournal mechanics throughout: own
migration track (`db/lects_migrate/`), urn keying because rebuilds re-mint
row ids, absent file = empty overlay (byte-identical no-module behavior).
DERIVED since P70-2: the owner rows live in local/config/lect_rulings.yml
(write-through from `lect assign`; withdraw removes config-first) and
`nabu rebuild`'s lect-journal stage re-derives the WHOLE journal —
rulings, then map rules, then infer-dates, then compose rules,
deterministic precedence (compose rules refine a variety onto standing
stage rows of any rule basis, the date-band one included, so they run
last — the glaux dialect grid composes onto date-inferred stages) — so the
file needs no backup. A surface-only override (ppchy `yi~latn`, papyri
`egy~latn`) keeps its script on the date-inferred stage (`yi:mid~latn`),
and a compose rule slots its variety before that surface, per the id
grammar (`yi:mid/west~latn`). A variety override stays final at source
grain (the stageless register rulings, cantus `lat/ecc`, exist to stop
band staging) unless its row opts in with `stage_by_date: true`; then the
variety rides onto the date-inferred stage like a surface does
(`de/balt` → `de:new/balt`), and a date no single band contains keeps the
override's own id. The read side is lazy:
`Lects.load_default` feature-detects the journal and hands `resolve` a
point-lookup overlay, never an eager hash of the full journal.

## 16. Local memory — the owner shelves (P19-1; elevated to local/ by P71-2)

**The principle.** The permanent folders hold everything nabu KNOWS; db/
is a derived index, rebuildable from scratch. P18-4's language notes broke
that rule by making the ledger the home of authored knowledge; the
canonical-memory design (owner-approved 2026-07-14) generalized the rule,
and the P71 derivability law sharpened it: fetched corpora live under
canonical/ (the universal asset), while **everything owner-authored —
dossiers, the acquired library, notes — lives as files under
local/shelves/ (the instance)**, in
a `local-<kind>/` shelf when we author or acquire it ourselves. The db only
ever indexes it. The ledger records what HAPPENED (runs, pins, probes),
never what is KNOWN.**

**Local shelves are ordinary sources.** Registry entry, adapter, discovery
accounting, quarantines, rebuild — the whole pipeline applies unchanged,
as **`kind: shelf`** rows: the kind itself implies the local fetch — no
upstream, no network, ever — so a shelf row declares NO `sync_policy` (the
vocabulary stays auto/manual/frozen; P39-0 retired the transitional
`sync_policy: local` rider). Sync = re-scan the tree (`Nabu::LocalFetch`): validates it
exists, sha256-pins every file into the ledger via the existing pin
machinery (one `pins` row per file, keyed `local:<relative path>`), and
reports disappearances. The remote probe short-circuits to the frozen-style
`local` verdict (liveness = the tree itself; license from the shelf's own
manifest/data, never a fetched file); `status` shows `up=local`. Per-file
INTEGRITY is bare `nabu health`'s job: a pinned file that is neither live
nor atticked is a LOUD "vanished" finding (restore from backup, or retire
deliberately); a live file whose bytes changed since the last scan is a
soft "stale derivation" nudge toward the re-scan — owner edits are the
shelf's whole point, not corruption.

**The attic, within honest limits.** LocalFetch runs AFTER any deletion, so
it cannot copy bytes that are already gone: the sanctioned retire flow is
MOVING a file into `canonical/<slug>/.attic/<same relative path>` —
`discover_with_attic` then rediscovers it retained and its derived rows
never vanish. An un-atticked disappearance keeps its last-known sha pinned
(so health stays loud) and, above the house 20% threshold, trips the
mass-deletion breaker before the scan state advances (`--force` overrides).

**The write doctrine.** Application code never writes canonical/ except
through `Adapter#fetch` and the ad-hoc pipeline — and, for local shelves,
through the shelf's ONE sanctioned write gateway, the `Adapter#fetch`
analogue for data that is authored rather than downloaded. For the
local-language shelf that gateway is `Nabu::LanguageShelf`; for the
local-library shelf it is `Nabu::LibraryShelf` (P19-5: copy-in — never
move — plus the mechanical, append-only manifest append) and for the
local-source shelf `Nabu::SourceShelf` (P24-0) — all driven by `nabu
ingest`; for the local-notes shelf it is `Nabu::NoteShelf` (P24-1),
driven by `nabu note`; for the local-lemmas shelf it is
`Nabu::LemmaShelf` (P84-1), driven by `nabu lemma-enrich`; for the
local-dates shelf it is `Nabu::DateShelf` (P122-1), driven by `nabu
silver-dates --import`; for the local-model-output shelf it is
`Nabu::ModelShelf`, driven only through `Nabu::ModelCall`; for the
local-meter shelf it is `Nabu::MeterShelf` (P152), driven by `nabu
scan-meter --run`.
Everything else stays read-only on the shelves.

**The reader's saved result sets** are reader-authored data of the same
law, though not a shelf source (nothing indexes them): `search`, `concord`
and `lemma` with `--save NAME` write one YAML file per name to
`local/saved-sets/<name>.yml` through their one write gateway,
`Nabu::SavedSetShelf` — the command, its arguments, every option given
away from its default, the command line, the library state the run saw
(`Ops::LibraryState`, the identifier `nabu cite` prints), the total and
the hit addresses, with the save date and the Nabu version. A save under
an existing name replaces that file (tmp + rename); nothing else writes
there, nothing lands in db/, and a rebuild never touches it. `nabu rerun
NAME` re-runs the saved command in-process on today's library and compares
(addresses added and gone, order, total before and after, the two states)
without rewriting the set; `--list` and `--cite` only read. The addresses
are read off the command's own printed output (`Query::SavedSet`: a
search's hit lines, a concordance line's address, every address a lemma
card prints), so every mode of the three commands saves alike with no
second code path. `NABU_SAVED_SETS_DIR` points the gateway at another
directory: the scenario runner sets it to each scenario's scratch, so a
gate run of `--save` and `rerun` never writes the reader's real save area.

**Shelf one: `local/shelves/local-language/`** — one Markdown + YAML
front-matter dossier per language code (`Nabu::LanguageDossier`): curated
`code/name/family` front matter (any other scalar key — `period`,
`scripts` — is an extra card lane), free prose as the curated context, and
one provenance-headed accretion SECTION per kind
(`## witness:liv (liv, 2026-07-14)`). The P18-4 append-only
latest-per-(code, kind) contract maps verbatim onto files: the section body
IS the latest, supersession = a writer replacing its OWN section (kinds are
writer-owned), never someone else's lane, and idempotency = write only when
the body differs, so re-syncs and rebuild replays are byte-level no-ops.
The `local-language` adapter (`content_kind :language`, the third loader
routing) parses dossiers into the catalog's `language_records` (§5) —
temperature 1, the cleanest one; `nabu verify` re-parses the dossiers and
diffs the derived rows; the P18-7 invariants extend with the
dossier-files-vs-records pair and the pin-integrity check. `nabu language`
reads the merged view unchanged.

**The migration** is owner-fired and ordered so both states are honest at
every step: (1) this code ships with reads falling back to the ledger's
`language_notes` per (code, kind); (2) `nabu language --export-dossiers`
(idempotent, absence-filling, `--dry-run` previews) writes the ledger notes
— seed curation and accretions alike, provenance preserved as section
headers — out as the initial dossier files, then `bin/nabu sync
local-language` derives the records; (3) a LATER packet drops the ledger
table after parity is eyeballed (it cannot ride this one: write paths
auto-migrate the ledger on open, which would drop the notes before the
export ever ran). `config/languages.yml` is retired immediately — the
ledger already accumulated everything it seeded, and one home beats three.

**Shelf two: `local/shelves/local-library/` (P19-4)** — PDFs, scans and
scholarly articles the owner acquires: one `<collection>/` dir per drop,
each with a `manifest.yml` that is the SOURCE OF RECORD — a YAML list of
entries (`file`, `title`, `creator`, `year`, `languages`, `provenance`,
`license_class`, `tags`, `related`) shaped so `nabu ingest` can append one
mechanically. A file present but
unmanifested is UNRECOGNIZED in the discovery census (awaiting ingest);
manifested but missing is the vanished/attic story above. Unlike the
dossier shelf this one mints DOCUMENTS + PASSAGES (the full conformance
suite applies): `content_kind` stays `:passages` — "article" is document
metadata (`kind: article`, plus creator/year/tags/related, the EDH-persons
pattern), not a loader routing of its own. A PDF with a text layer extracts
via mutool (`Nabu::PdfText`, through `Nabu::Shell`) into PAGE-GRAIN
passages (`…:p12` — the page is the only citation unit a PDF keeps stable,
and the one scholarship cites); a scan that reads clean but blank is a
metadata-only document marked `text_layer: none` (queued for the HTR era,
never quarantined for being a scan); images likewise; a genuinely
unreadable file quarantines. Licensing is the shelf's point: class
`research_private` (MCP default-excluded, never redistributed), applied as
the manifest DEFAULT in one place (`Nabu::LibraryManifest`); an entry's
explicit more-open class is honored as a per-document `license_override`.
The shelf's write path is `nabu ingest FILE... [--collection NAME]`
(P19-5), through the `Nabu::LibraryShelf` gateway — ATOMIC and two-phase
since P20-1 (the GitFetch/ZipFetch prepare/complete mirror): a batch
lands whole or leaves canonical/ byte-identical. PREPARE does everything
fallible against staging only — download urls / existence-check locals
and refuse executables (mode `+x`; shelf material never runs),
sha-account (bytes already MANIFESTED anywhere in the shelf = honest
no-op; same name with new bytes = the loader's ordinary revision),
derive candidates mechanically (PDF Info metadata + a first-page sample
via the `PdfText` seam where mutool exists, filename heuristics and the
sha always), categorize — interactive field-by-field prompts with the
candidates prefilled, an invalid answer re-prompted with a one-line
reason; `--assist CMD` piping a `nabu.ingest-assist/1` JSON brief to a
suggester subprocess (the P18-7 hook pattern; bundled
`script/ingest-assist-claude`) whose answer PREFILLS the same prompts
(never lands unreviewed without `--yes`); or `--yes` + flags for
scripted drops (an invalid value fails the batch) — then REHEARSE the
collection's future manifest through the real `LibraryManifest` parser
(language tags validated with the model's own rule), so an entry the
loader would reject cannot exist. Only a fully validated batch COMMITS:
per file, copy in (never move) + append one manifest entry (a freak
append failure rolls that file's copy back); then the shelf's ordinary
sync runs and the minted urns print. Any prepare defect aborts the whole
batch — one named FAILED line per defect, the rest `aborted`, canonical
untouched, exit 1. The default collection is `inbox`, argued over a
date-based name: the collection is a FROZEN urn segment, and one visible
triage collection with one accumulating review-surface manifest beats a
manifest-per-day scatter that bakes an acquisition accident into
identity. `--shelf language CODE` is the same front door for the dossier
shelf: a THIN scaffold (front matter + context, same three modes) through
`Nabu::LanguageShelf`, then the dossier sync. Owner hand-placement plus a
manual sync stays legitimate — the census flags whatever ingest has not
catalogued.

**Shelf three: `local/shelves/local-source/` (P24-0)** — the canonical-memory
doctrine extended to the SOURCE grain: one Markdown + YAML front-matter
dossier per REGISTERED SOURCE (`Nabu::SourceDossier`,
`local/shelves/local-source/<slug>.md`) — what each shelf holds, in the
owner's words. Curated lanes: `description` (THE load-bearing field, a 1–3
sentence content description served on `nabu list` cards, the `--long`
census, and the MCP status payload by default — the owner's own library
metadata is useful context), `themes` (list), `key_works` (urn list), any
other scalar as an extra lane, free prose as the curated NOTE lane, and
provenance-headed accretion sections under the language shelf's
append-only latest-per-(slug, kind) contract verbatim. The `local-source`
adapter (`content_kind :source`, the fourth of the five loader routings —
passages, dictionary, language, source, notes) parses
dossiers into the derived `source_records` (migration 016 —
slug/kind/body/provenance, temperature 1, replaced per slug); `nabu
verify` re-parses and diffs; the P18-7 invariants' populated/files-vs-
records checks cover both dossier grains. Populated by the owner-fired
one-shot `nabu list --export-source-dossiers` (idempotent, existing
dossiers untouched): descriptions seed from the best EXISTING prose —
docs/library.md per-shelf sections and bullets, then sources.yml
standalone shelf comments — and where none exists the dossier is an
HONEST STUB that says so, never invented content. Per-source scaffolds go
through `nabu ingest --shelf source SLUG` (the language scaffold's thin
three-mode pattern, description prefilled from the registered source's
name). The dossiers are gate-checked, never generated: `rake site:check`
(the P24-0 gate rider) flags PRESENCE/MENTION drift — a registered source
without a dossier, a docs/library.md-mentioned shelf whose dossier lacks
a description, an enabled described shelf the library review never
mentions — never verbatim equality (the two registers legitimately
diverge in wording; site/library.md is covered transitively as the
printed map of docs/library.md). Exit 1 on drift, findings listed.

**The `related:` edges.** Manifest `related:` URNs become kind=`reference`
edges in the links journal (producer `library`, scope = the source slug),
refreshed by every local-library sync AFTER the load (SyncRunner →
`Nabu::LibraryReferences`, superseding the prior run — the journal always
holds the current manifests' assertions; a lost journal costs one
no-network re-sync). Edges carry no score (a manifest assertion is owner
curation, not a mined similarity); `detail` names the asserting manifest.
`Query::Links` resolves counterparts at passage grain first, then DOCUMENT
grain, so `nabu links <urn>` shows an article beside the passages it
discusses from either end. Language codes in `related:` stay document
metadata only: P19-1 minted no dossier urns, and an edge to an invented
urn would sit permanently unresolved — codes upgrade to edges if dossier
documents ever exist.

**Shelf four: `local/shelves/local-notes/` (P24-1)** — the owner's annotation
lane, scholia of one's own: curatorial notes keyed by ANY urn the corpus
knows — a document, a passage, a range, a dictionary entry (P22-2's minted
urns included). One YAML file per TOPIC (`<topic>.yml`, default `notes` —
grouping is the owner's whim), each a YAML LIST of records
(`urn`/`note`/`added`/optional `tags`) so the gateway appends one
mechanically without rewriting the owner's bytes; hand-edits are welcome
(the file is the record) and parse validates every record, naming defects
file+entry (`Nabu::NoteFile`). The gateway (`Nabu::NoteShelf`, driven by
`nabu note URN [TEXT]` — scripted with TEXT, interactive on a TTY, an
honest refusal piped; `nabu note URN` alone reads back) resolves the urn
against the catalog BEFORE any write (Query::Show's resolution, dictionary
urns included): a typo'd urn is an error naming the miss, while `--force`
records a note on a not-yet-held urn deliberately (planned material) and
such notes read "(dangling)" at render until the urn arrives. The append is
atomic with the LibraryShelf discipline: reparse-validate through the real
parser, rollback to the prior bytes on rejection. The `local-notes` adapter
(`content_kind :notes`, the fifth loader routing → `Store::NoteLoader`)
indexes topics into the derived `urn_notes` (migration 015) — temperature
1, replaced per topic wholesale, swept on full loads, rebuilt by `nabu
rebuild`; `nabu verify` re-parses the topic files and diffs the derived
rows (the dossier pattern). Render is the point: `show` prints an "owner
note (topic, date): …" footer (a document also counts its passage-note
children), `define` prints entry notes after the body, `links` shows an
owner-notes lane, `nabu note --list` enumerates (bounded, dangling urns
flagged) — and the MCP surface serves notes BY DEFAULT on
nabu_show/nabu_define (owner ruling: your own library metadata is useful
context), attached strictly AFTER the withhold gate so a note on a
research_private/restricted document is withheld with its target: a note
must never leak a withheld text's content frame. The shelf itself is class
`open` (owner-authored, the local-language argument).

**Shelf five: `local/shelves/local-lemmas/` (P84-1)** — the first
shelf at MACHINE grain: the silver-lemma enricher's raw model output.
`nabu lemma-enrich <language>` runs a local CPU lemmatizer (venv-managed
Stanza — the venv itself is a re-creatable TOOL, bootstrapped once by the
owner per docs/manual/silver-lemma-venv.md, default `~/.nabu/venvs/stanza`)
over every live passage of the lane that has NO lemma coverage, and lands
one JSONL record per passage — raw `[surface, lemma, upos]` triples plus
model/version/package provenance — in numbered shards
(`<language>/shard-NNNNNN.jsonl`, tmp+validate+rename) through the
`Nabu::LemmaShelf` gateway, the shelf's one write path. Model output costs
HOURS of compute, so the derivability law homes it here, never db/; the
campaign is resumable at two grains (the corpus-corporum mold: the shelf's
own urns are the fine grain, a checkpoint state file written at every
shard flush the coarse one). The derived product is — uniquely among the
shelves — FULLTEXT-side: `Store::SilverLemmaIndexer` projects shards into
`passage_lemmas` as tier-`silver` rows (the P26-0 tier machinery
unchanged): `lemma-enrich --index`/`--index-only` at once, and `nabu
rebuild` by itself (owner ruling 2026-12-30, superseding the 2026-08-29
one that left the projection to a hand-run command). The indexer still
only announces the shelf; the rebuild COMMAND then projects every lane
the shelf holds as the run's last stages, after the lemma rollups,
through the very pass `--index-only` runs (`CLI#lemma_index_only` — it
counts the frequencies, totals and surface forms up and re-derives the
rollup for the lane's sources), each stage priced, logged, ledgered and
fatal on failure (`Ops::SilverLemmaStages`). The incremental flavour
projects a lane again only where the run dropped its rows (a whole-index
re-derivation, or a replayed source whose slice refresh rebuilt its
rows without silver); source syncs maintain an already-armed index. The
projection lives in the command layer so the indexer and the rebuild
core keep their digests. The
projection is insert-if-absent at passage
grain: a urn with ANY existing lemma rows is skipped whole — the
never-overwrite-gold guarantee, the idempotency proof, and the ordering
contract with the annotation pass in one rule. Index-time POLICY stays
re-derivable: sources declared `lemma_dictionary_filter: true` (edr, edh —
the P79-4 trial's 75% epigraphy band, invented proper-name nominatives the
worst error class) keep a silver lemma only when the language's reference
dictionary attests it or it folds identically to a surface form; changing
the filter re-projects the same shards, never re-runs the model. The
loader lane (`content_kind :lemmas`) VALIDATES only — a malformed shard
quarantines loudly at sync/rebuild — and the gold spot-check
(`lemma-enrich --spot-check N`, the P79-4 protocol: LCS token alignment on
folded surface forms, folded-lemma agreement per source) guards the model
against drift.

The shelf's second lane is Classical Syriac (`lemma-enrich syc`), and its
worker is no model: `script/sedra_lemma_worker.rb` speaks the same line
protocol over `Nabu::SedraLemmaResolver`, an exact match of each token's
consonantal form (the search fold: vowel points, seyame and other marks
stripped) against the 65,000 word forms of the held SEDRA release
(`canonical/sedra`), answering the lexeme's headword — so a silver lemma
folds to the very headword `nabu define` looks up. A form SEDRA lacks keeps
its token with no lemma; a form with several candidate headwords keeps all
of them, each token tagged `AMBIG` (`--ambiguity first` keeps the one with
the largest SEDRA paradigm instead); a token carrying seyame is matched
first against SEDRA's seyame forms. Unlike the model lanes this output is
cheap to re-derive (about two minutes for the whole language), but it rides
the same shelf and the same owner-word projection so that one lane machine
serves every silver lemma; its records carry `license_class: "nc"` (SEDRA is
CC BY-NC 4.0), the one record field a model lane leaves unset (the shelf's
own class). The projection reads that class by the lemma layers' one
mechanism (§5): a licensed record's rows name the source that asserted
them in `layer_source_id` (the worker a record names maps to its source in
`SilverLemmaIndexer::ASSERTING_SOURCES`: `sedra` → the catalog's `sedra`
row, nc; `actib` → the `actib` module's row, attribution) and that source is listed in `passage_lemma_layers`, so every
licence-aware reader reads them as nc on the open passages they lie on. A
licensed record nothing can name — its source absent from the catalog or
looser than the record's class, or a lemma table built before the column —
is not projected (counted). The projection cache carries each row's class
and worker (projection version v3-licence). Hand-checked annotation wins by the insert-if-absent rule: a
passage that gains gold rows is skipped by the projection. When the shelf
holds several lanes, `--index`/`--index-only` project the named lane alone
(`LemmaShelf#lane`, a per-lane cache file beside the whole-shelf one) and
re-derive the lemma rollup only for the sources that lane names.

The third lane is Classical Tibetan (`lemma-enrich xct`), also no model,
and the first to read one source of its language only (`sources:` on the
lane — the Derge Kangyur, not the 4.2 M other xct passages):
`script/actib_lemma_worker.rb` over `Nabu::ActibTokenLayer` lays ACTib
v2.0's automatic part-of-speech tags (the `actib` module's pos/ layer) on
the held passages through the anchor map Nabu publishes as nabu-data
`xct/actib-anchors` (URN → ACTib volume, page, line), keeping a line only
under token parity (ACTib's forms concatenated equal the passage's letters
without whitespace) — the rest land nothing and are counted by reason
(the worker answers `null` for them and an `unjoined` tally; requests
carry the urns beside the texts, which the model workers ignore). The
lemma is the Classical Tibetan Corpus lookup (form + SOAS tag; non-verb
table, then every verb-table candidate, then the form), final tsheg
dropped; the shelf token's third slot carries ACTib's tag verbatim, and
the records carry `license_class: "attribution"` (ACTib is CC BY 4.0), so
their rows name the `actib` source in `layer_source_id`, the Syriac lane's
mechanism: the open Kangyur passages read them as attribution. It is sited on the
shelf rather than as a rebuild-time layer (the Pāli `LemmaLayers` route)
by the cost law: some 25 M tokens and 14 M index rows are a heavy
derivation, run by its own command, never by a rebuild.

**Shelf six: `local/shelves/local-dates/` (P122-1)** — the silver-lemma
mold at DOCUMENT grain: model- or tool-emitted date ESTIMATES, which cost
money or compute to regenerate and so are homed on a shelf, never db/.
`nabu silver-dates --import FILE` lands one JSONL batch through the
`Nabu::DateShelf` gateway as the next numbered shard
(`shard-NNNNNN.jsonl`, tmp+validate+rename): one record per document —
urn, `not_before`/`not_after` (signed historical years, the `Nabu::Timeline`
model), the basis label the estimator claims (`model`, …), estimator name
and version, optional confidence in [0, 1] and note. Every urn must name a
live document (`--force` shelves estimates for material not yet held); a
later estimate for the same urn supersedes the earlier one. The derived
product is CATALOG-side: `Store::SilverDates` projects the latest estimate
per live document into `document_axes` under the dedicated `axis_source`
`silver-dates` with `date_class` `silver` and precision `estimate`, the
estimator named in `date_raw` — wholesale supersede, so projecting twice is
the same rows. The projection is the OWNER's gate: `silver-dates --project`
records the ruling as shelf furniture (`.projection-armed.json`) and
projects; from then on the lane replays behind the timeline builder (which
drops every axis row) at every full and incremental rebuild,
`builders:refresh` and sync — so it survives `nabu rebuild` as a pure
function of `local/` — and `--retract` disarms and drops it, keeping the
shelf. Unlike silver lemmas the replay rides the rebuild: the lane is
shelf-sized (thousands of rows, seconds), not corpus-sized. Honesty is
structural: every upstream-promising consumer (the any-row
`--from`/`--to` window, `vocab --by-century`, source date coverage, lect
date inference, the published nabu-data document dates, the lane health
checks) excludes the lane; every primary-date pick (`nabu show`, the
documents export, `search --date-basis`, the lemma rollups' bucket) ranks
an upstream row above any estimate, so silver dates a document only where
nothing upstream does — and then always renders labeled. The shelf is not
(yet) a registered `kind: shelf` source: its integrity rides the gateway's
validate-on-read (a malformed shard fails the projection loudly, naming
file:line), not LocalFetch pins.

**Shelf seven: `local/shelves/local-model-output/` — the model-output
convention.** Minted BEFORE the first paid-model producer, so no
lane ships ad hoc: the seams every future paid-model lane composes, its
three rules FIXED (verified against two live implementations, 2026-10-20)
and only their seams Nabu's own. (1) **The cache/identity key** is
`sha256("urn|tool|prompt_version|model")` (`Nabu::ModelOutput.key`; a
component carrying the separator is refused, never escaped). Prompt
templates are versioned FILES — `config/prompts/<tool>/<version>.md`,
project definition, never edited in place once a run used them — and the
producer names its version as a LITERAL, so a bump is a visible code
change that ORPHANS the stale rows: they stop answering, stay on the
shelf, and `ModelShelf#orphans` censuses them (auditability — nothing is
deleted). A multi-stage producer gives each stage its own tool name, so
stage and tool are one identity and the recipe stays four parts.
(2) **Per-run sidecar provenance** (`Nabu::ModelShelf`, the shelf's one
write gateway): `<producer>/runs/<label>/<model>/` holds `config.json`
(written once, tmp+rename: producer, label, model, backend, the source
path, every effective param, and per stage the FULL verbatim prompt with
its version and sha256), an append-only `costs.tsv` (stage, unit, usd,
backend — one row per PAID call, flushed and fsynced per call, so a run's
spend survives any interruption) and an append-only `outputs.jsonl` (the
key, its four recipe parts, the output — the cache). Reopening the same
(producer, label, model) with the SAME identity resumes the run (finished
units answer from the cache); a different identity there is a refusal —
a run is never overwritten — so a rerun under a new model is a SIBLING
directory under its label by construction. A kill mid-write tears at
most the row in flight: the reader reports a newline-less tail instead of
parsing it, and the next append on resume sets it aside to `torn.log`
first (audit) so no row is ever glued to a fragment. (3) **The budget
table** is instance state — `local/config/model_budget.yml`, keyed
`YYYY-MM` → {spend_usd, cap_usd}, written through `Nabu::ModelBudget`
(tmp+rename; the shed-acceptance write-through pattern): the owner's cap
via `nabu model-budget --cap USD [--month YYYY-MM]`, the spend booked
from each call's REAL usage. FAIL-CLOSED: a month without a cap refuses
every paid call. **The check order lives in ONE place**, `Nabu::ModelCall`
(no producer re-implements it): key → shelf lookup (a hit answers with no
call, no cost row and no budget touch — even over the cap) → budget check
→ the backend call → the costs.tsv row → the spend booking → the output
row. Costs are booked BEFORE the output so money spent is never
unrecorded (a kill between them re-pays one call on resume, never hides
one). The backend is any object with `#name` and `#complete(prompt:,
model:)` returning text plus usd — the seam tests drive a stub; a real
backend (and any gem or HTTP decision it carries) is the first
producer's own change. Like local-dates, the shelf is not a registered
`kind: shelf` source; a lane's derived product (a projection, an index)
is a separate owner-armed step over it, the silver-dates mold.

**Shelf eight: `local/shelves/local-meter/` (P152)** — the silver-lemma
mold at PASSAGE grain for metre: the scansion lane's machine verdicts on
Greek and Latin dactylic verse. `Nabu::Scansion` syllabifies a line and
assigns each syllable only the quantity the text licenses — position (x z
ζ ξ ψ double; Latin intervocalic consonantal i double), diphthongs, the
Greek long/short letters, the marks that fix a dichronon (circumflex, iota
subscript, macron/breve) and the accent laws (antepenult acute or penult
circumflex ⇒ short final; acute on a long penult ⇒ long final), Latin
vocalis ante vocalem (minus proper names and closed exception lists),
elision (Latin applied; Greek already written); muta cum liquida and epic
correption are anceps, and so is every open syllable the rules cannot
know. A line SCANS only when exactly one of the 32 hexameter / 4
pentameter templates fits (the pentameter's central diaeresis is hard);
a tie goes first to the hexameter LAWS (fifth-foot dactyl, a main
caesura), then — Latin only — to the textbook final-syllable DEFAULTS
(-o -i -u -as -es -os long, -e -us -t -r short), and the record names
which (`basis` unique / laws / defaults). Anything left — no fit, a tie,
a foreign script, a passage too long to be a line — is UNSCANNED with its
reason, never guessed. `nabu scan-meter --run [--lang] [--source]
[--urn]` (`Nabu::MeterScan`) walks the scope's live lat/grc documents and
admits a DOCUMENT as verse only when at least half its passages scan (the
first 50 all failing end it early) — so an accidental hexameter in prose
never reaches the shelf — and lands through the gateway one record per
passage (urn, the passage's `content_sha256` at scan time, the verdict,
scanner + version, generated_at) or one gate record per non-verse
document, in numbered shards (tmp+validate+rename). Resumable and
delta-only: a passage whose latest record carries the current scanner
version and its current sha is done. **Why a shelf (the cost law,
measured 2026-11-02):** the scanner runs ~13,300 lines/s, but the full
pass reads the catalog's ~6.8M lat/grc passages across ~284k documents;
two read-only samples of the campaign's per-document work (400 and 3,000
random documents, no shelf writes) extrapolate to 23 and 6 minutes — the
spread is page-cache temperature on a 121 GB catalog. That straddles the
law's ~15-minute line rather than clearing it, so time alone does not
decide; the lane is homed as heavy-derived anyway because (a) it is the
silver mold — machine output whose projection is the OWNER's gate (the
2026-08-29 silver-lemma ruling), which a rebuild stage could not honor;
(b) a cold-cache full read of the Greek/Latin corpus is exactly the stage
the rule "the rebuild pipeline never inherits a new hour-class stage"
guards against; and (c) homing the scanner outside db/ keeps scanner-rule
edits out of every derivation digest (`scansion/`, `scansion.rb`,
`meter_scan.rb` are excluded from the shared core on the mined-layers
footing; only the projection is builder code). If the owner rules it
cheap instead, the campaign can become a builder-pass stage unchanged.
The derived product is CATALOG-side: `Store::SilverMeter` projects the
latest scanned record per live passage into `enrichments` (kind `meter`,
model `nabu-scan`; payload `grade: "silver"`, the basis, the scanner
version and the scanned sha, in each language's gold vocabulary — Latin
pedecerto codes `H`/`P` + "DSDS" / "DS-|DD-", Greek hypotactic names +
the word-grouped `-uu --` pattern — so `search --meter` reaches both)
and SKIPS every passage carrying any gold meter row (never over gold) and
every record whose sha no longer matches the held text (stale). The
projection is the owner's gate: `scan-meter --project` arms the shelf
(`.projection-armed.json`) and projects; from then on the lane replays
wholesale in every builder pass — full and incremental rebuild,
builders:refresh — behind the gold producers, and a sync re-projects
after a gold meter producer moves and drops rows whose text a re-parse
moved; `--retract` disarms and drops, keeping the shelf. The flag rides
every surface: `show` prints "(nabu-scan, silver — machine scansion)",
`nabu_show` adds `grade: "silver"` (gold keeps its three-key shape),
`search --meter` names the producer "(silver)", and gold outranks silver
wherever one row is picked. Staleness is visible: the bare `scan-meter`
census and `nabu health` (`silver_meter_layer`: info when current, soft
when an older scanner version produced records or a sampled scanned text
moved, naming the owner-fired re-run) report the shelf's age and drift.
Like local-dates, the shelf is not a registered `kind: shelf` source; its
integrity rides the gateway's validate-on-read.

**Validation against the held gold (2026-11-02, `nabu scan-meter
--validate`, nabu-scan/1).** The scanner was run over every passage the
held meter gold covers — 148,218 dactylic lines (pedecerto Latin H/P,
hypotactic Greek), reading the HELD Perseus text, so edition differences
from the gold's own text count against it — with feet compared line by
line (hexameter feet 1-5, the pentameter's first hemiepes) and the meter
the scanner's own finding. The rules were developed on a DECLARED dev
slice (Aeneid 1, Amores 1, Iliad 1 — 1,778 lines) and never tuned on the
held-out rest. Held-out, agreement over ALL gold lines (unscanned counts
as a miss) / coverage / precision over scanned lines: Latin hexameter
87.7% / 93.4% / 93.9% (102,389 lines); Latin pentameter 90.7% / 95.8% /
94.7% (16,864); Greek hexameter 94.6% / 95.5% / 99.1% (27,021); Greek
pentameter 93.4% / 94.0% / 99.4% (166). On the dev slice: Latin
hexameter 88.0 / 92.3 / 95.4, Latin pentameter 95.8 / 97.7 / 98.1, Greek
hexameter 95.3 / 95.3 / 100.0 — within two points of held-out except the
Latin pentameter (Amores 1), which runs five points above it: the dev
slice flatters the elegiac rules somewhat, and the held-out number is the
one to quote. Per basis, Latin
precision is unique 94.2%, laws 94.8%, defaults 91.7% — the defaults tier
is the weakest and says so on every record. Greek syllable quantities
agree with hypotactic on 99.9% of 384,234 compared syllables. The misses
are the documented blind spots: synizesis and Greek proper-name
quantities (most Greek no-fits), and in Latin the open syllables of
native words whose natural length only a lexicon could supply (the
ambiguous residue) plus edition variants.

**What this does not change.** The ledger keeps runs/pins/probes/revisions;
the links journal keeps batch edges; `nabu language`'s command surface is
unchanged. Future local shelves follow the same pattern: files + manifest +
adapter + one sanctioned write gateway, with `nabu ingest` as the shared
intake front door.

## 17. The nabu-data production rail (P50-W1)

Nabu's derived knowledge also publishes OUTWARD: the separate public
repository nabu-data (github.com/arvicco/nabu-data) holds derived datasets —
CSV in CLDF nomenclature plus Frictionless Data Package v2 manifests — and is
100% passive data. ALL production code lives here, in `lib/nabu/data_build/`,
behind the `nabu data` command family: `data list` is the self-documentation
surface (every registered feature with slug, status, tier, anchoring, inputs,
rationale, and recommended maintenance — the census IS the roadmap, planned
features included), and `data build <lang>/<feature> --into PATH` writes one
dataset directory into the owner's nabu-data working clone. The rail writes
files and NEVER runs git operations there — publishing is the owner's act.

Honesty is the load-bearing property: canonical inputs are named by sha
before anything builds (a git cone must be porcelain-clean or the build
refuses — the §"derivation fingerprint" weak-identity doctrine hardened from
"never skip" to "never publish"), and each manifest carries a namespaced
`nabu` block with the derivation inputs, the builder's recipe, and a
fingerprint that changes iff inputs or recipe change. Builders are read-only
on `canonical/` and the catalog. The full producer-side contract (Feature
fields, manifest anatomy, CLDF column rules, the ID discipline) is
docs/nabu-data.md; its feature census is drift-guarded against
`Nabu::DataBuild::REGISTRY`.

Because the rail is producer-only — it reads the catalog and writes external
files, influencing nothing Nabu stores — `lib/nabu/data_build/` is excluded
from the shared derivation-core digest (owner ruling D50-b): a data_build
packet must not read every source's fingerprint dirty. A purity guard test
pins the assumption — no derivation code may reference `DataBuild`; the
inverse direction (data_build consuming the rest of Nabu) stays free.

The CONSUMER side (P51-W6, widened P54): the published repo is itself a
registered `kind: module` source — `nabu sync nabu-data` lands it under
`canonical/nabu-data/`, and four read seams in shared core consume the
published files back, all in the same posture (feature-detected at query
time via `load_default`, absent file = lane off with byte-identical
behavior, NO catalog table, NO migration — the lila shape):
`Nabu::FormLemma` (san/form-lemma → define's Sanskrit expansion),
`Nabu::TibetanWords` (xct/segmentation token counts train the shared-core
`Nabu::TibetanSegmenter` — promoted out of data_build in P54-1, so it DOES
participate in the derivation digest — serving `show --segmented` and
`search --words`), `Nabu::VerbLemma` (xct/verb-lemma → define's
Tibetan verb lane), and `Nabu::LanguageDossiers` (mul/language-dossiers
→ the language card's overlay, beneath the instance's own curation).

Three of define's whole-file fallbacks — the Sanskrit form→lemma file
(36 MB), the LiLa lemma bank (`Nabu::Lila`, 72 MB of Turtle) and the
Tibetan verb table (`Nabu::VerbLemma`, whose Wylie shape gate admits any
word in Latin letters, about 0.4 s a parse) — are also precompiled
(`Nabu::Query::FormTables`): each is parsed once into an indexed table of
`db/form-tables.sqlite3`, keyed by the resolver's own fold, and a lookup
is one indexed read instead of a whole-file parse. The file
is derived (f(canonical) only — no catalog read, no migration) and
self-stamped: each lane's meta row records the derivation version, a
named digest of each code file that shapes that lane's rows (the build
and row layout in `query/form_table_rows.rb`, `normalize.rb` with the
script modules it requires, and the lane's own resolver — not the
reader's lookups and hints in `query/form_tables.rb`, so a merge
touching only those stales nothing) and the source file's size and
modification time, and a reader serves a lane only while that identity
matches the live one. An absent or stale lane falls back to the
whole-file resolver and the card says so in one line, naming for a
stale lane what moved (`note: the Latin form table (LiLa) is stale
(normalize.rb moved since it was built) — … bundle exec rake
builders:form_tables builds it`). Builds
run where their inputs move: the close of both rebuild flavors
(`Ops::RebuildEntry.form_tables!`), `builders:refresh` (stage "form
tables"), `rake builders:form_tables[force]` alone, and the post-sync hook
of `nabu-data` and `lila`; each rebuilds only the lanes whose identity
moved. Because the identity covers every input, the file sits outside the
derivation fingerprint: building or reading it changes no source stamp.
The same file holds the published Greek, Old Norse and Old Irish
form–lemma tables (`Nabu::Query::PublishedFormLemma`: grc, non and sga
form-lemma, one row per folded form, lemma and word class), self-stamped
the same way under their own code digest and built by the same paths.
They answer `nabu lemma FORM` beside the corpus, and the Greek table's
AGDT word classes give `keywords` its Greek function-word rule
(`Query::WordClasses`). The Hebrew table is not read: its lemma column is
the Strong's number, not a citation form.
A fourth lane holds the Greek lemma bank (`Nabu::Ligre`, the LiGre
dump, 27 MB, about 8 s a whole parse): define's Greek fallback (a
spelling that is a written variant of a bank lemma reaches the lemma's
entries "via LiGre"; a word the bank knows and no dictionary holds is
answered with the bank's record). Its whole file is too slow for a card,
so an absent or stale Greek lane is skipped, not read, and the card says
so in one line; the post-sync hook of `ligre` builds it.

The remaining features are single-truth projections:
their internal consumers read the same upstream truth the builders
flatten, so they are one-way by design. Producer rail and consumer seams
never touch — the loop closes only through a public commit.

## 18. The research exporter — matrices out, licenses named (P121-1)

`nabu export <table>` answers the bulk question without raw SQL: each
table is one DOCUMENTED query (`lib/nabu/export/`) streamed to CSV (default)
or JSONL (`--format jsonl`) under the gitignored `exports/` at the tree root
(`--out DIR` elsewhere). Beside every data file the frame
(`Nabu::Export::Writer`) writes `<table>.manifest.yml`: generated_at, the
filters applied, the row total, every column with its one-line
description, the data file's sha256, and — the load-bearing part — every
source drawn on with its effective license class and row count. Default
exports include everything (local research use); `--license-class
open,attribution` keeps only rows whose EVERY draw is in the list, which is
how a redistributable set is cut, and the manifest proves what it drew on
either way. A `license_class` column rides in each documents row; a links
row carries both endpoints' classes, and an edge survives the filter only
when both are allowed (an endpoint the catalog cannot resolve cannot be
vouched for and drops out).

The tables are registered by name in the explicit `Nabu::Export::TABLES`
map — a further table is one file under `export/`, one registry line, and
one `ExportCLI` command, against the contract stated in `lib/nabu/export.rb`
(NAME, SUMMARY, columns, filters, each_row, notes):

- `documents` — one row per live document, urn-ordered: urn, source,
  language, title, effective license, live passage count; `--with-axes`
  adds the resolved lect (the §15a materialized facet; the bare code where
  no row exists, NULL on a catalog that never materialized), the held
  script (the lect id's `~` segment) and the artifact script, the date
  envelope, place (name, ref, coordinates), and the genre and kind facets
  (multi-valued facets sorted and `|`-joined). The envelope is ONE row's
  bounds, never a fabricated hull: the primary dated document-grain
  timeline row (ranked by class — composition, lifetime, artifact,
  attributed, edition, then silver — then earliest; the row `nabu show`
  renders), with its precision, minting lane, verbatim upstream string, and
  date class — `artifact` (the source's own date of the object; migration
  034's NULL, stored explicitly since migration 059), `attributed`,
  `composition`, `lifetime` (the author's life span, never the work's
  date), `edition`, or `silver` (a §16 estimate, the envelope only
  where no upstream row dates the document). `--source`, `--lang`, and
  `--from`/`--to` (CatalogJoin's
  window rule, conventions §11, so export and search agree on a window) filter.
- `links` — the §15 journal's edges in id order: kind, endpoints, score,
  detail, the run provenance (run id, producer, scope, code version), and
  each endpoint resolved through the catalog at passage, document, then
  dictionary-entry grain to its source and license; `--kind` filters,
  `--dated` adds both endpoints' envelopes. Two databases, no ATTACH — each
  page of edges resolves its urns with one batched catalog read per grain.
- `align` (P145) — verse pairs off the §10 alignment hub: per attested
  ref, the base witness (the registry's first, or `--base`) against every
  other attesting witness, each side with its passage urns, the refs its
  sentences cover, text, source and effective license; a ref the base
  lacks yields no pairs and is counted, never re-pivoted. REF is `nabu
  align`'s grammar; no REF walks the whole `--work` chapter by chapter off
  the ref index (`Export::AlignHub`, shared with `collation`).
  `--with-morph` adds each side's stored gold tokens — form, lemma (the
  LemmaKeys registry), feats decoded through the morph façade
  (`Query::MorphFacets`), the token's own citation — JSONL by default;
  silver lemmas are not carried. A pair draws on both sides' licenses.
- `collation` (P145) — the `align --collate` apparatus as rows: per
  anchor ref, every attesting witness's reading with its urns, its
  (language, script) cell, its role (base / variant / uncollated), the
  variant's apparatus against the cell base, and its source and license;
  a variant quotes its base, so it draws on both.
- `passage_sample` (P145, `export passages --stratum ...`) — a stratified,
  seeded passage sample: cells by language / century (the exported
  envelope's midpoint — a sampling cell, so a document the count by
  century places in no century, `Store::CenturyPlacement`, still falls
  in its midpoint's cell; placing it nowhere here would need the strata
  rebuilt with that rule) / script (ScriptCheck over the held bytes) /
  source, NULL its own cell; EQUAL allocation by default (`--per-cell`,
  100 — a proportional draw only reproduces the library's skew) or
  `--proportional TOTAL` (largest remainder); bottom-k under
  sha256(seed:urn), so a seed redraws the same urns over the same library;
  each row carries cell population, sampled count and the
  inverse-inclusion weight. The draw reads the prepared strata
  (migration 073, `passage_strata*` above) and answers in seconds: a cell
  of more than 2,000 passages is drawn from its uniform pool of 2,000, so
  for such a cell a seed's sample differs from the one the full scan
  draws (before migration 073 every draw was the full scan's) and two
  seeds' samples overlap more than draws from the whole cell would; a
  smaller cell draws exactly the full scan's sample. Absent or stale
  strata, or a quota above 2,000, fall back to the full scan, said on
  the command's last line and recorded in the manifest notes (`draw`). `--exclude-ocr` reads the one machine-readable OCR marker the
  catalog carries — document metadata `text_nature` machine-ocr /
  uncorrected-ocr, stamped by the scan-shelf adapters and openiti, and
  machine-htr (uncorrected Transkribus HTR: noscemus); the non-excluding
  labels corrected-ocr (madurai, eltec-srp: upstream states the
  correction), ocr-origin (peshitta: OCR origin, correction unstated) and
  htr-corrected (grand-tour) ride through — and `--exclude-source` covers OCR-derived
  sources that carry no flag. `--exclude-unproofread` reads the
  ProofreadPage levels the wikisource adapters already record (no stamp
  of its own): a document whose metadata `proofread.lowest_text_level`
  is 1 ("Not proofread") drops whole; on the per-page sources
  (ban-wikisource, passage annotation `quality`) a level-1 page drops
  alone; text without ProofreadPage data rides.

Streaming is keyset paging (urn for documents, id for links) with one
batched read per page per concern, so memory is constant at library scale;
the files land through a staging name and rename, and two runs over the
same catalog are byte-identical but for the manifest's generated_at. The
exporter is READ-ONLY on every database (the catalog opens read-only) and,
like `data_build/`, sits outside the shared derivation digest — producer
code that writes files nobody derives from; the purity scan in
`derivation_fingerprint_test` keeps it that way. The passage stream (P4-3)
is the family's default command: `nabu export --format plain|jsonl` is
unchanged and means `nabu export passages`.

## 19. The paced-crawl rail: multi-segment sources (P167)

Some sources are too large or too politely rate-limited to fetch in one
sync: a census of ids (a bibliography, a catalogue, a listing) is crawled
a SLICE per sync, at the upstream's committed pace, over many phases. Each
such adapter used to hand-roll the same machine — census, held set, ledger
of terminal refusals, slice budget, pacing, timeout retries, a prose notes
line — and the prose line could not tell a slice burning through a
refusal desert from a stalled crawl. `Nabu::PacedCrawl`
(`lib/nabu/paced_crawl.rb`) is that machine, built once; an adapter
configures it.

**The contract.** A lane declares a `PacedCrawl::Spec`: its name, ledger
file, terminal classes (`:denied` / `:empty` / `:timeout` → ledger class
names, optionally refined by `subclasses` — further classes per status,
which an `Outcome` names through its `ledger_class`, so an upstream with
two kinds of refusal keeps them apart), delay, slice, timeout policy
(attempts, doubling backoff) and a
`Schedule` (cadence, slices per phase, consecutive zero-yield slices that
stop a chained run — the declaration the phase slate reads; slices per
phase is an upstream-politeness CAP, never a quota). The phase's crawl
plan is generated from these declarations, never hand-assembled: `rake
"rail:plan[BUDGET_MINUTES]"` (`Nabu::Ops::RailPlan`) reads every
registered adapter's Schedule and each source's measured slice time (the
newest complete `sync` step in the ledger's stage timings — fetch through
load), and prints parallel lanes (one per source, slices sequential within
a lane) sized so the longest lane fits the budget, ending in `lane <slug>
step N: <command>` lines a chain runner parses and one `chain <slug>:`
line per lane (the steps joined by `&&`). Every step is `rake
"rail:step[SLUG]"` (`Nabu::Ops::RailStep`): the sync between two offline
diagnoses of the source's paced lanes, exiting 3 — stopping the lane —
when the step held nothing new or left nothing selectable (per-iteration
yield, never a replay of the same empty slice). Sources whose crawl
ledger's persisted last slice already records the cone's end are skipped
and listed; so are sources whose Schedule declares `suspended: "<reason>"`
(a parked lane — the ratified posture of a crawl waiting on upstream,
listed with its reason; `rake boards:check` cross-checks the acquisition
board's rail-roster SUSPENDED rows against these declarations, both ways,
and a suspended source owes no rail slices). A Schedule declaring
`parked: "<reason>"` parks the lane on the operator's word instead of
upstream's state (a cone decision pending, a crawl stopped by ruling):
skipped and listed the same way, owing no rail slices in
`rake boards:check`, refused a start and shown "parked" in the run
roster until the declaration is lifted. An adapter supplies
three lambdas: `universe` (the ordered census ids — order IS crawl order),
`held` (id → payload already on disk) and `fetch_one` (id → an `Outcome`
of `:ok` / `:denied` / `:empty` / `:timeout` with its evidence,
`{http_status:, body_head:}`; `:ok` means the lambda stored the payload).
One id upstream cannot serve now is not a failure of the read (THE
UNSERVED RULE, below): `fetch_one` answers `:unserved`, or raises a
FetchError naming a per-item HTTP 5xx / 404 / 410, or a ParseError for a
body that will not read. Any other non-terminal failure (a refusal the
lane leaves unmapped, a 429, the network, anything outside `fetch_one`
such as the index) raises out and aborts the slice; the crawl is
resumable.

**What the engine owns.** `Engine#slice!` selects universe − held −
ledgered in census order, re-checking `held` at fetch time; spends ONE
budget — every asked id costs one unit whatever it answers, so the budget
bounds a slice's wall time (the politeness unit) and a refusal-burning
slice is progress when the frontier moves; sleeps the delay between every
two requests (clock and sleeper are injectable); retries a timeout with
doubling backoff, then ledgers the timeout class; and writes the ledger
atomically (tmp + rename) after every terminal answer, so a killed slice
resumes where it died.

**The ledger** keeps the mold's shape — one sorted array of ids per class
(`{"denied": [...], "empty": [...], "timeout-stuck": [...]}`) — and adds a
`last_slice` section holding the last report, so an offline surface can
project the crawl without crawling. A ledger from before a class existed
reads that class empty.

**Releases** hand ledgered ids back to the crawl when the rule that
ledgered them was wrong (a page test that rejected real pages):
`Engine#release!(class) { |id| … }` removes the ids the block selects and
writes the ledger atomically; the next slice asks them in cone order. A
lane declares a one-time rule as a `PacedCrawl::Release` (marker name,
class, selector, progress note) on its Engine; every `slice!` runs the
pending ones first, so a sync and a running crawl behave the same, and
building the engine writes nothing. A rule that ran is recorded under the
engine-owned `released` section of the same ledger file (beside
`last_slice`, outside every codec) and never runs again — a page truly
empty upstream is ledgered again by the slice that re-asks it and stays
ledgered. A release outdates a persisted `last_slice` in place
(`reopened`, its counts re-read), and `PacedCrawl.cone_done?` — the one
exhaustion rule the run roster and the rail plan read — answers false for
a reopened report or while a declared release is pending
(`Engine#pending_releases`, a ledger read).

**The slice report** (`PacedCrawl::Report`, returned structured and
rendered by `#lines` into the fetch notes) prints on every path: the
reconciliation triple `census = held + ledgered + remaining` (or a LOUD
`RECONCILIATION MISMATCH` when an id is both held and ledgered), frontier
position and movement, per-class deltas and stuck ids, refusal samples
quoted verbatim (status + first body bytes), and requests / elapsed / pace
with a slices-to-end estimate. A zero-yield slice classifies itself and
leads its report with `ZERO-YIELD SLICE [<class>]`:

- `all-refused` — per-id refusals; the frontier advanced through a refusal
  stripe and the ledger is the slice's yield. On a fully refused slice the
  engine spends up to six look-ahead probes at slice × 2^k ids past the new
  frontier to estimate where servable text resumes and what reaching it
  costs at the current pace.
- `upstream-refusing` — the engine's ONE re-probe of a held id (the nearest
  before the frontier) was refused too: a wholesale block, not a desert.
  (A uniform refusal status alone cannot discriminate: a per-id desert
  answers a uniform 403 too.)
- `cone-exhausted` — nothing left to select: the honest end.

**The block rule — a whole-site block never costs pages.** A refusal is
ledgered at once (a killed slice resumes with what it learned), and a
ledgered id is never asked again: right when the refusal is about the page,
wrong when the whole site was refusing everything. So the re-probe also runs
when a slice that yielded ENDS on a run of refusals (a block that began
part-way through the slice; one extra request, outside the budget), and
whenever the re-probe is refused the slice is classed `upstream-refusing`
whatever it yielded first, and the engine hands back the refusals the block
made it write — the slice's trailing run of refusals (every refusal when
nothing answered) — taken out of the ledger in one write, so the next slice
asks those pages again. The report names the count (`handed_back`, also in
the persisted `last_slice`; a yielding slice's report leads with
`UPSTREAM-REFUSING SLICE`). Refusals while the re-probe answers — per-page
refusals, an `all-refused` stripe — stay ledgered, as before. The rule is
the engine's, for every lane, with no per-lane switch (the outage breaker
stays the opt-in for answers a lane knows to mean "down"); a page handed
back wrongly costs one repeated request and is ledgered again if upstream
truly refuses it. Because a handed-back slice does not move the frontier,
every multi-slice runner (the chain, the trickle runner) STOPS at once on an
`upstream-refusing` slice (`PacedCrawl.refusing_reason`) instead of
re-asking the same pages into the block until the zero-yield budget runs
out. `nabu runs blocks` (`Ops::BlockReview`) lists the slices written
before this rule that the evidence on this box proves were blocks — the
trickle logs' `SLICE … [upstream-refusing]` blocks and each lane's persisted
`last_slice` (a sync's earlier slice reports went to its terminal only) —
with the ids still ledgered in the span each one's frontier crossed
(`Engine#ledgered_span`; UNPROVEN when the span holds more than the slice
refused). It only reads: handing those refusals back is a separate,
deliberate release (`PacedCrawl::Release` on the lane).

Two states are bookkeeping bugs and RAISE instead of reporting:
`SelectionEmptyError` (selection offered nothing while ids remain) and
`FrozenFrontierError` (an asked id is still selectable after the slice — a
crawl that would re-offer the same ids forever). The re-probe and the
look-ahead go through `fetch_one` and count in the request tally, never
against the slice budget; a probe's refusal is not ledgered (the frontier
reaches it in order). `Engine#diagnose` computes the same census
arithmetic, frontier and last slice offline — `universe` and `held` only,
no request.

**Conformance.** `test/support/paced_crawl_conformance.rb` pins every lane
through an engine factory driving its REAL wiring (its census file, its
held rule, its transport stubbed): held never re-fetched, the one budget,
ledgered never retried, resume from a kill, the idempotent re-slice, every
zero-yield class, the block rule (a slice refused whole leaves the ledger as
it stood; a block begun mid-slice hands back its trailing run; per-page
refusals while the re-probe answers stay ledgered), both raising bugs, the
report shape and the persisted `last_slice`, the offline diagnose and the
declared schedule. The engine's
own test drives the same suite with an in-memory fake.

**Citizens.** ndl-kotenseki's book crawl is the first (the `BOOK_CRAWL`
lane, `.ndl-crawl.json`); its NDL Search bib crawl keeps its own batch
mechanics for now — its unit is an SRU batch of PIDs per request, which
the one-id `fetch_one` contract does not model. Since then:

- wellcome — the `ZIP_CRAWL` lane, `.wellcome-crawl.json`; its 404
  "missing" and non-zip "malformed" ride as `subclasses` of denied and
  empty; a 429 stops the slice and the notes carry the offline diagnosis.
- damos — the `ITEM_CRAWL` lane, `.damos-crawl.json` (the pre-engine flat
  ledger reads and writes back byte for byte); its fourth class,
  `server-error`, once held a lone persistent 5xx (upstream's answer for
  a missing id) for good; it is now the lane's `unserved_from` class, its
  ids handed to the engine's unserved record. It is the first lane to arm
  the outage breaker (`outage_statuses: [:timeout]`, `outage_run: 3`,
  replacing its hand-rolled `OUTAGE_RUN`); a tripped breaker still aborts
  the sync. A sub-threshold staged timeout run still open at slice end
  stays unledgered and is re-asked (the hand-rolled crawl committed it).
- korpus16 — the `PAGE_CRAWL` lane, `.korpus16-crawl.json`: one id per
  reading page, the bare book id being its page 1 (the sizing request)
  and `<book>:<n>` the pages its pager names once page 1 is held, so the
  universe grows as page 1s land; the engine fixes a slice's selection at
  its start, so a sync re-slices with the budget left while a slice
  sized new pages. 403/404/410 ledger `refused` (a refused page 1 refuses
  the book), a 200 that is no reading page `not-reading`, a timeout
  `timeout-stuck`; a 429 is the clean stop. Its `LedgerCodec` keeps the
  hand-rolled shape (`{"books": [...], "pages": {book: [n]}}`) for the
  refused class, the new classes flat beside it.
- mdz-protestant — one lane per seed object (named by its bsb id), run in
  seed order under one per-sync budget, all sharing `.mdz-crawl.json`:
  each lane's `LedgerCodec` owns only its object's entry in the
  per-object class maps (`{"missing": {bsb: [pages]}}`, the hand-rolled
  shape, beside `denied`/`empty`/`timeout-stuck` maps), every other object
  passing through. A 404 is `missing` (a subclass of denied), 401/403/410
  `denied`, an empty 200 `empty`. A 429 is the clean stop, and so is the
  quota floor: the answer whose rate-limit header reads `RATE_FLOOR` or
  less is kept, and the next ask — in any lane, the quota being the
  API's — halts without a request. The lanes share the top-level
  `last_slice` (the last lane to slice writes it).
- ebl — the `BATCH_CRAWL` lane, `.ebl-batches-crawl.json`: the refresh of
  a source held from a frozen snapshot. One id per API batch (the eBL
  retrieve-all `skip`, 1000 fragments an answer, minutes per answer),
  the census the first batch's `totalCount` (the crawl-list hook fetches
  that batch), each answer kept byte-verbatim under `refresh/batches/`.
  It declares its answer time (`answer_seconds`), arms the outage
  breaker on timeouts (a gateway dropping a slow answer reads as one),
  and loads only at its end (`periodic_load: nil`). Discovery reads the
  snapshot and the held batches together, a batch's copy of a fragment
  winning, so a partial read refreshes and never drops.

Off the rail, by shape rather than by queue:

- nb-no and vakk crawl a multi-stage tree per census id (nb-no: the item
  record, then its ALTO list, then every page the list names; vakk: the
  info page, the first reading page, then every page its selector
  names). The page ids are unknown until an earlier stage lands, the
  slice budget counts requests across all stages, and the ledgers are
  keyed per item (`{"items": {id: reason}, "pages": {id: [tails]}}`,
  `{"texts": [...], "pages": {href: [names]}}`) — not one id per
  `fetch_one`, not class arrays. They keep their own mechanics.
- blbooks is not a crawl: two sha-pinned period tarballs through
  ZipFetch, no slice, no ledger.
- ctilc — no slice and no refusal ledger: one listing-driven pass fetches
  every missing work, and any non-200 aborts the sync; there is no
  terminal answer to ledger.
- lotsawa-house — `LotsawaFetch`'s text crawl is the tail of a full
  catalog walk inside a prepare!/complete! retention contract: no slice,
  no ledger (a 404 is censused and re-asked every sync, feeding the
  systemic-miss cap).

`runs roster` (and `rake trickle:status`) closes with these four in a
block of their own — "paced, not runnable here", each with its reason
(`RunRoster::OFF_RAIL`) — so the roster names every known paced long
run, and `runs roster SLUG` for one of them says how it is read.

**The v2 engine capabilities** (additive; a lane that declares none of
them behaves exactly as before — the damos, korpus16 and mdz-protestant
migrations above are their first riders):

- **Clean stop.** `Outcome.halt(reason:, evidence:)` — upstream's "no more
  for now" (a 429, a quota floor read off a good answer's header). The
  slice ends at once: no further id, no re-probe, no look-ahead (a halt
  answered to a probe ends the probing the same way). The id is never
  ledgered, never counted refused, and stays selectable; the slice
  classifies `clean-stop` (its own label, not a zero-yield pathology),
  the report leads with `CLEAN STOP at <id>: <reason>` and its evidence
  verbatim, and the Chain stops the run naming it.
- **Ledger codec.** `Spec#codec` — `load(raw) → {class => Set}` and
  `dump(classes, raw) → doc`, where `raw` is the previous on-disk document
  minus `last_slice` (which the engine keeps owning at the top level).
  Sections the codec does not own pass through every write. The default
  `FLAT_CODEC` writes today's flat shape and passes foreign top-level
  containers through (a `pages` map, an array of a class the lane does not
  declare); a bare top-level scalar is not a section and is dropped.
- **Outage breaker.** `Spec#outage_statuses` + `outage_run` — an answer of
  an outage status is STAGED off the ledger; it commits (one write) when a
  later id in the slice answers otherwise (upstream alive — the failures
  were real). `outage_run` consecutive staged answers end the slice
  (`outage-abort`): the run is dropped unledgered and re-asked next slice,
  everything committed before it stands, the report says
  `OUTAGE ABORT: …` with the last evidence, and the Chain stops the run.
  A run still staged when the slice ends (budget spent, or a halt) stays
  unledgered too and the report names it (`OUTAGE STAGE: …`); a kill
  mid-stage loses only the staged items.
- **The unserved rule.** One id upstream cannot serve now never stops a
  read: a `:unserved` answer, or what `fetch_one` raised for that id (a
  FetchError naming HTTP 5xx / 404 / 410 — `PacedCrawl.unservable_status`
  reads RedirectFollow's words — or a ParseError), is asked once more
  after the lane's delay, then RECORDED in the engine's own ledger
  section `unserved` (`{id => {http_status, at, since, note}}`, outside
  every codec; old readers pass it through) and the read goes on. It is
  no verdict: the FIRST slice of every engine (the next sync, the next
  crawl run) hands every recorded id back to selection, and a second
  failure keeps the first date and counts toward no breaker. A 200 that
  is not the page (no text block, no payload) belongs here, never in a
  class ledgered for good. Fresh unservable ids are staged like outage
  answers (committed when a later id answers, or at the slice's end);
  `UNSERVED_RUN` (3) of them with no live answer between, or more than
  `UNSERVED_MAX` (5) in one slice, end the slice as an outage abort with
  the staged run dropped unrecorded — the thresholds the two readers
  mended per lane before the rule used. A lane's older `server-error`
  class is named in `Spec#unserved_from`: its ids read as recorded and
  the class reads empty. The record counts in the reconciliation (the
  breakdown shows `unserved n`), the report names it (`NOT SERVED
  upstream: …`), and an `upstream-refusing` slice hands its records back
  with its refusals. Proved for every paced lane by the conformance
  suite's UNSERVED LAW (`test/support/paced_crawl_unserved_law.rb`; a
  lane outside the full suite runs it over its real engine through
  `PacedCrawlUnservedWiring`).
- **A dropped wire is asked again.** One shared rule, `Nabu::DroppedWire`
  (`lib/nabu/dropped_wire.rb`, requiring nothing; outside the derivation
  fingerprint's shared core with the rest of the fetch transport, so an
  edit to it dirties no stamp), says what a dropped or
  stalled wire is: a timeout, a reset connection, a broken pipe, a stream
  that ended early in every wording Ruby, OpenSSL and Faraday give it
  ("end of file reached", `EOFError`, "SSL_read: unexpected eof while
  reading", "stream closed"); never a refused connection, a name that does
  not resolve, a certificate that fails verification or an HTTP status.
  Every paced lane's fetch arm rescues its fetch error through
  `PacedCrawl.timeout_outcome` (the rule read on the words after
  RedirectFollow's "transport error for <url>:"), so a dropped wire is the
  `:timeout` outcome the engine asks again with its doubling backoff, and
  only `timeout_attempts` in a row ledger the timeout class; anything else
  stops the read as before. `RedirectFollow`'s bounded transient retry and
  the trickle runner's transient classifier read the same rule. Proved for
  every paced lane by the DROPPED-WIRE LAW
  (`test/support/paced_crawl_dropped_wire_law.rb`, included by the
  conformance suite and by `PacedCrawlUnservedWiring`): a stubbed "SSL_read:
  unexpected eof while reading" and a "Connection reset by peer" are asked
  again and the read goes on; a certificate verification failure stops it.
- **Declared answer time.** `Spec#answer_seconds` — the measured time one
  item takes upstream to answer, beside the delay between requests (0 for
  a page that answers at once). A lane of slow batches declares it: the
  price of a read never sliced (`nabu runs price crawl`) is items × (delay
  + answer) instead of items × delay, and the run card's heartbeat
  interval is at least delay + answer, so one slow answer never reads as
  a stall. Once a slice is on record its own measured pace prices instead.
- **The wider sample.** Before a long read is asked, `PacedCrawl::Sample`
  asks every 20th listed id not yet held (at most 40, the stride widened
  to spread them over the list) through each lane's real `fetch_one` at
  its delay (`Engine#ask_one`: retried as a slice retries, ledgered
  nowhere), parses every body it stored through the adapter, and reports
  each stop on one line (an id not served, a lane verdict, a ParseError);
  a refusal ends it. A served body stays held. A list not yet held is
  fetched first through the crawl-list hook, as a crawl start fetches it,
  and that request's body is parsed with the rest. Parsing is the
  adapter's full `parse` — passages built, URNs minted — never a line
  reader; where one document gathers many listed items (a manuscript of
  pages), discover yields only complete documents, so the adapter's
  `sample_refs(workdir, fresh)` names the documents the fresh files belong
  to, complete or not, and those are built. A loop crawl start priced
  over the ask line takes it before it files the request, and the line
  rides the card (`sample`, rendered `Sample before the read`);
  `rake "trickle:sample[SLUG]"` takes it alone.

The conformance suite carries a CODEC LAW (every lane; the flat default
satisfies it — and every pin reads the ledger through the lane's codec,
so a nested-ledger lane runs the whole suite) and an opt-in OUTAGE LAW (lanes declaring
`outage_statuses`). The nb-no/vakk multi-stage shape, if it is ever to
ride, still needs a staged-item model whose budget counts requests. The
engine
is fetch-side code: it sits beside the fetch helpers outside the shared
derivation digest (§5's derivation stamps — parse never reads it), and it joins the
derivability writer census as a canonical/ crawl-ledger writer.

**The trickle runner** (`Nabu::Ops::Trickle`, `rake trickle:start|stop|status`;
runbook `docs/manual/trickle-runner.md`). A rail slice is a phase's capped
allotment; a source whose cone is days of requests at its committed pace
(wellcome: ~30k bnumbers at one request a second) also gets an owner-fired
STANDING crawl that runs outside phase work. `trickle:start[SLUG]` refuses a
source its adapter declares suspended (a `Schedule`'s `suspended:` — the
declaration the roster reads, through the same `PacedCrawl.suspension`,
refused in the roster's own words with the declared reason; no override),
a source declared parked (a `Schedule`'s `parked:`, read through
`PacedCrawl.parking`, refused the same way), a
source without paced lanes or with a lane declaring no positive delay, a
second trickle of the same source (a live pidfile), a source whose
`FetchLock` a sync or rail step holds, and a source holding no crawl list
(every lane's census empty) whose adapter cannot fetch one at crawl start;
otherwise it spawns a fresh ruby that
calls `setsid` (detached from the starting terminal or agent session) and
holds the source's `FetchLock` for its whole life — so a fetching sync of
the source fails fast instead of doubling the request rate, while
`sync --parse-only`, which never takes the lock, loads what the trickle
stored. The runner reuses each lane's ONE engine across slices, so the
engine's own delay paces across slice boundaries, and pauses one delay
before each lane's first request (a restart never hits upstream sooner than
the declared pace after the previous run); it never chooses a pace of its
own. Before the first lane it makes sure of the crawl list: an adapter whose
list (a book index, an API census) only its fetch reads declares the
optional hook `ensure_crawl_census!` (`PacedCrawl.seeds_census?`), which the
runner calls under the FetchLock — it fetches the list into the tree when
none is held (a `SEED` log line) — and a run whose every lane still has an
empty census ends `no crawl list held …`, never as a cone end (the roster
and the rail plan likewise never read a slice over an empty census as the
cone's end). Slices run back to back until the cone ends (every lane
`cone-exhausted`), the lane's declared `stop_after_zero_slices` budget, an
upstream clean stop, outage abort or whole-site block (an
`upstream-refusing` slice — the block rule above), a stop request, or a
fatal error. A
TRANSIENT upstream failure (a FetchError carrying a non-429 HTTP 5xx
outside one item — a per-item 5xx is the engine's unserved rule and never
reaches the runner — or a timeout/reset/refused transport error —
`Trickle.transient?`) is not
fatal: the runner waits a backoff (60 s doubling to a 15-min cap, reset by
any answered request) and resumes the same lane, ten consecutive failures
ending the run fatally; a 429 stays fatal at once. A crawl under an
approval in force, with pages remaining, also outlasts a LOST NETWORK (a
failed name lookup or a connection that could not be opened —
`Trickle.network_lost?`, the box asleep or offline): past the tenth failure
it climbs the recovery ladder (`RECOVERY_WAITS`: 30 min doubling to 8 h,
15h30m in all, one rung per further failure) and resumes the lane after
each wait, a `RECOVER` log line and the run card's note per wait (the note
cleared once upstream answers); the ladder's end, or a next wait longer than
the approval's hours leave, writes a `GIVE-UP` line and note and ends the
run fatally. Never on upstream's own answers (a 5xx, a 429, a refusal), a
whole-site block, a spent or revoked approval (the limit ends a wait at
once through the stop check), or an owner-started crawl without an
approval. A crawl under an approval that stops for good with pages left
(the give-up, any fatal stop, an outage, a refusing upstream, its
zero-yield budget — not its cone's end, a stop asked, its approval's own
limit or closing, or a begin refused) rings the owner's alarm once
(`Ops::OwnerAlarm`: the box's own command, `alarm.command` in the settings
overlay, spawned detached; none set = an `ALARM` line saying nothing
rang). The
stop request (`trickle:stop`: the flag file `local/trickle/<slug>.stop`, or
TERM/INT) is checked before EVERY request and answered through the engine's
own clean stop (`Outcome.halt`), so the request in flight finishes and the
next id stays selectable, never ledgered. Progress is append-only in
`local/trickle/<slug>.log` (flushed per line): a START line per lane, a
BEAT line every 10 requests inside a slice (counted from the slice's
starting state and its answers), a SLICE line per slice (`+N held, held H,
remaining R`) with the slice report indented under it, a RETRY line per
transient-failure wait, then STOP and SUMMARY; a clean exit removes the
pidfile and consumes the flag. `trickle:status` and `nabu runs roster`
print the ROSTER (`Nabu::Ops::RunRoster`): one row per registered source
whose adapter declares paced crawls (`#paced_crawls`), whether or not it
ever ran on this box — never only the ones with files in `local/trickle/`.
A row's state is read, in order: running (the pidfile's process alive);
suspended (a lane's `Schedule` declares `suspended:`, with its reason);
parked (a lane's `Schedule` declares `parked:`, the operator's word, with
its reason); complete (every lane's ledgered last slice records the cone's end — the
rail plan's exhaustion rule); died (a pidfile whose process is gone — a
clean exit removes it); stopped, with the SUMMARY's own reason; idle (no
trickle state, but the crawl ledger holds slices from sync / rail steps);
never run. Held/remaining are the lanes' ledgered last slices summed — a
running one-lane crawl reads a newer BEAT line instead — and "unknown" when
a lane has none: the roster never scans canonical/ (no universe, no held?
oracle), so it stays quasi-instant. The last event is the newer of the
log's newest stamped event line (followed by a follow-up load's run-card
outcome when that event names one; unstamped crash output after it is
named by its exception class, never shown as the event) and the newest
ledgered slice. Each row names whether a written crawl approval stands
(§20) and the command to act: `bin/nabu runs start crawl SLUG`, `bin/nabu
runs stop ID` while live (the rake stop for a card-less runner), or why no
start applies (complete, suspended). Beside held/remaining each row shows
the source's unloaded backlog (below: `unloaded N`, `unloaded ≤N` for an
upper bound, or `all loaded`), measured from the log's held counts and
the lanes' last slices against the run ledger's last load — still no
scan — and, when it is positive and no crawl runs, the load to start
(`bin/nabu runs start load SLUG`; JSON `unloaded`, `unloaded_exact`,
`last_load_at`, `load_command`). The roster prints as a table at a
glance by default (`RunRoster::Table`, from the same Row values, no
query of its own): one fixed-column row per source — state (marked `!`
when the last load or slice failed, or when the last load held its
whole-index pass), held, remaining, unloaded, approval (a dash on a
complete crawl: an approval's unused budget is no clock there; the
detail forms call it unused), the last event's date and one word
("held" for that held load) — sorted running, stopped,
never run, suspended, complete, and cut to the terminal width (100
columns off a terminal); the two-line form with the commands and
reasons is `runs roster --detail`, and `runs roster SLUG` one source in
full. The runner only
crawls: it never loads, never syncs, never touches db/; the loop reads the
log and the crawl ledger and controls nothing in it. A crawl that ends —
however it ends, whatever this run added — measures its source's UNLOADED
BACKLOG (`Nabu::Ops::LoadBacklog`) and logs it as a `BACKLOG` line: the
payloads held now minus the payloads held when the source's last load
BEGAN, held against held, so it never compares payloads with documents
(a page-, zip- or shard-grain source counts another unit in the
catalog). The held history is read from what the box already keeps —
the trickle log's stamped START / BEAT / SLICE lines (summed over the
lanes) and SUMMARY totals, the crawl ledger's last slices, and the run's
own marks as it goes; the last load is the newest run-ledger row of the
source whose load landed (`loaded_at` set, not failed or aborted — a
sync, a rebuild replay, a crawl's own load), by its start time, so what
was fetched while it ran counts as unloaded. When no held count is
recorded from before that load the measure is an upper bound (everything
held), said so — it errs toward one load too many, never toward fetched
text left unloaded; a source never loaded owes all it holds. (Limits: a
fetch-only sync stamps `loaded_at` too and reads as a load; a
multi-lane source's marks under-count until every lane has logged —
again toward loading.) A positive backlog writes a QUEUED `load` run
card for its source (§20; one per source, a standing one reused) and
logs a `QUEUED` line naming it before STOP/SUMMARY; without a readable
run ledger the run's own `+N held` decides, as before. A LONG crawl also
loads while it runs: between slices, when the lane's declared periodic
load is due (`PacedCrawl::LoadRule`, the `Schedule`'s `periodic_load:`;
nil = load at the end only), it queues the load, logs `LOAD-PAUSE`, runs
the load in its own process exactly as the end's follow-up does (the
same approval rule and writer check; the `FetchLock` stays held, so no
second fetcher can start, and the crawl fetches nothing meanwhile, its
card still beating), then logs `RESUME` and crawls on; a stop asked
during the load takes effect after it. Due = the backlog at least
max(`min_payloads`, `share` × the held count the last load read) and
at least `min_interval` since that load began and since the run's last
try. The default (`DEFAULT_PERIODIC_LOAD`: 500, a quarter, six hours)
reflects that a load re-parses the whole source: the share keeps the
summed re-parse work of all loads within a constant factor of one
final load, the floor spares small sources, the interval caps the
share of wall time spent paused. The index step's cost is, since the
sidecar-diff grain (§5, index lifecycle), proportional to the rows the
load adds — an append — for any source whose slice the row-sha sidecar
records; so a due load is first PRICED (the Runner's `pricer`:
`LongRuns.load_price` for the backlog, both parts scaled — below, §20)
and `Runner#periodic_refusal` defers it, logging `LOAD-DEFERRED` with
the reason (the backlog then loads at the crawl's end), when its index
step rebuilds the whole index (a shadow past the rewrite ceiling — an
O(corpus) arrival event is never a between-slices pause), or when the
run is under an approval and the price exceeds the hours it still
leaves (`RunApprovals::Guard#seconds_left`) or, unpriced, cannot be
shown to fit them. Without such a limit an unpriced load runs: its
index step prices itself after the parse and arms its watcher deadline
on that scaled estimate. After the runner is done and
its `FetchLock` released, the detached child of an APPROVED crawl — started
by the owner, or under a written run approval (§20) — loads that one
source itself when nothing else writes (`LongRuns::CrawlFollowUp`, §20);
otherwise the card stays queued with the reason on it.
`trickle:start` and `trickle:stop` are thin aliases of the long-run control
surface's crawl kind (`Nabu::Ops::LongRuns`, `nabu runs start crawl SLUG`,
§20): `trickle:start` IS that start (`Control#start!` — the scope, the
starter rule, the crawl's own checks, the run card), so no crawl runs
off the carded path. The detach itself is `Nabu::Ops::DetachedSpawn`, the one
spawn every long run uses. The on-disk state under `local/trickle/` keeps
its names and formats, so a runner started by older code (one with no run
card) is still read by the roster, stopped by `trickle:stop` and
named by `nabu runs` on a line of its own.

## 20. Run cards and the overlap table

Long runs — a trickle crawl that lasts days, a rebuild that lasts hours —
each kept their state in their own place (a pidfile and log, a ledger row,
the process table). The run card is the one common record, and the overlap
table is the one statement of which runs may share the box.

**The run card** (`Nabu::Ops::RunCards`, `lib/nabu/ops/run_cards.rb`): one small JSON
file per run under `local/runs/<id>.json`, the id being
`<UTC start>-<kind>-<scope>-<pid>`. Fields: `kind` (crawl, sync, load,
index, maintain, embed, lemma, reuse, rebuild), `scope` (a source slug or
`corpus`), `pid`, `started_at` / `heartbeat_at` / `finished_at` (UTC ISO
8601), the recorded `state`, `log` (the run's log path), `price_seconds`
and `price_note` (what the run announced at start; null = unpriced, said
plainly), `started_by` (`owner` when the command was typed at a
terminal, else `loop` — "Who is calling" below; a detached child records
the starter it was handed), `exit_status`, `result` (one line), and
`heartbeat_every` (seconds; null = no heartbeat promised). `RunCards` is the
only writer (the derivability writer census): whole-file rewrites through
tmp + rename, every filesystem failure raised as `RunCards::Error`. Runs
write through `RunCards::Recorder`, which rescues that error, prints one
line to the run's own log and falls silent — a card can never fail the run
it describes — and throttles heartbeat writes (to `heartbeat_every`, else
60 s). Operational state, like `local/trickle/`: never library state, never
read by a rebuild. Both modules live under `ops/`, outside the derivation
fingerprint's shared core — nothing in them shapes a derived row, so an
edit to them dirties no stamp.

A run records only what it knows about itself: `running` at start, then
`finished` (its exit status saying how) or `stopped` (a requested stop or
an interrupt). The control surface (`nabu runs start|stop`, below) records
four more: `queued` (a run written down for the owner to start — no
process, no pid, no start time; one per kind and scope), `stopping` (a stop
was asked of a live run that has not exited), `cancelled` (a queued card
stopped before it started) and `died` (a died run the owner closed with
`nabu runs stop`, so it stops counting as a run that should be live). The
reader computes the rest at read time — no daemon: a `running` or
`stopping` card whose pid is gone reads **died**; a `running` card whose
pid lives but whose declared heartbeat has been silent for
`RunCards::STALL_FACTOR` (5) intervals reads **stalled**; a `running` card
whose elapsed time passes `RunCards::OVERRUN_FACTOR` (2) × its announced
price reads **overrun** (stalled wins when both hold). A card without a
declared heartbeat never reads stalled; an unpriced card never reads
overrun. Live means running, stalled, overrun or stopping; a queued card is
not live and blocks nothing in the overlap table. A recycled pid can only
make a dead run read as running (the `ProcessProbe` conservative error).

Writers today: the trickle runner (kind `crawl`, its SUMMARY line as the
result, heartbeat on every answered request and during its pauses, declared
at 120 s or the lane's own pace when slower) and both rebuild flavours
(kind `rebuild`, scope `corpus`; the full run carries the preflight's summed
price and its run log, the incremental run is unpriced because the only
ledger estimate is the full rebuild's; heartbeat on stages and load ticks,
none declared, since a corpus stage can be silent for hours). A refused
rebuild writes no card. Beside them: the detached runs (kinds `load`,
`embed`, `lemma`, `reuse`, `maintain`, below), and `index refresh` / `index
maintain` / `embed` / `lemma-enrich` started in a terminal (kinds `index` /
`maintain` / `embed` / `lemma`, see the overlap table's start points); the
crawl also writes the QUEUED load follow-up. A card started under a run
approval names it (`approval`); a queued card a crawl's own load could not
take carries the reason (`note`).

**`nabu runs`** (`lib/nabu/cli/runs.rb`) lists the cards — live first, then
the queued ones in their own group, then the 20 most recent ended ones
(`--all` for every one) — with state, kind, scope, pid, start time and age
or duration and exit status, starter, id; a live trickle with no card (one
started by older code: its pidfile, no card) is named on its own line;
`nabu runs show ID` (an id or a unique prefix) prints one card in full;
`--json` on both. It reads the cards and probes each pid, nothing more.
`nabu runs changed [--since ID|TIME] [--mark]` is the session's turn-start
read (`RunWatch#changed`): the cards new or whose read state moved since
the stored marker (a death included), or with an event after a time or
after a card's own last event (every run that should be live but reads
died / stalled / overrun is named then too — no card records when that
happened); read-only, except that `--mark` stores the marker
(`local/runs/read.mark`: the time and every card's state, through the
`RunCards` gateway, never read as a card).

**The long-run control surface** (`Nabu::Ops::LongRuns`,
`lib/nabu/ops/long_runs.rb`): ONE detached runner for the runs that outlive
a session, each spawned through `Ops::DetachedSpawn` (a fresh ruby, output
appended to the run's log, the child calling `setsid` so its pid is its
process group) and tracked by its card. `nabu runs start KIND SCOPE` starts:

- `crawl SLUG` — the trickle (§19), through `Trickle::Control` unchanged;
  its child writes its own crawl card.
- `load SLUG` — load what the source has fetched: `bin/nabu sync SLUG
  --parse-only --accept-long`, then `bin/nabu index refresh SLUG
  --accept-long` when the source's index policy is deferred, as `bin/nabu`
  subprocesses streamed into the log (`Shell.stream`) by one detached child
  (`LongRuns::LoadRun`). `--accept-long` because the owner's start of a long
  run is the acceptance the inline-budget gate asks for (the detached
  child is off a terminal); every other preflight refusal still stands and
  ends the run with its own line. It
  asks the overlap table first (a load is a catalog writer: refused beside
  a live rebuild). It is priced at start from the stage-timings ledger,
  BOTH parts scaled to this load (`LongRuns.load_price`; a source with no
  load row is "unpriced — the ledger holds no load timing for SLUG").
  The parse+load scales the load stage by its rows: the last run's
  recorded document count plus the payloads fetched since (`Eta.for`'s
  drift scaling — a load priced at the last run's 7m over 869 documents
  ran 23m over 2,851), the note saying "scaled for N: those + the M
  payload(s) the crawl added"; the payloads are the crawl's `+N held` for
  a crawl's own load, the run roster's unloaded backlog for `runs start`.
  The index step is priced from `LongRuns.index_forecast` (read-only over
  the box's stores): the payloads × the source's mean passages per
  document (`source_aggregates`) are the rows it adds, and
  `Indexer.fts_load_forecast` names the write unit those rows take — an
  append on the sidecar-diff grain when the source's slice is recorded,
  else the whole-slice rewrite, and past the rewrite ceiling the
  whole-index shadow, priced IN the figure over its rows and flagged
  (`Price#whole_index`) — which `IndexPreflight.price_load_index` prices
  at the ledger's per-row pace. A part that cannot be scaled (nothing
  counted since the last load, no recorded row count, no documents on
  record, no index forecast) leaves the load UNPRICED, the note naming
  the part, the reason and the last-run figures as such — never a last
  run's small number as the price (MEASURED 2026-12-08: a wellcome load
  priced at its last run's 5m27s, "not scaled", took 2h27m). Its log sits beside its card
  (`RunCards#log_path`). No heartbeat is declared (a load stage can be
  silent for long); the card beats on every output line. The run closes
  its card (and an approval's entry) on EVERY way out — done, a failing
  step, a stop, and an error or interrupt no step outcome names (then
  finished exit 1 "did NOT complete", or stopped exit 130, before the
  error propagates). A streamed line is read as UTF-8 (scrubbed):
  `Shell.stream` yields the pipe's raw BINARY chunks, and joining one
  carrying a non-ASCII byte to the result line's text once crashed the
  run after its last `DONE`, leaving the card recorded running.
- `embed corpus`, `lemma LANGUAGE`, `reuse SCOPE`, `maintain corpus`,
  `index SLUG` — the existing commands (`bin/nabu embed`, `lemma-enrich
  LANGUAGE`, `reuse build SCOPE`, `index maintain`, `index refresh SLUG
  --accept-long`; the index run priced from the source's last refresh
  stages in the ledger, and refused beside another index writer like
  maintain), each the one step of a detached child
  (`LongRuns::StepRun`, of which `LoadRun` is the load's case). Each asks
  the overlap table with its own admission kind (embed / lemma / reuse:
  one run per side store, refused beside a rebuild; maintain: an index
  writer) and is priced at start from the stage ledger by the reader its
  command already uses: embed — the latest `encode` stage (kind embed)
  scaled to the owed count plus the latest `census` stage, the owed count
  from the CHEAP embed census (`Ops::EmbedBacklog`: the scope's live
  passages from `source_aggregates` — else counted off the passages index —
  minus the model's vector rows, a count over the vectors' key; no text is
  read, so it is a lower bound by construction, and `nabu embed --status`
  stays the exact census); maintain — the last index maintain run
  (`IndexWatcher.ledger_estimate`); lemma and reuse — their latest stages
  under kind and scope, which nothing records yet, so they say "unpriced —
  the ledger holds no <kind> timing for <scope>". The lemma scope is the
  language's catalog code (`la` and `lat` are one scope).
- `sync SLUG` — the first, fetching read of a source that is NO paced
  crawl (an indexed wikisource read page by page for an hour): `bin/nabu
  sync SLUG --accept-long`, the one step of a detached child like the
  command kinds, admitted as a sync (a catalog writer). It is priced from
  the adapter's OWN declaration of its read (`LongRuns.sync_price`: the
  adapter class's `fetch_declaration` → `{requests:, delay:}`, priced
  requests × delay — the fetch alone, the note saying the answers' time
  and the load after it are not in it); an adapter declaring none is
  "unpriced", said plainly, and the loop's start then always asks. A
  `crawl SLUG` start, price or sample over a source whose adapter has no
  paced lanes is refused in one sentence naming this kind.

A step of a detached run carries `NABU_RUN_PARENT` (its run's card id): the
command inside writes no card of its own (`CommandCard`: the run's card is
the record) and its own admission ask does not count its run as a rival
(an `index maintain` step would otherwise refuse beside its own maintain
card). The load's deferred `index refresh` step likewise writes no index
card now.

The start writes (or takes the source's standing) queued card, primes it
with the starter, log and price, and spawns the child, which takes the card
itself (`RunCards#begin!` — only a queued card begins, so one card can never
start two runs); a child that dies at birth is reported with its log tail
and its card stays queued. `nabu runs start ID` starts a queued card (a
crawl's load follow-up). `nabu runs stop ID` stops a live crawl (the card
reads `stopping`, then the trickle's own stop flag and messages), stops a
live load (`stopping`, then SIGINT to the child's process group — the step
in flight is interrupted, a re-run is the resume — and the child finishes
its card `stopped`, exit 130 — and the embed / lemma / reuse / maintain
runs the same way), cancels a queued card, and closes a card that reads
died; runs started in a terminal are stopped where they run. `nabu runs
reconcile ID` closes a died card of a load or command run whose own log
ends in its last step's `DONE` line (it completed, then died before its
finish write) as finished, exit 0, at that `DONE`'s time, its result line
saying it was reconciled from the log and when (`RunCards#reconcile!`,
which also stamps `reconciled_at`); any other died card is refused and
stays `runs stop`'s to close as died.

**A finished crawl loads what it fetched (owner ruling 2026-11-29).** When
an APPROVED crawl — started by the owner, or under a written approval —
ends while its source's unloaded backlog stands (the disk holds more than
the library has loaded, whatever this run added and however it ended), its
detached child, once the runner is done and
the `FetchLock` released, runs that ONE source's load itself
(`LongRuns::CrawlFollowUp`: the crawl's queued load card primed with the
crawl's starter and taken by the same process, `LoadRun` writing into the
card's own log, `LOAD` / `LOADED` lines in the trickle log). Only while
nothing else writes: any live run that is not fetch-only (a sync, a load,
an index writer, a side-store writer, a rebuild, or a kind the table does
not know) holds it back, as does any refusal of the overlap table; the card
then stays queued with the reason on it (`note`, a `HELD` line in the
trickle log), startable by id as before. A crawl that was not approved
only queues (no start path admits one now: the rake alias asks the same
starter rule as `runs start`). The load
needs no approval of its own and is not charged to the crawl's: the ruling
grants it. Such a load was never priced for a whole-index pass, so its
sync runs without `--allow-whole-index` and may HOLD that pass (exit 0,
the load in, the slice waiting): `LoadRun` reads the sync's held line and
ends its result — the `END` line, the card, and so the trickle log's
`LOADED` line — with "index step HELD: … run it with: bin/nabu index
refresh SLUG"; the crawl table reads that event as "held", marked `!`.

**The watcher** (`Nabu::Ops::RunWatch`, `nabu runs watch [--interval N]
[--once]`): an outside process that polls the cards and prints one line
whenever a run's READ state changes — STARTED, FINISHED (exit status and
result line), STOPPED, CANCELLED, QUEUED, STOPPING, DIED, STALLED, OVERRUN;
its first poll is the baseline, one line per live or queued card. It reads
only — never signals, restarts or writes — and every state it reports is
the cards' own read-time computation, so no daemon is involved and a
watcher that is not running loses nothing but its lines. `--once` polls once
and exits non-zero when a run that should be live (recorded running or
stopping) reads died, stalled or overrun; a died card closed with `nabu
runs stop` no longer counts.

**Who starts: the owner, the owner's yes to a run request, or the loop
under an answered request (owner rulings 2026-11-29 and 2026-12-23).** The
rule is one predicate, `LongRuns.may_start?`: the owner always; the loop
under a matching request the owner answered yes, or — holding none — when
the ASK RULE lets the job through unasked (below). The rake trickle start
is the same start (`Control#start!`) and asks the same rule. The owner's
yes is itself a start: `bin/nabu yes NAME` records the answer and starts
the job at once (*The owner's yes acts*, below).

*When the loop asks — the ask rule* (`Nabu::Ops::RunPricing`,
`lib/nabu/ops/run_pricing.rb`). The TOOL decides, from a price, whether a
loop start runs without asking or files a request; the loop's own guess
of a job's length is never a price (MEASURED 2026-12-23: the treebank
load was asked for two hours while the ledger said 1m41s for its load
stage; it ran 3m59s). `Control#authorize!` prices the job now
(`RunPricing::Pricer`, read-only):

- *the rate table* (`RateTable.from`) — computed live from the
  stage-timings ledger, never typed in: the syncs of the last
  `RATE_WINDOW` (30) days whose `fts_append` indexed `RATE_MIN_ROWS`
  (100,000) passages or more, each joined to its own `load` row; the
  median load rate per passage (`load_p50`, the write allowance), its 90th
  percentile (`load_p90`, the parse when it cannot be measured), the 75th
  percentile index rate (`index_p75`) and the 75th percentile planner pass
  (`analyze_p75`). Fewer than five syncs in the window read the whole
  ledger, said so (`runs price --rates` prints it);
- *the measurement* (`Measure.take`) — the adapter's discover over the
  fetched tree for the document count, then parses of documents spread
  over it until `SAMPLE_SECONDS` (60) pass: seconds and passages per
  document, scaled to the whole; the disk figure is the passages × the
  catalog and fulltext bytes per held passage. It writes nothing;
- *a re-load* (the ledger holds a load row for the source) — the last
  sync's load stage scaled by the documents measured now, its other
  stages as recorded (not fetch, analyze or the index), the index step
  (a scalable forecast when a crawl's backlog is measured; else the
  source's last ROW-COUNTED index write, `fts_append` / `fts_rewrite`;
  else the passages × `index_p75` — a slice timing with no rows written is
  an older write grain and never a price), and `analyze_p75`;
- *a first load* — parse (measured; else `--passages` × `load_p90`) +
  passages × `load_p50` + passages × `index_p75` + `analyze_p75`;
- *a crawl* — per lane, the remaining items × the per-item pace of its
  last slice (elapsed over requests), else × its declared delay; a lane
  never sliced counts its remaining from its held list, read offline
  (pages × delay, "(the held list)"); a lane holding no list is unpriced
  ("a start fetches it first … and prices it"). The loop's crawl start
  is rehearsed before it is priced (`Control#rehearse_crawl!`): the
  start's own refusals (suspended, parked, no list and no way to fetch
  one) are raised first, and a missing list is fetched through the
  adapter's crawl-list hook under the source's `FetchLock` — so no
  request is filed for a crawl that cannot start, and a short read of a
  never-synced source runs unasked;
- *a command kind* — the ledger reader the command uses; else the count
  × the slowest recorded rate of the kind; else no price.

The rule (`RunPricing.ask?`): a job with no price asks; otherwise it asks
when priced over `ASK_LINE` (30 minutes) and the phase TALLY with it
passes `PHASE_BUDGET` (one hour of price a phase, the owner's ruling of
2026-12-24; a job priced over the hour therefore always asks) — the
tally is the price of every run card the loop started unasked over the
line since the gate mark (`gate.yml`), a card it primed whose process has
not begun yet included. The register's preamble states the allowance and
how much of it is used. Let through, the run starts as the loop's own: its
card carries the rule's price, and the child gets "limit:SECONDS" in place
of a request id — a transient guard (`RunApprovals::Guard.transient`) that
stops it cleanly at the limit exactly as a request's would and writes
nothing; it shows under `bin/nabu runs`, not on the register. A PRICED
paced crawl the loop starts never asks, whatever its price (the owner's
ruling of 2027-01-01, `Control#decide_now`): it is let through the same
way — held to 3× its price by the transient guard its runner
(`Trickle::Runner`) asks at every stop check, a clean stop between
requests that the next start resumes from; its card records the loop,
no request and the price, and its log an `UNASKED` line — and it is
never counted in the tally (it only fetches; the overlap table admits it
beside other work and still refuses a second fetcher on one source). An
unpriced crawl asks. Asked, the
start files a request with the caller's `--what` and `--follows`
(required — the refusal names whichever is missing; for a paced crawl
the tool writes them itself when absent: the source's registered name
and the price's basis, and "load SLUG"; `--queue-row`,
`--decision`, `--basket LABEL` — the basket named `LABEL-DAY` — optional)
and the rule's estimate, basis, changes, limit, its reason and
`why_asked`, and raises `Requested`. THE LIMIT (`RunPricing.limit_for`) is
max(`LIMIT_FACTOR` (3) × the estimate, `LIMIT_FLOOR` (15 min)), rounded up
to 15 minutes — a fixed factor (the card's reason states it and cites no
measured rate; the window's worst load rate is in `runs price --rates`),
and a card already reads OVERRUN at 2×; a caller's `--hours` may
lower it, never raise it (refused: "the limit may be at most 3× the
price"); a job with no price takes the caller's `--hours`, required then.
`bin/nabu runs price KIND SCOPE [--rates] [--json]` prints the same
verdict read-only. `bin/nabu requests reprice` re-prices every ASKED card
the same way and writes its estimate, basis, changes (with the disk
figure), limit and its reason, `why_asked` and `priced` — the limit the
loop asked at filing kept under `reconstructed` — and renders once; it
never changes a state, withdraws or starts anything: a card now priced
under the line stays asked, saying "priced under the line today (~21m);
kept because the owner has not answered". The owner at a terminal is
never priced by the rule.

*Who is calling* (`RunCards.started_by`). A command counts as the owner's
only when it is typed at a terminal — its standard input is one (the
probe `RunCards.terminal_probe`, which the suite replaces so no test reads
the real standard input). Everything else is the loop: an agent's shell, a
`!` command in a chat window, a scheduled job. `NABU_RUN_BY=loop` still
declares the loop from a terminal; no value of it makes a command without a
terminal the owner's — it can lower rights, never raise them. The limit is
stated plainly: this stops slips, not a program that fakes a terminal on
purpose. Every starter that runs without a terminal, and how it stays
allowed:

- *The detached child of `runs start` or `yes` (a load or a command kind,
  `LongRuns.load_main` / `run_main`; a basket's chain, `chain_main`)*:
  never asks. Its card was primed by the starter with `started_by` and the
  request before the spawn; the child (`LongRuns.begin_child`) waits its
  turn when told to (`--wait`), takes the card (`Recorder#adopt!`) and
  holds the run to the request handed in its arguments — or, for a run
  the ask rule let through, to the "limit:SECONDS" handed there (a
  transient guard, no request).
- *The detached crawl child (`Trickle.child_main`)*: never asks. The
  starter (`owner` / `loop`) rides its spawn arguments beside the approval
  (`Trickle.spawn_runner`); its card records that starter, and a spawn that
  names none, or anything but `owner`, is the loop (`Trickle.child_starter`
  — never raised). A crawl the ask rule let through gets "limit:SECONDS"
  in the approval's place and its price after the starter: a transient
  guard (`Trickle.transient_guard_factory`) holds it, and its card carries
  the price.
- *The load a crawl runs for itself (`CrawlFollowUp`, at the end and
  between slices)*: runs in the crawl child with the crawl's starter and
  approval (both handed down), as the 2026-11-29 ruling grants — it needs no
  approval of its own.
- *The steps of a detached run* (`bin/nabu sync … --parse-only`, `index
  refresh`, `embed`, …): run with `NABU_RUN_PARENT` naming the run's card,
  write no card of their own, and ask no starter rule (only `runs start`
  and the approval verbs do).
- *A crawl a box transfer pauses and restarts* (`reconstruct transfer`'s
  crawl pause): restarted with the paused card's own starter and approval
  (`Control#start_crawl(…, started_by:)`), whoever runs the transfer.
- *The rake wrappers* (`rake "trickle:start[SLUG]"`, `trickle:stop`,
  `trickle:status`): inherit the caller's standard input — typed at a
  terminal they are the owner's, run by the loop they are the loop's.
- *Scheduled jobs* (the launchd templates under `ops/launchd/`: `sync
  --all` + `health`, `backup`, `verify`, `rake fixtures:check`): no
  terminal, so the loop's; none of them starts a long run through `runs
  start` or answers an approval, so none is refused — a card any of them
  writes records `loop`.
- *The in-process long commands* (`rebuild`, `index refresh` / `maintain`,
  `embed`, `lemma-enrich` run directly): not gated by the rule; their card
  records the starter as read (`owner` at a terminal).

*Run requests* (`Nabu::Ops::RunApprovals`, `lib/nabu/ops/run_approvals.rb`,
the one writer; the class keeps its older name so the runners' requires
stand): one small YAML CARD per request under
`local/config/run_requests/<name>.yml` (an owner ruling: instance state
beside `grants.yml`; tmp + rename under a lock file), format 3 — the only
format the gateway reads. A card carries its NAME (the handle the owner
types: a load is named by its source, `skvr`; any other kind
`<kind>-<scope>`, `crawl-hawramani-lexicon`; a name taken before gets
`-2`, `-3` — names are unique forever in the folder and never move to
another card), a NUMBER (counted on; the sixteen records the box held
when the format changed keep theirs, shown as "earlier number N"), the
kind and exact scope, an optional basket, and the REQUIRED fields the
gateway refuses a request without (the refusal names the field): `what`
the job is, `why_asked`, what it `changes` (documents, passages, disk),
`estimate_seconds` and its `basis` (no estimate only beside a basis saying
why), `limit_seconds` and `limit_reason`, `on_yes` and `on_no` (templates
per kind, the latter naming the queue row when the card carries one),
`follows` (what happens by itself afterwards), who `asked` and when, and
`priced` (when and under which rule version). Optional: `queue_row` and
`decision` (free text the caller supplies), `limits` (passages, bytes, a
share — the meters other than hours, for the kinds that meter them).
Written as the job goes: the `answer` (verb, who, where, when, the words,
`limit_given` when the owner gives another limit), every run (its
allotment, consumption, run card and log), and at the end `ended_at`,
`outcome`, `outcome_note`, `used` (seconds, of the limit) and `result` (the
run card's result line). Four STATES and seven OUTCOMES:

- *asked* — the loop filed it (`request!`); an open card of the same kind
  and scope is named instead of a second.
- *answered* — the owner's `bin/nabu yes NAME` (owner-only, at a
  terminal); `--hours` etc. replace the asked limit. The same command
  starts the job, so a card reads answered only for the seconds before its
  child begins, while it waits its turn behind a live writer, or when its
  start was refused (the refusal printed; the loop's next start of that
  kind and scope runs under it).
- *running* — a run began under it (`begin_run!`); a run that died may be
  restarted under it, charged as before.
- *ended* — `succeeded` (the run ended finished, exit 0; a crawl only when
  it reports its cone exhausted, short of it `stopped`; or — an answered
  card no run began under — a plain `bin/nabu sync SLUG` that finished
  doing its job in full: a load when it loaded, a crawl when it fetched
  and every lane reached its cone's end — `close_by_sync!`, the note
  "done by bin/nabu sync SLUG … (no run under the card)"), `failed` (exit not
  0), `stopped` (a limit, a stop), `refused` (`no` to an asked card),
  `cancelled` (`no` to an answered or running card — a live run stops at
  its next progress check), `withdrawn` (`bin/nabu requests withdraw NAME
  --reason "…"`, the loop or the owner: it only reduces), `expired` (still
  asked at a gate: `bin/nabu requests gate`, which also writes
  `local/config/run_requests/gate.yml` — `{at, tally_seconds}` — from which
  "ended since the last gate" counts).

A request is ONE job: any end of a run but a death ends the card, so
nothing lingers in force after its job; there is no standing request and
no closing rule to run later. What the owner types resolves (`resolve`):
an earlier number (all digits, for one release, the name printed back),
the card named exactly so in a state the verb applies to, the one open
card of that base (`tlhdig` → `tlhdig-4`), a basket's items, else a
refusal listing the candidates — never a guess.

*The owner's yes acts* (`lib/nabu/cli/answers.rb`,
`LongRuns::Control#start_answered!` / `#start_basket!`). `yes` and `no` are
the owner's alone: the rule is `RunCards.started_by` (a terminal, and no
`NABU_RUN_BY=loop`), checked before anything is read, and a caller without
one is refused with one sentence (`yes refused — only the owner answers —
…`). `bin/nabu yes NAME` resolves NAME over the asked, answered and running
cards, answers each asked one (`answer_yes!`), and starts the job at once
through the kind's OWN start — `start_load`, `start_command` or
`start_crawl` — with the card as its approval. The owner shortcut of
`authorize!` (which leaves an owner's run unguarded and uncharged) is NOT
taken: the Guard holds the run to the card's limit and the run is charged
to it; the run card records `started_by: owner` and names the request. The
answer prints three lines — `skvr: started (pid N) — sync skvr
--parse-only; estimate ~33m, limit 1h45m`, the log path, and "the alarm
rings when it ends; the outcome is written on the register (stop:
bin/nabu no skvr)" — after watching up to `BEGIN_WAIT` (10 s) for the
child's run to begin under the card, so "running" is read, not assumed (a
child slower than that is said in a note line).

- *Queued behind a live writer.* Where the overlap table would queue the
  run behind a live catalog writer (whose write lock would otherwise hold
  it with its clock running) or refuse it beside a rebuild or a sibling on
  the same side store, the answer does not refuse: the run card is primed
  queued with the note "waits behind load lnb-newspapers (pid N)", the
  child is spawned with `--wait`, and the answer prints one line,
  `skvr: answered yes — queued behind load lnb-newspapers (pid N); it
  starts by itself when that ends`, and the log path. The child
  (`LongRuns.await_turn`) asks the table every `WAIT_POLL` (30 s) BEFORE
  its Guard begins, so the wait spends none of the limit; once nothing is
  in the way it takes its card and begins. A `no` meanwhile (the card
  ended) cancels the queued run card at the next ask; `runs stop ID` of
  the queued card cancels it too. Two answers queued behind the same
  writer never both begin when it ends: the turn is taken under the run
  cards' turn lock (`RunCards#turn`, `local/runs/.turn.lock`), the live
  runs looked at again inside it, so the second sees the first and waits
  behind it — in series, its limit unspent while it waits.
- *A refused start* (a suspended or parked crawl, an unknown source, a
  live run already under the card, a price past the hours left) leaves the
  answer standing, prints why, and exits 1.
- *A basket.* `yes BASKET` answers every asked item (`--except NAMES`
  leaves items asked) and runs the non-crawl items in SERIES in one
  detached chain child (`LongRuns.chain_main`, `LongRuns::Chain`): each
  item has its own run card (queued and primed at the answer, noted
  "waits its turn in basket …"), its own turn, Guard, limit (per item,
  never pooled) and outcome; an item answered `no` before its turn is
  skipped and its run card cancelled; a failed item does not stop the
  chain; a stop of the chain stops the item in flight and cancels the
  rest. The chain's log (`local/runs/basket-<name>-<time>.log`) ends with
  one line per item and the alarm, which rings ONCE, at the chain's end.
  A crawl item starts beside the chain as its own crawl.
- *A death.* A child that dies leaves its card `running` (its run entry
  open, its pid gone). `yes NAME` on such a card — or the loop's next
  `runs start` of that kind and scope — starts it again under the same
  card: `begin_run!` settles the died run (charged its last recorded time
  plus one `TICK`) and the new run gets what is left. `yes` on a card
  whose run is alive says so and starts nothing.
- *The end of the run.* `StepRun#close` writes the outcome through the
  Guard (`Guard#finish!` → `end_run!`: `ended_at`, the outcome from the
  ending and exit status, `used`, the run card's `result`; the register
  re-rendered), finishes the run card, and then rings the owner's alarm
  (`OwnerAlarm.for(local_dir).ring!`, the box's `alarm.command`; its
  `ALARM` line in the log — no command set says "nothing rang") once,
  whenever the run was under a request. A crawl under a request writes the
  same outcome at `Trickle::Runner#finish!` and rings once at EVERY end —
  its cone's end, a limit, a stop, a give-up — never for a crawl under no
  request or a begin its request refused.
- *No.* `bin/nabu no NAME` (a basket: every open item) records `refused`
  on an asked card and `cancelled` on an answered or running one, with the
  owner's words (`--words`; default the command as typed); a live run
  stops at its next guard check, within one `TICK`; a run waiting its turn
  never starts. One sentence per card: the card's `on_no` for a refusal.

*The register* (`Nabu::Ops::RunRequests`, one renderer): every write that
changes a state (filing, an answer, a run's first begin, its end, a
withdrawal, the gate, the migration) re-renders the register under the
same lock, atomically, at the path the settings overlay names under
`boards.run_requests` (`local/config/settings.yml`; a relative path is read
against the repository root; tracked code names only the key). No key =
no render, said in one line. A progress write (every `TICK`) never
renders. Sections: Asked, Answered, Running (cards, oldest first; a basket
a heading with its total estimate) and Ended (a table, newest first: every
card since the gate mark, then up to 20 before it). `bin/nabu requests`
prints the same text in the terminal (heading marks dropped; `--json`,
`--ended N`), `bin/nabu requests show NAME` one card in full,
`bin/nabu requests render` renders now, and `bin/nabu requests board PATH`
sets the one settings key (a text edit: every other line of the overlay
kept byte for byte, its mode kept, nothing of it printed — the overlay
holds a secret). `rake boards:check` (`Nabu::Ops::RunRequestsCheck`)
re-renders a register that differs from a fresh render (stale or
hand-edited; the "Rendered" date line ignored) through `render!` and says
so in a NOTE — the register is the cards' render, so nothing is lost —
failing only when that render cannot be written; it fails on an asked
card filed before the gate mark,
and any record in an older shape (the old folder present, or a card not
in format 3); no key = the register finding skipped, said in a note. The
desk report (`rake boards:desk`) has a `requests` section read through
the gateway: one line per asked card (name, title, estimate, limit, the
answer to type), one per answered or running card, the count ended since
the gate; its decisions head counts "N open item(s) + M run request(s)
asked".

*The migration* (`Nabu::Ops::RunRequestMigration`, `bin/nabu requests
migrate [--supplement FILE] [--dry-run]`, run once): every record of the
older folder `local/config/run_approvals/` (format 1 — approvals written
before requests existed — and format 2 — numbered requests and approvals)
is read by the migration's own raw reader, joined to its run cards (the
exit status and result line decide the outcome; a record whose run card
is absent stops the migration — the outcome is never guessed), named in
old-number order, mapped field by field (an approval nobody requested
reads `asked` by the owner with a `reconstructed` line saying it was never
asked; the old line of reason becomes `what` unless the supplement gives
one; the price at filing becomes the estimate and its basis, "at filing:
…"), written through the gateway (`import!`, each card validated) and the
old folder removed only when read = written = valid. The sixteen records
the box held carry their outcome and note as data, checked against what
the records and cards say (a mismatch stops it); the one whose job ran
outside it reads its end from the history ledger's run row (local time
there, converted to UTC). The supplement (instance data, keyed by old
number: `what`, `follows`, `queue_row`, `decision`, `changes`) fills what
the old records never carried, each field listed under `reconstructed`. A
second run prints "nothing to migrate"; an interrupted one re-derives the
same bytes and then removes. `--dry-run` prints the table and writes
nothing.

A card limits hours always, and the other meters
each only where the kind's runner can meter it: hours (every kind — the
elapsed time across all its runs), passages (embed, lemma — handed to the
command's own `--limit`), bytes (embed, lemma, reuse — the growth of the
kind's store: vectors.sqlite3 with its WAL, the language's lemma-shelf
directory, `local/reuse/`), and a SHARE OF A WHOLE in percent (embed, of
`unembedded` — the cheap census's count, measured when the first run under
the approval starts and frozen there, so a restart never re-bases it; a
share is never an overrun tolerance over a price). When an absolute and a
share bind the same meter, the tighter wins.

*The loop's start*: accepted only for an approval in force of exactly that
kind and scope (several never add up — the newest governs), its share's
whole measured, no live run under it, no limit spent, and the run's price —
for an embed under a passages allotment, priced for the smaller of its
owed count and that allotment — inside the hours left (an unpriced run is
admitted: the runner enforces every limit). With none in force it files
the numbered request above (or names the waiting one). Each refusal is one
line naming the closed or revoked approval, the other scope that is
approved, the spent limit, the live sibling or the price past the hours
left. A larger scope or a higher limit needs a new request.

*While it runs* (`RunApprovals::Guard`): the child begins its run under the
approval (`begin_run!`, under the lock: died runs settled, refusals
re-checked) and receives its allotment — what every limit has left after
every earlier run under the approval. A `StepRun` asks the guard on every
output line and, while a step is silent, every `MONITOR_POLL` (15 s); the
crawl asks it with every stop check. Hours on every ask; the store's bytes,
a progress write to the approval and a closing (revoked, cancelled, handed
back) once per `TICK` (60 s). At an hours or bytes limit (or a closing, or
a progress write that fails) the run stops itself cleanly: a `StepRun` interrupts its own process
group (the step in flight stops as under `runs stop`), a crawl stops before
its next request; the card ends `stopped`, exit 0, the result line naming
the limit (`limit reached — hours: this run's 2h under request <name> is
spent`). A run that processed its whole passages allotment ends `stopped`
the same way. At the end the run's consumption, exit status and result
line are written back (`Guard#finish!(exit_status:, result:)` →
`end_run!`), and the request ends with the outcome they give. Accounting
is conservative where a number is unknown: a run still live is charged its
whole passages allotment; a run that died is charged its last recorded time
plus one `TICK`, the store's growth since its start when larger than its
last record, and its whole passages allotment unless it reported a count;
so restarts after deaths can never add up to more than was approved.

**The overlap table** (`Nabu::Ops::RunAdmission`, `lib/nabu/ops/run_admission.rb`).
Every kind maps to one resource class: crawl → fetch-only; sync, load →
catalog writer; index, maintain → index writer; embed, lemma, reuse → side
store (vectors, the lemma shelf, the reuse postings); rebuild → rebuild.
Starting class (row) against a live run's class (column):

| starting \ live | fetch-only | catalog writer | index writer | side store | rebuild |
|---|---|---|---|---|---|
| fetch-only | yes, other source only | yes | yes | yes | yes (named, not blocking) |
| catalog writer | yes | queue | queue | yes | no |
| index writer | yes | queue | no | yes | no |
| side store | yes | yes | yes | one per store | no |
| rebuild | yes | no | no | no | no |

"Queue" admits: the catalog write window (`CatalogWriteLock`) serializes the
pair, as before; the table decides and never locks or waits. The verdict is
admit (with notes) or refuse with one line naming the live run. A live run
of a kind the table does not know is noted, never judged.

Where it is asked, each start point keeps its own guard's outcome and
message:

- **sync** — the mid-rebuild refusal (its detector:
  `Ops::DbSnapshot.rebuild_in_progress`) enters the table as a live rebuild
  under the detector's own words, ahead of the live cards; only a rebuild
  refuses a sync, so the outcome is the detector's. A live rebuild card
  refuses the same way. A fetching sync's one-fetcher-per-source rule stays
  the `FetchLock`'s, per source, at fetch time.
- **the rebuild preflight** — each probed writer is classed (the write
  window and a non-trickle fetch lock: catalog writer; a trickle's fetch
  lock: fetch-only; a process: sync → catalog writer, rebuild → rebuild,
  index refresh/maintain → index writer) and blocks by the table's rebuild
  row — the same answers as before. A live side-store card, which no lock
  or process pattern can see, is added as a blocking writer.
- **the trickle start** — after its pidfile and `FetchLock` checks, the
  table over the live cards (a second crawl of the same source refuses).
- **the detached starts** (`nabu runs start load|embed|lemma|reuse|maintain`)
  — the table over the live cards, with the run's own kind, before any
  card is written or child spawned.
- **a finished crawl's own load** — stricter than the table: it starts only
  while no live run but a fetch-only one exists (above).

- **`index refresh`, `index maintain`, `embed`, `lemma-enrich`** (kinds
  index — scope the slugs, comma-joined — maintain, embed, lemma — scope
  the language) — the table over the live cards at the command's start
  (after its own argument and "no catalog / no index" checks, before any
  store opens for writing; `LongRuns.refusal`): a refusal prints
  `<command> refused — <the table's line>` and exits 1. Each then writes
  its own run card through the Recorder (`LongRuns::CommandCard`: this
  process's pid, the declared starter, the price it already computes —
  the refresh's watcher estimate of slices plus forecast shadow, the
  maintain's last ledgered run, the embed and lemma census ETAs; no
  declared heartbeat, so these cards never read stalled but do read died
  and overrun), finished with the command's own summary line, `stopped`
  (exit 130) on an interrupt, `finished` exit 1 on any other error. The
  read-only modes (`embed --status`, `lemma-enrich --dry-run` /
  `--spot-check`) ask nothing and write no card; `lemma-enrich --index` and
  `--index-only` ride the one lemma card (the projection writes
  passage_lemmas, but the run is classed by its kind, side store).

  These commands had no guard of their own against a rebuild or a
  same-class run, so the ask ADDS refusals where they used to proceed: all
  four refuse beside a live rebuild card; `index refresh` and `index
  maintain` refuse beside a live index or maintain card (one index writer
  at a time); `embed` refuses beside a live embed card, `lemma-enrich`
  beside a live lemma card (one run per store). Since only these commands
  write index / maintain / embed / lemma cards, the same-class refusals can
  only meet runs started after this change. A live crawl or a catalog
  writer (a sync, a detached load) never refuses them — catalog writers
  queue on the write window, which is how a detached load's own deferred
  refresh runs beside its card.

## 21. Box transfer — the whole library or part of it

The reconstruction tooling (`lib/nabu/ops/reconstruction/`, the
`nabu reconstruct` commands, the Reconstruction Book in
`docs/reconstruction.md`) moves the library to a second box: the
backup set (what is expensive or impossible to re-acquire) travels as
bytes, the rest re-syncs from upstream, and one private reference
manifest records what the origin box held so the receiver can prove it
arrived.

**One full record, checked in part (scopes).** A second box may take
only part of the library, or take it in stages. The reference manifest
stays ONE full record of the whole holding — every source row, every
backup-set path — and the instruments take a `--scope` that narrows
what they look at (`Reconstruction::Scope`): source slugs, desk names
(expanded through the registry's axis membership), and the path classes
`instance` (local/, the semantic vectors inside it), `crawls`,
`manual`, `huge`, `attics` and `notes` (the checkout's working notes,
`.docs/`, when present) — the kind every backup-set entry carries
(`BackupSet::Entry#kind`, recorded on each `trees[]` row as `kind` and
`source`). A record written before the vectors moved into local/
carries them as a tree of their own (`db/vectors.sqlite3`, kind
`vectors`): `Scope.tree_tag` reads it as the instance's, a whole receive
lands it at `local/vectors.sqlite3` (`Manifest.landing`), and the check
finds it at either place, comparing `local/` without it.

- `reconstruct backupset --scope S` lists — and sizes — only that part
  of the set (the rest stays in the record, unmeasured); with
  `--export DEST` it copies only that part (`Reconstruction::Transfer`),
  digests the copy of that part, and writes the full record beside it:
  every path outside the scope keeps the digest an earlier export to the
  same DEST recorded, or is recorded undigested (`sha256: null`). Copies
  made part by part therefore grow one record, and copying the same part
  twice changes nothing.
- `reconstruct check MANIFEST --scope S` re-digests only the trees the
  scope takes; the rest are counted as "outside the scope, not
  compared", never absent. An undigested tree inside the scope fails —
  the record cannot prove it.
- `reconstruct verify --against MANIFEST --scope S` compares only the
  scope's sources (by slug, desk, or the class of their carried trees),
  and its presence line counts the scope's live sources; the
  library-wide census, the capability homes and the new-source list
  belong to the whole holding and are not compared.

The working notes are checked like any carried tree: right after a copy
they must match the record; notes edited on the receiving box since then
read MISMATCH (the notes moved — a scope without `notes` leaves them out).

A correct partial copy therefore reads correct, and a missing, short or
changed file inside the scope still fails, with the file and byte delta
stated.

**The whole library, and what the operator sees.** `reconstruct
backupset --whole` puts every registered tree in `canonical/` in the set
— wired sources whatever their last sync measured, unwired ones and the
modules (sister repositories) too (`BackupSet`'s `whole:`) — beside the
instance (the vectors inside it) and the working notes, so each attic travels
inside its tree, no attic-only entry remains and nothing is re-fetched
on the receiver. The export's record says `whole: true` (`false` for the
combined set), names the size of this box's databases (`db: {bytes}` —
the catalog and fulltext family `RebuildPreflight` would drop), and
carries the licence grant row (`grants.yml`) and provenance row
(`grants-provenance.yml`) of every carried source recorded as granted.
Its restore is the one whole receive below, and the card and the
closing line say so. An
export judges its destination FIRST (`Reconstruction::Destination`),
before the set is sized: a directory or creatable, its volume mounted
when the path lies under `/Volumes` (the refusal lists the mounted
volumes), and — once sized — room for what the copy still lacks; a
refusal is one line, and a system error during the copy is reported the
same way. Every pass over the set's bytes reports to one
`Nabu::ByteProgress`: the copy (each file's size as rsync lands it, via
`--out-format`; an entry settles at its full size, so files already at
the destination count as done), the digest and `reconstruct check`
(files are hashed in 8 MiB chunks, so one large file moves the line),
and `receive`'s two checks and its copy. The line names the path, its
place among the paths, bytes done of the total, percent, rate, time
left and elapsed; on a terminal it is rewritten in place and clamped to
one row, in a log it prints every 30 seconds, and a heartbeat thread
re-renders it while a single statement holds. The sizing pass (one `du`
per path, each tree sized once) names the path it is on. With
`--export` the card is one line per path class; the full list stays the
card on its own.

**Receiving the whole library is one command.** `reconstruct receive`
with no scope, in a fresh clone, takes a whole copy: (1) the
drive's copy against its record, every tree; (2) every tree copied into
the checkout by `rsync -a` (never `--delete`; attics inside their
trees), then the record itself beside `db/` — where `reconstruct verify
--against reconstruction-manifest.yml` and the rebuild's disk estimate
read it; (3) the checkout against the same record; then it PRINTS, never
runs, what remains: `bundle exec rake tools:embed tools:hooks`, the
rebuild, and `reconstruct verify --against reconstruction-manifest.yml
--strict`. Before anything copies it refuses, one line each, a record
that is not a whole copy's (a record predating the `whole` key counts
when it carries the instance and no attic-only entry), a checkout that
already holds a library (`db/catalog.sqlite3`) or an instance of its own
(files under `local/` the drive does not carry — the instance is
restored, never merged), and a volume without room for what the copy
still lacks plus the rebuild after it
(`RebuildPreflight.fresh_estimate` × the 1.25 headroom). Interrupted, the
same command continues: rsync copies only what is missing, and the rsync
temp files a hard-killed copy left (`.NAME.XXXXXX`, absent on the drive)
are swept before the after-copy check would read them as a mismatch; a
Ctrl-C says a re-run continues (`Nabu::CLI.interrupted_line`).

**The receiving side needs no path** (`Reconstruction::Discovery`). With
no argument, `receive` and `check` look for an export's record on every
mounted volume — the entries of `/Volumes` (`NABU_TRANSFER_VOLUMES`, a
`:`-list, stands in for it: a drill aid) — at the top of each volume and
one or two folders down, never deeper; the system volume (an entry
resolving to `/`), hidden entries and unreadable folders are skipped
quietly, and a file that is not a transfer record is no export. One
found is named in the command's first line and used; several are listed
(folder, the record's date, the bytes it digested, whole library or
scope) and the command stops for one to be named; none names the
volumes looked on. With `--scope`, only a record of that scope counts: a
scoped export's record carries `scope:` (the scope of the export that
last wrote it). A path that does not exist, or that holds an unexpanded
shell variable (`$`), is one line followed by that same listing. The
export's closing line names the real folder and gives the receiving
command without a path; the card's restore order does the same.

A box with no database replaces nothing, so the rebuild preflight's
"what it replaces" would be zero; it prices the build by
`RebuildPreflight.fresh_estimate` instead — the record's `db` figure,
else the canonical trees the record lists, else `canonical/` here, each
of the last two × `CANONICAL_RATIO` (1.5; measured 1.44 on the
reference box) — and says which.

**Receiving a scoped copy is one command.** `reconstruct receive
--scope S` (`Reconstruction::Receive`) runs the receiving box's whole
half in order and stops at the first failure: (1) the drive's copy
against its own record for the scope (the scoped check over DEST);
(2) the copy into the checkout — each tree the record names in the
scope (`canonical/<slug>`, or its `.attic/`) and, beside each crawl
tree, the approvals and run cards the export carried for it
(`Carry.state_files` read over `DEST/local`); (3) the checkout against
the same record; (4) the positions card against the record; (5) each
received source's licence grant the record carries, written through the
grants gateway (`GrantGate#carry!`: the row as the sending box recorded
it, its provenance row appended to the instance's provenance file), then
the received sources enabled through `nabu enable`'s own gateway; (6) each
received source's next command (`runs start load SLUG`, and `runs start
crawl SLUG` where the record carries a crawl position), and the verify
to run after the load, naming the drive's record — it starts
nothing. Files travel by `rsync -a` through `Nabu::Shell.run`, the
export's own tool: it keeps the mtimes, permissions and symlinks the
digests were taken over, and a re-run copies only what changed, so a
second receive is a no-op and an interrupted one resumes. There is no
`--delete`: nothing here the drive lacks is removed, and the
after-copy check names any such file. Before anything copies, receive
refuses a crawl running here, a crawl tree here newer than the drive's
recorded position, a position this box has already seen past the
drive's (`positions --forget SLUG` is the deliberate step back), an
attic whose source has no tree here yet (a first fetch wants an empty
directory), and a scope taking the instance or the notes —
those come with the whole receive, never merged into a running box's
own. `--dry-run` checks the drive, lists the files new or changed
per path, states any refusal and writes nothing; `--root DIR` receives
into another tree's `canonical/` and `local/` (a one-box drill).

**How strict the arrival check is.** `reconstruct verify --against
MANIFEST` compares every source of the record with this box. A source
the reference recorded holding nothing (no documents, passages, crawl
payloads or pin; a module whose tree the reference lacked, recorded
`tree: false`) and absent here is counted as empty in
the reference, never a miss; a source the reference held anything of
and absent here stays a failure. A module row of a record written before
the mark (`Verify::TREE_MARK_SINCE`, 2026-12-11) carries no `tree` key
either way, so a module absent here is "not recorded": a `note` naming
the sync, never a failure. Carried
trees and pinned downloads must match the reference's counts exactly. A
re-synced source may drift — upstream moved since the stamp — but three
things fail it whatever upstream did, each printed as one `FAIL` line
naming the source and its numbers:

- *loaded but not searchable* — the reference's canary passage misses
  the full-text index here, and re-probing it with this box's OWN text
  of the passage (or, when its urn is gone, this box's own deterministic
  sample of the source) misses too. A canary found by its own text is
  drift (the passage changed upstream), never a failure;
- *a pinned download that differs at all* — a source whose adapter
  declares a sha256 pin (`Reconstruction::Pins`: any constant named
  `…SHA256` holding a digest) has the sha256 its fetch arm recorded in
  each `.<arm>-fetch.json` state file written into its manifest row
  (`pins:`); the receiver re-reads them, and a changed or missing digest
  fails. The same pinned bytes parse to the same library, so a pinned
  source's counts are held to exactness too;
- *a shortfall past 2%* (`Verify::SHORT_LINE`) of the reference's
  documents or passages — its held count, for a crawl source. 2.1% short
  fails; 1.9% short passes with a `note` line saying so. Growth is never
  a shortfall.

**A live crawl is paused for its own copy.** A crawl running on the
origin box during an export is paused for the length of its own
source's copy (`Reconstruction::CrawlPause`, wired through the long-run
control surface's own crawl stop and start): the crawl's stop flag ends
it cleanly between requests, the copy waits until its runner's pid file
is gone (a crawl that ends by loading what it fetched keeps its process
for the load, which only reads the tree), the tree is copied, and the
copy is checked EXACTLY against the paused tree — the two digests equal
byte for byte, no tolerance for a moving target — before the crawl is
started again, under the approval its live card named. That digest is
the one the record carries. A tree that moved is refused and not
recorded; a failed copy still resumes the crawl; a crawl that does not
end within the wait (`CrawlPause::WAIT`) is not copied, and the message
names the restart command. The other trees' copies never wait on it.

**Long runs travel by their position, never by their process.** A long
run's resumable position is what it has already written: a crawl's
canonical tree (its held payloads and the paced-crawl engine's ledger,
§19), an enrichment's own store (vectors, the lemma shelf, the reuse
postings), so it travels in the copy and the run resumes on the other
box from the point reached. What never travels live is the process.
After every copy the export rewrites the COPY of `local/`
(`Reconstruction::Carry`, through the gateways that own the files —
never this box's own `local/`):

- every run card recorded `running` or `stopping` arrives `stopped`, its
  pid stripped, ended at its last heartbeat, its result line naming the
  command that resumes it there (`RunCards#carry!`): `bin/nabu runs start
  crawl SLUG` for a crawl, `runs start load SLUG` for a load, `runs start
  KIND SCOPE` for an enrichment (which continues from what it wrote);
- every approval entry still open is closed `carried`, pid stripped,
  charged like a died run (`RunApprovals#carry_open_runs!`); the
  approval's terms — kind, scope, limits, the owner's words — and every
  earlier run's consumption travel unchanged, so the destination's
  starts are held to what is left;
- crawl pid files, stop flags and seen-position marks under
  `local/trickle/` stay behind (`BackupSet::RUNNER_STATE_EXCLUDES`, and
  removed from a copy assembled otherwise).

Both rewrites are deterministic (no copy-time clock), so copying twice
changes nothing. A scoped copy that does not take the whole instance
still carries each copied crawl source's own state — its approvals of a
crawl or load of it and its run cards (`Carry.state_files`) — so the
crawl position (the ledger in the tree, the approval terms in `local/`)
travels with every copy.

**Either box continues a crawl; neither goes backwards.** There is no
owning box per crawl: each box is a restore point for the other, and
either may continue a crawl from the latest point reached. A crawl's
position (`Ops::CrawlPositions`) is read offline from its lanes — held
payloads, and *settled* ids (held plus every ledgered refusal: the ids
it will never ask again, which only grows) — stamped with the newest
slice time and the box that read it. Each box keeps the newest position
it has seen per source in `local/trickle/<slug>.seen.json` (the
gateway's one file, tmp + rename, raised and never lowered, never
carried by a copy): a trickle's end records where it stopped
(`Trickle::Runner`), and a crawl start (`Trickle::Control#start!`, so
both `rake trickle:start` and `nabu runs start crawl`) refuses a tree
whose settled count is below the mark — an older copy restored over a
newer one — saying both positions. The export records each crawl tree's
position as copied in the record's `crawls:` section, and `bin/nabu
reconstruct positions [--against MANIFEST]` prints, per crawl source,
the tree here, the newest seen here and the copy's position, with the
verdict (restore the newer copy; or `--forget SLUG` to go back
deliberately). The constraint the tooling cannot enforce is the one
user behind both boxes: two boxes never crawl the same source at the
same moment — stop it on one box before starting it on the other.
