# The MCP server — talking to the corpus

`bin/nabu mcp` runs a **Model Context Protocol** server: a read-only,
conversational surface over your local nabu corpus, spoken to by an AI client
(Claude Code, Claude Desktop) over stdio. It exposes twenty-four tools — search,
read by urn, concordance, cross-source alignment, dictionary lookup, the
reconstruction walk, intertext (quotation/echo finding), cognates-in-parallel,
the mined links graph, the place desk, the character card, the cuneiform
sign desk, the reference normalizer, passages naming a person, the lemma
card, collocates, keywords, frequency lists, browsing documents, authors, works and the sources, the language desk,
a text's vocabulary, the person desk, the kinds of document held, and coverage —
so a model can look things up in your texts, quote them, and cite them,
without any ability to change the collection.

This is also a **rehearsal for `nabu.ac`** (concept §"eventual read-only query
endpoint" / architecture §9): the same tool contract that will one day sit
behind a public read-only endpoint runs here first, locally, against the real
corpus. What you register today is what that surface promises.

---

## 1. What it is (and is not)

- **Read-only, positively.** The catalog and index are opened
  `SQLITE_OPEN_READONLY` — the SQLite engine itself refuses writes, not merely
  our code declining to. There are no write tools. A conversation cannot sync,
  rebuild, withdraw, or edit anything.
- **stdio, JSON-RPC 2.0**, MCP spec revision **2025-11-25** (newline-delimited
  JSON, one object per line — see architecture §9 for the protocol details).
- **STDOUT is the protocol channel.** The command prints *nothing* else to
  stdout. Diagnostics go to stderr, or to a file with `--log FILE`. This is why
  you never run `nabu mcp` to read output yourself — a client drives it.
- **Lazy and resilient.** The openers are resolved per tool call, so a corpus
  that is absent at launch and appears later, or is rebuilt mid-session
  (`nabu rebuild` deletes and recreates the catalog), is picked up without
  restarting the server. Missing/rebuilding/busy corpus states come back as
  ordinary, informative tool responses, never crashes.
- **Optional streamable HTTP** (`nabu mcp --http`): the same tools, the same
  read-only openers and license etiquette, over the MCP streamable-HTTP
  transport — POST one JSON-RPC message to `/mcp`, get one JSON response
  (notifications answer 202). `initialize` mints an `Mcp-Session-Id` header
  every later request echoes; `DELETE /mcp` ends the session. `PORT` sets the
  port (default 8080), `NABU_MCP_HOST` the bind address (default
  `127.0.0.1`), `NABU_MCP_ALLOWED_ORIGINS` extra browser origins (loopback
  origins always pass; others get 403). Bound to loopback, the server also
  answers only a `Host` of `localhost`, `127.0.0.1` or `[::1]` (any port;
  else 403), so a web page that points its own name at the machine (DNS
  rebinding) is refused; any other bind checks no `Host`. Deliberately omitted: the GET SSE
  stream (405 — the server never initiates messages), SSE responses and
  resumability, authorization, TLS (terminate in front). The exact subset is
  the class comment of `Nabu::MCP::HttpTransport`. A by-hand check:

  ```
  PORT=8081 bin/nabu mcp --http &
  curl -si http://127.0.0.1:8081/mcp -H 'Content-Type: application/json' \
    -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}'
  # then repeat with -H "Mcp-Session-Id: <the header above>" for tools/list, tools/call
  ```
- **A demo library for images** (`rake demo:build`, `Nabu::DemoBuild`):
  syncs a small open/attribution-only starter set (SBLGNT, Vulgate, World
  English Bible, OSHB, LSJ + Lewis & Short, the Achemenet Babylonian texts
  — whose sync writes CDLI reference edges into the links journal — and
  the Oracc Sign List, shipped as its two read-seam files, plus the core
  instruments) into
  a self-contained directory (default `tmp/demo`) and refuses — before any
  network, and again on the built catalog — to bake anything non-servable.
  Point the server at it with `NABU_ROOT=<dir>
  NABU_CONFIG=<dir>/config/nabu.yml`; `demo-census.json` inside records what
  was baked and its size. `rake demo:plan` prints the plan and runs the
  guard offline. The Dockerfile's `demo` target bakes a prebuilt slice in.
- **Publishing the demo image** (`Nabu::Ops::DemoPublish`): the slice needs
  the maintainer's full library, so the image is built and pushed locally —
  `rake demo:publish` runs one multi-arch (amd64 + arm64) `docker buildx
  build --target demo --push` tagged `:<server.json version>` and `:latest`,
  refusing an unfinished slice or a `server.json` whose OCI identifier does
  not match its version, then pulls the tag back and smokes it.
  `rake demo:smoke` (or the dependency-free `script/demo-smoke IMAGE --
  DOCKER_ARGS`) speaks MCP to an image over stdio: initialize,
  `notifications/initialized`, `tools/list`, one `nabu_status` call. The
  release workflow (`.github/workflows/demo-release.yml`, release or manual
  dispatch only) smokes the public image on amd64 and arm64 runners and
  publishes `server.json` to the MCP Registry with GitHub OIDC.
  One-click installs and hosted deploys (`render.yaml`, Koyeb, Docker's MCP
  Toolkit catalog `site/docker-mcp-catalog.yaml`) are on the site's
  [MCP page](https://arvicco.github.io/nabu/mcp/).

---

## 2. The tools

Every passage in every response carries **urn**, **language**, and
**license_class** (search, concord, align, parallels, similar_to, and links
rows also carry the **source** slug; reference data — gazetteer facts, sign
cards — carries its own license envelope). Preserve those fields when you
quote — see §6.

Every tool refuses an argument its input schema does not declare (contract
bump 2026-11-10): the call returns an `isError` result naming the unknown
argument(s) and the tool's valid ones, so a misspelled or unsupported
filter is never silently ignored.

`tools/list` serves each tool SHORT: the opening line of its description
(what it answers), its parameters in a line each, and one or two
examples. The full text — every lane's grammar, the edge cases, each field
of the answer — is one call away: `help: true` on any tool answers that
tool's whole guide (every parameter with its type, bounds, default and
choices) instead of running it. The short text is held to a budget in
characters (`Nabu::MCP::ToolBriefs`, checked by
`test/mcp/tool_briefs_test.rb`); the sections below are the full guides.

### `nabu_search`

Full-text, exact-lemma, or semantic-neighbour search over the whole corpus.
Give **exactly one** of:

- `query` — FTS5 full text. Words are AND by default; `"quoted phrase"` for
  adjacency; `prefix*`. Diacritics optional: `μηνιν` finds `μῆνιν`.
- `lemma` — exact dictionary form over the lemma index: every tier it holds —
  gold (verified treebank annotation), silver (upstream-automatic
  lemmatization), and equivalence (curated cross-language equivalents). Gold
  hits are unlabeled; every non-gold hit carries a `tier` field (`silver` /
  `equivalence`) — keep the label when you count attestations. `λέγω` finds
  every inflection (`εἶπας`, `εἰπεῖν`, …), including suppletive stems no text
  query reaches. With `lemma`, an optional `morph` — comma-joined `key=value` facets
  in Universal Dependencies vocabulary (`case=dat,number=pl`; keys case, number,
  gender, person, tense, mood, voice, degree; values `dat`, `pl`/`sg`, `masc`,
  `aor`, `opt`, `sub`…) — keeps only attestations with that morphology, each hit
  returning the decoded `morph` evidence. UD treebanks match on their `feats`;
  PROIEL/TOROT positional tags, GLAUx's AGDT `postag`, Diorisis `analyses`,
  BHSA/DSS (ETCBC/Abegg) word features, OSHB `morph`, CorA `msd` (ReM/ReN), IMP
  `msd` (goo300k), Menota `msa` and Coptic Scriptorium `pos` tags (what the
  tag fixes: polarity, pronoun type, definiteness, finiteness) are decoded
  into the same names (Hebrew/
  Aramaic add `state`, `stem`, `conjugation` — conventions §6.1); ORACC
  has no inflectional morphology, so those facets never match it (honest
  absence). `morph` requires `lemma` (bare morphology search is out of scope).
  Lemma hits from sources that store upstream's own token gloss (bhsa,
  achemenet: English; aes, tlhdig: German) carry `token_gloss` — DSS hits
  too, borrowing BHSA's gloss through the `lex_etcbc` crosswalk; an optional
  `gloss` word (also only with `lemma`, composing with `morph`, not `near`)
  keeps only attestations whose token gloss contains it — `lemma` "דבר" +
  `gloss` "word" separates BHSA's consonantal homograph from "speak".
  `gloss` WITHOUT `lemma` (and no `query`) is the gloss lane — see below.
  A lemma hit's `license_class` is the lemma row's: a lemma layer laid on
  another source's text (the lemmatized Pāli canon, non-commercial, on the
  open SuttaCentral text) is the stricter of the two, and such a hit
  carries a present-only `passage_license_class` naming the passage's own.
  With `lemma`, an optional `sort: "date"` serves the page oldest first
  instead of in passage order: each document sits in the century the lemma
  card (`nabu lemma`) gives it — the midpoint of its dated envelope — then
  by its own dated row, and each hit carries a present-only `date` object
  `{span, basis, century}` (`basis` the date class: `composition`,
  `artifact`, `edition`, `silver`…; an undated document's hit has all three
  null). Attestations in undated documents sort last and the `note` counts
  them; it also cautions when hits rest on automatic (silver)
  lemmatization. `sort` is refused with `near`, `scan`, `count` or a
  `query`.
  A `lemma` that misses because the word is an inflected form, not a
  dictionary form (`lemma: "tulit"`), answers with a present-only
  `form_of` array beside the empty `matches`: every lemma the spelling
  belongs to, most-attested first, each `{lemma, passages_spelled,
  attestations, sources}` — `passages_spelled` the passages whose lemma
  rows carry that spelling (every language; the surface-form table is not
  keyed by language), `attestations` the lemma's own counts per language
  and grade (`gold` verified annotation, `silver` automatic) within `lang`
  when given, `sources` its top three source slugs. The `note` names the
  lemma to search instead (`tulit is not a lemma here — it is a form of
  fero (695 passages), …`). It is read from the precompiled form index
  (the same answer as the CLI's `nabu lemma tulit`), never a scan; on a box
  whose index predates it the note says so and names
  `bundle exec rake index:lemma_form_index`.
- `similar_to` — a passage urn: its **semantic** neighbours instead of a text
  search (2026-09-03), read from the local vector store that `nabu embed` builds
  ([embed.md](embed.md)) — other witnesses of a verse, passages saying the
  same thing. Same-language only (cross-language retrieval measured
  unreliable and is not served), banded `close`/`near`/`loose` rather than
  raw scores, the model named in the payload; composes with `limit` only.
  Before the store is built, or for a passage outside the embedded scope,
  the response is an honest build hint, never a silent empty list.

An optional `near` turns either mode into **proximity search**: keep only hits
where `near`'s term occurs within `window` words (default 10, `0` = adjacent) of
the `query`/`lemma` in the **same passage**. It is FTS5 NEAR over the folded
search forms — order-independent (`A … B` and `B … A` both count), the window
counting folded tokens (so a cuneiform sign-joined word, folded to several
tokens, reads tighter). With a `lemma` anchor the lemma first expands to its
attested surface forms, so `lemma: "λέγω", near: "κύριος"` finds `τάδε λέγει
κύριος`. Both matched terms are marked ⟪so⟫ in the returned snippet.
Cross-passage adjacency is out (the passage is the unit); `near` does not
compose with `morph`. The document filters below compose with `near` too;
when they thin a `lemma` anchor's first window, its matches are walked on in
corpus order (bounded, the note saying so when the bound stops the walk).

Optional `lang` (ISO-639-3), `license` (exact class), `limit` (default 10, max
50). Optional `source` (one source slug) and `axis` (a research axis from
`config/axes.yml` or a functional set — `core`, `signs`, `quickstart` —
comma-joined for a union) scope hits exactly like the CLI's
`--source`/`--axis`, through the same `Query::SourceScope`: they compose with
text, lemma and `near` search and with the fuzzy/translations/annotations/
gloss lanes (the sense lane takes `source` only; `similar_to` neither), and an
unknown slug or axis is an `isError` naming the valid set, never an empty
page. Optional `meter` / `meter_pattern` (2026-07-25, text search only — refused
with `lemma`/`near`): restrict hits to metrically **scanned** passages — the
pedecerto (Latin) / hypotactic (Greek) meter enrichment layer — matching the
meter code/name (`H`, `P`, `dactylic hexameter`) and/or the exact foot
pattern (`DSDS`), case-insensitively. The response note names the source
layer when the facet is active, and an empty layer or unknown code explains
itself (known meters listed) rather than returning a silent zero.

Optional `words` (2026-07-31, text search only — refused with `lemma`/`near`): the
Tibetan word-grain filter. Tibetan is indexed at **syllable** grain (tsheg-
delimited), so a multi-syllable query also lands on an accidental syllable run
crossing a word boundary; `words: true` keeps only hits whose matched span
aligns with word boundaries per the nabu-data `xct/segmentation` dataset (any
aligned occurrence in the passage counts; filtered-out hits are simply
absent). When the filter ran, the response carries a present-only
`word_grain: true`; a non-Tibetan query or an unsynced nabu-data module
degrades to plain search with a present-only `word_grain_note` mirroring the
CLI note — never an error.

Optional `exact` and `word` (text search only — refused with `lemma`/`near`/
`words`, `scan`, `count` and `total`, as the CLI refuses `--exact`/`--word`):
`exact: true` keeps only hits holding the query's own glyphs (the default
fold finds 學 for 学; `exact` does not); `word: true` keeps only hits where
the query lands on a word boundary (ἦ finds ἦ, not ἦμαρ), and is refused for
spaceless CJK and kana. Optional `gold_only` (with `lemma`, not `near`)
keeps the gold, hand-verified rows and leaves out the silver and
equivalence rows. Optional `loans` (with `query`, `lemma` or `near`, and on
`nabu_concord`) keeps the passages carrying a token borrowed from the code
(`grc`, `hbo`, `arc`, `lat`, `egy` — the Coptic Scriptorium loan layer).
Optional `within`, the string `"LAT,LON,KM"` (`"59.86,17.64,50"`), keeps the
documents whose find-location — the coordinates a source asserts (rundata)
— lies within the radius; documents without coordinates fall out.
Optional `fold` (a text query — page, `scan`, `count` or `total` — not
lemma/near): where a transliteration's marks are consonants (Ugaritic,
Phoenician and the like) a hit keeps the word's consonants as typed — ḫlm
is not hlm or ḥlm, the others counted in the note — and `fold: true` lets
them go. `count` and `total` count under the same rule as the page, as
`search --count` does: the passages that keep the consonants, the like
words named in the count's note; when none keeps them the fold is
counted, said so. Each is the CLI's flag of the same name, written in the
record's `command`.

