---
title: "Celtic — The Celticist"
permalink: /axis/celtic/
description: >-
  The Celticist's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Celticist — from Lepontic stones to the Old Irish glossators.

Continental Celtic epigraphy (RIIG, Lexicon Leponticum and its word shelf), ogham Primitive Irish, CorPH's Early Irish, the St Gall Priscian glosses in Latin and Old Irish, the UD Old Irish treebanks, the kaikki attested-Celtic extracts riding wiktionary-recon, and the GPC open subset as the Welsh dictionary shelf.

**Main holdings** <span title="read live from the catalog">(largest first, as of 2 January 2027)</span>: Welsh Prose 1300–1425 (`rhyddiaith`) · Breton Wikisource (`br-wikisource`) · CELT (`celt`) · GPC (`gpc`) · Bardic Poetry Database (`bardic`). The full table of sources is [below](#the-shelves).

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## Examples

{% include desk_examples/celtic.md %}

## The desk's instruments

- **Gold-lemma language:** sga (Early Irish — CorPH's Annals of Ulster and
  the Milan / St Gall / Würzburg glosses, plus the Old Irish UD treebanks).
- **Epigraphy:** RIIG (Gaulish), ogham (Primitive Irish), Lexicon
  Leponticum and its word shelf (Lepontic).
- **Etymology:** the kaikki attested-Celtic extracts on `wiktionary-recon`
  carry the Proto-Celtic ancestry on the dictionary card — `nabu define rí
  --lang sga` names *rīxs and *h₃rḗǵs. (There is no Proto-Celtic
  reconstruction shelf yet, so `nabu etym`'s crosswalk ascent is thin from
  this desk — the cards are the richer walk.)

## Working the celtic desk

The generic desk surfaces — every desk answers to these, in working
order (enable once, sync, then query):

```
nabu enable celtic               # first time: put this desk's shelves in this box's profile
nabu sync celtic                 # fetch/refresh the desk's enabled members
nabu list --axis celtic          # the shelf census, this desk only
nabu axis celtic                 # the desk card: members, holdings, gold coverage
nabu search WORD --axis celtic   # a query scoped to this desk's shelves
```

This desk's own surfaces:

```
nabu show urn:nabu:ogham:e-dev-001 --parallel  # an ogham stone beside its transliteration sibling
nabu search túath --axis celtic       # a query scoped to just the Celticist's shelves — túath in the glosses
nabu search --lemma rí --lang sga --axis celtic  # CorPH's gold Early Irish by dictionary form — every king in the Annals
nabu define rí --lang sga             # the Old Irish card, with its Proto-Celtic *rīxs ancestry
```


## Ask your model

With the [MCP server]({{ '/tools/#ask-your-model' | relative_url }}) connected, this desk answers conversational research questions. Each example ran live against this library:

- **“Find macc in the Old Irish glosses.”** → `nabu_search macc (lang: sga)` — Hits from the Milan and Bern Servius glosses (CorPH) with exact gloss-corpus citations — the diacritic fold means plain ASCII queries reach the edited text.

## The shelves

A source wears every desk it serves — these 42 answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Name | Holds | License | Holdings <span title="read live from the catalog">(as of 2 January 2027)</span> |
|---|---|---|---|---|
| `bardic` | Bardic Poetry Database | texts | research_private | 1,965 docs / 49,462 passages |
| `br-wikisource` | Breton Wikisource | texts | attribution | 3,155 docs / 137,115 passages |
| `celt` | CELT — Corpus of Electronic Texts (University College Cork), the texts composed before 1700 | texts | research_private | 491 docs / 123,564 passages |
| `corph` | CorPH — Corpus PalaeoHibernicum (ChronHib, Maynooth) | texts | attribution | 76 docs / 17,942 passages |
| `cy-wikisource` | Welsh Wikisource | texts · [print tier]({{ '/library/' | relative_url }}#the-two-tiers) | attribution | 321 docs / 40,126 passages |
| `early-irish-glossaries` | Early Irish Glossaries Database | texts | attribution | 18 docs / 9,825 passages |
| `en-wikisource-macbain` | English Wikisource | dictionary | attribution | 7,671 entries |
| `fr-wikisource-catholicon` | French Wikisource | dictionary | attribution | 5,273 entries |
| `gloss-vibe` | Gloss-ViBe — the Vienna Bede (Bernhard Bauer, Graz GAMS) | texts | attribution | 26 docs / 942 passages |
| `gpc` | GPC — Geiriadur Prifysgol Cymru (open subset) | dictionary | attribution | 89,386 entries |
| `gutorglyn` | Gwaith Guto'r Glyn | texts | research_private | 135 docs / 8,250 passages |
| `kw-wikisource` | Multilingual Wikisource | texts | attribution | 19 docs / 15,823 passages / 1,034 entries |
| `lexlep` | Lexicon Leponticum | inscriptions | nc | 494 docs / 570 passages |
| `lexlep-characters` | Lexicon Leponticum | feature module | nc | Lepontic letters — names, sounds and alphabet order on the sign card |
| `lexlep-words` | Lexicon Leponticum | dictionary | nc | 831 entries |
| `llyfr-ancr` | Llyfr Ancr Llanddewibrefi | texts | attribution | 16 docs / 4,276 passages |
| `manx-texts` | Manx texts — the classical Manx Gaelic corpus of the Manx corpus search (works before 1930, anonymous works to 1955) | texts | attribution | 452 docs / 29,337 passages |
| `ogham` | OG(H)AM — Ogham in 3D v2.0 (DIAS / Maynooth) | inscriptions | nc | 873 docs / 1,053 passages |
| `pomic` | POMIC — Parsed Old and Middle Irish Corpus, version 0.1 (Lash, DIAS 2014) | texts | research_private | 14 docs / 2,578 passages |
| `rhyddiaith` | Welsh Prose 1300–1425 | texts | research_private | 56 docs / 342,538 passages |
| `riig` | RIIG — Recueil informatisé des inscriptions gauloises (Ausonius/ANR) | inscriptions | attribution | 495 docs / 1,357 passages / 1,599 entries |
| `stgall-priscian` | St Gall Priscian Glosses | texts | attribution | 239 docs / 13,395 passages |
| `transcriboquest-2025` | TranscriboQuest 2025 — medieval vernacular religious manuscripts, 11th–15th c. | texts | attribution | 7 docs / 1,272 passages |
| `ud` | Universal Dependencies treebanks | treebank | nc | 143 docs / 430,465 passages |
| `wiktionary-br` | Wiktionary Breton | dictionary | attribution | 2,336 entries |
| `wiktionary-cel-bry-pro` | Wiktionary Proto-Brythonic | dictionary | attribution | 741 entries |
| `wiktionary-cel-gau` | Wiktionary Gaulish | dictionary | attribution | 184 entries |
| `wiktionary-cel-pro` | Wiktionary Proto-Celtic | dictionary | attribution | 1,613 entries |
| `wiktionary-cnx` | Wiktionary Middle Cornish | dictionary | attribution | 7 entries |
| `wiktionary-cy` | Wiktionary Welsh | dictionary | attribution | 28,601 entries |
| `wiktionary-ga` | Wiktionary Irish | dictionary | attribution | 38,988 entries |
| `wiktionary-gd` | Wiktionary Scottish Gaelic | dictionary | attribution | 18,271 entries |
| `wiktionary-ghc` | Wiktionary Classical Gaelic | dictionary | attribution | 32 entries |
| `wiktionary-gv` | Wiktionary Manx | dictionary | attribution | 3,627 entries |
| `wiktionary-kw` | Wiktionary Cornish | dictionary | attribution | 8,121 entries |
| `wiktionary-oco` | Wiktionary Old Cornish | dictionary | attribution | 16 entries |
| `wiktionary-pgl` | Wiktionary Primitive Irish | dictionary | attribution | 73 entries |
| `wiktionary-recon` | Wiktionary reconstructions + attested Celtic, Italic, Etruscan, Old Japanese and Chinese | dictionary | attribution | 376,415 entries |
| `wiktionary-xce` | Wiktionary Celtiberian | dictionary | attribution | 12 entries |
| `wiktionary-xlp` | Wiktionary Lepontic | dictionary | attribution | 20 entries |
| `wiktionary-xpi` | Wiktionary Pictish | dictionary | attribution | 38 entries |
| `wurzburg-glosses` | Würzburg Old Irish Glosses on the Pauline Epistles | texts | attribution | 133 docs / 3,648 passages |

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 2 January 2027)</span>: `cy` 89,386 · `gle` 38,990 · `cym` 28,922 · `gla` 25,942 · `cor` 8,121 · `sga` 7,104 · `bre` 5,491 · `xbm` 5,273 · `glv` 3,627 · `ghc` 2,066 … and 48 more (`nabu axis celtic` lists all).

**Carried in by multilingual packs** (`ud`, `wiktionary-recon` — whole-source members whose other languages ride along, as of 2 January 2027): `zho` 327,296 · `xcl` 8,544 · `gem-pro` 5,749 · `gmw-pro` 5,578 · `sla-pro` 5,461 … and 52 more (`nabu axis celtic` lists all).

## Terminal setup

- **Ogham (pgl):** nabu spaces the letters with U+1680 so the stemline
  reads continuously; install `font-noto-sans-ogham`.
- **Old Irish / Gaulish / Lepontic:** Latin-script (CorPH carries per-token
  Latin code-switch coloring in `show`); the terminal default font works.
- Note: RIIG and ogham are **not** in the `--fuzzy` index — use plain
  `search --axis celtic` for them.

The full guidance, per script, is on the [display page](https://github.com/arvicco/nabu/blob/main/docs/display.md).

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
