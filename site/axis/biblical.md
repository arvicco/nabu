---
title: "Biblical — The Biblical scholar"
permalink: /axis/biblical/
description: >-
  The Biblical scholar's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Biblical scholar — one text across Hebrew, Greek, Latin, Syriac, Coptic and English witnesses.

The cross-language scripture hat: the Masoretic shelves and the Scrolls, the Greek NT, Vulgate and WEB, Peshitta and the Syriac corpus, Coptic Scriptorium, the Targums, and the OSHB-BHSA bridging module. The hebrew and syriac language desks coexist with this hat by design.

**Main holdings** <span title="read live from the catalog">(largest first, as of 2 January 2027)</span>: Sefaria (`sefaria`) · Biblia Medieval (`biblia-medieval`) · Digital Syriac Corpus (`syriac-corpus`) · IGNTP (`igntp`) · typikon.info Bible layer (`typikon-bible`). The full table of sources is [below](#the-shelves).

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## Examples

{% include desk_examples/biblical.md %}

## The desk's instruments

- **Every alignment work at once.** `nt`: SBLGNT (grc), the Vulgate (lat),
  WEB (eng), Coptic Scriptorium (Sahidic and Bohairic cop). `ot` and
  `psalms`: OSHB and BHSA (hbo Masoretic), the Sefaria Targum (arc), the
  Peshitta (syriac), the LXX and the Vulgate, WEB — `psalms` carries the
  LXX↔Masoretic renumbering.
- **Dictionaries:** the Hebrew lexicon (`hebrew-lexicon`) and the Semantic
  Dictionary of Biblical Hebrew (`sdbh`).
- **The contact facet:** Coptic Scriptorium is the `--loans` shelf —
  `search --loans grc` keeps only passages carrying Greek loanwords.

## Working the biblical desk

The generic desk surfaces — every desk answers to these, in working
order (enable once, sync, then query):

```
nabu enable biblical               # first time: put this desk's shelves in this box's profile
nabu sync biblical                 # fetch/refresh the desk's enabled members
nabu list --axis biblical          # the shelf census, this desk only
nabu axis biblical                 # the desk card: members, holdings, gold coverage
nabu search WORD --axis biblical   # a query scoped to this desk's shelves
```

This desk's own surfaces:

```
nabu align "MARK 2.3"                 # the New Testament verse across every witness that attests it
nabu align "GEN 1.1"                  # Masoretic, LXX, Vulgate, WEB, Targum and Peshitta together
nabu align "PSA 22.1"                 # the Greek psalm number, remapped to the Masoretic witnesses
nabu search ⲛⲟⲩⲧⲉ --lang cop --loans grc  # Coptic passages that carry a Greek loanword
nabu cognates ot --langs hbo,syriac   # same-root verses, Hebrew against Syriac
nabu list coptic-scriptorium --loans  # the donor-language census of the loan tags
```


## Ask your model

With the [MCP server]({{ '/tools/#ask-your-model' | relative_url }}) connected, this desk answers conversational research questions. Each example ran live against this library:

- **“GEN 1.1 across all the versions at once.”** → `nabu_align "GEN 1.1" (work: ot)` — Seven witnesses in one reply: LXX (Swete), Clementine Vulgate, both Masoretic texts (OSHB and BHSA), Targum Onkelos, the Peshitta, and the WEB English — every row carrying its own license class.

## The shelves

A source wears every desk it serves — these 55 answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Name | Holds | License | Holdings <span title="read live from the catalog">(as of 2 January 2027)</span> |
|---|---|---|---|---|
| `abbott-smith` | Abbott-Smith, A Manual Greek Lexicon of the New Testament | dictionary | open | 5,896 entries |
| `arak29-bible` | Classical Armenian Bible | texts | nc | 75 docs / 35,347 passages |
| `bdb-aramaic` | Brown–Driver–Briggs, the Biblical Aramaic lexicon | dictionary | open | 863 entries |
| `bdb-full` | Brown–Driver–Briggs Hebrew and English Lexicon | dictionary | open | 11,015 entries |
| `betamasaheft-works` | Beta maṣāḥǝft Works | texts | attribution | 3,849 docs / 67,014 passages |
| `bhsa` | BHSA — Biblia Hebraica Stuttgartensia Amstelodamensis (ETCBC, Text-Fabric tf/2021) | texts | nc | 39 docs / 23,213 passages |
| `biblia-medieval` | Biblia Medieval — paleographic transcriptions of the medieval Castilian Bibles, verse-aligned | texts | attribution | 456 docs / 215,662 passages |
| `bridging` | ETCBC bridging | crosswalk module | attribution | verse crosswalk between the OSHB and BHSA Hebrew Bibles |
| `cherokee-nt` | The Cherokee New Testament | texts | open | 27 docs / 7,957 passages |
| `cntr` | CNTR — Center for New Testament Restoration electronic transcriptions (early Greek NT witnesses, MES) | texts | attribution | 189 docs / 42,228 passages |
| `compaul` | COMPAUL — the Old Latin witnesses of Romans, 1–2 Corinthians and Galatians | texts | attribution | 112 docs / 19,208 passages |
| `coptic-scriptorium` | Coptic Scriptorium corpora | texts | nc | 503 docs / 74,829 passages |
| `coptot` | CoptOT — the Göttingen Coptic Old Testament: published Coptic OT manuscript transcriptions | texts | attribution | 231 docs / 40,492 passages |
| `corpus-masoreticum` | Masorah notes of Corpus Masoreticum | texts | attribution | 18 docs / 26,969 passages |
| `dss` | DSS — Dead Sea Scrolls (Abegg/ETCBC, Text-Fabric tf/2.0.6) | texts | nc | 1,001 docs / 52,895 passages |
| `dtucph-sp` | The CACCHT Samaritan Pentateuch | texts | nc | 5 docs / 5,841 passages |
| `ebible-pacific` | eBible.org Pacific Bibles | texts | open | 100 docs / 48,762 passages |
| `elizabeth-bible` | The Elizabeth Bible | texts | open | 76 docs / 36,000 passages |
| `eng-web` | World English Bible | texts | open | 84 docs / 37,624 passages |
| `erzya-nt-1821` | Erzya New Testament 1821–1827 | texts | attribution | 28 docs / 7,177 passages |
| `etcbc-syriac` | ETCBC Syriac Corpus | texts | nc | 31 docs / 18,132 passages |
| `etcbc-syrnt` | ETCBC SyrNT — the Syriac New Testament (SEDRA III export, Text-Fabric tf/0.1) | texts | nc | 27 docs / 7,957 passages |
| `etcbc-targum` | ETCBC Targum Corpus | texts | nc | 47 docs / 26,077 passages |
| `extrabiblical` | ETCBC extrabiblical | texts | nc | 13 docs / 1,800 passages |
| `field-hexapla` | Field's Hexapla | texts | attribution | 39 docs / 15,791 passages |
| `hebrew-lexicon` | OSHB Hebrew Lexicon | dictionary | attribution | 21,144 entries |
| `hexapla` | Göttingen Hexapla Database | texts | nc | 19 docs / 16,302 passages |
| `igntp` | IGNTP — transcriptions of Greek New Testament manuscripts (Ephesians, Galatians, Romans; GA 655) | texts | attribution | 560 docs / 115,710 passages |
| `igntp-coptic` | Coptic New Testament manuscripts for the Editio Critica Maior | texts | attribution | 202 docs / 15,572 passages |
| `levita-animadversions` | Elias Levita, Animadversions on Radak's Sefer HaShorashim | dictionary | open | 501 entries |
| `macula-greek` | MACULA Greek Linguistic Datasets | texts | attribution | 27 docs / 7,939 passages |
| `mam` | Miqra according to the Masorah | texts | attribution | 39 docs / 23,211 passages |
| `middle-turkic` | A database of Middle Turkic documents | texts | attribution | 14 docs / 6,931 passages |
| `ntvmr` | NTVMR — the INTF New Testament Virtual Manuscript Room: published Greek NT manuscript transcriptions | texts | attribution | not yet synchronized |
| `ocp` | Online Critical Pseudepigrapha | texts | attribution | 144 docs / 15,202 passages |
| `opengnt` | Open Greek New Testament | texts | attribution | 27 docs / 7,941 passages |
| `oshb` | Open Scriptures Hebrew Bible | texts | open | 39 docs / 23,213 passages |
| `peshitta` | Peshitta OT incl. deuterocanon | texts | nc | 65 docs / 31,341 passages |
| `rp-byzantine` | Robinson–Pierpont Byzantine Majority Text | texts | open | 29 docs / 7,968 passages |
| `sblgnt` | SBL Greek New Testament | texts | attribution | 27 docs / 7,939 passages |
| `sdbh` | UBS Dictionary of Biblical Hebrew | dictionary | attribution | 7,932 entries |
| `sefaria` | Sefaria — Targum shelf + Rabbinic core (Mishnah, Bavli, Minor Tractates, Yerushalmi, Tosefta) + Midrash (Rabbah, halakhic midrashim, Aggadah) + medieval Bible commentaries, Mishneh Torah, Shulchan Arukh, Tur, Zohar and liturgy + Ben Sira and Megillat Ta'anit | texts | open | 2,033 docs / 1,111,873 passages |
| `sefer-hashorashim` | Radak | dictionary | open | 2,101 entries |
| `sheneset` | Sheneset — a TEI edition of the Nag Hammadi Codices | texts | attribution | 56 docs / 13,300 passages |
| `stepbible-lexicons` | TBESH + TBESG | dictionary | attribution | 22,717 entries |
| `stepbible-tagnt` | TAGNT | texts | attribution | 27 docs / 7,958 passages |
| `stepbible-tahot` | TAHOT | texts | attribution | 39 docs / 23,213 passages |
| `syriac-corpus` | Digital Syriac Corpus | texts | attribution | 632 docs / 135,215 passages |
| `syriac-htr-gt` | Syriac HTR ground truth | texts | attribution | 273 docs / 20,706 passages |
| `theot` | THEOT — Ethiopic Old Testament manuscript transcriptions (Textual History of the Ethiopic Old Testament) | texts | research_private | 170 docs / 31,558 passages |
| `tischendorf` | Tischendorf's 8th edition Greek New Testament with morphology | texts | open | 28 docs / 7,951 passages |
| `typikon-bible` | typikon.info Bible layer | texts | attribution | 229 docs / 105,698 passages |
| `ud` | Universal Dependencies treebanks | treebank | nc | 143 docs / 430,465 passages |
| `vulgate` | Biblia Sacra Vulgata Clementina | texts | open | 73 docs / 35,809 passages |
| `wulfila` | Project Wulfila | texts | nc | 21 docs / 4,340 passages |

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 2 January 2027)</span>: `hbo` 56,169 · `grc` 18,018 · `gez` 3,999 · `arc` 1,279 · `eng` 1,142 · `syc` 1,033 · `cop` 995 · `osp` 456 · `lat` 222 · `chu` 153 … and 17 more (`nabu axis biblical` lists all).

**Carried in by multilingual packs** (`ud` — whole-source members whose other languages ride along, as of 2 January 2027): `orv` 9 · `fi` 8 · `et` 6 · `pro` 6 · `ota` 5 … and 35 more (`nabu axis biblical` lists all).

## Terminal setup

- **Hebrew and Aramaic (hbo/arc):** nabu strips cantillation, keeps the
  points and maqaf, and wraps runs in RTL isolates. The terminal must do
  the bidi: **iTerm2 ≥ 3.6.0** has an experimental RTL toggle (Settings →
  General → Experimental); **Terminal.app has no bidi at all**. Use **Ezra
  SIL** or **SBL Hebrew** in a dedicated iTerm2 profile (Ezra SIL at +4pt),
  or **Noto Sans Mono** in the non-ASCII slot at the ASCII size.
- **Syriac (Peshitta):** also RTL — the same iTerm2 toggle.
- **Coptic:** install `font-noto-sans-coptic`.
- On a bidi-less terminal, `--display translit` gives the most legible view
  (SBL-style LTR romanization via `Nabu::Hebr`).

The full guidance, per script, is on the [display page](https://github.com/arvicco/nabu/blob/main/docs/display.md).

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