Five further lanes search the SHAPE of the text, each the CLI's flag of
the same name over the same query class and composing with the
arguments that flag composes with (anything else is refused by name):
`sign` (a glyph 𒀝, an OSL name `AK`/`|ŠEŠ.AB|` or an unambiguous reading
value — the passages holding any of the sign's reading values; it IS the
query, so no `query` or `lemma`; with the document filters, `loans`,
`lect` and `script`; the record names the sign and its values);
`charset` (graded reading: the passages whose distinct Han characters
all fall inside the set, fewest characters first, with an optional
`query`, `max_foreign` strangers allowed and named per hit, and
`min_chars`); `signset` (the same over the cuneiform corpora's signs, a
comma-separated set of OSL names or values, with `max_foreign`); the Han
structure filters `radical` (KangXi 1–214), `strokes` (`8` or `8-12`)
and `char_component`, which intersect and compose with a `query`, each
hit naming its `matched` characters; and `gloss_lines: true` with a
`query` — the token glosses upstream lays on the words (bhsa and
achemenet English, aes and tlhdig German), one hit per passage with the
glossed `words`, under `tier`. `charset`, `signset` and the structure
filters take `lang`, `license`, `source` and `limit` only. Every hit
carries urn, language, license_class and source.

Optional document-grain filters (with `query`, `lemma` and `near` alike —
since the 2026-12-23 bump; before it `lemma`/`near` refused them): a `lemma`
under them is read document-first (the lemma rollup names the sources
holding the lemma, their documents are filtered, and only those documents'
attestations are checked), so a dated lemma page is one bounded read:
`from`/`to`/`century` — signed historical years over the
document timeline; `date_basis` (2026-10-13, the CLI `--date-basis` parity) —
a comma list of `artifact`/`composition`/`edition`/`silver`, keeping only
documents whose primary dated row is of one of those classes (an unknown
class is refused naming the known set); `place` — since 2026-08-12 **identity-aware**: a namespaced ref
(`tm:2810`, `cigs:GIR`) matches the document's `place_ref` identity claims
in any spelling, a place NAME resolves through the derived place index and
the registry's decisions (name-LIKE recall kept, one crosswalk hop), a LIKE
pattern stays the name lane, and the response note names the lane that
answered; `script` (2026-08-12) — an ISO 15924-style registry tag (`latn`,
`xsux`) over the held text's `~script` lect axis or the artifact-script
axis; `lect` (2026-08-04) — a nabu-lects id with prefix semantics (errors when
the module is not synced); `kind` (2026-09-14; tree deepened 2026-09-18) — the ruled cross-corpus
document-classification classes (`config/kind_classes.yml`), with **family**
matching at any depth: a path prefix matches its whole family (`funerary` ⊇
`funerary/epitaph`, `literary/narrative` ⊇ `literary/narrative/epic`), a
full path narrows, an explicit `%` pattern matches as given. The honesty buckets are first-class values — `unknown`
(upstream's own "cannot determine") and `unmapped` (a raw value awaiting a
fold rule) — and only classified documents can match: most of the corpus
carries no kind facet and falls out under the filter (`nabu kind census`
lists the classes); `facets` — the CLI's repeatable `--facet NAME=PATTERN`
as an object of facet name → pattern (`{"subject": "왕실-%"}`), every pair
required, any facet at document or passage grain, value or ref matched
case-insensitively with LIKE patterns passing through, at most 8 pairs;
composes with `kind` (both hold).

Further **lanes** replace the ranked text search (contract bump
2026-10-22, plus the gloss lane 2026-11-05 and the annotations lane 2026-11-07 — the CLI flags they mirror, the same query classes, the same
composition sets; any other arg is refused naming the clash):

- `fuzzy: true` — `search --fuzzy` (`Query::Fuzzy`): `query` is a literal
  fragment (editorial `[ ]` stripped, diacritics folded, at least 3
  characters after folding — a shorter one is a usage error) matched over
  the documentary trigram index. Each hit adds a folded `snippet` with the
  match marked ⟪so⟫; the payload's `coverage` lists the sources the index
  covers (those flagged `fuzzy_index`). Composes with lang/license/from/to/
  century/date_basis/place/kind/facets/limit. An index-less fulltext is a
  note, never an error. A `*` anchors the fragment (`*λογια` = at a word
  end, `λογ*` = at a word start, `*λογ*` = anywhere) and a present-only
  `pattern` key says how it was read; a `?` or an inner `*` is a usage
  error. Plain text search (and `near`) refuses a leading/inner `*`, a `?`
  wildcard or a dot between letters as a usage error naming what works —
  it never silently searches a different word.
