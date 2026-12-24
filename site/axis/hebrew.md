---
title: "Hebrew — The Hebraist"
permalink: /axis/hebrew/
description: >-
  The Hebraist's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Hebraist — Masoretic vowels, Qumran consonants, the Aramaic of the Targums.

The Hebrew-and-Aramaic language desk beside the cross-language biblical hat: OSHB, BHSA, DSS, SDBH and the lexicon shelf, the Sefaria Targums, the bridging crosswalk, and IIP's inscriptions of Israel/Palestine.

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## The shelves

A source wears every desk it serves — these 34 answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Holds | License | Status | Holdings <span title="read live from the catalog">(as of 24 December 2026)</span> |
|---|---|---|---|---|
| `bdb-aramaic` | dictionary | open | wired · manual | 863 entries |
| `bdb-full` | dictionary | open | wired · manual | 11,015 entries |
| `ben-yehuda` | texts | open | wired · manual | 6,043 docs / 171,359 passages |
| `ben-yehuda-dictionary` | dictionary | open | wired · manual | 22,248 entries |
| `bhsa` | texts | nc | wired · manual | 39 docs / 23,213 passages |
| `bridging` | crosswalk module | attribution | wired · manual | verse crosswalk between the OSHB and BHSA Hebrew Bibles |
| `dicta-bavli` | texts | attribution | wired · manual | 37 docs / 78,267 passages |
| `dicta-library` | texts | attribution | wired · manual | 1,204 docs / 193,335 passages |
| `digital-mishnah` | texts | nc | wired · manual | 614 docs / 37,744 passages |
| `digital-mishnah-tosefta` | texts | research_private | wired · manual | 61 docs / 6,125 passages |
| `dss` | texts | nc | wired · auto | 1,001 docs / 52,895 passages |
| `dtucph-sp` | texts | nc | wired · manual | 5 docs / 5,841 passages |
| `elephantine` | papyri & ostraca | attribution | wired · manual | 15,539 docs / 69,350 passages |
| `etcbc-targum` | texts | nc | wired · manual | 47 docs / 26,077 passages |
| `extrabiblical` | texts | nc | wired · manual | 13 docs / 1,800 passages |
| `hebrew-lexicon` | dictionary | attribution | wired · manual | 21,144 entries |
| `hexapla` | texts | nc | wired · manual | 19 docs / 16,302 passages |
| `iip` | inscriptions | nc | wired · manual | 5,499 docs / 17,823 passages |
| `jastrow` | dictionary | open | wired · manual | 32,512 entries |
| `klein` | dictionary | nc | wired · manual | 31,111 entries |
| `krupnik` | dictionary | open | wired · manual | 20,177 entries |
| `levita-animadversions` | dictionary | open | wired · manual | 501 entries |
| `mam` | texts | attribution | wired · manual | 39 docs / 23,211 passages |
| `oshb` | texts | open | wired · manual | 39 docs / 23,213 passages |
| `pgp-geniza` | texts | nc | wired · manual | 9,848 docs / 303,860 passages |
| `sdbh` | dictionary | attribution | wired · manual | 7,932 entries |
| `sefaria` | texts | open | wired · manual | 2,033 docs / 1,111,873 passages |
| `sefaria-lexicons` | feature module | nc | wired · manual | shared download carrying Sefaria's Hebrew and Aramaic lexicons |
| `sefer-hashorashim` | dictionary | open | wired · manual | 2,101 entries |
| `stepbible-lexicons` | dictionary | attribution | wired · manual | 22,717 entries |
| `stepbible-tahot` | texts | attribution | wired · manual | 39 docs / 23,213 passages |
| `ud` | treebank | nc | wired · manual | 143 docs / 430,465 passages |
| `wiktionary-arc` | dictionary | attribution | wired · manual | 2,396 entries |
| `wiktionary-myz` | dictionary | attribution | wired · manual | 174 entries |

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 24 December 2026)</span>: `heb` 109,838 · `hbo` 62,867 · `grc` 17,348 · `arc` 6,958 · `eng` 5,919 · `jrb` 4,068 · `egy` 3,050 · `ara` 1,954 · `egy-Egyd` 1,424 · `en` 1,396 … and 21 more (`nabu axis hebrew` lists all).

**Carried in by multilingual packs** (`ud` — whole-source members whose other languages ride along, as of 24 December 2026): `orv` 9 · `fi` 8 · `et` 6 · `pro` 6 · `oge` 5 … and 36 more (`nabu axis hebrew` lists all).

## The desk's instruments

- **The Hebrew-and-Aramaic language desk:** OSHB (the Westminster Leningrad
  Codex), BHSA (ETCBC), the Dead Sea Scrolls consonantal text (`dss`), the
  Sefaria Targums (arc), and IIP's inscriptions of Israel/Palestine.
- **Dictionaries:** `sdbh` (the Semantic Dictionary of Biblical Hebrew) and
  the `hebrew-lexicon` shelf.
- **Alignment works:** `ot` and `psalms` — OSHB, BHSA and the Targum are
  the Masoretic witnesses; `psalms` carries the Masoretic→Greek renumbering.

## Working the hebrew desk

The generic desk surfaces — every desk answers to these, in working
order (enable once, sync, then query):

```
nabu enable hebrew               # first time: put this desk's shelves in this box's profile
nabu sync hebrew                 # fetch/refresh the desk's enabled members
nabu list --axis hebrew          # the shelf census, this desk only
nabu axis hebrew                 # the desk card: members, holdings, gold coverage
nabu search WORD --axis hebrew   # a query scoped to this desk's shelves
```

This desk's own surfaces:

```
nabu show urn:nabu:oshb:gen:1.1       # Genesis 1.1 in pointed Masoretic Hebrew
nabu show urn:nabu:oshb:ruth:1.8 --display reading  # qere resolved and cantillation stripped together
nabu align "GEN 1.1"                  # the Masoretic text beside the LXX and the versions
nabu show urn:nabu:oshb:gen:1.1 --display translit  # SBL-style LTR romanization for a bidi-less terminal
nabu define אור --lang hbo            # Brown-Driver-Briggs on the Hebrew lexicon shelf
```


## Ask your model

With the [MCP server]({{ '/tools/#ask-your-model' | relative_url }}) connected, this desk answers conversational research questions. Each example ran live against this library:

- **“Compare the two Masoretic editions of a verse.”** → `nabu_align "GEN 1.1" (work: ot)` — OSHB (WLC) and BHSA (ETCBC) side by side with the Targum and Peshitta columns — two independent Masoretic witnesses at deliberately different annotation grains, never merged.

## Terminal setup

- **Hebrew and Aramaic (hbo/arc):** cantillation stripped, points and maqaf
  kept, runs wrapped in RTL isolates. The terminal owns the bidi: the
  **iTerm2 RTL toggle** (Terminal.app has none); **Ezra SIL** or **SBL
  Hebrew** in a dedicated profile (+4pt), or **Noto Sans Mono** in the
  non-ASCII slot. `--display translit` (via `Nabu::Hebr`) is the legible
  fallback where bidi is unavailable.
- Note: hbo/arc are NFC-exempt, so `--display full` is byte-identical to the
  Masoretic source (mark order preserved).

The full guidance, per script, is on the [display page](https://github.com/arvicco/nabu/blob/main/docs/display.md).

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
