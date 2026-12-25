# CLAUDE.md — Nabu project

Nabu: personal research infrastructure for ingesting ancient-text corpora into a local SQLite-backed store. Ruby 3.3+, macOS (Apple Silicon), no cloud dependencies required at runtime. Read `docs/architecture.md` before structural changes; read `docs/02-sources.md` before touching any adapter.

## Sister projects — the Nabu family (consult BEFORE proposing any new repo or data home)

Nabu is the hub of a family of small sibling repos, each a `kind: module` source fetched into `canonical/<slug>/` (check `canonical/<slug>` **and** `~/Dev/<slug>`) and read back through a seam. **Before proposing a new repository, or a new home for derived / curated / reference data, check this list first** — the space is almost always already owned by a sister; a genuinely new sister is an owner decision, never an assumption.

| Repo | What it is | Direction | Seam |
|---|---|---|---|
| **nabu-lects** (`arvicco/nabu-lects`) | lect / language-stage registry — anchors, stages, codemap | consumed | `Nabu::Lects` |
| **nabu-places** (`arvicco/nabu-places`) | place-matching decisions registry (the lects pattern for places) | consumed | `Nabu::Places` |
| **nabu-data** (`arvicco/nabu-data`) | derived datasets (CLDF + Frictionless), DOI'd on Zenodo | **two-way** — Nabu produces via `nabu data build` **and** consumes back | `Nabu::FormLemma`, `Nabu::LanguageDossiers`, … |
| **nabu-edubba** (`arvicco/nabu-edubba`) | the sister school's curated didactic overlay (sign pedagogy) | **two-way** — edubba consumes Nabu's exports downstream; its curated data feeds back (its frequency TSVs are NEVER re-imported — circularity guard) | `Nabu::EdubbaOverlay` |

The WIDER family is larger than this seam table: **nabu-skill**
(`arvicco/nabu-skill`, the published Claude skill) is family too,
with no data seam. Every family-wide operation — hygiene sweeps,
identity work, branch cleanups, release-adjacent checks — enumerates
from the account's project repos, never from this table alone.

**The lect registry is maintained PROACTIVELY (owner rule 2026-11-02):** beside the per-adapter mint (checklist step 8), a periodic **lect-scope review** compares the registry against (a) the planned work-queue items — researching and PRE-minting the anchors/stages the upcoming material needs, so codes exist before the adapters that use them — and (b) the already-integrated content, surfacing registry gaps (bare codes carrying real volume, missing stages, missing parents). The review rides slates on a regular cadence and whenever a queue wave names codes the registry lacks; its yield is the standard aggregated mint PR with researched notes.

**Historic ladders are minted ahead (owner rule 2026-12-22).** When the library holds, or a queued source will bring, text or a dictionary in any stage of a language — historic or modern — the lect registry carries that language's whole historic ladder: every attested stage the field names, from the earliest to the modern language, each with its band, its researched note and its parent edge, whether or not text of that stage is held yet. A stage with nothing held is an empty rung, not a gap; a code folded onto a neighbouring anchor by a codemap alias is not a rung. The check is `rake lects:ladders` (Glottolog's tree as the outside list, ISO 639-3's historical class as corroboration, `config/lect_ladders.yml` for the stages neither carries); it runs with the lect-scope review at slates, and `rake boards:check` fails while a language with held text lacks a rung. Missing rungs are minted as aggregated nabu-lects pull requests with researched notes, never placed one ruling at a time; adapter-checklist step 8 checks and completes the ladders of a new source's languages in the same mint.

