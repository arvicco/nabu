# The Library — content review

**As of 2026-10-11** (the P117 gate). Live totals: **2,348,948
documents / 110,331,584 passages and 2,728,360 dictionary entries**
across the **233 registry rows** — 203 corpus sources (202 wired) + 5
local shelves + 25 feature modules. **Classical Arabic (`ara`, §8x)
is the largest language at 33.3M passages**, ahead of Early Modern
English (24.3M, §8ak), Literary Chinese (19.0M), Japanese (4.2M),
Latin (3.5M — the Patrologia Latina aboard), Ancient Greek (3.2M) and
Sumerian (3.0M); the catalog spans **188 document language codes**.
The reference shelf spans the dictionary shelves of §8c, §8h, §8j,
§8k, §8m, §8o, §8q, §8s, §8t, §8ae and §8al — **518 dictionary
shelves / 2,728,360 entries**. The gold-lemma layer stands at
**21,898,832 gold rows in 47 languages** plus the honest silver tier
(machine-suggested or upstream-undisambiguated, always labelled —
30,999,504 rows in 15 codes, chiefly GLAUx and Diorisis Greek, with
the ReF German aboard, §8n/§8z). Since August 2026 stored codes also
resolve through the **lect layer** (languages.md, "The lect layer"):
historical-stage ladders on language cards, `search --lect`, and
registry-keyed reconstruction display. The five canonical-memory
shelves (§8i) hold the owner's private curation, acquisitions, and
model output — their counts and contents stay out of public
documentation by rule. The code-per-language map lives in
[languages.md](languages.md). Sections §1–§8ak review the shelves
through the EEBO wave (2026-08-27) with figures as of their own
dates; §8al registers every shelf added since.

**Two tiers.** Every text source is filed in one of two index tiers
(architecture §5, "Index tiers"): the **print tier** holds the printed
books of 1500–1800 — a source whose dated text is nine-tenths from 1500
on, held as the printed book itself, with no exemption (records and
letters, editions of older works and the oldest written record of a
language stay out) — and the **core** holds everything else. Searches
read the core unless given `--tier print` or `--tier all`; `nabu list
--tier print` lists the print sources with their sizes, and the site's
library page states each tier's dated totals from the census.

This is a living document. Numbers are read from the live catalog, not
estimated — via a `readonly: true` Sequel/sqlite3 session (the WAL-safe
read-only convention, ops §10; the catalog is past 100 GB, so the
`sqlite3` CLI reads it only through an `?immutable=1` URI and the Ruby
gem stays the usual read path). See §10 for the review
cadence that keeps it truthful.

---

## 1. Classical Greek literature

| | |
|---|---|
| **Category** | Canonical literary texts: epic, drama, historiography, philosophy, oratory, medicine |
| **Language** | Ancient Greek (`grc`), polytonic; aligned English (`eng`) |
| **Period** | Archaic through Imperial — Homer (8th c. BCE) to roughly 3rd c. CE |
| **Size** | 768 Greek docs + 650 English editions = 1,418 docs / 394,706 passages |
| **Source** | `perseus-greek` (Perseus Digital Library canonical-greekLit), license: `attribution` (CC BY-SA) |
| **Metadata** | CTS URNs (`urn:cts:greekLit:tlg…`), work/edition hierarchy, canonical citation schemes (book.line, Stephanus pages, etc.), TEI EpiDoc structure preserved as passage paths |

The backbone of the Greek canon: Homer, Hesiod, the tragedians, Aristophanes,
Herodotus, Thucydides, Plato, Aristotle, the orators, Plutarch, Galen and more.
650 of the 768 Greek editions carry an aligned English translation displayable
side-by-side (`--parallel`, span-grouped with coverage labels).

**Research uses:** close reading with facing translation; citation-precise
quotation (ranges like `:1.1-1.32` resolve natively); philological search with
Greek-aware folding (final sigma, diacritics); intertext hunting across the
canon; source-checking quotations found in later literature.

## 2. Post-classical Greek (First Thousand Years)

| | |
|---|---|
| **Category** | Later Greek prose: technical, scientific, theological, historiographical, paradoxographical |
| **Language** | Ancient Greek (`grc`); aligned English (`eng`) |
| **Period** | Mostly Hellenistic through Late Antique — 3rd c. BCE to ~6th c. CE |
| **Size** | 1,088 Greek docs + 41 English editions = 1,129 docs / 256,480 passages |
| **Source** | `first1k-greek` (Open Greek & Latin First1KGreek), license: `attribution` |
| **Metadata** | CTS URNs, same EpiDoc parser family as Perseus, section-level citations |

The long tail Perseus doesn't cover: Athenaeus, Philo, church fathers,
grammarians, scholia, minor historians, medical and mathematical writers.
Complements §1 with the texts scholars actually struggle to find in searchable
form. English coverage is thin (41 editions) but includes section-aligned
pieces like Palaephatus' De Incredibilibus.

**Research uses:** reception history (how classical authors were quoted and
reworked); patristics; history of science and medicine; lexicography of
post-classical Greek; locating fragments and testimonia preserved only in
later compilers.

## 3. Classical Latin literature

| | |
|---|---|
| **Category** | Canonical Latin literature: epic, lyric, drama, historiography, oratory, philosophy, letters |
| **Language** | Latin (`lat`); aligned English (`eng`) |
| **Period** | Republican through Imperial — Plautus (3rd–2nd c. BCE) to Late Antiquity |
| **Size** | 353 Latin docs + 181 English editions = 534 docs / 391,799 passages |
| **Source** | `perseus-latin` (Perseus canonical-latinLit), license: `attribution` |
| **Metadata** | CTS URNs (`urn:cts:latinLit:phi…`), canonical citations (book.chapter.section, poem.line), includes legacy P4-TEI editions recovered via the P9-2 ladder (notably Livy, Ab Urbe Condita, in both Latin and English) |

Vergil, Ovid, Horace, Cicero, Caesar, Livy, Tacitus, Seneca and the rest of
the PHI-derived canon. Latin folding (v→u, j→i) is applied at the search
layer, so `iuvenis`/`juvenis`/`iuuenis` all resolve.

**Research uses:** same modes as §1 for the Latin side; prose rhythm and
formula studies via concordance; Livy + Caesar + Tacitus as a continuous
historiographical corpus; checking Latin quotations and mottos to their exact
locus.

## 4. Documentary papyri

| | |
|---|---|
| **Category** | Documentary texts: contracts, tax receipts, petitions, private letters, census returns, leases, court records |
| **Language** | Greek (`grc`, 57,912 docs), Coptic (`cop`, 2,063), Latin (`lat`, 1,425), Arabic (`ar`, 12), Demotic (`egy-Egyd`, 2) |
| **Period** | Ptolemaic to early Islamic Egypt — c. 300 BCE to 8th c. CE |
| **Size** | 61,414 docs / 921,611 passages (the largest shelf by passages; largest by documents until the EDH inscriptions arrived — §8g; counts as of 2026-07-17 — per-language split above from the 2026-07-14 resync) |
| **Source** | `papyri-ddbdp` (Duke Databank of Documentary Papyri via papyri.info), license: `attribution` |
| **Metadata** | DDbDP identifiers (series.volume.number), Leiden-convention editorial markup preserved (restorations, cancellations — including the cancelled-⟦⟧ fallback class), fragment/side structure as passage paths |

The everyday written record of a millennium of Egypt: what people bought,
owed, sued over, and wrote home about. This is *documentary*, not literary —
the language is non-standard, formulaic in places, full of phonetic spellings,
and therefore a unique witness to living Greek (and the Coptic and Arabic
transitions).

**Research uses:** social and economic history (prices, wages, taxes, land
tenure); onomastics and prosopography; vernacular/koine linguistics (real
misspellings = real phonology); legal history; formula studies across
centuries (concordance shines here); everyday-life color for any narrative
about Greco-Roman Egypt.

## 5. Sanskrit corpus

| | |
|---|---|
| **Category** | Full breadth of Sanskrit literature: Vedic saṃhitās, epics, purāṇas, kāvya, drama, śāstra (philosophy, law, grammar, poetics), tantra, Buddhist and Jain texts, technical treatises |
| **Language** | Sanskrit in IAST romanization (`san-Latn`, 776 docs), plus stray Tibetan-transliteration, Tamil and English items |
| **Period** | Vedic (c. 1200 BCE) to early modern (18th c. CE) — the longest span of any shelf |
| **Size** | 780 docs / 703,068 passages (second-largest shelf by passages) |
| **Source** | `gretil` (GRETIL, Göttingen Register of Electronic Texts in Indian Languages, via TEI mirror), license: `nc` (CC BY-NC-SA — non-commercial research use; served over MCP with its license label) |
| **Metadata** | Four addressability rungs (attribute-cited divisions, `// Abbr_N //` in-text verse markers, xml:id citations, prose ordinals); collision-disambiguated URNs (`:b2`) preserve upstream numbering errors instead of hiding them; Vedic accents preserved (keep-`<orig>`) |

Rāmāyaṇa (18,761 verses), Mahābhārata-adjacent texts, Bhāgavata and other
purāṇas, Kālidāsa and the kāvya tradition, Brahmasūtra with commentaries and
sub-commentaries, dharmaśāstra, Nāṭyaśāstra, Dhvanyāloka with its commentary
layers (kārikā vs. vṛtti separately citable as `:DhvK.…`/`:DhvA.…`),
Buddhacarita, Gītagovinda, and — recovered by the P11-7 silent-skip audit —
the Mitākṣarā (the standard commentary on Yājñavalkya, 4,788 passages).
The last 4 of 784 upstream files once read as unaddressable — flat verse
lists numbered only by a bare line-final verse number ("// 12", "|| 12 ||")
— are cited by that number since the 2026-11-13 quarantine review.

**Research uses:** Indology across every genre; commentary-tradition studies
(base text and commentaries interleaved but separately citable); Vedic accent
studies; comparative epic (alongside Homer in §1); history of Indian
philosophy through the sūtra + bhāṣya chains; searchable pada-level access to
texts that mostly exist as scanned books elsewhere.

## 6. Morphosyntactic treebanks

| | |
|---|---|
| **Category** | Gold-standard linguistically annotated corpora: lemma, morphology, dependency syntax per token |
| **Language** | Latin (`lat`), Greek (`grc`), Gothic (`got`), Classical Armenian (`xcl`), Old Church Slavonic (`chu`), Old East Slavic (`orv`), Vedic Sanskrit (`san`), Old English (`ang` — ISWOC, §8d), Old Irish (`sga` — the P25-2 glosses pair, §8l) |
| **Period** | 5th c. BCE (Herodotus) through 17th c. CE (Avvakum) |
| **Size** | 88 docs / 188,132 passages across three sources: `proiel` (12 docs / 51,621), `torot` (53 / 45,175), `ud` (23 / 91,336) — plus `iswoc` (5 / 2,536, §8d) in the same family |
| **Sources** | PROIEL and TOROT (both at the Syntacticus release of 2023-04-28), TOROT (Tromsø OCS/OES), ISWOC (Old English — §8d), Universal Dependencies (nine treebanks incl. Old East Slavic birchbark letters, Middle Russian RNC, Ruthenian, and — since the 2026-07-17 sync — the two Old Irish glosses treebanks DipSGG/DipWBG; birchbark/RNC/Ruthenian/DipWBG CC BY-SA/`attribution` via per-document override); PROIEL/TOROT/ISWOC/legacy-UD license: `nc` |
| **Metadata** | The gold lemma layer: `passage_lemmas` totals **19,319,627 gold rows in 38 languages** (2026-08-19 census). The pools, by size: san 5.54M and sux 2.98M lead (DCS + ORACC/ETCSL), then gmh 2.10M (§8w, ReM), gml 1.23M (§8aa, ReN), lat 851k, egy 826k (§8o), akk 826k, is 812k (§8w, IcePaHC), grc 591k, orv 455k, lzh 427k, hbo 378k (§8q), non 258k, cop 256k (§8f), sl 214k (§8e), fro 131k, chu 130k, ojp 123k (§8s, ONCOJ), sga 113k (§8l, CorPH), got 99k, xcl 98k, gez 86k, osx 47k, bul 42k, ang 25k, with ro/it/frm/ota/xur/peo/arc/hit/xhu/elx/uga/qur/hlu the smaller gold tails. Searchable via `search --lemma` with per-language folding and suppletive-form support (affero → attulimus) |

Three families: PROIEL's parallel New Testament (Greek original + Latin
Vulgate + Gothic Wulfila + Classical Armenian + OCS Codex Marianus — five
versions of the same text, morphologically annotated) plus classical prose
(Herodotus, Caesar, Cicero); TOROT's Old East Slavic and OCS shelf (birchbark
letters, chronicles including the Kiev Chronicle, Domostroj, Avvakum,
Afanasij Nikitin); UD treebanks adding Thomas Aquinas (ITTB, the largest
Latin lemma pool), Vedic Sanskrit, the Ruthenian (prosta mova) treebank
riding under `orv`, and — since the 2026-07-17 sync — the two Old Irish
glosses treebanks (St Gall Priscian DipSGG, Würzburg DipWBG; test-set-only
conversions, the UD side of the Celtic axis — §8l).

**Research uses:** any lemma-based query (find every inflected occurrence of
a word regardless of form); historical/comparative linguistics across the
five-way parallel NT — the single best alignment laboratory in the library;
Slavic diachrony from OCS to Middle Russian; morphology-driven stylistics;
training/evaluation data if the local inference cluster takes on tagging
(improvements §3.1 plans to project lemmas onto the other 90% of the corpus).

## 7. Aligned English translations (cross-cutting layer)

| | |
|---|---|
| **Category** | Not a source — an alignment capability spanning §§1–3 (and, since the SAA crawl, §8) |
| **Size** | 873 English editions / ~230,000 passages on the classical shelves |
| **Coverage** | perseus-greek 650, perseus-latin 181, first1k-greek 41 (+1 GRETIL stray); plus 8,911 ORACC `-en` translation documents / 50,406 passages (§8) |

The highest-numbered English edition per work is auto-selected; `show
--parallel` renders original and translation span-grouped, with coverage
labels when the translation's citation grain is coarser than the original
(`eng [:1.1 — covers :1.1–:1.32]`). The same mechanism now pairs cuneiform
tablets with their crawled running English (§8).

**Research uses:** makes the Greek/Latin shelves readable to non-specialists;
translation-studies comparisons; quick orientation before committing to a
close reading; teaching materials.

---

## 8. Cuneiform (ORACC)

| | |
|---|---|
| **Category** | Tablets and inscriptions: administrative/economic records, royal inscriptions, state letters, lexical lists — plus their aligned English translations |
| **Language** | Akkadian (`akk`, 6,261 docs), Sumerian (`sux`, 5,905), proto-cuneiform (`qpc`, 601), English translations (`eng`, 8,911), plus a scatter of Hittite, Hurrian, Ugaritic, Aramaic from the lexical lists |
| **Period** | Proto-cuneiform archaic tablets (late 4th millennium BCE!) through the Neo-Assyrian empire (7th c. BCE) |
| **Size** | Now 122,113 docs / 1,886,954 passages across 112 projects loaded (the growth is told below and in §8r); eight more projects are configured and fetched — the Royal Inscriptions of Assyria online 1–5, Sennacherib and Esarhaddon, and Edubba 10 (about 1,187 texts) — and load at the next rebuild. At the founding sync: 21,692 docs / 385,243 passages across 33 configured projects (30 carry documents — riao/ribo/dcclt-jena are catalog hubs with no corpus): the **complete State Archives of Assyria** (saao saa01–saa21 + saas2), rinap1 (Tiglath-pileser III), etcsri (Ur III royal inscriptions), rimanum (Old Babylonian archive), blms, and the dcclt lexical-list family (main + ebla/nineveh/signlists) |
| **Source** | `oracc` (Open Richly Annotated Cuneiform Corpus), license: **CC0/public domain** (read per-project from upstream metadata, never hardcoded); crawled translation prose CC BY-SA → per-document `attribution` override |
| **Metadata** | One passage per tablet line (`o.1`, `r.5` — the citable unit of Assyriology); transliteration as text; upstream **gold lemmatization** (citation form, normalization, English guide word, POS, per-grapheme logogram language) in annotations and `passage_lemmas` — 532k Akkadian/Sumerian lemma rows (akk 361k, sux 171k) searchable today; translit folding strips determinatives/sign-joins for search |

The founding dream: Nabu's own tablets. Fetched as per-project zips over
HTTP (the first non-git source; full attic/retention parity, TLS chain
vendor-fixed) from a menu of 144 public projects. The **English translation
layer** (P13-4/P14-4 two-stage crawl of the official per-text HTML
fragments) ships 8,911 `-en` sibling documents, so `show <tablet>
--parallel` renders SAA letters like the Homers — transliteration beside
the running English, line-aligned.

**Ten more projects, all CC0.** The latest wave brings the shelf to 112
projects: the royal inscriptions of Sargon II (`rinap/rinap2`) and of
Ashurbanipal and his successors Aššur-etel-ilāni and Sîn-šarra-iškun
(`rinap/rinap5`); the Babylonian Astronomical Diaries of Sachs and
Hunger's volumes 1 (652–262 BCE) and 3 (164–61 BCE) (`adsd/adart1`,
`adsd/adart3`); the Nineveh Medical Encyclopaedia from Ashurbanipal's
library (`asbp/ninmed`); the Old Babylonian Emesal liturgies — the
balaĝ, eršemma and eršahuĝa laments of the gala priests (`obel`); the
Early Dynastic lexical texts (`edlex`, its texts that `dcclt` already
carries left to `dcclt`); the Babylonian topographical texts — Tintir
= Babylon, the Götteradressbuch and the Canonical Temple List
(`btto`); Eleanor Robson's edition of the Sealand-period tablets
excavated at Tell Khaiber by the Ur Regional Archaeology Project
(`urap`); and the score and manuscripts of Ludlul bēl nēmeqi, the
Babylonian poem of the righteous sufferer (`cams/ludlul`) — each with
its English where the project gives one.

**The royal inscriptions of Assyria, whole.** Eight more CC0 projects
bring the shelf to 120: the Royal Inscriptions of Assyria online in
five parts, from the origins of Assyria to Tiglath-pileser III's
predecessors (`riao/ria1`–`riao/ria5`, the editions of Grayson's RIMA
volumes); the inscriptions of Sennacherib (`rinap/rinap3`) and of
Esarhaddon (`rinap/rinap4`), so that with the volumes already held the
Neo-Assyrian royal inscriptions run unbroken from Tiglath-pileser III
to the end of the empire; and the legal and administrative tablets
from the domestic wing of the North-West Palace at Kalhu
(`atae/edubba10`).

**Babylonian archives, the astronomers and the liturgies.** Eight more
CC0 projects bring the shelf to 128: the Babylonian Administrative and
Legal Texts, some three thousand records of the temples and families of
Uruk, Babylon and Sippar from the Neo-Babylonian kings to the Seleucids
(`balt`); the house rentals, sales and plots of the Babylonian cities
(`babcity`) and the archives of the priests of Borsippa (`borsippa`);
the rest of the Astronomical Diaries with the lunar, planetary and
goal-year texts (`adsd/adart2`, `adsd/adart5`, `adsd/adart6`); the
Sumerian disputations, Hoe and Plough, Winter and Summer, Bird and Fish
and the school dialogues, in their Old Babylonian manuscripts (`dsst`);
and the first-millennium Emesal liturgies, balag, eršemma and
eršaḫunga (`eisl`).

**The third millennium's archives.** Seven more CC0 projects of the
electronic Pennsylvania Sumerian Dictionary bring the shelf to 135: the
administrative tablets of the Early Dynastic I–II, IIIa and IIIb periods
(`epsd2/admin/ed12`, `ed3a`, `ed3b`), of the Old Akkadian empire
(`epsd2/admin/oakk`) and of the Second Dynasty of Lagash
(`epsd2/admin/lagash2`), every word lemmatized; the practical texts of
`epsd2/praxis`; and the
ePSD2 glossary of Emesal, the women's and lamentation-priests' register
of Sumerian (`epsd2/emesal`). Many of the same tablets are CDLI records
too; the Oracc copy is the lemmatized one.

**Small corpora.** Nine more CC0 projects bring the shelf to 144: the
Sumerian inscriptions and school texts of the Kassite kings (`ckst`);
the colophons of Ashurbanipal's library (`asbp/rlasb`); the glass-making
recipes of Assur and Nineveh (`glass`); the Standard Babylonian Etana
(`cams/etana`); the Akkadian Prayer Miscellany (`caspo/akkpm`); Old
Babylonian Sumerian literary tablets edited in Iraq 85 (`iraq/iraq85`);
manuscripts of the extispicy series Barûtu (`cams/barutu`); the Seleucid
kings' building inscriptions (`cams/selbi`); and one royal epic (`nere`).

**Research uses:** Assyriology proper (ration lists, year-names, royal
titulary, the full SAA state correspondence readable in facing English);
gold-lemmatized
Akkadian/Sumerian as the only professionally lemmatized shelves besides the
treebanks; comparative "epigraphic habit" studies alongside the papyri;
lexical-list traditions (dcclt) as the ancient world's own dictionaries —
including the multilingual lists that carry Hittite, Hurrian and Ugaritic
column entries.

## 8b. Biblical editions

| | |
|---|---|
| **Category** | Scripture editions serving the alignment hub (§9) |
| **Language** | Latin (`lat`), Greek (`grc`), English (`eng`), Biblical Hebrew (`hbo`) |
| **Size** | `vulgate`: 73 books / 35,809 verses (the complete Clementine canon, public domain). `sblgnt`: 27 books / 7,939 verses (SBL Greek NT, CC BY 4.0). `oshb`: 39 books / 23,213 verses (Open Scriptures Hebrew Bible, synced live 2026-07-18 — the complete Westminster Leningrad Codex with OSHM morphology and augmented-Strong's lemmas; text public domain, morphology CC BY 4.0). `eng-web`: 84 books / 37,624 verses (World English Bible, public domain — the readable English witness, P11-8). LXX: no separate source — Swete's Septuagint lives in First1K (§2) and is hub-wired |
| **Metadata** | Native book.chapter.verse citations (`urn:nabu:vulgate:jon:2.1`, `urn:nabu:oshb:gen:1.1`); every verse a hub-alignable ref. OSHB verses carry per-word morphology and both ketiv/qere readings (the *ketiv* in the stored text, the *qere* riding the token's annotations — the `reading` display mode shows the qere, docs/display.md); `hbo` text is stored byte-verbatim under the NFC exemption (Masoretic mark order is not NFC-stable — owner ruling 2026-07-18, architecture §3) |

With these aboard, the NT hub registers **fifteen witnesses** (Greek NT,
Vulgate, Gothic, Armenian, PROIEL Marianus, West-Saxon Gospels, SBLGNT,
Clementine, WEB English, the four CCMH OCS codices — §8e — and, since the
2026-07-13 Coptic sync, the Sahidic and Bohairic NT — §8f); `align "MARK
2.3"` attests fourteen of them (per-witness verse coverage stays honestly
fragmentary), and `align "GEN 1.1"` opens the OT axis — since the
2026-07-18 `oshb` sync a **four-legged** one (Masoretic Hebrew ↔
Septuagint ↔ Vulgate ↔ English).
Rahlfs' LXX was honestly blocked on CATSS license terms — recorded in
02-sources.

**Research uses:** textual criticism across traditions; Vulgate as the
bridge between the classical Latin shelf and medieval reception; the NT as
the densest multi-language alignment laboratory in the library.

## 8c. Reference shelf (dictionaries)

| | |
|---|---|
| **Category** | Scholarly lexica and reconstruction dictionaries — entries, not passages (own tables, own `nabu define` / `nabu etym` surfaces) |
| **Size** | **1,410,205 entries across 105 dictionary shelves library-wide** (2026-08-19 census; §8h–§8t and §8ae grew the rack past this section's founding set). The founding shelves: `lexica` — LSJ (Greek, 116,497) + Lewis & Short (Latin, 51,636) — plus **`bosworth-toller`** (Old English, 62,815, CC BY 4.0) + **`mw`** Monier-Williams (Sanskrit, 193,890, `nc`) + Wiktionary OCS (`wiktionary-cu`, 4,615) + Wiktionary Sumerian (`wiktionary-sux`, 2,499 — the sign card's sense lane, P68) + the `wiktionary-recon` shelves (28,736: the seven reconstruction shelves — Proto-Germanic 5,717, Proto-West Germanic 5,551, Proto-Slavic 5,431, PIE 1,905, Proto-Indo-Iranian 799, Proto-Italic 745, Proto-Balto-Slavic 491 — plus the three attested-Celtic extracts sga/mga/wlm, §8l) + the etymological witnesses synced 2026-07-14 (**IE-CoR** 4,981 cognate sets, **LIV** 305 verbal etymons, **de Vaan EDL** 2,860 etymons across two shelves — §8h) + the five **StarLing** bases (`starling`, 27,397 — §8j) + the three Slovenian historical dictionaries (`sl-lexica`, 139,405 — §8k) |
| **Metadata** | Folded-headword keying (diacritic-insensitive lookup, incl. æ/þ/ð→ae/th for Old English); betacode decoded; entry citations parsed and **resolved to in-catalog passages** where the cited work exists (μῆνις → Il. 1.1 as a live urn); glosses surface in `search --lemma` output; the reconstruction entries carry machine-readable **descendant trees** joined to attested gold lemmas (`dictionary_reflexes`) |

`nabu define λόγος` / `define virtus` / `define aethele --lang ang`, and
MCP `nabu_define` for AI-assisted reading. A leading `*` (`define *bogъ`)
scopes to the reconstruction shelves; `nabu etym` walks an attested lemma
up the proto-to-proto chain, and `nabu cognates` crosses that crosswalk
with the alignment hub (§9) — the comparativist loop closed on live data.
All of the Phase 16–17 extensions are **live** since the 2026-07-13 owner
syncs + rebuild, and the Phase-18 third-witness tier joined them at the
owner's 2026-07-14 syncs: the reflex crosswalk (`dictionary_reflexes`) now
holds **1,036,224 edges** across thirteen shelves, including
wiktionary-cu's own descendants sections (2,210 edges, the P16-5 rider),
Monier-Williams' Gk./Lat./Goth. comparanda (3,250 edges — a second etym
witness beside kaikki), and the new witnesses' 29,352 edges (§8h). The
P17-3 **multi-hop closure** (PIE \*per- → PBS → \*pьrstъ → chu/orv in one
walk) and the migration-010 **`borrowed`** flag with per-edge "(loan)"
rendering in `etym`/`cognates` are equally live. MW lookup rides the
SLP1↔IAST transcode (`define amsa` reaches aṃśa/aṃsa), with citation tiers
resolving RV./BhP. references to GRETIL urns at verse grain.

**Research uses:** the philologist's desk loop (passage → lemma →
definition → cited parallel passage) closed inside one tool; lexicographic
studies over the full entry set; comparative etymology from attested OCS,
Gothic, or Old English forms to their reconstructed roots and back down to
cognates the corpus actually attests.

## 8d. Old English

| | |
|---|---|
| **Category** | The OE axis (.docs/surveys/oe-survey.md — gitignored planning material): poetry corpus + gold treebank + dictionary (§8c) |
| **Language** | Old English (`ang`), ca. 700–1150, West-Saxon and Anglian dialects |
| **Size** | `aspr`: 349 poems / 30,550 lines — the complete six-volume Anglo-Saxon Poetic Records (Beowulf, Exeter Book, Junius, Vercelli, Paris Psalter, Minor Poems), CC BY-SA → `attribution`. `iswoc`: 5 prose+gospel texts / 2,536 gold-annotated sentences (Ælfric's Lives, Apollonius, Chronicles, Orosius, West-Saxon Gospels), CC BY-NC-SA → `nc` |
| **Metadata** | ASPR: canonical printed line numbers as citations (`urn:nabu:aspr:A4.1:1` = Beowulf line 1), Cameron/DOE record slugs; ISWOC: PROIEL-family gold lemma+morphology (24,822 `ang` lemma rows), verse-cited Gospel of Mark = an **alignment-hub witness** (`align MARK 2.3` renders the West-Saxon) |

All three OE sources live (synced + flipped 2026-07-11); Bosworth-Toller
holds 62,815 entries on the reference shelf (§8c) — `define --lang ang`
with æ→ae/þ,ð→th folding works.

**Research uses:** OE philology with canonical citability; comparative
Germanic (Gothic ↔ OE ↔ ON gap visible); the many-witness Mark (§8b) as a
Germanic-inclusive alignment laboratory; lemma-driven OE vocabulary study
bridged to Bosworth-Toller definitions.

## 8e. Slavic & Slovenian shelves

| | |
|---|---|
| **Category** | The Slavic axis (.docs/surveys/slavic-survey.md): OCS gospel manuscripts, the oldest Slovene text, Early Modern Slovenian print, pre-standardized Balkan Slavic |
| **Language** | Old Church Slavonic (`chu`), Bulgarian on the Church-Slavonic→Bulgarian continuum (`bul`), Slovenian incl. its historical stages (`sl`), plus the Freising translation layers (`lat`, `eng`, `ger`, `ita`, `pol`) and the damaskini English siblings |
| **Period** | ~1000 CE (Freising Manuscripts) through 1899 (IMP print) |
| **Size** | `ccmh`: 19 docs / 28,786 passages — four gospel codices in Helsinki-ASCII transliteration (Zographensis, Marianus, **Assemanianus**, **Savvina kniga**), CC BY → `attribution`. `freising`: 27 docs / 2,037 lines — the Brižinski spomeniki in three aligned transcription layers + five modern translations, CC BY-ND → `research_private` (the first MCP-default-excluded source). `goo300k`: 89 docs / 8,397 passages — **gold-annotated** Early Modern Slovenian (1584–1899), the `sl` gold-lemma shelf (214k lemma rows). `imp`: 658 docs / 404,897 passages — the silver-annotated IMP print corpus, the library's fourth-largest shelf by passages (the EDH inscriptions, §8g, edge past it by ~1,400). `damaskini`: 46 docs / 12,072 passages — 23 gold-annotated Balkan Slavic witnesses, 15th–19th c., plus their 23 English sibling translations (synced live 2026-07-17) |
| **Metadata** | CCMH: folio-line citations, hyphen-split words searchable whole; freising: per-layer parallel citation; goo300k/imp: CE year in the urn (`…:sigil-1584`) feeding the timeline (§9) — all 747 Slovene docs dated; damaskini: gold lemma + MULTEXT-East MSD, Norm/Origin document facets, TSV-header dates and places on the timeline |

The four CCMH codices join the alignment hub (witnesses 10–13 of the NT)
and are the substrate of `align REF --collate` — an apparatus per
(language, script) group, the Helsinki-ASCII codices collated verbatim against each
other, the Cyrillic Marianus beside them honestly uncollated (the fold
cannot bridge the two transcription systems). Wiktionary-OCS and the
reconstruction shelves (§8c) complete the axis: богъ → \*bogъ → PIE.

The `damaskini` shelf (Annotated Corpus of Pre-Standardized Balkan Slavic
Literature 1.1, CLARIN.SI, CC BY-SA → `attribution`; synced live
2026-07-17) opens the axis's southern continuation: 23 gold-annotated
damaskini and related witnesses of the 15th–19th c.
Church-Slavonic→Bulgarian continuum — among them ~10 independent
witnesses of Euthymius of Tarnovo's *Life of St. Petka* — each with a
full English sibling translation (`show --parallel` works), classified
honestly by the corpus's own Norm scheme (`chu` ×3 / `bul` ×20, the
deposit's own "Bulgarian" usage quoted in 02-sources row 60), with
dialectal Origin riding as document facets and the TSV-header dates
(1536–1860) on the timeline.

**Research uses:** OCS textual criticism with a live apparatus; Slavic
diachrony continued past the treebanks (§6) into Early Modern print *and*
down the Balkan vernacular line; multi-witness collation of the St. Petka
tradition; diachronic Slovene lexis over three centuries
(`vocab --by-century`); the Freising Manuscripts beside their OCS
near-contemporaries.

## 8f. Coptic (Coptic Scriptorium)

| | |
|---|---|
| **Category** | Literary Coptic: the complete Sahidic and Bohairic New Testaments, monastic and patristic prose, hagiography, apophthegmata — with gold lemmas |
| **Language** | Coptic (`cop`), Sahidic and Bohairic dialects |
| **Period** | Roughly 3rd–10th c. CE, the Christian-Egypt corpus |
| **Size** | 482 docs / 74,169 passages — 482 of the 483 upstream corpora aboard (P18-1 coverage pass; the one remainder is an honest quarantine) |
| **Source** | `coptic-scriptorium` (Coptic Scriptorium, release v6.3.0, TT parser family), license: CC BY per document with source class `nc` (most-restrictive-wins) |
| **Metadata** | Upstream **gold lemmatization** — **233,020 `cop` lemma rows**, gold-lemma language **#15**; language-of-origin loan tags (the Greek layer inside Coptic); Wikification entities; manuscript-timeline rows (340 dated documents) |

Synced and flipped by the owner 2026-07-13 (the first sync attempt's unzip
failure re-run clean; P18-1 then lifted coverage from the initial 188
documents to 482). The Sahidic and Bohairic NTs attest in the alignment
hub as witnesses #14 and #15 (§8b), and `cop` — previously the library's
largest language with zero tooling — now joins `search --lemma`, `vocab`,
and the loan-layer questions the etym shelf asks.

**Research uses:** Coptic philology with gold lemma search; Sahidic ↔
Bohairic dialect comparison over the same verses (the hub renders both);
the Greek-loan stratum of Coptic as data; continuity with the 2,063
documentary Coptic papyri (§4) across the literary/documentary line.

**The epigraphic belt (2026-10-18).** Three corpora that opened
scripts the library had never held. `ig-cyprus` — the Berlin academy's
IG XV 1,1, the Cypriot syllabary fascicle (ed. Karnava/Perna with
Egetmeyer, 2020): 593 inscriptions from Amathus, Kurion and Marion —
Arcadocypriot Greek in the syllabary, Eteocypriot, and bilinguals —
with the editors' alphabetic transcriptions and German translations
(982 documents / 1,680 passages; CC BY 4.0, each record linking back
to its edition page). `damos` — Federico Aurora's Database of
Mycenaean at Oslo, the complete Linear B corpus: 5,890 tablets,
sealings, labels and inscribed stirrup jars from Knossos, Pylos,
Thebes, Mycenae and ten smaller sites, at the edition's own line
grain with series, scribal hands and findspots (14,421 passages;
CC BY-NC-SA). `ociana` — the Khalili Research Centre's Online Corpus
of the Inscriptions of Ancient North Arabia: 36,794 Safaitic,
Hismaic, Dadanitic and Taymanitic inscriptions with translations and
21k findspot coordinates, held under the archive's private-study
terms (local research only, never served or published onward).

## 8g. Latin inscriptions (EDH)

| | |
|---|---|
| **Category** | The third documentary genre: epitaphs, dedications, honorific and building inscriptions, milestones, instrumentum — the Roman epigraphic habit |
| **Language** | Latin (`lat`, 80,561 docs), Greek (`grc`, 1,290 — the bilinguals), plus 5 `und` (exotic-language residue, coded honestly; split as of the 2026-07-14 census — the P23-3c quarantine-recovery re-parse added 25 docs since) |
| **Period** | Roman Republic through Late Antiquity, empire-wide — provinces from Britannia to Arabia |
| **Size** | 81,881 docs / 406,306 passages — the largest shelf by documents (48% of the library; counts as of 2026-07-17) |
| **Source** | `edh` (Epigraphic Database Heidelberg), license: `attribution` (CC BY-SA 4.0); **`sync_policy: frozen`** — upstream archived 2021, this is a one-shot preservation snapshot (27 quarantines, triaged at gate 18: 26 lb-less inscriptions carried to P19, 1 malformed upstream XML, all baseline-anchored) |
| **Metadata** | The library's first **genre facets** (migration 009): `document_facets` live at **256,518 rows** (genre/province/material/object_type, `?`-certainty preserved in `raw`) behind `search --type/--province/--material`; **81,416 dated documents** on the timeline (§9); persons prosopography in `metadata_json`; Leiden ⟦…⟧ rendering for every `del`; `fuzzy_index: true` |

Synced and flipped by the owner 2026-07-13. Inscriptions beside papyri
(§4) and tablets (§8) complete the documentary triangle, and the facet
axes make the epigraphic habit queryable: `search --type epitaph
--province Britannia --material marble` composes with the date/place
filters.

**Research uses:** Latin epigraphy proper (formulae, titulature, careers);
provincial and social history by facet (genre × province × material);
onomastics and prosopography at empire scale; the epigraphic habit as a
quantitative object; fragment search (`--fuzzy`) over damaged stones.

## 8h. The etymological witnesses — IE-CoR, LIV, EDL (synced live 2026-07-14)

The three Phase-18 adapters were synced and flipped live by the owner on
2026-07-14; every number below is a live catalog count:

- **`iecor`** — IE-CoR (lexibank/iecor v1.2.1, CC BY 4.0, sha-pinned
  immutable Zenodo DOI): the expert-curated Indo-European cognacy matrix
  as a dictionary shelf — **4,981 cognate-set entries** under the
  collective `ine` tag / **26,325 reflex rows** (2,308 loan-flagged,
  feeding `borrowed`); 143 language notes accreted as `iecor` sections in
  the local-language dossiers (§8i) — the dossier shelf's first
  programmatic writer. An independent third etymological witness beside
  kaikki and MW: `etym срьдьцє` now reaches \*k̑erd- on the IE-CoR card
  with grc καρδία ~ lat cor ~ got hairto and live attestation counts.
- **`liv`** — LIV-LOD (CIRCSE/LiLa, CC BY-SA 4.0 with publisher
  permission): **305 PIE verbal etymons** with verbal stem types in the
  entry bodies / **374 reflex edges**; first user of the lila-ttl
  (Turtle) parser family.
- **`edl`** — de Vaan, *Etymological Dictionary of Latin* (CIRCSE/LiLa LOD
  skeleton, CC BY-NC-SA → `nc`, MCP-default-served with its label, never
  redistributed): **2,860 etymons across two shelves** (`edl-ine-pro`
  1,394 + `edl-itc-pro` 1,466) / **2,653 reflex edges** — the lat →
  Proto-Italic → PIE Leiden chains beside kaikki's.

## 8j. The StarLing etymological bases (`starling`, synced live 2026-07-17)

| | |
|---|---|
| **Category** | The Moscow-school etymological databases (StarLing / Tower of Babel, starlingdb.org) as five dictionary shelves — the Pokorny family complete |
| **Size** | **27,397 entries**: `starling-pokorny` — Pokorny's *Indogermanisches Etymologisches Wörterbuch*, all 2,222 roots with full Material/References apparatus; `starling-piet` — Nikolayev's Walde-Pokorny-based PIE database, 3,291 etymologies with per-branch reflex columns; `starling-vasmer` (`rus`) — Vasmer's etymological dictionary of Russian, Trubachev edition, 18,239 entries; `starling-germet` (`gem-pro`) — the Common Germanic database, 1,994 etymologies; `starling-baltet` (`bat-pro`) — the Baltic database, 1,651 |
| **Source** | One 6.2 MB `IE.exe` package, decoded by the table-driven `starling-dbf` parser family (dBase III + StarLing font-shift encoding, byte meanings from the vendored official tables, never guessed) |
| **License** | `attribution` — a written grant (G. Starostin, 2026-07-15: "free for anybody to use for any purposes as long as the source is properly acknowledged"), with per-base compiler credit carried verbatim in the manifest and rendered on every `define`/`etym`/MCP surface, and the compiler's caveat (individual reconstructions, not always the consensus view) riding with it |

The piet/germet/baltet reflex columns mint reflex rows (germet's Gothic
and Old English columns join the gold-attestation counts), the
pokorny⇄piet crosslinks are preserved both ways, and `define сигать`
reaches the Vasmer article — with `etym` falling back to the same lookup
when the reconstruction crosswalk has no path (the P24-2 coordination).

**Research uses:** the classical Pokorny apparatus beside the modern
witnesses (IE-CoR, LIV, de Vaan — §8h) on one desk; Vasmer as the Slavic
etymological reference the axis lacked; branch-level Germanic and Baltic
comparanda joined to attested corpus forms.

## 8k. Slovenian historical dictionaries (`sl-lexica`, synced live 2026-07-17)

| | |
|---|---|
| **Category** | The Slovenian historical dictionary shelf (ZRC SAZU via CLARIN.SI), three dictionaries on one source |
| **Size** | **139,405 entries**: `pletersnik` — Pleteršnik's *Slovensko-nemški slovar* (1894–95), 103,185 entries, THE reference dictionary of older Slovenian with toneme-accented headwords and German glosses; `jsv` — the dictionary of Janez Svetokriški's Baroque sermon lexis (1691–1707), 8,461 entries with verbatim Bohorič-orthography attestation quotes; `besedje16` — the complete word inventory of 1550–1603 Slovenian print, 27,759 entries with per-word attestation sigla of the editions |
| **License** | All three CC BY 4.0 verbatim → `attribution` (frozen CLARIN.SI deposits; parser family `zrc-xml`) |

Headwords are keyed on the unaccented form, so `define abeceda` lands on
the toneme entry `abecę̑da`, and — the point of the shelf — Pleteršnik's
headwords match goo300k's modernized gold lemmas (§8e): the
gold-lemma→dictionary loop that LSJ closed for Greek now closes for `sl`.
Besedje16's sigla (TA 1550, DB 1584…) name the very editions goo300k/IMP
hold as documents.

**Research uses:** diachronic Slovene lexicography 1550–1899 on one desk;
gloss-carrying `sl` lemma search; earliest-attestation questions at word
grain; Baroque sermon lexis with in-context quotations.

## 8l. The Celtic axis (`corph`, `riig`, `ogham`; synced live 2026-07-17)

| | |
|---|---|
| **Category** | The library's newest language axis (.docs/surveys/celtic-survey.md): Early Irish gold annotation, Gaulish and Primitive Irish epigraphy, plus dictionary and treebank riders |
| **Language** | Old/Early Irish (`sga`), Gaulish (`xtg`, Gallo-Greek and Gallo-Latin scripts), Primitive Irish (`pgl`, real Ogham codepoints), with Latin companions and Pictish/Old Norse rarities coded honestly |
| **Size** | `corph`: 76 docs / 17,942 passages — CorPH / Corpus PalaeoHibernicum (ERC ChronHib, Maynooth; MIT → `attribution`): 7th–10th-c. texts (Annals of Ulster, Vita Columbae, Blathmac, the Milan/St Gall/Würzburg gloss corpora, law, poetry, computus) with 136,559 gold-lemmatized tokens — **the first `sga` gold lemmas**. `riig`: 477 docs / 1,323 passages — RIIG (ANR, Ausonius/Bordeaux; CC BY 4.0 in-file → `attribution`): 428 Gaulish inscriptions with per-editor readings, morphosyntax, dated findspots, and French sibling translations; **`riig-glossary`** — the 1,599 Gaulish word forms the RIIG editors discuss in their commentary, read a second time as a dictionary shelf: each form with the part of speech they tag and the gloss they give in guillemets (« a offert, a dédié »), and the inscriptions that discuss it — the edition's commentary glosses, not a dictionary, adding no text. `ogham`: 834 docs / 1,053 passages — OG(H)AM / Ogham in 3D v2.0 (DIAS/Maynooth): ~500 ogham stones in real Ogham codepoints with transliteration/roman sibling layers; **license conflict held at the restrictive reading → `nc`** (site says BY-NC-SA, in-file records say CC BY 4.0; clarification email pending, relabel on reply) |
| **Metadata** | CorPH: per-token language and dil.ie headword keys (→ links-journal reference edges — the eDIL bridge), ChronHib text dates on the timeline; RIIG: signed-year `origDate` + WGS84 findspots on the timeline, RIG print-corpus concordance as reference edges; ogham: dil.ie word links, logainm.ie place ids, CIIC/CISP concordances |

The axis's riders land elsewhere in the library: the three attested-Celtic
kaikki extracts (`wiktionary-sga`/`-mga`/`-wlm`, 8,097 entries on the
`wiktionary-recon` source — §8c) and the two Old Irish UD glosses
treebanks (§6). Together they light Proto-Celtic reflex attestations, the
piet CELT column's context, and IE-CoR's `sga` variety.

**The St Gall Priscian glosses.** `stgall-priscian` — the digital
edition (v2.1, 2023) by Rijcklof Hofman, Pádraic Moran and Bernhard
Bauer of the glosses in St Gallen, Stiftsbibliothek 904, Priscian's
grammar copied by Irish scribes in AD 850–1: every Latin and Old Irish
gloss and construe mark on the manuscript's 239 pages, each with its
glossed Priscian word and line, English translations of the Old Irish,
the Thesaurus Palaeohibernicus reference, the gloss typology and a
word-by-word Old Irish analysis that lands as gold `sga` lemmas (239
documents / 13,395 glosses by dump census — 3,524 Old Irish, 9,871
Latin; MIT, the editors credited). CorPH carries the same Old Irish
glosses in ChronHib's edition; this shelf is the whole commentary.

**Research uses:** Early Irish philology with gold lemma search; the
Continental Celtic epigraphic record beside the insular one (RIIG's
Segomaros dedication against the Kerry stones); ogham palaeography with
layer-aligned transliterations; Celtic comparanda joined to the
reconstruction shelves.

## 8m. The Indic expansion (`dcs`, `sarit`, `suttacentral`; synced live 2026-07-18)

| | |
|---|---|
| **Category** | Three shelves that widen the Indic axis beyond GRETIL (§5): gold-lemmatized Sanskrit, scholarly TEI editions, and the Pali Tipiṭaka |
| **Language** | Sanskrit (`san` — Devanagari and IAST surfaces, both reachable from IAST queries via the Deva→IAST search fold), Pali (`pli`, roman script) plus the Patna Dhammapada's Prakrit (`pra`), with aligned English siblings on `suttacentral` |
| **Size** | `dcs`: 15,741 docs / 753,093 passages — Digital Corpus of Sanskrit (Hellwig; CC BY 4.0 → `attribution`): 270 texts in gold chapter files, ~5.46M words with human-verified sandhi splitting, lemmatization and morphology — **the first gold Sanskrit occupant of the lemma index** (deliberately unmerged with `ud/sanskrit-vedic`'s same-material treebanks: two honest witnesses at different grains). `sarit`: 78 docs / 345,601 passages — SARIT scholarly TEI editions (censused per-file: BY-SA + one MIT, zero NC → `attribution`): ~60 works GRETIL lacks, incl. a complete **Mahābhārata in the Southern Recension** (Kumbakonam — not the vulgate MW cites, so no MW joins promised on it); 5 quarantines = the documented parse floor. `suttacentral`: 12,022 docs / 654,974 passages — SuttaCentral bilara-data (license read per publication from the repo's own records: overwhelmingly CC0): the whole Tipiṭaka in roman-script Pali (Mahāsaṅgīti) with translator-picked English siblings riding the same segment ids (the ORACC precedent) |
| **Metadata** | DCS: per-token gold lemmas and morphology feeding `search --lemma` and `define`'s attested counts; SARIT: 41/83 files carry a native Devanagari surface, kept canonical while the search layer folds; SuttaCentral: segment-id citations (`urn:nabu:suttacentral:mn1:1.1`) with `--parallel` English |

Together with GRETIL these put the Sanskrit shelf past **1.8M passages**
with three independent witnesses of the tradition — a breadth corpus (§5),
a gold-annotation corpus, and critical editions — plus the canon of a
second Indic language beside them.

**Research uses:** lemma-true Sanskrit search at scale (gold counts,
never guesses); commentary and recension comparison (Southern vs. vulgate
Mahābhārata); Pali–Sanskrit comparative work in one library; Buddhist
studies with segment-aligned translations.

## 8n. The Greek silver layer (`diorisis`, synced live 2026-07-18)

| | |
|---|---|
| **Category** | Lemmatized second editions of the Greek canon — the library's **first silver source** (P26-0 tier contract: machine-produced annotation, every count labeled `[silver]`, never presented as gold attestation) |
| **Language** | Ancient Greek (`grc`), Homer to early Byzantium |
| **Size** | 764 docs / 502,865 passages — the Diorisis Ancient Greek Corpus (Vatri & McGillivray 2018, sha256-pinned figshare artifact; in-file CC BY-SA → `attribution`): ~10.2M words tokenized, lemmatized and morphologically analyzed. 53 Septuagint files (Rahlfs lineage, CATSS-encumbered) are excluded by rule at discovery — the skip is censused in every sync line |
| **Metadata** | Per-token automatic lemmas and morphology; 806/809 works are provenance-distinct second editions of texts already held (742 Perseus, 102 First1K) — deliberately unmerged witnesses; the value is the lemma layer at scale |

**Research uses:** lemma search across the whole Greek canon where the
gold treebanks (§6) cover only samples; frequency and collocation studies
at corpus scale with honest `[silver]` labels; edition-vs-edition checks
against the Perseus/First1K copies of the same works.

## 8o. The Egyptian axis (`aes`, `aed`, `tla-hf`, `ccl`; synced live 2026-07-18)

| | |
|---|---|
| **Category** | Three millennia of Egyptian in one axis: the TLA/BBAW corpus snapshot, its dictionary, the official demotic/Late Egyptian freshness channel, and the Coptic lexicon bridge |
| **Language** | Egyptian in Unicode transliteration (`egy`, Old Kingdom through Roman), with aligned German (`ger`/`deu`) translation siblings; Coptic (`cop`) on the dictionary end |
| **Size** | `aes`: 13,026 texts / 101,793 sentences (+ 12,985 `-de` siblings) — Pyramid Texts, Book of the Dead, Amarna, Sinuhe and the sawlit literary canon, medical papyri, letters, tomb and rock inscriptions across 16 subcorpora, ≈779k gold lemma tokens (CC BY-SA 4.0). `aed`: 35,052 dictionary entries whose ids ARE the corpus's lemma ids — `define` resolves an AES lemma directly. `tla-hf`: 13,383 demotic + 3,606 Late Egyptian sentences (the only bulk demotic anywhere; corpus v18/v19, 2023–24) with German on every sentence. `ccl`: the Comprehensive Coptic Lexicon (11,284 entries, CC BY-SA) + the ORAEC CC0 crosswalk minting `etymology` edges — the 3,000-year lemma chain (ⲕⲁϩ ← qꜣḥ ← qh) |
| **Metadata** | Gold lemmatization throughout `aes` (`search --lemma nfr`); hieroglyphs/MdC/Gardiner encodings riding token annotations; conventional Egyptological period envelopes + findspots on the timeline; the AED root network (`show urn:nabu:dict:aed:tla866216` walks *nfr*'s 56 derivatives) |

**Research uses:** Egyptology with lemma-true search from the Pyramid
Texts to demotic contracts; dictionary-resolved reading of any sentence
(`show --parallel ger`); the egy↔cop diachronic bridge once `ccl` syncs
(Refubium outage pending); daily-life corpora (medicine, letters, beer
accounting) through the German layer.

## 8p. Pre-Roman Italy & Sicily (`open-etruscan`, `larth-etp`, `ceipom`, `itant`, `sabellic-loans`, `lexlep`, `lexlep-words`, `tir`, `isicily`; synced live 2026-07-18)

| | |
|---|---|
| **Category** | The whole pre-Roman epigraphic map of Italy and Sicily — seven fragmentary languages, most of them in their only machine-readable form |
| **Language** | Etruscan (`ett`), Oscan (`osc`), Umbrian (`xum`), Faliscan (`xfa`), Venetic (`xve`), Messapic (`cms`), South Picene (`spx`), archaic Latin, Lepontic/Cisalpine Gaulish (`xlp`/`xcg`), Raetic (`xrr`), Sicel (`scx`), Elymian (`xly`), Sicilian Punic and Mamertine Oscan |
| **Size** | `open-etruscan`: 8,047 docs — 6,248 Etruscan inscriptions + English siblings (CC BY, with the ETP scholarly glossary `larth-etp`, 1,122 entries). `ceipom`: 3,871 texts / 5,303 sentences — the lemmatized, dated, geolocated pre-Roman-Italy database incl. the Fibula Praenestina, Duenos and the complete Iguvine Tables (CC BY-SA). `itant`: 1,160 docs — 501 Oscan + 9 Lepontic critical editions with English/Italian siblings (nc). `sabellic-loans`: 85 curated Latin←Sabellic loan entries (`etym pompeii`). `lexlep`/`lexlep-words`: 494 Cisalpine inscriptions + the 627-word Lepontic lexicon with its 203 morpheme pages (nc). `tir`: 389 Raetic inscriptions — the corpus of record (nc, at the editors' request), with its word and morpheme lexicon `tir-words` (165 entries). `isicily`: 5,074 docs / 15,369 passages of Sicilian epigraphy across all languages (CC BY) |
| **Metadata** | Signed-year datings and findspots feeding the timeline at the next rebuild; script facets (eight native alphabets); Trismegistos/Imagines Italicae/EDH concordance edges; per-token lemmas and `Classical_Latin_equivalent` bridges on `ceipom`; morphemic analyses on the Lepontic lexicon |

**Research uses:** comparative Italic philology beside the Latin shelves;
Etruscan reading with a dictionary (`define avil`); loan-flagged
etymological chains from Rome's neighbors (`etym rufus`); epigraphic
habit studies across alphabets and centuries; the Sicilian fragmentary
languages (Sicel, Elymian) in their only digital home.

## 8q. The Hebrew shelf (`hebrew-lexicon`, `sdbh`, `sefaria`, `bhsa`, `dss`, `iip`; synced live 2026-07-18, flipped 2026-07-19)

| | |
|---|---|
| **Category** | The Hebrew Bible and Second Temple axis around the P26-3 Masoretic shelf (`oshb`, §8b): two dictionaries, the Aramaic column, the syntax witness, the Scrolls, and the epigraphy |
| **Language** | Biblical Hebrew (`hbo`) and Aramaic (`arc`) — both byte-verbatim under the NFC exemption — plus the epigraphic mix (Greek/Latin/Phoenician/Syriac on `iip`) |
| **Size** | `hebrew-lexicon`: 21,144 entries in two shelves — 9,299 augmented-Strong entries (the exact ids OSHB lemmas carry: `define` resolves any OSHB lemma directly, 100.000% join) + the 11,845-entry BDB outline with print-page anchors. `sdbh`: 7,932 UBS semantic-dictionary entries with domains and 260,813 verse-level scripture refs (CC BY-SA). `sefaria`: 103 Targum documents / 57,095 passages (Onkelos, Jonathan, the Writings targums — per-version license gate; unlicensed versions excluded by rule). `bhsa`: 39 books / 23,213 verses with full ETCBC clause/phrase syntax, ketiv-qere hybrid and per-lexeme glosses (nc). `dss`: 1,001 scrolls / 500,995 words / 1.43M signs — Abegg's transcriptions under his own CC BY-NC grant, text-critical flags intact. `iip`: 5,499 inscriptions of Israel/Palestine, ~500 BCE–640 CE, densely dated (nc) |
| **Metadata** | The `ot` alignment hub runs six-legged (MT ×2 ↔ LXX ↔ Vulgate ↔ English ↔ Onkelos — `align "GEN 1.1"`); BHSA constituency spans are the library's first syntax annotations; DSS clusters carry correction/erasure/reconstruction degrees verbatim; IIP's timeline lights at rebuild |

**Research uses:** Masoretic philology with a real dictionary chain
(lemma → augmented Strong's → BDB page); semantic-domain study over the
whole Tanakh; Targum-beside-MT reading; clause-level syntax queries; the
Scrolls beside the codices for textual criticism; the epigraphic record
of the same land and centuries. Rabbinic literature proper is a future
campaign — the Targums are its first bridgehead.

## 8r. The Ancient Near East (`tlhdig`, `cdli`, `ebl`, `cuc`, `peshitta`, `syriac-corpus`, `etcsl` + the `oracc`/`ud` expansions; synced live 2026-07-19, flipped 2026-07-19)

| | |
|---|---|
| **Category** | The cuneiform world beyond ORACC, plus the Iranian flank and the Syriac millennium — Phase 31 |
| **Language** | Hittite (`hit`) at corpus scale, Sumerian/Akkadian mass (`sux`/`akk`), Ugaritic (`uga`, new axis language), Classical Syriac (`syc`), Old Persian (`peo`) and Elamite (`elx`) via the Achaemenid trilinguals, Eblaite (`xeb`), proto-cuneiform (`qpc`) and proto-Elamite at CDLI |
| **Size** | `tlhdig`: 23,486 Hittite manuscripts / 402,195 lines — >98% of published fragments, candidate morphology at silver (72.6% disambiguated mints lemmas). `cdli`: 353,156 artifacts / 2,186,961 passages — 135,201 C-ATF transliterations + the whole catalog as metadata-only documents with period/provenience/collection axes. `ebl`: 23,288 Fragmentarium fragments / 325,728 lines with inline English, 79.9% carrying CDLI cross-links (nc pending the license-discrepancy email). `oracc` grew 33→38 projects to 104,722 docs / 1,588,133 passages (ario + the four ePSD2 corpora incl. the Ur III administrative mass). `cuc`: 455 tablets (KTU and Ras Ibn Hani) / 9,390 lines with a per-sign cuneiform lane, Ugaritic plus its Hurrian and Akkadian lines (nc). `peshitta`: 65 books / 31,341 verses (nc). `syriac-corpus`: 632 TEI documents / 134,726 passages (CC BY per file). `etcsl`: 775 documents / 42,577 passages — 394 hand-lemmatized composites + 381 English prose siblings (nc). `ud` grew to 12 treebanks (+HitTB gold Hittite, +the two Perseus conversions) |
| **Metadata** | The `ot` hub runs seven-legged (the Peshitta the Syriac leg, versification measured Masoretic); the CDLI timeline (329,948 period-parsed rows) stretches the library from Uruk IV to the Achaemenids; eBL→CDLI and ETCSL↔ePSD2 reference edges cross-link the shelf; the starling Anatolian reflex columns light against TLHdig (205/306 HITT keys join) |

**Research uses:** Hittitology at fragment scale with honest silver
labelling; Assyriology across the whole catalogued artifact space —
proto-cuneiform and proto-Elamite have their only machine-readable home
here; Sumerian literature in two deliberately unmerged scholarly
editions; Ugaritic epic beside the Hebrew shelf; the Peshitta beside six
other OT witnesses; a millennium of Syriac prose. The two silver-tier
corpora never contaminate gold lemma search — `--gold-only` excludes
them, and every hit carries its tier label.

**`mtaac`** — the MTAAC gold corpus (Machine Translation and Automated
Analysis of Cuneiform Languages: Christian Chiarcos, Ilya Khait, Émilie
Pagé-Perron, Niko Schenk and colleagues): Sumerian texts of the Third
Dynasty of Ur (about 2100–2000 BCE) on CDLI's transliterations,
annotated word by word — dictionary form with English guide word,
segmentation into stem and grammatical morphemes, and a tag for case,
person, number and the verbal prefixes. 371 administrative records
(receipts, loans, accounts of grain, flour, animals and labour) are
annotated by hand; about 600 royal and seal inscriptions carry the hand
annotation of the Electronic Text Corpus of Sumerian Royal Inscriptions
(Gábor Zólyomi and colleagues), carried onto the CDLI text (977 texts /
10,461 passages; most of the tablets are also held in `cdli` and
`oracc`). CC0; credit the MTAAC contributors and ETCSRI.

## 8s. The Sino axis (`oncoj`, `oncoj-lexicon`, `baxter-sagart`, `tshet-uinh`, `unihan`, `edrdg`, `hdic` + the `ud`/`wiktionary-recon`/`suttacentral` expansions; flipped live in the full rebuild 2026-07-20 — `hdic` alone still held disabled pending the LICENSE-file ruling)

| | |
|---|---|
| **Category** | Classical Chinese through historic Japanese — Phase 32, the owner's Far Eastern axis |
| **Language** | Literary Chinese (`lzh`), Old/Middle Chinese reconstruction lanes (`och`/`ltc`), Old Japanese (`ojp`), with modern `jpn` reading/gloss backstops |
| **Size** | `ud` +2 treebanks: UD_Classical_Chinese-Kyoto (86,239 gold sentences / 433,169 tokens — Analects, Mencius, Liji, Chuci, Tang poetry) + TueCL. `suttacentral` +326 docs: the 272 Taishō Āgama roots already held (scope flip, zero fetch) + 54 Patton English siblings, CC0 verbatim — plus the parallels graph as ~195k reference edges (4,788 both-ends-minted today; the pli↔lzh axis). `oncoj`: 4,991 texts — the complete Man'yōšū and all OJ poetry, line grain, man'yōgana riding annotations (annotation CC BY 4.0). `oncoj-lexicon`: 5,868 ojp entries (99.8% of corpus token lemmas resolve). `baxter-sagart`: 4,959 rows → och+ltc lanes (CC BY via the wayback-preserved grant). `tshet-uinh`: the 廣韻 critical edition, 25,336 character-position entries (CC0), 校本 apparatus honest. `unihan`: 65,092 codepoints (Unicode License V3). `edrdg`: KANJIDIC2 + JMdict, 231k entries (CC BY-SA, nightly upstream). `hdic`: five Heian character-dictionary databases, 96,414 entries (BY-SA per file — LICENSE-file contradiction journaled, owner ruling pending). `wiktionary-recon` +2 extracts: ojp (532) + zh (323,840 — MC + dual OC reconstructions) |
| **Metadata** | The Sinoxenic bridge is character-keyed joins: KANJIDIC2→Unihan 99.5% by codepoint, HDIC→Unihan 95.9–99.9% per database; the Kyoto treebank is built on Kanripo texts (the P33 crosswalk); ETCSL-style two-witness honesty holds for B-S-beside-kaikki reconstruction systems |

**Research uses:** Classical Chinese with gold morphology; the Kālāma
Sutta beside its Madhyama-āgama parallel through the parallels graph;
the Man'yōšū lemma-searchable with its own lexicon; a character's
journey from Old Chinese reconstruction through Qieyun phonology to
its go-on/kan-on Japanese readings — the axis the bridge shelves exist
to serve. Kanripo (the 9,355-text Chinese library) and CBETA (the
Taishō canon) are the planned P33 continuations.

## 8t. The Chinese libraries (`kanripo`, `cbeta`, `tls`; flipped live in the full rebuild 2026-07-20, which made `lzh` the then-largest language — 15.9M passages today, second behind `ara`)

| | |
|---|---|
| **Category** | The Sino axis's bookshelf — Phase 33: the two great Chinese text libraries and the concept lexicon |
| **Language** | Literary Chinese (`lzh`) at library scale; Old Chinese (`och`) concept/word shelves |
| **Size** | `kanripo`: nabu's first many-repo source — waves 1+2 = KR1 classics + KR2 histories + KR3 masters + KR4 belles-lettres, 3,569 catalog ids / 3,512 repos / ~1.7 GB, catalog-driven shallow fetches with polite pacing and a resumable per-text ledger; editions are git branches (master = base edition); citation grain text:juan:leaf-side from the mandoku page anchors; org-level CC BY-SA grant (confirmed by the maintainer in writing by email, 2026-07-20). `cbeta`: the Taishō (T, 2,471 files / 816 MB) + Xuzangjing (X, 1,236 / 645 MB) in CBETA's TEI — the Taishō citation (page-register-line) rides free from the lb milestones; CC BY-NC-SA per the canon-level gate, the four Category B corpora refused by rule; all 272 held lzh Āgamas map into T. `tls`: the Thesaurus Linguae Sericae concept net as two och dictionaries — 3,018 concepts + 20,163 word superEntries (100% concept-linked), membership inverted from the words dir; CC BY-SA (the README badge discrepancy recorded) |
| **Metadata** | Producer #8 links the Kyoto treebank to its Kanripo source texts (all 936 treebank documents carry KR-ids; 44% resolve at wave 1, 56% more at wave 2); KR5 shipped as wave 3 (P37-1: the witness-overlay parser; owner sync pending — see §8u); the TLS attestation lane SHIPPED (P34-4): 189K sense-level dictionary_citations resolving into kanripo at page/document grain — 80.2% of KR-shaped citations resolve at the settled census (2026-07-21), +5.6% more the day the KR5 sync lands |

**Research uses:** the Analects readable beside its gold treebank
annotation and its TLS concept net; the Taishō canon at scholarly
citation grain with the Āgama parallels pointing in; dynastic histories
and the literary anthologies at page grain — the open ctext.org
substitute, on the researcher's own disk.

## 8u. The character desk & the Sino instruments (`babelstone-ids`, `kradfile`, `kr-gaiji` + the KR5 Daozang wave; Phase 37, 2026-07-21 — shelves await the owner-fired first syncs)

| | |
|---|---|
| **Category** | The largest shelf gets its instruments: character-structure search, the variant fold, gaiji rendering, and the Daozang |
| **Language** | Literary Chinese (`lzh`), Old Chinese (`och`) headwords, Japanese kanji (`ja` desk data) |
| **Size** | `babelstone-ids`: Andrew West's Ideographic Description Sequences — 97,680 characters at Unicode 16.0, public-domain dedication verbatim in the file, one 3.1 MB fetch (supersedes the GPL-encumbered cjkvi-ids, ruled OUT). `kradfile`: the EDRDG component→kanji index (the file Jisho itself searches) — 6,355 kanji under the same CC BY-SA licence document as KANJIDIC2/JMdict. `kr-gaiji`: a feature-module row (no documents) — the Kanripo gaiji map censused whole: 5,254 refs / 1.75M occurrences, 972 refs (36.4% of occurrences) map to real codepoints and resolve in `--display reading`; the rest render an honest ⬚ with a counted footer. KR5 道 the Daozang: 1,663 catalog ids / 1,660 repos / ~84 MB join the kanripo `classes:` via the witness-overlay parser (DZJY repos transcribe the CK-KZ witness edition; its page anchors are the citable structure) |
| **Metadata** | `nabu char 棄` — the character card: radical + strokes (unihan kRS*), IDS decomposition, components, variants, readings from kun/on through Mandarin and Korean, and the diachronic column no dictionary site offers — Old Chinese (Baxter-Sagart), Qieyun (tshet-uinh), Heian lexicography (hdic), TLS senses with classical attestations, corpus counts. `search --radical N / --strokes A-B / --char-component 木` — explicit character-structure modes, never mixed into text search. The trad/simp/z variant fold (6,050 unihan-derived pairs, semantic variants refused) folds 說/説/说 to one search skeleton; the ~13M-passage lzh re-derive rides the owner's next incremental rebuild |

**Research uses:** a character looked up once and answered across four
millennia of use — structure, sound, and attestation on one card; simplified-
script queries reaching the traditional-script corpus; the Daozang at witness
page grain beside the Buddhist and Confucian canons.

## 8v. The Japanese reading desk (`aozora`; synced live 2026-07-21)

| | |
|---|---|
| **Category** | The Japanese public-domain library: Aozora Bunko's volunteer-digitized corpus — Meiji-and-later literature with a thin classical tail (Kojiki, Tosa Diary, Hōjōki as modern critical editions) |
| **Language** | Japanese (`jpn`; ~2,285 works preserve kyūjitai 旧字 orthography) |
| **Size** | **17,195 documents / 2,991,807 passages** (2026-07-22 census; the owner's first sync 2026-07-21 reported 16,004 works). Scope is D38-a: **public-domain text only** — discovery is index-driven, so the 488 in-copyright works are excluded before any file is opened |
| **Metadata** | Ruby readings (`｜base《reading》`) stripped to an annotation layer; JIS X 0213 gaiji resolved into the text where upstream names a codepoint, censused verbatim sentinels where it doesn't; 底本 colophon (source edition, transcribers) carried as document metadata; formatting commands ride annotations, never text |
| **License** | Aozora's 取り扱い規準 grant — free redistribution → class `open`; 底本 attribution carried |

**Research uses:** Meiji/Taishō literature searchable beside the classical
Chinese library it constantly quotes; kyūjitai works reachable from
modern-form queries (the `jpn` reform fold: 国 finds 國 — conventions §9);
ruby readings preserved as data for readings research rather than flattened
into the text.

## 8w. The Germanic wave (`menotec`, `helipad`, `rem`, `rundata` + IcePaHC via `ud`; synced live 2026-07-22)

Four new sources and one config treebank in one phase (P40) — the North
and continental West Germanic branches joining Gothic (PROIEL) and Old
English (ASPR, ISWOC, Bosworth-Toller) on the `germanic` desk. All counts
are the owner-verified first syncs of 2026-07-22.

| | |
|---|---|
| **Category** | Old Norwegian treebanks and the Poetic Edda; the Old Saxon *Heliand*; the Middle High German reference corpus; the Scandinavian runic corpus |
| **Languages** | Old Norse (`non`), Old Saxon (`osx`), Middle High German (`gmh`), Proto-Norse (`gmq-pro` — the Wiktionary proto-code convention; ISO has none), and Old Icelandic (`is`, IcePaHC via the `ud` row — live since the owner's same-day `sync ud`: 44,029 passages, 812K gold rows) |
| **Size** | `menotec`: **7 treebanks / 20,308 sentences** (Poetic Edda / Codex Regius, the Homily Book, King's Mirror, Landslov, Óláfs saga, Pamphilus, Strengleikar) — gold PROIEL-scheme morphology + syntax, served through the INESS session API. `helipad`: **1 document / 3,549 tree blocks** — the *Heliand* (MS C) with gold form-lemma pairs on every token, Penn-bracketing parsed, metre and codicology preserved. `rem`: **406 texts / 355,449 manuscript lines** of gold-annotated MHG (1050–1350) — `gmh` lands as the corpus's **third-largest gold-lemma pool (2.10M rows)** on day one. The 46 first-sync quarantines (all one class: duplicate folio.line refs in two-column codices and entry-wise restarts) were recovered the same day by the P40-r1 citation fix (`5ra.1` column refs + the `:b2` positional disambiguator). `rundata`: **30,643 lane-documents / 30,641 passages** — ~6,800 runic inscriptions in up to five text lanes each (transliteration primary; Old West Norse and runic-Swedish normalisations; English and Swedish translations); zero runic Unicode upstream — the scholarly transliteration IS the text, damage notation stored verbatim |
| **Licenses** | menotec CC BY-NC-SA → `nc`; helipad CC BY → `attribution`; rem CC BY-SA → `attribution`; rundata ODbL + DbCL → the new `odbl` class (D40-c). Beside it since P153: **`runesdb`** — the Göttingen RuneS project's glyph-level TEI, 613 finds / 1,611 glyph-sequence passages, every rune read stroke by stroke, runica manuscripta included (CC BY-SA 4.0 → `attribution`) |

**Research uses:** the three Germanic branches on one desk — `align` the
Gothic and West-Saxon gospels beside the *Heliand* tradition, walk
`etym`'s `gem-pro`/`gmw-pro` chains down into four new gold-lemmatized
attested languages, and read the runestones with their normalisation and
translation lanes via `--parallel`; the runic damage legend is searchable
as stored.

## 8x. The Arabic phase (`openiti`; loaded 2026-07-22, flip at the P41 gate)

| | |
|---|---|
| **Category** | The premodern Islamicate library whole: Quran and hadith, history and biography, fiqh, kalām and falsafa, the dīwāns and adab — with the Persian shelf riding the same release |
| **Languages** | Classical Arabic (`ara`, 33,294,039 passages — the corpus's largest language) and Persian (`fas`, 1,337,472; Ḥāfiẓ, Niẓāmī, ʿAṭṭār, Ibn Sīnā) |
| **Size** | **9,079 documents / 34,631,499 passages** — the D41-e first wave (primary versions + all Persian); 4,568 secondary editions + 433 manuscript documents censused skip-by-rule; 27 malformed upstream files quarantined (0.3%, baselined) |
| **Metadata** | One document per OpenITI text version (urn:nabu:openiti:<URI>); passages cited <volume>.<page>.<n>; section headers searchable as their own passages; verse hemistichs preserved as annotations; AH death-year termini feed the timeline at the next incremental rebuild |
| **License** | CC BY-NC-SA 4.0 → `nc` (never redistributed) — the grant rests entirely on the Zenodo record metadata; recorded loudly |

**Research uses:** the largest openly licensed historical corpus in
existence, locally searchable: the Arabic-script fold strips tashkeel
and bridges the Persian keyboard (ی/ي, ک/ك — Arabic-typed queries find
Ḥāfiẓ and vice versa); a millennium of authors lands on the date axis
once the timeline derives; unannotated by design — full-text and the
timeline are the instruments.

## 8y. The Romance wave (`bfm`, `croala`, `digiliblt`, `openmgh`; P45, flipped live 2026-07-25)

| | |
|---|---|
| **Category** | The `romance` axis minted — the Latin→Romance band: the Old French text mass, late-antique Latin prose, and medieval Latin at scale (MGH critical editions, Croatian Latinity) |
| **Languages** | Old French (`fro`), Latin (`lat`) on the classical→medieval continuum |
| **Size** | `bfm`: **219 docs / 333,819 passages** — Base de français médiéval, corpus BFM2022 (ENS de Lyon / UMR 5317 IHRIM): 219 complete TEI P5 texts / ~6.45M words of medieval French, the Serments de Strasbourg (842) through the end of the 15th c. — all 219 dated (842–1507); the NAKALA inventory downloads sha1-verified and resumable. `croala`: **570 docs / 309,180 passages** — Croatiae auctores Latini (Jovanović, ed.): Croatian Latinity across a near-millennium (454 dated docs, 999–1984), streamed parse over a sparse blobless clone. `digiliblt`: **372 docs / 459,451 passages** — digilibLT, Biblioteca digitale di testi latini tardoantichi (Vercelli / UniUPO, via the CIRCSE CoNLL-U lane): late-antique SECULAR Latin prose, 2nd–7th c. (Ammianus, the grammarians, the agrimensores, the jurists) — the classical→medieval transition band, dual-tagged classical + romance. `digiliblt-tei` adds the nineteen digilibLT texts the lemmatized lane cannot carry — the bilingual Hermeneumata, the Piacenza pilgrim's Itinerarium in both recensions, Gargilius Martialis, Julian's Latin Epitome of Justinian's Novels, Pacatus' panegyric to Theodosius — and a readable De medicina of Cassius Felix (19 docs / 2,524 passages, nc). `openmgh`: **57 docs / 9,594 passages** — openMGH (MGH / Bayerische Staatsbibliothek, digital MGH): the first wave = all 57 SS rer. Germ. volumes (Einhard, Widukind, Liudprand, Regino, Adam of Bremen, Otto of Freising…) of the 153 TEI volumes upstream provides successively |
| **Licenses** | bfm `attribution` (texts public domain; the TEI markup, metadata and linguistic-annotation supplements under the upstream grant); croala CC BY 4.0 → `attribution`; digiliblt CC BY-SA 4.0 → `attribution`; openmgh CC BY 4.0 → `attribution` |

**Research uses:** the Latin→Romance transition readable as one band —
late-antique prose (digilibLT) through the medieval-Latin backbone (MGH,
CroALa) to the earliest French (the 842 Serments) and five centuries of
Old French; diachronic Romance philology on dated documents; medieval
historiography beside the classical Latin shelf (§3) it grew from.

## 8z. Greek silver at scale & the Avesta (`glaux`, `titus-avestan`; flipped live 2026-07-25)

| | |
|---|---|
| **Category** | Two same-day flips: corpus-scale machine annotation for Ancient Greek, and the Old Iranian liturgy anchoring the new `iranian` axis |
| **Size** | `glaux`: **1,421 docs / 968,578 passages** (`grc`) — GLAUx, "the Greek Language Automated" (Keersmaekers, Leuven): ~20M tokens of Ancient Greek (8th c. BCE – ~4th c. CE) automatically annotated for morphology, syntax, lemmas, animacy and word senses (AGDT guidelines) — the silver analysis-side complement to the held Perseus/First1K editions (the DCS-beside-GRETIL pattern); the known page-boundary split-token artifact (ψυ\|χροῖς, per-fragment lemmas) is preserved verbatim — canonical means canonical. `titus-avestan`: **248 docs / 40,108 passages** (`ave`) — the TITUS Avestan Corpus (Gippert, Frankfurt): the Avesta in Latin transliteration — Yasna, Yašts, Videvdad, Visperad — a preliminary edition on the Geldner/Westergaard base (e-text S. Fritz, corrections Gippert et al.), rescued from 1990s frame-based HTML |
| **Licenses** | glaux mixed `attribution`/`nc` per document (README: most CC BY-SA, some texts more restrictive); titus-avestan `nc` — gated (contact TITUS for a license grant), non-commercial, with TITUS and the editors credited wherever served |

**Research uses:** machine-annotated Greek at full corpus scale with
honest [silver] labels, a second analysis witness beside Diorisis (§8n) —
and, sentence by sentence, [gold] where upstream marks the analysis
manual: the 77,899 hand-annotated sentences GLAUx absorbed from the
Perseus, Gorman, Pedalion, PROIEL and Harrington treebanks;
Avestan philology on the `iranian` desk, its forms feeding the `etym`
comparative shelves beside Old Persian (§8r).

## 8aa. The P46 wave (`betamasaheft-works`, `dillmann`, `traces`, `edr`, `ren`, `clics`, `wold`; flipped live 2026-07-26)

| | |
|---|---|
| **Category** | Four fronts in one phase: the Ethiopic (Gǝʿǝz) axis minted, the inscriptions of Italy, the Middle Low German reference corpus, and the comparativist CLDF pack |
| **Languages** | Gǝʿǝz (`gez`, with an Amharic scatter), Latin and Greek epigraphy, Middle Low German (`gml`), and the cross-linguistic modules (`mul` + 41 recipient languages) |
| **Size** | `betamasaheft-works`: **3,796 docs / 66,516 passages** (gez 66,400 · amh 116) — Beta maṣāḥǝft Works (Hiob-Ludolf-Zentrum, Hamburg): the text-bearing minority of 6,548 TEI work records, carrying the Gǝʿǝz Bible — near-complete OT, all four Gospels, Acts/Epistles/Revelation (CC BY-SA 4.0, the per-document in-file grant governing 6,545 of 6,548 files → `attribution`). `dillmann`: **13,727 entries** — Dillmann's *Lexicon linguae aethiopicae* (1865) in the TraCES TEI digitization: the `gez` dictionary shelf whose entry ids ARE the ones the traces lemma links point at (CC BY-NC-SA 4.0 → `nc`; the malformed in-file license URL is recorded). `traces`: **15 docs / 75,436 passages** — the TraCES TEI-Ling corpus (ERC 338756, Hamburg): one passage per morphologically analyzed word token — Matthew, the Kebra nagast prologue + 25 chapters, the ʿAmda Ṣǝyon chronicle, Testamentum Domini, seven Aksumite royal inscriptions (RIE 187–232) — the gold lemma lane of the Geʿez shelf, Dillmann-linked (no in-repo license; the archive deposit's CC BY-NC-ND 4.0 governs → `nc`). `edr`: **115,590 docs / 596,064 passages** (lat 568,976 · grc 27,088) — the Epigraphic Database Roma (Sapienza): the inscriptions of ITALY, the geographic complement of held EDH (§8g, the provinces) — one sha256-pinned ~268 MB Zenodo GET (CC BY 4.0 → `attribution`); all 115,590 docs dated and faceted (genre/material/object_type + a 15-value region axis), and the damaged-inscription mass is the fragment desk's biggest constituency. `ren`: **235 docs / 297,504 passages** (`gml`) — ReN, Referenzkorpus Mittelniederdeutsch/Niederrheinisch 1200–1650 v1.1 (Hamburg/Münster): 161 annotated texts with gold pos+msd+lemma (~1.49M tokens) plus 74 transcribed-only, the Hanseatic rung between ReM's `gmh` (§8w) and the Norse/Old English shelves (CC BY 4.0 → `attribution`). `clics`: **1,647 entries** — CLICS³, the Database of Cross-Linguistic Colexifications (Rzymski, Tresoldi et al.), the aggregate network's edge-bearing concept nodes as a `mul` dictionary shelf — `define moon` shows the ↔ colexification lines (CC BY 4.0 → `attribution`). `wold`: **64,289 entries** — WOLD, the World Loanword Database (Haspelmath & Tadmor eds.; lexibank/wold v4.2): 41 recipient-language vocabulary shelves (eng, goh, jpn, vie, yaq…) with a curated borrowed status per lexeme, joined to the `etym` desk (CC BY 4.0 → `attribution`) |

**Research uses:** Ethiopic philology with a closed desk loop — Gǝʿǝz
text, gold-analyzed tokens, and the standard 19th-c. lexicon linked
entry-to-lemma; Roman epigraphy completed geographically (Italy beside
the provinces of §8g), faceted and dated end to end; the Hansa's written
language with gold annotation between the High German (§8w) and Norse
shelves; loanword flow and colexification as typological instruments on
the same `define`/`etym` desk as the IE witnesses (§8h).

## 8ab. Elephantine (`elephantine`; P47, flipped live 2026-07-28)

| | |
|---|---|
| **Category** | The island's multilingual documentary record: the Berlin ERC papyri and ostraca database (Ägyptisches Museum und Papyrussammlung), documents at the artifact grain |
| **Languages** | Imperial Aramaic (`arc`, 5,568 passages — the library's first substantial Aramaic document shelf: the Judean garrison's archives, 1,193 Hebrew-script objects), Greek (18,164), Demotic (`egy-Egyd`, 5,322), earlier Egyptian (`egy`, 3,194), Coptic (3,237), Arabic (671), Latin (211), Phoenician (38) — with English translation siblings (32,877) riding the damaskini `-en` mold: record ids are digits-only, so `show --parallel` pairs 100067 ↔ 100067-en by identical page.line suffixes |
| **Size** | **15,539 docs / 69,350 passages**; 7,973 docs on the timeline (signed-year span −2655..2200 as stored upstream), genre/material/object_type facets on ~10K docs |
| **License** | CC BY-SA 3.0 Unported → `attribution` — the per-document in-file grant |

**Research uses:** the Judean garrison's Aramaic archives beside the
Targums desk (§8q); the same island's Demotic, Greek and Coptic slices
as one continuous community record; damage-riddled documentary editions
as the fragment desk's exact constituency; papyrology continued upriver
from the Delta corpora (§4).

## 8ac. The Tibetan wave (`derge-kangyur`, `derge-tengyur`, `e84000`, `otdo`, `old-tibetan`, `soas-tibetan`, `tibetan-verbs`, `wiktionary-bo`, `mvp`; P48, flipped live 2026-07-28)

| | |
|---|---|
| **Category** | The `tibetan` axis whole in one phase: the Derge canon complete, its English translation layer, the Old Tibetan document record, gold POS, and the dictionary rack |
| **Languages** | Classical Tibetan (`xct`), Old Tibetan (`otb`), Old Zhangzhung (`xzh`), Tibetan headwords (`bod`), Sanskrit crosswalk headwords (`san`), English translation lanes |
| **Size** | `derge-kangyur`: **1,200 docs / 461,304 passages** — the Digital Derge Kangyur (Esukhia/Barom Theksum Choling proofreading of the UVA-SOAS 2013 eKangyur): 103 volumes, Toh 1–1108, page.line grain, an exact representation of the LoC Derge woodblocks (spelling/carving mistakes preserved on purpose) — public domain → `open`. `derge-tengyur`: **3,362 docs / 897,142 passages** — the canon's commentarial half: 213 volumes, Toh 1109–4569, disjoint from the Kangyur by Tohoku design — public domain → `open`. `e84000`: **388 docs / 124,223 passages** — 84000, "Translating the Words of the Buddha": the published English Kangyur translations (+3 Tengyur publications; placeholder stubs skip by rule, censused) — CC BY-NC-ND 3.0 → `nc`. `otdo`: **413 docs / 13,593 passages** (otb 12,985 · xzh 608) — Old Tibetan Documents Online (ILCAA, Tokyo): critically edited Old Tibetan in Wylie transliteration — Dunhuang manuscripts, imperial-period inscriptions (Zhol, the 821/822 Treaty pillar, the Ldan-ma rocks), five Old Zhangzhung texts (CC BY 4.0 → `attribution`). `old-tibetan`: **3 docs / 2,669 passages** — the Old Tibetan Corpus (tibetan-nlp): the Annals and the Chronicle, the two foundational Old Tibetan histories, the Annals with an English sibling (`--parallel`, the Dotson pairing) — MIT → `attribution`. `soas-tibetan`: **4 docs / 991 passages** — the SOAS Classical Tibetan gold POS corpus ("Tibetan in Digital Communication", 2012–2015): four texts (Mdzangs blun, Bu ston, Mi la, Mar pa) with hand-corrected segmentation and gold POS, 318,230 form\|tag tokens (CC BY 4.0 → `attribution`). `tibetan-verbs`: **2,491 entries** — the Tibetan Verbs Database: verb tense stems (present/past/future/imperative) with per-row lexicographic attribution, the grammarians' disagreements deliberately uncollapsed (CC0 → `open`). `wiktionary-bo`: **3,651 entries** — the kaikki.org Tibetan extract, the wiktionary-cu shape exactly (CC BY-SA + GFDL → `attribution`). `mvp`: **9,379 entries** — the Mahāvyutpatti (DILA TEI edition): the 9th-century imperial Sanskrit–Tibetan(–Chinese) translation glossary, the Tibetan desk's crosswalk prize — public domain → `open` |

**Research uses:** the fourth canon leg — Pali, Sanskrit, Chinese, now
the Tibetan Kangyur+Tengyur — with the 84000 English layer for
orientation; Old Tibetan philology from the Dunhuang documents and the
imperial pillars; the Mahāvyutpatti as the bridge between the Sanskrit
shelves (§5, §8m) and the Tibetan canon; verb paradigms and the crowd
glossary closing the `define` loop for the Tibetan desk.

## 8ad. The granted sources (`cantigas`, `rsti`; P55, flipped live 2026-07-31)

Both shelves rest on written grants obtained through the license
correspondence — the first wave built entirely on personal
answers from the projects' own coordinators.

### `cantigas` — Cantigas Medievais Galego-Portuguesas (Projeto Littera)

| | |
|---|---|
| **Category** | The complete secular Galician-Portuguese lyric corpus (cantigas de amigo, de amor, de escárnio e maldizer, with the tenções, lais and minor genres), one document per cantiga with manuscript context — the western-Iberian leg of the romance desk beside BFM's Old French and CroALa |
| **Languages** | Old Galician-Portuguese (`roa-opt`, D55-a — the etym desk's existing code, so Wiktionary reflex/cognate joins connect) |
| **Size** | **1,676 docs / 34,058 verse passages**; line ordinals cross-checked against the edition's printed numbers, stanza structure annotated; author (with stable id), normalized genre, manuscript sigla and rubrics in metadata |
| **License** | `attribution` — the coordinator's written grant (Graça Videira Lopes, 2026-07-27: "with full attribution, you can do whatever you like with the data"); the project's own citation format rides every serving surface |

**Research uses:** the troubadour lyric's western tradition at citation
grain (the Occitan corpus's Iberian sibling); genre and author facets
over a complete closed corpus; manuscript-sigla work against the
Ajuda/Vaticana/Biblioteca Nacional cancioneiros; the romance desk's
first medieval Iberian verse shelf.

### `rsti` — the Ras Shamra Tablet Inventory (U. Chicago CORPUS/OCHRE)

| | |
|---|---|
| **Category** | The inventory spine of Ugarit: every inscribed object of Ras Shamra and Ras Ibn Hani as a metadata document — RS number, KTU/CTA/UT/RSO concordances, findspot, museum number, script/language — with line-grain passages where OCHRE publishes an edition (RS 1.001's four parallel renderings the showcase) |
| **Languages** | Ugaritic (`uga`, 720 edition passages), Akkadian (`akk`, 20); the inventory itself spans 11 witnessed scripts/languages incl. Hurrian, Egyptian and Cypro-Minoan |
| **Size** | **5,075 docs / 740 passages** — inventory-first by design: ~99% are zero-passage cards (the ebl precedent), and that is the value: the concordance layer Ugaritologists join against KTU numbers |
| **License** | `nc` (CC BY-NC-SA 4.0) — the grant by email (Miller Prosser, 2026-07-27) + the API's own availability.license; never redistributed, like all nc shelves |

**Research uses:** RS-number ↔ KTU/CTA concordance resolution (the
interop keys of the field's citations); findspot/museum tracing for
tablets scattered across collections; the cuneiform desk's first
Ugaritic document shelf beside the held uga gold lemmas; published
editions with transliteration/phonemic/graphemic renderings at line
grain.

## 8ae. DÉRom — the Proto-Romance bridge (`derom`; P56, flipped live 2026-08-02)

| | |
|---|---|
| **Category** | The Dictionnaire Étymologique Roman (dir. Buchi & Schweickard; ATILF): the reference comparative-method reconstruction of Proto-Romance, one etymon article per reconstructed lexeme with per-language reflex sections across the whole Romance family |
| **Source** | The open Ortolang workspace (`derom`, market tag v1): 513 open article XMLs (the future-DÉRom-4 and English-article collections are auth-gated upstream and censused, not crawled) |
| **Size** | **233 dictionary entries / ~3.3K reflex rows** on the reconstruction shelf — headwords folded to searchable skeletons (ˈ dropped, β→b), reflex idiomes mapped to ISO codes |
| **License** | `nc` (CC BY-NC-SA 4.0, verbatim from the Ortolang market metadata); never redistributed, like all nc shelves |

**Research uses:** `etym cheval` → \*kaˈβall-u, `etym lapte` →
\*ˈlakt-e — the Latin→Romance bridge beside the Wiktionary witnesses,
under the honest `roa:pro` lect (a marked comparative-method
reconstruction, distinct from attested Vulgar Latin); `define lakt-e`
serves the article body with the cognat apparatus.

## 8af. The P77 wave — Old Spanish, the sonnet corpus, Old Swedish, Achaemenid Babylonia (`osta`, `disco`, `fornsvenska`, `achemenet`, `burman-concordance`; flipped live 2026-08-18)

| | |
|---|---|
| **Category** | Medieval Iberia at manuscript grain, the Spanish sonnet tradition, the Old Swedish text bank, the Achaemenid Babylonian archives — and an Etrurian concordance instrument |
| **Languages** | Old Spanish (`osp`, with Leonese `ast`, Navarro-Aragonese `arg` and Latin layers), Spanish (`spa`), Old Swedish (`sv` — the `sv:old` lect via nabu-lects), Late Babylonian Akkadian (`akk`) |
| **Size** | `osta`: **740 docs / 5,177 passages** — the Old Spanish Textual Archive (Hispanic Seminary of Medieval Studies; Gago Jover & Pueyo Mena): 663 semi-paleographic transcriptions of medieval Spanish manuscripts and incunabula in the HSMS curly-brace convention (folio/column milestones kept, markup verbatim, a documented search-text derivation beside it), plus 77 lemmatized token-stream sibling editions feeding the silver lemma lane (osp 249k silver rows); the Seminary's own works/codices tables ride every document — author, datings, lenguas, the PhiloBiblon crosswalk. `disco`: **1,215 docs / 4,527 passages** — the Diachronic Spanish Sonnet Corpus (Ruiz Fabo et al.): 4,530 sonnets by 1,216 authors, 15th–20th c., one per-author TEI file, with automatic per-line meter/rhyme/enjambment annotation carried labelled and author prosopography in metadata. `fornsvenska`: **155 docs / 170,872 sentence passages** — Fornsvenska textbanken (Språkbanken Text, Gothenburg): the medieval law codes from Äldre Västgötalagen on, religious and profane prose, the rhymed chronicles and Eufemiavisorna, tänkeböcker — per-text datings verbatim. `achemenet`: **2,774 docs** — Achaemenid-period (550–330 BCE) Babylonian legal/administrative texts and letters (the Murašû archive, Eanna/Uruk, the Sippar groups, Strassmaier's Cyrus/Cambyses/Darius editions), BabyLemmatizer-annotated: silver lemma/POS/gloss on every token, whole-text passages, P-number urns for the future CDLI crosswalk. `burman-concordance`: a **links instrument, zero documents** — Burman's Digital Concordance of Etruscan, Faliscan and Early Latin Inscriptions from Etruria: 14,986 inscription rows crosswalking fourteen citation systems (Trismegistos, CIE, Rix ET, TLE, CIL…), minting `reference` edges from held open-etruscan CIE ids into the `tm:` identity hub |
| **Licenses** | osta CC BY-NC-SA 4.0 → `nc` (never redistributed; the Zenodo citation rides every document); disco CC BY → `attribution`; fornsvenska CC BY 4.0 → `attribution`; achemenet CC BY 4.0 → `attribution`; burman-concordance CC0 → `open` |

**Research uses:** Old Spanish philology on the semi-paleographic record
itself, beside the cantigas' Galician-Portuguese (§8ad) on the romance
desk; the sonnet tradition as a five-century dated verse laboratory; the
Old Swedish laws and chronicles joining the Germanic desk (§8w); the
Achaemenid archives searchable by lemma beside the ORACC and CDLI
shelves (§8, §8r); an Etruscan inscription's identity trail resolved
across fourteen citation systems.

## 8ag. The Korean–Vietnamese wave (`sillok`, `sjw`, `goryeosa`, `goryeosa-jeoryo`, `bibyeonsa`, `ko-wikisource-mk`, `itkc`, `viet-wikisource`; P78 — first syncs verified, all eight wired 2026-08-19)

The `korean` axis minted whole: the Joseon historiographical canon in
the original literary Chinese (hanmun), the founding hangul epic, the
open slice of the Korean classics database, and Vietnam's classical
shelf on the sinitic axis. The eight registry rows still ride `wired:
false` — seven landed their owner-fired first syncs
2026-08-18/19 and await the owner's verification flips; the counts
below are those first syncs; all eight are wired (2026-08-19, owner-verified).

| | |
|---|---|
| **Category** | The dynastic records of Korea day by day, the compiled Goryeo histories, the first hangul book, and Đại Việt's annals |
| **Languages** | Literary Chinese (`lzh` — hanmun, the kanripo precedent; lect codemap lzh → zho/lit) and Middle Korean (`okm`) |
| **Size** | `sillok`: **743 docs / 414,321 passages** — 조선왕조실록, the Veritable Records of the Joseon Dynasty (NIKH): the complete annals of the 25 reigns (1392–1863) + the colonial-era Gojong/Sunjong supplements, per-day articles under seven parallel calendar systems, interlinear notes and archive citations riding annotations. `sjw`: **297 docs / 1,896,858 passages** — 승정원일기, the Daily Records of the Royal Secretariat (1623–1910): the library's largest single source by characters (242M+ on the web DB); every day opens with the weather record — one of the longest daily weather series anywhere. `goryeosa`: **138 docs / 31,207 passages** — 고려사, the History of Goryeo (1451, Jeong Inji et al.): annals, treatises, tables and biographies of the dynasty of 918–1392. `goryeosa-jeoryo`: **36 docs / 11,226 passages** — 고려사절요 (1452): the chronological digest, compiled one year after the full history. `bibyeonsa`: **273 docs / 93,528 passages** — 비변사등록, the Border Defense Command's daily register (1617–1892), memoranda with attendance rosters. `ko-wikisource-mk`: **1 doc / 159 passages** — 용비어천가 (1447), all 125 cantos of the founding hangul epic: the Middle Korean verse in archaic orthography (`okm`, 125 passages) beside the print's parallel hanmun verse, the modern rendering riding as annotation. `itkc`: **473 docs / 13,185 passages** — the open-licensed slice of the 한국고전종합DB (Institute for the Translation of Korean Classics): 17 complete hanmun works — 고운당필기, 국조보감, 임하필기, the geographic compendia (신증동국여지승람, 대동지지) and more. `viet-wikisource`: **32 docs / 7,674 passages** — the Đại Việt classical shelf: the 大越史記全書 (Đại Việt sử ký toàn thư, 1697 Chính Hòa edition) complete from zh.wikisource, plus Bình Ngô đại cáo and Hịch tướng sĩ — `lzh`, on the sinitic axis by design |
| **Licenses** | the six NIKH/data.go.kr sets 제한 없음 → `attribution` (ruling D47-a — credit the institute); the two Wikisource shelves: texts PD, transcription CC BY-SA 4.0 → `attribution` (credit the contributors) |

**Research uses:** five centuries of a state's own day-grain record —
weather, audiences, memorials — searchable beside the Chinese
historiography it grew from (§8t); the hanmun/vernacular boundary at its
founding moment (the 1447 cantos in both layers); Goryeo read through
its two Joseon compilations side by side; Vietnam's chronicle tradition
on the same sinitic desk as the canon it cites.

## 8ah. Instruments and registries — the module rack

Thirty-three registry rows are `kind: module`: machinery, not documents —
each syncs its own canonical asset and derives an index, a crosswalk, or
a display layer, minting zero catalog rows. The character desk's
`kr-gaiji` is §8u's (its siblings `babelstone-ids` and `kradfile` are
not in the rack: they load their entries as dictionary documents); the
rest of the rack, grouped:

- **Place instruments.** `pleiades` — the community gazetteer of the
  ancient world (~42,000 places, CC BY): the place index behind `nabu
  place`, findspot lines and MCP `nabu_place`. `trismegistos-geo` — the
  Trismegistos places database (64,857 places, the field's finest
  Egyptian grain: nomes, villages, topoi; browser-acquired dump with
  full provenance, CC BY-SA). `cigs` — the Cuneiform Inscriptions
  Geographical Site Index (Uppsala): 597 cuneiform-world sites with
  coordinates and Pleiades/GeoNames/OSM/CDLI ids (CC BY). `syriaca` —
  Syriaca.org, the Syriac Reference Portal (Vanderbilt and partners):
  the Syriac Gazetteer's 3,485 places from Mesopotamia and Syria to
  Persia, India and the Mediterranean, named in English, Syriac and
  Arabic (926 with coordinates, 580 with Pleiades ids), with 3,030
  persons — Syriac authors and the saints of the hagiography — and
  2,824 works from the Bibliotheca Hagiographica Syriaca and the New
  Handbook of Syriac Literature. Not texts: the reference layer behind
  `syriac-corpus`, resolving Syriac and Arabic toponyms on the place
  card and listing an author's works with the held ones marked (CC BY
  3.0, some records CC BY 4.0; credit Syriaca.org). `nabu-places`
  — the library's own place-matching decisions registry (sister repo):
  which gazetteer identity each source's verbatim place-name denotes,
  with unlocatable/region/ghost as first-class answers; matched
  decisions project into the catalog's place axis (CC BY).
- **Identity and concordance instruments.** `trismegistos` — the
  TexRelations crosswalk: each TM text number resolved to its ids in
  80+ partner databases (EDH, EDR, DDbDP, I.Sicily…), the `tm:`
  identity hub the epigraphic shelves join through (CC BY-SA).
  `bridging` — ETCBC's word-level concordance between the two digital
  Hebrew Bibles (BHSA ↔ OpenScriptures, 420,108 of 426,590 words
  aligned; MIT). `itkc-catalog` — the ITKC 서지 author catalog
  (1,540 records over the 한국문집총간 and sister series): collection
  ids joined to author names and life years, the dating instrument
  behind the munjip mass's author-era bands (bibliographic facts,
  class nc).
- **Sign registries.** `osl` — the Oracc Sign List: 3,241 cuneiform
  signs with readings by language and print-list concordances (CC0).
  `unikemet` — Unicode's normative Egyptian hieroglyph data: 5,067
  signs with functions, phonetic values and catalog concordances — the
  sign spine of the Egyptian character card (Unicode License).
  `edubba-overlay` — the sister school's curated hieroglyph pedagogy
  (keywords, taught glosses, confusables), read back into the sign card
  (CC BY-SA).
- **Metrical instruments.** `hypotactic` — Chamberlain's complete
  line-by-line scansions of the major Greek verse corpus (CC BY).
  `pedecerto` — Digital Latin Metre (Udine/Ca' Foscari): 227,791
  hexameter lines plus other meters, per-word syllable positions
  (CC BY-NC-ND). Its text base is held too: `mqdq` — Musisque Deoque
  (Università Ca' Foscari Venezia), Latin poetry from the archaic cult
  hymns to the end of the seventh century, each work transcribed from a
  named critical edition and cited by book, poem and verse: 276
  authors, 642 works or books / 346,887 passages, dated by upstream's
  era class; the critical apparatus is not included (CC BY-SA 4.0).
- **Annotation and reuse layers.** `actib` — the Annotated Corpus of
  Classical Tibetan: a word-segmented, POS-tagged edition of the
  eKangyur (automatic, labelled as such; CC BY). `kitab` — the KITAB
  project's text-reuse pairs over OpenITI: aligned passages with exact
  offsets, a map of quotation across the Islamicate tradition
  (CC BY-NC-SA).
- **Lexical and registry spines.** `lila` — the LiLa Lemma Bank:
  264,636 canonical Latin forms with orthographic variants, the
  linked-data spine of Latin lexical resources (CC BY-SA).
  `cldf-spine` — Concepticon's 4,033 concept sets + Glottolog's 27,177
  languoids, the identifier systems the comparativist modules (WOLD,
  CLICS³, IE-CoR) name meanings and languages by (CC BY). `nabu-lects`
  — the lect registry (sister repo): language varieties as anchor ×
  stage × orthography, resolving stored codes into historical stages
  (languages.md, "The lect layer"; CC BY). `nabu-data` — the datasets
  this library publishes back to the world: the DCS-derived Sanskrit
  form-to-lemma table (428,825 rows) and the Tibetan folding tables,
  each with its full attribution chain (CC BY).

## 8ai. The P80 wave — the Patrologia Latina and the Romance breadth (`corpus-corporum`, `ref`, `ctilc`, `bdcamoes`, `aranese`, `lo-congres`, `salom`, `cv-sardinian`; P80 — first syncs owner-verified, all eight wired 2026-08-21)

| | |
|---|---|
| **Category** | The medieval Latin mass — Migne's Patrologia — plus the Early New High German reference corpus and a Romance breadth wave: Catalan, Portuguese, Occitan (with Aranese), Judeo-Spanish, Sardinian |
| **Languages** | Medieval/patristic Latin (`lat`), Early New High German (`de`), Catalan (`cat`), Portuguese (`por`), Occitan (`oci`, with Spanish `spa` and French `fra` parallel sides), Judeo-Spanish/Ladino (`lad`), Sardinian (`srd`) — six codes new to the library: `cat`, `de`, `lad`, `oci`, `por`, `srd` |
| **Size** | `corpus-corporum`: **5,248 docs / 896,770 passages** — Migne's Patrologia Latina (the 221-volume series, 1844–1864) as held by Corpus Córporum, the Zurich Latin meta-repository: patristic and medieval Latin works by 1,528 authors spanning 105–1847 CE — the church fathers (Augustine, Jerome, Gregory the Great), monastic rules, chronicles, sermons, hagiography, and the series' own editorial prefaces; Migne column references ride the passages as annotations; digitized from the non-critical 16th–18th-c. editions Migne reprinted (OCR — upstream's own caveat, held verbatim). Coverage honesty: 5,276 of the 5,277 PL texts held (one upstream refusal, recorded), 28 quarantined at parse (baseline recorded). `ref`: **190 docs / 447,115 passages** — the Referenzkorpus Frühneuhochdeutsch: diplomatically transcribed German of 1350–1650 — sermons, chronicles, legal and medical prose, private letters — with morphological annotation (feeding the silver lemma lane: `de` 2.5M rows) and manuscript layout, the third rung of the Bochum reference-corpus ladder after ReM (§8w) and ReN (§8aa). `ctilc`: **967 docs / 256,685 passages** — the public-domain slice of the IEC's Corpus Textual Informatitzat de la Llengua Catalana: 348 literary works (poetry, drama, novel — the Renaixença era onward) and 619 non-literary (essays, press, science), chiefly 19th–early-20th-c. printed books, with genre, dialect variant (central, baleàric, valencià…) and publication year on every work. `bdcamoes`: **127 docs / 69,812 passages** — BDCamões Part I (~3.1M words), the Digital Library of Camões IP: Portuguese drama from Gil Vicente (1517) through Garrett, novels of Camilo and Herculano, essays and poetry into the early 20th century, each work dated (Part II stays unheld under restrictive terms). `aranese`: **2 docs / 839,816 passages** — the projecte-aina Spanish–Aranese parallel corpus: ~420k aligned sentence pairs of Aranese (the Val d'Aran variety of Gascon Occitan, co-official in Catalonia) beside their Spanish sources — largely Apertium-generated (upstream's own statement), held as synthetic parallel data, never as attested usage. `lo-congres`: **12 docs / 10,304 passages** — Lo Congrès permanent de la lenga occitana's classroom sentence corpus: 5,152 French–Occitan sentence pairs across six written dialect norms (auvernhat, gascon, lengadocian, lemosin, provençau, vivaroaupenc), the same French sentence rendered in each — a compact matrix of modern written Occitan variation. `salom`: **1 doc / 10,685 passages** — Judeo-Spanish (Ladino) press prose: sentences from Şalom, the Istanbul Sephardic community's newspaper — 2022 articles in Latin-script Ladino, the living written register of the language. `cv-sardinian`: **1 doc / 5,237 passages** — the Common Voice Sardinian sentence collection: modern Sardinian everyday prose in current orthography, gathered by Mozilla's volunteer community as speech-recording prompts (text layer only; the audio side is not held) |
| **Licenses** | corpus-corporum → `nc` (the Zurich transcription layer is share-alike non-commercial; most underlying texts public domain; never redistributed); ref CC BY-SA 4.0 → `attribution`; ctilc IEC-citation CC wrapper → `attribution`; bdcamoes CC BY → `attribution`; aranese CC BY-SA 4.0 → `attribution`; lo-congres CC BY 4.0 → `attribution`; salom CC BY 4.0 → `attribution`; cv-sardinian CC0 → `open` |

**Research uses:** patristics and medieval theology at reading grain —
the Latin shelf now 3.1M passages, joining the Vulgate (§8b) and the
medieval Latin shelves (§8y) with Migne column citations resolving
natively; the German reference-corpus ladder completed to 1650
(ReM §8w → ReF), searchable by silver lemma; the Romance desk widened
past its historical stages (cantigas §8ad, BFM/CroALa §8y, OSTA §8af)
into Catalan, Portuguese and the minority written record — the
six-norm Occitan variation matrix, living Latin-script Ladino press,
modern Sardinian — with the Aranese pair held honestly as synthetic
parallel data.

**Old Occitan in its manuscripts.** `cao` — the Corpus dell'antico
occitano: twenty-two troubadour chansonniers in diplomatic transcription,
column by column, with the poets' rubrics, the vidas and razos, every
poem tagged with its number in the Bibliographie der Troubadours, and
four Occitan prose translations (25 / 9,082; CC BY 4.0) · `bomm` — the
accounts of the consuls of Montferrand in Auvergne, 1273–1319, every
word lemmatised by hand against the Dictionnaire de l'occitan médiéval
(8 / 2,298; CC BY-SA 4.0).

**Old Catalan.** `ca-wikisource` — the medieval works of Catalan
Wikisource in their medieval spelling: the chronicles of Desclot,
Muntaner and Peter the Ceremonious, four works of Ramon Llull, Ausiàs
March twice (the 1884 edition and the Escorial manuscript), Bernat
Metge's Lo somni and Griselda, and the first volume of Tirant lo Blanch,
each on the Old Catalan stage by its date of composition (814 / 7,766;
CC BY-SA 4.0).

**Sign lists and rune poems.** `rune-poems` — the Norwegian and Icelandic
Rune Poems in Bruce Dickins' edition of 1915, one stanza for each of the
sixteen runes of the younger futhark, with his English translation (2 / 32;
public domain, transcription CC BY-SA 4.0); a rune's card quotes its
stanzas. `tir-characters` and `lexlep-characters` — the Character pages
of the Thesaurus Inscriptionum Raeticarum and the Lexicon Leponticum
(University of Vienna; CC BY-NC-SA 4.0): the name, sound and alphabet
place of every Raetic and Lepontic letter, read onto the sign cards.

## 8aj. The P82 wave — the granted doors (`menota`, `cme`; P82 — first syncs owner-fired 2026-08-24, both wired 2026-08-26)

| | |
|---|---|
| **Category** | The two 2026-08-20 correspondence grants become shelves: the Medieval Nordic manuscript archive and the Middle English corpus behind the Middle English Dictionary |
| **Languages** | Old Icelandic (`isl`), Old Norwegian (`nor` → `no:old` via the nabu-lects v1.1.0 mints, owner-ruled 2026-08-24), Old Swedish (`swe`), Old Danish (`dan` → `da:old`), Old Norse (`non`), Middle English (`enm`) — `nor`, `dan`, `onw`, `enm` new codes to the library |
| **Size** | `menota`: **91 docs / 241,628 passages** — the Menota archive (Univ. of Bergen/CLARINO): 91 medieval Nordic manuscripts in multi-level Menota-TEI (facsimile/diplomatic/normalized per word; stored text = the diplomatic reading at manuscript-line grain, MUFI entities resolved) — Laxdæla saga, the Codex Wormianus (with its self-declared runic entities), Konungs skuggsjá, the Landslǫg law cluster, the Old Norwegian homily book, Elis saga, c. 1200–1700, all dated by origDate; 91/91 held after the P82-r1 quarantine recovery (+8 docs incl. Laxdæla — DOCTYPE internal-subset entities, comment-borne false references, single-level texts). `cme`: **297 docs / 1,355,279 passages** — the Corpus of Middle English Prose and Verse (Univ. of Michigan, the MED's quotation base), May-2026 TCP-schema normalization: Chaucer, Sir Gawain, the York and Towneley cycles, Piers Plowman versions, Ayenbite, wills and gild records, over the NEW `tcp-xml` streaming family — the exact machinery a future EEBO-TCP wave would ride |
| **Licenses** | menota CC BY-SA 4.0 (catalogue-censused on all 91 + per-file availability; the crawl upstream-blessed 2026-08-20) → `attribution`; cme "no restrictions on use or reuse" + the 2026-08-20 grant → `open` |

**Research uses:** Norse philology at manuscript grain — the diplomatic
readings with lemma/morphology annotations beside Menotec (§8w) and the
runestones (§8ab), the registry's new `no`/`da` ladders staging 62 docs
by date inference; Middle English at reading grain — the MED's own
corpus joining the `germanic` desk between Bosworth-Toller's Old
English and ReM's Middle High German, the `tcp-xml` family holding the
EEBO door open.

The Danish line continues to the modern end with `adl` — the Arkiv for
Dansk Litteratur (the Royal Danish Library and Det Danske Sprog- og
Litteraturselskab): the volumes the library's copyright list marks free
of copyright, from Wessel and Baggesen through the Golden Age to the
Modern Breakthrough, one document per printed volume, cited by printed
page. Volumes under DSL's rights are not read.

Beside it stand `sks` — Søren Kierkegaards Skrifter, the works, journals,
notebooks, loose papers and letters in the critical edition's TEI (CC0),
the editors' commentary left out — and `memo`, the novels of the Modern
Breakthrough: every volume of the MeMo corpus, Danish and Norwegian
novels first printed 1870–1899, in the original spelling, one passage
per printed page.

The Norwegian line reaches the nineteenth century with `ibsen-skrifter`
— Henrik Ibsens skrifter, the University of Oslo's scholarly edition
(CC BY-NC): every play from Catilina to Når vi døde vågner, the early
versions and the unprinted plays as texts of their own, the poems, and
some 2,400 letters 1844–1905, in the edition's main texts and Ibsen's
own Dano-Norwegian spelling. A play, a poem or a letter is one
document; each letter carries its recipient, place of writing and date.

The Swedish line runs on from `fornsvenska` in two sources from
Språkbanken's shelf: `nysvenska` — Early Modern and eighteenth-century
Swedish (the Vasa Bible's New Testament, the Vasa letters, the Stockholm
town books, chronicles and laws, the 1734 law with its preparatory
works, Dalin, Bellman) — and `sdhk`, the medieval charters of Sweden in
Latin, Swedish, German and Norwegian, one document per charter, dated
and placed by the register's own fields.

`diplomatarium-norvegicum` is the Diplomatarium Norvegicum, volumes
I–XXIII: the medieval letters of Norway from 1050 to 1590 — deeds, court
records, royal and papal letters — in Old and Middle Norwegian, Latin,
Danish, Swedish and Low German, one document a letter with its printed
date, place and summary, keyed by hand from the print. 18,982 letters and 31,768 passages: the 23 volumes list 19,113, of
which 69 numbers hold no letter and 66 give a summary with no text. A charter of 1431 from Arneberg in Romedal is found by
`search Arnaberghom`.

`farpahc` adds the first Faroese: three Bible translations (Matthew
1823, Acts and John from the 1937 New Testament) as parsed trees.

`bokselskap` carries Norwegian on past the Middle Ages: the digital
editions of Det norske språk- og litteraturselskap (bokselskap.no),
**460 editions / about 660,000 passages** read from the publisher's own
TEI files — Magnus Lagabøte's town law, hird law and church law of the
1270s in the National Library's critical editions, the medieval ballads
(heroic and troll, legend, nature-myth, historical, knightly and jesting
ballads), the Nidaros missal and breviary of 1519 in their Latin,
Snorri's kings' sagas and
Njála in Norwegian, the Reformation chroniclers and Absalon Pederssøn
Beyer's diary, Petter Dass, Holberg and Wessel, Wergeland, Collett,
Asbjørnsen and Moe's folk tales and legends, Bjørnson, Ibsen, Lie,
Kielland, Skram, Garborg, Hamsun and Undset — novels, plays, poems
and stories beside the historical sources: diaries (Koren's, Kjerulf's,
Amundsen's polar journals), memoirs of 1800–1815 and the letters of
Collett, Ibsen, Kielland, Garborg and Undset, each letter edition
dated by its letters' own datelines. Qvigstad's Sami tales and legends
from Varanger stand in their Northern Sami text beside the Norwegian
translation, and French passages carry their own language. One
document per edition, in the editions' own spelling, the editors'
introductions and apparatus left out: 460 of the site's 484 editions.
Used with the written permission of Bokselskap (9 December 2026),
credited beside every passage to Bokselskap and each edition's
editors; not republished.

## 8ak. The P83 wave — the EEBO door (`eebo-tcp`; P83 — first sync owner-fired 2026-08-27, wired 2026-08-27)

| | |
|---|---|
| **Category** | Everything printed in England, 1473–1700, that the Text Creation Partnership hand-keyed — the early-modern English corpus, and the library's million-crossing wave |
| **Languages** | Early Modern English (`en`, staged `en:early` over nabu-lects v1.2.0 — 20,981 docs by imprint-date inference), with the corpus's own minority lanes riding verbatim: Latin 381 (28 → `lat:ren`), Welsh 59, Scots 27, French, Dutch — `en` at 24,857 docs becomes a top-tier code at a stroke |
| **Size** | `eebo-tcp`: **25,368 docs / 14,716,728 passages** (wave 1 = Phase I, owner-ruled 2026-08-26; Phase II's 34,958 stays a one-line follow-on) — Milton, Raleigh's farewell broadside, Bacon, Donne, sermons, petitions, civil-war tracts, folios; per-document imprint dating (21,435 dated); over the shared `tcp-xml` family (built P82 for CME, proven here at 25k scale: one quarantine in the wave, diagnosed to 20 orphaned combining macrons and recovered same-day) |
| **Licenses** | uniform per-file CC0 1.0 dedication (censused) + the 2026-08-20 grant → `open` |

**Research uses:** the early-modern print world at reading grain —
pamphlet-era polemic beside the CME's Middle English (§8aj) and the
Old English shelves, the full English descent ladder now populated
at every rung (ang → enm → en:early); imprint-dated at scale for
the /dates/ timeline; the germanic desk's English line five sources
strong.

## 8al. Since the EEBO wave — the September–October 2026 shelves (P84–P117)

Seventy-odd registrations landed between the EEBO gate and this
refresh, most of them through the per-phase waves listed here by desk.
Unlike the sections above, this one is a **register, not a review**:
one line per shelf with its live holdings (documents / passages, or
entries for a dictionary; read from the catalog's `source_stats`
2026-10-11) and license class, so every live source is on the map.
Fuller per-shelf sections are written as each wave is reviewed (§10);
meanwhile `nabu list <slug>` prints the shelf card, and
[02-sources.md](02-sources.md) carries each source's access path and
license verbatim. All are wired unless noted.

**Germanic and Dutch.** `corpus-gysseling` — the Corpus Gysseling,
13th-century Early Middle Dutch originals, gold lemma+POS (2,226 /
207,793; `research_private`) · `corpus-oudnederlands` — all surviving
Old Dutch word material 475–1200, gold (89 / 5,745; `research_private`)
· `dta` — the Deutsches Textarchiv, prints of 1473–1969 at page grain
(5,478 / 729,090; attribution) · `perseus-anglit` — Klaeber's Beowulf
with its aligned English (2 / 86; attribution).

**Middle Dutch charters of the fourteenth century.** `crm14` — the Corpus
Van Reenen–Mulder: 3,856 charters of 1300–1400 from the whole Dutch-
speaking area, each dated to its year and placed at its town, in the
original spelling, every word with its lemma, word class and grammatical
features, so `search --lemma schepen` reaches the aldermen of Halen in
1380. It continues the Corpus Gysseling's thirteenth century. Upstream
states no licence; the text is medieval and the annotation is modern
work, so the source is held for private research and not redistributed.

**Byzantine Greek.** `cgpg` — the Calfa/GREgORI Patrologia Graeca: 33
Migne volumes in uncorrected OCR with machine lemmas (silver), the
library's first middle and late Byzantine shelf — Photius, Leo VI,
Theophanes Continuatus, Constantine Porphyrogenitus, Cedrenus and
Skylitzes, Psellus, Theophylact of Ohrid, Zonaras, Choniates, Gregoras,
Palamas, Cantacuzene, Doukas, Glykas — beside eleven patristic volumes;
carved into its works by open-greek-corpus's curated carve plan where
the plan reaches (each carved volume's apparatus kept beside them, the
other volumes whole), one passage per page (attribution). `pta` — the Patristic Text Archive (BBAW):
open Greek editions of the early Christian authors, Severian of Gabala's
homilies to Athanasius, Eusebius, Origen and the Arian-controversy
documents, critical apparatus kept out of the text, each work dated and
placed from the archive's own catalog (licensed per file: attribution,
one CC BY-NC-SA edition) — is registered but not yet wired.

**Attic epigraphy.** `aio` — Attic Inscriptions Online (British School
at Athens, ed. Stephen Lambert): English translations of the
inscriptions of Attica — decrees of the Council and People and of the
demes, laws, dedications, funerary monuments, accounts, ephebic and
prytany lists — line by line, with the translators' footnotes, AIO's own
Greek editions for the AIO and AIUK records, the page's date and
Pleiades-linked findspot, and every record's IG/SEG concordance; the
library's first Attic epigraphy (CC BY-SA 3.0, attribution) — wired
2026-11-04: 4,002 documents / 67,429 passages, the full 3,466-record
corpus with AIO's own Greek for 547 of them.

**Greek inscriptions of Bulgaria.** `telamon` — the Telamon collection of
Sofia University: 172 inscriptions of Thrace and Lower Moesia from the
volumes of *Inscriptiones Graecae in Bulgaria repertae*, in EpiDoc with
restorations marked, 121 of them with a Bulgarian or English translation
held beside the Greek; fifty are dated (99–400 CE), nearly all placed at
their findspot (CC BY-NC 4.0).

**Slavic.** The Slovenian line: `kdsp` — longer narrative prose
1836–1918 (262 / 290,394), `prilit` — the oldest narrative prose
(43 / 8,526), `sl-wikisource` — the Slovene Wikisource's year-dated
works to 1899 (1,539 / 145,035), `mdz-protestant` — 16th-century
Slovene and Croatian Protestant prints, page OCR (6 / 1,518; open).
Croatian and Serbian: `hr-wikisource` — the premodern Croatian cone
(1,390 / 132,052), `elektire` — the Croatian school canon (205 /
375,300; open), `gams-zrcalo` — the 1445 *Zrcalo člověčaskago
spasenja* digital edition (1 / 199), `sr-wikisource` — the Serbian
oral-tradition cone, epic songs and Vuk (4,607 / 581,423),
`vuk-danicic` — the Vuk–Daničić Bible (66 / 31,102; open), `eltec-srp`
— the ELTeC Serbian novels (96 / 150,794), `hrcak-marulana` —
*Colloquia Maruliana*, the journal of Marulić studies with its Latin and
Croatian text editions (644 / 9,757; open, some articles
non-commercial). The other Wikisources:
`bg-wikisource` (26 / 220), `cs-wikisource` (330 / 4,748),
`mk-wikisource` — the 19th-century Macedonian cone (836 / 31,114),
`pl-wikisource` — premodern Polish plus Brückner's etymological
dictionary (1,228 / 15,823; 5,711 entries), `ru-wikisource` and
`uk-wikisource` — the edition-filtered Old East Slavic chronicles
(12 / 429 and 7 / 541). Further: `scripta-bulgarica` — Old and
Middle Bulgarian monuments (124 / 4,491; nc), `scat` — the St.
Petersburg Corpus of Hagiographic Texts, 24 Russian saints' lives in
16th–18th-century manuscripts at folio-side grain (24 / 2,446;
share-alike), `prague-bible-1488` —
Medieval Czech ground truth from the 1488 Prague Bible (31 / 2,939),
`lupac-nt-1440` — the Old Czech New Testament of Martin Lupáč, a
manuscript of 1440, line by line (10 / 7,686; open),
`litopys` — the Ipatiev chronicle and glossaries from Izbornyk
(41 / 964; 923 entries; open), `slouniki-nasovic` — Nasovič's 1870
Belarusian dictionary (35,159 entries; open), and two public-domain
scholarship shelves of uncorrected OCR, `slavistics-pd` — Miklosich,
Berneker, Leskien, Vondrák, Jagić (21 / 5,833) and `archiv-slav-phil`
— the *Archiv für slavische Philologie* vols. 1–35 (33 / 22,348).
`korba` — the KorBa 17th–18th-century Polish subcorpus — and
`elizabeth-bible` — the Synodal Church Slavonic Bible of 1757, 76 books
in a modernized-spelling rendering — are registered but not yet wired.

**Serbian prose in the ijekavian pronunciation.** `eltec-srp-ijk` — 42
novels and story collections of 1867–1913 from the srpELTeC-ijk
collection (Kočić, Ćorović, Ćipiko, Matavulj and others), the companion
of `eltec-srp`; every author died by 1953. Four texts whose authors'
death years could not be established are left out.

**Sinitic.** `classical-modern` — the classical↔modern Chinese parallel
corpus (14,608 / 1,944,934; the `cmn` lane of languages.md),
`zh-wikisource` — censused works, the 全唐文 among them (1,238 / 71,547),
and three rhyme-book shelves from the nk2028 project: `qieyun-restored`
(11,158 entries), `zhongyuan` (5,877; open), `menggu-ziyun` — the
ʼPhags-pa rhyme book (9,446). Instruments: `chgis` (the China
Historical GIS gazetteer — places.md) and `cbdb` (the China
Biographical Database person index behind `nabu person`; nc).

**Japonic.** `ndl-kotenseki` — the National Diet Library's classical-book
OCR, crawled in per-phase slices (61,201 docs; open), `honkoku` — citizen
transcriptions of premodern documents (6,092 / 129,458), `ja-wikisource`
— the premodern era cone (838 / 88,745), `kouigenji` — Ikeda's critical
Genji text (54 / 25,065), `kokubunken` — NIJL TEI editions of the
Kokinshū and Man'yōshū witnesses (3 / 1,723); the `nrct` gazetteer
instrument (places.md).

**Korean.** `okhc` — the Open Korean Historical Corpus historical slice,
now the registry's largest by documents (1,198,779 / 3,542,662; nc;
`lzh`, `ko`, `jpn` lanes). `nrich-geumseokmun` — 한국금석문, the inscriptions
database of the National Research Institute of Cultural Heritage: 12,479
documents / 248,490 passages from some 6,600 inscribed objects, the
Gwanggaeto stele to the Joseon tomb steles, in Literary Chinese with
several scholars' readings side by side and modern Korean translations
(attribution).

**Southeast Asia** (the `sea` desk, all attribution): the DHARMA
corpora — `dharma-khmer` (1,219 / 50,165), `dharma-campa` (121 / 2,728),
`dharma-nusantara` (291 / 5,893), `dharma-javanese-texts` — the kakawin
library and Old Sundanese texts (92 / 46,482), `dharma-pyu` (145 / 629)
— plus `obi-burmese` — the Old Burmese stone inscriptions (1,121 /
25,238) and `ojw` — the Old Javanese Wordnet (3,632 entries).

**Indic and Tibetan.** `dacon` — the Diachronic Annotated Corpus of Newar
(4 / 977); `monlam-lexicon` — the Monlam Tibetan headword lists
(449,829 entries).

**Iranian, Indo-European, and the TITUS corpora.** The gated TITUS
corpora (all nc — contact TITUS for a license grant;
03-unlockable-sources.md §2): `titus-osco-umbrian` (386 / 1,697), `titus-pahlavi` (1,572 /
20,302), `titus-khotanese` (1,648 / 20,279), `titus-sogdian` (364 /
21,354), `titus-manichaica` (542 / 3,089), `titus-bactrian` (123 /
3,537), `titus-tocharian-a` (466 / 5,779). Beside them:
`skjaervo-khotanese` — Skjærvø's catalogue of the British Library
Khotanese manuscripts (2,357 / 14,574; open), `shkz` — the trilingual
Kaʿba-ye Zartošt inscription, aligned (3 / 153; open), `iedc` — the
Invisible East documentary corpus (1,316 / 5,493; open),
`perseus-farsilit` — Hafez's Divan with its aligned English (2 /
17,637), `ganjoor` — the classical cone of the Ganjoor Persian
poetry library, 212 poets from Rudaki to the Qajar divans, one document
per poem and one passage per couplet, dated by each poet's life
(126,165 / 1,453,355; attribution, by the site operator's grant), and
`wiktionary-fa` — English Wiktionary's Persian lexicon as the
kaikki.org extract, the library's first New Persian dictionary
(20,350 entries with etymologies reaching Middle and Old Persian;
attribution).

**Anatolian and cuneiform.** `hittite-glossed` — glossed Hittite texts
with German translation (7,099 / 72,507; open), `aclt` — the Annotated
Corpus of Luwian Texts, gated (266 / 2,682;
`research_private`), `seal` — Sources of Early Akkadian Literature,
gated (408 / 14,953; `research_private`), and two Wiktionary extracts,
`wiktionary-hit` (481 entries) and `wiktionary-akk` (1,348).

**`hetkonk`** — Silvin Košak's *Konkordanz der hethitischen
Keilschrifttafeln* (Hethitologie Portal Mainz): the catalogue of every
Hittite tablet fragment with its script date and findspot. It holds no
text; it gives 23,587 manuscripts of `tlhdig` and 7,052 of
`hittite-glossed` an attributed date, banded on the Hittite periods, and
their place of finding (CC BY-SA 4.0).

**Turkic and Mongolic.** `atmo` — annotated Turki manuscripts from the
Jarring collection (15 / 4,934), `westoldturkic` — the West Old Turkic
loanwords in Hungarian (480 entries), `altaica-shm` — Street's text of
the Secret History of the Mongols (1 / 3,523).
`tr-wikisource` — the Orkhon inscriptions of Kül Tigin, Bilge Kağan and
Tonyukuk in runiform with transliteration, transcription and Turkish
translation (3 / 214), `turkic-pd` — Kuun's Codex Cumanicus, Thomsen's
and Radloff's Orkhon editions and Vámbéry's Kudatku Bilik as
public-domain scans (4 / 2,069), `makhzan` — thirty Ottoman Turkish
manuscripts of 1438–1869 transcribed line by line (30 / 3,762; nc),
`ottoman-ocr` — fifty-nine printed Ottoman books from Evliyâ Çelebi to
the Tanzimat as uncorrected machine OCR (59 / 7,470 pages; nc);
the dictionaries `wiktionary-ota` —
Ottoman Turkish (10,016 entries) and `wiktionary-trk-oat` — Old
Anatolian Turkish (607); and the cognate sets `savelyevturkic` — 32
Turkic languages (905 sets) and `robbeetstriangulation` — the
Transeurasian comparison across Turkic, Mongolic, Tungusic, Koreanic
and Japonic (3,173 sets).

`edcs` — the Epigraphik-Datenbank Clauss-Slaby in the SDAM project's
cleaned snapshot of 2022: the Latin inscriptions of Italy and every
province of the Roman empire, each with its CIL/AE concordance,
findspot, dating and material, the EDCS text beside two cleaned
readings (513,781 / 513,781; about 18,500 in Greek script). Many of
the stones are also in `edh` and `edr`, in other editions.

`edb` — the Epigraphic Database Bari: the inscriptions Christians set
up in Rome from the third to the eighth century, above all the
catacomb epitaphs of the *Inscriptiones Christianae Urbis Romae*, with
pilgrims' graffiti at the martyrs' tombs and papal verse (40,760 /
97,861; Latin, about 3,400 Greek; nc). With `edh` and `edr` it
completes the three founding databases of the EAGLE network.

The small EpiDoc collections, each with translations as sibling
documents: `ircyr` — the Inscriptions of Roman Cyrenaica, mostly Greek,
nearly every text with Joyce Reynolds' English translation (2,360
inscriptions / 5,342 documents); `irt` — the Inscriptions of Roman
Tripolitania, Latin with Greek, Neo-Punic and Latino-Punic, and the Bu
Njem ostraka (1,604 / 3,285); `usep` — the U.S. Epigraphy Project,
ancient inscriptions in American collections (2,432 / 3,993; nc);
`ashli` — the Latin inscriptions of the Ashmolean Museum (470 / 931);
`iospe` — the Greek and Latin inscriptions of the northern Black Sea,
Tyras and Olbia, the Berezan graffiti, Chersonesos and Byzantine Crimea,
with English and Russian translations (1,605 inscriptions).

**Arabic.** `diccas` — the Disaster Corpus in Classical Arabic Sources
(10 / 879; nc); instruments `kitab-reuse` (the KITAB text-reuse
statistics; nc) and `althurayya` (the al-Ṯurayyā gazetteer — places.md).

**Aramaic and Syriac.** `etcbc-targum` — the ETCBC Targum Corpus, the Jewish Aramaic
Pentateuch targums with word-level gold lemmas, glosses and morphology:
Neofiti 1 in its Aramaic (base text and full text with variants),
Pseudo-Jonathan, the Fragment Targums, 39 Cairo Genizah fragments and
Onqelos (47 texts / 25,430 verses; nc) — and `etcbc-syriac` — the ETCBC
Syriac Corpus, morphologically parsed Classical Syriac: Peshitta books,
the Syrohexapla Psalms, the Psalms of Solomon, the Book of the Laws of
the Countries, Ephrem's Prose Refutation against Mani and Sermon on
Nineveh and Jonah, Pseudo-Methodius and three apocalypses (31 books /
18,132 verses; nc) — are registered but not yet wired.

**Mandaic.** `ginza` — the Left Ginza, the second half of the Mandaeans’
holy book, in Bogdan Burtea’s critical edition (Berlin-Brandenburg
Academy, 2025): the Classical Mandaic text in Latin transliteration by
the page and line of Petermann’s 1867 edition, the readings of the other
manuscripts as annotations, and the German translation line for line
beside it (2 / 5,989; CC BY 4.0).

**The Syriac deepening (synced live 2026-11-22).** `etcbc-syrnt` — the
complete Syriac New Testament (the SEDRA III database export of the
1996 BFBS-lineage text, Text-Fabric format): 27 books / 7,957 verses
with word-level morphology on every token (nc). `sedra` — Sedra, Beth
Mardutho's Classical Syriac lexical database (data release 5.0):
35,891 dictionary entries under 3,465 roots, with vocalized spellings,
65,000 attested word forms, glosses in five languages and ~3,000
etymologies, Greek above all (CC BY-NC 4.0, credit Sedra and Beth
Mardutho). `syriac-htr-gt` — two handwritten-text-recognition ground
truths: ÖNB Cod. Syr. 1 (a Serto Pentateuch dated by its own colophon,
140 folios) and St Mark's Monastery ms 36 (an Estrangelo manuscript of
the 12th–14th centuries, 133 bifolios) — 273 page documents / 20,706
transcribed lines, the library's first Syriac manuscript
transcriptions (CC BY 4.0).

**The Hexapla.** `hexapla` — the Göttingen Hexapla Database for 2 Samuel
and the Psalms: the LXX, the MT, the Secunda, Aquila, Symmachus,
Theodotion, Quinta, Sexta and Field's columns, every reading with its
witnesses (19 column books / 16,302 verses; nc) — registered but not yet
wired.
`field-hexapla` — Field's Hexapla (Oxford 1875) for all 39 books: the
readings of Aquila, Symmachus, Theodotion, the Quinta and Sexta and the
others beside the Septuagint, under the Hebrew lemma, with Field's Latin
and footnotes, verse by verse on the Masoretic numbering — a machine
transcription, not fully proofread (39 books / 15,791 verses;
attribution) — registered but not yet wired.

**Romanian.** `typikon-bible` — the 1688 Bucharest Bible, the first complete
Romanian Bible, in the Cyrillic alphabet of the print, each verse tied to
its place in the Church Slavonic canon (79 books / 36,312 verses;
attribution). The same shelf holds two more witnesses of the dump,
synced 2026-11-04: the Elizabeth Bible of 1751 in its Church
Cyrillic print orthography — the un-modernized companion of
`elizabeth-bible` (77 books / 36,961 verses) — and the Bible in Old
Georgian, the Old Testament after the Mtskheta manuscript and the New in
the Athonite translation of Euthymius and George (73 books / 32,425
verses); see §8bd.

**Celtic.** `gpc` — the open subset of Geiriadur Prifysgol Cymru
(89,386 entries).

**The Americas** (the `americas` desk): `guaman-poma` — the Royal Danish
Library's edition of the *Nueva corónica y buen gobierno* (1,189 /
5,911; open) and `ticha` — colonial Valley Zapotec texts in TEI (93 /
1,103).

**Character identity.** `ucd` — the Unicode Character Database core, the
universal character-identity instrument behind `nabu char`.

## 8am. The South Asia opening and the gated Tocharian chain (P118–P123)

The October 2026 arc, in the §8al register shape — one line per
shelf, live holdings read from the catalog 2026-10-13, license class
per source; fuller review sections follow per §10.

**The DHARMA epigraphy estates** (ERC no. 809994; CC BY 4.0):
`dharma-tamil` — the Tamil-country inscriptions, Śaka/Kollam dates
converted (1,267 / 17,993) · `dharma-deccan` — Telugu, Kannada,
Sanskrit and Prakrit epigraphy (1,694 / 27,929) · `dharma-mdt` — the
project's works database (734 records; metadata CC0) · `sii-clean` —
the DHARMA conversions of the printed *South Indian Inscriptions*
volumes: every DHARMA edition, and the per-inscription conversion of
each inscription not yet edited, original ASI editors credited
(expected 18,490 / 314,882; CC BY-SA, repository-wide).

**The literary canon.** `tamilex` — the Hamburg critical editions of
classical Tamil with the per-word gold wordsplit layer (7,830 /
14,972 + 262k gold rows; CC BY-NC-SA by the maintainers) · `madurai`
— Project Madurai's pre-modern e-texts at line grain (755 /
1,214,683; attribution, header carried verbatim) · `kannada-texts`
and `prakrit-texts` — Andrew Ollett's editions, the library's first
individually-named Prakrit (16 / 16,151 and 22 / 27,124; CC BY-SA) ·
`siddham` — the Gupta-era inscriptions with regnal years converted
(427 / 6,334; CC BY-SA) · `paramara` — the Paramāra dynasty's
inscriptions from the Siddham network's Zenodo community, VS/Śaka
years converted and findspots named (114 / 2,373; CC BY) · `shabados` — the Gurmukhī scriptural canon
at line grain (127 / 141,264; public domain).

**The Jain canon.** `pramana-jaina` — the scriptures of the Śvetāmbara
Jains in Ardhamāgadhī, with the Paiṇṇayas and niryuktis in Jain
Māhārāṣṭrī, as Muni Dīparatnasāgara keyed them, read from Pramāṇa:
the Viyāhapannatti, the Upāṅgas, the Kalpasūtra and thirty-five more
works not held from another source (38 / 9,428; research use by
permission, held for private research).

**Newar.** `newar-wikisource` — manuscripts of the Kathmandu valley
typed by the volunteers of "Wikisource Loves Manuscript in Nepal": the
Svasthānī and Aṣṭamīvrata stories, a Rāgamālā songbook, the Caryāgīti,
avadānas and about twenty bhajan books, each placed on Classical, Middle
or modern Newar by its colophon's date (37 / 1,632; CC BY-SA 4.0) ·
`pracalit-htr-gt` — the Newar Vetāla tales in the Berlin manuscript of
1675, keyed line by line in Newa script (1 / 213; CC BY 4.0).

**Odia.** `or-wikisource` — the first Odia texts: Sāraḷā Dāsa's
Mahābhārata (its Ādi Parba, 15th century), the 16th-century Pañcasakhā
— Jagannātha Dāsa's Bhāgabata, Baḷarāma Dāsa's Jagamohana Rāmāyaṇa,
Acyutānanda Dāsa's Harivaṃśa — and the Middle Odia kāvya and song of
Upendra Bhañja, Dīnakṛṣṇa Dāsa, Abhimanyu Sāmanta Siṅghāra and
Kavisūrya Baladeva Ratha, keyed by hand on Odia Wikisource, each on the
Middle Odia stage by its date of composition (CC BY-SA 4.0).

**The scan-indexed cones.** `ban-wikisource` — the Balinese lontars,
manuscript-direct (1,252 / 21,491) · `gu-wikisource` — the Gujarati
bhakti prints (207 / 1,462) · `ms-wikisource` — the Jawi manuscript
cone (64 / 5,081) · `th-wikisource` — the Collected Chronicles to
BE 2473 (92 / 11,006); all texts PD, transcription CC BY-SA.

**The gated chain.** `titus-tocharian-b` — the whole West
Tocharian B chain across the Berlin, London and Paris collections
(gated; contact TITUS for a license grant), with two leaves
identified as Tumshuqese (4,250 / 43,499;
`nc`, never redistributed).

## 8an. The Africa opening (P124)

The continent's first text shelves, in the register shape (counts
read from the catalog 2026-10-13):

**The Ajami manuscripts.** `bu-ajami` — the Boston University NEH
Ajami collection: 80 typed romanized transcriptions of
Arabic-script manuscripts in Hausa, Mandinka, Pular and Wolof —
four languages the library never held — with provenance places on
every item and a third carrying dates (80 / 705; CC BY-NC 4.0,
Fallou Ngom and the collection credited).

**The reference shelf.** `africa-pd` — ten public-domain editions
and grammars on the scan-shelf mold: Griffith's 1913 Old Nubian
texts, the Swahili classics (Steere, Taylor, Büttner, Velten),
the Hausa pair (Schön, Robinson), Hanoteau's Tamachek and Kabyle,
Koelle's Vai (10 / 3,536; public domain on stated print-era
facts).

**The Old Nubian treebank.** `old-nubian-ud` — Innokentii Smirnov's
Universal Dependencies treebank of Old Nubian, the written language
of the medieval Nile kingdoms: 124 sentences in Latin transliteration
from the Miracle of Saint Menas, a homily on church offerings and
short scriptural fragments, each word lemmatized, tagged, parsed and
segmented into glossed morphemes, with Russian or English sentence
translations (one document, 124 passages by file census; CC BY-NC-SA
4.0, the author credited).

**The Estonian print mass (synced live 2026-11-23).** `digar-corpora`
— the DIGAR corpus of freely usable publications from the Eesti
Rahvusraamatukogu: 2,877 Estonian books, most printed 1900–1949 with
an older Fraktur tail, as EstNLTK token tables processed by Peeter
Tinits (Tallinn University, 2018); 580,254 page-scale passages,
dated by print year and placed by imprint from the national
bibliography's own MARC records. The OCR is uncorrected and uneven
by upstream's own caveat; the text is read as printed. CC BY-SA
3.0 EE; credit the National Library of Estonia and DIGAR.

## 8ao. The Baltic littoral and the Armenian lexicon (P139)

Three historical corpora of languages the library never held, and
its first Armenian dictionary, in the register shape (counts read
from the catalog 2026-10-21):

**The Baltic-littoral corpora.** `senie` — SENIE, the Corpus of
Early Written Latvian (AiLab IMCS UL and the Latvian Language
Institute): the written Latvian of 1507–1800, from the earliest
Lord's-prayer specimens through the first catechisms, Mancelius,
Glück's Bible and the Stenders, every run language-tagged (183 /
48,995; CC BY-SA 4.0) · `vks` — the Corpus of Old Literary Finnish
(Kotus, via the Kielipankki Korp API): Agricola's prints of the
1540s to the end of Swedish rule, the 1642 Bible, laws, sermons,
almanacs and the first Finnish newspaper (128 / 65,311; EUPL 1.2,
attribution with share-alike) · `bim-sahcoba` — the historical
Basque corpus (B.I.M. / SAHCOBA): fifteen lemmatized works from
Etxepare's 1545 Linguae Vasconum Primitiae and Leizarraga's New
Testament to the 1782 Avignon Rodríguez (15 / 19,361; CC BY 4.0).

**The Armenian dictionary shelf.** `calfa-lexicon` — the source
files of the Calfa Classical Armenian dictionary: a compiled,
standardized update of NBHL, Bedrossian and Calfa 1861 with
Ačaṙean's etymological dictionary as a working document — 86,067
entries across English and French definition tables and the
etymology file (CC BY-NC 4.0, Calfa credited).

## 8ap. The content-expansion wave (P140)

Eighteen new sources and two canon widens in one window, in the
register shape (counts read from each first sync, 2026-10-21/22):

**The gold annotated classics.** `vedaweb` — the VedaWeb Rigveda:
1,028 hymns / 10,552 stanzas with gold morphology per word, staged
Vedic Sanskrit (CC BY annotation layers; the nc text versions held
unread) · `lasla` — the Liège LASLA corpus: 242 files / 95,974
sentence passages of gold-lemmatized classical Latin, Plautus to
Juvenal (CC BY-NC-SA, the open CIRCSE release).

**The eastern openers.** `lotsawa-house` — Tibetan Buddhist texts
with translations in eight further languages: 6,388 documents /
413,067 passages from the completed nine-language crawl (CC BY-NC,
the site's own crawl grant honored) · `obimd` — the Anyang
oracle-bone corpus: 10,077 rubbings / 21,941 inscription passages,
the earliest Chinese stratum (CC BY 4.0) · `shuowen` — the Shuowen
Jiezi: 11,081 dictionary entries including the encoded 重文
variants, wired into the Han character card (Apache-2.0).

**The canon widens.** `sefaria` grows by the medieval library —
the Rishonim on Tanakh, Mishneh Torah, the Tur, Shulchan Arukh,
Zohar and liturgy: +1,049 documents / 591,400 passages, the
Hebrew shelves staged Medieval Hebrew (per-text licenses screened,
455 ungranted texts excluded by rule) · `cbeta` gains the ten
historical canon editions — 房山石經, 趙城金藏, 永樂北藏, 乾隆藏
and kin: +236 documents / 836,777 passages (CC BY-NC-SA).

**The South-Asian dictionary shelves.** Seven kaikki.org Wiktionary
extracts — `wiktionary-ta`, `wiktionary-te`, `wiktionary-ml`,
`wiktionary-kn`, `wiktionary-pra`, `wiktionary-dv` and `wiktionary-si`:
57,466 entries
across Tamil, Telugu, Malayalam, Kannada, Prakrit (with 20,311
Brāhmī-headword reflex rows), Dhivehi and Sinhala (CC BY-SA/GFDL) ·
`gretil-legacy` — GRETIL's pre-TEI zips: 21 documents / 81,251
passages including the Jñāneśvarī and Rāmcaritmānas with
attributed-era dating (nc, reference-only terms).

**The Wikisource cones, wave 3 complete.** `te-wikisource` — 453
classical Telugu works / 208,794 passages (the Sanskrit-in-Telugu
overlap excluded by rule) · `cy-wikisource` — 321 Welsh prints /
40,126 passages, Salesbury 1547 and both Bibles · `br-wikisource` —
3,155 Breton pages / 137,115 passages · `jv-wikisource` and
`su-wikisource` — 36 and 78 documents in Javanese and Sundanese
scripts (all CC BY-SA).

**The Caucasus-belt instruments.** The `ud` treebanks gain Old
Georgian (GLC) and Middle Armenian (ArmTDP); `wiktionary-recon`
gains the Old/Middle Armenian, Old Georgian and Ossetian extracts
(10,660 entries) — all on the registry's new Caucasus anchors.

## 8aq. The reading instruments (P141)

A read-side window over data the previous waves had already fetched
— no new sources, four new ways in (counts from the 2026-10-22
builds):

**Translations search.** `search --translations` reaches the ~302k
passages whose translations ride INSIDE annotations rather than as
sibling documents — cdli's #tr lines, Coptic Scriptorium, the
Hittite glossed corpus's German, eBL, Old Dutch, St Gall Priscian
and nine more — bm25-ranked over a dedicated fulltext lane, each hit
pointing back at the original passage.

**The morph façade, widened.** Six more tagset families decode
through `--morph`: the Diorisis Greek analyses (12.9M), the ETCBC
Hebrew/Aramaic features of BHSA and the Scrolls, OpenScriptures
Hebrew, the CorA German/Slovene msd sets, and Menota's Old Norse msa
— with upstream word glosses (`--gloss`) joining the search on BHSA,
the Egyptian AES, Achemenet and the Hittite tlhdig.

**Word senses.** The Digital Corpus of Sanskrit's 531,573
sense-tagged gold tokens resolve against the held sense bank:
`nabu sense` finds passages by sense id, name or gloss, and
`show --senses` reads a passage's token senses back.

**Sign concordances.** The cuneiform character card carries the
printed sign-list numbers — Labat, AKS, ATU1, PGSL, MZL↔KWU, the
eBL names and the Attinger value conventions: 17,090 concordance
rows over 2,555 signs, precompiled.

Beside the instruments: a layout-aware segmenter for Wilkens's Old
Uyghur dictionary (49,621 records measured clean — the adapter
follows), the Sefaria kind fold now reading the deep category path
(commentary classes as exegesis at the next replay), atomic fetches
with persisted cone membership for the scan-indexed Wikisource
family, and a parallel test runner that cut the suite from ~7 minutes
to ~90 seconds.

## 8ar. Linear A and the Old Uyghur lexicon (P142)

Two scripts the library could not read before (counts from the first
syncs, 2026-10-22):

**`sigla`** — the SigLA palaeographic database of **Linear A**, the
undeciphered script of Minoan Crete: 787 inscriptions / 3,097
sign-group passages (Haghia Triada, Khania, Phaistos, Zakros,
Knossos…), every sign attestation classified and read, 760 of 787
dated through the new Minoan ceramic-phase bands, every one placed at
its find-site (CC BY-NC-SA). The data ships as OCaml Marshal blobs;
the new decoder family reads them natively and re-encodes them
byte-identically as its own proof.

**`wilkens-oui`** — Wilkens's *Handwörterbuch des Altuigurischen*
(Göttingen 2021, CC BY-SA): 49,619 dictionary entries of Old Uyghur
glossed in German and Turkish, segmented from the book's positioned
PDF text layer with the entry stacks, column wraps and homonym
numbering preserved — the first real Old Uyghur dictionary shelf,
49,619 + 2 named skips reconciling exactly against the measured
49,621 records.

Beside them, the phase's rails: the sidecar harvest (Hebrew Bible
clause/phrase grammar on every span, the Scrolls' lexeme crosswalk
censused, the Middle German corpora's lost normalization and
segmentation lanes restored), a measuring stick for the parallels
engine (recall@K over six censused gold sets, baselines pinned), the
convention every future paid-model enrichment must land on, and the
person card now listing catalogue mentions (rulers, authors,
eponyms) beside its authority cards.

## 8as. Iron Age Hebrew epigraphy and the small verified shelves (P143)

Counts from the first syncs, 2026-10-22:

**`extrabiblical`** — the ETCBC's machine-readable corpus of
Non-Masoretic texts related to the Hebrew Bible: 13 books / 1,800
verse passages with the full BHSA-style morphology and clause/phrase
constituency — the Arad and Lachish ostraca, Kuntillet ʿAjrud, the
Siloam tunnel inscription, the Ketef Hinnom amulets, the Mesad
Hashavyahu petition, the Mesha Stele (Moabite), the Deir ʿAlla
plaster text, three Qumran Cave 1 scrolls and two rabbinic works
(CC BY-NC). The only Iron Age Hebrew epigraphy with parsed grammar
anywhere, every book dated to its era and placed at its find-site.

**`memis`** — the MEMIS epigraphic corpus of medieval and early
modern inscriptions in Slovenia (ZRC SAZU, CC BY-SA): 51 Latin
inscriptions of Koper and Piran / 473 line passages, from a 1st-century
stele to the painted 1709 elogium of Piran, each with the editor's
expanded reading beside a diplomatic layer, 49 of 51 dated by their
own origDate.

**`meloniromance`** — 5,419 expert Romance cognate sets (Meloni,
Ravfogel & Goldberg 2021; CLDF edition, CC BY): each a Latin etymon
with its Italian/Spanish/Portuguese/French/Romanian reflexes in broad
IPA, feeding the cognates desk through the dictionary-reflex seam.

**`etruscan-loans`** — curated Etruscan→Latin loan edges from
Wiktionary's category pages (199 Latin lemmas, 69 marked borrowed,
76 citing the Etruscan form in Old Italic script), the Tyrsenian
counterpart of the Sabellic loan shelf.

Beside them: Monier-Williams citations deep-mined (the full 871-row
works-and-authors key, ib. propagation, parenthetical-headword ties
and root families — passage-grain citations tripled, with Manu and
Pāṇini re-split to verse and sūtra grain), the Coptic shelf re-pinned
to v6.3.0 with parallel-witness links, Greek-loan donor edges, a
morph decoder and the CoNLL-U features joined, the Sahidic psalter in
the psalms alignment hub, print-dictionary citations (BDB, the Wb)
resolving to the held reference scans, and the reference shelf itself
grown by the public-domain scan batches (ANE, Hebrew, Egyptian,
Ossetic, Baltic, Semitic, Celtic — the last bringing Zeuss/Ebel's
Grammatica Celtica and Holder's Alt-celtischer Sprachschatz Bd. II).

## 8i. The local shelves — canonical memory (architecture §16)

Phase 19 gave the canonical layer a doctrine for data that is **authored
or acquired, not downloaded** — local shelves with `sync_policy: local`
(no upstream, no network — `sync --all` never touches them), written only
through their sanctioned gateways. Phases 20–24 grew the family to four,
and P84 added a fifth:

- **`local-language`** — the language-dossier shelf, **live**: one
  Markdown file per code under `local/shelves/local-language/` (YAML front
  matter for name/family/extras, free prose as curated context,
  provenance-headed accretion sections per witness). The owner-fired
  migration is complete — one dossier per curated code deriving the
  catalog's `language_records` (name/family/context lanes plus the
  IE-CoR witness sections), and the `config/languages.yml` ledger seed is
  retired: the dossiers are now the single home of language curation.
  Edit a dossier in any editor, `nabu sync local-language` re-derives the
  card. `nabu ingest --shelf language CODE` scaffolds a new one.
- **`local-library`** — the owner's own shelf: PDFs, scans, offprints,
  and articles as manifest-catalogued collections, page-grain text
  extraction (mutool) where a text layer exists, `research_private` by
  default — catalogued and searchable locally, never served over MCP
  without per-call opt-in, never redistributed. `related:` manifest lines
  are derived into the links journal as `kind=reference` edges. In use
  since the first ingests, mixed `research_private`/`nc`/`open` per item
  (counts private by rule). `nabu ingest`
  (ops §13) is the front door — and since P20-0 it **takes http(s) URLs**
  too, downloading first (redirects followed, atomic staging, the given
  URL recorded in the manifest's `source_url:` lane), with metadata
  candidates derived mechanically and confirmed interactively,
  AI-assisted (`--assist`), or scripted (`--yes`).
- **`local-source`** — the shelf-dossier shelf (P24-0), **live**: one
  Markdown + YAML dossier per registered source under
  `local/shelves/local-source/` — the curated 1–3-sentence content
  description served on `nabu list` cards and MCP `nabu_status`, plus
  themes, key-work urns, and accretion sections. One dossier per
  registered source, seeded
  by `nabu list --export-source-dossiers` and owner-edited thereafter;
  `rake site:check` gate-checks dossier-vs-library.md mention drift
  (never generates). Written only through `Nabu::SourceShelf`.
- **`local-notes`** — the owner-annotation shelf (P24-1), registered and
  **empty until the first `nabu note`**: scholia of one's own on ANY urn
  the corpus knows (documents, passages, ranges, dictionary entries),
  one YAML topic file per grouping, appended through `nabu note URN
  "TEXT"` (resolution-checked; `--force` for deliberately dangling notes
  on planned material). Notes render on `show`/`define`/`links` footers
  and are MCP-served by default, withheld wherever their target document
  is withheld.
- **`local-lemmas`** — the silver-lemma shelf (P84-1): the raw output
  of `nabu lemma-enrich` campaigns as JSONL shards under
  `local/shelves/local-lemmas/<language>/`, written only through
  `Nabu::LemmaShelf`. Model output costs hours to regenerate, so it lives
  on a permanent shelf rather than in `db/`; it reaches search only when
  projected on request (`lemma-enrich --index-only`) and is always
  labelled silver ([lemma-enrichment.md](lemma-enrichment.md)).

## 9. Library-wide capabilities

- **Full-text search** with per-language folding (Greek final-sigma and
  diacritics, Latin u/v i/j, Old English æ/þ/ð, Slovene long-s, cuneiform
  determinative stripping, generic diacritic folding for IAST Sanskrit) —
  `bin/nabu search`, FTS5 under the hood.
- **Lemma search** (`search --lemma`) over the treebank shelf (§6), the
  ORACC gold layer (§8), goo300k (§8e), damaskini (§8e), Coptic
  Scriptorium (§8f), CorPH (§8l), and every gold shelf since — **47
  gold languages / 21,898,832 rows** (2026-10-11 census; §6 and
  languages.md list the pools), plus the always-labelled silver tier
  (30,999,504 rows in 15 codes, `--gold-only` to exclude);
  ranking-independent `urn:` filtering; hits carry dictionary glosses where
  the reference shelf (§8c) knows the lemma. **Morphology facets**
  (`--morph case=dat,number=pl`, P13-6) filter by gold morphology — one UD
  vocabulary façade over UD feats and PROIEL positional tags.
- **Proximity search** (`search A --near B [--window N]`, P14-8): TLG-style
  collocation probing, FTS5 NEAR over the folded forms, lemma-aware (the
  anchor expands to attested surface forms).
- **Fragment search** (`search --fuzzy FRAGMENT`, P16-4): substring
  matching anywhere in a passage, mid-word included — `']μηνιν αει['`
  typed straight off a damaged edition (brackets stripped, then the usual
  per-language folding). Character-trigram index scoped to the documentary
  shelves (`fuzzy_index: true` on papyri-ddbdp + oracc + edh — corpus-wide
  would cost ~15×). **Live in production**: **1,713,135 passages indexed**
  (fulltext.sqlite3 at 2.3 GB with the index aboard) — EDH joined the
  indexed scope at its 2026-07-13 sync (§8g) — and the BGU 6.1470 mid-word
  Odyssey demo runs against the real index.
- **Timeline** (P15-2, extended P16-3 and P17-2): `document_axes`
  (migration 008) holds **705,186 dated/placed records covering 687,393
  documents live** (as of 2026-07-28) — CDLI tablet dates (337,572
  documents, the largest contributor), Italy's EDR (115,590, via the
  P47-r3 MetadataDates projection), EDH inscription dates (81,441),
  HGV for the papyri (59,777), ORACC catalogue/period/regnal dates (24,818), the
  Slovene goo300k/IMP year-suffixed urns (747), Coptic manuscript dates
  (340), and TOROT chronicle AM annals (350 records over 5 chronicles).
  `search --from/--to/--century/--place` scope by signed historical year
  (negative = BCE, no year 0) and provenance; `show` prints the timeline line
  ("date: 292 CE · Oxyrhynchos"); `--century -7` reaches the Assyrian
  letters. By 2026-10-11 the lane holds 1,469,660 records over 1,430,111
  documents, 1,344,411 of them dated.
- **Document facets** (P17-2, migration 009): `document_facets`
  (genre/province/material/object_type, `?`-certainty preserved in `raw`)
  with `search --type/--province/--material` composing with the date/place
  filters. **Live at 256,518 rows** since the EDH sync + rebuild (§8g).
- **Alignment hub** (`align REF`, MCP `nabu_align`): one citation rendered
  across every witness of a registered work (`config/alignments.yml`) —
  the parallel NT (**fifteen registered witnesses**, §8b) and OT (Septuagint ↔
  Vulgate ↔ English); registry-driven, rebuild-safe, per-witness license
  labels. **Collation** (`align REF --collate [--base LABEL]`, P15-4) diffs
  the witnesses into a compact apparatus per (language, script) group,
  cross-script witnesses rendered undiffed and labelled honestly.
- **Intertext** (`nabu parallels URN`, MCP `nabu_parallels`, P15-1):
  passage-anchored quotation/echo discovery — query-time 4-gram phrase
  probes over the existing FTS index (zero new schema), rarity-weighted,
  elision-folded (Matthew 4:4 finds LXX Deuteronomy 8:3); gold-lemmatized
  anchors also get rare-lemma "echoes". `--batch SCOPE` (P16-1) mines a
  whole source or urn prefix and persists the hits as journal edges.
- **Formula mining** (`nabu formulas SCOPE`, P15-5): the same gram
  machinery pointed inward — repeated formulas within a corpus slice,
  ranked by count × length (Homer's ὣς ἔφαθ' 72×; `Beowulf maþelode`;
  `saga hwæt ic hatte`). `--batch SCOPE` (P16-2) persists each formula as
  a star of edges (hub = first locus, the gram riding each edge's detail).
- **The links graph** (`nabu links URN`, MCP `nabu_links`, P16-1/P16-2):
  the mined cross-reference graph read back — every batch-produced edge
  touching a urn, grouped by kind (parallel, formula, cognate), each with
  native evidence and a provenance footer naming the producer run (scope,
  params, code version, date). Edges live in two stores read as one
  (architecture §15): the cheap lanes in `db/links.sqlite3`, re-derived by
  every `nabu rebuild`, and the heavy mined layers (the parallels scopes)
  in `local/mined-links.sqlite3`, re-mined only by `nabu links mine SCOPE`
  and shown with their mine date; `show` grows a one-line
  `linked:` footer when edges exist. Seeded so far: **5,089 parallel**
  edges (Matthew anchors), **395 formula** edges (ASPR refrains as stars),
  and **360 cognate** edges (NT got×chu, per-edge meet detail). A fourth
  kind, **reference** (local-library `related:` manifest lines, P19-4),
  has its producer shipped and zero edges until the first ingest (§8i).
- **Dictionary lookup** (`define LEMMA`, MCP `nabu_define`): §8c —
  including `define *proto-form` on the reconstruction shelves.
- **Etymology walk** (`nabu etym LEMMA`, MCP `nabu_etym`, P14): attested
  lemma → reconstruction(s) → the proto chain, with cognates and corpus
  attestation counts. The P17-3 multi-hop closure (chains through the four
  intermediate proto shelves) and the `borrowed` flag with "(loan)"
  rendering are **live**, and since 2026-07-14 so are the three
  expert-curated witnesses (§8h) — IE-CoR cognate sets, LIV verbal roots,
  and de Vaan's Leiden chains ride the same walk beside kaikki's. The
  `--long` cognate lists name each code inline from the filled names
  census (`[zle-ort · Old Ruthenian]`, `[gkm · Medieval Greek]`).
- **Cognates in parallel** (`nabu cognates TARGET`, MCP `nabu_cognates`,
  P15-3): the hub × reflex-crosswalk join — verses where witnesses in ≥2
  languages use reflexes of the same root (got salt ~ chu соль at \*sḗh₂l;
  ~300 NT verses / 30 roots for got×chu, sub-second), each hit naming its
  meet shelf (a gem-pro meet for a Slavic word reads as a borrowing).
  `--batch WORK` (P16-2, journal migration 002) persists the whole-work
  map as cognate edges, the meet (`ref · root [shelf]`) riding each edge.
- **Vocabulary profiling** (`nabu vocab URN`, P14-3): lemma-frequency
  profile against the gold corpus — distinctive vocabulary by log-odds,
  hapax legomena; `--by-century` (P15-2) plots the dated corpus, or a
  word's diachrony, across centuries.
- **Language cards** (`nabu language CODE`, P18-4, rehomed P19-1): the
  desk reference for every code the library surfaces — the 30 corpus
  languages and the **803-code** Wiktionary etymology universe the `etym`
  cognate lists expose (`gkm`, `zle-ort`, `zlw-opl`…). One card: name,
  family, curated context, live holdings (zero fields suppressed);
  unknown codes miss honestly with a family hint; ~0.2 s. The card's
  authored layer now lives in the **`local/shelves/local-language/` dossier
  shelf** (one dossier per curated code, §8i; the ledger seed is
  retired), the derived names census is **filled** (160 name records from
  the owner's wiktionary resyncs — the inline `[code · Name]` rendering
  in `etym --long` is active), and the live-count joins complete the
  card.
- **Ingest — the intake front door** (`nabu ingest FILE...`, P19-5,
  URL intake P20-0/P20-1): the second sanctioned canonical-write gateway
  (after the dossier shelf's) — copies your PDF/scan/article into the
  local-library shelf (§8i, never moves the original) **or downloads an
  http(s) URL first** (redirects followed, the given URL recorded as
  `source_url:`), derives metadata candidates mechanically (PDF
  metadata, filename heuristics, sha256), validates before any append,
  and confirms interactively, AI-assisted (`--assist
  script/ingest-assist-claude` prefills the prompts with a model's
  suggestion), or scripted (`--yes` plus flags); then syncs the shelf
  and prints the minted urn. `--shelf language CODE` scaffolds a
  language dossier; `--shelf source SLUG` a source dossier (§8i).
- **The content census** (`nabu list [SOURCE]`, P22-1): the what-is-held
  view beside `status`'s sync-state view — bare, one line per shelf with
  document/passage/entry counts, languages, and the effective
  license-class mix; with a SOURCE, one shelf's card (identity, credit
  line, dossier description, per-language breakdown, timeline and facet
  coverage). `--documents`/`--entries`/`--collections` enumerate with
  filters; `--source SLUG` also joined search/export as a filter in the
  same packet. A bare `nabu list SOURCE --lang CODE` (no enumeration flag,
  P44-r1) implies the natural mode by content kind — a dictionary shelf
  lists entries, a text shelf documents — and announces the implication in
  the header; name `--documents`/`--entries` to override.
- **Owner notes** (`nabu note URN [TEXT]`, P24-1): annotations on any urn
  the corpus knows, resolution-checked before any write, stored as plain
  YAML on the `local-notes` shelf (§8i) and rendered on
  `show`/`define`/`links`; `nabu note URN` alone reads back what you
  said, `--list` enumerates, `--force` records a deliberately dangling
  note on planned material. Notes are canonical memory — retired by
  editing the topic file, never deleted by the tooling.
- **Shelf dossiers + the drift gate** (`rake site:check`, P24-0): every
  registered source carries a curated dossier (§8i) served on `list` and
  MCP `nabu_status`; the rake task flags presence/mention drift between
  the dossiers and this document at every gate.
- **News & citability** (P19-3): the project site carries a dated News
  section with an Atom feed (`/feed.xml`, jekyll-feed) — one honest entry
  per phase gate — and the repository ships `CITATION.cff`; tagged
  releases follow the release rail (ops §12: version bump → tag → GitHub
  release → Zenodo DOI).
- **Starter shelf** (`nabu quickstart`, P18-2): the curated first-run set
  — sblgnt + proiel + iswoc + lexica, 693 MB measured, minutes to sync
  through the ordinary fetch → load → index path — ending with the first
  three commands (seven-witness `align`, lemma search, `define`).
  Idempotent; one source's failure never stops the rest; `--list` prints
  the set without syncing.
- **`--long` everywhere** (P15-8, house rule): every truncated list —
  vocab hapaxes, etym reflexes, align ranges, parallels evidence — has the
  same escape hatch.
- **Discovery accounting** (P11-7): every sync prints
  `discovery: N selected · M skipped-by-rule · Q quarantined · K unrecognized`
  (plus `· C collided` when present) — silent
  ingestion gaps are structurally visible.
- **Citation-native retrieval**: `show <urn>` with range support
  (`:1.1-1.32`), suffix display by default, `--full-urn` for scripts.
- **Concordance** (`concord`): KWIC lines with fold-aware matching that maps
  hits back to pristine (accented) text.
- **Parallel display** (`show --parallel`): §7.
- **MCP server** (**read-only tools**: `nabu_search`, `nabu_show`,
  `nabu_concord`, `nabu_align`, `nabu_define`, `nabu_etym`,
  `nabu_parallels`, `nabu_cognates`, `nabu_links`, `nabu_status`,
  `nabu_place`, `nabu_char`, `nabu_signs`, `nabu_clarify`, `nabu_entity`,
  `nabu_lemma`, `nabu_collocates`, `nabu_keywords`, `nabu_freq`, `nabu_list`, `nabu_language`,
  `nabu_vocab`, `nabu_person`, `nabu_kind` — see
  `docs/mcp.md`): exposes the library to Claude and other MCP
  clients. Every passage carries `license_class` + `source` so quoting
  decisions are informed. All licensed shelves including `nc` are served;
  `research_private`/`restricted` are excluded by default with per-call
  `include_restricted: true` opt-in — the freising shelf (BY-ND → 27
  `research_private` documents, §8e) is the first source behind that
  gate, and the local-library shelf (§8i) defaults behind it too.
- **Protection stack**: upstream deletions are attic'd, never propagated
  (`retired_upstream` documents stay searchable); content-hash ledger
  (`local/history.sqlite3`) survives rebuilds AND restores (local/ is in the
  backup's permanent set); rsync backup to mounted volume +
  restore drill (`rake ops:drill`) proves the collection is reconstructable.
- **Health**: trend rules (spike/collapse/creep/stale), golden-query replay
  (13 goldens), remote drift + license-baseline probes — with honest drift
  vocabulary (P15-7: `up=unpinned` when no baseline pin exists, never a
  fake "ok"; `health --backfill-pins` seeds pins from the ledger; P16-0:
  the license column stays silent on sources it never checked; P19: a
  BEHIND verdict older than the last ok sync renders `up=?(re-probe)`
  instead of a stale alarm — found live when a re-synced source still
  read BEHIND from a 15-hour-old cache). A
  `license_watch:` registry key (P16-5) lets `health --remote` watch a
  source's upstream license page for changes — candidates are recorded
  commented-out in `config/sources/`, none enabled yet (owner decision).
  P18-7 folds the mechanical **postcondition invariants** into every
  `health` run: failed-run and partial-load surfacing, flag-vs-artifact
  and synced-vs-populated mismatches, pending migrations, and a
  **quarantine baseline** in the ledger so only the delta from the audited
  anchor alarms (the EDH 27 are anchored; the standing papyri stubs go
  quiet). Its first contact with the live library correctly surfaced the
  two real pending items — among them the then-empty language-names
  census, since filled at the owner's wiktionary resyncs. An optional
  `sync --review CMD` hook (off by default) pipes each sync summary to an
  external AI reviewer.
- **Licensing split**: `attribution` shelf (Perseus ×2, First1K, papyri,
  EDH — ~99% of documents) is redistributable with credit; `nc` shelf
  (GRETIL, treebanks, MW, Coptic Scriptorium's stricter class) is
  non-commercial research use — fine for private/AI-assisted work, not for
  republishing. Both are served everywhere (CLI and MCP) with per-passage
  license labels.

## 10. Review plan

This document goes stale the moment a sync or a phase lands. Standing plan:

1. **Every phase gate** (before the PR): refresh the header totals and any
   table a packet touched; new source = new section. This is part of the
   gate's README-truthfulness pass — the orchestrator owns it. The public
   site (`site/`, P17-9) is refreshed in the same pass — its numbers are
   COPIED from this file and README with their as-of dates, never
   re-derived (contract: site/MAINTENANCE.md). Every gate also adds a
   dated News entry (`site/news/_posts/`, P19-3) distilled from the gate's
   worklog line; a gate that cuts a tagged release additionally runs the
   release rail (ops §12: CITATION.cff bump → tag → GitHub release →
   Zenodo DOI).
2. **After every owner-fired real sync**: re-read `bin/nabu status` and the
   per-source counts; update sizes if drift >1%. Cheap — one query per table.
3. **Quarterly full review** (next due **2027-01-11**; the 2026-10-11
   refresh rewrote the header and added the §8al register): re-verify every
   number from the live db, re-examine the "research uses" claims against
   what actually got used (MCP query logs are a signal once they exist),
   prune sections describing capabilities that changed, cross-check against
   the development planning so this document doesn't diverge on what's
   planned vs. shipped (the capability history: docs/history/improvements.md).
4. **Trigger-based**: a license-baseline probe alarm (health §) or a
   quarantine-count change on any source obliges an immediate spot-update of
   the affected section.

Numbers are always read from the live catalog read-only; this file never
becomes the source of truth — it's the map, the catalog is the territory.

## 8at. The Sinhala Tipiṭaka (P144)

Counts from the first sync, 2026-10-23:

**`tipitaka-lk`** — the Buddha Jayanthi Tripiṭaka as tipitaka.lk
(Path Nirvana) proofread it: the whole Pāli canon in Sinhala script,
each printed page facing its Sinhala translation, plus the
aṭṭhakathā — the Pāli commentaries on all three piṭakas in the
Chaṭṭha Saṅgāyana text — and Buddhaghosa's Visuddhimagga, each with
its own Sinhala translation. 563 documents / 456,967 passages held
as Pāli–Sinhala pairs, entry for entry on the printed page, with the
edition's variant-reading footnotes and witness sigla riding every
passage (CC BY-ND, on tipitaka.lk's condition that the text is kept
in sync upstream and never corrected locally; granted by Path
Nirvana, by email 2026-10-22). Beside SuttaCentral's roman-script
Mahāsaṅgīti (§8m), the library now holds two independent witnesses
of the canon — and its first complete Sinhala translation layer.

## 8au. Old Frisian (P146)

Counts from the first sync, 2026-10-27:

**`corpus-oudfries`** — the Old Frisian corpus (Instituut voor de
Nederlandse Taal; compiled, lemmatized and PoS-tagged by Rita van de
Poel): 177 manuscript witnesses / 14,136 lines / 235,462 tokens of
the medieval Frisian legal record — the Seventeen Statutes and
Twenty-Four Landlaws across the great codices (Codex Roorda, the
Rüstringen, Emsingo, Fivelgo and Hunsingo manuscripts, Jus
Municipale), c. 1200–1550, East and West of the Lauwers. Every token
carries lemma and part of speech; witness and composition dates,
regions and the legal-genre ladder are mined. Held under INT's
research terms (the corpus owner's release permission, published in
the INT catalogue 2026-10-23). The Germanic desk's twentieth member
closes the continental West Germanic gap: Old Dutch, Old Saxon
ancestry and now Old Frisian sit beside Old English and Old Norse.

## 8av. The P148 arrivals — Neo-Assyrian persons, the French stage, Old Written Estonian

Counts from the first syncs, 2026-10-28:

**`pna`** — the Prosopography of the Neo-Assyrian Empire as a person
authority (Jauhiainen & Alstola's network dataset, University of
Helsinki, from Radner & Baker eds.): 17,387 persons under PNA's own
disambiguated names, with name language, gender, reign era,
profession, place and origin, and 25,164 person-text attestations —
17,789 of them resolving to tablets the library holds (2,273 of the
2,275 State Archives of Assyria texts), so `nabu person` walks from
Assurbanipal to the letters that name him. CC BY-SA 3.0.

**`dprr`** — the Digital Prosopography of the Roman Republic
(King's College London; Mouritsen, Robb, Bradley's Linked Data
edition) as a person authority behind `nabu person`: the senators
and office-holders of the Republic under their disambiguated names,
with offices, dates, filiation and the sources that attest them.
CC BY-NC 4.0.

**`theatre-classique`** — Paul Fièvre's Théâtre Classique: 1,939
French plays in their printed editions, 1550s–1930s — Corneille,
Molière, Racine and the whole repertoire around them, with front
matter, cast lists and Gallica permalinks; 1,601,085 passages, every
play dated (title-page year or the site's period band) and 889
placed by imprint city. Fetched from DraCor's public mirror; held
non-commercially per the files' own CC BY-NC-SA marks.

**`vakk`** — Vana kirjakeele korpus, the Corpus of Old Written
Estonian (University of Tartu): the completed crawl's full load,
3,052 texts / 148,875 passages — sermons, court protocols, and the
earliest Estonian print from 1524 onward. Reconciled exactly against
upstream's own census. The Baltic desk's Estonian line now runs from
the Reformation to the national awakening.

## 8aw. The P150 arrivals — Jäschke's dictionary, ancient Italy's lexicon, Ming–Qing poetry, and two million connections

Counts from the first syncs, 2026-10-29:

**`jaschke-1881`** — H. A. Jäschke's *A Tibetan-English Dictionary*
(London 1881), the Tibetan desk's reference dictionary, as a
public-domain page-image shelf: 696 leaf documents pinned to the
University of Toronto scan, every page linked to its archive.org
reader view. A deterministic converter between Jäschke's
romanisation and Unicode Tibetan ships beside it — the quality oracle
for the planned full transcription, already catching the print's own
misprints against its Corrections page.

**`lexicon-itant`** — the DigItAnt Lexicon of the ancient languages
of Italy: 809 entries across sixteen languages (Oscan, Umbrian,
Venetic, Faliscan, South Picene and their neighbours), each with
attested forms, inscription citations, Buck semantic fields and
etymological chains up to Proto-Italic and Proto-Indo-European.
Held non-commercially per the project's README.

**`lzh-collection`** — the nk2028 collection's distinct remainder:
twenty Ming–Qing poetry collections (42,303 lines, CC0) from Shi
Kefa to Zhao Yi, chosen by a duplicate census that left the
collection's ten classics to the kanripo editions already held.

**The Sefaria connection graph.** 622,476 cross-reference edges —
commentary, targum, quotation, the Masoretic cross-reference
apparatus — now ride the links layer wherever both ends are held,
so a verse answers with its commentaries: Jonah 1:1 opens onto
II Kings, Radak, Abarbanel and the Talmud's retellings.

## 8ax. The P152 arrivals — historical Yiddish, and Ben Sira beside the Mishnah

Expected counts from the fixture-time censuses (the gate's first syncs
confirm them):

**`pcmep`** — the Parsed Corpus of Middle English Poetry (Richard
Zimmermann, release Nov 2025): 56 poems / 21,621 hand-parsed
sentences of Middle English verse, c. 1150–1420 — The Grave, Poema
Morale, the Proverbs of Alfred, The Owl and the Nightingale, King
Horn, Havelok, Sir Orfeo, Amis and Amiloun, Laurence Minot, Wynnere
and Wastoure, the Siege of Jerusalem, Hoccleve's Letter of Cupid.
Every sentence carries its full PPCME2-scheme parse and the verse
line breaks; each poem is staged by the corpus's own period band.
Held for private research under the pcmep.net terms (no
redistribution).

**`ppchy`** — the Penn Parsed Corpus of Historical Yiddish (Beatrice
Santorini, 2021): 63 texts / 17,861 hand-parsed sentences, about
206,000 words of Yiddish from the oldest dated letter (Regensburg,
1478) through Elia Levita's Bovo-bukh, the Cracow and Prague prints,
the Tsenerene, Glikl's memoirs, the laments for the Khmelnitski
massacres, the court testimony preserved in the responsa (c. 1413–1686,
each item dated), Nakhman of Bratslav and Joseph Perl, to Hirshbeyn's
*Grine felder*, Olsvanger's folk jokes and the YIVO grammarians. Every
sentence carries its constituency tree; every text is dated, the West
and East Yiddish division rides as a facet. Romanized (YIVO-style), not
Hebrew script; held non-commercially (CC BY-NC-SA 4.0). The Germanic
desk's first Yiddish.

**`sefaria` — the Second Temple shelf.** Ben Sira in Kahana's Hebrew
text and the Schechter–Taylor Cambridge edition (1899) with their
English, and Megillat Ta'anit — the Hasmonean scroll of feast days in
its Warsaw 1874 print with the Hebrew scholion, and two English
renderings: +7 documents / 1,885 passages. The category's modern Hebrew
retroversions of Greek works (Judith, Maccabees, Wisdom, Jubilees,
Philo, Josephus) stay out by design.

## 8ay. The P153 East-Asian slice — Tibetan collected works, bamboo-slip manuscripts, a Japanese biographical dictionary

Expected counts from the fixture-time censuses (the gate's first syncs
confirm them):

**`bdrc-transcriptions`** — BDRC's page-aligned Tibetan etexts (CC0):
the Asian Classics Input Project's *Sungbum* transcriptions of 119
collected works (gsung 'bum, 79,572 woodblock-print pages), Palri
Parkhang's Nyingma collected works and gter ma (11,133 manuscript
pages) and the UC Berkeley dbu med transcriptions (8,866 pages) —
about 1,160 etext volumes / 99,571 pages, each page cited by its BDRC
scan. Text only: the page images stay with BDRC.

**`baley-manuscripts`** — the library's first Warring States and Han
manuscripts: Julien Baley's graph-level transcriptions of the Anhui
University, Shanghai Museum, Tsinghua, Peking University, Guodian,
Fuyang, Dingxian and Jeongbaekdong slips — the Odes, the Laozi, the
Analects, the Jinteng and Jigong chapters, Cao Mo zhi zhen and the
Anda poems: 19 witnesses / 4,626 lines, every line carrying its slip
numbers and its alignment to the received text (CC BY 4.0).

**`haga-jinmei`** — 芳賀矢一『日本人名辞典』(1914), the NIHU dataset of
the Meiji biographical dictionary: 54,558 entries on Japanese persons
from antiquity to the Meiji era, full entry text, readings and page
references (CC0).

**`comenius`** — the LINDAT TEI editions of Jan Amos Komenský's
devotional and consolatory works, twelve texts from the 1978 critical
edition with the prints' readings and margin notes carried as
annotations (12 / 1,384; CC BY 4.0).

**`cleasby-vigfusson`** and **`zoega`** — the Old Norse dictionary
pair: Cleasby–Vigfusson's *An Icelandic-English Dictionary* (1874;
35,207 entries) and Zoëga's *A Concise Dictionary of Old Icelandic*
(1910; 29,951 entries), both from Sampo Silvennoinen's JSON editions
(MIT; the texts public domain) — the Norse shelf's first dictionary
layer.

## 8az. The Pacific opening (P154)

**`ebible-pacific`** — the library's first Oceanic and Micronesian
running text: eBible.org's public-domain Pacific Bibles as USFM —
*Ka Baibala Hemolele*, the Hawaiian Bible in its 1868 revision and its
own period spelling (66 books / 31,102 verses), the American Bible
Society's Chamorro Gospels, Acts and Psalms (6 / 7,245), and the
Pohnpeian New Testament and Psalms in the old alphabet (28 / 10,415;
open) — registered but not yet wired.

## 8ba. The Sixth Council Tipiṭaka with its subcommentaries, and the Ming examination records (P154)

Expected counts from the fixture-time censuses (the gate's first syncs
confirm them):

**`osbct`** — the Sixth Buddhist Council (Chaṭṭha Saṅgāyana) Tipiṭaka
in the romanised edition of the Ministry of Religious Affairs, Yangon
(2008, from the Myanmar edition of 2001), as IEBH / BTHAR's Unicode
corpus: the canon, its aṭṭhakathā and — new to the library — its
ṭīkā, 118 volumes / 89,512 paragraphs, every paragraph carrying the
printed apparatus (variant readings with their witness sigla, and
cross-references). A third witness of the canon beside SuttaCentral's
Mahāsaṅgīti and tipitaka.lk's Buddha Jayanthi edition, and a second of
the commentaries beside tipitaka.lk's CST text. Held non-commercially:
the edition's own notice permits free, non-commercial distribution
(the deposit's derived data are CC BY 4.0).

**`tianyige`** — the Tianyi Pavilion's Ming examination records
(天一閣藏明代科舉錄): 312 printed records of the provincial, metropolitan
and palace examinations, 1371–1684 — the examiners, the questions of
the three sessions, the rosters of graduates and the model essays with
their examiners' comments — 312 documents / 38,711 page transcriptions,
each dated by its reign year and linked to its scan on Wikimedia
Commons. Machine-read and uncorrected (labeled on every record; check
the scan before citing); the dataset's machine translations are not
taken (CC0).
## 8bb. The P154 arrivals — the Suda in English, the HMML manuscript catalogue

**`suda-translations`** — the Suda On Line: the complete collaborative
English translation of the Suda, the 10th-century Byzantine
lexicon-encyclopedia, 31,341 entries in 27 Adler-letter documents, each
with its notes, bibliography, keywords and the names of its translator
and vetters (CC BY-NC-SA). Every entry keeps its Adler number, the key
to the held First1K Greek.

**`hmml-reading-room`** — the Hill Museum & Manuscript Library's
Reading Room catalogue, its Syriac and Ethiopic cataloguing: 18,892
manuscripts and prints from the churches and monasteries of Iraq,
Turkey, Lebanon, Syria, India and Ethiopia and the European libraries
that hold their books — shelf marks, dates, places of origin, scripts,
contents, authors and genres — with 11,196 incipits in Syriac, Ge'ez,
Amharic, Garshuni and Arabic as searchable text (CC BY 4.0, the weekly
dataset).
## 8bc. The P154 dictionary wave

**`fsv-lexica`** — Språkbanken's three Old Swedish dictionaries for the
fornsvenska corpus: K.F. Söderwall's *Ordbok öfver svenska
medeltids-språket* (1884–1918; 22,572 entries) and its supplement
(1925–1973; 19,172), and C.J. Schlyter's glossary to the medieval laws
(1877; 10,067) — Swedish-language articles with the books' citations,
keyed by hand at Språkbanken, every entry under its lemgram so the
three books meet on one key (CC BY 4.0).

**`littre`** — Émile Littré's *Dictionnaire de la langue française*
(1863–1877; 78,483 articles) in the oeuvres/littre TEI: definitions,
pronunciation, citations from the 17th-century canon the
theatre-classique stage holds, and the HISTORIQUE sections that quote
Old and Middle French century by century — each article tagged with the
earliest century Littré quotes it from (CC BY-SA).

**`mahan-kosh`** — Bhai Kahan Singh Nabha's *Gurushabad Ratnakar Mahan
Kosh* (1930), the Sikh encyclopedic dictionary of the Gurbani
vocabulary, in its original Punjabi: 64,218 entries, 60,196 with the
full Gurmukhi article (its quotations, etymologies and cross-references)
and every entry with its volume and page in the 1930 print — the
dictionary for the shabados Gurbani shelf (the 1930 text public domain,
the packaging CC BY 4.0).

**`dpd`** — the Digital Pāḷi Dictionary (Bodhirasa Bhikkhu and
contributors): 89,763 Pāḷi headwords of the canon and commentaries,
each with its meaning, grammar, root, construction and Sanskrit
parallel — the dictionary for the suttacentral and tipitaka-lk Pāḷi
shelves (non-commercial, CC BY-NC-SA 4.0).

**Twenty-two Wiktionary extracts** (kaikki.org; CC BY-SA + GFDL) give
the held languages without a dictionary their first English-glossed
shelf, each with its etymology chains and descendant trees. Historical:
`wiktionary-enm` (Middle English, 56,687 entries), `wiktionary-non`
(Old Norse, 11,403), `wiktionary-got` (Gothic, 23,034),
`wiktionary-fro` (Old French, 9,280), `wiktionary-frm` (Middle
French, 4,956), `wiktionary-sco` (Scots, 6,042), `wiktionary-syc`
(Classical Syriac, 3,911), `wiktionary-arc` (Aramaic, 2,396),
`wiktionary-br` (Breton, 2,336), `wiktionary-dum` (Middle Dutch,
2,342), `wiktionary-gmh` (Middle High German, 2,142), `wiktionary-osp`
(Old Spanish, 1,501), `wiktionary-gmq-osw` (Old Swedish, 1,440),
`wiktionary-pro` (Old Occitan, 695), `wiktionary-ofs` (Old Frisian,
654) and `wiktionary-okm` (Middle Korean, 1,033). Modern, for the held
languages' later text: `wiktionary-sh` (Serbo-Croatian, 70,466 — for
the Serbian and Croatian shelves alike), `wiktionary-ca` (Catalan,
198,685), `wiktionary-ko` (Korean, 64,457), `wiktionary-et` (Estonian,
13,549), `wiktionary-pa` (Punjabi, 10,749) and `wiktionary-oc`
(Occitan, 7,521).

**`med-headwords`** — the Middle English Dictionary's own entry list
(University of Michigan; the editors' list of October 2023, used by
their permission): 57,094 entries with the printed headword, the
variant and early spellings, the normalized search forms, the part of
speech and the MED entry id — no definitions, but the key from a
spelling met in a Middle English text to its MED entry online.

**`lane-lexicon`** — Edward William Lane's *Arabic–English Lexicon*
(London, 1863–1893), the standard dictionary of classical Arabic in
English, in the Perseus/Alpheios digital edition (CC BY-SA 3.0 US):
48,795 entries under 5,087 roots, each with its printed page, the
derived-verb paragraphs kept beside their root and the internal
"see" references resolved.

## 8bd. The P155 arrivals — the TCP's American and eighteenth-century collections, early-modern manuscripts, the Grand Tour, and an Arabic lexicon

**`evans-tcp`** — Early American Imprints, Series I (Evans), as keyed
by the Text Creation Partnership: 5,012 documents / 1,724,124 passages
of everything printed in British America 1639–1800 that the TCP
hand-keyed — Puritan sermons and election-day orations, broadsides,
almanacs, the Revolutionary pamphlet war, early state papers and the
first American novels — over the same `tcp-xml` family as `eebo-tcp`
(§8ak), per-document imprint dating throughout (per-file CC0, open).

**`ecco-tcp`** — the TCP's keyed selection from Eighteenth Century
Collections Online: 3,101 documents / 2,697,714 passages of
British print 1700–1800 — Defoe, Swift, Pope, Johnson, Hume, the
periodical essayists, political economy and sermons — the century that
completes the TCP ladder between `eebo-tcp`'s 1473–1700 and Evans's
America (per-file CC0, open).

**`wiktionary-ar`** — the Arabic entries of the English Wiktionary
(kaikki.org extract): 36,974 glossed entries with etymology chains and
descendant trees, fully vocalized Arabic-script headwords with their
romanizations — the Arabic desk's first English-glossed lexicon,
joining the twenty-two extracts above (CC BY-SA + GFDL).

**`typikon-bible`, widened** — two witnesses join the 1688 Bucharest
Bible (§8al): the 1751 Elizabeth Bible in full Church Cyrillic
orthography as printed (77 books, 36,961 passages) and the Georgian
Bible of the Mtskheta tradition — the Old Testament after the
17th–18th-century Mtskheta manuscript, the New Testament in the
11th-century Athonite translation (73 books, 32,425 passages) — every
verse aligned across the three witnesses and the library's other
Bibles by canonical address.

**`emmo`** — Early Modern Manuscripts Online (Folger Shakespeare
Library): 100 English manuscripts of 1552–1697 transcribed word by word
— the letters of the Bagot family of Blithfield and the More family of
Loseley (John Donne's letters of 1602 about his secret marriage among
them), with other family papers, depositions, orders and a receipt —
each page in its original spelling, with the project's regularized
spelling beside it (CC BY-SA 4.0).

**`grand-tour`** — Grand Tour digital (Herzog August Bibliothek
Wolfenbüttel): four German travel journals of 1652–1702 edited from the
manuscripts — a journeyman apothecary's wanderings, Christian August of
Schleswig-Holstein-Norburg's diary, Duke Ludwig Rudolf's Danish and
Swedish journey, the Bevern dukes in Italy and France — page by page,
with the places and persons they name linked to GeoNames and the GND
(CC BY-SA 4.0).

## 8be. The P156 arrivals — Armenian epigraphy, the Jesuit mission press, the Tangut rhyme dictionary, the Pentaglot, and the Nôm lexica

**`armepic`** — ArmEpiC, the Armenian Epigraphic Corpus (EPFL Digital
Humanities Laboratory): the ArtsakhEpiC collection, 50 inscriptions /
374 line passages from the monasteries, churches, bridges and
cross-stones of Artsakh, 1183–1998 and mostly thirteenth-century —
donation records of the abbots and princes of Khachen at Gandzasar and
Dadivank, building texts, khachkars and memorial lines, each stone
transcribed diplomatically, lemmatized, dated, mapped and translated.
Written Classical Armenian (grabar) with Middle Armenian vernacular
features (CC BY-NC 4.0; the photographs are not covered and not held).

**`ninjal-textdb`** — NINJAL's Text Data Sets for the history of
Japanese, the Kirishitan slice: the Jesuit mission press's *Feiqe no
monogatari* (1592), *Esopo no fabulas* (1593) and *Contemptus Mundi*
(1596) as 3 documents / 22,105 line passages in the mission's own
Portuguese-based romanization — the phonetic record of Late Middle
Japanese as spoken around 1600 — with NINJAL's kanji-kana layer beside
every line, and the 1603 *Nippo Jisho*'s 32,878 headwords on the
dictionary shelf as `nippo-jisho` (all CC BY 4.0).

**`ptg`** — the Pentaglot (*Wuyi hebi jiyao* 五譯合璧集要) in DILA's
TEI edition: 1,070 Buddhist technical terms in Sanskrit, Manchu,
Mongolian and Chinese held as four language-headed shelves (`ptg-san`,
`ptg-mnc`, `ptg-cmg`, `ptg-lzh`, 4,276 entries in all) — the library's
first Manchu-headed and first Classical Mongolian dictionaries
(public-domain text, the digital edition CC BY-SA 3.0 TW).

**`wenhai`** — Mathieu Beaudouin's Digital Wenhai (Cambridge): all
3,085 records of the native Tangut rhyme dictionary in Unicode Tangut
with their fanqie chains and the Gong and Beaudouin reconstructions —
the library's first Tangut holding, and the backbone of Tangut
phonology (CC BY 4.0).

**`wiktionary-vi`**, **`wiktionary-za`**, **`wiktionary-tyz`** — the
kaikki.org Wiktionary extracts for Vietnamese (52,107 entries, with
the chữ Nôm layer: 9,112 character records carrying their Nôm and
Hán-Việt readings, and the Hán-Nôm spellings of ordinary words),
Zhuang (3,577 entries, the one open structured Sawndip lexicon — 3,659
Han-derived spellings, unencoded characters as ideographic description
sequences) and Tày (1,501 entries recording Nôm Tày) — the Han-script
vernacular lexica of the Việt–Tai borderlands (CC BY-SA + GFDL, as
Wiktionary).

## 8bf. The P157 arrivals — the Latin liturgy and chant wave, with the Greek and Slavic service books

**`divinum-officium`** — Divinum Officium (the Divinum Officium
Project, after Laszlo Kiss): the traditional, pre-1970 Roman Breviary
and Missal whole in Latin — 4,003 files of propers of the season and
the saints, the commons, the Vulgate psalter verse by verse, the
Ordinary of the Mass, the Roman Martyrology and the Rule of St
Benedict, from the 1888 Ratisbon breviary through the 1960 rubrics,
with the Monastic, Cistercian and Dominican uses and the local propers
of Rome, Bavaria, Brazil and the Netherlands. The texts are public
domain by the project's own statement; the project's modern-language
translations are deliberately not held.

**`gregobase`** — GregoBase (the Gregorio community): the shared
transcription database of Gregorian chant, some eighteen thousand
chants of the Roman rite — office antiphons and responsories, hymns,
the Mass propers and ordinary, sequences and litanies — transcribed
from the Solesmes and Vatican books and medieval witnesses such as the
Hartker antiphoner, each held as its sung text with the full GABC
notation beside it and its Cantus ID where upstream records one. CC0;
the few chants upstream itself flags as copyrighted are left out.

**`cantus`** — the Cantus Database (Dalhousie / McGill DDMAL, dir.
Debra Lacoste): the long-running inventory of the chants of the
medieval Latin Office, chant by chant across 305 manuscript and
printed sources — each record the text as its scribe spelled it,
with the standardized spelling beside it, its folio, feast, office,
genre, mode, Volpiano melody and Cantus ID, dated and placed by its
manuscript. Non-commercial terms; incipit-only records are censused
and not carried as text.

**`analecta-hymnica`** — the *Analecta Hymnica Medii Aevi* (Dreves,
Blume and Bannister, Leipzig 1886–1922), the foundational 55-volume
edition of medieval Latin liturgical poetry — hymns, sequences,
rhymed offices, tropes and rhymed prayers — as public-domain
archive.org scans of the Toronto/PIMS copies, one document per volume
and one passage per page of uncorrected OCR, so the scan should be
cited rather than quoted.

**`glt`** — the Greek Orthodox Archdiocese of America's liturgical
texts (glt.goarch.org, compiled and maintained by Fr. Leo Schefe): the
Byzantine service books in Greek, one page per service — the twelve
Menaia, the Octoechos, the Triodion and Pentecostarion, the Horologion
and the Euchologion — in polytonic Greek with the red rubrics kept
apart from the sung and spoken text, line by line. Public domain by
the maintainer's own statement, with error reports invited.

**`ponomar`** — Ponomar (Aleksandr Andreev and others): the Hours of
the Orthodox Church in Synodal Church Slavonic, as the Ponomar
liturgics suite stores them — the fixed prayers and responses, the
Creed, the prayers of St Basil and St Ephrem, and the troparia and
kontakia of the Octoechos week and of Lent, each with its tone, in
full Church Cyrillic orthography with titla and accents (GPL-3.0).

## 8bg. The P160 arrivals — the early-modern Europe wave

**`stationers-register`** — the Stationers' Register Online (Giles
Bergel and Ian Gadd, CREATe, University of Glasgow): the copy entries
of the Stationers' Company of London, the guild that controlled the
English book trade from its royal charter of 1557. To secure the right
to print a work, a member brought it to Stationers' Hall, where the
Clerk entered it in the Register: the member's name, the title, the
licensing authority, the fee paid. Registers A to D run here from July
1557 to 1640 — 10,453 entries covering ballads, sermons, almanacs,
proclamations, plays, news pamphlets, schoolbooks and translations,
the fullest record of what the presses of Elizabeth I, James I and
Charles I proposed to print (CC BY 4.0 / BY-SA per the site).

**`statutes-realm`** — Statutes of the Realm, volumes 5–7 (1625–1701):
the Acts of the Parliament of England from the accession of Charles I
to the last full session of William III, in John Raithby's Record
Commission edition (1819–20), as British History Online serves it,
double-rekeyed. The Petition of Right, the Long Parliament's acts, the
Restoration settlement, the Bill of Rights and the Toleration Act, the
Act of Settlement — 661 documents with Raithby's marginal summaries
and collation footnotes riding as annotations (Public Domain, per
page).

**`korpus16`** — Korpus 16 (Inštitut za slovenski jezik Frana Ramovša,
ZRC SAZU; ed. Kozma Ahačič): the whole printed output of the Slovene
Reformation — 45 books on nearly 13,000 pages, 1550–1595, in a
double-keyed transcription reviewed against the prints. Slovene became
a written, printed language in these books: Trubar's *Catechismus* and
*Abecedarium* of 1550 were the first Slovene books, and the
half-century after them brought catechisms, hymnals, Dalmatin's
complete Bible (1584), Bohorič's grammar and Megiser's dictionary
(CC BY-SA 4.0).

**`mazarinades`** — the Antonomaz corpus (Projet ANTONOMAZ, Sorbonne
Université): the pamphlets of the Fronde (1648–1653), the civil wars
of the Parlement and the princes against the regency of Anne of
Austria and Cardinal Mazarin. Paris's presses turned out thousands:
libels and satires against "le Mazarin", open and forged letters,
burlesque verse in Scarron's manner, dialogues, prophecies, news
sheets, and the printed acts of the crown and the Parlement — 3,067
pamphlets here, classed by Moreau's *Bibliographie des mazarinades*
and its supplements, OCR'd page by page (CC BY 4.0).

**`socinian-letters`** — *Die sozinianischen Briefwechsel* (Akademie
der Wissenschaften und der Literatur Mainz with the Johannes a Lasco
Bibliothek Emden): the correspondence of the Socinians — the
antitrinitarian Polish Brethren of the Ecclesia minor, centred on
Raków — and their circle across Europe, 1545 to 1744, from the
Sozzinis' own exchanges to Stanisław Lubieniecki's great comet
correspondence of the 1660s with Hevelius, Huygens and Oldenburg —
1,869 transcribed letters, mostly Latin (CC BY 4.0).

**`noscemus`** — the NOSCEMUS Digital Sourcebook (Stefan Zathammer,
Universität Innsbruck, ERC project NOSCEMUS): the machine-read text of
over a thousand printed books of early modern science written in
Latin, from a Venetian medical tract of 1479 onward — medicine,
astronomy, botany, mathematics, alchemy; Kepler, Bacon, Gessner — in
every form the learned Latin of the period took. The text is
uncorrected Transkribus HTR, declared as such on every document
(CC BY 4.0).

**`leme`** — LEME, *Lexicons of Early Modern English* (ed. Ian
Lancashire, University of Toronto): the word-books of English from
Caxton's day to Johnson's — over three hundred dictionaries,
hard-word glossaries, spelling lists, herbals, glossed texts and
antiquarian treatises printed or written c. 1475–1755, from Elyot's
Latin dictionary, Palsgrave's French grammar and Florio's Italian
*Worlde of Wordes* to Cawdrey's *Table Alphabeticall*, Cotgrave,
Minsheu, Blount, Bailey and Johnson's *Dictionary*, with Old English,
Welsh, Hebrew, dialect and thieves'-cant glossaries among them. Each
work is its own shelf, every word-entry kept in the print's spelling
with its explanation, its sub-entries, the language LEME tagged it
with, the modern OED headwords LEME mapped it to, and the editors'
notes on OED antedatings (CC BY 4.0).

## 8bh. The P164 arrivals — the Latin charters wave

**`formulae-open`** — **5,164 documents / 5,281 passages**: the
public-domain charter editions of the Hamburg Formulae – Litterae –
Chartae project, early medieval Latin charters and royal diplomas
c. 700–1300 from the classic printed editions with hand-corrected
OCR. St. Gallen (Wartmann) and Freising (Bitterauf) are the largest
blocks, beside Redon, Stavelot-Malmedy, the Marmoutier cartularies,
Tours, Anjou, Gorze, Hersfeld, Schäftlarn, Zürich, the Lombard
charters of the Codice diplomatico longobardo, and the diplomas of
Pippin III, Charlemagne (MGH DD Karol. 1), Karlmann and Ludwig der
Jüngere. Every charter carries its editor's regest and dating
(4,983 bounded dates), 1,984 their issuing place. Licensed file by
file: CC BY 4.0 for nearly all (`attribution`), the Eudes of Blois
and Marmoutier Perche collections CC BY-NC-ND 4.0 (`nc`).

**`llct1`** — **519 documents / 9,227 passages**: the Late Latin
Charter Treebank 1 (Timo Korkiakangas, University of Helsinki),
private charters of Lombard and Carolingian Tuscany, AD 714–869,
written mostly at Lucca — livello leases, sales, offerings, dowries,
exchanges, court notices and testaments from Schiaparelli's Codice
diplomatico longobardo, Brunetti's Codice diplomatico toscano and
the Lucca Memorie e documenti. Every one of its ~226,000 words is
hand-annotated with lemma, morphology and dependency syntax and
marked formulaic, free or subscription; each charter carries its
year, place of issue, scribe, and whether it survives as original
or copy. The sister of the UD-held LLCT2 (CC BY 4.0).

**The Mongolic shelf** (three sources): **`mnc-wikisource`** — 21
documents / 1,359 passages of real Manchu text from multilingual
Wikisource: the Manchu Veritable Records (juan 1–4), the 清文啓蒙
primer, Qianlong's Ode to Mukden, the Treaty of Nerchinsk, the Seven
Grievances, the Samjeondo stele, the Manchu Sunzi, and more — in
Manchu script and romanization, with the works' Literary Chinese
layers beside them (CC BY-SA). **`shiratori-shm`** — Shiratori
Kurakichi's 音訳蒙文元朝秘史 (1943): the romanized interlinear
Secret History of the Mongols over Ye Dehui's edition, 632 scanned
pages via the NDL bulk route — a second Middle Mongol witness beside
the held Street edition (public domain). **`mongolic-pd`** — the
public-domain reference canon for Manchu, Classical Mongolian and
Written Oirat: fifteen volumes from Zakharov's great Manchu–Russian
dictionary (1875, searchable Cyrillic transcription) through
Kowalewski's three-volume Mongolian dictionary to Pozdneev's Kalmyk
dictionary and Jülg's Siddhi-Kür — scanned pages with declared-OCR
honesty, each volume claiming its prose language and naming the
language it presents. **`zkt-wikisource`** — the library's first
Khitan: the eight small-script inscriptions keyed on multilingual
Wikisource — four Liao epitaphs of 1091–1101, the Kaesŏng mirror, two
ink inscriptions in the White Pagoda at Hohhot and the bilingual
Langjun stele of 1134 with its Chinese text — one passage per
inscribed column, the script undeciphered and kept as glyphs (CC BY-SA).

## 8bi. The P165 arrivals — the mass-digitization wave, first leg

**`blbooks`** — **2,497 documents / 230,206 passages**: the British
Library's Digitised Books (the Microsoft digitisation, BL Labs JSONL
release) at their pre-1800 cone — overwhelmingly English drama and
verse, Elizabethan and Jacobean plays through Restoration comedy to
the eighteenth century's odes, epistles and farces, with a small
continental shelf from a Paris Plutarch of 1510 onward. Raw period
OCR, declared as such (long s reads as f; every page carries the
OCR's own confidence score): a searchable finding aid to the printed
page, not an edition. CC0 metadata over Public Domain Mark texts.
The 19th-century decades (ten more tarballs, ~47k books) remain
upstream for later cones.

**`dbnl`** — **3,653 documents / 950,870 passages**: the DBNL
public-domain collection (KB, the national library of the
Netherlands) — edited, hand-corrected transcriptions of Dutch and
Flemish literature from the Hulthem manuscript's abele spelen
(Esmoreit, Lanseloet van Denemerken) and the Dutch incunabula
through the Golden Age (Hooft, Bredero, Vondel, Cats, Huygens,
the emblem books) to the novels, periodicals and philology of the
nineteenth century. Each title carries DBNL's dating of its
witness, printing history, genre and authors with life dates, and
is cited by printed page. Mostly Dutch with Latin, French and
Middle Dutch shelves; public domain, offered "voor elk doel" —
credit DBNL and the KB.

**`nb-no`** — the Nasjonalbiblioteket (Norway) cone, opening: the
national library's keyless per-page ALTO texts for public-domain
books, taken at the declared cone — everything pre-1700 plus all
years of Old Norse, Latin, Greek and the Sámi languages (1,910
items / 530,042 pages censused; the paced crawl fills it slice by
slice, oldest and rarest first). The first slice holds Verelius'
Index linguae veteris Scytho-Scandicae (1691) and the 1733
Íslendingabók. Library OCR, declared per book with its engine;
explicit public-domain license ("selv for kommersielle formål").

**`wellcome`** — the Wellcome Collection cone, opening: keyless
per-volume OCR text over the catalogue-snapshot census — 31,883
pre-1800 Public Domain Mark volumes censused (13,262 Latin), the
paced crawl filling it Latin-first at the library's own requested
rate of one request per thirty seconds. The first slice holds 43
sixteenth-century Latin medical volumes. Passages are ~2,000-
character segments, declared never-pages (upstream ships each
volume's text as one unbroken line); raw OCR, declared. The
medical canon of early modern Europe — fever tracts, herbals,
anatomies — arrives here slice by slice.

**`nb-no`, `wellcome`, `blbooks`, `dbnl`** together open the
mass-digitization rail: national- and research-library OCR at
declared cones, each with a resumable ledger, each honest about
what OCR is.

## 8bj. The P171 arrivals — the Greek wave opens, and the whole of Old Prussian

**`cllg-sc`** — **366 documents / 94,713 passages**: the Inria CLLG
Sources Chrétiennes corpus — the Greek (and six Latin) texts of the
Éditions du Cerf *Sources chrétiennes* series in the series' own
critical editions, from the Apostolic Fathers, Justin and Clement
through Origen, Athanasius, the Cappadocians and Chrysostom to
Symeon the New Theologian and Nicholas Cabasilas. Each text rides
its printed volumes' full bibliography (editors, years, CPG
numbers) and the series' citation scheme as the passage grain.
CC-BY structure over texts under the French critical-edition case
law; credit the CLLG (dir. Thibault Clérice, Inria ALMAnaCH).

**`cllg-freed`** — **6,290 documents / 1,258,099 passages**: the
TLG E canon, freed — the CLLG's re-release of the Thesaurus Linguae
Graecae CD-ROM texts as citeStructure TEI, by way of Peter Heslin's
Diogenes export. Homer to the Byzantine chroniclers: epic, lyric,
drama, historiography, philosophy, oratory, medicine, mathematics,
scholia, lexica, the Fathers and the fragmentary authors, ~5,000 of
its works held nowhere else in the library. The single largest TEI
source to date — it roughly quadruples the library's Ancient Greek
and carries the TLG canon's own century datings and author epithets
onto the timeline and the kind axis. CC0 texts, CC-BY structure.

**`titus-old-prussian`** — **34 documents / 2,704 passages**: the
complete written record of Old Prussian, the extinct West Baltic
language — Catechisms I and II (Königsberg 1545), Abel Will's
Enchiridion (1561), the Elbing Vocabulary's 802 German–Prussian
entries, Simon Grunau's vocabulary in its variant copies, and the
minor fragments with the Basel epigram. A diplomatic edition after
Mažiulis (data entry W. Euler, TITUS version J. Gippert), every
printed line a passage with its German lane riding as annotation.
Gated — contact TITUS for a license grant; held non-redistributable,
credited wherever displayed; `prg` joins the
registry's West Baltic branch beside the East Baltic shelves.

**`titus-old-lithuanian`** — **186 documents / 52,748 passages**: the
Old Lithuanian prints in TITUS's diplomatic editions — Mažvydas's
Katekizmas (1547, the first Lithuanian book), his Ambrosian hymn and
baptismal Forma, the Wolfenbüttel Postil's 75 manuscript pages,
Szyrwid's Punktai sakymų, the catechisms of Daukša (1595), Vilentas
(1579), Lysius (1719) and Engel, the Dzūkian prayers, and
Donelaitis's *Metai* — every printed line or verse a passage, the
prints' German, Polish, Latin and Greek lanes riding as annotations
(data entry Gelumbeckaitė, Dini, Ardoino, Thies, Young, Ritter,
Keydana). Gated — contact TITUS for a license grant; held
non-redistributable, credited wherever displayed; `lit` staged
`lt:old` on the East Baltic shelf.

**`titus-old-albanian`** — **283 documents / 25,748 passages**: the
Old Albanian books in TITUS's diplomatic editions — Buzuku's
*Missale* (1555, the first Albanian book), Blanchus (Bardhi)'s
*Dictionarium Latino-Epiroticum* (Rome 1635) with its occasional
Turkish equivalents, Bogdani's *Cuneus Prophetarum* with its facing
Latin, Casasi's *Breve compendio*, and Matrënga's *Dottrina
christiana* (1592) with its modern-orthography interlinear — the
printed line or paragraph as the passage, the Latin, Italian,
Turkish and Greek lanes as annotations (data entry Hock, de Vaan,
Demiraj). Gated — contact TITUS for a license grant; held
non-redistributable, credited wherever displayed; `sqi` staged
`sq:old`.

**`titus-old-frisian`** — **248 documents / 2,581 passages**: Old
Frisian law in TITUS's editions — Thomas F. Shannon's Corpus of Old
East and West Frisian Texts (the Ten Commandments and Seventeen
Statutes after the Hunsingo manuscripts, the Londriucht, the
privilege of Charlemagne, *Thet Freske Riim*, the Skeltana Riucht)
and the Brokmer Recht after Buma–Ebel (data entry Forschungsstelle
des Deutschen Rechtswörterbuchs, Heidelberg) — the legal sentence as
the passage. Gated — contact TITUS for a license grant; held
non-redistributable, credited wherever displayed; bare `ofs`.

## 8bk. The P174 arrivals — the Dutch newspaper press, and the French books of the ancien régime

**`delpher-newspapers`** — **8,559 documents / 68,690 passages**: the
seventeenth-century Dutch newspaper press, complete as Delpher's open
archive holds it — from the very first issue, the *Courante uyt
Italien, Duytslandt, &c.* (Amsterdam, 14 June 1618), through the
courantes and tijdinghen of twenty-two papers to 1699, the *Oprechte
Haerlemsche courant* and the Republic's French-language gazettes
among them. The issue is the document, the article the passage, each
with the paper, date, place of publication and per-page OCR
confidence (the hand-corrected pages marked as such). Issue texts are
public domain; the archive rides CC BY 4.0 (KB, Nationale Bibliotheek
van Nederland), credited on every hit. `nld` bare, the French
gazettes `fr:cls`. The eighteenth- and nineteenth-century zips stay
enumerated future slices.

**`pleias-french-books`** — **6,477 documents / 1,107,938 passages**
(the complete pre-1700 cone): French books
printed to 1699 from the BnF's public-domain shelves, as digitized by
Gallica and re-hosted by PleIAs — the royal print of the ancien
régime (édits, déclarations, lettres patentes, ordonnances, arrêts,
coutumes), the grand-siècle stage, the Fronde's verse, pulpit
oratory, letters, dictionaries and grammars; 166 books printed
before 1600. Machine OCR as upstream ships it (long s as f, u/v as
printed), never an edition; the page segment is the passage, cited
by ordinal. Credit Gallica / Bibliothèque nationale de France and
PleIAs on every hit; kind read from the title's form noun where one
speaks. The cone is complete; the post-1700 widens stay deliberate
future calls.

## 8bl. The P176 arrivals — the comparative dictionaries of five families

The Lexibank wave: eight CLDF comparative dictionaries, every one a
cognate-set shelf on the `etym` desk, each set headed by its
reconstruction where upstream gives one and by its concept where it
does not, members as reflex rows with loan and doubt flags carried.
All eight CC BY 4.0, credited on every hit.

**`acd`** — **10,857 cognate sets / 110,825 reflexes**: the
*Austronesian Comparative Dictionary* (Blust, Trussel & Smith) — the
monumental reference of the family, Proto-Austronesian and
Proto-Malayo-Polynesian reconstructions over 1,063 varieties from
Taiwan to Madagascar to Hawaiʻi, with Blust's etymon essays riding
the set bodies and the borrowing records flagged. **`tlopo`** —
**2,821 sets / 38,139 reflexes**: *The lexicon of Proto Oceanic*
(Ross, Pawley & Osmond, vols 1–6) — the material and natural world
of the Oceanic speakers, semantically organized. **`mcd`** —
**1,707 sets / 16,592 reflexes**: the *Micronesian Comparative
Dictionary* (Bender et al. 2003). **`uralex`** — **3,792 sets /
9,614 reflexes**: UraLex 2.0, Uralic basic vocabulary across 27
languages with Proto-Uralic heads and curated loan records naming
the donor. **`sagartst`** — **5,120 sets / 12,179 reflexes**: the
Sino-Tibetan Database of Lexical Cognates (Sagart et al. 2019), Old
Chinese (Baxter–Sagart), Old Tibetan, Old Burmese and Tangut among
its fifty varieties. **`csd`** — **1,193 sets / 17,902 reflexes**:
the *Comparative Siouan Dictionary* (Rankin et al. 2015),
Proto-Siouan reconstructions with subgroup protoforms. **`dyenindoeuropean`** —
**2,388 cognate classes / 14,752 judgments**: Dyen, Kruskal & Black's
1992 Indo-European lexicostatistical database, the Swadesh-200 lists
of 95 modern languages. **`saenkoromance`** — **465 sets / 5,092
reflexes**: Saenko's Romance Swadesh wordlists over 43 varieties,
Dalmatian and Ladin beside the dialect continua.

The second wave, three CC BY-NC 4.0 sets (each credited on every
hit, nc-fenced like the library's other nc shelves). **`peirosst`**
— **1,806 sets / 13,798 reflexes**: Peiros's *Comparative
Sino-Tibetan Wordlists* (2004), 110 concepts over the family's
breadth, upstream's own class numbering kept as given.
**`kitchensemitic`** — **665 sets / 2,150 reflexes**: Kitchen,
Ehret, Assefa & Mulligan's Semitic basic-vocabulary cognate sets
(2009), twenty-five Semitic varieties from Akkadian to the modern
vernaculars. **`zhangrgyalrong`** — **122 sets / 603 reflexes**:
Zhang, Jacques & Lai's Gyalrong–Old Chinese cognates (2019), each
set carrying the Chinese character its Old/Middle Chinese forms
read.

## 8bm. The Hebrew wave, leg 1 — the documentary Geniza, the pointed Bavli, the responsa shelf, the Samaritan witness

Four arrivals that open two registers the library never held — the
everyday documentary record of a medieval Jewish society, and the
responsa genre — beside a second, fully pointed Talmud and a third
independent Pentateuch witness.

**`pgp-geniza`** — **9,848 documents / 303,860 passages**: the
Princeton Geniza Project's digital editions of the Cairo Geniza's
everyday documents — letters of merchants and scholars, court
records, marriage and sale contracts, accounts and lists, petitions
and tax receipts of the Fatimid-to-Mamluk state, 10th–19th century —
Judaeo-Arabic above all, beside Hebrew, Aramaic and Arabic, with
English and Hebrew translations as sibling documents, dates
(calendar-converted), origin and destination places with
coordinates, and shelfmarks across the Geniza's scattered libraries.
A register nothing held covers: not literature but life. CC BY-NC
4.0 (Princeton Geniza Lab; Rustow, Koeser), credited on every hit.

**`dicta-bavli`** — **37 tractates / 78,782 passages**: the complete
Babylonian Talmud with full niqqud — Dicta's machine vocalization,
human-reviewed — in the Vilna pagination, cited by daf and amud; the
Vilna print's plene spelling as the text, the defective spelling
riding each paragraph where it differs. The first fully pointed
Bavli in the library, a second witness beside the Sefaria shelf.
CC BY-SA, Dicta's requested credit on every hit.

**`dicta-library`** — **1,204 books / 193,335 page passages**: the
Dicta library's AI-OCR'd rabbinic printed books, the library's first
responsa shelf — over four hundred volumes of questions-and-answers
from the Geonim and Rishonim to the Acharonim of Europe and the
Ottoman East — beside Talmud novellae, halakhic codes, Torah
commentaries, derashot, Hasidic books and musar, each with author,
category, and the imprint town and year (Warsaw, Vilna, Jerusalem,
Lemberg, Livorno among ninety-three). Machine OCR read as a
searchable rendering of the printed page, never an edition —
upstream's own warning, declared. CC BY-SA 4.0, credit Dicta.

**`dtucph-sp`** — **5 books / 5,841 passages**: the Samaritan
Pentateuch as the CACCHT project's Text-Fabric edition (release
v7.5.0) — the Torah of the Gerizim community, a Second Temple-era
recension independent of the Masoretic tradition, from MS Dublin
Chester Beatty 751 and MS Garizim 1, in square-script
transcription with BHSA-modelled morphology, the phonetic reading
tradition after Ben-Hayyim, and the Tal–Florentin readings as word
annotations. A third Pentateuch witness beside oshb and bhsa.
CC BY-NC 4.0 (cite the Zenodo dataset).

## 8bn. The Latin Josephus

**`josephus-latin`** — **35 books / 3,526 passages** (synced live
2026-11-17, exactly on the deposit census): the late-antique
Latin Josephus whole, from the Latin Josephus Project
(latinjosephus.org, R. M. Pollard). It holds the *Jewish Antiquities*
and *Against Apion* as translated under Cassiodorus in the
mid-sixth century, and the anonymous literal *Jewish War* of c. 400.
Beside them stands the *De excidio Hierosolymitano* of
"Pseudo-Hegesippus" (c. 370), the free Christian reworking of the
War. The Antiquities are read from the Carolingian Bamberg
manuscript, with the early-medieval marginal annotations of ten
further manuscripts riding each paragraph, cited by book and Niese
section. The deposit's English translation of the De excidio is
AI-drafted by the project's own statement and is not taken. Mixed
terms, file by file: PDM + CC BY 4.0, CC BY 4.0 and CC BY-SA 4.0
(attribution), CC BY-NC-SA 3.0 Italy for the De excidio.


## 8bo. The Greek NT apparatus belt, and the piyyut canon

Word-level editions that put the apparatus AROUND the Greek New
Testament and the Hebrew Bible the library already reads, the
lexicons their tags point into, and the pre-modern layer of Hebrew's
largest volunteer digitization.

**`stepbible-tagnt`** — **27 books / 7,958 verses / 142,095 tagged
words**: Tyndale House's Translators Amalgamated Greek NT, the only
free cross-edition apparatus — the union text of NA27/28, Tyndale
House, SBL, Tregelles, Byzantine, Westcott–Hort and the Textus
Receptus, every word tagged with exactly which editions attest it
(the TR-only verses included, so Matthew's doxology is here with its
attestation on it), plus Strong's numbers, morphology and English
glosses on each word. CC BY 4.0, credit STEP Bible.

**`opengnt`** — **27 books / 7,941 verses / 138,013 tagged words**:
Eliran Wong's Open Greek New Testament, an NA28-equivalent text
whose every word carries lemma, Robinson morphology, extended
Strong's and Louw–Nida numbers, with the NA28-versus-majority
readings noted word by word. Core database CC BY-SA 4.0; the bundled
translation and discourse layers carry other terms and are not
taken.

**`macula-greek`** — **27 books / 7,939 verses / 137,741 tagged
words**: the MACULA Greek Linguistic Datasets (Clear Bible /
Biblica) over the same SBLGNT text the library already serves — a
deliberate annotation edition beside `sblgnt`, word for word: syntax
roles, semantic frames, participant referents, morphology, Strong's
numbers and a lexical English gloss on every word. CC BY 4.0; the
UBS MARBLE word-sense columns are permission-only upstream and are
not taken.

**`stepbible-tahot`** — **39 books / 23,213 verses**: Tyndale House's
Translators Amalgamated Hebrew Old Testament, the Hebrew-Bible twin of
`stepbible-tagnt` — the Leningrad Codex as the Westminster Leningrad
Codex transcribes it, corrected towards the manuscript, every word
split into prefix, root and suffix and each part tagged with a
disambiguated extended Strong's number keyed to Brown–Driver–Briggs,
morphology, an English gloss and, for proper names, the individual
meant. The Qere is read with the Ketiv beside it; Joshua 21:36–37 and
part of Nehemiah 7:67 are restored from their parallels, and words the
Septuagint preserves are put back, each marked. Hebrew and Biblical
Aramaic. CC BY 4.0, credit Tyndale House and STEPBible.

**`mam`** — **39 books / 23,211 verses**: *Miqra according to the
Masorah*, Seth (Avi) Kadish's edition of the Hebrew Bible at Hebrew
Wikisource, which follows the Aleppo Codex and its related manuscripts
rather than the Leningrad Codex — vowel points, accents, letters and
the open and closed paragraph breaks are the Aleppo tradition's. Ketiv
and qere are both given where they differ; notes record the Sephardi,
Ashkenazi and Yemenite scroll traditions and the large, small and
suspended letters; the Torah is divided into its 54 weekly portions.
A second Masoretic text kept beside `oshb` and `bhsa`, never merged
with them. CC BY-SA 4.0, credit Hebrew Wikisource.

**`corpus-masoreticum`** — **26,969 Masorah notes on 18 manuscripts**:
the Masora parva, magna and finalis written in the margins of 1,550
published pages of eighteen medieval Hebrew Bibles (the Vatican,
British Library, Paris, Vienna, Parma, Munich, Berlin and other
codices), as transcribed by the Corpus Masoreticum project of the
Heidelberg Center for Jewish Studies — the Masoretes' counts of words
and spellings, their notes on accents and on full and defective
writing, and their lists of the verses that share a form. Each note is
linked to the verse of the Leningrad text (`oshb`) it is written on and
to every verse it cites, so the notes on a verse are found from the
verse. A German working translation of every note, made with AI
assistance and marked as a draft, rides beside the Hebrew. CC BY-SA
4.0, credit Corpus Masoreticum.

**`stepbible-lexicons`** — **22,717 entries in two shelves**: STEPBible's
brief lexicons of the extended Strong's numbers the tagged Bibles
carry — TBESH for Hebrew and Aramaic (11,682) and TBESG for Greek
(11,035), each entry with its headword, a transliteration, a
grammatical class, a short English gloss and the links that join
spellings, Hebrew and Aramaic forms and the several names of one
person. The Greek definitions are Abbott-Smith's (1922); the Hebrew
definitions of the abridged Brown–Driver–Briggs are not included,
their owner asking for permission. CC BY 4.0, credit Tyndale House
and STEPBible.

**`ben-yehuda`** — **6,043 works / 171,359 passages** by the 206
pre-modern authors the dump carries (to 1700): Project
Ben-Yehuda's public-domain dump, pre-modern layer only — Yannai and
Qillir's piyyut through the Andalusian golden age (Shmuel HaNagid,
Ibn Gabirol, Yehuda Halevi, the Ibn Ezras) to Alharizi's maqamas and
Shabazi, in pointed Hebrew with the nikud byte-verbatim. Public
domain; credit Project Ben-Yehuda volunteers.

## 8bp. The manuscripts behind the editions, and the signs of Easter Island

The witness layer under section 8bo's apparatus belt, and the
library's first undeciphered script.

**`cntr`** — **189 witnesses / 42,228 verse passages / 717,544 word
tokens**: the Center for New Testament Restoration's transcriptions
of the early Greek NT manuscripts themselves — 130 continuous-text
papyri and majuscules to the fourth century (P52, P46, P66, P75,
Sinaiticus, Vaticanus, Bezae), 47 manuscripts that quote the NT
(amulets, letters, the earliest lectionary) and 12 church fathers'
quoted texts, verse by verse as the scribes wrote them: unaccented,
nomina sacra contracted, lacunae marked, every hand of correction
kept. All 189 join the NT alignment hub beside the held editions.
CC BY-SA 4.0; credit Alan Bunning and the CNTR.

**`ntvmr`** — the New Testament Virtual Manuscript Room of the Institut
für Neutestamentliche Textforschung, Münster: the published transcriptions
of Greek New Testament manuscripts behind the Editio Critica Maior, one
document a manuscript by its Gregory–Aland number, each verse a passage
as the scribe wrote it, dated by the Liste. A paced crawl that is still
running: 533 manuscripts and 355,410 passages on 2027-01-02, from P52's
John 18 to the great majuscules. **`igntp`** — the
International Greek New Testament Project's transcriptions of every
Greek manuscript of the Epistle to the Ephesians, made for the
*Editio Critica Maior* (2017–2022) and deposited at the University of
Birmingham — the papyri P46, P49, P92 and P132; Sinaiticus,
Alexandrinus, Vaticanus, Ephraemi, Claromontanus and Boernerianus;
minuscules from the ninth century to the early modern period, the
commentary manuscripts and the much-cited 33 and 1739 among them; and
the lectionaries. Each was transcribed twice independently and the
two reconciled against the images; every verse stands as the scribe
wrote it, in unaccented Greek with the sacred names contracted, the
correctors' changes, damaged letters and marginal notes beside it.
CC BY 4.0, credit the IGNTP and the transcribers each file names; six
transcriptions (GA 1, 33, 665, 0320, 1240, 1837) carry CC BY-NC-SA in
their own headers and are held on those terms. The same project's transcriptions of Galatians (227
manuscripts), Romans (166) and the four Gospels of GA 655 stand beside
them: 560 manuscripts and 115,710 verse passages in all; a transcription
whose own header says CC BY-NC-SA is held on those terms.

**`compaul`** — the Old Latin text of Romans, 1–2 Corinthians and
Galatians in 23 Vetus Latina manuscripts (Gigas, Claromontanus,
Boernerianus, the Book of Armagh, the Bobbio Bible, lectionaries) and as
read by Ambrosiaster, Augustine, Jerome, Pelagius and Marius Victorinus:
112 witnesses, 19,208 verse passages, transcribed by the COMPAUL project
(Birmingham, 2011–16). CC BY 4.0.

**`igntp-coptic`** — the Gospel of John in 150 Sahidic manuscripts and
Paul in Sahidic and Lycopolitan manuscripts and lectionaries, transcribed
for the *Editio Critica Maior*: 202 documents, 15,572 verse passages.
CC BY 4.0; the Pauline files CC BY-SA.

**`coptot`** — the Göttingen Academy's Digital Edition of the Coptic Old
Testament, manuscript by manuscript: the Sahidic codices and fragments
above all (the Chester Beatty Psalter, the leaves of the White Monastery
codices), with Bohairic, Akhmimic, Lycopolitan, Mesokemic and Fayyumic
witnesses, each read page by page and verse by verse with its damaged
letters, restorations and correctors' readings; 231 manuscripts carry a
published transcription today. Each is dated from the edition's own
catalogue and tagged with its dialect (CC BY-SA 4.0).

**`ocp`** — **144 editions / 15,202 passages**: the Online Critical
Pseudepigrapha (Ian W. Scott, with Ken M. Penner) — the Jewish and
early Christian writings outside the canon that are set in biblical
times or carry a biblical name: 1 Enoch in Gǝʿǝz with the Qumran
Aramaic fragments and the Greek and Latin witnesses; 2 Baruch and
4 Ezra in Syriac and Latin; Jubilees in Hebrew, Greek and Latin; the
Psalms of Solomon with thirteen Greek manuscripts collated; the
Testaments of the Twelve Patriarchs, of Abraham, Job, Solomon and
Adam; the Sibylline Oracles, Joseph and Aseneth, the Letter of
Aristeas, 3 and 4 Maccabees, the Greek apocalypses of Baruch, Ezra,
Sedrach and Daniel, the Lives of the Prophets, Psalm 151, and the
fragments of the Hellenistic Jewish historians and poets. Each
edition gives the editors' base text with every variant kept under
its manuscript siglum. Beside the editions, Ken Penner's diplomatic
transcription of the Gǝʿǝz Death of Joseph from one manuscript (EMML
1939, late 14th or early 15th century), column by column with an
English translation of its first columns — a draft upstream has not yet
reviewed, and the only edition of the Gǝʿǝz text. CC BY 4.0, credit the
Online Critical Pseudepigrapha and each edition's editor.

**`digital-mishnah`** — **614 tractate texts / 37,744 mishnayot**: the
Digital Mishnah Project's diplomatic transcriptions of the Mishnah's
witnesses, the second-century code of Jewish law read from its
manuscripts and early prints rather than from a printed vulgate — the
Kaufmann codex (Budapest A50), Parma 3173, Cambridge Add. 470.1, Paris
BnF hébreu 328–329, Maimonides' autograph of his Mishnah commentary
(Bodleian Pococke 295), seventeen Cairo Genizah fragments, the Naples
editio princeps of 1492 and the Vilna edition, and the Mishnah as the
Talmud manuscripts carry it: Leiden Or. 4720 of the Palestinian
Talmud, the Munich codex of the Babylonian Talmud (Cod. Hebr. 95,
1342), the Hamburg codex and the Vatican manuscripts. One text per
witness per tractate, across all six orders, each cited mishnah by
mishnah so every witness lines up with the printed Mishnah and with
the other witnesses of its tractate; the scribes' deletions,
insertions and overwritings, damaged letters, the manuscripts' own
numbering and their pointing are kept, the Hebrew exactly as written.
A witness shelf beside `sefaria`'s Mishnah and the `mam` Bible, never
merged with them. CC BY or CC BY-NC as each file states; the ten
witness files that state no licence are held for private research
only. Credit the Digital Mishnah Project (Hayim Lapin, the Meyerhoff
Center for Jewish Studies, University of Maryland).

**`digital-mishnah-tosefta`** — **61 tractate texts / 6,125
halakhot**: the Tosefta, the tannaitic companion to the Mishnah, read
from a manuscript rather than a printed vulgate — the Vienna codex, the
base text of Saul Lieberman's edition — as the Digital Mishnah Project transcribed it
word by word for its Mishnah-Tosefta synopsis. All six orders, each
tractate cited halakhah by halakhah in the project's Tosefta numbering;
the second hand's deletions and additions are kept, damaged places
marked, the Hebrew exactly as written, doubtful letters as the
transcribers flagged them. From Berakhot to Bava Batra each tractate
lines up with `sefaria`'s Lieberman edition at the same citation, where
Lieberman prints the same codex with his bracketed supplements. The files
state no licence: held for private research only. Credit the Digital
Mishnah Project (Hayim Lapin, the Meyerhoff Center for Jewish Studies,
University of Maryland).

**`pvl-collation`** — **13 witnesses / 76,923 lines**: the Rus' Primary
Chronicle (Povest' vremennykh let) laid out line by line in thirteen
witnesses — the Laurentian, Trinity, Radziwiłł, Academy, Hypatian and
Khlebnikov manuscripts; the Commission, Academy and Tolstoy copies of the
Novgorod First Chronicle where it runs parallel; the editions of Bychkov
(1872), Shakhmatov (1916) and Likhachev (1950); and Donald Ostrowski's
critical text. David J. Birnbaum's interlinear collation of Ostrowski's
edition, 8,239 aligned lines; every witness is filed under one work, so
`nabu align pvl 0.1` shows the thirteen side by side. Old East Slavic.
CC BY-NC-SA 3.0 (non-commercial class).

**`old-serbian-diac`** — **8 charters / 142 sentences**: the eight oldest
Old Serbian charters (1186–1235) — Stefan Nemanja's and Prince Miroslav's
subscriptions for Dubrovnik, Ban Kulin's charter, the Hilandar charters,
those of Stefan the First-Crowned, King Radoslav and Prince Andrej of Hum
— edited diplomatically and lemmatized by hand by Vladimir Polomac
(UD_Old_Serbian-DiaC, 2026). CC BY 4.0.

**`geste`** — **33 texts / 40,993 verse lines**: Old French chansons de
geste (dir. Jean-Baptiste Camps, École nationale des chartes): digitized
editions of Floovant, Gui de Bourgogne, Otinel, Huon de Bordeaux, Aymeri
de Narbonne, Doon de la Roche and the Lorraine cycle, and fresh
transcriptions from the manuscripts (the four witnesses of Otinel,
Aspremont, the Vatican Fierabras). Garin le Lorrain stands in eleven
witnesses, filed under one work. Most files carry lemma, part of speech
and morphology reviewed by hand. The medieval texts are public domain;
encoding and annotation CC BY-SA 4.0.

**`cab-corpus`** — **58 books / 17,175 passages**: the Avesta in the
critical edition of the Corpus Avesticum Berolinense (Alberto Cantera,
Freie Universität Berlin), edited from the manuscripts in their ritual
context — Yasna with the Gāthās, Visperad, Videvdad, the Yašts and the
minor texts, with the Nērangestān and Hērbedestān and the Frahang ī Ōīm.
A second edition beside `titus-avestan`: each stanza names its number in
Geldner's edition, and `nabu align "Y 28.1"` lines the two up. Avestan
(16,062 passages) and Middle Persian (1,113). CC BY-NC-SA 4.0.

**`cab-manuscripts`** — **76 manuscripts / 231,012 passages**: full
transliterations, by the Corpus Avesticum Berolinense, of the Avestan
liturgical manuscripts gathered by the Avestan Digital Archive — 21 of
the Yasna, 5 of the Yasna Rapithwin, 17 of the Visperad, 20 of the
Videvdad, 13 of the Vištāsp Yašt — each as its scribe wrote it, with the
editors' corrections beside it, lacunae marked and folios noted, the
Pahlavi ritual instructions included. The witness layer under
`cab-corpus`. Avestan and Middle Persian. CC BY-NC-SA 4.0.

**`openampd`** — **149 documents / 1,303 lines**: the Open Archive of
Middle Persian Documents (UC Berkeley): Pahlavi receipts, bonds, letters
and accounts of the 3rd to 8th centuries from the Berkeley and Berlin
collections, the Tabarestān letters, a papyrus and ostraca — each with
transliteration, transcription and a translation, line by line, dated by
the editors. Upstream lists 152: one is served empty and two carry no
text line. CC BY-NC-SA 4.0.

**`glossga`** — **82,033 entries**: the Glossarium Græco-Arabicum
(Gerhard Endreß, Rüdiger Arnzen, Yury Arzhanov; Berlin-Brandenburg
Academy), a dictionary shelf of how the translators of the eighth to
tenth centuries rendered Greek into Arabic, word by word, from 64 Greek
works (Aristotle, Galen, Hippocrates, Dioscorides, Euclid, Ptolemy,
Plotinus, Proclus and others). Each entry: the Greek word and its phrase
with its place in the Greek text, the Arabic word in Arabic script with
its root, its phrase and place in the Arabic edition, the translator.
Upstream serves 108,459 records: the 26,426 not held have no Greek word
— 18,598 file cards whose Arabic side alone was filled in, 7,828 empty.
`nabu define δεξιός --dictionary glossga`. CC BY 4.0.

**`ceipp-rongorongo`** — **25 objects / 314 lines / 15,273 coded
glyphs**: the rongorongo inscriptions of Easter Island — every
surviving inscribed object (twenty tablets, the Santiago Staff, two
reimiro, the tangata manu, a snuff box) as Barthel-system sign
codes edited by the C.E.I.P.P.'s Rongorongo Commission, from Philip
Spaelti's corpus on kohaumotu.org. Codes, not readings — the script
is undeciphered, and its Rapa Nui attribution is held as the
default assumption, not a fact. Non-commercial; credit the CEIPP
corpus and kohaumotu.org.

**`niupepa`** — **134 issues held of 1,818 / 1,313 page passages**
(the paced harvest continues across phases): the Māori-language
newspapers of 1842–1932 from the New Zealand Digital Library's
Niupepa collection — Te Karere O Nui Tireni through the government
Maori Messenger, the Kīngitanga press (Te Hokioi, Te Wananga), the
church papers, to Te Toa Takitini — page by page in the collection's
OCR text, period spelling kept. The largest Māori-language text
corpus online, held for local research with the collection and the
NZDL credited on every passage.

**`dbbe`** — the Database of Byzantine Book Epigrams (Ghent University):
the Greek verse paratexts of medieval manuscripts — scribes' colophons,
patrons' dedications, title and miniature poems, verses addressed to the
reader or praising a book's author. Each is held twice: as it stands in
one of some 4,500 manuscripts, with the scribe's spelling and punctuation
verse by verse (12,928 occurrences), and as the normalized text the
editors establish for each group of similar copies (5,226 types). About
2,500 translations into English, German, French, Latin, Italian and
Dutch sit beside the normalized texts. Copies are dated by manuscript
(6th–19th c.) and carry genre, metre, poet and repository. CC0.

**`dio-epidoc`** — Die Deutschen Inschriften, the interacademic edition
of the medieval and early modern inscriptions of the German lands, in the
three volumes published as structured EpiDoc: DI 7 (Braunschweig: Kloster
Riddagshausen and the incorporated villages), DI 77 (Greifswald) and DI
102 (Stralsund). 978 catalogue numbers / 2,699 inscriptions, 1145 to the
seventeenth century — the grave slabs and epitaphs of the Hanseatic
churches above all, with bells, church plate, altarpieces, glass and
house inscriptions. Each inscription is cited by its printed number
(DI 102, Nr. 83) and carries the edited text and, for most Latin texts,
its German translation. Latin, High German and Middle Low German, with a
few Hebrew and Greek lines (CC BY 4.0 for the text; images are not part
of the dumps).

**`hab-edoc`** — the Herzog August Bibliothek Wolfenbüttel's digital
editions: hand-keyed TEI transcriptions of early modern prints and
manuscripts from the library's own edition series. Hans Sachs's
*Wittenbergisch Nachtigall* (1523), Kaempfer's *Amoenitates exoticae*
(1712), Lipsius and Orsini on the libraries of antiquity, Dasypodius's
Latin-German dictionary, the *Paesi novamente retrovati* with its German
*Newe unbekanthe landte*, Sebald Heyden's school colloquies in fifteen
printings, Gabrias's fables, Conring's Latin poems, Sibylla Schwarz's
poems (1650), a sixteenth-century cookbook, and the letters of the nuns
of Kloster Lüne (c. 1460–1555). Since the per-edition review the shelf
also holds Grimmelshausen's works, Lessing's German translations,
Serranus's Latin–German dictionary (1538), the diaries of Christian II of
Anhalt-Bernburg (1621–1656, month by month), Benedikt Bahnsen's letters
to Duke August and Duchess Sibylla's to Johann Valentin Andreae, Philipp
Hainhofer's travel reports, a Middle Low German psalter, Johann Rist's
catechism songs, Hartlieb's *Buch aller verbotenen Kunst*, Tuberinus's
*Historie von Simon zu Trient* (1475), and the letters of nineteenth-
and twentieth-century musicians from the Forschungszentrum Musik und
Gender (German, French, English). 1,050 transcripts / 37,229 pages in
Latin, Early New High German, Middle Low German, Italian, French and
English, page by page as keyed; the licence is read per transcript
(CC BY, CC BY-SA, CC BY-NC or CC0). Editions that publish no transcript,
state no language for their texts, or embed the editors' commentary in
them are skipped by rule and counted.

**`corpus-coranicum`** — the Qurʾān in the Cairo edition of 1924 (the
King Fuʾād edition, Ḥafṣ ʿan ʿĀṣim), the reference text of the
Berlin-Brandenburg Academy's Corpus Coranicum project: 114 suras and
6,236 verses, cited sura.verse (`…:2.255`). Every one of its 77,432
words carries Rafael Talmon's grammatical analysis as the project edited
it — transliteration, base, root, part of speech, pattern and
inflection, with the alternative analyses where the concordance gives
more than one. Search matches with or without the vowel signs, and
`show --roots` steps from each word to its root's entries in Lane's
lexicon. The project's manuscripts and variant readings are the two
shelves below; its commentary and intertexts are in the same export and
are not yet taken. CC BY-SA 4.0.

**`quranic-corpus`** — the Quranic Arabic Corpus (Kais Dukes, University
of Leeds), morphology version 0.4: the whole Quran word by word, each
word split into prefix, stem and suffix segments (128,219 in all) with
part-of-speech tag, lemma, root and inflection. The text is the Tanzil
project's verified Uthmani text in Buckwalter transliteration, exactly
as the corpus gives it. Of its 1,642 roots, 1,603 are headed in Lane's
lexicon once hamza seats, doubled radicals and weak letters are folded.
Held for local research only: the corpus's terms allow verbatim copies
with credit, and no changes.

**`corpus-coranicum-manuscripts`** — the Qurʾān manuscripts of the
Corpus Coranicum project, word by word: the project's rasm
transcriptions of 193 manuscripts, from the ḥiǧāzī parchments of the
first Islamic century (British Library Or. 2165, the qāf 47 codex in
Cairo and Berlin, the Fusṭāṭ fragments in Paris and St Petersburg)
through the kūfī codices to maġribī and new-style copies — 32,182 verse
passages. Every verse is cited sura.verse, so a manuscript's reading
lines up with the Cairo text verse for verse. Letters the page has lost,
which the project supplies from the Cairo rasm, read through, and the
extant reading rides beside them. Each manuscript is dated by its
copying estimate and placed by its recorded provenance, with its
shelfmark, library, script style and material. The images are not
carried. CC BY-SA 4.0.

**`corpus-coranicum-variants`** — the variant readings (qirāʾāt) of the
Qurʾān in the Corpus Coranicum database: 18,000 readings that the
classical sources ascribe to 752 readers — the Seven and their
transmitters, the codices of Ibn Masʿūd and Ubayy, and non-canonical
readers such as al-Ḥasan al-Baṣrī and al-Aʿmaš. Each reader is a
document, and his readings of a verse are a passage cited sura.verse
beside the Cairo text, every word keyed to its place in the verse, in
the project's transliteration. Readers are dated by their death and
placed by their city (Kufa, Basra, Medina, Mecca). CC BY-SA 4.0.

**`tanzil`** — the Tanzil Quran Text (Tanzil Project, Uthmani text
version 1.1): the 114 suras and 6,236 verses, fully vocalized with the
Quranic annotation signs, kept byte for byte as Tanzil publishes them —
the licence allows verbatim copies only, so this one source is exempt
from the library's Unicode normalization (search still folds the marks,
so an unvocalized query finds a verse). It is the text the Quranic
Arabic Corpus morphology is keyed to, cited the same way
(`urn:nabu:tanzil:2:255` beside `urn:nabu:quranic-corpus:2:255`).
Creative Commons Attribution 3.0; credit Tanzil Project, tanzil.net.

**`e-rara`** — the pre-1800 Latin and Greek prints of e-rara.ch, the
Swiss rare-books platform run by the ETH Library Zurich: incunabula and
early prints from Basel, Zurich and Geneva, Reformation theology,
university disputations, early-modern science and medicine in Latin,
Greek editions of the classics and the Fathers. Each title or volume is
a document and each printed page that carries text a passage, in
e-rara's own uncorrected OCR (long s, ligatures, uneven Greek). The
harvest runs in paced slices under e-rara's permission for a
non-commercial research library (by email, 2026-11-25) and is still in
progress: the first slice holds 236 titles printed 1483–1561. Held for
private research; e-rara marks the titles themselves Public Domain.

**`rea`** — the Referenzkorpus Altdeutsch (Deutsch Diachron Digital,
release 1.2): the annotated record of the oldest German, c. 750–1050 —
Tatian, Otfrid's Evangelienbuch, Isidor, Notker of St. Gallen's
Psalter, Boethius and Martianus Capella, the Benediktinerregel, the
Murbach hymns, the Heliand and the Old Saxon Genesis, and the smaller
monuments from the Hildebrandslied and the Merseburg charms to the
Strasbourg Oaths (123 texts / 43,489 passages; Old High German and
Old Saxon). Every word is lemmatized, tagged for part of speech and
inflection, and glossed in Modern German; the Latin originals of
Tatian, Isidor, the Rule and the hymns are held beside them as sibling
documents. CC BY-NC-SA 3.0 (nc).

**`icepahc`** — the Icelandic Parsed Historical Corpus in its native
release (2024.03): 61 Icelandic texts from the First Grammatical
Treatise (c. 1150) to novels of 2008 — sagas, homilies, Grágás, the
1540 New Testament, travel accounts and modern fiction — about a
million words in modernized spelling, every sentence a Penn-style
constituency tree, every word lemmatized (61 / 73,029). The same
corpus is also held as a Universal Dependencies conversion inside
`ud`; the two share sentence identifiers. CC BY 4.0.

**`ycoe`** and **`ycoep`** — the York parsed corpora of Old English:
the prose (York-Toronto-Helsinki, 2003) with about 1.5 million words
in 100 texts — Ælfric, Wulfstan, the Old English Bede, Orosius and
Boethius, the West Saxon Gospels, the Anglo-Saxon Chronicle, laws,
charters and medical books (100 / 109,657) — and the verse
(York-Helsinki, 2001) with selections from Beowulf, Andreas, Genesis,
Exodus, Cynewulf, the Exeter Book and the Battle of Brunanburh
(14 / 6,333). Every sentence is hand-parsed; the corpus's ASCII letter
codes are decoded to þ, ð and æ. Held for private research under the
Oxford Text Archive's Academic Use terms (no redistribution).

**`oedt`** — the Old English Dependency Treebank of the Nerthus Project
(Universidad de La Rioja): about 55,000 words of Old English prose in
Universal Dependencies annotation — Orosius, Mark, Ælfric's Catholic
Homilies I, the Chronicle A and E, the laws, the Benedictine Rule,
Boethius and the Martyrology — every word with a lemma checked by hand
and every sentence with its English. The same works are held whole in
`ycoe` and `doec`; each text names them. CC BY-SA 4.0.

**`doec`** — the Dictionary of Old English Corpus (Toronto, 2000, ed.
Antonette diPaolo Healey): the electronic record of everything that
survives in Old English, 3,037 texts in the editions the Healey–Venezky
List of Texts names, divided into sentences under Cameron's numbers —
all of the poetry (Beowulf, the Junius, Vercelli and Exeter books with
the riddles, the charms and the minor poems) and the prose: Ælfric's
and Wulfstan's homilies, the anonymous homilies and saints' lives, the
Old English Bede, Orosius, Boethius and the Pastoral Care, the Gospels
and the Heptateuch, the Anglo-Saxon Chronicle, the laws from
Æthelberht to William, more than a thousand charters and wills,
liturgy, medicine and computus; with the interlinear glosses, the
Latin–Old English glossaries and the inscriptions (3,037 / 202,251).
Held for private research only: the Dictionary of Old English asks
that the corpus not be copied or redistributed without its consent.

**`helsinki`** — the Helsinki Corpus of English Texts, diachronic part
(Helsinki, 1991; Matti Rissanen with Merja Kytö): about 1.57 million
words of English from the eighth century to 1710 in 432 text samples —
Old English charters, laws, Alfred, Ælfric, Wulfstan, the Chronicle
and the poems; Middle English from the Ormulum and Ancrene Wisse
through Chaucer and Wyclif to the Paston letters, Malory and Caxton;
Early Modern English from More and Tyndale through the Authorized
Version, Shakespeare and the state trials to Pepys, Locke and Behn
(432 / 24,065). Each sample carries the compilers' header: sub-period,
dialect, verse or prose, text type, author and audience. Held for
private research under the Oxford Text Archive's Academic Use terms (no
redistribution).

**`wulfila`** — Project Wulfila's Gothic Bible after Streitberg's
edition: the Gospels and the Pauline epistles of Wulfila's
fourth-century translation, with the Nehemiah fragment, the Skeireins,
the Naples and Arezzo deed signatures and the Gothic Calendar
(21 books / 4,340 readings; 67,406 words). Every witness is given in
full, so a verse preserved in two manuscripts is two passages; every
word is lemmatized and analysed. A sibling edition of the Gothic
treebank in `proiel`, and a witness of the New Testament alignment.
Text public domain; annotations free for non-commercial use (nc).

**`saga-corpus`** — the Saga Corpus of the Árni Magnússon Institute:
the family sagas and þættir (Njáls, Egils, Grettis, Laxdæla,
Eyrbyggja …), Sturlunga saga, Snorri's Heimskringla and Landnámabók,
1.5 million words in 49 texts, every word tagged and lemmatized
(49 / 101,308). The spelling is normalized to Modern Icelandic — a
reading edition, not a diplomatic one. CC BY 4.0.

**`ipchg`** — the Indiana Parsed Corpus of Historical High German: one
prose text per region per half-century from 1050 to 1950 — prayers,
sermons, law books and chronicles, prose romances, Reformation
pamphlets, then philosophy, science and drama — 145 texts, every
sentence a Penn-style constituency tree (145 / 59,229). The only
syntactically parsed corpus of German across its whole history; the
word forms come from the reference corpora also held here (`rem`,
`ref`, `dta`). Share-alike with attribution.

**`pceec2`** — the Parsed Corpus of Early English Correspondence,
second edition: 4,969 letters of 1410–1681 from 84 collections — the
Pastons, Celys, Stonors and Plumptons, Thomas More, Henry VIII, the
Bacons, Dorothy Osborne, Pepys — 2.16 million words, every sentence
parsed and every word lemmatized (4,969 / 105,382). Each letter carries
its writer and recipient, their relationship, and its date.
CC BY-NC-SA 4.0 (nc).

**`kyprianos`** — the Kyprianos Database of Ancient Ritual Texts and
Objects (the Coptic Magical Papyri project, Würzburg): 355 magical
texts, almost all Coptic — curses, love and separation spells, healing,
protection, exorcism — each edited line by line with an English
translation beside it, and a catalogue of 1,172 manuscripts and objects
(formularies, amulets, ostraca, lead and silver lamellae, Aramaic
incantation bowls) with findspot, date, material and Trismegistos
number (1,766 documents / 13,428 passages; 1,058 of the documents are
catalogue records without text). Open Database License 1.0.

**`paths-colophons`** — the colophons of Coptic manuscripts, collected
and tagged by the ERC project PAThs (Sapienza Università di Roma): the
notes copyists and donors wrote at the end of a book — who paid for it,
which monastery or church received it, the copyist's name, rank and
village, often the year by the Era of the Martyrs. Sahidic and Bohairic,
a few wholly Greek, ninth to fourteenth centuries; persons, places and
roles ride as annotations (263 colophons / 271 passages; 43 dated by
their own era year). CC BY-NC-SA 4.0 (nc).

**`sheneset`** — the Nag Hammadi Codices in Coptic, as the Sheneset
project (University of Tsukuba) encodes them: the thirteen papyrus
books buried in the fourth century and found near Nag Hammadi in
1945, the largest surviving library of Gnostic and related early
Christian writings — the Gospels of Thomas, Truth and Philip, the
Apocryphon of John in three copies, the Sethian revelations
(Zostrianos, Allogenes, Marsanes), Hermetic treatises and prayers, the
Sentences of Sextus, the Teachings of Silvanus, and a Coptic version
of a passage of Plato's Republic (56 tractates / 13,300 passages,
every tractate but the Prayer of the Apostle Paul). Mostly Sahidic;
codex I, codex X and the start of codex XI are Lycopolitan. A working
transcription, not collated with the printed editions and without
page or line numbers; losses are marked as gaps. The Coptic text is
public domain, the encoding CC BY 4.0.

**`drat`** — the Database of Ritual and Alchemical Texts (Olivier
Dufault): a catalogue of Egyptian ritual and alchemical recipes from
Middle Kingdom Hieratic spells through the Greek and Demotic magical
papyri to Coptic texts of ritual power — each recipe's purpose and the
authority it invokes, each manuscript's date, support and provenance.
No texts: 501 catalogue records covering 1,362 recipes. CC BY 4.0.

**`pnm`** — Persons and Names of the Middle Kingdom and early New
Kingdom (Alexander Ilin-Tomich, Mainz): the people named on Egyptian
stelae, statues, offering tables, coffins, seals and papyri from
Mentuhotep II to Amenhotep III. One document per inscription, one
passage per person attested — the titles and the name as written, in
transliteration, with the hieroglyphic spelling, the name's and titles'
dictionary records, and the family named on the same object
(18,666 inscriptions / 60,478 attestations). Dated by dynasty, placed
by provenance. CC BY 4.0.

**`jsesh-signs`** — the sign description file of Serge Rosmorduc's
JSesh hieroglyphic editor: 6,800 signs by their JSesh codes, with
variants, component signs, transliteration values and descriptive tags.
A module on the Egyptian sign card: encoded signs gain JSesh's
relations and values, and some three thousand signs Unicode never
encoded get a card of their own. CC BY 4.0 (that file only).

**`kaufman-pmed`** — A Preliminary Mayan Etymological Dictionary
(Terrence Kaufman with John Justeson, 2003), as the lexibank CLDF
dataset: the reconstructed vocabulary of proto-Mayan and of the
family's branches, each reconstruction with its reflexes in the
attested languages from Wasteko to Mocho', colonial Ch'olti' and
Classic Maya glyphic spellings among them (3,034 cognate sets). The
first Mayan dictionary in the library. CC BY 4.0.

**`manx-texts`** — the texts behind the Manx corpus search (David
Allison, Rob Teare and others): Manx Gaelic written before 1930 — the
1763 Gospels and Acts, Bishop Wilson's sermons, the Book of Homilies,
catechisms and tracts, carvals and ballads, newspaper prose, the Manx
abstracts of the Acts of Tynwald, and the papers of the fisherman-poet
Edward Faragher — with the anonymous prints of 1930–1947 beside them (the
later Acts abstracts, newspaper reports, a carol). Period English rides
beside the Manx where it is itself old. The first Manx in the library.

**`ambuda`** — Ambuda's volunteer-proofed Sanskrit library in
Devanāgarī: some 80 Upaniṣads, about two hundred stotras, the Vedānta
manuals ascribed to Śaṅkara, the plays of the Bhāsa cycle with their
Prakrit speeches and Sanskrit chāyā, the court epics and lyric, the
two epics (342 texts / 111,972 passages). CC0 for the proofed texts.

**`belgu`** — the Belgü catalogue of the Old Turkic runic inscriptions:
the memorial stelae of the Türk and Uyghur khaganates (Tonyukuk, Kül
Tigin, Bilge Kagan), the Yenisei epitaphs, the rock texts of the Altai
and Talas, the runic manuscripts of Turfan and Dunhuang with the Irk
Bitig — every published edition of each find side by side, runic text
and transcription, each credited to its editor (573 finds / 4,857
lines). Translations are not taken.

**`middle-turkic`** — the Uppsala database of Middle Turkic documents
(László Károly and Michał Németh, eds): the Khwarezmian Turkic
fortune-telling book K1057, copied around 1362, and the Oguzname, and
twelve Karaim Bible texts in Hebrew script, from the Crimean Former
Prophets of 1648–1687 to copies of the 19th century from Halych, Lutsk,
Lithuania and Gözleve, in the editors' Latin transcription, folio by
folio (CC BY 4.0). They are the library's first Khwarezmian Turkic and
Karaim texts.

**`rkts-kanjur`** — the Lhasa and Lithang editions of the Tibetan
Kanjur as e-texts (rKTs, University of Vienna; keyed by Adarsha), in
EWTS romanization, each text cited by folio and line and tied to its
Derge counterpart by the rKTs work number (1,914 texts / 1,182,652
lines). Two more witnesses beside the Derge Kanjur. CC0.

**`calfa-inscriptions`** — the Corpus of Armenian Inscriptions (Divan
hay vimagrutʻyan, 1960–2017) in Calfa's digital version: donation
records, building inscriptions, epitaphs and khachkar dedications from
Ani, Syunik, Vayots Dzor, Gegharkunik, Artsakh, Lori, Shirak and the
diaspora, the printed edition's diplomatic signs kept (7,348
inscriptions / 21,304 lines). Machine-read from the printed volumes
unless a researcher's correction is marked. CC BY-SA 4.0.

**`comma`** — CoMMA: the text read by machine from the images of
medieval manuscripts in French and other libraries — Latin and Old
French, 9th to 16th century, raw and unnormalized, about one character
in ten wrong. Held as a declared sample of 200 manuscripts (97,216
blocks of twenty lines) from 99 libraries; the first text in the
library taken from manuscripts rather than editions of these works.
CC BY 4.0.

**`oic-htr`** — the OICEN corpus: a machine transcription of the Old
Norse–Icelandic parchment manuscripts of 1150–1450 in the Arnamagnæan,
Old Royal and Stockholm collections, page by page in the scribes' own
letter forms and abbreviations, uncorrected, with a confidence score on
every line (373 manuscripts / 25,792 pages). Mostly books no edition
covers. CC BY-SA 4.0.

**`birchbark`** — the birchbark letters of medieval Rus' in the
gramoty.ru edition, one letter a document, with its town, date band
and the edition's genre label; among them a Karelian charm, a German
charm, a Latin psalm and a Greek votive (1,254 letters). The same
edition's text is also held with line breaks and morphology as the UD
Birchbark treebank; this source adds the per-letter catalogue and five
texts the treebank lacks.

**`theot`** — the Textual History of the Ethiopic Old Testament
(Delamarter and Niccum): the Gǝʿǝz text of 28 Old Testament books as
it stands in single manuscripts of the 14th to 20th centuries, verse
by verse where the project has versified it, otherwise column by
column (170 manuscript transcriptions / 32,630 passages). Drafts; held
for private research, credited.

**`betamasaheft-manuscripts`** — the manuscript catalogue of Beta
maṣāḥǝft (Hiob-Ludolf-Zentrum, Hamburg), companion to the works shelf
`betamasaheft-works` (§8aa): descriptions of Ethiopian and Eritrean
manuscripts, scrolls, leaves and inscriptions in the churches and
monasteries of Ethiopia and Eritrea and in libraries from Addis Ababa
to London, Paris, Rome, Berlin and St Petersburg, with the microfilmed
EMML and EMIP collections. Each record gives shelf mark and holder,
the works the manuscript contains, its support, size, layout and
hands, its additions (ownership notes, land grants, guest texts, magic
prayers), and its date and place where known; the cataloguers'
quotations in Gǝʿǝz and Amharic — incipits, explicits, colophons, the
additions' text — are held as text (20,553 records / 23,380 passages;
12,625 dated). CC BY-SA 4.0, cite Beta maṣāḥǝft.

**`dsbc`** — the Digital Sanskrit Buddhist Canon (University of the
West; keyed by the Nagarjuna Institute, Kathmandu), in the TEI
conversion of the Intellexus project: the Mahāyāna sūtras, dhāraṇīs
and the great tantras with their commentaries and sādhanas, the
treatises of Nāgārjuna, Asaṅga, Vasubandhu, Candrakīrti and Śāntideva,
the Mahāvastu and the avadānas, and the stotra and ritual literature
of Nepalese Buddhism, in romanized Sanskrit (427 texts / 162,308
passages). Works written or restored into Sanskrit in modern times are
left out; 152 texts name their GRETIL counterpart. Noncommercial
research use, credited.

**The Cologne Sanskrit dictionaries** — seven more from the Cologne
Digital Sanskrit Lexicon beside Monier-Williams, each entry headed in
IAST and searchable on the same folded headword: **`pwg`**, Böhtlingk
and Roth's great Petersburg dictionary (1855–75; 123,366 entries,
German, some 800,000 references); **`pw`**, Böhtlingk's shorter
Petersburg dictionary (1879–89; 170,556 entries); **`ap90`**, Apte's
Practical Sanskrit-English Dictionary in its first edition of 1890
(34,882); **`gra`**, Grassmann's Wörterbuch zum Rig-Veda (1873–75;
12,783 entries — every word of the Saṃhitā with every verse it occurs
in, each occurrence linked to the held Ṛgveda verse); **`bhsd`**,
Edgerton's Buddhist Hybrid Sanskrit Dictionary (1953; 17,839); and the
two great Sanskrit–Sanskrit dictionaries of nineteenth-century
Calcutta, **`skd`** Śabdakalpadruma (42,531) and **`vcp`** Vācaspatyam
(50,135). Citations of the Ṛgveda in the Petersburg dictionaries and
Apte resolve to the verse. CC BY-NC-SA 3.0 (The Sanskrit Library and
Thomas Malten).

**The Wiktionary dictionaries, second wave** — twenty-six more shelves
cut from the English Wiktionary's machine-readable extraction
(**`wiktextract`**, the shared module they are all read from), each
with glosses, etymons and descendant trees: Old English
(`wiktionary-ang`) and Ancient Greek (`wiktionary-grc`), beside
Bosworth–Toller and LSJ; Old High German, Old Saxon and Old Dutch
(`wiktionary-goh`, `wiktionary-osx`, `wiktionary-odt`); Old Polish, Old Czech, Old East
Slavic, Old Slovak and Old Ruthenian (`wiktionary-zlw-opl`,
`wiktionary-zlw-ocs`, `wiktionary-orv`, `wiktionary-zlw-osk`, `wiktionary-zle-ort`); the reconstructed
vocabularies of Proto-Celtic, Proto-Brythonic, Proto-Finnic,
Proto-Samic, Proto-Uralic, Proto-Turkic, Proto-Japonic and
Proto-Iranian (`wiktionary-cel-pro`, `wiktionary-cel-bry-pro`, `wiktionary-urj-fin-pro`,
`wiktionary-smi-pro`, `wiktionary-urj-pro`, `wiktionary-trk-pro`, `wiktionary-jpx-pro`, `wiktionary-ira-pro`); Old
Persian (`wiktionary-peo`); Classical Nahuatl and Old Tupi
(`wiktionary-nci`, `wiktionary-tpw`) — the first lexicons of the Americas desk;
Sanskrit and Pali (`wiktionary-sa`, `wiktionary-pi`); Cornish, Manx and Scottish
Gaelic (`wiktionary-kw`, `wiktionary-gv`, `wiktionary-gd`). Community dictionaries, not
scholarly ones; their use is the etymological network. CC BY-SA and
GFDL.

## 8bq. The second dictionary wave, and four new branches of text

**Dictionaries for languages that had none.** **`ducange`** — Du Cange's
*Glossarium mediae et infimae latinitatis* in Favre's edition (1883–1887),
the dictionary of medieval Latin: 90,388 articles with the Benedictine,
Carpentier, Henschel and Favre additions marked, and its Old French
*Glossaire français* (24,223 entries) as a second shelf whose pointers
lead into the Latin; the École nationale des chartes edition, CC BY-NC-ND.
**`luebben-walther`** — Lübben and Walther's *Mittelniederdeutsches
Handwörterbuch* (1888; 31,398 entries), the first dictionary for the
Middle Low German texts. **`kalkar`** — Kalkar's *Ordbog til det ældre
danske Sprog* (45,204 entries of Danish 1300–1700, an uncorrected OCR of
the Bergen facsimile). **`bartholomae`** — Bartholomae's *Altiranisches
Wörterbuch* (1904) in the Corpus Avesticum Berolinense edition: 7,959
Avestan and Old Persian articles in German, with draft English glosses as
a separate layer. **`abbott-smith`** — Abbott-Smith's *Manual Greek
Lexicon of the New Testament*, 5,896 entries whose references open the
held Greek New Testament.

**Second witnesses beside the standard dictionaries.** **`georges`** —
Georges' *Ausführliches lateinisch-deutsches Handwörterbuch* (1913; 54,831
Latin entries with German articles) and **`wiktionary-la`** — English
Wiktionary's Latin lexicon (54,642 lemma entries with etymons and Romance
descendants) beside Lewis & Short. **`bailly`** — Bailly's *Dictionnaire
grec-français* in the 2020 revision (110,624 entries) and, from
**`pdlrefwk`**, the Middle Liddell (36,491 entries) beside LSJ; the same
source brings William Smith's dictionaries of Greek and Roman antiquities,
geography, and biography and mythology (33,589 articles), each looked up
by its headword. **`fritzner`** — Fritzner's *Ordbog over det gamle norske
Sprog* (42,021 entries) beside Cleasby–Vigfusson and Zoëga.
**`clark-hall`** — Clark Hall's *Concise Anglo-Saxon Dictionary* (36,700
entries) beside Bosworth–Toller, and **`mayhew-skeat`** — Mayhew and
Skeat's *Concise Dictionary of Middle English* (11,249 entries).

**The Hebrew and Aramaic dictionaries of Sefaria.** One download
(**`sefaria-lexicons`**) serves eight shelves: **`bdb-full`**, the full
Brown–Driver–Briggs (11,015 entries, its 136,000 Bible references opening
the held Masoretic text), with its Aramaic part **`bdb-aramaic`** (863);
**`jastrow`**, Jastrow's dictionary of the Targumim, Talmud and Midrash
(32,512 entries); **`klein`**, Klein's etymological dictionary of Hebrew
(31,111 entries, CC BY-NC); **`sefer-hashorashim`**, Radak's medieval
Book of Roots (2,101 roots); Levita's sixteenth-century glosses on it,
**`levita-animadversions`** (501, each opening Radak's root);
**`krupnik`**, Krupnik and Silbermann's Dictionary of the Talmud (20,177
entries); and **`ben-yehuda-dictionary`**, Ben-Yehuda's Dictionary of
Ancient and Modern Hebrew (22,248 entries).

**The Arukh.** **`arukh`** — Nathan of Rome's *Sefer he-Arukh* (1101),
the first great dictionary of the Talmud and the Midrash, in Kohut's
text: some 8,400 entries, the Hebrew read from the scans of Kohut's
edition and checked against a second print, each with a close English
translation made by a language model and reviewed by the editor, in
the Open Seforim project. CC BY-SA 4.0.

**Levy and Krauss.** **`levy`** — Jacob Levy's two German dictionaries
of post-biblical Hebrew and Aramaic: the *Wörterbuch über die Talmudim
und Midraschim* (1924, 19,503 entries, its Aramaic entries marked as
Levy marks them) and the *Chaldäisches Wörterbuch über die Targumim*
(7,232 entries), their references opening the Bible verses held.
**`krauss-lehnwoerter`** — Samuel Krauss's dictionary of the Greek and
Latin loanwords of Talmud, Midrash and Targum (1899, 6,329 entries),
each with its Greek or Latin source word. Both in Igor Mendel Itkin's
digital edition, read from the page images by a language model and not
fully proofread. CC BY 4.0.

**The Classical Armenian Bible.** **`arak29-bible`** — the Bible in
Classical Armenian in the Constantinople edition of 1895, as the Arak29
Foundation serves it: 75 books, 35,347 verses, every word with its
dictionary form, grammatical tag and English gloss, the edition's notes
beside the verses. Non-commercial; credit Arak29.

**Middle High German, annotated.** **`mhdbdb`** — the Mittelhochdeutsche
Begriffsdatenbank's 658 open texts, from the Annolied and the
Kaiserchronik to Parzival, Tristan, the Nibelungenlied and the
late-medieval cookbooks: 1.5 million edition lines, every word lemmatized
and linked into the project's concept system; non-commercial.

**Latin trees by hand.** The Latin Dependency Treebank of the Perseus
project (**`perseus-latin-treebank`**) adds hand-annotated trees for 4,936
sentences of twelve Latin works, from Caesar and Cicero to Tacitus and the
Vulgate Apocalypse, each word with its lemma, morphology and syntactic
head.

**Classical Armenian literature.** **`matenagirk`** — the thirteen
fifth-century authors of *Matenagirk Hayots* (Koriun, the Epic Histories,
Agathangelos, Eznik, Ełišē, Movsēs Xorenacʿi, Łazar Pʿarpecʿi and six
more): 2,136 edition pages, machine-read with automatic lemmas; CC BY 4.0.


**The medieval Castilian Bibles.** **`biblia-medieval`** — every surviving
translation from the *Fazienda de Ultramar* (about 1230) to the Alba Bible
(1422–1430), 456 manuscript-books and 215,662 verses in palaeographic
transcription, each manuscript lined up verse by verse with the Hebrew,
Greek and Latin.

**Old Occitan.** **`cometa`** — seventeen manuscripts from Carcassonne,
Toulouse, Paris and London: *Flamenca*, the *Leys d'amors*, the Song of
the Albigensian Crusade, the lives of Honorat, Douceline and Elzéar; 50,101
verse lines and prose regions, handwriting recognition corrected by hand.

**Old Irish.** **`wurzburg-glosses`** — the 3,648 Old Irish and Latin
glosses on the Pauline epistles in the Würzburg codex (about the eighth
century), cited as the Thesaurus Palaeohibernicus numbers them (Wb. 5a12),
each with its Latin, its scribal hand and the English translation.
**`early-irish-glossaries`** — *Sanas Cormaic*, O'Mulconry's Glossary,
*Dúil Dromma Cetta*, Loman and Irsan in their eighteen manuscript
versions, 9,825 entries. **`pomic`** — the Parsed Old and Middle Irish
Corpus (Lash, DIAS, 2014): fourteen Irish prose texts of about 700 to
1100, from the Cambrai Homily to the prefaces of the Liber Hymnorum, 2,578
sentences each tagged, parsed into a phrase-structure tree and set beside
the editor's English translation; no licence stated, kept for private
research and credited.

**`gloss-vibe`** — the Vienna Bede (Bernhard Bauer, Graz): Bede's De
temporum ratione as a manuscript of about 800 writes it, with its Latin
glosses and the Latin and Old Breton glosses that three other manuscripts
carry on the same words. Its Old Irish glosses are held from CorPH and
are not loaded twice; eight that CorPH lacks are (CC BY 4.0).

**The Latin Church Fathers.** **`csel`** — the Corpus Scriptorum
Ecclesiasticorum Latinorum of the Vienna Academy (1866–1934) as Open Greek
and Latin's EpiDoc: 271 editions of 264 works by 67 authors, Tertullian
and Cyprian through Ambrose, Augustine, Jerome and Cassian to Ennodius and
Boethius, with the Christian poets and the pilgrims' accounts of the Holy
Land; the dates are those of the printed volumes. CC BY-SA 4.0.

**Old Latin, annotated.** **`ennius`** — every surviving fragment of
Quintus Ennius (239–169 BCE), the Annales, the tragedies, comedies,
Saturae and minor works: 750 fragments from the CIRCSE centre in Milan,
every word lemmatized and tagged by hand and tied to the LiLa lemma bank;
non-commercial.

**Latin inscriptions of the north-western provinces.** **`latinnow`** —
the released database of the LatinNow project (Nottingham, 2017–2023):
37,106 inscribed objects not held from their own editions, the Roman
Inscriptions of Britain, Hispania Epigraphica Online, PETRAE's Aquitaine,
the Ubi Erat Lupa stone monuments and the Greek inscriptions of Iberia, each with its
findspot and, where recorded, a date; a few hundred are Greek, Iberian,
Celtiberian, Gaulish, Lusitanian, Tartessian or Etruscan. CC BY 4.0.

**Latin by meaning.** Two editions of the Latin WordNet, kept apart:
**`latin-wordnet-circse`**, the Milan revision checked by hand against the
OLD, Lewis & Short and Georges (15,295 lemmas, 63,824 senses on Princeton
WordNet synsets, every lemma joined to the LiLa lemma bank;
non-commercial), and **`latin-wordnet-exeter`**, the Exeter Latin WordNet
2.0 export of 2019 (74,787 lemmas with principal parts and inflectional
class, about half of them in synonym sets with English glosses and
semantic fields; CC BY-SA 4.0).

**Greek: a third dictionary, the lost historians, the papyri in trees.**
**`dge`** — the *Diccionario Griego–Español* of the CSIC, Madrid, the
largest dictionary of ancient Greek into a modern language, alpha to
ἐπισκήπτω in 64,373 Spanish entries covering Mycenaean, papyri,
inscriptions and Christian authors, its references to the classical texts
opening the held editions; beside LSJ and Bailly, non-commercial.
**`dfhg`** — Müller's *Fragmenta Historicorum Graecorum* (1841–1873) in
the Leipzig digital edition: the lost Greek historians from Hecataeus to
the Byzantine chroniclers, 552 authors and 10,185 records, each fragment
with the ancient author who quotes it, Müller's Latin translation and his
commentary. CC BY-SA 4.0. **`papygreek`** — the PapyGreek Treebanks
(Helsinki): 558 documentary papyri and ostraca of about 300 BCE to 700 CE,
4,554 sentences analysed by hand into dependency trees, every word
recorded both as the scribe spelled it and as regularized, each document
tied to its full edition in the papyri collection. CC BY-SA 4.0.
**`ligre`** — the LiGre Lemma Bank (Ghent), 100,200 Ancient Greek
dictionary forms with stable identifiers on the model of LiLa: a reference
list for joining Greek corpora and dictionaries, with no text of its own.

**A Ptolemaic town's streets.** **`pathyris-topography`** — every quarter,
street, house, plot and temple precinct of Pathyris (Gebelein) named in 82
Greek and Demotic documents of 199–30 BCE, 374 records each giving the
passage in the original with an English translation and its Trismegistos
links (Skalec and Suski, 2026; CC BY 4.0).

**Pāli.** **`pts-ped`** — the Pali Text Society's *Pali–English
Dictionary* (Rhys Davids and Stede, 1921–1925) in the corrected reprint as
proofread by Buddhadust: 15,654 entries with etymologies and references to
the canon, beside the Digital Pāḷi Dictionary; CC BY-NC 3.0.

**Built, not yet fetched.** **`manroto`** — the Old Manchu Archive, the
Manchu court's own chronicle of 1607–1636 (180 fascicles, 3,630 dated
records, Möllendorff romanization); the host answered the download with a
bot challenge on 2026-12-13.

**Buddhist scripture across three languages.** **`mitra-parallel`** —
the Dharmamitra corpus of Buddhist scripture aligned sentence by
sentence across Sanskrit (IAST), Tibetan (Wylie) and the Chinese of the
Taishō canon: 8,086 work pairs, each side its own document read beside
the other with `show --parallel`, each Taishō or Derge side linked to the
library's own CBETA or Derge copy of the text; the alignments found by
machine and checked pair by pair by a trained corrector (CC BY-NC-SA
4.0, credit Dharmamitra).

**For the Uralic desk (§8br).** **`skvr`** — the Finnish Literature
Society's *Old Poems of the Finnish People*, Finnic oral poetry written
down 1564–1939 in Karelian, Livvi, Ludian, Ingrian, Votic, Veps and
Finnish, the material of the Kalevala: 89,014 recorded texts read line by
line, each with its recording year, its parish and collector and its song
types (CC BY 4.0; the Society notes that members of the Karelian, Ludic,
Ingrian and Votic communities may view some uses of these traditions as
inappropriate) · **`erab`** — the Estonian Literary Museum's database of
Estonian runosongs (regilaul) of the nineteenth and twentieth centuries,
108,947 texts, each in the collector's spelling with the archive's
normalized version beside the line and its parish, collector, singer and
song type (no licence stated; held for private research) · **`vnsk`** —
the written Finnish of the nineteenth century in 783 texts: Lönnrot,
Kivi, Gottlund and Topelius, the weeklies, almanacs, schoolbooks, two
Swedish–Finnish lexicons and the Grand Duchy's decrees (Institute for the
Languages of Finland, EUPL v1.2) · **`giellalt-corpus`** — the
redistributable GiellaLT text collections of eight Sámi languages,
Meänkieli and Kven, 23,213 texts, mostly modern, with the North Sámi Bible
of 1895, the New Testaments of 1840 and 1850, Leem's sermon of 1757,
nineteenth-century catechisms and hymnals and the early Sámi newspapers
(credit Giellatekno and Divvun) · and eighteen Uralic treebanks inside
**`ud`**: Finnish, Estonian, Hungarian, North and Skolt Saami, Veps,
Karelian, Livvi, Erzya, Moksha, Komi-Zyrian, Komi-Permyak and Tundra
Nenets, the parsed layer of the desk (CC BY-SA 4.0 or CC BY 4.0 for most;
the Estonian and Hungarian banks non-commercial).

**`hawramani-lexicon`** — the classical Arabic dictionaries entry by entry
(*Kitāb al-ʿAin*, the *Ṣiḥāḥ*, *Lisān al-ʿArab*, *Tāj al-ʿArūs* and some
thirty-five more), one shelf per work, read beside Lane through `define`;
the texts are in the public domain.

## 8br. The Uralic desk

The Uralic family gets a desk of its own, `uralic` (the Uralicist), and
the shelves the library already held for it are cross-listed onto it
rather than moved: the Finnic text corpora keep their place on the Baltic
desk, the reconstruction and loanword shelves theirs on the etymological
desk. Counts read from the catalog 2026-12-23.

**The Finnic texts.** `vks` — the Corpus of Old Literary Finnish, Finnish
of 1543–1810 from Agricola to the end of Swedish rule (134 / 73,404) ·
`vakk` — the Corpus of Old Written Estonian, from the 1535 catechism to the
parish-court protocols of the later nineteenth century (3,052 / 148,875) ·
`digar-corpora` — the National Library of Estonia's freely usable books,
1620s to the twentieth century, in uncorrected OCR (2,877 / 580,254).

**The comparative layer.** `uralex` — UraLex 2.0, 3,792 cognate sets of
basic vocabulary across 27 Uralic languages · `wiktionary-urj-pro`,
`wiktionary-urj-fin-pro`, `wiktionary-smi-pro` — the Proto-Uralic,
Proto-Finnic and Proto-Saami reconstructions of English Wiktionary (672,
3,188 and 1,839 entries) · `westoldturkic` — the West Old Turkic loans
into Hungarian, 480 etyma traced down their Hungarian descent ·
`wiktionary-et` — the Estonian lexicon (13,549 entries).

On the site's shelf map the old "Baltic, Finnic and Basque" shelf is split
into "Baltic and Basque" (`senie`, `bim-sahcoba`) and "Uralic", which
opened with `vks`, `vakk` and `digar-corpora`. The Old Hungarian codices,
the Finnic folk poetry (`skvr`, `erab`), nineteenth-century Finnish
(`vnsk`), the small Finnic languages, the Saami corpora
(`giellalt-corpus`), the Mordvin, Udmurt, Khanty and Samoyedic texts and
the Uralic treebanks have since joined it, as described below and in
§8bq; Mari and Mansi have no running text yet, only their Wiktionary
shelves. Where a language has little written history, its modern
fieldwork documentation is in scope, with the recording period stated.

**Mikael Agricola, annotated.** **`agricola`** — the Finnish of
Agricola's nine works (1543–1552), from the primer and prayer book to the
New Testament, the Psalter and the Prophets, every word annotated by hand
at the University of Turku with its modern lemma, part of speech,
morphology and syntactic function. CC BY-ND 4.0; private research.

**The Old Hungarian record.** **`hgds`** — the Old Hungarian codex
literature whole: 47 manuscripts of 1440–1539, the Jókai Codex, the
Hussite Bible's Munich and Vienna codices, the Jordánszky Bible, the Érdy
sermons, the legends of Margaret and Christina, convent rules and prayer
books, in diplomatic transcription by the Hungarian Generative Diachronic
Syntax project, with hand-normalised spelling for twelve, and for five
codices every word's lemma, part of speech and morphology from the
project's semi-automatic analysis (CC BY 4.0).
**`omagyar`** — the rest of it: the Funeral Sermon and Prayer (about
1195, the first continuous Hungarian text), the Old Hungarian Lament of
Mary, the Königsberg Fragment, early songs, spells and glosses, 244
letters of 1474–1541 and five New Testaments of 1536–1626, each word with
its normalised form.

**The small Finnic languages.** **`liv4ever`** — the Livonian parallel
corpus of the University of Tartu and the Livonian Institute, every
digital Livonian text found in 2021 aligned with Latvian, Estonian and
English (CC BY-NC-SA 4.0). **`giellalt-dicts`** — the GiellaLT bilingual
dictionaries of Livonian, Votic, Veps and Livvi, and with them those of
Komi, Udmurt, Erzya, Moksha, Meadow and Hill Mari and the North, South,
Lule, Inari, Skolt and Kildin Saami languages, modern lexicography from
UiT The Arctic University of Norway and the language communities (CC BY
4.0).

**Livonian folk texts.** **`tartu-livonian`** — the University of Tartu
Livonian corpus: the folk tales, legends and descriptions of customs that
E. N. Setälä (1888, 1912), Lauri Kettunen (1920–1925) and Julius Mägiste
(1943) wrote down from East, West and Salaca Livonian speakers, in the
editors' phonetic transcription, and three recordings of the last
speakers (2000, 2010); 201 texts, every word with its lemma and its
Estonian and English meaning, each text dated by the year it was taken
down and placed at its village (CC BY 4.0).

**Mordvin.** **`paasonen-mw`** — Heikki Paasonen's dialect dictionary of
Erzya and Moksha from his fieldwork of 1889–1912 in some 220 villages
(Finno-Ugrian Society, 1990–96), each article with both languages' forms,
their village, German senses, examples and etymologies; open access from
the Society. **`mordvin-folk-poetry`** — Mordvin songs, ballads and
laments collected 1889–1912 by Paasonen, Zorin and others, printed in
eight volumes (1938–81) with German translation; partly proofread,
otherwise OCR; non-commercial. **`erzya-nt-1821`** — the first Erzya New
Testament, the Gospels of 1821 and the rest of 1827 from the Russian
Bible Society, the oldest connected Mordvin text, in the Cyrillic of its
time; public domain.

**The eastern Uralic peoples in their own words.** **`nytud-uralic`** —
Udmurt, Khanty and Tundra Nenets folk texts as Munkácsi, Wichmann,
Paasonen, Steinitz and Lehtisalo took them down (1887–1947), each
sentence in the collector's transcription with a modern one and English
beside the original translations; no licence stated, held for private
research and credited. Four corpora of the INEL project (Universität
Hamburg) bring the Samoyedic languages, every sentence glossed morpheme
by morpheme and translated, all CC BY-NC-SA 4.0: **`inel-kamas`** — the
extinct Kamas in Donner's folklore texts of 1912–1914 and the tapes of
its last speaker, Klavdiya Plotnikova (1964–1970); **`inel-nenets`** —
Tundra and Forest Nenets, recorded 1940–2011; **`inel-enets`** — Forest
and Tundra Enets of the lower Yenisei, recorded 1962–2017;
**`inel-nganasan`** — Nganasan of the Taimyr, its sung epic tales and
tales without song, recorded 1933–2019; and **`inel-selkup`** — Selkup in
all three dialect groups, from Angelina Kuzmina's field archive of
1960–1977.

**The Uralic Wiktionary shelves.** Twenty-nine shelves cut from the
English Wiktionary's extraction (`wiktextract`), each with glosses,
etymons and descendant trees: Hungarian (`wiktionary-hu`); the small
Finnic languages, Ingrian, Karelian, Livvi, Ludian, Veps, Votic and Võro
(`wiktionary-izh`, `wiktionary-krl`, `wiktionary-olo`, `wiktionary-lud`,
`wiktionary-vep`, `wiktionary-vot`, `wiktionary-vro`); the Saami
languages, Northern, Inari, Lule, Pite, Ume, South, Skolt and Kildin
(`wiktionary-se`, `wiktionary-smn`, `wiktionary-smj`, `wiktionary-sje`,
`wiktionary-sju`, `wiktionary-sma`, `wiktionary-sms`, `wiktionary-sjd`);
Erzya and Moksha (`wiktionary-myv`, `wiktionary-mdf`); Eastern and Hill
Mari (`wiktionary-mhr`, `wiktionary-mrj`); Komi-Zyrian, Komi-Permyak and
Udmurt (`wiktionary-kpv`, `wiktionary-koi`, `wiktionary-udm`); Northern
and Central Mansi (`wiktionary-mns-nor`, `wiktionary-mns-cen`); Tundra
Nenets and Nganasan (`wiktionary-yrk-tun`, `wiktionary-nio`); and the
reconstructed Proto-Permic and Proto-Samoyedic (`wiktionary-urj-prm-pro`,
`wiktionary-syd-pro`).
Community dictionaries; CC BY-SA and GFDL.

**The small Wiktionary shelves of languages held without a dictionary.**
Twelve thin shelves from the same extraction, each a first lookup for a
language the library holds as text or that has no open dictionary at
all: Middle Mongol (`wiktionary-xng`); Phoenician and Punic
(`wiktionary-phn`, `wiktionary-xpu`); Bactrian, Parthian, Sogdian and
Khotanese (`wiktionary-xbc`, `wiktionary-xpr`, `wiktionary-sog`,
`wiktionary-kho`); Luwian and Lycian (`wiktionary-xlu`,
`wiktionary-xlc`); Classical Mandaic (`wiktionary-myz`); and the two
extinct Slavic languages of the southern Baltic, Polabian and
Slovincian (`wiktionary-pox`, `wiktionary-zlw-slv`). From some thirty
to about a thousand entries each. CC BY-SA and GFDL.

**The Translingual sign entries (`wiktionary-mul`).** English
Wiktionary's entries for characters as such, belonging to no one
language: every Han character, and the letters of the Latin, Cyrillic,
Greek, Runic, Ogham, Old Italic, Brahmic and other scripts, with a
letter's names in its traditions, its value and its descent ("from the
Etruscan 𐌅, from the Phoenician waw"). The sign card shows them beside
the character database. CC BY-SA and GFDL.

## 8bs. Isolates and small families

Languages with no relatives, or only a few, and little or no written
history: what the library holds for them is modern documentary record,
fieldwork of the twentieth and twenty-first centuries, kept for future
comparative work, with the period of each recording stated.

**`kytexts`** — thirty-five Kolyma Yukaghir narratives, folk tales,
family memories and songs of the land told by Agaf'ya Shadrina, Akulina
Sleptsova and Mariya Turpanova, recorded 1997–2007 in Kolymskoe and
Nelemnoe and edited by Iku Nagasaki; each sentence glossed and
translated into Russian, English and Japanese. CC0.

**`nivkh-corpus`** — thirty-four Nivkh texts in the Amur, Sakhalin and
Schmidt dialects, from Sternberg's tales of the 1890s to newspaper pieces
of 2022, each sentence segmented, glossed and translated into Russian
(Moscow State University; MIT).

**`leeainu`** — Hattori's 1950s word lists for 19 Ainu dialects of
Hokkaido and Sakhalin, grouped into cognate sets by Lee and Hasegawa
(2013). CC BY 4.0.

**`ainu-ud`** — the first Ainu texts in the library, parsed word by word
(Koichi Yasuoka's Universal Dependencies for Ainu): Chiri Yukie's Ainu
Shin'yōshū of 1923 (the owl god's song and two more kamuy yukar, with
her Japanese), Jimbo and Kanazawa's conversation dictionary of 1898, the
Ainu rendering of a Confucian primer in the Kaga family documents
(19th century, katakana), Dobrotvorsky's Sakhalin Ainu sentences of 1875
in Cyrillic, and the National Ainu Museum's publications of 2020–2024.
CC BY-SA 4.0.

**`northperulex`** — basic vocabulary of 35 languages of northern Peru,
nine of them isolates, grouped into cognate sets (Blum, Barrientos,
Zariquiey and List). CC BY 4.0.

**Reconstruction shelves from the English Wiktionary**, each a proto-language's
reconstructed headwords with their descendant trees, cut from the same
extraction: Proto-Norse (`wiktionary-gmq-pro`), Proto-Dravidian
(`wiktionary-dra-pro`), Proto-Nakh (`wiktionary-cau-nkh-pro`),
Proto-Austronesian (`wiktionary-map-pro`), Proto-Oceanic and Proto-Polynesian
(`wiktionary-poz-oce-pro`, `wiktionary-poz-pol-pro`), Proto-Tungusic
(`wiktionary-tuw-pro`), Proto-Mongolic (`wiktionary-xgn-pro`),
Proto-Algonquian (`wiktionary-alg-pro`), Proto-Semitic
(`wiktionary-sem-pro`), Proto-Berber (`wiktionary-ber-pro`),
Proto-Kartvelian and Proto-Georgian-Zan (`wiktionary-ccs-pro`,
`wiktionary-ccs-gzn-pro`), Proto-Albanian (`wiktionary-sqj-pro`),
Proto-Austroasiatic and Proto-Vietic (`wiktionary-aav-pro`,
`wiktionary-mkh-vie-pro`). CC BY-SA and GFDL.

**The Wiktionary shelves of the isolates and small families**, cut from
the English Wiktionary's extraction like their siblings: Basque and the
reconstructed Proto-Basque (`wiktionary-eu`, `wiktionary-euq-pro`); Ainu
(`wiktionary-ain`); Nivkh (`wiktionary-niv`); Northern and Southern
Yukaghir (`wiktionary-ykg`, `wiktionary-yux`); the Yeniseian family, Ket,
Kott and Pumpokol with Proto-Yeniseian (`wiktionary-ket`,
`wiktionary-zko`, `wiktionary-xpm`, `wiktionary-qfa-yen-pro`);
Burushaski (`wiktionary-bsk`); Haida (`wiktionary-hai`); Mapudungun
(`wiktionary-arn`); and the Chukotko-Kamchatkan Chukchi and Itelmen
(`wiktionary-ckt`, `wiktionary-itl`). Community dictionaries; CC BY-SA
and GFDL.

## 8bt. The December arrivals beside the desks

**Baltic German newspapers.** **`lnb-newspapers`** — the newspapers of
the Baltic Germans as the National Library of Latvia digitized them: the
*Rigasche Zeitung* (1802–1919), the *Düna-Zeitung* (1887–1909), the
*Libausche Zeitung* (1858–1939), the *Rigasche Rundschau* (1895–1939) and
its *Illustrierte Beilage* (1901–1914), from the Napoleonic dispatches to
the resettlement of 1939, one issue per document and one article per
passage. Uncorrected machine reading of mostly Fraktur pages, with
frequent OCR errors. Public domain; the library asks to be acknowledged
and its dataset records cited.

**The Syriac manuscripts of the British Library.** **`bl-syriac-manuscripts`**
— the Digital Wright, Syriaca.org's edition of William Wright's catalogue
(1870–72): 577 manuscripts, many among the oldest dated Syriac books,
each with its contents by work, hands and scripts, dates, origin, and the
rubrics, incipits, colophons and scribal notes Wright quoted, re-keyed;
mostly Classical Syriac, some Garshuni. CC BY 3.0.

**The Syriac verb.** **`syriac-verbs`** — Classical Syriac Verbal
Paradigms (Sims-Williams and Karim, 2026): 467 verbs of 300 roots in the
six common binyanim, each inflected through the 61 cells of the
paradigm, held as one entry per verb with its forms in Thackston's
transcription and in IPA. CC BY-SA 4.0.

**Barhebraeus.** **`barhebraeus`** — the *Chronography* of Gregory
Barhebraeus (1226–1286), the great secular Syriac history from the
Creation to the Mongol age, in the Syriac text of Bedjan's edition
(1890), 599 pages read by OCR in the Open Seforim project. Uncorrected
machine reading: the project measured 95% of words right on its check
page and notes the first letter of a printed line is sometimes lost.
CC BY-SA 4.0.

**Cornish.** **`kw-wikisource`** — the traditional literature of
Cornwall in its own language, from the Old Cornish *Vocabularium
Cornicum* through the Middle Cornish *Ordinalia*, *Beunans Meriasek*,
the *Creacon of the World*, *Pascon agan Arluth* and Tregear's homilies
to the Late Cornish of Lhuyd, Bodinar and Pryce; nineteenth-century
editions keyed by Wikisource contributors. Texts public domain, the
transcription CC BY-SA. **`vocabularium-cornicum`** — the Old Cornish
glossary of about 1100 in the same transcription, read a second time as
a dictionary shelf: each Latin word with its Old Cornish equivalent, one
entry per line of the glossary, adding no text.

**Okinawan.** **`okinawa-go-jiten`** — the *Okinawa-go Jiten* (NINJAL,
1963), the standard dictionary of Shuri Okinawan, in the Institute's
data edition of the revised ninth printing: 14,549 entries with accent
type, part of speech, register and senses in Japanese with Okinawan
examples. CC BY 4.0, credit NINJAL. **`wiktionary-ryu`** — English
Wiktionary's Okinawan entries, some nine hundred and fifty words with
their readings, Proto-Ryukyuan etymons and first attestations, from the
same extraction as the other Wiktionary shelves. CC BY-SA and GFDL.
**`omoro-soshi`** — the library's first Ryukyuan text: the *Omoro
Sōshi*, the Ryukyu Kingdom's anthology of sacred songs, all 22 books
(compiled 1531, 1613 and 1623, in the recopying of 1710) as keyed on
multilingual Wikisource — 1,554 songs in the manuscript's kana, each
with the tune it was sung to, the occasion it belongs to and a
kanji-kana reading beside it, and the closing colophon of 1710 (CC
BY-SA).

**Two more Greek New Testaments.** **`rp-byzantine`** — the Byzantine
text form as edited by Robinson and Pierpont (2018, with the 2023
adjustments), with Robinson's notes where Nestle–Aland reads otherwise
and a parsing and Strong's number for every word (CC0).
**`tischendorf`** — Tischendorf's eighth critical edition (1869–1872),
without its apparatus, keyed by G. Clint Yale and analysed word by word
by Ulrik Sandborg-Petersen (public domain).

**Georgian inscriptions.** **`ecg`** — the Epigraphic Corpus of Georgia
(Ilia State University): the Aramaic of Armazi, the Greek of the
late-antique tombs and the Georgian inscriptions of churches, crosses and
fortresses from the fifth century through the late Middle Ages, each a
full EpiDoc edition with transcription, lemmas, translation, commentary,
find-place and date. CC BY-NC-SA 3.0.

**Tibetan, word by word.** **`classical-tibetan`** — the Classical
Tibetan Corpus (Garrett, Hill, Rode, Solmsdorf and Wangyal): the four
SOAS texts held as `soas-tibetan`, the *Sutra of the Wise and the
Foolish*, Bu ston's *History of Buddhism* (1322) and Gtsang smyon
Heruka's lives of Milarepa (1488) and Marpa (1505), with Tāranātha's
*History of Buddhism in India* (1608) new beside them — every word with a
dictionary form found by lexicon lookup (silver), part of speech and
features, verb arguments marked by hand, and the English of Quintman's
Milarepa, the Nalanda Translation Committee's Marpa and Frye's Sutra read
beside the Tibetan with `show --parallel`. CC BY 4.0. **`bialek-annals`**
— Joanna Bialek's hand annotation of the Old Tibetan Annals I (Pelliot
tibétain 1288 and IOL Tib J 750), the court's year-by-year record of 650
to 747: every morpheme with its lemma, English gloss, part of speech,
morphology, syntax and discourse tiers, line by line in Tibetan script on
the line numbers of the OTDO edition held beside it, her romanized
transliteration alongside. CC BY 4.0.

**French annotated, from Roland to the Encyclopédie.** **`mcvf-ppchf`** —
the MCVF and Penn-BFM parsed corpora of Old and Middle French (Martineau,
Hirschbühler, Kroch, Morin; Kroch and Santorini): forty texts from Saint
Léger and the *Chanson de Roland* through Marie de France, Chrétien's
*Yvain*, Clari, Joinville, the *Queste*, Froissart and the *Cent nouvelles
nouvelles* to Commynes, the *Histoire de Bayart* and the letters of
Marguerite de Valois, every sentence with hand-corrected tags and a full
constituency tree, so that word order and clause structure can be
searched across five centuries; the texts the corpus parsed over the
Base de français médiéval's editions are read against the held `bfm`
copies. CC BY-NC-SA 4.0. **`freem`** — FreEM LPM (Gabay, Clérice, Camps
and colleagues): French of the sixteenth to eighteenth centuries with
every word lemmatized — the Presto texts from Flores, Rabelais and Du
Bellay to Montaigne's *Essais*, the *Astrée*, Voltaire, La Pérouse and
the *Encyclopédie*; CornMol's hand-checked excerpts of 41 comedies by the
Corneilles, Molière, Scarron and Rotrou, read against the held
theatre-classique plays; eight sixteenth-century pamphlets and eighteen
Gallica prints. CC BY-NC-SA 4.0 for Presto and CornMol, CC BY 4.0 for
the rest. **`cremma-medieval`** — CREMMA Medieval (CremmaLab, ed. Ariane
Pinche, École nationale des chartes): fourteen Old and Middle French
manuscripts of the thirteenth to fifteenth centuries — Wauchier de
Denain's *Seint Confessor*, the *Chanson d'Otinel* in two witnesses, the
*Image du monde*, a bestiary, the *Sept Sages*, the trouvère songbook of
the Manuscrit du Roi, the *Examens moraux* and an *Énéide* among them —
transcribed by hand line by line as ground truth for handwriting
recognition, the abbreviations kept as the scribes wrote them. CC BY 4.0.

**The imperial waka anthologies.** **`hachidaishu`** — the Hachidaishū,
the eight imperial anthologies from the *Kokinshū* (905–c. 914) to the
*Shinkokinshū* (1201–1205), 9,499 poems in Yamamoto and Hodošček's
vocabulary dataset (2024): every poem cut into words by hand, each word
with its dictionary form in kanji and kana, inflected form, part of
speech and Bunruigoihyō thesaurus classes, numbered as in the *Shinpen
kokka taikan*, with the source's variant readings and the place names
marked. The *Goshūishū*, *Kin'yōshū*, *Shikashū* and *Senzaishū* are new
to the library. CC BY 4.0.

**The Heian court's procedures.** **`engishiki`** — the *Engishiki*, the
code of procedures for the offices of state compiled 905–927, in kanbun:
twenty of its fifty books in the National Museum of Japanese History's
new critical text with its apparatus of manuscript witnesses, and the
museum's modern-Japanese translation of eight books and English of two,
read beside the original with `show --parallel`. CC BY 4.0.

**Old Khmer.** **`jenner-khmer`** — Philip N. Jenner's dictionaries of
Pre-Angkorian and Angkorian Khmer (Pacific Linguistics, 2009), the
vocabulary of the inscriptions from the seventh to the fourteenth
century: each word with a reconstructed pronunciation, its etymology (the
modern Khmer reflex, the Sanskrit or Pāli source), its English senses and
every inscription it occurs in by K-number and date, with translated
quotations. CC BY-SA 4.0.

**Coptic, Crum whole.** **`marcion-crum`** — W. E. Crum's *A Coptic
Dictionary* (Oxford, 1939), the standard dictionary of Coptic, keyed
entire by Milan Konvička for his study program Marcion: every article
with the word's forms dialect by dialect (Sahidic, Akhmimic,
Subakhmimic, Bohairic, Fayyumic, Old Coptic), its English senses with the
Greek words Coptic renders, and Crum's page and column. GPL v2.

**The Latin of medieval Italy.** **`alim`** — the Archivio della
Latinità Italiana del Medioevo (Siena and partners, Unione Accademica
Nazionale): the Latin written in Italy from the eighth to the fifteenth
century, keyed from the printed editions — some seven hundred literary
works, letters above all, with chronicles, saints' lives, rhetoric, verse
and treatises, and the charters of the southern diplomatic editions
(Cava, Bari, Puglia, Montevergine, Naples, Trani) with Arezzo and Lucca,
each with its year and place; works already held from Corpus Corporum
or the MGH are left to them. CC BY-NC.

**The oldest Glagolitic leaves.** **`titus-old-church-slavonic`** — Jos
Schaeken's diplomatic editions on TITUS of the Kiev Folia, seven leaves
of a Roman-rite sacramentary, and the Prague Fragments, two leaves of
Byzantine-rite hymns with Czech features, line by line in Cyrillic
transliteration with the Glagolitic beside it; held for private research
under the TITUS terms, beside the canonical codices already held.

**Byzantine Greek, tagged by hand.** **`dbbe-gold`** — the linguistic
gold standard of the Database of Byzantine Book Epigrams (Colin Swaelens,
Ilse De Vos and Els Lefever, Ghent): some ten thousand words of epigram
text as the manuscripts write it, each with its lemma, part of speech and
morphology set by hand, laid as a gold layer on the held `dbbe` verses.
CC BY 4.0.

**Breton, Gaelic and Middle Welsh.** **`fr-wikisource-catholicon`** —
Jehan Lagadeuc's *Catholicon* (compiled 1464, printed at Tréguier 1499),
the first dictionary of Breton and of French, each Middle Breton word with
its French gloss and Latin equivalent, in Le Men's edition (1867) as
French Wikisource has transcribed it. **`en-wikisource-macbain`** —
Alexander MacBain's *Etymological Dictionary of the Gaelic Language* (2nd
ed., 1911), the first historical dictionary of Scottish Gaelic, each word
traced through Irish, Welsh, Breton and reconstructed Celtic to its
Indo-European comparisons, as English Wikisource has transcribed it.
Entries from pages not yet proofread there are marked so on the define
card. Both texts are in the public domain, the transcriptions CC
BY-SA. **`llyfr-ancr`** — the Book of the Anchorite of Llanddewi Brefi
(Jesus College MS 119, written 1346): the Welsh *Elucidarium*, *Ymborth
yr Enaid*, the lives of St David and St Beuno, the Vision of Paul, the
Letter of Prester John and the rest of its religious prose, every word
tagged for part of speech and corrected by hand at Marburg (Parina and
Sackmann, on Meelen's tagger). CC BY 4.0. **`gutorglyn`** — the complete
poems of Guto'r Glyn (fl. c. 1435–1493), the soldier-poet of the Wars of
the Roses, in the critical edition of the Centre for Advanced Welsh and
Celtic Studies (2013), with Modern Welsh paraphrase, English translation
and notes for every line; held for private research.

**Prakrit, Middle Persian, Tibetan verbs and the Han transcriptions.**
**`prakrit-lexicons`** — two Prakrit lexica keyed by Andrew Ollett:
Willem Bollée's glossary of the *Bṛhatkalpabhāṣya* (1998), each word with
its Sanskrit equivalent and the verses that use it, and the regional
(dēśya) words listed by the thirteenth-century grammarian Trivikrama.
CC BY-SA 4.0. **`parsipy-stems`** — the ParsiPy toolkit's table of
Middle Persian stems and their Pahlavi spellings, heterograms included,
machine-derived from the Pārsīg Database and searchable from either side;
no meanings. MIT. **`hill-verb-stems`** — Nathan Hill's *Lexicon of
Tibetan Verb Stems as Reported by the Grammatical Tradition* (2010): each
classical Tibetan verb with its present, past, future and imperative
stems and the grammars reporting them, transitivity, examples and English
meanings. Open, with credit. **`late-han-transcriptions`** — Julien
Baley's dataset of how the first Buddhist translators of the Late Han,
An Shigao, Kang Mengxiang and Lokakṣema, wrote Indic words in Chinese,
each with the Sanskrit, Pāli or Gāndhārī word it renders and its
reconstructed pronunciations. CC BY 4.0.

**Etruscan, Linear A and Meroitic.** **`etrulab`** — the EtruLab Pilot
Corpus (Francesca Ribezzi): the first 474 numbers of Pauli's *Corpus
Inscriptionum Etruscarum* (1893–1902), the funerary inscriptions of
ossuaries, urn lids, tiles and cippi from Fiesole, Volterra, Siena,
Arezzo and Cortona, in EpiDoc editions read from the plates by a model and
checked letter by letter against the print by the editor; many are also
held in `open-etruscan`, a distinct edition kept beside it. CC BY 4.0.
**`linear-a-accounting`** — Gabriele Goi's accounting edition of the
administrative documents of Linear A (version 0.3, a preview): for each
document an English summary of what it counts, the published scholars'
statements paraphrased with author and page, and the arithmetic check of
its stated totals; it translates no Minoan word. CC BY 4.0.
**`meroitic-griffith`** — Meroitic, the language of the kingdom of Meroë,
in the inscriptions F. Ll. Griffith published in 1911–1925: funerary
altars and stelae from Karanòg, Shablûl, Faras and Meroë, temple and
royal texts from Naga, Philae and Gebel Barkal, the Great Stela of
Amanirenas and Akinidad, graffiti and ostraca. A language model read
Griffith's type and hand copies for Mike Kovetsky's Meroitic project and
the reading was never proofread; cite Griffith. CC BY 4.0.

**Medieval manuscripts and charters, line by line.** **`koenigsfelden`**
— the charters and three cartularies of Königsfelden, the Habsburg
double house of Poor Clares and Franciscans near Brugg, 1270–1659
(Staatsarchiv Aargau), transcribed character-true for the University of
Zurich edition; German and Latin, each charter with its date, place and
summary. CC BY 4.0. **`transcriboquest-2025`** — pages of seven
manuscripts in seven languages keyed by hand as handwriting-recognition
ground truth: the Amra Coluim Chille of the Lebor na hUidre, an Old
French Conception Nostre Dame, the French Valerius Maximus, the Old
Swedish legend of St Barbara, two Old Castilian manuscripts and a
Bavarian Der Heiligen Leben; the Irish page is an uncorrected machine
reading. CC BY 4.0.

**Irish, Welsh and scholastic Latin held for private research.**
**`celt`** — the Corpus of Electronic Texts of University College Cork:
the texts composed before 1700, above all the Irish — sagas of the
Ulster and Finn cycles, the annals, law tracts, genealogies, saints'
lives, bardic and religious verse — with the Hiberno-Latin of Patrick,
Columbanus and Adomnán and English writing on Ireland; each text keyed
from a named print edition. **`bardic`** — the Bardic Poetry Database
(Katharine Simms, Trinity College Dublin; Dublin Institute for Advanced
Studies): the poems of the professional poets of Ireland and Gaelic
Scotland, about 1200 to 1650 — eulogy, elegy, petition, religious and
love verse — each catalogued with its period, area, poet, patron,
manuscripts and metre, and for most the text, as its edition printed it
or as transcribed from one manuscript. **`rhyddiaith`** — Welsh Prose 1300–1425
(Cardiff): diplomatic transcriptions, keyed by hand, of the Middle Welsh
prose manuscripts written between about 1275 and 1450 — law, chronicles,
tales and romances, religious, medical and bardic prose — among them the White Book of Rhydderch and the Red Book of
Hergest, the lawbooks of Hywel Dda and the Bruts, line by line with page
and column. **`corpus-thomisticum`** — the complete works of Thomas
Aquinas in Enrique Alarcón's edition after the Leonine and Parma texts,
with the works doubtfully or falsely ascribed to him marked as the
editor judges them; every paragraph carries its standard citation. All
four are held on their publishers' terms for private research.

**Automatic Sanskrit lemmas.** **`gretil-lemmas`** — Oliver Hellwig's
automatic lemmatization of 254 GRETIL texts, laid as silver lemmas on
the held passages of the same works wherever a line is found in the held
text; it adds no text. Treated like GRETIL, for non-commercial use.

**The Americas in their colonial record.** **`langas`** — the general
languages of colonial South America, 1560–1823 (CNRS): Classical Quechua
with the Huarochirí manuscript, the Third Council's sermons and the
early vocabularies; Guaraní with Ruiz de Montoya's Tesoro and the
letters of the mission towns; Tupi catechisms — each segment in its
period spelling beside a transliteration, the period Spanish or
Portuguese and a modern translation. CC BY-NC-SA. **`popolwuj`** — the
Popol Wuj in K'iche' as Francisco Ximénez copied it in 1701–1703, with
his Spanish beside it (Multepal's edition; MIT). **`brinton`** — five
volumes of Brinton's Library of Aboriginal American Literature
(1882–1890): Nahuatl sacred hymns and songs, the Annals of the
Kaqchikels, Yucatec Maya chronicles and the Güegüence, each with his
English. Public domain.

**Cherokee in Sequoyah's syllabary.** **`cherokee-nt`** — the Cherokee
New Testament as the American Bible Society printed it whole in 1860,
in the syllabary Sequoyah completed in 1821: the translation begun by
Samuel A. Worcester and Elias Boudinot (Matthew was printed in 1829) and
carried on with Stephen Foreman, all 27 books in 7,957 verses of King
James numbering, in the syllabary alone as printed, the words the
translators supplied in square brackets. The library's first Cherokee
text and its first syllabary; the electronic text of
CherokeeNewTestament.org through getBible. Public domain.

**Punic after Carthage.** **`neopunic-jongeling`** — the Neo-Punic
inscriptions of North Africa and the western Mediterranean, 2nd century
BCE to 3rd century CE, in K. Jongeling's transliteration with a
bibliography for each; bilinguals keep their Latin, Greek or Libyan
lines. Credited to Jongeling; no licence stated.

**Burmese literature by period.** **`my-wikisource`** — verse and prose
of the Pagan, Pinya, Ava, Taungoo, Nyaungyan and Konbaung periods from
the Burmese Wikisource, each work under its period; the stone
inscriptions already held elsewhere are not doubled. CC BY-SA.

**More manuscripts, line by line.** **`htromance-french`**,
**`htromance-latin`**, **`htromance-spain`** and
**`htromance-italian`** — pages of eighty-six manuscripts of the 9th to
the 16th century keyed by hand for the HTRomance project, each
manuscript with its own shelfmark, century and work. CC BY 4.0.
**`e-ndp`** — the registers of the chapter of Notre-Dame of Paris,
1326–1504: 512 pages of the canons' minutes from twenty-five registers.
CC BY 4.0. **`castilian-htr`** — the Castilian Regimiento de los
príncipes in ten manuscripts and an incunable, with pages of twenty
other Castilian books of 1300–1500. CC BY-NC-SA.

**`it-wikisource`** — the texts of the twelfth to fifteenth centuries
as Italian Wikisource holds them: 7,096 pages, 81,443 passages. Boccaccio's
Decameron in Massera's edition of 1927, proofread twice against its
scans; Marco Polo's Milione in its Tuscan version; Petrarch's Canzoniere;
the poets of the Sicilian school and the Tuscans after them (Giacomo da
Lentini, Cecco Angiolieri, Dante's lyrics, Cavalcanti), the chroniclers
and the laude; and texts in Friulian, Lombard, Ligurian and Old Occitan
under their own codes. Each page is dated by its work's composition and
staged by that date. Dante's Commedia, held from a treebank, and works
held in critical editions by other sources are left out by rule, as are
modern translations, introductions and contents pages (CC BY-SA).

**Vedic prose, sentence by sentence.** **`vedic-prose-corpus`** — the
Vedic Prose Corpus of Oliver Hellwig, Sven Sellmer and Kyoko Amano: the
Brāhmaṇas, the prose Saṃhitās of the Black Yajurveda, the Āraṇyakas, the
ritual and law sūtras, the Maitri Upaniṣad and seven commentaries on the
sūtras, 58 texts cut one sentence to a line under their own citations,
each line with its automatic lemmas, and English renderings beside most
of them. Forty-nine of the works are also in the gold DCS, in another
edition; the rest are new. Treated like GRETIL, for non-commercial use.

**More Wiktionary shelves.** Welsh and Irish (`wiktionary-cy`,
`wiktionary-ga`); Ge'ez and Sabaean (`wiktionary-gez`, `wiktionary-xsa`);
Old Khmer (`wiktionary-okz`); and the reconstructed Proto-Bantu,
Proto-Ryukyuan, Proto-Malayo-Polynesian and Proto-Sino-Tibetan
(`wiktionary-bnt-pro`, `wiktionary-jpx-ryu-pro`, `wiktionary-poz-pro`,
`wiktionary-sit-pro`). Community dictionaries; CC BY-SA and GFDL.

**The Aristotle commentators, line by line.** **`cag-tei`** — the
Commentaria in Aristotelem Graeca of the Prussian Academy (Berlin,
1882–1909) in the TEI transcription of Tomomi Nakayama and Naoya Iwata:
59 commentaries, paraphrases and school introductions from Aspasius and
Alexander of Aphrodisias to Michael of Ephesus and Sophonias, every line
cited by the edition's page and line, with the Berlin editors' critical
apparatus, the Bekker references and the margin's references to older
editions kept on the line. Read from the page images by machine and
checked against them by its editors. Most of the commentaries are also
held from First1KGreek in the same edition without apparatus; each names
its twin. CC BY 4.0.

**The Frankish capitularies.** **`capitularia`** — the Cologne edition
of the decrees of the Merovingian and Carolingian kings: 262 capitularies
in Boretius and Krause's text, and 152 manuscripts transcribed as they
stand, each naming the capitularies it carries, with Mordek's date and
origin for the manuscript. Free for non-commercial use.

**Words of the papyri.** **`papyri-wl`** — the Papyri-Wörterlisten of
Dieter Hagedorn and Klaus Maresch: 36,216 Greek and 2,390 Latin words,
personal names, place names, months and religious terms from the indexes
of the editions of documentary papyri and ostraca, each naming the
volumes that index it. The lists give no meanings; they send the reader
to the volume. CC BY 4.0.

**Charters and more manuscripts, line by line.** **`iforal`** — 67
forais, the royal charters of Portuguese towns, 1217–1491, in Latin and
Old Portuguese, each with its year and town. **`pmh`** — the Leges et
Consuetudines volume of the Portugaliae Monumenta Historica (Lisbon,
1856, ed. Alexandre Herculano): the Forum Iudicum, the general laws of
Afonso II, Sancho II and Afonso III, the forais of the 11th–13th
centuries and the municipal customaries, cited by page; public domain,
the text archive.org's uncorrected machine reading of a Google scan.
**`gallicorpora-manuscripts`**
and **`gallicorpora-incunabula`** — sample pages of eleven French
manuscripts, most of the fifteenth century, and of thirteen French prints
of 1483–1525. **`cremma-medii-aevi`** — sample pages of 21 Latin
manuscripts of the 12th–16th centuries, keyed graphemically.
**`ciham-liber`** — Pierre Bersuire's French Livy in two Paris
manuscripts and Nicholas Trevet's Latin commentary in two Lisbon volumes.
**`ciham-fabliaux`** — pages of five Old French fabliau manuscripts of
the 13th and 14th centuries. All but `pmh` keyed by hand; CC BY 4.0.

**Middle Dutch, deed by deed and witness by witness.**
**`antwerp-deeds`** — 470 deeds of the aldermen of Antwerp, 1300–1357:
sales of land and rents, annuities, gifts to the city's hospitals and
churches, in Brabantine Middle Dutch and each dated to the day, carrying
the Brabant charter record past 1300, where the Corpus Gysseling ends.
Read in Transkribus by Kestemont, Burgers, Caers and colleagues for a
study of the city's scribal hands, diplomatically, the abbreviation
marks kept; which deeds were corrected by hand is not stated. CC BY 4.0.
**`middle-dutch-witnesses`** — every surviving manuscript and early print
of two Middle Dutch texts, transcribed letter for letter: the *Dietsche
Catoen* (the Distichs of Cato in Dutch verse, nineteen witnesses from
about 1290 to the censored prints of later centuries) and *Karel ende
Elegast* (fourteen), with five passages of Jacob van Maerlant's
*Rijmbijbel* in fifteen manuscripts. Each verse stands expanded and as
written, with its folio, under the editors' verse number, so one
citation names the same verse in every witness. Edited by Sofie Moors
and Nicky Voorneveld. CC BY-SA.

**Mon-Khmer, reconstructed.** **`shorto-mkcd`** — H. L. Shorto's
Mon-Khmer Comparative Dictionary (Pacific Linguistics, 2006): 2,627
Proto-Mon-Khmer roots with their meanings and their descendants in Old,
Middle and Modern Mon and Khmer, Vietnamese, the Bahnaric, Katuic,
Khmuic, Palaungic, Aslian and Nicobarese languages and Khasi; the Old Mon
and Old Khmer forms join the held inscriptions. CC BY-SA 4.0.

**Buddhist texts, sentence beside sentence.** **`polyglotta-tlb`** — the
Thesaurus Literaturae Buddhicae of the Bibliotheca Polyglotta (Oslo,
edited by Jens Braarvig): Mahāyāna sūtras, the Mūlasarvāstivāda Vinaya,
treatises of Nāgārjuna, Asaṅga, Vasubandhu, Candrakīrti and Śāntideva,
Aśvaghoṣa's epics, the Mahāvyutpatti and an Old Uyghur tale, each in its
Sanskrit, Tibetan and Classical Chinese versions as documents of their
own, aligned by the sentence number they share. Modern renderings are
left out. Copyright Jens Braarvig and the Norwegian Institute of
Philology; free for fair use with credit.

**Tamil words.** **`tamilex-lexicon`** — the dictionary in progress of
the TAMILEX project (Hamburg), beside its editions held as `tamilex`:
the lemma index of the classical Tamil corpus, from the Caṅkam
anthologies to the devotional canons, each headword with its grammar, a
short English gloss, its number in Burrow and Emeneau's Dravidian
Etymological Dictionary and the forms the editions attest, and twenty
worked articles, mostly by Eva Wilden, with senses, translated
quotations, the meanings of the nikaṇṭu lexicons and the commentators'
glosses. CC BY 4.0. **`madras-lexicon`** — the *Tamil Lexicon* of the
University of Madras (six volumes and a supplement, 1924–1936), the
standard large dictionary of Tamil, covering the language from the
Caṅkam anthologies to the speech of the 1920s: 107,450 headwords, each
with its transliteration, grammar, etymology (the Sanskrit, Urdu,
Telugu, Arabic and English loans; the Telugu, Kannada and Malayalam
cognates) and numbered senses in English and Tamil with quotations from
the literature. The Digital South Asia Library's text (University of
Chicago) in Pitchaimuthu M's copy, which keeps one entry per spelling,
so of several printed words spelt alike only one is here. CC BY-NC-ND
2.0, held unaltered.

**Five dictionaries of South Asia and Persia, read from the Digital
Dictionaries of South Asia page by printed page.** **`platts`** — John T.
Platts, *A Dictionary of Urdū, Classical Hindī, and English* (1884), the
standard dictionary of the classical language, each headword in Perso-
Arabic script, Devanagari where Platts gives it, and transliteration, with
its etymology. **`steingass`** — F. Steingass, *A Comprehensive
Persian–English Dictionary* (1892). **`molesworth`** — J. T. Molesworth,
*A Dictionary, Marathi and English* (2nd ed., 1857). **`paia-sadda-mahannavo`**
— Hargovind Das Sheth's *Pāia-sadda-mahaṇṇavo* (1923–1928), the
Prakrit–Hindi dictionary with its citations of the Jain canon.
**`gundert`** — Hermann Gundert, *A Malayalam and English Dictionary*
(1872). Homographs stay separate entries, and an entry is found by its
headword in its own script or in the dictionary's transliteration. The
first three are CC BY-NC-ND as their pages state; the last two state no
licence and are works of 1872 and 1923–1928.

**Korean Buddhist writing and the songs of Kyunyŏ.** **`kabc-bj`** — the
Korean Buddhist collected works (*Han'guk Pulgyo chŏnsŏ* 韓國佛敎全書,
Dongguk University), the Korean Buddhist writing of Silla to late Chosŏn,
almost all in Literary Chinese. Held so far: the *Kyunyŏ-jŏn* 均如傳
(Hyŏngnyŏn Chŏng, 1075), the life of the Hwaŏm master Kyunyŏ (923–973)
in ten parts, which preserves his eleven songs on Samantabhadra's vows in
hyangchal — Korean written in Chinese characters; with the fourteen of
the *Samguk yusa* they are nearly all of Old Korean as connected text —
and Ch'oe Haenggwi's Chinese verse renderings of the songs (967). The
Dongguk edition with its apparatus, keyed by hand; held for private
research.

**The Korean rhyme book of 1448.** **`dongguk-jeongun`** — the *Dongguk
jeongun* 東國正韻, compiled at King Sejong's order by Sin Sukju and his
colleagues (1447, printed 1448): the reformed court reading of every
Chinese character, spelled in the new Korean alphabet with tone points,
its 2,205 homophone groups ordered by rhyme, initial and tone; every
character is its own entry, with its reading, tone, rhyme, initial and
fellow homophones. Late Middle Korean. From Korean Wikisource by way of
the rimedict repository; CC BY-SA 4.0, the book public domain.

**Hattic, the basic vocabulary.** **`hattic-slots`** — the hundred
Leipzig–Jakarta meanings as the hattic-semitic project filled them for
Hattic, the non-Indo-European language of the Hittite archives: the
slots a form can be read for from Schuster's bilinguals (1974) or
Kammenhuber's handbook (1969), each with its page, stem, segmentation
and the edition's German gloss, marked secure or doubtful; the empty
slots are left out. CC BY 4.0 for the selection.

**Raetic and Lepontic, word by word and morpheme by morpheme.**
**`tir-words`** — the lexicon of the Thesaurus Inscriptionum Raeticarum
(Vienna), the dictionary beside the inscriptions held as `tir`: every
word form attested in the Raetic inscriptions with its part of speech,
case, lemma, morphemic analysis, meaning where one can be given and a
commentary on the Etruscan, Latin and Celtic parallels, and eleven
morpheme entries for the case and verb endings. The Lexicon
Leponticum's word shelf `lexlep-words` now carries its morpheme pages
too, each with its type and function, phonemic analysis and
Indo-European and Proto-Celtic reconstructions. Both non-commercial, at
the editors' request.

**More reconstructed vocabularies.** English Wiktionary's
Proto-Athabaskan, Proto-Muskogean, Proto-Mixtec and Proto-Tupi-Guarani
(`wiktionary-ath-pro`, `wiktionary-nai-mus-pro`, `wiktionary-omq-mxt-pro`,
`wiktionary-tup-gua-pro`); Proto-Sabaki (`wiktionary-bnt-sab-pro`);
Proto-Hellenic and Proto-Tocharian (`wiktionary-grk-pro`,
`wiktionary-ine-toc-pro`); Proto-Khanty (`wiktionary-kca-pro`);
Proto-Malayic, Proto-Tai, Proto-Bodish and Proto-Naish
(`wiktionary-poz-mly-pro`, `wiktionary-tai-pro`, `wiktionary-sit-bdi-pro`,
`wiktionary-sit-nas-pro`) — reconstructed headwords with their
descendant trees into the attested languages. Community dictionaries; CC
BY-SA and GFDL.

**Wiktionary's small and ancient languages.** Thirty-nine shelves of
English Wiktionary's entries for languages known from few texts, each
word with its etymons and descendants where the field has them. Ancient
Italy and Iberia: Oscan, Faliscan, South Picene, Venetic, Lepontic,
Messapic and Elymian (`wiktionary-osc`, `wiktionary-xfa`,
`wiktionary-spx`, `wiktionary-xve`, `wiktionary-xlp`, `wiktionary-cms`,
`wiktionary-xly`), Iberian, Celtiberian and Lusitanian
(`wiktionary-xib`, `wiktionary-xce`, `wiktionary-xls`), and the Mozarabic
of al-Andalus in Hebrew and Arabic script (`wiktionary-mxi`). Gaul:
Gaulish, beside the RIIG inscriptions (`wiktionary-cel-gau`). The Celtic
fringe: the Primitive Irish of the ogham stones, Pictish, Classical
Gaelic, Old and Middle Cornish (`wiktionary-pgl`, `wiktionary-xpi`,
`wiktionary-ghc`, `wiktionary-oco`, `wiktionary-cnx`). Anatolia and the
Near East: Phrygian, Carian, Lydian, Hattic, Elamite, Moabite, Ammonite,
Minaean and Old South Arabian (`wiktionary-xpg`, `wiktionary-xcr`,
`wiktionary-xld`, `wiktionary-xht`, `wiktionary-elx`, `wiktionary-obm`,
`wiktionary-sem-amm`, `wiktionary-inm`, `wiktionary-sem-srb`). The Nile: Meroitic and Old Nubian
(`wiktionary-xmr`, `wiktionary-onw`). Asia: Old Tamil, Newar, Tangut,
Classical Mongolian, Pyu, Old Burmese, Old Mon, Old Javanese and Old
Sundanese (`wiktionary-oty`, `wiktionary-new`, `wiktionary-txg`,
`wiktionary-cmg`, `wiktionary-pyx`, `wiktionary-obr`, `wiktionary-omx`,
`wiktionary-kaw`, `wiktionary-osn`), and a few words of Zhang-Zhung in
Tibetan script (`wiktionary-xzh`); the Andes: Classical Quechua
(`wiktionary-qwc`). Old Javanese and Tangut are the largest; most of the
epigraphic languages count a few dozen words. Community dictionaries;
CC BY-SA and GFDL.

**Twenty-nine more reconstruction shelves.** English Wiktionary's
reconstructed vocabularies of the branches below the great families,
each headword with its descendant tree into the attested languages.
Indo-European: Proto-Anatolian (`wiktionary-ine-ana-pro`, into Hittite,
Luwian, Lycian, Lydian and Carian), Proto-Indo-Aryan
(`wiktionary-inc-pro`), Proto-Nuristani (`wiktionary-iir-nur-pro`), and
the Scythian branch of Iranian — Proto-Scythian, Proto-Sarmatian,
Proto-Saka-Wakhi and Proto-Saka (`wiktionary-xsc-pro`,
`wiktionary-xsc-sar-pro`, `wiktionary-xsc-skw-pro`,
`wiktionary-xsc-sak-pro`). Uralic: Proto-Mordvinic, Proto-Mari,
Proto-Mansi and Proto-Selkup (`wiktionary-urj-mdv-pro`,
`wiktionary-chm-pro`, `wiktionary-mns-pro`, `wiktionary-sel-pro`).
Austronesian: Proto-Atayalic and Proto-Rukai of Taiwan
(`wiktionary-map-ata-pro`, `wiktionary-dru-pro`), Proto-Philippine
(`wiktionary-phi-pro`), Proto-Malayo-Sumbawan and Proto-Malayo-Chamic
(`wiktionary-poz-msa-pro`, `wiktionary-poz-mcm-pro`), Proto-Chamic
(`wiktionary-cmc-pro`), Proto-Central-Eastern and Proto-Eastern
Malayo-Polynesian (`wiktionary-poz-cet-pro`, `wiktionary-pqe-pro`),
Proto-Micronesian (`wiktionary-poz-mic-pro`), and Proto-Nuclear and
Proto-Eastern Polynesian (`wiktionary-poz-pnp-pro`,
`wiktionary-poz-pep-pro`). Asia: Proto-South Dravidian I
(`wiktionary-dra-sdo-pro`), Proto-Bahnaric (`wiktionary-mkh-ban-pro`),
Proto-Kuki-Chin (`wiktionary-tbq-kuk-pro`) and Proto-Hmong-Mien
(`wiktionary-hmx-pro`). Africa: Proto-Nguni and Proto-Yoruboid
(`wiktionary-bnt-ngu-pro`, `wiktionary-alv-yrd-pro`). North America:
Proto-North Iroquoian (`wiktionary-iro-nor-pro`). Most count a few dozen
headwords; Proto-Nguni, Proto-Yoruboid, Proto-South Dravidian I and
Proto-Philippine about a hundred each. Community dictionaries; CC BY-SA
and GFDL.
