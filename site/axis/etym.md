---
title: "Etym — The Comparative Indo-Europeanist"
permalink: /axis/etym/
description: >-
  The Comparative Indo-Europeanist's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Comparative Indo-Europeanist — laryngeals, reflex chains, the long descent of words.

The reconstruction shelves: the kaikki proto-extracts, IE-CoR cognacy, LIV, the Leiden Latin dictionary, StarLing's bases, and the curated loan edges. Non-IE lanes of the same shelves ride their own axes too — dual-tagging, never folding.

**Main holdings** <span title="read live from the catalog">(largest first, as of 29 December 2026)</span>: StarLing / Tower of Babel (`starling`) · Calfa (`calfa-lexicon`) · Wiktionary Hungarian (`wiktionary-hu`) · Wiktionary Basque (`wiktionary-eu`) · Austronesian Comparative Dictionary (`acd`). The full table of sources is [below](#the-shelves).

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

A source wears every desk it serves — these 141 answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Name | Holds | License | Holdings <span title="read live from the catalog">(as of 29 December 2026)</span> |
|---|---|---|---|---|
| `acd` | Austronesian Comparative Dictionary | dictionary | attribution | 10,857 entries |
| `calfa-lexicon` | Calfa | dictionary | nc | 86,067 entries |
| `cldf-spine` | Concepticon + Glottolog | feature module | attribution | Concepticon and Glottolog tables the wordlists resolve through |
| `clics` | CLICS³ — Database of Cross-Linguistic Colexifications (aggregate network, v1.1) | dictionary | attribution | 1,647 entries |
| `csd` | Comparative Siouan Dictionary | dictionary | attribution | 1,193 entries |
| `derom` | DÉRom | dictionary | nc | 233 entries |
| `dyenindoeuropean` | Dyen, Kruskal & Black 1992 Indo-European cognate classes | dictionary | attribution | 2,388 entries |
| `edl` | de Vaan | dictionary | nc | 2,860 entries |
| `etruscan-loans` | Etruscan → Latin loans | dictionary | attribution | 199 entries |
| `iecor` | IE-CoR — Indo-European Cognate Relationships database (lexibank/iecor v1.2.1) | cognacy dataset | attribution | 4,981 entries |
| `kaufman-pmed` | A Preliminary Mayan Etymological Dictionary | dictionary | attribution | 3,034 entries |
| `kitchensemitic` | Kitchen et al. 2009 Bayesian phylogenetic analysis of Semitic languages | dictionary | nc | 665 entries |
| `kytexts` | Kolyma Yukaghir Texts | texts | open | 35 docs / 2,849 passages |
| `leeainu` | Lee & Hasegawa 2013 Ainu dialect cognate sets | dictionary | attribution | 349 entries |
| `liv` | LIV — Lexikon der indogermanischen Verben (Rix 2001), LiLa LOD (CIRCSE) | dictionary | attribution | 305 entries |
| `mcd` | Micronesian Comparative Dictionary | dictionary | attribution | 1,707 entries |
| `meloniromance` | Meloni et al. 2021 Romance cognate sets | cognacy dataset | attribution | 5,419 entries |
| `nabu-lects` | nabu-lects — the lect registry (anchor x stage x variety x orthography resolver) | feature module | attribution | lect registry — language anchors, historical stages and the code map |
| `nivkh-corpus` | Нивхский корпус НИВЦ МГУ | texts | attribution | 34 docs / 1,940 passages |
| `northperulex` | NorthPeruLex — lexical data for the languages of northern Peru (lexibank/northperulex CLDF v1.1) | dictionary | attribution | 3,660 entries |
| `peirosst` | Peiros 2004 Comparative Sino-Tibetan Wordlists | dictionary | nc | 1,806 entries |
| `robbeetstriangulation` | Robbeets et al. 2021 Transeurasian basic-vocabulary cognate sets | dictionary | attribution | 3,173 entries |
| `sabellic-loans` | Sabellic → Latin loans | dictionary | attribution | 85 entries |
| `saenkoromance` | Saenko 2015 annotated Swadesh wordlists for the Romance group | dictionary | attribution | 465 entries |
| `sagartst` | Sagart et al. 2019 Sino-Tibetan Database of Lexical Cognates | dictionary | attribution | 5,120 entries |
| `savelyevturkic` | Savelyev & Robbeets 2020 Turkic basic-vocabulary cognate sets | dictionary | attribution | 905 entries |
| `shorto-mkcd` | Shorto, A Mon-Khmer Comparative Dictionary | dictionary | attribution | 3,001 entries |
| `starling` | StarLing / Tower of Babel | etymological bases | attribution | 146,798 entries |
| `tlopo` | The lexicon of Proto Oceanic | dictionary | attribution | 2,821 entries |
| `uralex` | UraLex — Uralic basic vocabulary with cognate and loanword information (lexibank/uralex CLDF v2.0) | dictionary | attribution | 3,792 entries |
| `westoldturkic` | West Old Turkic — Turkic loanwords in Hungarian (Róna-Tas & Berta 2011, CLDF) | dictionary | attribution | 480 entries |
| `wiktextract` | Wiktextract — kaikki.org's raw extraction of English Wiktionary (the wiktionary family's shared download, split by language) | feature module | attribution | shared Wiktionary extraction the wiktionary dictionaries read |
| `wiktionary-aav-pro` | Wiktionary Proto-Austroasiatic | dictionary | attribution | 206 entries |
| `wiktionary-ain` | Wiktionary Ainu | dictionary | attribution | 2,078 entries |
| `wiktionary-alg-pro` | Wiktionary Proto-Algonquian | dictionary | attribution | 309 entries |
| `wiktionary-alv-yrd-pro` | Wiktionary Proto-Yoruboid | dictionary | attribution | not yet synchronized |
| `wiktionary-arn` | Wiktionary Mapudungun | dictionary | attribution | 912 entries |
| `wiktionary-ath-pro` | Wiktionary Proto-Athabaskan | dictionary | attribution | 308 entries |
| `wiktionary-ber-pro` | Wiktionary Proto-Berber | dictionary | attribution | 221 entries |
| `wiktionary-bnt-ngu-pro` | Wiktionary Proto-Nguni | dictionary | attribution | not yet synchronized |
| `wiktionary-bnt-pro` | Wiktionary Proto-Bantu | dictionary | attribution | 663 entries |
| `wiktionary-bnt-sab-pro` | Wiktionary Proto-Sabaki | dictionary | attribution | 207 entries |
| `wiktionary-bsk` | Wiktionary Burushaski | dictionary | attribution | 353 entries |
| `wiktionary-cau-nkh-pro` | Wiktionary Proto-Nakh | dictionary | attribution | 372 entries |
| `wiktionary-ccs-gzn-pro` | Wiktionary Proto-Georgian-Zan | dictionary | attribution | 212 entries |
| `wiktionary-ccs-pro` | Wiktionary Proto-Kartvelian | dictionary | attribution | 258 entries |
| `wiktionary-cel-bry-pro` | Wiktionary Proto-Brythonic | dictionary | attribution | 741 entries |
| `wiktionary-cel-pro` | Wiktionary Proto-Celtic | dictionary | attribution | 1,613 entries |
| `wiktionary-chm-pro` | Wiktionary Proto-Mari | dictionary | attribution | not yet synchronized |
| `wiktionary-ckt` | Wiktionary Chukchi | dictionary | attribution | 142 entries |
| `wiktionary-cmc-pro` | Wiktionary Proto-Chamic | dictionary | attribution | not yet synchronized |
| `wiktionary-dra-pro` | Wiktionary Proto-Dravidian | dictionary | attribution | 389 entries |
| `wiktionary-dra-sdo-pro` | Wiktionary Proto-South Dravidian I | dictionary | attribution | not yet synchronized |
| `wiktionary-dru-pro` | Wiktionary Proto-Rukai | dictionary | attribution | not yet synchronized |
| `wiktionary-eu` | Wiktionary Basque | dictionary | attribution | 18,747 entries |
| `wiktionary-euq-pro` | Wiktionary Proto-Basque | dictionary | attribution | 230 entries |
| `wiktionary-gmq-pro` | Wiktionary Proto-Norse | dictionary | attribution | 397 entries |
| `wiktionary-grk-pro` | Wiktionary Proto-Hellenic | dictionary | attribution | 253 entries |
| `wiktionary-hai` | Wiktionary Haida | dictionary | attribution | 204 entries |
| `wiktionary-hmx-pro` | Wiktionary Proto-Hmong-Mien | dictionary | attribution | not yet synchronized |
| `wiktionary-hu` | Wiktionary Hungarian | dictionary | attribution | 41,759 entries |
| `wiktionary-iir-nur-pro` | Wiktionary Proto-Nuristani | dictionary | attribution | not yet synchronized |
| `wiktionary-inc-pro` | Wiktionary Proto-Indo-Aryan | dictionary | attribution | not yet synchronized |
| `wiktionary-ine-ana-pro` | Wiktionary Proto-Anatolian | dictionary | attribution | not yet synchronized |
| `wiktionary-ine-toc-pro` | Wiktionary Proto-Tocharian | dictionary | attribution | 141 entries |
| `wiktionary-ira-pro` | Wiktionary Proto-Iranian | dictionary | attribution | 415 entries |
| `wiktionary-iro-nor-pro` | Wiktionary Proto-North Iroquoian | dictionary | attribution | not yet synchronized |
| `wiktionary-itl` | Wiktionary Itelmen | dictionary | attribution | 267 entries |
| `wiktionary-jpx-pro` | Wiktionary Proto-Japonic | dictionary | attribution | 470 entries |
| `wiktionary-jpx-ryu-pro` | Wiktionary Proto-Ryukyuan | dictionary | attribution | 483 entries |
| `wiktionary-kca-pro` | Wiktionary Proto-Khanty | dictionary | attribution | 126 entries |
| `wiktionary-ket` | Wiktionary Ket — kaikki.org machine-readable extract | dictionary | attribution | 993 entries |
| `wiktionary-koi` | Wiktionary Komi-Permyak | dictionary | attribution | 345 entries |
| `wiktionary-kpv` | Wiktionary Komi-Zyrian | dictionary | attribution | 1,162 entries |
| `wiktionary-map-ata-pro` | Wiktionary Proto-Atayalic | dictionary | attribution | not yet synchronized |
| `wiktionary-map-pro` | Wiktionary Proto-Austronesian | dictionary | attribution | 363 entries |
| `wiktionary-mdf` | Wiktionary Moksha | dictionary | attribution | 2,566 entries |
| `wiktionary-mhr` | Wiktionary Eastern Mari | dictionary | attribution | 1,409 entries |
| `wiktionary-mkh-ban-pro` | Wiktionary Proto-Bahnaric | dictionary | attribution | not yet synchronized |
| `wiktionary-mkh-vie-pro` | Wiktionary Proto-Vietic | dictionary | attribution | 149 entries |
| `wiktionary-mns-cen` | Wiktionary Central Mansi | dictionary | attribution | 278 entries |
| `wiktionary-mns-nor` | Wiktionary Northern Mansi | dictionary | attribution | 1,153 entries |
| `wiktionary-mns-pro` | Wiktionary Proto-Mansi | dictionary | attribution | not yet synchronized |
| `wiktionary-mrj` | Wiktionary Western Mari | dictionary | attribution | 189 entries |
| `wiktionary-myv` | Wiktionary Erzya | dictionary | attribution | 1,071 entries |
| `wiktionary-nai-mus-pro` | Wiktionary Proto-Muskogean | dictionary | attribution | 204 entries |
| `wiktionary-nio` | Wiktionary Nganasan | dictionary | attribution | 103 entries |
| `wiktionary-niv` | Wiktionary Nivkh | dictionary | attribution | 727 entries |
| `wiktionary-omq-mxt-pro` | Wiktionary Proto-Mixtec | dictionary | attribution | 245 entries |
| `wiktionary-phi-pro` | Wiktionary Proto-Philippine | dictionary | attribution | not yet synchronized |
| `wiktionary-poz-cet-pro` | Wiktionary Proto-Central-Eastern Malayo-Polynesian | dictionary | attribution | not yet synchronized |
| `wiktionary-poz-mcm-pro` | Wiktionary Proto-Malayo-Chamic | dictionary | attribution | not yet synchronized |
| `wiktionary-poz-mic-pro` | Wiktionary Proto-Micronesian | dictionary | attribution | not yet synchronized |
| `wiktionary-poz-mly-pro` | Wiktionary Proto-Malayic | dictionary | attribution | 298 entries |
| `wiktionary-poz-msa-pro` | Wiktionary Proto-Malayo-Sumbawan | dictionary | attribution | not yet synchronized |
| `wiktionary-poz-oce-pro` | Wiktionary Proto-Oceanic | dictionary | attribution | 275 entries |
| `wiktionary-poz-pep-pro` | Wiktionary Proto-Eastern Polynesian | dictionary | attribution | not yet synchronized |
| `wiktionary-poz-pnp-pro` | Wiktionary Proto-Nuclear Polynesian | dictionary | attribution | not yet synchronized |
| `wiktionary-poz-pol-pro` | Wiktionary Proto-Polynesian | dictionary | attribution | 191 entries |
| `wiktionary-poz-pro` | Wiktionary Proto-Malayo-Polynesian | dictionary | attribution | 741 entries |
| `wiktionary-pqe-pro` | Wiktionary Proto-Eastern Malayo-Polynesian | dictionary | attribution | not yet synchronized |
| `wiktionary-qfa-yen-pro` | Wiktionary Proto-Yeniseian | dictionary | attribution | 184 entries |
| `wiktionary-recon` | Wiktionary reconstructions + attested Celtic, Italic, Etruscan, Old Japanese and Chinese | dictionary | attribution | 376,415 entries |
| `wiktionary-se` | Wiktionary Northern Sami | dictionary | attribution | 5,884 entries |
| `wiktionary-sel-pro` | Wiktionary Proto-Selkup | dictionary | attribution | not yet synchronized |
| `wiktionary-sem-pro` | Wiktionary Proto-Semitic | dictionary | attribution | 279 entries |
| `wiktionary-sit-bdi-pro` | Wiktionary Proto-Bodish | dictionary | attribution | 236 entries |
| `wiktionary-sit-nas-pro` | Wiktionary Proto-Naish | dictionary | attribution | 378 entries |
| `wiktionary-sit-pro` | Wiktionary Proto-Sino-Tibetan | dictionary | attribution | 389 entries |
| `wiktionary-sjd` | Wiktionary Kildin Sami | dictionary | attribution | 1,549 entries |
| `wiktionary-sje` | Wiktionary Pite Sami | dictionary | attribution | 531 entries |
| `wiktionary-sju` | Wiktionary Ume Sami | dictionary | attribution | 191 entries |
| `wiktionary-sma` | Wiktionary Southern Sami | dictionary | attribution | 263 entries |
| `wiktionary-smi-pro` | Wiktionary Proto-Sami | dictionary | attribution | 1,839 entries |
| `wiktionary-smj` | Wiktionary Lule Sami | dictionary | attribution | 970 entries |
| `wiktionary-smn` | Wiktionary Inari Sami | dictionary | attribution | 595 entries |
| `wiktionary-sms` | Wiktionary Skolt Sami | dictionary | attribution | 635 entries |
| `wiktionary-sqj-pro` | Wiktionary Proto-Albanian | dictionary | attribution | 214 entries |
| `wiktionary-syd-pro` | Wiktionary Proto-Samoyedic | dictionary | attribution | 673 entries |
| `wiktionary-tai-pro` | Wiktionary Proto-Tai | dictionary | attribution | 163 entries |
| `wiktionary-tbq-kuk-pro` | Wiktionary Proto-Kuki-Chin | dictionary | attribution | not yet synchronized |
| `wiktionary-trk-pro` | Wiktionary Proto-Turkic | dictionary | attribution | 1,151 entries |
| `wiktionary-tup-gua-pro` | Wiktionary Proto-Tupi-Guarani | dictionary | attribution | 191 entries |
| `wiktionary-tuw-pro` | Wiktionary Proto-Tungusic | dictionary | attribution | 326 entries |
| `wiktionary-udm` | Wiktionary Udmurt | dictionary | attribution | 1,421 entries |
| `wiktionary-urj-fin-pro` | Wiktionary Proto-Finnic | dictionary | attribution | 3,188 entries |
| `wiktionary-urj-mdv-pro` | Wiktionary Proto-Mordvinic | dictionary | attribution | not yet synchronized |
| `wiktionary-urj-prm-pro` | Wiktionary Proto-Permic | dictionary | attribution | 488 entries |
| `wiktionary-urj-pro` | Wiktionary Proto-Uralic | dictionary | attribution | 672 entries |
| `wiktionary-xgn-pro` | Wiktionary Proto-Mongolic | dictionary | attribution | 129 entries |
| `wiktionary-xpm` | Wiktionary Pumpokol | dictionary | attribution | 141 entries |
| `wiktionary-xsc-pro` | Wiktionary Proto-Scythian | dictionary | attribution | not yet synchronized |
| `wiktionary-xsc-sak-pro` | Wiktionary Proto-Saka | dictionary | attribution | not yet synchronized |
| `wiktionary-xsc-sar-pro` | Wiktionary Proto-Sarmatian | dictionary | attribution | not yet synchronized |
| `wiktionary-xsc-skw-pro` | Wiktionary Proto-Saka-Wakhi | dictionary | attribution | not yet synchronized |
| `wiktionary-ykg` | Wiktionary Northern Yukaghir | dictionary | attribution | 2,839 entries |
| `wiktionary-yrk-tun` | Wiktionary Tundra Nenets | dictionary | attribution | 520 entries |
| `wiktionary-yux` | Wiktionary Southern Yukaghir | dictionary | attribution | 289 entries |
| `wiktionary-zko` | Wiktionary Kott | dictionary | attribution | 151 entries |
| `wold` | WOLD — World Loanword Database (Haspelmath & Tadmor eds.; lexibank/wold v4.2) | dictionary | attribution | 64,289 entries |
| `zhangrgyalrong` | Zhang, Jacques & Lai 2019 A study of cognates between Gyalrong and Old Chinese | dictionary | nc | 122 entries |

Private research materials are not listed.

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 29 December 2026)</span>: `xcl` 94,608 · `hun` 41,759 · `ine` 19,815 · `eus` 18,747 · `rus` 18,239 · `tbq` 12,950 · `map` 10,857 · `ine-pro` 9,140 · `tut` 8,929 · `gem-pro` 7,743 … and 148 more (`nabu axis etym` lists all).

**Carried in by multilingual packs** (`wiktionary-recon`, `wold` — whole-source members whose other languages ride along, as of 29 December 2026): `zho` 327,296 · `sga` 6,688 · `gmw-pro` 5,578 · `sla-pro` 5,461 · `mnc` 2,577 … and 52 more (`nabu axis etym` lists all).

## Terminal setup

- Mostly Latin and IPA reconstruction text. Cyrillic reflexes render under
  **Noto Sans Mono**; Old Italic reflex headwords (sabellic-loans) need
  `font-noto-sans-old-italic`. No RTL or CJK concerns.

The full guidance, per script, is on the [display page](https://github.com/arvicco/nabu/blob/main/docs/display.md).

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