**Publications/mints into any sister ride as prepared PRs I open** (branch → build → push → `gh pr create` on `arvicco/<sister>`, body explaining the USE CASE); the owner reviews + merges, and any release/DOI (e.g. nabu-data's Zenodo mint) stays the owner's identity act. Nabu-side targets depending on a sister node stay queued (a work-queue entry naming the PR) until the mint merges and reaches `canonical/<slug>`. Mechanics: architecture §16 (shelves) / §17 (the nabu-data rail); the lect-mint specifics are the adapter-checklist step below; nabu-data's producer contract is docs/nabu-data.md.

## Ground rules

- **TDD is the workflow, not a suggestion.** Write or update the failing test first, then implement, then refactor. If asked to add behavior, produce the test in the same change. Never mark work done with a red suite.
- **Never touch the permanent folders from application code except through the sanctioned gateways.** `canonical/` (the fetched asset) is written only by `Adapter#fetch` and the ad-hoc pipeline; the owner shelves under `local/shelves/` (P71) only by their one write gateway each (`Nabu::LanguageShelf` for dossiers, `Nabu::LibraryShelf` for the library and `Nabu::SourceShelf` for source dossiers — driven by `nabu ingest` — and `Nabu::NoteShelf` for owner notes, driven by `nabu note`; architecture §16); the instance config under `local/config/` only by its write-through CLIs (lect assign, grants, accept-creep, the batch link CLIs). Loader and enrichers are read-only on all of it.
- **Derived data must stay rebuildable — the derivability law (owner-ruled 2026-08-11).** ONLY derived data lives under `db/`: any feature that writes there must survive `nabu rebuild` (drop db, regenerate from the three permanent folders — `canonical/` the asset, `config/` the project definition, `local/` the instance: owner rulings, shelves, the ledger, acquisitions). Anything non-derivable (paid model output, HTR — anything costing money, network, or human review to regenerate) lands in a local shelf through a sanctioned gateway, never in db/. Time-heavy derivation products are enrichment-class too (the cost law, owner-ruled 2026-10-20): rarely updated heavy data pieces sit separately from the normal indexes, in local/ through a sanctioned gateway, triggered by a separate command only — never the normal rebuild — with provenance stamped and staleness visible (architecture §1, §15). If a change breaks that invariant, stop and flag it.
- **No network in tests. Ever.** WebMock blocks all HTTP in the suite; adapter tests run against fixtures in `test/fixtures/<source>/`.
- **Small diffs.** One adapter, one parser family, or one CLI command per PR-sized change. Don't refactor opportunistically across the codebase while implementing a feature.
- **Ask before adding a gem.** The dependency budget is deliberately small (thor, sequel, sqlite3, nokogiri, faraday, rubocop, minitest, webmock). Justify anything new in the commit message.

## Commands

```
rake test                 # full suite (must pass before any commit) — parallel worker processes
                          #   (NABU_TEST_WORKERS=n overrides Etc.nprocessors; NABU_TEST_SERIAL=1 or
                          #   `rake test:serial` = the classic single process; NABU_TEST_TRACE=1 per-job timings)
rake test TEST=test/adapters/perseus_test.rb   # one file, single process
rake lint                 # rubocop
rake lint:fix             # rubocop -a (safe corrections only)
bin/nabu --help
bin/nabu sync <source> --parse-only   # re-parse without network
bin/nabu rebuild --dry-run
rake fixtures:refresh[source]           # re-snapshot upstream sample (network, manual only)
rake tools:embed / tools:stanza[la] / tools:status   # external-tool bootstraps (owner-fired network)
rake tools:hooks          # install the git hook pack (marker scan, mid-rebuild hold, commit-msg hygiene)
rake boards:check         # local-board header sanity + GH watch-list staleness (skips cleanly on public clones)
```

- **External tools install through `rake tools:*` only** (owner rule
  2026-09-03): every venv/model/binary an enrichment lane needs gets ONE
  tracked, idempotent, sha-pinned task in `Nabu::ToolBootstrap` — never a
  list of shell incantations handed to a human. New tool = new step in the
  bootstrap class + its test + the companion doc in `docs/manual/`.

## Ruby conventions

- Ruby 3.3, `# frozen_string_literal: true` everywhere, pattern matching encouraged in parser code (`case node in ...`).
- Plain Ruby objects; no Rails, no ActiveSupport. `Data.define` for value objects (`Passage`, `DocumentRef`, `SourceManifest`).
- Keyword arguments for anything with more than two params. No boolean positional args.
- Errors: subclass `Nabu::Error`; adapters raise `Nabu::ParseError` (quarantines document) vs `Nabu::FetchError` (aborts sync). Never rescue `StandardError` bare.
- Text is always UTF-8 NFC internally — except the named exemption list (`Normalize::NFC_EXEMPT_LANGUAGES`, currently hbo/arc: Masoretic combining-mark order is not NFC-stable and upstream forbids normalizing; owner ruling 2026-07-18, architecture §3) and the per-source list (`Normalize::NFC_EXEMPT_SOURCES`, currently tanzil: texts whose licence forbids any change are stored byte-verbatim, per SOURCE, never per language — the rest of Arabic keeps NFC; owner ruling 2026-11-28, architecture §3). Normalize at the adapter boundary (`Nabu::Normalize.nfc`), never downstream. Any encoding fix gets a regression test with the offending bytes as fixture.
- SQL only through Sequel datasets/models in `lib/nabu/store/`. No SQL strings elsewhere. Schema changes only via numbered migrations in `db/migrate/`; never edit an applied migration.
- Shelling out (mutool, git): through `Nabu::Shell.run` (captures stdout/stderr, raises on nonzero) — never backticks scattered in code.

## Testing conventions (Minitest)

- Test files mirror lib: `lib/nabu/adapters/perseus.rb` → `test/adapters/perseus_test.rb`.
- **Fixtures are small, real upstream samples** (2–3 documents per source, trimmed but structurally intact), checked into git. Never hand-write fake TEI/CoNLL-U — trimmed real files only, so fixtures document actual upstream quirks.
- **Skips are a failure on this box (owner rule 2026-09-03).** Restricted-source tests skip-when-absent so PUBLIC clones stay green — but on a box carrying `local/fixtures/` at all, every skip escalates to a failure (`test_helper`'s StrictSkips gate; `NABU_ALLOW_SKIPS=1` is the deliberate escape hatch). A skip here means missing coverage: re-cut the sample from the box's own `canonical/` asset (each `local/fixtures/<slug>/README.md` records the recipe), never shrug it off.
- Every adapter must pass the **shared conformance suite** (`test/support/adapter_conformance.rb`): manifest validity, discover→parse round-trip, URN uniqueness and stability across two parses, NFC output, non-empty passages, license class present. New adapter = include conformance suite + source-specific tests.
- Store tests run against in-memory SQLite (`sqlite::memory:`) with migrations applied fresh.
- Idempotency is always tested: load fixture twice, assert row counts and revisions unchanged.
- Enricher tests stub model calls (WebMock); one recorded-shape fixture per API so response parsing is tested against reality.

## How to add a new adapter (checklist)

1. Read the source's entry in `docs/02-sources.md`; confirm license and note `license_class`.
2. `rake fixtures:refresh[<source>]` won't exist yet — manually snapshot 2–3 small real documents into `test/fixtures/<source>/`, with a `README.md` noting retrieval date and URL. **Enumerate upstream's delivery grains at fixture time** (volume / article / page / record / index…): the README names every grain upstream serves and which one the adapter takes as the document. For every REJECTED grain, pin one real specimen in the fixture tree beside the accepted ones, and have the adapter test assert it skips by rule (counted in `discovery_skips` with its note, never dropped silently). After the first real sync (step 6), reconcile the document count against upstream's OWN advertised count (its index, catalog total, contents list): accepted + skipped-by-rule must account for what upstream says it serves, and the reconciliation (both numbers, the residue explained) goes in the class comment.
3. Write `test/adapters/<source>_test.rb`: include conformance suite, add source-specific assertions (expected URNs, passage counts, a known text snippet).
4. Implement `lib/nabu/adapters/<source>.rb`, composing an existing parser family if one fits. If a new parser family is needed, it gets its own class + tests first. **If `#fetch` materializes anything into `canonical/<slug>/` beside upstream's tree** (a tarball extraction, a pinned sidecar file), **declare it in `self.materialized_paths`** (Q59-a) — undeclared artifacts make the tree weak-identity and the source re-parses on every incremental rebuild.
5. Register in `config/sources/<slug>.yml` (`wired: false` until first real sync is verified).
6. `bin/nabu enable <source>` (the box-local profile step — sync refuses un-enabled sources), then run a real `bin/nabu sync <source>` manually; eyeball `nabu status` counts and 5 random passages (`nabu show`), **and probe `nabu search` with a known string from the new source** — loaded is not searchable: a sync that lands rows but dies before the reindex starts leaves the source invisible to FTS (two sources shipped unsearchable this way, 2026-10-14); then flip `wired: true`.
7. **Core-layer postures (P59-4/P61-0 — no adapter without them):** run `bin/nabu layer suggest <source>` after the first sync, then record the postures — for lects a rule in `config/lect_facet_rules.yml` or an override row in `config/lect_overrides.yml` (rules and overrides that transcribe upstream's OWN metadata onto existing registry nodes are ordinary parse-time work, written with their reasoning; only judgment-grade assignments — contested classifications, new bands, re-parenting — escalate), or a `lect:` declaration in `config/postures/<slug>.yml` (`identity` — the bare code is the claim — is an honest answer; `pending` must name its candidate); dating/places/script declarations likewise (`undatable`/`unplaced`/`implied` are honest answers). The suite fails on a posture-less source. **The aggressive-mining policy (owner rule 2026-09-26): ALL fetched metadata and content is mined for the library axes (dates/places/genre/kind/lects) as a matter of course** — `undatable`/`unplaced` are honest only when the asset truly carries nothing; an adapter that fetches axis-shaped fields and drops them is a defect, not a scope choice, and deliberate coarseness must be DECLARED in a comment, never silent. Typed upstream dates and attributed composition-era dates (as their own labeled class) both count. Upstream genre/kind/work labels are mapped onto the house taxonomy at parse time as the loop's own call — fold tables in `config/kind_map.yml`, each line carrying its reasoning comment — and only taxonomy-changing or genuinely forkful mappings escalate.
8. **Sister mints ride as PRs (owner rule 2026-08-13, generalized 2026-08-28) — see the Sister projects section above for the family and the PR discipline.** The lect case, in full: if the source's lect/language claims need registry nodes that don't exist (a new anchor, stage, or codemap row — check `canonical/nabu-lects` AND `~/Dev/nabu-lects`), formulate a small lect package immediately: a branch + PR on `arvicco/nabu-lects` (lects.yml/codemap.yml + CHANGELOG entry, `bin/validate` green) whose body explains the USE CASE — which source, which claim, what the census shows, what stays deliberately coarse. **Concurrent mints aggregate into ONE PR** (owner rule 2026-08-13: every package touches the codemap alias suite and the CHANGELOG head, so parallel PRs conflict on the first merge — batch them). Nabu-side rules/codemap targets stay queued (work-queue entry naming the PR) until the mint merges and reaches `canonical/nabu-lects`; the posture records the blocked state honestly. Precedents: nabu-lects PR #3 (ast/an, OSTA; merged) and PR #4 (sv:old + it:old aggregated after its halves conflicted as separate PRs).
9. Update `docs/02-sources.md` status column.
10. **Write the source dossier with the adapter** (the local-source shelf,
    `nabu list --export-source-dossiers` scaffolds; content-first prose —
    what the texts ARE, who wrote them, languages, license — never sync
    history or internal ids), and mention the slug on `docs/library.md`
    when the source goes live. The suite's dossier-coverage guard fails a
    descriptionless source on this box.

## Claude Code working agreements

- **Surveys and consideration documents go to gitignored `.docs/` (surveys under `.docs/surveys/`), never `docs/`.** The repo is public; scouting reports, strategy briefs, and any document produced for the owner's consideration are working material, not publications. Publishing into `docs/` is the owner's explicit decision. (2026-07-16: ALL surveys, including formerly public ones, live in `.docs/surveys/` — `docs/*-survey.md` paths in older text are historical.) (Agents in worktrees: gitignored files don't cross merges — deliver consideration material via your final report instead.)

- **Plan before code on anything multi-file.** State the file list and test plan first; wait for nothing — proceed — but the plan goes in the response so drift is visible. **At planning time, consult the Sister projects section**: any new home for derived / curated / reference data almost always belongs to an existing sister (nabu-lects / nabu-places / nabu-data / nabu-edubba), not a new repo — verify against the family before proposing one.
- When a test fails, fix the code or the test's incorrect expectation — never weaken an assertion to green. If upstream fixture reality contradicts the spec, say so explicitly.
- Don't invent upstream formats. If unsure how a source structures its data, inspect the fixture; if there is no fixture, ask for one rather than guessing.
- Long-running/network operations (real syncs, fetches, re-parses, fixture refresh) are LOOP-executed (owner rule 2026-09-14, superseding the original human-initiated stance): adopting a packet or phase authorizes its network operations, and the loop runs them — announced, ticked, and verified — rather than handing the owner commands. The owner's desk keeps only decisions and identity acts. Claude Code runs `rake test` and `rake lint` freely. **EXCEPTION — rebuilds (owner rule 2026-09-26): `nabu rebuild` in any flavor is an OWNER-FIRED, INTER-PHASE step, never fired inside a phase.** Derivation-core edits dirty every stamp, so an "incremental" becomes a full replay of the whole library; a phase's live passes are the ENUMERATED targeted set (`sync <slug> --parse-only` per changed adapter + builder refreshes), and the dirty stamps simply wait for the next owner-fired rebuild ("syncs do not stamp" is the documented safe state).
- Keep `docs/architecture.md` truthful: if an implementation decision deviates from it, update the doc in the same change.

- **Site freshness rides the phase gate, from one source of truth.** The gate also runs `bundle exec rake site:check` (dossier-drift: every registered source's local-source dossier written, every described live source on docs/library.md) — the suite's `test/source_dossier_coverage_test.rb` enforces the same check on this box so the duty cannot silently lapse again (92 descriptionless sources accumulated unseen, 2026-10-13). At every gate, *after* the gate's syncs and re-parses land (so the catalog is the state being published), run `bundle exec rake site:refresh` — it regenerates `site/_data/census.yml` (the SSOT: every library-wide headline number — documents, passages, codes, sources, dictionary/gold/silver totals, desk count — stamped today) and the axis pages from the live catalog. The site's prose pages render those figures through Liquid (`{{ site.data.census.* }}`) and MUST NOT hardcode them, so the refresh is the *only* number-entry step. Two suite guards enforce it: `test/site/site_data_test.rb` (SSOT shape) and `test/site/site_prose_ssot_test.rb` (no page hardcodes a headline figure or carries a stale literal). A new headline number a page needs = a new field on `Nabu::Ops::SiteData#census`, never prose. Full routine: `site/MAINTENANCE.md` duty 1.
- **External communications and other private workflow follow the owner's local protocol** (untracked; imported below via `@.docs/private-agreements.md`). **Public-surface hygiene (owner rule 2026-08-30):** PR bodies, commit messages, issues, and every git-tracked file carry ONLY technical content and license-provenance facts (grantor, date, terms); internal workflow state — correspondence status, thread/register/queue identifiers, owner-action lists — never appears on a public surface. The suite's `test/public_hygiene_test.rb` guards the tracked-file half.

@.docs/private-agreements.md
- Commit messages: imperative summary line, body explains *why*, references doc section if implementing planned work. One logical change per commit.

## Things that look like good ideas but aren't

- Parsing giant TEI with DOM: use SAX/Reader for anything over ~5 MB (Perseus has such files).
- "Cleaning up" upstream text (fixing typos, modernizing orthography) during parse — canonical means canonical; corrections are enrichments.
- Cross-adapter shared state or clever registries with autoloading magic — explicit `require` + explicit registry in `sources.yml`.
- Storing embeddings or big JSON in `catalog.sqlite3` — vectors go in `vectors.sqlite3`, bulky derived payloads in `enrichments`.
- Hard-deleting anything from the catalog. Withdraw, revise, journal.
- Destructive fetch — a plain `git pull` in canonical/. A pull deletes working-tree files upstream scrapped, and since `db/` is a pure function of `canonical/`, the next rebuild silently loses those documents. All git fetching goes through `Nabu::GitFetch` (fetch objects → breaker → attic upstream deletions under `canonical/<slug>/.attic/` → ff-merge); see architecture §8.
