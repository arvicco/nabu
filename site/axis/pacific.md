---
title: "Pacific — The Pacific philologist"
permalink: /axis/pacific/
description: >-
  The Pacific philologist's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Pacific philologist — the Polynesian languages in their first prints, the Māori press to the mission Bibles.

The languages of the Pacific in their own historical texts, opening on the Niupepa collection: the Māori-language newspapers of 1842–1932 at the page grain, with the island print shelves joining as their packets land.

**Main holdings** <span title="read live from the catalog">(largest first, as of 30 December 2026)</span>: eBible.org Pacific Bibles (`ebible-pacific`) · Niupepa (`niupepa`) · Wiktionary Proto-Malayo-Polynesian (`wiktionary-poz-pro`) · Wiktionary Proto-Austronesian (`wiktionary-map-pro`) · CEIPP rongorongo corpus (`ceipp-rongorongo`). The full table of sources is [below](#the-shelves).

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## The desk's instruments

No desk-specific instruments curated yet — the generic surfaces below apply.

## Working the pacific desk

The generic desk surfaces — every desk answers to these, in working
order (enable once, sync, then query):

```
nabu enable pacific               # first time: put this desk's shelves in this box's profile
nabu sync pacific                 # fetch/refresh the desk's enabled members
nabu list --axis pacific          # the shelf census, this desk only
nabu axis pacific                 # the desk card: members, holdings, gold coverage
nabu search WORD --axis pacific   # a query scoped to this desk's shelves
```

## The shelves

A source wears every desk it serves — these twelve answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Name | Holds | License | Holdings <span title="read live from the catalog">(as of 30 December 2026)</span> |
|---|---|---|---|---|
| `ceipp-rongorongo` | CEIPP rongorongo corpus | texts | nc | 25 docs / 314 passages |
| `ebible-pacific` | eBible.org Pacific Bibles | texts | open | 100 docs / 48,762 passages |
| `niupepa` | Niupepa — Māori Newspapers 1842–1932 (New Zealand Digital Library, University of Waikato) | texts | research_private | 1,465 docs / 14,816 passages |
| `wiktionary-map-pro` | Wiktionary Proto-Austronesian | dictionary | attribution | 363 entries |
| `wiktionary-poz-cet-pro` | Wiktionary Proto-Central-Eastern Malayo-Polynesian | dictionary | attribution | 18 entries |
| `wiktionary-poz-mic-pro` | Wiktionary Proto-Micronesian | dictionary | attribution | 97 entries |
| `wiktionary-poz-oce-pro` | Wiktionary Proto-Oceanic | dictionary | attribution | 275 entries |
| `wiktionary-poz-pep-pro` | Wiktionary Proto-Eastern Polynesian | dictionary | attribution | 3 entries |
| `wiktionary-poz-pnp-pro` | Wiktionary Proto-Nuclear Polynesian | dictionary | attribution | 7 entries |
| `wiktionary-poz-pol-pro` | Wiktionary Proto-Polynesian | dictionary | attribution | 191 entries |
| `wiktionary-poz-pro` | Wiktionary Proto-Malayo-Polynesian | dictionary | attribution | 741 entries |
| `wiktionary-pqe-pro` | Wiktionary Proto-Eastern Malayo-Polynesian | dictionary | attribution | 19 entries |

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 30 December 2026)</span>: `mri` 1,465 · `poz-pro` 741 · `map-pro` 363 · `poz-oce-pro` 275 · `poz-pol-pro` 191 · `poz-mic-pro` 97 · `haw` 66 · `pon` 28 · `rap` 25 · `pqe-pro` 19 … and 4 more (`nabu axis pacific` lists all).

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
