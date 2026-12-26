---
title: "Epigraphy — The Papyrologist-Epigraphist"
permalink: /axis/epigraphy/
description: >-
  The Papyrologist-Epigraphist's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Papyrologist-Epigraphist — reads what survives on stone, sherd, papyrus and tablet, lacunae and all.

Documentary corpora at the artifact grain: papyri, the Latin/Greek and Levantine and Sicilian inscription databases, the Continental Celtic, Italic and Tyrsenian editions, ogham stones, Hittite tablets — the shelves where fragment search and findspots earn their keep.

**Main holdings** <span title="read live from the catalog">(largest first, as of 26 December 2026)</span>: Papyri.info (`papyri-ddbdp`) · EDR (`edr`) · EDCS (`edcs`) · TLHdig (`tlhdig`) · EDH (`edh`). The full table of sources is [below](#the-shelves).

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## Examples

{% include desk_examples/epigraphy.md %}

## The desk's instruments

- **Documentary corpora at the artifact grain:** papyri (papyri-ddbdp),
  the Latin inscriptions of the Empire (EDH, with genre/province/material
  facets), the Continental Celtic (RIIG), Italic (ItAnt, CEIPoM), Etruscan
  and Raetic (TIR) editions, ogham stones, Hittite tablets (TLHdig), and
  the Levant (IIP).
- **The fragment desk:** the `--fuzzy` trigram index covers the documentary
  shelves — **papyri-ddbdp, EDH, EDR, Elephantine, ORACC and
  open-etruscan** (4.0M passages as of 16 October 2026). The other
  epigraphic shelves (RIIG, ogham, ItAnt, Rundata…) are searched with
  plain `search --axis epigraphy`.
- **The timeline desk:** 1,426,438 documents carry a date or place (as
  of 16 October 2026 — CDLI's tablets, the Korean and Japanese waves,
  the Heidelberg inscriptions and the papyri foremost), so
  `--from/--to`, `--century` and `--place` scope
  the stones and sherds by when and where. EDH's genre facets
  (`--type/--province/--material`) live.
- **The gazetteer:** `nabu place NAME` resolves a findspot
  against the Pleiades gazetteer (42,404 places in a derived index —
  millisecond lookups) and counts this library's holdings found there;
  an inscription's `nabu show` names its findspot with the Pleiades id.

## Working the epigraphy desk

The generic desk surfaces — every desk answers to these, in working
order (enable once, sync, then query):

```
nabu enable epigraphy               # first time: put this desk's shelves in this box's profile
nabu sync epigraphy                 # fetch/refresh the desk's enabled members
nabu list --axis epigraphy          # the shelf census, this desk only
nabu axis epigraphy                 # the desk card: members, holdings, gold coverage
nabu search WORD --axis epigraphy   # a query scoped to this desk's shelves
```

This desk's own surfaces:

```
nabu place Segesta                    # the place card — Pleiades id, period band, coordinates, holdings found there
nabu search --fuzzy ']ανδρα μοι εν['  # damaged-line substring search, typed straight off the edition
nabu search manibus --type epitaph --province Britannia  # EDH genre facets composing with a text query (dis manibus on British epitaphs)
nabu search "στρατηγ*" --from 101 --to 300 --place oxyrhynch%  # the Oxyrhynchite strategoi by date and provenance
nabu search "στρατηγ*" --century 2 --axis epigraphy  # a query scoped to one century (negative = BCE, no year 0)
nabu search --century 2 --axis epigraphy  # term-less browse — every 2nd-c. inscription in corpus order, the century the content filter
nabu show urn:nabu:ogham:e-dev-001 --parallel  # an ogham stone beside its transliteration sibling
nabu search --lemma precor --axis epigraphy  # CEIPoM equivalence keys reach the Iguvine Tables' pesnimu
```


## Ask your model

With the [MCP server]({{ '/tools/#ask-your-model' | relative_url }}) connected, this desk answers conversational research questions. Each example ran live against this library:

- **“What survives from Segesta, across every corpus here?”** → `nabu_place Segesta` — The gazetteer card (Segesta/Egesta, Pleiades 462487 — settlement, archaic to late-antique, 37.94, 12.84) plus per-source holdings of documents carrying that upstream-asserted Pleiades id, and a labelled tail of findspot text-mentions not yet id-linked.
- **“Wage receipts from Oxyrhynchus?”** → `nabu_search μισθός (place: oxyrhynch%)` — Documentary papyri hits with provenance-filtered dating — the DDbDP at the artifact grain, lacunae preserved.

## The shelves

A source wears every desk it serves — these 69 answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Holds | License | Holdings <span title="read live from the catalog">(as of 26 December 2026)</span> |
|---|---|---|---|
| `aio` | inscriptions | attribution | 4,002 docs / 67,429 passages |
| `armepic` | inscriptions | nc | 50 docs / 374 passages |
| `ashli` | texts | attribution | 931 docs / 2,042 passages |
| `calfa-inscriptions` | texts | attribution | 7,348 docs / 21,304 passages |
| `ceipom` | inscriptions | attribution | 3,871 docs / 5,303 passages |
| `ceipp-rongorongo` | texts | nc | 25 docs / 314 passages |
| `damos` | texts | nc | 5,890 docs / 14,421 passages |
| `dharma-campa` | texts | attribution | 127 docs / 2,759 passages |
| `dharma-deccan` | texts | attribution | 1,714 docs / 28,427 passages |
| `dharma-khmer` | texts | attribution | 1,334 docs / 55,863 passages |
| `dharma-nusantara` | texts | attribution | 308 docs / 6,252 passages |
| `dharma-pyu` | texts | attribution | 145 docs / 629 passages |
| `dharma-tamil` | texts | attribution | 1,329 docs / 19,046 passages |
| `dio-epidoc` | inscriptions | attribution | 978 docs / 2,699 passages |
| `ecg` | texts | nc | 914 docs / 2,663 passages |
| `edb` | texts | nc | 40,760 docs / 97,861 passages |
| `edcs` | inscriptions | attribution | 513,781 docs / 513,781 passages |
| `edh` | inscriptions | attribution | 81,881 docs / 406,306 passages |
| `edr` | inscriptions | attribution | 115,590 docs / 596,064 passages |
| `elephantine` | papyri & ostraca | attribution | 15,539 docs / 69,350 passages |
| `etrulab` | texts | attribution | 425 docs / 721 passages |
| `extrabiblical` | texts | nc | 13 docs / 1,800 passages |
| `ig-cyprus` | inscriptions | attribution | 982 docs / 1,680 passages |
| `iip` | inscriptions | nc | 5,499 docs / 17,823 passages |
| `ircyr` | texts | attribution | 5,342 docs / 15,209 passages |
| `irt` | texts | attribution | 3,285 docs / 10,465 passages |
| `isicily` | inscriptions | attribution | 6,784 docs / 18,056 passages |
| `itant` | inscriptions | nc | 1,160 docs / 1,283 passages |
| `kyprianos` | texts | attribution | 1,766 docs / 13,428 passages |
| `latinnow` | texts | attribution | 37,106 docs / 37,106 passages |
| `lexlep` | inscriptions | nc | 494 docs / 570 passages |
| `lexlep-words` | dictionary | nc | 831 entries |
| `linear-a-accounting` | texts | attribution | 1,418 docs / 2,376 passages |
| `memis` | inscriptions | attribution | 51 docs / 473 passages |
| `meroitic-griffith` | inscriptions | attribution | 396 docs / 467 passages |
| `nabu-places` | feature module | attribution | place-decisions registry — which gazetteer place a source's name denotes |
| `neopunic-jongeling` | texts | attribution | 593 docs / 1,741 passages |
| `nrich-geumseokmun` | texts | attribution | 12,479 docs / 248,490 passages |
| `obi-burmese` | texts | attribution | 1,121 docs / 25,238 passages |
| `ociana` | inscriptions | research_private | 36,794 docs / 36,794 passages |
| `ogham` | inscriptions | nc | 873 docs / 1,053 passages |
| `open-etruscan` | inscriptions | attribution | 8,047 docs / 8,047 passages |
| `papygreek` | texts | attribution | 558 docs / 4,554 passages |
| `papyri-ddbdp` | papyri | attribution | 72,465 docs / 1,131,217 passages |
| `papyri-wl` | dictionary | attribution | 38,606 entries |
| `paramara` | texts | attribution | 114 docs / 2,373 passages |
| `pathyris-topography` | texts | attribution | 82 docs / 374 passages |
| `pgp-geniza` | texts | nc | 9,848 docs / 303,860 passages |
| `pleiades` | feature module | attribution | ancient-world gazetteer behind nabu place and the findspot line |
| `riig` | inscriptions | attribution | 495 docs / 1,357 passages / 1,599 entries |
| `rundata` | inscriptions | odbl | 30,647 docs / 30,645 passages |
| `runesdb` | texts | attribution | 983 docs / 1,981 passages |
| `siddham` | texts | attribution | 427 docs / 6,334 passages |
| `sigla` | inscriptions | nc | 787 docs / 3,097 passages |
| `sii-clean` | texts | attribution | 18,891 docs / 318,847 passages |
| `tir` | inscriptions | nc | 389 docs / 434 passages |
| `tir-words` | dictionary | nc | 165 entries |
| `tlhdig` | tablets | attribution | 25,287 docs / 433,762 passages |
| `trismegistos` | feature module | attribution | concordance resolving Trismegistos references across corpora |
| `trismegistos-geo` | feature module | attribution | Trismegistos ancient-world gazetteer — the tm: place lane |
| `ucd` | feature module | open | Unicode character identity — names, categories, numeric values |
| `usep` | texts | nc | 3,993 docs / 11,205 passages |
| `wiktionary-obm` | dictionary | attribution | 34 entries |
| `wiktionary-phn` | dictionary | attribution | 193 entries |
| `wiktionary-sem-amm` | dictionary | attribution | 10 entries |
| `wiktionary-xib` | dictionary | attribution | 45 entries |
| `wiktionary-xls` | dictionary | attribution | 7 entries |
| `wiktionary-xpg` | dictionary | attribution | 117 entries |
| `wiktionary-xpu` | dictionary | attribution | 119 entries |

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 26 December 2026)</span>: `lat` 770,566 · `grc` 140,214 · `xna` 36,758 · `eng` 34,002 · `hit` 22,891 · `non` 20,442 · `tam-Latn` 10,754 · `xcl` 7,159 · `ett` 6,717 · `lzh` 6,284 … and 119 more (`nabu axis epigraphy` lists all).

## Terminal setup

- **Ogham (pgl):** nabu spaces the letters with U+1680 (stemline-continuing)
  so they do not merge; install `font-noto-sans-ogham`.
- **Old Italic / Runic:** the inscription text is stored in Latin
  transliteration (the language tags name the alphabet); the native blocks
  surface only in headwords — install `font-noto-sans-old-italic` and
  `font-noto-sans-runic` for those.
- **Cuneiform / Hittite tablets:** stored in Latin transliteration, so no
  cuneiform font is needed.

The full guidance, per script, is on the [display page](https://github.com/arvicco/nabu/blob/main/docs/display.md).

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
