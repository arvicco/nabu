---
title: "Slavic — The Slavicist"
permalink: /axis/slavic/
description: >-
  The Slavicist's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Slavicist — Cyril and Methodius to the damaskini, canon to vernacular.

Old Church Slavonic and its daughters: the OCS/Old Russian treebanks, the gospel and monument corpora, Freising, the Slovenian historical lane with PriLit's earliest narrative prose (1643–1866), Balkan damaskini, and the Church Slavonic dictionary shelves.

**Main holdings** <span title="read live from the catalog">(largest first, as of 2 January 2027)</span>: Serbian Wikisource (`sr-wikisource`) · IMP (`imp`) · eLektire (`elektire`) · KDSP (`kdsp`) · ELTeC-srp (`eltec-srp`). The full table of sources is [below](#the-shelves).

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## Examples

{% include desk_examples/slavic.md %}

## The desk's instruments

- **Gold-lemma languages:** chu (Old Church Slavonic) and orv (Old Russian)
  — PROIEL (Codex Marianus), TOROT (Zographensis), the four CCMH gospel
  codices, plus the Slovenian historical lane (goo300k, IMP, 1584-1899).
- **Dictionaries:** the Wiktionary OCS shelf (`wiktionary-cu`) and the
  Slovenian historical shelf (`sl-lexica`, Pleteršnik and the 16th-c.
  inventory).
- **Alignment work:** `nt`. The `chu` witnesses are PROIEL's Marianus plus
  the four CCMH codices — so `align --collate` builds a real apparatus.

## Working the slavic desk

The generic desk surfaces — every desk answers to these, in working
order (enable once, sync, then query):

```
nabu enable slavic               # first time: put this desk's shelves in this box's profile
nabu sync slavic                 # fetch/refresh the desk's enabled members
nabu list --axis slavic          # the shelf census, this desk only
nabu axis slavic                 # the desk card: members, holdings, gold coverage
nabu search WORD --axis slavic   # a query scoped to this desk's shelves
```

This desk's own surfaces:

```
nabu align "MARK 2.3" --collate       # the CCMH gospel apparatus beside the Cyrillic Marianus column
nabu etym богъ --lang chu             # the reflex chain back through Proto-Slavic
nabu define *bogъ                     # the reconstruction shelf, with its descendant reflexes
nabu search въста --axis slavic       # cross-script fold — Cyrillic finds the Latin-diplomatic vъsta
nabu list sl-lexica --entries --prefix bh  # headword-prefix browse into the Slovenian shelf
```


## Ask your model

With the [MCP server]({{ '/tools/#ask-your-model' | relative_url }}) connected, this desk answers conversational research questions. Each example ran live against this library:

- **“Show me MARK 2.3 in every witness — Greek against all four OCS codices.”** → `nabu_align "MARK 2.3" (work: nt)` — Fourteen witness columns in one reply: PROIEL Greek, Vulgate, Gothic, Armenian, Codex Marianus beside the CCMH Assemanianus / Marianus / Savvina / Zographensis diplomatic transcriptions, the West-Saxon Gospels, Sahidic Coptic, SBLGNT, WEB. `collate: true` turns the columns into a witness apparatus.

## The shelves

A source wears every desk it serves — these 54 answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Name | Holds | License | Holdings <span title="read live from the catalog">(as of 2 January 2027)</span> |
|---|---|---|---|---|
| `archiv-slav-phil` | Archiv für slavische Philologie, Bd. 1–35 | texts | open | 33 docs / 22,348 passages |
| `bg-wikisource` | Bulgarian Wikisource | texts | attribution | 26 docs / 220 passages |
| `birchbark` | Birchbark letters | texts | attribution | 1,254 docs / 1,254 passages |
| `ccmh` | CCMH — Corpus Cyrillo-Methodianum Helsingiense (Kielipankki) | texts | attribution | 19 docs / 28,786 passages |
| `comenius` | Comenius — TEI editions of J. A. Komenský's Czech writings (DJAK 3, LINDAT) | texts | attribution | 12 docs / 1,384 passages |
| `cs-wikisource` | Czech Wikisource | texts | attribution | 331 docs / 4,749 passages |
| `damaskini` | Damaskini — Annotated Corpus of Pre-Standardized Balkan Slavic Literature 1.1 (CLARIN.SI) | texts | attribution | 46 docs / 12,072 passages |
| `elektire` | eLektire — the Croatian school canon (CARNET / Bulaja naklada) | texts | open | 205 docs / 375,300 passages |
| `elizabeth-bible` | The Elizabeth Bible | texts | open | 76 docs / 36,000 passages |
| `eltec-srp` | ELTeC-srp — the Serbian novel collection of the European Literary Text Collection | texts | attribution | 97 docs / 151,628 passages |
| `eltec-srp-ijk` | srpELTeC-ijk | texts | open | 42 docs / 7,089 passages |
| `freising` | Freising Manuscripts / Brižinski spomeniki | texts | research_private | 27 docs / 2,037 passages |
| `gams-zrcalo` | Zrcalo člověčaskago spasenja | texts | attribution | 1 docs / 199 passages |
| `goo300k` | goo300k — reference corpus of historical Slovene (CLARIN.SI) | texts | attribution | 89 docs / 8,397 passages |
| `hr-wikisource` | Croatian Wikisource | texts | attribution | 1,390 docs / 132,052 passages |
| `hrcak-marulana` | Colloquia Maruliana | texts | attribution | 644 docs / 9,757 passages |
| `imp` | IMP — digital library and corpus of historical Slovene (CLARIN.SI) | texts | attribution | 658 docs / 404,897 passages |
| `kdsp` | KDSP — Corpus of longer narrative Slovenian prose 1836–1918 (ZRC SAZU, CLARIN.SI) | texts | attribution | 262 docs / 290,394 passages |
| `korba` | KorBa — manually annotated subcorpus 2.0 (17th–18th-c. Polish, IJP PAN) | texts · [print tier]({{ '/library/' | relative_url }}#the-two-tiers) | attribution | 2,091 docs / 10,281 passages |
| `korpus16` | Korpus 16 — the 16th-century Slovene Protestant writers (ZRC SAZU, fran.si) | texts · [print tier]({{ '/library/' | relative_url }}#the-two-tiers) | attribution | 45 docs / 12,902 passages |
| `litopys` | Izbornyk | texts | open | 41 docs / 964 passages / 923 entries |
| `lupac-nt-1440` | New Testament of Martin Lupáč | texts | attribution | 10 docs / 7,686 passages |
| `mdz-protestant` | MDZ | texts · [print tier]({{ '/library/' | relative_url }}#the-two-tiers) | open | 6 docs / 1,518 passages |
| `mk-wikisource` | Macedonian Wikisource | texts | attribution | 836 docs / 31,114 passages |
| `old-serbian-diac` | UD_Old_Serbian-DiaC | texts | attribution | 8 docs / 142 passages |
| `pl-wikisource` | Polish Wikisource | texts · [print tier]({{ '/library/' | relative_url }}#the-two-tiers) | attribution | 1,228 docs / 15,823 passages / 5,711 entries |
| `ponomar` | Ponomar — Church Slavonic service texts (the Hours kit) | texts | attribution | 246 docs / 246 passages |
| `prague-bible-1488` | Prague Bible 1488 — HTR Winter School 2024 Medieval Czech ground truth | texts | attribution | 31 docs / 2,939 passages |
| `prilit` | PriLit — older Slovenian narrative prose (ZRC SAZU/JSI, CLARIN.SI) | texts | attribution | 43 docs / 8,526 passages |
| `proiel` | PROIEL Treebank | treebank | nc | 12 docs / 51,621 passages |
| `pvl-collation` | The Primary Chronicle | texts | nc | 13 docs / 76,923 passages |
| `ru-wikisource` | Russian Wikisource | texts | attribution | 18 docs / 1,091 passages |
| `scat` | SCAT — St. Petersburg Corpus of Hagiographic Texts (Saint Petersburg State University) | texts | attribution | 24 docs / 2,446 passages |
| `scripta-bulgarica` | Scripta Bulgarica — Old/Middle Bulgarian written monuments (BAS) | texts | nc | 124 docs / 4,491 passages |
| `senie` | SENIE — the Corpus of Early Written Latvian (AiLab IMCS UL / Latvian Language Institute, University of Latvia) | texts | attribution | 183 docs / 48,995 passages |
| `sl-lexica` | sl-lexica — Slovenian historical dictionary shelf (ZRC SAZU / CLARIN.SI) | dictionary | attribution | 139,405 entries |
| `sl-wikisource` | Wikivir | texts | attribution | 1,539 docs / 145,007 passages |
| `slavistics-pd` | PD Slavistics reference shelf | texts | open | 21 docs / 5,833 passages |
| `slouniki-nasovic` | Насовіч | dictionary | open | 35,159 entries |
| `sr-wikisource` | Serbian Wikisource | texts | attribution | 4,607 docs / 581,424 passages |
| `torot` | TOROT — Tromsø Old Russian and OCS Treebank | treebank | nc | 53 docs / 45,175 passages |
| `typikon-bible` | typikon.info Bible layer | texts | attribution | 229 docs / 105,698 passages |
| `ud` | Universal Dependencies treebanks | treebank | nc | 143 docs / 430,465 passages |
| `uk-wikisource` | Ukrainian Wikisource | texts | attribution | 7 docs / 541 passages |
| `vuk-danicic` | The Vuk–Daničić Serbian Bible | texts | open | 66 docs / 31,102 passages |
| `wiktionary-cu` | Wiktionary OCS | dictionary | attribution | 4,615 entries |
| `wiktionary-orv` | Wiktionary Old East Slavic | dictionary | attribution | 901 entries |
| `wiktionary-pox` | Wiktionary Polabian | dictionary | attribution | 613 entries |
| `wiktionary-sh` | Wiktionary Serbo-Croatian | dictionary | attribution | 70,466 entries |
| `wiktionary-zle-ort` | Wiktionary Old Ruthenian | dictionary | attribution | 707 entries |
| `wiktionary-zlw-ocs` | Wiktionary Old Czech | dictionary | attribution | 4,305 entries |
| `wiktionary-zlw-opl` | Wiktionary Old Polish | dictionary | attribution | 3,353 entries |
| `wiktionary-zlw-osk` | Wiktionary Old Slovak | dictionary | attribution | 517 entries |
| `wiktionary-zlw-slv` | Wiktionary Slovincian | dictionary | attribution | 1,041 entries |

Private research materials are not listed.

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 2 January 2027)</span>: `sl` 142,058 · `srp` 75,153 · `be` 35,159 · `pol` 6,942 · `chu` 5,085 · `zlw-ocs` 4,305 · `zlw-opl` 3,353 · `orv` 3,207 · `hrv` 2,324 · `pl` 2,091 … and 24 more (`nabu axis slavic` lists all).

**Carried in by multilingual packs** (`ud` — whole-source members whose other languages ride along, as of 2 January 2027): `fi` 8 · `et` 6 · `pro` 6 · `ota` 5 · `frm` 4 … and 36 more (`nabu axis slavic` lists all).

## Terminal setup

- **Cyrillic OCS (chu):** nabu strips the titla (titlo, pokrytie,
  superscript letters) and keeps the points; `--display translit` romanizes
  via `Nabu::Cyrl` (ѣ to ě, щ to št, оу to u). **Noto Sans Mono** covers the
  combining range in the terminal's non-ASCII slot.

The full guidance, per script, is on the [display page](https://github.com/arvicco/nabu/blob/main/docs/display.md).

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
