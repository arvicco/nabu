---
title: "Hebrew — The Hebraist"
permalink: /axis/hebrew/
description: >-
  The Hebraist's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Hebraist — Masoretic vowels, Qumran consonants, the Aramaic of the Targums.

The Hebrew-and-Aramaic language desk beside the cross-language biblical hat: OSHB, BHSA, DSS, SDBH and the lexicon shelf, the Sefaria Targums, the bridging crosswalk, and IIP's inscriptions of Israel/Palestine.

**Main holdings** <span title="read live from the catalog">(largest first, as of 28 December 2026)</span>: Sefaria (`sefaria`) · Princeton Geniza Project (`pgp-geniza`) · Dicta (`dicta-library`, `dicta-bavli`) · Project Ben-Yehuda (`ben-yehuda`). The full table of sources is [below](#the-shelves).

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## Examples

{% include desk_examples/hebrew.md %}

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

## The shelves

A source wears every desk it serves — these 39 answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Name | Holds | License | Holdings <span title="read live from the catalog">(as of 28 December 2026)</span> |
|---|---|---|---|---|
| `arukh` | Nathan of Rome, Sefer he-Arukh | dictionary | attribution | 8,373 entries |
| `bdb-aramaic` | Brown–Driver–Briggs, the Biblical Aramaic lexicon | dictionary | open | 863 entries |
| `bdb-full` | Brown–Driver–Briggs Hebrew and English Lexicon | dictionary | open | 11,015 entries |
| `ben-yehuda` | Project Ben-Yehuda | texts | open | 6,043 docs / 171,359 passages |
| `ben-yehuda-dictionary` | Ben-Yehuda, A Complete Dictionary of Ancient and Modern Hebrew | dictionary | open | 22,248 entries |
| `bhsa` | BHSA — Biblia Hebraica Stuttgartensia Amstelodamensis (ETCBC, Text-Fabric tf/2021) | texts | nc | 39 docs / 23,213 passages |
| `bridging` | ETCBC bridging | crosswalk module | attribution | verse crosswalk between the OSHB and BHSA Hebrew Bibles |
| `corpus-masoreticum` | Masorah notes of Corpus Masoreticum | texts | attribution | 18 docs / 26,969 passages |
| `dicta-bavli` | Dicta | texts | attribution | 37 docs / 78,267 passages |
| `dicta-library` | Dicta | texts | attribution | 1,204 docs / 193,335 passages |
| `digital-mishnah` | Digital Mishnah — TEI transcriptions of the Mishnah's manuscripts, Genizah fragments and early prints | texts | nc | 614 docs / 37,744 passages |
| `digital-mishnah-tosefta` | Digital Mishnah | texts | research_private | 61 docs / 6,125 passages |
| `dss` | DSS — Dead Sea Scrolls (Abegg/ETCBC, Text-Fabric tf/2.0.6) | texts | nc | 1,001 docs / 52,895 passages |
| `dtucph-sp` | The CACCHT Samaritan Pentateuch | texts | nc | 5 docs / 5,841 passages |
| `elephantine` | Elephantine — the Berlin ERC papyri and ostraca database | papyri & ostraca | attribution | 15,539 docs / 69,350 passages |
| `etcbc-targum` | ETCBC Targum Corpus | texts | nc | 47 docs / 26,077 passages |
| `extrabiblical` | ETCBC extrabiblical | texts | nc | 13 docs / 1,800 passages |
| `ginza` | Ginzā Rabbā | texts | attribution | 2 docs / 5,989 passages |
| `hebrew-lexicon` | OSHB Hebrew Lexicon | dictionary | attribution | 21,144 entries |
| `hexapla` | Göttingen Hexapla Database | texts | nc | 19 docs / 16,302 passages |
| `iip` | Inscriptions of Israel/Palestine | inscriptions | nc | 5,499 docs / 17,823 passages |
| `jastrow` | Jastrow, A Dictionary of the Targumim, the Talmud Babli and Yerushalmi, and the Midrashic Literature | dictionary | open | 32,512 entries |
| `klein` | Klein, A Comprehensive Etymological Dictionary of the Hebrew Language | dictionary | nc | 31,111 entries |
| `krauss-lehnwoerter` | Krauss, Griechische und lateinische Lehnwörter im Talmud, Midrasch und Targum | dictionary | attribution | 6,329 entries |
| `krupnik` | Krupnik & Silbermann, A Dictionary of the Talmud | dictionary | open | 20,177 entries |
| `levita-animadversions` | Elias Levita, Animadversions on Radak's Sefer HaShorashim | dictionary | open | 501 entries |
| `levy` | Levy, Wörterbuch über die Talmudim und Midraschim and Chaldäisches Wörterbuch über die Targumim | dictionary | attribution | 26,735 entries |
| `mam` | Miqra according to the Masorah | texts | attribution | 39 docs / 23,211 passages |
| `oshb` | Open Scriptures Hebrew Bible | texts | open | 39 docs / 23,213 passages |
| `pgp-geniza` | Princeton Geniza Project | texts | nc | 9,848 docs / 303,860 passages |
| `sdbh` | UBS Dictionary of Biblical Hebrew | dictionary | attribution | 7,932 entries |
| `sefaria` | Sefaria — Targum shelf + Rabbinic core (Mishnah, Bavli, Minor Tractates, Yerushalmi, Tosefta) + Midrash (Rabbah, halakhic midrashim, Aggadah) + medieval Bible commentaries, Mishneh Torah, Shulchan Arukh, Tur, Zohar and liturgy + Ben Sira and Megillat Ta'anit | texts | open | 2,033 docs / 1,111,873 passages |
| `sefaria-lexicons` | Sefaria lexicons — the lexicon members of Sefaria's public MongoDB dump (the shared download of the Sefaria lexicon shelves) | feature module | nc | shared download carrying Sefaria's Hebrew and Aramaic lexicons |
| `sefer-hashorashim` | Radak | dictionary | open | 2,101 entries |
| `stepbible-lexicons` | TBESH + TBESG | dictionary | attribution | 22,717 entries |
| `stepbible-tahot` | TAHOT | texts | attribution | 39 docs / 23,213 passages |
| `ud` | Universal Dependencies treebanks | treebank | nc | 143 docs / 430,465 passages |
| `wiktionary-arc` | Wiktionary Aramaic | dictionary | attribution | 2,396 entries |
| `wiktionary-myz` | Wiktionary Classical Mandaic | dictionary | attribution | 174 entries |

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 28 December 2026)</span>: `heb` 144,043 · `hbo` 62,885 · `grc` 17,348 · `arc` 14,190 · `eng` 5,919 · `jrb` 4,068 · `egy` 3,050 · `ara` 1,954 · `egy-Egyd` 1,424 · `en` 1,396 … and 21 more (`nabu axis hebrew` lists all).

**Carried in by multilingual packs** (`ud` — whole-source members whose other languages ride along, as of 28 December 2026): `orv` 9 · `fi` 8 · `et` 6 · `pro` 6 · `oge` 5 … and 36 more (`nabu axis hebrew` lists all).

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
