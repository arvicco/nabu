---
title: "Etym — The Comparative Indo-Europeanist"
permalink: /axis/etym/
description: >-
  The Comparative Indo-Europeanist's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Comparative Indo-Europeanist — laryngeals, reflex chains, the long descent of words.

The reconstruction shelves: the kaikki proto-extracts, IE-CoR cognacy, LIV, the Leiden Latin dictionary, StarLing's bases, and the curated loan edges. Non-IE lanes of the same shelves ride their own axes too — dual-tagging, never folding.

**Main holdings** <span title="read live from the catalog">(largest first, as of 26 December 2026)</span>: StarLing / Tower of Babel (`starling`) · Calfa (`calfa-lexicon`) · Wiktionary Hungarian (`wiktionary-hu`) · Wiktionary Basque (`wiktionary-eu`) · Austronesian Comparative Dictionary (`acd`). The full table of sources is [below](#the-shelves).

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## Examples

{% include desk_examples/etym.md %}

## The desk's instruments

- **The reconstruction shelves:** the kaikki proto-extracts
  (`wiktionary-recon`), IE-CoR cognacy (`iecor`), LIV's PIE verbal etymons
  (`liv`), de Vaan's Latin (`edl`), the five StarLing bases including
  Vasmer's Russian (`starling`), and the curated loan edges (`sabellic-loans`).
- **The walk:** `nabu etym` closes the reflex graph hop by hop, flagging
  `(loan)` edges along the way; `nabu define *headword` scopes to the
  reconstruction shelves; `nabu cognates` crosses the crosswalk with the
  alignment hub.
- Non-IE lanes of the same shelves ride their own axes too — dual-tagging,
  never folding.

## Working the etym desk

The generic desk surfaces — every desk answers to these, in working
order (enable once, sync, then query):

```
nabu enable etym               # first time: put this desk's shelves in this box's profile
nabu sync etym                 # fetch/refresh the desk's enabled members
nabu list --axis etym          # the shelf census, this desk only
nabu axis etym                 # the desk card: members, holdings, gold coverage
nabu search WORD --axis etym   # a query scoped to this desk's shelves
```

This desk's own surfaces:

```
nabu etym богъ --lang chu             # a multi-hop proto-to-proto walk with per-edge loan flags
nabu define *bʰer-                    # a leading * scopes to the reconstruction shelves; --long expands
nabu etym rufus                       # the Sabellic-to-Latin loan etymon
nabu cognates nt --langs got,chu      # same-root verses across the aligned witnesses
nabu language zle-ort                 # decode an etymology cognate-list language code
```


## Ask your model

With the [MCP server]({{ '/tools/#ask-your-model' | relative_url }}) connected, this desk answers conversational research questions. Each example ran live against this library:

- **“Walk прьстъ back as far as it goes.”** → `nabu_etym прьстъ (lang: chu)` — The full chain *pьrstъ → Proto-Balto-Slavic *pírštan → PIE *per- "before, in front", each shelf with glosses, licenses, and corpus-attested cognate counts (Sanskrit pára ×9,769, Latin prīmus ×1,345, Hittite peran, Greek πρίν with gold and silver counts listed separately).

## The shelves

A source wears every desk it serves — these 112 answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Holds | License | Holdings <span title="read live from the catalog">(as of 26 December 2026)</span> |
|---|---|---|---|
| `acd` | dictionary | attribution | 10,857 entries |
| `calfa-lexicon` | dictionary | nc | 86,067 entries |
| `cldf-spine` | feature module | attribution | Concepticon and Glottolog tables the wordlists resolve through |
| `clics` | dictionary | attribution | 1,647 entries |
| `csd` | dictionary | attribution | 1,193 entries |
| `derom` | dictionary | nc | 233 entries |
| `dyenindoeuropean` | dictionary | attribution | 2,388 entries |
| `edl` | dictionary | nc | 2,860 entries |
| `etruscan-loans` | dictionary | attribution | 199 entries |
| `iecor` | cognacy dataset | attribution | 4,981 entries |
| `kaufman-pmed` | dictionary | attribution | 3,034 entries |
| `kitchensemitic` | dictionary | nc | 665 entries |
| `kytexts` | texts | open | 35 docs / 2,849 passages |
| `leeainu` | dictionary | attribution | 349 entries |
| `liv` | dictionary | attribution | 305 entries |
| `mcd` | dictionary | attribution | 1,707 entries |
| `meloniromance` | cognacy dataset | attribution | 5,419 entries |
| `nabu-lects` | feature module | attribution | lect registry — language anchors, historical stages and the code map |
| `nivkh-corpus` | texts | attribution | 34 docs / 1,940 passages |
| `northperulex` | dictionary | attribution | 3,660 entries |
| `peirosst` | dictionary | nc | 1,806 entries |
| `robbeetstriangulation` | dictionary | attribution | 3,173 entries |
| `sabellic-loans` | dictionary | attribution | 85 entries |
| `saenkoromance` | dictionary | attribution | 465 entries |
| `sagartst` | dictionary | attribution | 5,120 entries |
| `savelyevturkic` | dictionary | attribution | 905 entries |
| `shorto-mkcd` | dictionary | attribution | 3,001 entries |
| `starling` | etymological bases | attribution | 146,798 entries |
| `tlopo` | dictionary | attribution | 2,821 entries |
| `uralex` | dictionary | attribution | 3,792 entries |
| `westoldturkic` | dictionary | attribution | 480 entries |
| `wiktextract` | feature module | attribution | shared Wiktionary extraction the wiktionary dictionaries read |
| `wiktionary-aav-pro` | dictionary | attribution | 206 entries |
| `wiktionary-ain` | dictionary | attribution | 2,078 entries |
| `wiktionary-alg-pro` | dictionary | attribution | 309 entries |
| `wiktionary-arn` | dictionary | attribution | 912 entries |
| `wiktionary-ath-pro` | dictionary | attribution | not synced yet |
| `wiktionary-ber-pro` | dictionary | attribution | 221 entries |
| `wiktionary-bnt-pro` | dictionary | attribution | 663 entries |
| `wiktionary-bnt-sab-pro` | dictionary | attribution | not synced yet |
| `wiktionary-bsk` | dictionary | attribution | 353 entries |
| `wiktionary-cau-nkh-pro` | dictionary | attribution | 372 entries |
| `wiktionary-ccs-gzn-pro` | dictionary | attribution | 212 entries |
| `wiktionary-ccs-pro` | dictionary | attribution | 258 entries |
| `wiktionary-cel-bry-pro` | dictionary | attribution | 741 entries |
| `wiktionary-cel-pro` | dictionary | attribution | 1,613 entries |
| `wiktionary-ckt` | dictionary | attribution | 142 entries |
| `wiktionary-dra-pro` | dictionary | attribution | 389 entries |
| `wiktionary-eu` | dictionary | attribution | 18,747 entries |
| `wiktionary-euq-pro` | dictionary | attribution | 230 entries |
| `wiktionary-gmq-pro` | dictionary | attribution | 397 entries |
| `wiktionary-grk-pro` | dictionary | attribution | not synced yet |
| `wiktionary-hai` | dictionary | attribution | 204 entries |
| `wiktionary-hu` | dictionary | attribution | 41,759 entries |
| `wiktionary-ine-toc-pro` | dictionary | attribution | not synced yet |
| `wiktionary-ira-pro` | dictionary | attribution | 415 entries |
| `wiktionary-itl` | dictionary | attribution | 267 entries |
| `wiktionary-jpx-pro` | dictionary | attribution | 470 entries |
| `wiktionary-jpx-ryu-pro` | dictionary | attribution | 483 entries |
| `wiktionary-kca-pro` | dictionary | attribution | not synced yet |
| `wiktionary-ket` | dictionary | attribution | 993 entries |
| `wiktionary-koi` | dictionary | attribution | 345 entries |
| `wiktionary-kpv` | dictionary | attribution | 1,162 entries |
| `wiktionary-map-pro` | dictionary | attribution | 363 entries |
| `wiktionary-mdf` | dictionary | attribution | 2,566 entries |
| `wiktionary-mhr` | dictionary | attribution | 1,409 entries |
| `wiktionary-mkh-vie-pro` | dictionary | attribution | 149 entries |
| `wiktionary-mns-cen` | dictionary | attribution | 278 entries |
| `wiktionary-mns-nor` | dictionary | attribution | 1,153 entries |
| `wiktionary-mrj` | dictionary | attribution | 189 entries |
| `wiktionary-myv` | dictionary | attribution | 1,071 entries |
| `wiktionary-nai-mus-pro` | dictionary | attribution | not synced yet |
| `wiktionary-nio` | dictionary | attribution | 103 entries |
| `wiktionary-niv` | dictionary | attribution | 727 entries |
| `wiktionary-omq-mxt-pro` | dictionary | attribution | not synced yet |
| `wiktionary-poz-mly-pro` | dictionary | attribution | not synced yet |
| `wiktionary-poz-oce-pro` | dictionary | attribution | 275 entries |
| `wiktionary-poz-pol-pro` | dictionary | attribution | 191 entries |
| `wiktionary-poz-pro` | dictionary | attribution | 741 entries |
| `wiktionary-qfa-yen-pro` | dictionary | attribution | 184 entries |
| `wiktionary-recon` | dictionary | attribution | 376,415 entries |
| `wiktionary-se` | dictionary | attribution | 5,884 entries |
| `wiktionary-sem-pro` | dictionary | attribution | 279 entries |
| `wiktionary-sit-bdi-pro` | dictionary | attribution | not synced yet |
| `wiktionary-sit-nas-pro` | dictionary | attribution | not synced yet |
| `wiktionary-sit-pro` | dictionary | attribution | 389 entries |
| `wiktionary-sjd` | dictionary | attribution | 1,549 entries |
| `wiktionary-sje` | dictionary | attribution | 531 entries |
| `wiktionary-sju` | dictionary | attribution | 191 entries |
| `wiktionary-sma` | dictionary | attribution | 263 entries |
| `wiktionary-smi-pro` | dictionary | attribution | 1,839 entries |
| `wiktionary-smj` | dictionary | attribution | 970 entries |
| `wiktionary-smn` | dictionary | attribution | 595 entries |
| `wiktionary-sms` | dictionary | attribution | 635 entries |
| `wiktionary-sqj-pro` | dictionary | attribution | 214 entries |
| `wiktionary-syd-pro` | dictionary | attribution | 673 entries |
| `wiktionary-tai-pro` | dictionary | attribution | not synced yet |
| `wiktionary-trk-pro` | dictionary | attribution | 1,151 entries |
| `wiktionary-tup-gua-pro` | dictionary | attribution | not synced yet |
| `wiktionary-tuw-pro` | dictionary | attribution | 326 entries |
| `wiktionary-udm` | dictionary | attribution | 1,421 entries |
| `wiktionary-urj-fin-pro` | dictionary | attribution | 3,188 entries |
| `wiktionary-urj-prm-pro` | dictionary | attribution | 488 entries |
| `wiktionary-urj-pro` | dictionary | attribution | 672 entries |
| `wiktionary-xgn-pro` | dictionary | attribution | 129 entries |
| `wiktionary-xpm` | dictionary | attribution | 141 entries |
| `wiktionary-ykg` | dictionary | attribution | 2,839 entries |
| `wiktionary-yrk-tun` | dictionary | attribution | 520 entries |
| `wiktionary-yux` | dictionary | attribution | 289 entries |
| `wiktionary-zko` | dictionary | attribution | 151 entries |
| `wold` | dictionary | attribution | 64,289 entries |
| `zhangrgyalrong` | dictionary | nc | 122 entries |

Private research materials are not listed.

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 26 December 2026)</span>: `xcl` 94,608 · `hun` 41,759 · `ine` 19,815 · `eus` 18,747 · `rus` 18,239 · `tbq` 12,950 · `map` 10,857 · `ine-pro` 9,140 · `tut` 8,929 · `gem-pro` 7,743 … and 136 more (`nabu axis etym` lists all).

**Carried in by multilingual packs** (`wiktionary-recon`, `wold` — whole-source members whose other languages ride along, as of 26 December 2026): `zho` 327,296 · `sga` 6,688 · `gmw-pro` 5,578 · `sla-pro` 5,461 · `mnc` 2,577 … and 52 more (`nabu axis etym` lists all).

## Terminal setup

- Mostly Latin and IPA reconstruction text. Cyrillic reflexes render under
  **Noto Sans Mono**; Old Italic reflex headwords (sabellic-loans) need
  `font-noto-sans-old-italic`. No RTL or CJK concerns.

The full guidance, per script, is on the [display page](https://github.com/arvicco/nabu/blob/main/docs/display.md).

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