- `translations: true` — `search --translations` (`Query::TranslationSearch`):
  `query` (words AND, "phrase", prefix*) over the translations held in
  passage annotations (coptic, cdli/ebl `#tr`, the glossed `trans_de`,
  corph, …). Hits are the ORIGINAL passages, each naming the matched `layer`
  (its annotation key path) with a `snippet` of it, matches marked ⟪so⟫; `coverage`
  lists `{source, passages}` per indexed source. Composes with lang (the
  original's language)/license/limit. An unbuilt lane answers the build hint
  (`rake index:translations`). The same call searches the translations held
  as SIBLING EDITIONS (`Query::SiblingTranslationSearch`, added 2026-12-24,
  additive keys): `edition_matches` are the ORIGINAL passages each matching
  translation line aligns to — the pairing nabu_show `parallel` draws — each
  with `translation_urn`, `translation_language`, a marked `snippet` of
  the line and `covers_first`/`covers_last` (the span of the original the
  line covers; `covers_last` null when the bounded look-ahead was cut) and,
  present-only, `translator` (who made that translation, as its document
  states: two English editions of one work are two translators); the
  matches come by work — the works whose translation uses the term most
  first, each from its first use, then round by round (`edition_note`
  says so); `edition_note` counts them; `edition_coverage` lists
  `{source, translation_documents}` per searched source (the count only when
  `lang` names the original's language). With the editions lane able to
  answer, an unbuilt annotation lane is a present-only `lane_missing` note
  beside the matches instead of the whole answer.
- `annotations: true` (bump 2026-11-07) — `search --annotations`
  (`Query::AnnotationSearch`): `query` (words AND, "phrase", prefix*) over
  the searchable text layers declared per source in `Nabu::AnnotationKeys`
  (cantus standardized spellings; regularized/normalized/diplomatic
  spellings; margin notes, footnotes and editors' notes — each layer
  folded by its passage's language or its own declared one). Hits are the
  layer-bearing passages, each naming the matched `layer` (its annotation
  key) with a marked `snippet` of the matching layer; `coverage` lists
  `{source, passages}` per indexed source. Composes with lang (the
  passage's language)/license/limit. An unbuilt lane answers the build hint
  (`rake index:annotations`).
- `gloss` alone (no `lemma`, no `query`; bump 2026-11-05) — `search --gloss
  WORD` with no query (`Query::GlossSearch`): every WORD some source glosses
  WORD in its upstream token glosses, across lemmas ("king" → BHSA's Hebrew
  and Aramaic מלך, achemenet's šarru). Words AND, "phrase", prefix*;
  case- and diacritic-insensitive. Each hit is a word — `lemma` (empty for
  a lemma-less token), `form`, `gloss`, `source`, `language`, `tokens`,
  `passages` — with `urn` = its first attestation and that passage's
  `license_class`; `coverage` lists `{source, words, tokens}`. The
  attestations are the lemma-anchored filter (`lemma` + `gloss`). Composes
  with lang/license/limit. An unbuilt lane answers the build hint
  (`rake index:glosses`).
- `sense` — the `nabu sense TERM` desk (`Query::Senses`): a DCS WordSem id
  (or comma-joined ids) or a sense name matched against the sense shelf
  (`sense_gloss: true` also matches inside the gloss). The payload (`type:
  "sense"`) carries `senses` (id, shelf, urn, headword, gloss, passage count
  — the most-attested first), `sense_total`, `passage_total`, and `matches`
  — the citing passages, each with its `tokens` ({form, lemma, ids}; lemma
  omitted when it is the form). Composes with sense_gloss/limit. An unbuilt
  sense index is a note naming `rake builders:refresh`.
- `tokens` (bump 2026-12-30) — `search --tokens PATTERN` (`Query::TokenSearch`):
  a word, or up to six adjacent words of one sentence, in the CQP bracket
  notation over the stored token annotation — conditions on `word`,
  `lemma`, `pos` (UPOS), `tag` (the treebank's own) and the morphology
  features, joined with `&`, `|`, `!` (docs/token-query.md has the
  grammar and the keys each treebank family stores). Needs `lang` or
  `source`. Each match carries `urn`, `language`, `license_class`,
  `source`, `document`, a `snippet` with the matched words marked ⟪so⟫,
  a present-only `ref` (the treebank's own reference: `JOHN 1.1`,
  `MATT_7.15`) and `words` ({form, lemma, pos, tag, morph}, empty fields
  left out), and a
  present-only `lemma_tier` on automatic annotation; `count: true` answers
  `{count, passages, complete, note}`; `scan: true` lifts the walk's
  ceiling. An unknown attribute or feature name is refused naming the known
  ones. Composes with lang/source/license/limit/count/scan.

`betacode: true` (contract bump 2026-10-22, the CLI's `search --betacode`)
reads `query`, `lemma` and `near` as TLG Beta Code and transliterates them
to Greek (`Nabu::Betacode.decode_query`: case-blind, `*` capitals, the FTS
quotes and a trailing prefix `*` pass through) before any lane runs — text,
lemma, proximity, fuzzy and translations alike. The decoded terms come back
in a present-only `betacode` object (`{"query": "μῆνιν"}`); with the flag off
the payload is byte-identical. A deliberate flag, never auto-detected; it is
refused with `sense`/`similar_to` (ids and urns are not Greek text) and
without a term to decode.

Hits are
relevance-ranked and bounded, with an honest "showing k of N"
note; a no-match response carries a one-line coverage hint so an empty result
is interpretable. Each hit returns urn, language, license_class, source, the
document title, and a bounded text/snippet (lemma hits also return the matched
surface forms, and a morph-filtered hit its decoded `morph` evidence). A hit
whose document is dated carries `date` — `{span, basis, century}`: the bounds
and class of the document's primary dated row (`Query::DateBasis`: the row
`nabu show` renders — document grain, a bound held, composition (a work's
cited date, `config/work_dates.yml`, before the author-era rows) before
artifact before attributed before edition before a silver estimate, then the
earliest) and the century of that row's midpoint — "not placed in a
century" for a document the count by century places in none (a range over
two centuries, a fragment collection or doubtful work dated only by its
author's era, a document `config/century_placement.yml` names) — with the
signed years
`not_before`/`not_after` beside the span and, when the primary row is not a
print's, the edition's print year as `edition` — read for the whole page
at once (two indexed reads), never per hit; an undated document's hit carries
no `date`. A `sort: "date"` page keeps its own `date`, whose century is the
lemma card's (the envelope over all the document's dated rows); the two
differ only for a document dated by several rows.

**Text quality** (contract bump 2026-12-30). A hit whose source's text is not edited carries
`text_quality` — `transcribed`, `corrected-ocr`, `machine-read`, `raw-ocr`
or `machine-translated` (the source's `text_quality:` in the registry,
architecture §5, "Text quality"); an edited hit carries none. `quality`
(comma-joined values) keeps the sources of those qualities and
`min_quality` the sources at that rung or better on the ladder edited >
transcribed > corrected-ocr > machine-read > raw-ocr > machine-translated
— the command line's `--quality` and `--min-quality`, on the text, lemma,
near, scan and count lanes (the other lanes refuse them). `nabu_concord`
takes the same two and labels its rows alike; `nabu_show` states every
record's `text_quality`, edited included.

### `nabu_show`

Read the corpus by urn — the pristine edition text behind a search hit:

- a single **passage** urn → the text plus its full provenance trail;
- a whole **document** urn → the header and its passages in citation order,
  bounded by `max_passages` (default 50, cap 200) with a truncation note;
- an inclusive **range** (`<document-urn>:1.1-1.10`) → a sequence-ordered slice;
- a shortened **citation prefix** between document and passage grain
  (`…:avest020:Y.19.1` over passages `Y.19.1.a/b`, 2026-07-25) → everything below it,
  boundary-exact (`Y.19.1` never swallows `Y.19.10`), served through the range
  shape — term-less browsing without a search hit first;
- `parallel: true` (with `parallel_lang`, default `eng`) → the same work's
  translation, aligned line by line / block by block (CTS editions and, since
  2026-07-11, ORACC tablets ↔ their `-en` sibling documents; since 2026-07-28 also
  cross-source over a `kind=translation` link edge, paired at Degé
  folio/page grain — the Kangyur↔84000 crosswalk).

Withdrawn and retired-upstream items appear, flagged. The owner's notes on the
urn ride in `notes` by default (2026-07-17). Two additive keys appear only when the
fact exists (2026-07-25): `meter` — a scanned passage's metrical code, foot pattern,
and producer (the Pedecerto/Hypotactic enrichments) — and `findspot` —
an epigraphic document's parse-captured Pleiades id resolved through the local
gazetteer dump (id, title, place types; absent dump, absent id, or unknown id
all leave the payload unchanged, exactly the CLI's degradation). Since the
2026-10-22 contract bump the findspot block carries the gazetteer's
`attribution` — `{source, license_class, license, upstream_url, uri}`, the
license verbatim from the Pleiades adapter manifest and the place's own
upstream URI — exactly the envelope the `nabu_place` card carries for the
same facts. A document
classified on the kind axis (2026-09-14) carries `kind` the same way: an array
of `{value, raw}` rows — `value` the ruled class path (multi-label documents
list several), `raw` the upstream vocabulary verbatim, absent when the
mapping had none — and an unclassified document's payload is unchanged.
A dated document's `timeline` block carries `certainty`
(`{tier, upstream, carrier}`, only below certain) for its precision word:
the papyri's graded `low`/`medium` ride `carrier: "hgv-precision"`; a
circa date from any source (`upstream: "circa"`, "Around 1362") rides the
neutral `carrier: "date-approximation"` (additive, 2027-01-02; it read
`hgv-precision` before).

`segmented: true` (2026-07-31) adds the Tibetan word-segmentation lane — the
consumed-back nabu-data `xct/segmentation` dataset read through
`Nabu::TibetanWords`. On a Tibetan-language row (xct/bod/otb) every passage
record gains a present-only `segmented` key: the passage text with a space
inserted at each word boundary, tokens verbatim (trailing tsheg kept) — the
exact rendering `nabu show --segmented` prints, one serializer
(`Query::Show#segmented_text`). When the flag is not applicable — an
off-language row, or a box that has not run `nabu sync nabu-data` — a
present-only top-level `segmentation_note` says why, mirroring the CLI's one
honest note line. Flag off: byte-identical payloads.

`senses: true` (contract bump 2026-10-22) mirrors `nabu show --senses`: each
shown passage record gains a present-only `senses` list — one row per token
citing a sense (`{form, lemma, ids}`), read off the annotations the show
already loaded — and the payload a `sense_entries` map (id → `{headword,
gloss}`) resolving every cited id the sense shelf holds (an unheld id is
simply absent from the map). Not applicable (a source with no ruled token
senses, a dictionary entry, a server started without the facet map): one
top-level `senses_note`. Flag off: byte-identical payloads.

`roots: true` (contract bump 2026-12-29) mirrors `nabu show --roots`: each
shown passage of a Quranic source (the Quranic Arabic Corpus, Corpus
Coranicum) gains a present-only `roots` list — one row per root-bearing
token: `form`, `root` as stored, its `arabic` form, and where the root
reaches the Arabic dictionary shelf the `headings` it is filed under, its
`tier` (strict key, or loose — weak radicals folded), how many `entries`
and the `first_entry` urn (`nabu_define` with `root` reads them all).
Another source, or root keys not built yet: one top-level `roots_note`.
Not with `parallel`.

`context: N` (contract bump 2026-12-26) mirrors `nabu show URN --context N`:
on a passage urn the payload gains a present-only `window` — `{anchor,
passages, more_before, more_after}`: up to N lines before and N after the
passage in the document's stored order, the passage among them, each line
with its urn, language and license_class, and the counts of the document's
lines left outside (`Query::Show#window`; N capped at 99). The window is the
document around THIS line, never the document's first lines; a reader pages
on by asking again with the first or last listed urn. Any other urn answers a
present-only `window_note` instead. A withheld document answers only its
note, window or not.

Two further present-only keys (2026-12-26): `citation` — on a passage or a
document, exactly the text `nabu cite URN` prints (`Query::Cite` rendered by
`CiteFormat.text`, the one renderer: author, title, urn, revision, source and
upstream pin, licence, content hash, Nabu version and library state); and
`document_url` — the document's own page upstream, read from the metadata
field its source's line in `config/document_addresses.yml` names, only where
the catalogue holds a web address there; else, for a source fetched by git
with one pin on GitHub or GitLab whose `canonical/<slug>/` is the checkout,
the document's stored file at the pinned commit in the host's documented
blob form (`Nabu::DocumentAddresses.git_blob`). Nothing else is guessed. A
Perseus-family citation also names the printed edition (`Edition:` — the
TEI header's editors, edition title, place, publisher, imprint date and
series, as `nabu cite` prints it; where the header holds no imprint, the
work's `__cts__.xml` description of the edition, verbatim).

### `nabu_concord`

KWIC concordance over the same search machinery (2026-07-08): one row per hit as
left context / matched keyword / right context, located in the pristine
edition text, in corpus order. Give exactly one of `query`/`lemma`; optional
`lang`, `license`, `limit` (default 10, max 50), `width` (context characters
per side, default 40, max 120). A lemma row's keyword is the inflected form
the passage attests; a quoted phrase (or unquoted words standing together in
the line) is the keyword whole.

Contract additions (2026-12-23, all additive — no existing key changed):

- **Total.** Every payload carries `total` (the matching passages, one row
  per passage) and `total_bounded`. The concordance reads up to 2,000
  matches in corpus order; past that the total is exact only when one index
  count answers it (a text query under `lang`/`source`/`axis` alone, with
  restricted classes included), and otherwise `total_bounded: true` marks it
  as a floor. The restricted license classes are held out of the total as
  they are of the rows unless `include_restricted`.
- **Filters** — `source`, `axis`, `from`, `to`, `century`, `date_basis`,
  `place`, `script`, `kind`, `facets`, `lect`: nabu_search's own arguments,
  resolved by the same helpers with the same refusals. Every one composes
  with `query` and `lemma` alike (2026-12-23, the same day: a `lemma` with
  `from`/`to`/`century`/`date_basis`/`place`/`script`/`kind`/`facets`/`lect`
  was first refused, and now answers with the meaning those filters have on
  nabu_search's lemma lane). A filter the lemma concordance does not take
  is still refused by name; of nabu_concord's arguments, none is.
- **Order** — `sort`: `left1`/`left2`/`right1`/`right2` (the first/second
  word before/after the keyword; `left`/`right` alias the first), `date`
  (the document's primary date, earliest first, undated last), `source`.
  Present-only `sort` key on a sorted payload. A `lemma` concordance sorted
  by `date` (unsampled) whose matches overflow the 2,000 read is read in the
  lemma's own date order, so its rows are the oldest attestations.
- **Sample** — `sample` (1–50 rows drawn from the matches read, replacing
  `limit`) and `seed` (only with `sample`; the same seed over the same
  library gives the same rows). The payload names the `seed` used.
- **Take away** — `format` (`csv`|`jsonl`): the shown rows serialized under
  a present-only `export` key, the same serializer as the CLI's `--out`
  (`Query::ConcordExport`).
- **Manifest** — every payload carries `manifest`: the query or lemma, the
  filters, the sort, sample and seed, the library state (`id`, `recorded`
  date), `total`, `total_bounded`, the date and the Nabu version — what a
  citation of the concordance needs. A cut walk adds present-only `notes`.

Contract additions (2026-12-26, all additive — no existing key changed):

- **Paging** — `offset` (0 or more; refused with `sample`): the lines
  after the first `offset` in the page's order, within the matches read.
  A present-only `offset` key echoes it, and the note names the lines
  shown ("rows 26–50 of …").
- **Each row's date** — `date` `{span, basis, century}`, nabu_search's hit
  shape (the document's primary dated row; all three null when undated).
- **Counts** — every non-empty payload carries `counts`: `over` (the
  matches read, at most 2,000), `complete` (whether they are every match),
  `language` and `source` (`[{language|source, passages}]`, most first)
  and `century` (`[{century, passages}]` in time order, the century each
  line carries — of the document's primary date, or "not placed in a
  century" as in the `by_century` block, after the centuries; `null` =
  undated, last).
- **By century, per million words** — `by_century: true` (a text query;
  composes with `lang`, `license`, `from`/`to`/`century` and `place`, and
  refuses the other filters by name) adds a present-only `by_century`
  block, the reading of `vocab --by-century` (`Query::Century`): every
  dated document that attests the query, not only the lines read —
  `centuries` (`[{century, documents}]` in time order; a document counts
  in the century of its earliest year, a range of two centuries in the
  first), `total_documents`, `multi_century`, and — present only when
  some are — `not_placed` (`{row, documents, why}`, with the rate's
  fields when rated): the dated documents counted in no century, kept
  out of `centuries` and counted in `total_documents` (a range over two
  centuries; a fragment collection, testimonia or doubtful work the TLG
  canon dates only by its author's era; a document
  `config/century_placement.yml` names). For one word or one prefix (`στρατηγ*`) each century
  also carries `words` (the matching words, a repeat counted each time),
  `century_words` (every word of the dated documents of that century in
  the same language and licence, the precompiled `century_words`) and
  `per_million` (`null` where a date window cuts the century), with the
  basis under `per_million`; otherwise a `note` says why there is no
  rate (counts not built yet or made under the earlier dating rule, a
  phrase, a place filter).
- **Consonants and senses** — `fold` and `loans` as on nabu_search.
  `sense` (an id or a sense name, as `nabu sense` takes it) replaces the
  query: the lines whose token cites that dictionary sense (the DCS gold
  tokens and the Vedic treebank cite the dcs-senses shelf), the keyword
  being that token; with `lemma`, that word's tokens in the sense. It
  composes with `lemma`, `source`, `limit`, `offset` and `width`; the
  record (`type: "sense_concordance"`) names the `senses`, the `total`
  (`total_bounded` when only a floor is known) and, with a lemma, the
  `others` words citing the sense. A name that names several senses is
  refused with their ids. The CLI's `concord --sense`.

### `nabu_align`

Cross-source alignment (2026-07-10, architecture §10): one citation of a registered
work rendered across every witness `config/alignments.yml` names — the
flagship is the five-way New Testament (grc/lat/got/xcl/chu, all PROIEL-family
treebanks). `ref` is a citation in the work's scheme (`"MARK 2.3"`;
case/spacing/`chapter:verse` colons normalize) or a passage urn to pivot from
a search/show hit; `work` picks the registry work when several exist.
Witnesses come in registry order, each with status `ok` (sentences follow,
each listing every ref it covers — sentence≠verse), `no_match` (synced, verse
not attested), `not_synced` (registered, no data yet), or `withheld`
(license-excluded). Every sentence row carries urn, language, license_class,
and source — the five NT witnesses are all `nc`, so the labels matter when
quoting.

A single ref is **folded** by default, mirroring the CLI's compact render:
witnesses with nothing at the ref (`no_match` / `not_synced`) are lifted out of
`witnesses` into `absent_witnesses` (each `{label, reason}`, the range shape
below; reason `not_attested` or `not_synced`) with `absent_counts`
(`{not_attested, not_synced, total}`), so the nt hub's ~189 registered
manuscripts do not drown the few attesting ones. Attesting (and `withheld`)
witnesses keep their full blocks, and the note's attestation count still names
the whole roster. `long: true` restores every witness column (both summary
fields then read empty/zero).

`ref` also accepts a whole **chapter** (`"JON 1"`) or an inclusive same-book
**verse range** (`"JON 1.1-1.16"`) — the range separator is the last hyphen,
its tail a bare end suffix against the start's book (the `nabu show` range
grammar, in citation space). The reply is then a `refs` array (`type:
"alignment_range"`), one entry per ref in document order, each carrying the
same witness columns; a witness that attests some refs but not others is
honest per ref. A witness absent from **every** rendered ref is summarized once
in a range-level `absent_witnesses` array (each `{label, reason}`, reason
`not_attested` for a synced witness whose verses are all absent or
`not_synced` for a registered-but-unsynced one) and **dropped** from the
per-ref `witnesses` arrays — so a chapter with a not-yet-synced witness stays
readable instead of repeating the same dash on every ref (2026-07-10). It is capped
at 200 rendered refs (`total_refs`/`shown_refs`/`truncated`, with a note —
narrow the range), mirroring `nabu_define`'s body cap. The CLI `nabu align
"JON 1"` renders the same, compactly (the witness titles/licenses shown once as
a legend, the all-absent witnesses summarized once, then one line per present
witness per ref).

`collate: true` (2026-07-13, design §2) returns a witness **diff** instead of a
listing (`type: "collation"`). Witnesses are grouped into `cells` by
`(language, script)` — the collatable unit, because language alone lumps the
Cyrillic Marianus with the Helsinki-ASCII CCMH codices (same `chu`, two
transcription systems the conventions-§9 fold cannot bridge) while script alone
lumps Latin, Gothic and English. A cell of ≥2 witnesses diffs its witnesses
against a base (the first witness in registry order, or `base: "LABEL"`),
comparing words by their search form — case, accents, breathings, final sigma,
the Greek nu overline ¯, punctuation — but quoting them as written (`comparison:
"folded"`); a case-significant transcription (Helsinki ASCII, where a capital
is a different letter) is compared raw (`comparison: "verbatim"`). Per witness
it emits only its `edits` (`op` ∈ `sub`/`del`/`ins`/`move`, with the `base` and
`witness` token runs; a `move` — the same words in another place — also names
the witness word it now follows as `after`; agreements elided, `agrees: true`
when no word differs after the fold), their count as `variants`, and its full
`tokens`; `orthography: true` adds the spelling-only differences as
`orthography` (`op: "orth"`). A
witness alone in its cell becomes an `aside`, rendered undiffed with a `reason`:
`cross_script` (a same-language witness exists in another script — the honest
"not collated" case) or `sole` (the only witness of its language here). The
license gate applies as everywhere: an excluded witness is `withheld` from the
diff bodily (listed in `missing`, never leaking through an `edits` line) unless
`include_restricted`. Ranges collate per ref (`refs` array, same 200-ref cap).

Each witness column (single ref and range alike) also carries the label
fields every text record carries, each present only when held:
`language_name`, `lect`/`lect_name`, `family`/`branch`, `kind`, `place`
and `date` (`{span, basis, century, not_before, not_after}`, the search
hit's shape) — what the aligned-witnesses screen of Nabu Server prints.

`renderings: "LEMMA"` (no `ref`) answers `nabu align --renderings LEMMA`
(`type: "renderings"`): how every witness of the work renders one lemma of
the base witness (`base`, default the first in registry order; `witnesses`
narrows the others, in the order given). Read off the stored gold lemmas:
in the verses where the base has the lemma, the lemmas each other witness
writes, each `{lemma, verses, dice}` — `verses` shared with the base lemma,
`dice` = 2 × shared / (verses with the lemma + verses with the other) —
ranked by Dice, 5 rows per witness (`long: true`: 20). A witness with
nothing to give (no lemmas stored, not in the catalogue, none of these
verses held) is counted in `absent_counts` and named in `absent_witnesses`
(the first 12 unless `long`); a witness under an excluded licence is
`withheld` (no rows) unless `include_restricted`, and an excluded base is
refused.

### `nabu_define`

The dictionary shelf (2026-07-10, architecture §11): look a lemma up in the
classical lexica the corpus holds — LSJ for Greek, Lewis & Short for Latin
(CC BY-SA, Perseus). Diacritics optional (μηνις finds μῆνις); `lang`
(grc|lat) picks a shelf. Each entry carries headword, dictionary, license
fields, a short gloss, the entry body as structured plain text (bounded at
6 000 chars with an honest note — the CLI `nabu define` prints entries
whole), and the entry's citations with `resolved_urn` set where the cited
work is in-catalog (`Il. 1.1` → the actual Iliad line, one `nabu_show`
away); unresolved citations keep their display text and a null urn. Lemma
hits from `nabu_search` carry these glosses too. A leading asterisk
(`*bogъ`; quote it in a shell — zsh globs a bare `*`) scopes to the
reconstruction shelves (2026-07-12) and the comparative sets headed by a
reconstruction (the ACD's, under `map`; `lang: "map-pro"` reaches them), whose entries also carry their descendant
`reflexes` (bounded, attested-first, honest totals — this conversational
surface stays capped by design; the CLI `nabu define --long` is the
unbounded, grouped-by-language expansion, 2026-07-12); proto headwords fold
to ASCII (§9: ʰ→h, ʷ→w), so `*gwhew-` reaches `*gʷʰew-`. `facets` (the
CLI `define --facet` parity) narrows to entries the dictionary-entry facet
surface tags — an object of facet name → pattern (`{"domain":
"Buddhism"}`), every pair required, value or ref matched; the entry
payload shape is unchanged. A present-only `stages` key joins the word to the
dictionaries of its earlier and later stages (Old English cyning → Middle
English king), each stage `{language, direction, entries, more, words}`
and each entry naming the edge that joined it (`joined_by`: `inherited`,
a stated etymology, or `descendant`, a descendant list) and the word it was
reached `from` — the CLI card's stage section, one query
(`Query::WordStages`). A present-only `senses` key on an entry whose
dictionary numbers its senses (LSJ, Lewis & Short; migration 071) carries
the attestations of one sense: each sense holding a citation resolved to a
held passage, or above one, in the dictionary's order — `{label, path,
level, gloss, citations, citations_more?}`, capped (`senses_more` counts
the senses beyond the cap) — the CLI card's "attestations by sense" block,
one selection (`Query::Define.held_senses`).

`attest: true` (the CLI's `define --senses`) adds to every entry an
`attestations` record (`Query::SenseAttestations`), and `nabu_show` of an
entry urn carries the same record whenever the entry cites anything:
`{sensed, senses, senses_more?, note?, coverage}`. Each `senses` row is
one numbered sense — or, where the dictionary attaches no citation to a
sense, the entry's one flat list (`sensed: false`, said in `note`), and in
a sensed entry the citations before its first sense (no `path`) —
`{label?, path?, level?, gloss?, cited, resolved, earliest?, passages?,
passages_more?}`: `earliest` is the resolved passage with the earliest
date (`{label, urn, date, date_basis?}`, placed by the midpoint of its
document's primary date; an edition's print year never orders), `passages`
the first five oldest first, each with `date`, `date_basis` (present when
the basis is not the composition date) and `snippet` (the word marked
`⟪…⟫`). `coverage` is `{citations, resolved, unresolved}`, the unresolved
counted by reason: "work not held", "reference not parsed", "passage not
in the held edition".

`root` (contract bump 2026-11-27, the CLI's `define --root`) replaces
`lemma` with a consonantal Arabic root — Arabic script, Buckwalter as the
Quranic Arabic Corpus writes it (`rHm`), or DMG as Corpus Coranicum writes
it (`rḥm`); `scheme` (buckwalter|dmg|arabic) overrides the detected
notation. The answer is its own shape: `root`, `scheme`, `arabic` (null
when a character is outside the notation), `tier` (`strict`, `loose` — the
weak-radical/reduplication fallback key, which may over-merge — or null on
a miss), `headings` (Lane's root headings hit), `total`, `entries` (the
ordinary define entry payloads, bounded by `limit`) and a `note`. Read
through the derived root-key entry facets (architecture §11, the root
link); an unbuilt catalog answers a note. Giving more than one of `lemma`,
`root` and `meaning`, or none, is an argument error.

`meaning` (contract bump 2026-12-21, the CLI's `define --meaning`) replaces
`lemma` with a word of the dictionaries' defining language (king, anger)
and answers the HEADWORDS whose short gloss or leading senses carry it as a
whole word — not entry bodies. Its shape: `meaning`, `lang` (null across
every language), `headwords` (each `headword`, `language`, `tier` —
`defined` / `sense` / `mention` — `gloss`, `urn`, and the `dictionaries`
reaching that tier; at most `limit`, default and maximum 10), `total`, `searched` (dictionaries searched),
`matched` (`dictionary`, `language`, `entries` for each that matched),
`not_indexed` (in-scope dictionaries whose source the meaning index does
not hold yet) and a `note`. `lang` narrows to one language's shelf; without
it the lookup needs the meaning index (architecture §11) — before that is
built, a `lang`-less call answers a note and a call with `lang` still
answers from the shelf. Restricted sources' dictionaries are out of scope
unless `include_restricted`. A word too common to rank (in more than
35,000 entries’ leading senses) answers a note.

### `nabu_etym`

The reconstruction walk (2026-07-12, architecture §12): give an attested lemma
(богъ, guþ) and get every reconstruction whose Wiktionary descendants name
it — Proto-Slavic / PIE / Proto-Germanic (kaikki.org extracts, CC-BY-SA +
GFDL) — each with the reflex that matched (`matched_via`), its cognates
across languages with **corpus attestation counts** (`attested_count` =
gold-lemma passages in this catalog; null is an honest absence, not a
zero), and one hop of proto-to-proto ancestors with *their* cognates
(богъ → \*bogъ → \*bʰeh₂g- → ἔφᾰγον in one call). Romanization bridges
scripts: guþ reaches \*gudą through Gothic 𐌲𐌿𐌸. `lang` scopes the attested
match. An unstarred lemma that names no descendant **falls back** to a
reconstruction-headword lookup, so the proto form itself resolves —
superscripted (`bʰewgʰ`) or pure ASCII (`bhewgh`, the §9 fold ʰ→h/ʷ→w),
root hyphen optional; a leading asterisk (quote it in a shell — zsh globs a
bare `*`) forces the direct lookup. A lemma with **no crosswalk path at
all** falls back once more (2026-07-17) — to the same lookup `nabu_define` runs:
a prose etymological article (Vasmer's Russian dictionary carries no reflex
edges) still answers, returned as `dictionary_entries` (the `nabu_define`
payload shape) plus an explanatory note; a genuine total miss enumerates
the crosswalk's live shelves, derived from the catalog, never a hardcoded
roll call. Cognate lists are bounded (attested
first, 20 shown) with honest totals — this conversational surface stays
capped by design; the CLI `nabu etym --long` (2026-07-12) prints everything,
grouped by language.

### `nabu_parallels`

Passage-anchored intertext (2026-07-13, architecture §13): give one passage `urn`
and get the passages that **quote or echo** it — reception discovery, the
inverse of `nabu_align` (which renders one verse across its registered
translation witnesses; this one *discovers* quotation across the whole corpus
from surface text alone). Query-time over the same FTS index as `nabu_search`,
no precomputation: the anchor is folded, cut into overlapping 4-word grams,
each probed as an exact phrase; passages sharing grams are ranked by
shared-gram count **weighted by rarity** (a rare shared phrase — a real
quotation — outweighs a pile of common function-word grams). The elision
apostrophe is folded across editions (SBLGNT `ἐπʼ` ≡ Swete `ἐπ’`), which is what
lets Matthew 4:4 find LXX Deuteronomy 8:3. Each `hits` entry is **one document**
(duplicate witnesses and multi-edition works otherwise flood the ranks; `loci`
counts how many of its passages matched) with its best passage urn, `score`,
`shared_grams`, and the shared **phrase** spans (the grams merged back to
contiguous text; diacritic-folded — *what* matched, `nabu_show` gives pristine
text). Only the anchor's own document is excluded — translations self-exclude
(no shared folded tokens). Copies of one passage held in several sources
(`Query::PassageCopies`: the work registry's work and citation, the alignment
hub's verse, the same-sentence link) stand once: the anchor's own copies under a
present-only `anchor.also_held_in`, a hit's copies under its present-only
`also_held_in`. Hits composed before the anchor — its possible sources — come
first, flagged present-only `composed_earlier: true` (`Query::Precedence`, the
one ordering rule; composition dates, never print years). When the anchor carries gold treebank lemmas,
`lemma_echoes` adds passages sharing ≥2 of its **rare** lemmas
(re-inflected/reordered allusion verbatim grams miss). Bounded (default 10, max
50) with an honest note; every hit carries urn, language, license_class, and
source. `lang`/`license` scope the candidates; the default restricted-exclusion
stance applies (§below).

`explain: true` adds each hit's **score decomposition** as a present-only
`explain` list — one row per distinct anchor gram: `gram` (folded),
`position` (first anchor offset), `positions` (anchor occurrences), `df` (the
probe's document frequency; `null` for a gram never probed), `weight` (1/df),
`contribution`, `status` (`shared` · `not_shared` · `too_common` — df at the
corpus-relative cutoff, where the probe stops, so df reads as that floor ·
`stop` — an all-stop-token gram). The score is additive in the grams, so the
rows sum to the served `score` **exactly** (contributions are apportioned at
the score's 4-place grain by largest remainder, each within 1e-4 of its exact
positions × 1/df); grams adding nothing are explicit zero rows. The engine is
unchanged — `Query::ParallelsExplain` observes the same probes
(thresholds/calibration stay in `config/reuse_profiles.yml` and the run
provenance; this is the per-hit explanation).

### `nabu_cognates`

Cognates in parallel (2026-07-13, design §6): verses of a registered alignment work
where witnesses in **two or more languages** use reflexes of the **same
reconstruction root** — the alignment hub crossed with the Wiktionary
reconstruction crosswalk, a join no other tool holds both halves of. Gothic
*salt* ~ OCS *соль* meet at PIE `*sḗh₂l` in the salt saying (Luke 14:34);
*hlaifs* ~ *хлѣбъ* at `*hlaibaz` in "he who eats my bread". `target` is a work
id (`nt` — batches the whole work; the Gothic × OCS NT runs in under a second)
or a citation/chapter/book ref; `langs` restricts to ≥2 named languages
(`["got","chu"]`). Each group carries the verse ref, the **root** (headword,
**shelf**, gloss, license), and per-language witness words (lemma, attested
surface forms, attesting documents with licenses). **Read the shelf**: a meet
at `gem-pro` involving a Slavic witness is very possibly a **borrowing**
(Wiktionary descendant trees include loans), not common descent — `ine-pro`
meets are the inheritance signal. Corpus-common words (df ≥ max(50, 10% of the
language's gold passages)) are suppressed with an honest count; `all: true`
lifts. Recall is bounded by Wiktionary descendants coverage and by gold
lemmatization (~10% of the corpus): **no hit is absence of evidence**. Bounded
(default 10 groups, max 50); the restricted-exclusion stance applies to
witness documents (a private witness's words never join). Each witness word
also carries its language by name (`language_name`, with `family`/`branch`
where the lect registry places it) and the root its shelf by name
(`shelf_name`, "Proto-Indo-European"), each present only when held.

### `nabu_links`

The links journal reader (2026-07-13, design §7, architecture §15):
batch-mined cross-reference edges touching a urn, grouped by kind
(`parallel`, `formula`, `cognate`, and `reuse` — the KITAB import's
upstream-computed pairwise Arabic text-reuse alignments, whose `detail`
carries the milestone/offset spans verbatim; the kind vocabulary is open,
so any future producer's kind flows through unchanged), **both directions**
(`out` = this urn's
batch anchor discovered the counterpart, `in` = the reverse), each
counterpart resolved to document title/language/license against the current
catalog (`null` when a rebuild dropped it — edges are urn-keyed and outlive
rebuilds). Each edge carries a `detail` field with its kind's evidence
(`null` for parallels; the folded gram for a formula edge — the counterpart
of an `in` edge is the refrain's hub locus; `ref · root [shelf]` for a
cognate edge, the shelf being the borrowing signal). `runs` carries the
provenance of every edge: producer, scope, params, code_version, date. This
tool **reads only what a batch run already persisted** — an empty result
means no batch has covered the urn, *not* that no parallel exists
(`nabu_parallels` discovers on the fly); it never mines (batch runs are
owner-fired: `nabu parallels|formulas --batch SCOPE`, `nabu cognates --batch
WORK`). Bounded per kind (default 20, max 100); the restricted-exclusion
stance applies to counterparts.

### `nabu_place`

The place desk (`nabu place`, exposed 2026-07-25; **v2 2026-08-10**): one
ancient place — resolved through the **local** Pleiades gazetteer dump or
the derived multi-gazetteer place index — plus the library's holdings at
that place, per source. `query` is a Pleiades numeric id, a
`pleiades.stoa.org/places` URL, a **namespaced ref** (`tm:2788` ·
`cigs:GIR` · `pleiades:462281` — the tm/cigs gazetteers resolve through
their own derived index slices), or an **exact** case-insensitive place
title ("Segesta" works, "Seges" does not — no fuzzy matching anywhere in
the pipeline, by design; homonym titles return one card per bearer). Each
card carries the gazetteer facts (title, place types, attested time-period
vocabulary, representative point — display only, no maps, no coordinate
math), a `ref` (the namespaced identity), `holdings`: per-source counts of
live documents whose parsers captured that upstream-asserted id from their
headers (isicily, edh, iip, itant) — and `axis_holdings` (2026-08-10): the
SEPARATE `place_ref` lane — adapter-asserted refs plus the nabu-places
registry's applied decisions, both spellings read through the one
PlaceRefs reader, one count per document, labeled apart because the
provenance differs. Counts are **aggregate only** — reading the texts is
`nabu_search`/`nabu_show`'s job. An honest labelled `unlinked` tail counts
id-less documents whose captured findspot **text** mentions the name
(exact substring), never merged into the id-matched holdings. Each card
also counts its documents by century: `centuries`, each `{century,
label, documents}`, every document of both lanes counted once in the
century of its earliest upstream date, and `undated` apart (the command
prints the same line under the card). Degradation is the CLI's exactly: with the dump absent on
this box, a numeric id still counts holdings (fact-less card, honest note),
and a name lookup returns a graceful state note with the sync hint — never an
error. Since 2026-07-25 lookups read the derived catalog place index (instant;
derived at every pleiades sync/rebuild); the in-memory dump load (~3 s /
~3.9 GB peak on the real 42k-place dump, paid per call and released —
the first version's cost) survives only as the fallback while the index is not yet
derived.

### `nabu_char`

The sign/character desk card (`nabu char`, exposed 2026-08-10): ONE glyph
or sign identity in, the full held identity out — the payloads ARE the
frozen `nabu char --json` contracts (one serializer each,
`Query::SignCard.json_payload` / `Query::HieroCard.json_payload`). Dispatch
by input, the CLI's lanes verbatim: a **cuneiform** glyph (𒊬, compound
renderings included) or sign name / spelled value / list number (SAR ·
szesz · idx — a trailing x reads as ₓ · MZL535 · bare 852 matched across
every held list) serves the Oracc Sign List card — name, @aka, print-list
concordances grouped by list, values by %lang with deprecation, CDLI
meaning glosses, Wiktionary senses (the wiktionary-sux shelf, 2026-08-10),
variant forms, form-of parent, fulltext corpus counts; an ambiguous value
lists **all** candidate signs (each naming the matching list token via the
present-only `via` key), never one silently. An **Egyptian hieroglyph**
(𓅃) or Gardiner-style code (G5, N35) serves the Unikemet card — catalog
code, description, function, phonetic value, JSesh/Hieroglyphica/IFAO
concordances, aes `hiero_inventar` attestation. **One Han character** (by
the Unicode script property) serves the Han card — the payload `nabu char
--json` prints, from the same `Query::Char` code, plus `kind: "han"` and the
reference envelope (the Unihan shelf's licence top-level, every held
dictionary that answered in `attribution`); with no Han dictionary held it
answers a note naming `nabu sync unihan`. Any other input — a single
non-Han letter included — is a name: one the sign lists do not hold answers
a miss, the empty sign-card keys plus `note` ("No sign is held under …"),
`nearest` (the sign names spelled closest to a mistyped one, [] when none)
and `takes` (what the tool takes). A missing module answers the sync-hint
note (the lane-off rule). Absent data is null/[], never a placeholder.

**Qualifiers and the grouped answer.** Every lens is asked through
`Query::SignLookup`, the dispatch `nabu char` and the sign screen of
`nabu server` share. `as` names the lens (the command line's `--as`
words): `any` (default) · `cuneiform-value` · `sign-name` (name or
sign-list number) · `hieroglyph` · `han` · `han-reading` (pinyin with or
without tone, Japanese on/kun; the older `reading` folds to it) ·
`identity` · `sign` (any sign lens). With `any`, every lens that answers
is served: the FIRST lens's record at top level, keys unchanged, plus
`groups` — `[{lens, as, label, count, summary, answer}]`, each `answer`
that lens's record under its own licence envelope — only when two or more
answer; a narrowed call echoes `as`. A Han reading (`kind:
"han-reading"`) is the frozen reading contract (`input`, `matches[]` of
glyph/reading/kind) plus `total`, `offset`, `limit` (default 60, at most
500), `tone`, `tones` (pinyin readings per tone, 5 = neutral), `order`
(`attestation`: the characters the char postings count most first, else
`codepoint`), `kinds`, `searched` and `shown_only` (the readings the lens
searches and the other held readings, each searched under its own `as`).
`tone` (1–5) keeps one tone; a trailing tone digit on the query (`qi4`)
says the same. An unknown `as`, a `tone` outside 1–5 or a `limit` outside
1–500 is a caller-fixable refusal.

Signs are also SEARCHED (`kind: "sign-search"`, read from the catalogue's
`sign_search` index): `as` `component` (every Han character, cuneiform
compound or hieroglyph containing all the components given — `氵青`,
`AN`, `ŠEŠ KI`, `N35`), `sense` (every sign one of whose glosses carries
the words — `water`) and `cantonese` · `korean` · `vietnamese` ·
`middle-chinese` · `old-chinese` (every Han character read so). The record:
`search`, `input`, `language` (readings), `terms`, `total`, `offset`,
`limit` (per script), `order` (`attestation` when the Han characters
carried most come first), `scripts` — `[{script, label, as, count, hits:
[{sign, glyph, field, text, depth}]}]`, `as` being the qualifier that
opens a hit's card — `sources`, `note` (a miss, or the index not built),
and the licence envelope of every dataset that answered (`attribution`).
Under `as` `any` these searches answer only when no other lens did.

### `nabu_signs`

The cuneiform sign desk (`nabu signs`, exposed 2026-07-30): ATF
transliteration resolved token by token through the **local** Oracc Sign List
(the osl feature module, `nabu sync osl`) into sign identities — value → sign
name → Unicode codepoint(s). Give exactly one of `urn` (a passage or document
urn out of the ATF corpora — cdli/oracc/ebl/etcsl — language read from the
row, the catalog opened read-only) or `text` (raw ATF; `lang` optional). The
C-ATF ASCII folds apply (sz→š, s,→ṣ, t,→ṭ, '→ʾ, u2→u₂); `dialect: "etcsl"`
adds the ETCSL romanization (c→š, j→ŋ), auto-selected for etcsl urns. Every
token carries one honest status — `deterministic` · `qualified` (a
valueₓ(SIGN) form, the explicit sign resolved) · `ambiguous` (**all**
candidate signs listed, never one silently) · `no-codepoint` (sign resolved,
honestly unencoded upstream) · `broken` (x, [...]) · `unknown` (not in the
OSL, said plainly) — and determinatives are unbraced and flagged. The payload
IS the frozen `nabu signs --json` contract (one serializer, `Query::Signs`):
per-token records `input_value` / `status` / `sign_name` / `codepoints[]` /
`candidates[]` / `language_qualifier`, plus present-only `determinative` and
`form_of` (a value resolving through another sign's variant form names its
parent — a sign and its same-named form never render as indistinguishable
twins), script-consumed downstream (the Edubba
reading panels — the boundary holds: **the sign list adds identity, not
curriculum**). Beside its tokens each line carries `glyphs` (an addition
of the tool, outside the frozen records): the tokens' signs in order as
the command line prints them — 𒉌 for i₃ — an ambiguous token's
candidates joined by "/", an unresolved token empty. Bounded (default 40 lines, max 200, honest truncation note);
with the sign list not on this box the tool answers a graceful state note
with the sync hint (every other tool byte-identical — the lane-off rule);
urn mode passes the restricted-exclusion gate.

### `nabu_entity`

Every passage that **names** a person or place, across the name's forms,
with an exact count — the CLI's `nabu entity NAME`, over the same
`Query::NameForms`. Three precompiled lanes are unioned by passage (a
passage in two lanes counts once):

- **marked** — names an edition marks inside its text (the entity index;
  most Greek and Latin editions mark none), looked up by the name and by
  every listed form;
- **lemma** — every passage of a lemmatized text whose lemma layer carries
  the name, whatever the form (`Κροῖσος` finds `Κροίσου`, `Κροίσῳ`, the
  vocative `Κροῖσε`);
- **form** — every other passage holding one of the name's listed `forms`
  as a whole word, case and accents folded: the form asked plus every form a
  lemma layer attests for the name.

Arguments: `name` (required; a word of three letters or more), `also` (an
array of further forms or other-language names of the same person:
`name: "Κροῖσος", also: ["croesus"]`), `source`, `limit` (default 20, max
100), `include_restricted`. The payload carries `total`, `documents_total`,
`lanes` (per-lane passage counts and the number of lemmatized sources),
`forms`, `covers` and `cannot_cover` — quote them: an unlemmatized text using
a form no lemma layer attests is missed, another script or language is its
own name unless given in `also`, and a form matches the name, not the
person (namesakes count). `documents` lists the documents with the most
attestations; `passages` the first `limit` in catalog order, each with urn,
language, license_class, source and its lanes. Restricted classes are
withheld by default and counted in `withheld`. Authority keys, short
substrings and type filters stay on the CLI's marked-name desk.

### `nabu_clarify`

The reference normalizer: a partial, misspelled, or half-remembered work or
passage reference in — a title prefix (`Ilia`), a misspelling (`Illiad`), a
title plus citation (`Iliad 1.1`), a source name or slug, a dictionary
headword, a place name, or a full/partial urn — and an honest reading of it
out:

- `is_ref` — does the input name held text (a urn, or an **exact** document
  title, optionally with a citation)?
- `resolved_urn` — **only** when it parses uniquely (open it with
  `nabu_show`); `ref` says what it is (`passage` · `document` ·
  `citation_prefix` · `range`) with title, language, license_class, source.
- `structure` — what a deeper citation looks like there: the document's live
  passage count, first/last citation suffix, their depth, an example passage
  urn and a two-passage range example (`citation` is the resolved passage's
  own suffix).
- `completions` — typed **candidates** `{title, key, type:
  document|source|lemma|place, is_primary, match, source, language,
  license_class}` (+ present-only `detail` — a headword's dictionary, a
  place's gazetteer — and `ref_urn`, the passage a given citation names in
  that document). `is_primary`: the matched name is the entry's primary
  title, not an alias (a source's slug, a place's variant name). `match`:
  `exact` · `prefix` · `token` · `fuzzy` (the misspelling lane — a guess,
  said so).

Never a silent guess: two editions sharing a title, or a citation several of
them hold, resolve to **nothing** and list every reading. A citation no exact
title holds is tried inside the near-title works (prefix · token · fuzzy title
match): a misspelled title plus a citation (`Illiad 1.1`) lists the works
holding that citation as candidates with `ref_urn`, ranked after the whole
input's exact/prefix/token hits and before its fuzzy resemblances (a short
label such as an inscription number) — never a resolution. Diacritics are
optional both ways (`οδυσσεια` finds `Ὀδύσσεια`). Names resolve through a
precompiled title index — the fulltext index's clarify lane (a B-tree prefix
lane over folded names, an FTS5 token lane, an FTS5 trigram misspelling lane
probed on the input's rarest trigrams) derived by every rebuild, refreshed
per source at sync, and re-derivable standalone with `rake index:clarify`;
when it is absent the payload says so (`index.present: false`) and urn input
still resolves through the catalog. Restricted entries are withheld unless
`include_restricted`. Bounded (default 10, max 50). Every not-found /
no-match answer of `nabu_show`, `nabu_search`, `nabu_parallels`, and
`nabu_signs` names this tool, so an agent holding a half-right reference
corrects in one round trip.

### `nabu_lemma`

A lemma's attestation profile over time — the `nabu lemma` card for the
assistant. `lemma` (required) folds like `nabu_search`'s lemma; `language`
scopes to one language code (recommended: the rates are then per million
words of that language). The payload: `first` / `last` attested century
with their date bases; `curve` — one row per century (the midpoint of the
document's date envelope; `undated` last) with `gold` and `silver`
`{occurrences, documents, tokens}`; `stages` — the same by language stage (the
attesting document's lect stage, `grc:koi`, `lat:cla`; `null` = unstaged);
the top `sources`. Each curve and stage row carries `words` — the
denominator, the running words of the same language(s), century or
stage and grade, every source — and `per_million` (`gold`, `silver`, and
both together as `all`; `null` where the denominator is zero). Compare
rates across centuries, never raw counts: a bigger holding is not a
commoner word. `unit` names what is counted: `"tokens"` — every token,
a lemma repeated inside a passage counted each time, punctuation left
out (`tokens` is the numerator, `occurrences` the passages) — or
`"passage attestations"` (one distinct lemma in one passage, on both
sides of the ratio) while the lemma index predates its token counts;
one unit for the whole payload. `basis` states what a word is and
`dated_share`, the share of the scope's words in dated documents. Everything is read
from precompiled rollups (`lemma_rollup`, `lemma_denominators`); an
unbuilt rollup answers `status: "unbuilt"` with the refresh note, and
unbuilt denominators leave the counts alone with `denominators:
"unbuilt"`. Aggregate counts only — `nabu_search` with `lemma` reads the
attestations themselves.

Beside the card (additive; the lemma page of `nabu server` draws from
them): each curve row's `index`, the signed century (−1 = 1st c. BCE,
no year 0; `null` undated); `language_names` (code → name); `forms` —
the lemma's spellings as the lemma index folds them, with `passages`,
every language and source (`forms_total`, `forms_note`); `dictionaries`
— every dictionary holding the form, one row each with `title`,
`license_class`, `language`, the first entry's `headword`, `gloss` and
`urn`, and `entries` (held-out licence classes left out); and, for a
typed form that is no lemma (`status: "unattested"`), `form_of` — the
lemma(s) it is a form of, most attested first, with `passages`, `gold`,
`silver`, `languages`, `sources`. `earliest` N (1–20) adds `earliest`,
the N oldest attesting passages in the order of `nabu lemma --earliest`
(each with `urn`, `date` {span, basis, century}, `snippet`, `tier`,
`source` and the label fields), never one of a held-out class, and
`earliest_undated`, the attesting passages in undated documents; it
reads passages, so it is slower than the card (half a second on a
common Latin lemma).

### `nabu_collocates`

The strongest collocates of a lemma — the `nabu collocates` ranking for
the assistant. `lemma` and `lang` are required; `lemma` folds like
`nabu_search`'s lemma, and a stage in `lang` is refused as in every tool
that reads the language alone. The payload ranks `rows` by logDice
(Rychlý 2008: 14 + log2(2·f_xy / (f_x + f_y)), 14 the ceiling), each
with `together` (the passages read that hold both lemmas), `passages`
(the collocate's own passages in the language) and `log_dice`.
`together` in the payload states what together means: the same passage,
not a window of words. `node_passages` counts the lemma's passages;
past 10,000 the tool reads an evenly spread sample of them
(`read_passages`, `sampled: true`) and the score scales `together` to
all. `min` (default 5) drops rarer company, `tier` reads `gold` or
`silver` lemmas only, `limit` caps the rows (default 10, max 50). With
`with` (a collocate) the answer is the passages holding both lemmas
instead (`type: "collocate_lines"`): the exact `total` and the first
`limit` passages, each with urn, language, license_class, source and a
bounded text; research_private/restricted passages are left out unless
`include_restricted`. The record carries the equivalent `command`. Read
from the lemma index and its precompiled frequency table; an index
without that table answers a note, never a scan.

`window` (or `left`/`right`) counts a lemma collocate only within that
many words of the lemma in the passage's annotation, still once per
passage; `together` says so. `words: true` reads word forms instead — the
text as the search index folds it, in a window of five words either side
by default — and is chosen by itself when no passage carries the lemma
(`note` says so); `measure` is `logdice` (default), `ll`
(log-likelihood) or `mi`, and `source`, `from`/`to`/`century` and `tier`
(`core`, `print`, `all`) narrow the words read. The word-form record
(`unit: "word forms"`) gives each row's `together`, `passages`, `total`
(`total_exact: false` where estimated from a seeded sample of the
scope) and `score`, with the node's `occurrences`, the lines read
(`read_passages`, `seed`, `cap`), the scope's size, and `partial`: what
the time budget cut short (an answer is returned as it stands within
about two seconds of work, and `exact: true` counts the shown totals
within a ceiling of five and a half). Word counts are aggregate across
every licence class; no text is returned.

### `nabu_keywords`

Keywords of one subcorpus against another — the `nabu keywords` list for
the assistant. A is `lang` (required), narrowed by `century` (signed) and
`source`; B is named by `against` (a century), `against_lang` and
`against_source` (at least one). Each row carries `in_a`, `in_b` (B's own
count), `g2` (log-likelihood) and `log_ratio`. `reading` states how the
list was read: `compared` — `"like for like"` (B's rates re-weighted to
A's mix of the lemmatizing sources, `strata`, holding `stratum_floor`
words on both sides) or `"whole"` when none is shared; the floors
`min_ratio` (default 1) and `min` (default 5); `closed_class` — one-letter
lemmas left out by form and, where a part of speech is held (Latin,
LiLa), closed-class lemmas by it, `left_out` counted, `kept: true` under
`all_words`; `ranked_by`. `unit` names what is counted. Read from the
precompiled lemma rollup; an unbuilt rollup answers a note. The record
carries the equivalent `command`.

`of` and `against_of` (lists of document urns; `lang` not needed) set
documents against documents, read from the lemma index, every passage,
one attestation per lemma per passage; `measure` ranks by `ll` (default)
or `logratio`. A document with no lemma layer is read in an edition of
the same book that has one, where the alignment registry
(`config/alignments.yml`) holds both as witnesses of one work:
`lemmas_from` names, per document asked, the `edition` and `document`
that gave the lemmas (the SBL Greek New Testament's John is read in the
TAGNT's). Only where a side still has no lemma are both read as word
forms, and `unit` says so.

### `nabu_freq`

The commonest words or lemmas of a language (`lang`), a source
(`source`) or one document (`urn`) — the `nabu freq` list for the
assistant. Each row carries `count` and `per_million`. Word forms are
counted as the search index folds the text: exact (`whole: true`) for a
document or a scope of up to 4,000 passages; past that, a seeded sample
of 4,000 passages (`sample` gives its size and `seed`; the counts are
the sample's, the rates read off its words). `from`/`to`/`century` and
`tier` (`core`, `print`, `all`) narrow the words. `lemma: true` counts
dictionary forms: a language's from the prepared lemma rollup (exact;
`century` and `source` narrow, `tier` `gold`/`silver` reads one grade),
a document's from its passages' lemmas (one attestation per lemma per
passage). `counted` names the unit, `copies` says that a text held in
several sources is counted in each. Counts only, no text. The record
carries the equivalent `command`.

### `nabu_list`

Browse what the library holds, paged — the `nabu list` enumerations for
the assistant. `browse` is `documents` (one `source`'s documents in urn
order, each with title, language and licence class; filters `lang`,
`license`, `from`/`to`/`century`, `withdrawn`), `authors` (the authors the
documents name, with their document counts) or `works` (works the library
holds more than once, with their holdings; with `author`, that author's
works, each one held only once included under its document urn). Authors
and works take an optional `source`, `lang` and `prefix` (the name's first
letters, any case), most documents first. Every page carries `total`, the
exact number of rows under the filters, and `offset`; `limit` runs to 100.
A held-out licence class is never listed or counted unless
`include_restricted`; a private source answers a note. The record carries
the equivalent `command` (`nabu list SOURCE --documents|--authors|--works
… --offset N`).

Two more answers are whole, not paged. `browse: "sources"` is the census:
every source this box shows (the enabled set and the owner's shelves, as
`nabu_status` gives them) with its documents, passages, dictionary
entries, languages and licence classes, each under its heading on the map
of sources (Greek & Latin, Slavic, Reference & dictionaries, …) with its
description; the headings come in `groups`, in the map's order. Its
command is the bare `nabu list` (the counts; `--sources` prints the same
headings with the descriptions). `browse: "card"` with a `source` is that
source's card, the bare `nabu list SOURCE`: name, description, the
licence wording and classes, counts, passages per language (each language
named), its dictionaries, the dated span (`dated`: documents, from, to)
and the facets. A private source's card answers a note, like its
documents.

A source's shelves, each with a `source` (`nabu list SOURCE --entries`,
`--collections`, `--loans`): `browse: "entries"` lists a dictionary
source's entries in order — headword, gloss, dictionary, language —
narrowed by `prefix` (the folded headword's first letters) and `lang`;
`source` may name one dictionary (`ls`, `lsj`), which reads that
dictionary alone; `limit` rows with `total` beside (no `offset`: raise
the limit). `browse: "collections"` counts the source's documents per
collection (the second segment of a `urn:nabu:SOURCE:COLLECTION:…`
address). `browse: "loans"` is the loan-origin census — per code its
documents, passages and borrowed tokens — and with `loans` (a code, which
implies the browse) the documents carrying that code's loanwords, the
most first. `browse: "by_date"` (no other argument) is `nabu list
--by-date`: the dated documents of the whole library per century, each
century with its sources, beside `dated_documents` and `live_documents`.
`tier` (`core` or `print`) narrows `browse: "sources"` to the sources of
that index tier, as `nabu list --tier` does.

### `nabu_language`

The language desk — `nabu language CODE` for the assistant. `code` is any
code the library surfaces: a held language (`lat`), a lect id (`grc:koi`)
or a code from an etymology list (`zle-ort`). The card carries `name`,
`family` (or `family_hint`, the family a hyphenated code falls under),
`descent` — the nabu-lects parent arc, code → root, each step `{code,
name}` — the curated `note` (or `note_from_family`, the family's note,
when the code has none of its own), accreted `extras` and per-source
`witnesses`, `readings` (a collection that reads this code as another
lect), `holdings` (documents, passages, gold lemma rows, the
`dictionaries` on its shelf with their entries, etymology edges, documents
per source, and `inside`: each document holding passages in the code
while written in another language — `{source, urn, title, language,
passages, part_kind, parts}`, the parts being what its reader named, such
as the hyangga songs inside a Literary Chinese book), `axes` (the research desks whose dedicated sources hold it),
and the stage ladder: `stages`, each `{id, tag, name, band, circa,
reconstructed, documents}` — an empty rung listed with 0 — `registers`
beside them and `unstaged`, the documents under the bare code. A code the
library knows nothing of answers a note. `list: true` instead lists every
held language (corpus documents or passages, gold lemma rows or a dictionary): `code`,
`name`, `documents`, `lemma_rows`, `dictionaries` (a count), `passages_inside`
(passages held only inside documents of another language), `stored_as`
when the row sums several stored codes, and the `family`/`branch` the
pages colour by. Counts only. The record carries the equivalent `command`
(`nabu language CODE`, `nabu language --list`).

`curve: true` with a code is `nabu language CODE --curve`: the code's
documents and passages per century (each document at the midpoint of its
date envelope, undated last), each century with the date classes that
placed it. `mixing: true` with no code is `nabu language --mixing`, the
multilingualism census: documents by how many passage languages they
hold (`by_size`), the commonest mixed inventories, and per source
(`sources`, the first 30, `sources_total` beside) how the mixing runs —
`block` (each language one contiguous run) or `interleaved`, with the
switches. Both read precompiled rollups; an unbuilt one answers a note.

### `nabu_vocab`

The vocabulary of one text — `nabu vocab URN` for the assistant. `urn` is
a document, a citation range (`urn:nabu:proiel:hdt:1.1-1.100`) or a
passage. The record gives `scope` (document, range or passage),
`passages`, `lemma_count` (the tokens carrying a lemma), `distinct_lemmas`,
`distinctive` — the lemmas over-represented here against the library,
ranked by a log-odds z-score with an informative prior, each `{lemma,
here, library, z}` — and `hapax` (lemmas attested once here; `hapax_count`
counts them all). `lemmas_from` says whether the lemmas come from the
text's own annotation (`lemma_tier` gold or silver) or from an automatic
lemma layer, which is counted once per passage (`counted_per`) and
compared with the same language's layer. A text with no lemmas answers
`lemma_count: 0` and `gold_languages`, where a profile works. `limit`
(default 20, up to 50) sizes the distinctive list and the hapax shown.
`chars: true` gives the character profile of a Han-script document
instead (`characters`, `distinct`, `top`, `hapax`), and `coverage` (a
character set) measures it against that set: the share of occurrences
inside, the distinct characters inside and the commonest `strangers`
outside. Every profile names the text's `license_class` and `source`; a
research_private/restricted text is withheld unless `include_restricted`.

`by_century: true` is the command's `--by-century`: the dated documents
of the library per century, or with `query` the dated documents attesting
the query, and — for one word or one prefix (`στρατηγ*`) — the matching
words and their rate per million words of the same century and language;
`lang`, `license`, `from`/`to`/`century`, `place` and `tier` (core,
print, all) narrow it. The block is the one `nabu_concord` gives beside
its lines (`centuries`, `total_documents`, `multi_century`, `not_placed`,
the rate's basis). The record carries the equivalent `command` (`nabu vocab URN`,
`nabu vocab --by-century QUERY --lang grc`).

### `nabu_person`

The person desk — `nabu person NAME|REF` for the assistant. `name` is a
name in any script the person index keys (王安石, `Wang Anshi`, `Iulius
Optatus`) or an authority ref (`cbdb:1762`, `edh:HD000001/3`,
`pna:Bēl-ibni_18`, `nikh:p094190`); matching is exact under the shared
fold, never fuzzy. Each card carries `authority`, `person_id`, `ref`, the
names (`name`, `name_han`), `birth_year`/`death_year`/`index_year`,
`dynasty`, `female`, the authority's `refs` into other prosopographies,
its own `attributes` (PNA: name language, profession, era…), and the
`texts` it cites (`texts_total`, `texts_held`; the first ten listed), a
held one with its document's `urn`, `title`, `language`, `license_class`
and `source`. A text in a research_private/restricted document is named
as `withheld` unless `include_restricted`. Homonyms give several cards;
`limit` (default 10, up to 50) bounds them, `total` counts them all. A
name also lists `mentions`: the person-shaped document facets (ruler,
author, translator, recipient, eponym…) whose value is the name or
continues it, each with the sources cataloguing it and their document
counts — catalogue strings, not persons. No card and no mention answers a
note. The passages naming a person are `nabu_entity`'s. The record
carries the equivalent `command`; the command's census scans (`nabu person
mine`, `nabu person candidates`) stay at the command line.

### `nabu_kind`

The kind axis — `nabu kind census` for the assistant. `classes` lists each
class family (funerary, legal, literary/narrative…) with its `documents`
and the `sources` holding it, read from the precompiled kind table;
beside them `unknown_documents` (upstream's own "cannot determine"),
`unmapped_documents` (values awaiting a fold rule), `uncovered` (the
open-vocabulary values no rule covers, which mint no class),
`unclassified` (sources whose records carry nothing genre-shaped) and
`classified_documents` with its share. `unmapped: true` lists the raw
upstream values awaiting a rule and `uncovered: true` the open-vocabulary
values, each row `{source, value, documents}`, the largest first, `limit`
rows (default 50, up to 200) with `total` beside. `class` (`letter`,
`funerary`; a sub-class answers by its family) names the sources holding
that class instead, each row `{source, documents}`, the largest first —
`nabu kind census --class letter`. `nabu_search`'s `kind` reads the texts
of a class. The record carries the equivalent `command`.

### `nabu_status`

Coverage of the corpus, and the tool to call to interpret an empty search
*before* concluding a text is unattested: per-source document/passage counts and
last-sync recency, passage counts by language and by license class, index
state, and what is excluded by default. Each source also carries its
`description` when the owner's local-source dossier has one (2026-07-17,
architecture §16) — a 1–3 sentence account of what the shelf holds, served
by default because the library's own metadata is useful context for
deciding where to search. `source` (a slug) answers that source's row alone, the CLI's `nabu status SOURCE`, without the census. The counts are read from
the precompiled aggregates — `source_stats` (its licence-override passage
counts included, migration 065) and `dictionary_stats` for the per-source
`entries` and the `dictionary_entries` total (a source whose dictionaries
carry no stats row yet is counted live) — never a corpus scan. `tier`
(`core` or `print`, not with `source`) lists only the sources of that
index tier, as `nabu status --tier` does; the totals stay the library's. A source whose
stats row predates the override passage counts (NULL until `rake
builders:override_passages` or the next rebuild fills it) has its overridden
documents' passages counted live, as before; the payload is the same either
way, only the time differs.

The `languages` counts are one row per language: the stored spellings of a
language (`en`/`eng`, `fr`/`fra`, a script-qualified `ara-Syrc`) fold under
the registry's code — the same table every `lang` filter expands through —
and `languages_stored` names, for each folded row, the stored codes it sums.

The `sources` array defaults to this box's **enabled set** — the sources
active in `local/config/profile.yml` (the instance enablement config) — plus
the owner's own shelves, matching what `nabu list` / `nabu status` show on the
CLI. Grant-gated private-research sources (`availability: blocked`) that were
never enabled do not appear. This is a visibility default, not a data gate:
`nabu_search` / `nabu_show` stay library-wide.

### The restricted-exclusion stance

License classes `research_private` and `restricted` are **excluded by default**
from every tool — they never appear in search results, `nabu_show` withholds
them, and `nabu_status` counts them only under `excluded_by_default`. As of
October 2026 six sources carry `research_private` — the Freising Manuscripts
(BY-ND posture), the owner's acquired library (`local-library`, private by
default), the gated ACLT Luwian corpus, the two IvdNT
historical-Dutch corpora (Gysseling, Oudnederlands), and SEAL (early
Akkadian literature, gated) — so the
exclusion is live, not theoretical: a conversational surface never leaks
restricted material casually. A caller who understands and will honor the restriction can opt in
per call with `include_restricted: true`.

---

## 3. Registration — Claude Code

### Project scope (this repo — nothing to do)

This repo ships **`.mcp.json`** in its root:

```json
{
  "mcpServers": {
    "nabu": {
      "command": "bundle",
      "args": ["exec", "bin/nabu", "mcp"]
    }
  }
}
```

Open Claude Code with this repo as the working directory and the `nabu` server
is offered automatically (Claude Code asks once whether to trust project-scoped
servers). The command is run from the repo root, so `bundle` finds the Gemfile
and `bin/nabu` resolves. Nothing else is required.

### User scope (nabu tools in every project)

To have the tools everywhere — not just when your cwd is this repo — add a
user-scoped server. The catch: `bundle` needs *this repo's* Gemfile, but a
user-scoped server is spawned without the repo as its working directory. Pin the
Gemfile with an **absolute** `BUNDLE_GEMFILE` and give `bin/nabu` an absolute
path so neither depends on cwd:

```bash
claude mcp add --scope user nabu \
  --env BUNDLE_GEMFILE=/path/to/nabu/Gemfile \
  -- bundle exec /path/to/nabu/bin/nabu mcp
```

(The `--` separates Claude's own flags from the command it runs. `--env` is
repeatable. Replace `/path/to/nabu` with the absolute path of your checkout.) This is the
honest, cwd-independent form: `bundler/setup` and `bundle exec` both read
`BUNDLE_GEMFILE`, so the corpus resolves from any directory.

Manage what you have added with `claude mcp list` / `claude mcp remove nabu`.

---

## 4. Registration — Claude Desktop

Claude Desktop reads `~/Library/Application Support/Claude/claude_desktop_config.json`
(macOS). It is spawned with no useful cwd, so use absolute paths, exactly as for
user scope:

```json
{
  "mcpServers": {
    "nabu": {
      "command": "bundle",
      "args": ["exec", "/path/to/nabu/bin/nabu", "mcp"],
      "env": {
        "BUNDLE_GEMFILE": "/path/to/nabu/Gemfile"
      }
    }
  }
}
```

Restart Claude Desktop after editing. The `nabu` tools then appear in the
tools menu of any conversation.

### The demo as a one-file bundle (`.mcpb`)

For the public demo there is a shorter route than editing a config file:
every GitHub release after 1.9.0 carries `nabu-ancient-corpora-<version>.mcpb`, an
[MCP Bundle](https://github.com/modelcontextprotocol/mcpb) that a desktop
app supporting the format (Claude Desktop on macOS and Windows) installs
when it is opened.

**Docker is required.** The bundle holds no server code, only a manifest,
an icon and a small launcher: it starts the same published image as every
other demo route, `docker run -i --rm ghcr.io/arvicco/nabu-ancient-corpora:1.9.0`.
Install Docker (Docker Desktop on macOS and Windows) and keep it running.

1. Download the `.mcpb` file from the release's assets on
   <https://github.com/arvicco/nabu/releases>.
2. Open it: double-click it, drag it onto the Claude Desktop window, or use
   **Settings → Extensions → Advanced settings → Install Extension…**.
3. Review the install dialog and confirm. The bundle is unsigned, so the
   dialog may say so; there is nothing to configure.
4. Start a conversation. The first call pulls the image, which takes a
   while once; the `nabu_` tools then answer from the demo library. A
   good first check: ask for `nabu_status`.

If the extension reports that it cannot start, check that `docker info`
works in a terminal. On macOS and Linux the launcher looks for `docker` in
the usual install locations as well as the app's own `PATH`, and prints one
plain line on the extension log when Docker is missing; on Windows the
bundle calls `docker` directly, so it must be on the `PATH`.

Maintainers: the bundle's source is `mcpb/` (manifest, icon, launcher).
`.github/workflows/demo-release.yml` validates and packs it with the
format's own CLI and attaches it to the release; its `version` and image
tag follow the release version like `server.json`, which
`test/ops/demo_bundle_test.rb` checks offline against the vendored schema.

### Agent frameworks — LangChain, LlamaIndex

Any framework with an MCP stdio client can load the tools. The examples
below start the public demo image, pinned to its released tag, so they run
with nothing but Docker installed; to use your own library, swap the
command for the `bundle exec … bin/nabu mcp` form above.

LangChain (`pip install langchain-mcp-adapters`):

```python
import asyncio
from langchain_mcp_adapters.client import MultiServerMCPClient

async def main():
    client = MultiServerMCPClient({
        "nabu": {
            "command": "docker",
            "args": ["run", "-i", "--rm", "ghcr.io/arvicco/nabu-ancient-corpora:1.9.0"],
            "transport": "stdio",
        }
    })
    tools = await client.get_tools()  # LangChain tools, ready for an agent
    print([tool.name for tool in tools])

asyncio.run(main())
```

LlamaIndex (`pip install llama-index-tools-mcp`):

```python
import asyncio
from llama_index.tools.mcp import BasicMCPClient, McpToolSpec

async def main():
    client = BasicMCPClient("docker", args=["run", "-i", "--rm", "ghcr.io/arvicco/nabu-ancient-corpora:1.9.0"])
    tools = await McpToolSpec(client=client).to_tool_list_async()  # FunctionTools
    print([tool.metadata.name for tool in tools])

asyncio.run(main())
```

Every tool result keeps the `license_class` and `urn` fields; an agent that
quotes the library should carry them through (§6).

---

## 5. Example conversation

A realistic search → show → quote-with-citation flow (paraphrased):

> **You:** Where does Homer open the Iliad with "wrath"? Quote the first line.
>
> *(model calls `nabu_search` with `query: "μηνιν"`, `lang: "grc"`)*
> → one hit: `urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1`, language `grc`,
>   license_class `attribution`, source `perseus`, snippet
>   `⟪μηνιν⟫ αειδε θεα…`
>
> *(model calls `nabu_show` with that urn)*
> → passage: `μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος`, document *Iliad*, license_class
>   `attribution`, revision 1.
>
> **Claude:** The Iliad opens on exactly that word — *mēnin*, "wrath":
>
> > μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος
> >
> > — *Iliad* 1.1
> > (`urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1`, Perseus,
> > license: attribution)

If the search had returned nothing, the coverage hint (and a `nabu_status` call)
would say whether Greek, Perseus, or the epic is even in this corpus — so "no
match" never gets mistaken for "unattested."

---

## 6. License and attribution

Outputs carry `license_class` on every passage precisely so attribution is never
guesswork. The corpus mixes classes (`open`, `attribution`, `nc`, and — behind
the `include_restricted` gate — `research_private`/`restricted`). When you
**quote a passage publicly**, honor its class: `attribution` and the Creative
Commons classes require crediting the source edition per their terms (the
`source` slug and the passage urn identify it; `nabu_status` and
`docs/02-sources.md` name each source's upstream and license). The read-only
surface hands you the fields; using them correctly downstream is the caller's
responsibility. A source carrying an owner-recorded **credit line**
(`sources.credit` — a grant's "clearly indicated wherever displayed" duty)
serves it as an additive `credit` key on every text-serving `nabu_show` /
`nabu_search` payload; preserve it with the license fields.

**Reference data carries its own envelope.** Gazetteers and sign lists answer
from feature modules that mint no catalog rows, so their licenses are read
from the adapters' own manifests (`Nabu::MCP::Envelope` — the verbatim
license string recorded at adoption, never a hand-copied list) and ride
additively beside the frozen payloads: a `nabu_place` card that serves
gazetteer facts carries `attribution` {source, license_class, license,
upstream_url, uri} (Pleiades is CC BY 3.0; the uri is the place's own
upstream page); `nabu_char` cards carry the answering spine's `source` /
`license_class` / `license` top-level plus an `attribution` list naming every
contributing dataset (the OSL, Unikemet, and — when its senses joined — the
wiktionary-sux shelf); `nabu_signs` carries the OSL envelope as `sign_list`
and, in urn mode, the text's `license_class` beside its `source`. The
`similar_to` lane and every `nabu_links` edge carry the counterpart's
`source` slug (null on an edge whose counterpart left the catalog).

---

## 7. Parity with the CLI

The standing table: every CLI capability a conversational user would reach
for, the MCP tool that answers it, and the honest status. Statuses: **parity**
(same capability, pinned by a test on the MCP surface), **added 2026-07-25** (gap
found by this audit, fixed additively — no frozen payload key changed),
**documented gap** (deliberately not exposed, with the reason). Frozen-contract
rule: existing payload keys/shapes never change or disappear; additions are
new, present-only keys. A key that must change shape moves only in a
deliberate, dated **contract bump**, pinned by test
(`test/mcp/tools_lanes_test.rb` holds the schema key sets): the 2026-10-22
bump widened the `findspot` block (attribution envelope), added nabu_search's
`fuzzy`/`translations`/`sense`/`sense_gloss` lanes and nabu_show's `senses`
flag; a second 2026-10-22 bump added the MCP tool metadata to every
`tools/list` entry — a display `title` and an `annotations` object
`{title, readOnlyHint: true}` (pinned in the same file: every registered
tool carries both); a third 2026-10-22 bump added nabu_search's `betacode`
input flag (and its present-only `betacode` echo key); the 2026-11-05
bump gave nabu_search's existing `gloss` key a second meaning where it
used to be a usage error — `gloss` without `lemma` is the gloss lane (no
schema key added, the lemma-anchored filter unchanged); the 2026-11-07
bump added nabu_search's `annotations` lane key (additive — the
translations lane's shape over the declared annotation layers); the 2026-11-10
bump added nabu_search's `source`/`axis` scoping keys (additive — the CLI's
`--source`/`--axis`, resolved through the same `Query::SourceScope`) and
made every tool refuse an argument its schema does not declare (an
`isError` result naming the unknown argument and the valid ones, where it
used to be silently ignored); the 2026-11-27 bump added nabu_define's
`root`/`scheme` keys (additive — `lemma` stops being schema-required, one of
the two is required at call time; the root answer is its own payload
shape, the lemma answer unchanged; pinned in `test/mcp/tools_root_test.rb`);
the 2026-12-13 bump added nabu_search's `scan`/`count` keys (additive — the
CLI's `--scan`/`--count`: `scan` walks every match of a query or lemma
through the filters, `count` answers its own `{count, note}` payload with
restricted license classes held out unless `include_restricted`; a filtered
page under neither flag is completed by the bounded walk the CLI uses, its
note naming the walk); the 2026-12-20 bump added nabu_search's `by_work` key
(additive — the CLI's `--by-work`, plain text search only, refused elsewhere;
each folded match gains a present-only `also_held_in`); a second
2026-12-20 bump folded nabu_status's `languages` keys under the registry's
code (one language, one code — `eng` counts under `en`; same shape, the
keys now registry codes) and added its `languages_stored` key naming the
stored codes each folded row sums; the 2026-12-21 bump added nabu_define's
`meaning` key (additive — the CLI's `define --meaning`, one of
`lemma`/`root`/`meaning` required at call time; the meaning answer is its
own payload shape; pinned in `test/mcp/tools_meaning_test.rb`); the
2026-12-23 bump let nabu_search's document filters (`from`/`to`/`century`/
`date_basis`/`place`/`kind`/`facets`/`lect`/`script`) compose with `lemma`
and `near`, where they used to be refused (the refusal said the dated corpus
was not lemmatized; the dated literary corpus is), widened `scan`'s filter
set for a lemma to them, and added the `sort` key (additive — the CLI's
`--sort date`, lemma only; each match gains a present-only `date` object);
a second 2026-12-23 change gave nabu_search's `lemma` miss a present-only
`form_of` key (no schema key added — the lemmas an inflected form belongs
to, the CLI's `nabu lemma FORM` / `search --lemma FORM` answer; pinned in
`test/mcp/tools_form_of_test.rb`); the 2026-12-26 bump added nabu_show's
`context` key (additive — the CLI's `show --context N`: on a passage urn a
present-only `window` of the lines around it), and, with no schema key,
nabu_show's present-only `citation` and `document_url` keys and a
present-only `date` on every nabu_search hit whose document is dated; the
2026-12-27 bump shortened every served description and parameter line and
added the `help` key to every tool (additive — `help: true` answers the
tool's full guide in words; the full texts are unchanged, now served there).
A further 2026-12-27 bump added nabu_search's `offset` and `total` keys
(additive — `offset` reads on past the first page in the page's own order,
the matches' place stated on the note and a present-only `offset` key;
`total` puts the exact count `count` gives beside the page as a
present-only `total`; both for query or lemma, `total` not with
near/words/scan/count), the `nabu_list` tool, and one dispatch-wide rule:
an argument the schema types as a whole number given as anything else is
refused by name, and an error no tool expected is answered as an `isError`
result (`<tool> failed: <message>`), never a crash. The same day the
command line gained the options the pages' arguments had lacked:
`concord --offset`, `show --max-passages`, `char --limit/--offset` for a
Han reading list, `etym --descent/--entry/--expand` (the line of descent),
and `list --authors/--works/--author/--offset`.
The 2026-12-29 bump added three tools — `nabu_vocab`, `nabu_person` and
`nabu_kind`, the command line's `vocab`, `person` and `kind census` — and
nabu_search's `exact`, `word`, `gold_only`, `loans` and `within` keys
(additive — the CLI's flags of the same names, passed through to the
same query options and refused where the command refuses them: `exact`
and `word` a plain text query only, not near/words/scan/count/total;
`gold_only` a lemma page, not near; `within` the string `"LAT,LON,KM"`) and
the shape lanes `sign`, `charset`, `signset` (with `max_foreign`,
`min_chars`), `radical`, `strokes`, `char_component` and `gloss_lines`,
and `fold`, with `loans`, `fold` and `sense` on nabu_concord; nabu_show's `roots` key (the CLI's
`show --roots`); nabu_list's `entries`, `collections`, `loans` and
`by_date` browse values with the `loans` and `tier` keys; nabu_status's
`tier`; and nabu_language's `curve` and `mixing` keys (all additive, the
CLI's options of the same names).
The 2026-12-30 bump added nabu_search's `tokens` lane key (additive — the
CLI's `search --tokens`, the token query in CQP brackets, with its own
`{matches, note}` page and `{count, passages, complete, note}` total).
Live MCP servers serve the old schema until restarted.

The option-by-option table is generated from the two option lists —
each tool's input schema against the Thor options of its command — by
`rake mcp:parity` (Markdown on stdout, `OUT=FILE` to write it), with the
reason for every gap held in `config/mcp_parity.yml`;
`test/mcp/parity_test.rb` fails on a gap with no reason. The same task
prints the screens' column after it: for every reader command, the
`nabu server` screen and routes that answer it, the options the screen
offers and the reason for each it does not (`screens:` in the same file;
`test/ui/screen_parity_test.rb` fails on a command or option with
neither, on a stale declaration and on a route no screen calls). The
table below is the capability-level history.

| Capability | CLI surface | MCP tool | Status |
| --- | --- | --- | --- |
| Term-less browse: whole document by urn | `nabu show <document-urn>` | `nabu_show` (document shape, bounded) | parity (pinned 2026-07-08) |
| Term-less browse: range slice | `nabu show <doc>:1.1-1.10` | `nabu_show` (range shape) | parity (pinned 2026-07-08) |
| Term-less browse: citation-prefix listing | `nabu show <doc>:Y.19.1` (shortened urn, 2026-07-25) | `nabu_show` — the same `Query::Show` prefix walk, range shape, boundary-exact | parity (pinned 2026-07-25) |
| Term-less browse: a source's documents, the authors, the works | `nabu list SOURCE --documents`, `nabu list [SOURCE] --authors/--works [--author NAME]` | `nabu_list` — the same `Query::List#documents` and `Query::Browse`, paged by `limit`/`offset` with the exact `total` | **added 2026-12-27** (pinned both sides); a dictionary's entries in order (`--entries`) added 2026-12-29 (`browse: "entries"`) |
| Random sampling | `nabu show --random [--source] [--lang]` | — | documented gap: the sampler is the owner's sync-time eyeball ritual, not a citation-anchored lookup; exposing it would also mean relaxing `nabu_show`'s frozen required-`urn` input contract |
| Owner notes on a urn / dictionary entry | `nabu note --list`, `show`/`define` note lines | `nabu_show` / `nabu_define` — `notes` lane served by default, withheld with a withheld target | parity (pinned 2026-07-17) |
| Guarded (research_private) library pages | CLI shows everything (owner surface) | default-excluded everywhere, per-call `include_restricted` opt-in; open-override pages served | parity-by-design (pinned 2026-07-11/2026-07-23) — the never-leak stance is the surface's contract, not a missing feature |
| Links kinds parallel/formula/cognate | `nabu links <urn>` | `nabu_links` | parity (pinned 2026-07-13) |
| Links kind `reuse` (KITAB) with offset detail | `nabu links <urn>` | `nabu_links` — the kind vocabulary is open; reuse edges flow through with verbatim detail | parity (pinned 2026-07-25) |
| Credit lines (`sources.credit`, migration 020) | `show`/`search` credit line | `nabu_show` / `nabu_search` — additive `credit` key, only when the source carries one | parity (verified; pinned 2026-07-24) |
| The place desk | `nabu place NAME\|ID` (2026-07-25) | `nabu_place` | **added 2026-07-25** — new tool, read-only, `Query::Place` unchanged; dump-absent degradation mirrors the CLI (id counts holdings, name lookup notes the sync hint) |
| Findspot line | `nabu show` findspot (2026-07-25) | `nabu_show` — additive `findspot` key when the captured id resolves through the dump; carries the Pleiades `attribution` envelope since the 2026-10-22 bump | **added 2026-07-25** (pinned, incl. the dump-absent byte-identical case; attribution pinned 2026-10-22) |
| Fragment search | `search --fuzzy` | `nabu_search` `fuzzy: true` — `Query::Fuzzy`, the CLI's composition set (minus the CLI-only `--loans`; `source`/`axis` since 2026-11-10) | **added 2026-10-22** (pinned) |
| Annotation-held translations search | `search --translations` | `nabu_search` `translations: true` — `Query::TranslationSearch`, lang/license/source/axis/limit | **added 2026-10-22** (pinned) |
| Declared annotation-layer search | `search --annotations` (`Query::AnnotationSearch` — the `Nabu::AnnotationKeys` layers: standardized/regularized spellings, margin notes, footnotes, editors' notes) | `nabu_search` `annotations: true` — `Query::AnnotationSearch`, lang/license/source/axis/limit | **added 2026-11-07** (pinned) |
| Held-work alignment | `nabu align "Iliad 1.1"` (the work registry fallback, `Query::WorkAlign`) | `nabu_align` — the same `Query::Align#run`, so a ref the curated registry cannot answer resolves through the work registry with no schema change | parity (shared query path) |
| One hit per passage held | `search --by-work` (`Query::PassageCopies#group`) | `nabu_search` `by_work: true` — present-only `also_held_in` per match (bump 2026-12-20) | parity (shared query path) |
| The work before its quotations | `search` (two or more plain words, quoted as a phrase or not) and `parallels` order (`Query::Precedence`) | `nabu_search` (plain text) and `nabu_parallels` — the same rule, a note clause when it moved the head | parity (shared query path) |
| The work line on a shown document | `nabu show` work line (`Query::Works#memberships`) | `nabu_show` — present-only `works` list (key, title, role, the other holdings capped at 8 with `others_total` and a `note` when cut; `works_note` past 8 works) | parity (shared query path; pinned in `test/mcp/tools_show_record_test.rb`) |
| Author, licence wording, upstream address on a shown passage/document/range | `nabu show` author and upstream lines; `nabu cite` licence wording | `nabu_show` — present-only `author` (" · "-joined facet values), `license` (the source's wording; absent when the document's class is overridden), `upstream` (`{url, pins: [{repo_url, sha, retrieved, basis}]}`, `Query::UpstreamPins`); `nabu_search` text hits carry `author` | parity (shared query path; pinned in `test/mcp/tools_show_record_test.rb`) |
| Token gloss-line search | `search --gloss-lines` (`Query::GlossLineSearch` — passages whose token glosses match, bhsa/achemenet/aes/tlhdig) | — | **documented gap** — MCP exposure pending (the `translations: true` shape is the template) |
| Beta Code input | `search --betacode` (query, `--lemma`, `--near` decoded; each decode echoed) | `nabu_search` `betacode: true` — the same `Betacode.decode_query`, decode echoed in a present-only `betacode` key | **added 2026-10-22** (pinned both sides) |
| The sense desk | `nabu sense TERM [--gloss]` | `nabu_search` `sense` (+ `sense_gloss`) — `Query::Senses`, the desk's senses + citing passages with their tokens | **added 2026-10-22** (pinned; `source` since 2026-11-10; the no-term census stays CLI-only) |
| Token senses on a shown passage | `nabu show URN --senses` | `nabu_show` `senses: true` — present-only `senses` per passage record + `sense_entries` | **added 2026-10-22** (pinned, incl. the flag-off byte-identical case) |
| Arabic root lookup | `nabu define --root ROOT [--scheme]` | `nabu_define` `root` (+ `scheme`) — `Query::Define#by_root` over `Query::RootLink` | **added 2026-11-27** (pinned) |
| Attestations of one sense of a dictionary entry | `nabu define` "attestations by sense" block (`--long` lifts the per-sense cap) | `nabu_define` / `nabu_show` — present-only `senses` per entry, the same `Query::Define.held_senses` | **added 2026-12-26** (pinned) |
| Attestations per sense, dated, with coverage | `nabu define --senses` (alias `--attest`; `--long`: every passage) | `nabu_define` `attest: true`; `nabu_show` of an entry urn — `attestations`, the same `Query::SenseAttestations` | **added 2026-12-28** (pinned) |
| Lookup by meaning | `nabu define --meaning WORD [--lang L]` | `nabu_define` `meaning` (+ `lang`) — the same `Query::MeaningLookup`, headwords only, restricted shelves held out unless `include_restricted` | **added 2026-12-21** (pinned) |
| Token roots on a shown Quranic passage | `nabu show URN --roots` | — (a `nabu_show` flag would be a further schema bump; the stored tokens already carry `root`, and `nabu_define` `root` answers each) | **documented gap** — MCP exposure pending |
| Meter line | `nabu show` meter (the metrical enrichments) | `nabu_show` — additive `meter` key on scanned passages | **added 2026-07-25** (pinned) |
| Sign-coverage graded search (`search --signset "ŠEŠ, AK" --max-foreign N`, 2026-08-18) | CLI only | no `nabu_search` parameter yet | **documented gap** — MCP exposure pending |
| The Han character card (`nabu char 棄 --json`, contract frozen 2026-08-11; reading lane 2026-08-18) and the qualifiers (`--as`) | `nabu char` | `nabu_char` — the Han card under `kind: "han"`, the reading list under `kind: "han-reading"`, `as` the same words as `--as`, every answering lens under `groups` (one dispatch, `Query::SignLookup`); the sign searches (`--as component`, `sense`, the five Han readings by language) under `kind: "sign-search"` | parity |
| Reading→character reverse lane (`nabu char wen`) | `nabu char` | `nabu_char` — the reading list under `kind: "han-reading"` (the row above) | parity |
| Meter search facet | `search --meter CODE [--meter-pattern PATTERN]` (2026-07-25) | `nabu_search` `meter`/`meter_pattern` — text mode only, refusal parity with lemma/near; the honesty note (source layer named, empty layer explained) rides the free-text `note` | **added 2026-07-25** (pinned; no frozen payload key changed) |
| Tibetan word-grain search | `search --words` (2026-07-31) | `nabu_search` `words` — text mode only, refusal parity with lemma/near; present-only `word_grain` key when the filter ran, present-only `word_grain_note` when it degraded (non-Tibetan query / nabu-data not synced) | **added 2026-07-31** (pinned; additive keys only, flag-off byte-identical) |
| `--lang` on search/concordance | `search`/`concord` `--lang` | `nabu_search` / `nabu_concord` `lang` | parity (pinned 2026-07-08) |
| The concordance's total, sort, sample, filters and taking away | `concord --sort --sample --seed --out --format` and the document filters (`--from/--to/--century/--date-basis/--place/--kind/--type/--facet/--lect/--script/--loans`) | `nabu_concord` `total`/`total_bounded`, `sort`, `sample`/`seed`, `format` → `export`, `manifest`, and the filter arguments nabu_search declares (no `loans`/`type`: nabu_search has neither) | **added 2026-12-23** (pinned both sides) |
| Source / axis scoping | `search --source SLUG`, `search --axis NAME[,NAME…]` (every search path; `nabu sense --source`) | `nabu_search` `source` / `axis` — the same `Query::SourceScope` resolution and refusals (unknown slug/axis → `isError` naming the valid set), threaded into text, lemma, `near`, and the fuzzy/translations/annotations/gloss lanes; the sense lane takes `source` only (the CLI's `nabu sense` has no `--axis`); refused with `similar_to` (the CLI's `--similar` composes with `--lang`/`--limit` only and refuses every other filter by name). `concord --source`/`--axis` and `nabu_concord` `source`/`axis` (2026-12-23) ride the same resolution | **added 2026-11-10** (pinned; concord 2026-12-23) |
| Index tier | `search --tier core\|print\|all` (plain text search; core by default; `--source` reads its own tier; refused on the other lanes) | `nabu_search` `tier` (same values, default core) — the same `Query::TierScope` resolution; the record gains a present-only `tier` key and the note names the tier searched, "no matches in …", and the one-line pointer when the other tier also matches; refused on the other lanes | **added 2026-12-27** (pinned) |
| Unknown arguments | Thor rejects an undeclared option | every tool refuses an argument its schema does not declare — one server-side check in `Tools#call` keyed off the schema's `properties`, an `isError` naming the unknown argument(s) and the valid ones (MCP transports do not enforce `additionalProperties`) | **added 2026-11-10** (pinned per tool) |
| `--lang`/`langs` on intertext/cognates | `parallels --lang`, `cognates --langs` | `nabu_parallels` `lang`, `nabu_cognates` `langs` | parity (pinned 2026-07-13) |
| Shelf-language scoping | `define --lang`, `etym --lang` | `nabu_define` / `nabu_etym` `lang` (define's enum live-derived) | parity (pinned 2026-07-20) |
| `list SOURCE --lang` implying the mode (2026-07-25) | `nabu list` | — | documented gap (subsumed by the list gap above; the filters themselves exist on every MCP tool that lists passages) |
| Refusal parity | near × morph refused; morph without lemma refused; sort outside a lemma page refused (date/place × lemma/near composes since the 2026-12-23 bump) | same refusals, as `isError` the model can self-correct | parity (pinned 2026-07-11/2026-07-12/2026-07-13; 2026-12-23) |
| Lemma date order | `search --lemma FORM --sort date`, `lemma FORM --earliest N` | `nabu_search` `lemma` + `sort: "date"` — present-only `date` per match, the undated count and the silver caution in the `note` | **added 2026-12-23** (pinned) |
| Availability semantics after the `wired:` rename (2026-07-25) | registry `wired:` drives `list`/`status` visibility | `nabu_status` — sources default to the enabled set; the frozen payload key stays **`enabled`**, mirroring `wired`; no payload byte changed | parity (pinned 2026-07-25: `enabled` key asserted, `"wired"` asserted absent) |
| The sign desk | `nabu signs URN\|TEXT [--lang] [--dialect etcsl] [--json]` (2026-07-30) | `nabu_signs` — the same `Query::Signs`, the payload IS the CLI's frozen `--json` contract (one serializer); bounded lines with an honest note; lane-off (no canonical/osl) answers the sync-hint note like the CLI's refusal | **added 2026-07-30** — new tool, read-only; urn mode passes the restricted-exclusion gate |
| Passages naming a person | `nabu entity NAME [--also NAME …] [--source] [--limit]` (the marked, lemma and form lanes; 2026-12-23) | `nabu_entity` — the same `Query::NameForms`; restricted classes withheld and counted; keys, substrings and `--type` stay CLI-only (the marked-name desk) | **added 2026-12-23** (pinned both sides) |
| The reference normalizer | `nabu clarify QUERY [--limit]` (2026-10-22; the local desk shows restricted material too) | `nabu_clarify` — `Query::Clarify` over the catalog urn indexes + the fulltext clarify lane | parity (MCP 2026-10-20, CLI 2026-10-22; pinned both sides) |
| The lemma card with rates per million words | `nabu lemma FORM [--lang CODE]` (per-century and per-stage counts, rates and denominators) | `nabu_lemma` — the same `Query::LemmaProfile`, rows carry `words` + `per_million`; `--earliest` is the tool's `earliest` (also `nabu_search` `lemma` + `sort: "date"`); spellings, dictionaries and a form's lemma beside the card | **added 2026-12-23** — new tool, read-only, aggregate counts only (pinned both sides); **2026-12-27** — `earliest`, `forms`, `dictionaries`, `form_of` for the lemma page |
| A lemma's collocates | `nabu collocates LEMMA --lang CODE [--with LEMMA] [--tier] [--min] [--limit] [--window N \| --left N --right N] [--words [--measure logdice\|ll\|mi] [--source] [--from] [--to] [--century] [--exact] [--seed]]` (2026-12-26; the window, word forms and measures 2026-12-28) | `nabu_collocates` — the same `Query::Collocates`; `with` lists the passages holding both, restricted classes left out unless `include_restricted` | **added 2026-12-26** — new tool, read-only (pinned both sides, the record's `command` ranks the same rows) |
| A frequency list of words or lemmas | `nabu freq [URN] [--lang CODE] [--source SLUG] [--lemma] [--century N] [--tier] [--limit]` (2026-12-28) | `nabu_freq` — the same `Query::WordFreq` | **added 2026-12-28** — new tool, read-only; the command prints the tool's record |
| Keywords of one subcorpus against another | `nabu keywords --lang CODE [--century N] [--source SLUG] --against N [--against-lang CODE] [--against-source SLUG] [--min-ratio] [--all-words]` (2026-12-26) | `nabu_keywords` — the same `Query::Keywords`; `reading` states every rule | **added 2026-12-26** — new tool, read-only (pinned both sides, the record's `command` lists the same rows) |
| Parallels score decomposition | `nabu parallels URN --explain [--long]` (2026-10-22: shared rows printed, zero rows counted by status, listed with `--long`) | `nabu_parallels` `explain: true` — `Query::ParallelsExplain` | parity (MCP 2026-10-20, CLI 2026-10-22; pinned both sides) |
| Tibetan word-segmented rendering | `nabu show <urn> --segmented` (2026-07-31) | `nabu_show` `segmented: true` — present-only `segmented` key per passage record (`Query::Show#segmented_text`, one serializer); not-applicable calls carry `segmentation_note` | **added 2026-07-31** (pinned, incl. the flag-off byte-identical case) |
| Lect (nabu-lects) search filter | `search --lect LECT-ID` (2026-08-04) | `nabu_search` `lect` — query, lemma and near (since 2026-12-23); resolution-level filter (Nabu::Lects, prefix semantics), errors naming the module when nabu-lects is not synced | **added 2026-08-04** (pinned; no frozen payload key changed) |
| Facet filters by name | `search --facet NAME=PATTERN`, `define --facet NAME=PATTERN` (repeatable, AND) | `nabu_search` / `nabu_define` `facets` — an object of name → pattern; search: query, lemma and near (since 2026-12-23), composes with `kind` | **added** (pinned; additive param, no payload key changed) |
| One word through its stages | `define` "the same word in its other stages" section (2026-12-23) | `nabu_define` present-only `stages` — the same `Query::WordStages` join, restricted classes held out unless `include_restricted`; left out under `dictionary` like the CLI | **added 2026-12-23** (additive key, pinned both sides) |
| Entry facets / etymon ascent on the card | `define` "facets:" and "etymon:" lines, `etym` "etymon:" line | not served — `nabu_define` / `nabu_etym` payloads unchanged | **documented gap** — a payload key would change the frozen shape |

---

## 8. The user perspective — one desk at a time

The tools above are the plumbing. What a person actually does with them is
ask their model desk-shaped questions — and the answer is almost always a
short COMPOSITION of tools, not one call. This section documents that
perspective; the per-desk examples live in ONE curated home,
`site/axis/_mcp.yml`, projected onto every [axis page](
https://arvicco.github.io/nabu/axis/) as its "Ask your model" block and
summarized on the site's [MCP page](https://arvicco.github.io/nabu/mcp/).
Every example there was run LIVE against this library before it was
written down (the no-fiction guard): the asks are real, the calls are the
ones that answered, and the result summaries describe actual payloads.

Three walkthroughs showing the shape of the composition:

**Reception.** "Who quotes the opening of the Iliad?" →
`nabu_parallels urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1` returns
the documents sharing its rare phrases — Galen, Aristotle's Ars Rhetorica,
Sextus Empiricus (seven loci) — each with the folded phrase that matched
and a best-passage urn; `nabu_show` on that urn reads the pristine
context. Two calls, a reception史 sketch.

**Comparative philology.** "Show me MARK 2.3 everywhere" →
`nabu_align "MARK 2.3"` returns fourteen witness columns (Greek, Latin,
Gothic, Armenian, four OCS codices, Old English, Coptic, English …);
`nabu_cognates "LUKE 14.34" (langs: [got, chu])` then finds the verses
where Gothic and OCS use reflexes of the SAME root — salt ~ соль under
*sḗh₂l — and `nabu_etym` walks any single word's chain up the proto
shelves with corpus-attested cognate counts.

**A desk's own conventions.** Empty results usually mean a convention,
not an absence — and `nabu_status` is the tool to check before concluding
anything. Hittite is stored syllabified (`ne-pi-ša-aš`, not `nepišaš`);
Old Japanese is romanized (`yama`, not 山 or 夜麻); Akkadian kingship
hides behind the logogram LUGAL until you search `lemma: šarru`. The
axis-page examples encode one such lesson per desk where it exists.

Server note: a long-running MCP server serves the code it started with —
after updating nabu, restart the server (re-open the client session) to
pick up new tools and folds.

---

## 9. The skill pack — per-desk methodological guidance

The tools say *what* the library holds; the skill pack says *how to read
it*. `skills/` ships one [Agent Skills](https://agentskills.io) file per
research desk — `skills/nabu-<desk>/SKILL.md` — plus the cross-desk
`skills/nabu-library/SKILL.md`, so a client connected to `nabu mcp` can
load the guidance for the desk it is working at: what a source's fields
mean, which things not to conflate (an edition and a witness, a typed date
and an estimate, a gold lemma and a silver one), what to record for
reproducibility, and that each corpus's data license is not the license of
the code or of the guidance text (MIT).

Each file is YAML front matter (`name`, `description`, `license`,
`compatibility`, and a string-valued `metadata` map: `desk`, `origin`,
`sources`) over a Markdown body. Two lanes, two owners:

- **Managed** — `metadata.sources` and the sources table between the
  `nabu:skill-sources` markers: the desk's live public sources with their
  upstream names and license classes, projected from `config/axes.yml`,
  `config/sources/` and the adapter manifests. `rake skills:scaffold`
  re-projects them; `rake skills:check` reports drift. Grant-gated private
  holdings and unwired sources never appear.
- **Prose** — everything else. `rake skills:scaffold` seeds a missing
  desk's skill once (persona and desk description, the per-source
  descriptions from the box's source dossiers, the live-verified examples
  of `site/axis/_mcp.yml`, and the house cautions) and never rewrites it
  afterwards. `metadata.origin` says which skills still carry that seed
  (`generated`) and which were rewritten into desk-specific methodology
  (`hand-tuned`).

The suite guard (`test/skills/shipped_skills_test.rb`) holds every shipped
file to the front-matter shape, requires a skill for every desk, fails a
managed lane that drifted from the registry, and fails any skill naming a
source that is not live and public. To use the pack, point the client's
skills directory at `skills/` (Claude Code: copy or symlink the
`nabu-*` folders into `.claude/skills/` or `~/.claude/skills/`).
