---
title: "Korean — The Koreanist"
permalink: /axis/korean/
description: >-
  The Koreanist's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Koreanist — the hanmun state record and the first hangul vernacular.

The Korean desk opens on the dynastic record itself: the Veritable Records of Joseon (sillok) in the original hanmun via NIKH's open XML dumps, joined by the Goryeosa family on the same DTD (the pre-Joseon dynastic history, its chronological digest, and the state council's daily register), with the Seungjeongwon ilgi and the ITKC classics to follow, and the Middle Korean Wikisource shelf as the vernacular leg. The OKHC historical slice widens the desk beyond the state record: the Samguk sagi (the oldest Korean history), the Ilseongnok, the ITKC munjip mass, and the AKS/Kyujanggak/NHM old-literature shelves, each record carrying its own PD-vs-nc label.

On the shelves beside the sillok: the **Daily Records of the Royal
Secretariat**, the **Border Defense Command register** and the ITKC's
classical originals in hanmun (KOGL, free use with credit); the OKHC
slice (CC BY-NC) dates its records one by one; and the *Yongbi eocheon
ga* of 1447 opens the Middle Korean vernacular shelf.

**Main holdings** <span title="read live from the catalog">(largest first, as of 30 December 2026)</span>: Open Korean Historical Corpus (`okhc`) · 승정원일기 (`sjw`) · 조선왕조실록 원문 (`sillok`) · 한국금석문 (`nrich-geumseokmun`) · 비변사등록 원문 (`bibyeonsa`). The full table of sources is [below](#the-shelves).

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## The desk's instruments

No desk-specific instruments curated yet — the generic surfaces below apply.

## Working the korean desk

The generic desk surfaces — every desk answers to these, in working
order (enable once, sync, then query):

```
nabu enable korean               # first time: put this desk's shelves in this box's profile
nabu sync korean                 # fetch/refresh the desk's enabled members
nabu list --axis korean          # the shelf census, this desk only
nabu axis korean                 # the desk card: members, holdings, gold coverage
nabu search WORD --axis korean   # a query scoped to this desk's shelves
```

## The shelves

A source wears every desk it serves — these fifteen answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Name | Holds | License | Holdings <span title="read live from the catalog">(as of 30 December 2026)</span> |
|---|---|---|---|---|
| `bibyeonsa` | 비변사등록 원문 | texts | attribution | 273 docs / 93,528 passages |
| `dongguk-jeongun` | Dongguk jeongun 東國正韻 | dictionary | attribution | 16,386 entries |
| `goryeosa` | 고려사 원문 | texts | attribution | 138 docs / 31,207 passages |
| `goryeosa-jeoryo` | 고려사절요 원문 | texts | attribution | 36 docs / 11,226 passages |
| `itkc` | 한국고전번역원 고전원문·고전총간 | texts | attribution | 758 docs / 27,371 passages |
| `itkc-catalog` | ITKC 한국고전종합DB 서지 catalog | feature module | nc | Korean classics catalogue — author lifespans and print years |
| `kabc-bj` | Korean Buddhist collected works 韓國佛敎全書 | texts | research_private | 1 docs / 37 passages |
| `ko-wikisource-mk` | Middle Korean hangul prints | texts | attribution | 1 docs / 159 passages |
| `nrich-geumseokmun` | 한국금석문 | texts | attribution | 12,479 docs / 248,490 passages |
| `okhc` | Open Korean Historical Corpus | texts | nc | 1,198,779 docs / 3,542,662 passages |
| `robbeetstriangulation` | Robbeets et al. 2021 Transeurasian basic-vocabulary cognate sets | dictionary | attribution | 3,173 entries |
| `sillok` | 조선왕조실록 원문 | texts | attribution | 743 docs / 414,321 passages |
| `sjw` | 승정원일기 | texts | attribution | 297 docs / 1,896,858 passages |
| `wiktionary-ko` | Wiktionary Korean | dictionary | attribution | 64,457 entries |
| `wiktionary-okm` | Wiktionary Middle Korean | dictionary | attribution | 1,033 entries |

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 30 December 2026)</span>: `lzh` 1,128,181 · `ko` 129,018 · `jpn` 17,997 · `okm` 17,425 · `tut` 3,173 · `en` 2,735 · `fra` 25.

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
