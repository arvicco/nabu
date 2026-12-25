# alim fixtures

Real records of ALIM — Archivio della Latinità Italiana del Medioevo
(alim.unisi.it), retrieved **2026-12-24** from the archive's public Solr
select endpoint, `https://solr.alim.unisi.it/solr/alim/select`, with the
field lists `Nabu::Adapters::Alim::GRAINS` requests (the works with
`html_content_t`, the charters with `text_content_t`). Each file is the
Solr document as served, written exactly as `Nabu::AlimFetch` lands it
(`JSON.pretty_generate` + newline), in the canonical layout
`records/<grain>/<sf_unique_id>.json`.

Licence: the digital library's footer carries the Creative Commons BY-NC
badge; the project offers the texts "alla libera consultazione" (the
il-progetto page) and its encoding manual addresses "chi voglia scaricare e
riutilizzare i testi". robots.txt (alim.unisi.it) bars only `/wp-admin/`;
the Solr host serves no robots file (403).

## Delivery grains (census of the whole core, 2026-12-24)

numFound 7,439, every record class `AgoraBook`:

| Grain | Records | Taken as |
|---|---|---|
| literary works (`isdocument_b` absent) | 785 | one document each; passage = a page of the printed edition |
| charters (`isdocument_b: true`) | 6,654 | one document each; passage = a printed line |

Rejected by rule: the 30 works already held as the same work by the same
author (`Alim::TWINS`, each naming the held urn); specimen
`records/works/AgoraBook_316.json` (Anselm, Proslogion — held as
corpus-corporum 10631), asserted skipped and named in `discovery_skips`.
Also rejected by rule: the records upstream serves without text (4 in the
tree of 2026-12-24); specimens `records/works/AgoraBook_13317.json` (no
`html_content_t` field) and `records/charters/AgoraBook_12619.json`
(`text_content_t` only a newline), copied from the held canonical tree,
asserted skipped and named.
Not requested at all: a charter's `html_content_t`, which is the HTML of
its whole edition volume repeated on every charter of the volume.

## Inventory

| File | What it pins |
|---|---|
| `works/AgoraBook_9924.json` | Thomasinus Armannini, *Microcosmus* — prose, 8 edition pages, headings glued to the text in `text_content_t` (why the HTML is taken); no period |
| `works/AgoraBook_188.json` | *Carmen de Ambrosio grammatico* — rhythmic verse, 6 pages, the `[<PRE>]` residue, author "Anonimo", century XIII |
| `works/AgoraBook_316.json` | Anselm, *Proslogion* — the TWIN specimen (skipped by rule) |
| `works/AgoraBook_13317.json` | Pier della Vigna, *De tua prudentia* — served with no text field (skipped by rule) |
| `charters/AgoraBook_12619.json` | Codex diplomaticus Cavensis 9, no. 64 — 1068, text only a newline (skipped by rule) |
| `charters/AgoraBook_20532.json` | Codice diplomatico Verginiano 4, no. 360 — 1157, Avellino (AV), 55 lines |
| `charters/AgoraBook_10015.json` | Regii Neapolitani Archivi Monumenta 1/1, no. 37 — "942-943", Napoli, print page numbers 131–137 in the text |
| `charters/AgoraBook_13585.json` | Codice diplomatico Barese I, no. 65 — "1195, secondo l'anno romano", Palermo |
| `charters/AgoraBook_11245.json` | Regii Neapolitani Archivi Monumenta 6, no. A28 — "Data sconosciuta", Gaeta (LT) |

## Re-cut recipe

One polite request per grain (3 s apart), e.g. for the works:

```
https://solr.alim.unisi.it/solr/alim/select?q=sf_unique_id:(AgoraBook_9924+OR+AgoraBook_188+OR+AgoraBook_316)&fq=-isdocument_b:true&sort=sf_unique_id+asc&rows=10&wt=json&fl=<META_FIELDS>,html_content_t
```

then write each `response.docs[]` entry as `records/<grain>/<sf_unique_id>.json`.
