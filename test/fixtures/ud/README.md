# Universal Dependencies fixtures (CoNLL-U)

Real upstream samples from Universal Dependencies ancient-language treebanks
(CLAUDE.md fixture rules), one directory per treebank.

- **Retrieved:** 2026-07-03 for the first four treebanks; **2026-07-09** for the
  first two Old East Slavic treebanks (`old-east-slavic-birchbark`,
  `old-east-slavic-rnc`, packet P10-2); **2026-07-11** for the third,
  `old-east-slavic-ruthenian` (packet P13-1b); **2026-07-17** for the two Old
  Irish glosses treebanks (`old-irish-dipsgg`, `old-irish-dipwbg`, packet
  P25-2); **2026-07-19** for the Hittite treebank (`hittite-hittb`, packet
  P31-0), for the two Perseus treebanks (`ancient-greek-perseus`,
  `latin-perseus`, packet P31-6) and for the two Classical Chinese treebanks
  (`classical-chinese-kyoto`, `classical-chinese-tuecl`, packet P32-0) — all
  from `master` of each treebank's UD repo via `raw.githubusercontent.com`.
  **2026-07-23** for the ELEVEN historical-wave treebanks (packet P43-1):
  `classical-armenian-caval`, `old-french-profiterole`,
  `middle-french-profiterole`, `ottoman-boun`, `ottoman-dudu`, `greek-ptnk`,
  `hebrew-ptnk`, `akkadian-riao`, `akkadian-pisandub`, `coptic-bohairic`,
  `egyptian-pc` — all from `master` via `raw.githubusercontent.com`.
  **2026-07-25** for the THREE Romance-pack treebanks (packet P45-1):
  `latin-llct`, `latin-udante`, `romanian-nonstandard` — all from `master`
  via `raw.githubusercontent.com`.
- **Acquisition plan** approved by owner 2026-07-03 (dev-loop §8; packet P3-1);
  the first two OES treebanks added under packet P10-2 (survey pick #1,
  `.docs/surveys/slavic-survey.md` §1); the Ruthenian treebank under packet P13-1b
  (survey-II pick #1, `.docs/surveys/slavic-survey-2.md` §1).
- **Trim procedure:** each source `*-ud-test.conllu` was trimmed to its **first 50
  complete sentence blocks**. A block = comment lines + token lines up to and
  including the terminating blank line. Files end with a blank line and contain
  only complete blocks (validated: 10 tab-columns per token line, no dangling
  partial block). See the Latin-ITTB note for its extra MWT rule.

## Files

| Dir / file | Source URL | Src bytes | Trimmed bytes | Blocks |
|---|---|---|---|---|
| `gothic-proiel/got_proiel-ud-test-head50.conllu` | `UD_Gothic-PROIEL/master/got_proiel-ud-test.conllu` | 970,958 | 48,093 | 50 |
| `greek-proiel/grc_proiel-ud-test-head50.conllu` | `UD_Ancient_Greek-PROIEL/master/grc_proiel-ud-test.conllu` | 1,465,264 | 91,320 | 50 |
| `sanskrit-vedic/sa_vedic-ud-test-head50.conllu` | `UD_Sanskrit-Vedic/master/sa_vedic-ud-test.conllu` | 3,035,277 | 72,407 | 50 |
| `latin-ittb/la_ittb-ud-test-head50+mwt.conllu` | `UD_Latin-ITTB/master/la_ittb-ud-test.conllu` | 3,184,535 | 61,008 | 50 |
| `old-east-slavic-birchbark/orv_birchbark-ud-test-head50.conllu` | `UD_Old_East_Slavic-Birchbark/master/orv_birchbark-ud-test.conllu` | 1,446,600 | 63,865 | 50 |
| `old-east-slavic-rnc/orv_rnc-ud-test-head50.conllu` | `UD_Old_East_Slavic-RNC/master/orv_rnc-ud-test.conllu` | 2,483,580 | 365,977 | 50 |
| `old-east-slavic-ruthenian/orv_ruthenian-ud-test-head50.conllu` | `UD_Old_East_Slavic-Ruthenian/master/orv_ruthenian-ud-test.conllu` | 940,453 | 309,311 | 50 |
| `old-irish-dipsgg/sga_dipsgg-ud-test-head50.conllu` | `UD_Old_Irish-DipSGG/master/sga_dipsgg-ud-test.conllu` | 37,231 | 24,075 | 50 |
| `old-irish-dipsgg/not-to-release/incomplete-head10.conllu` | `UD_Old_Irish-DipSGG/e92ab886…/not-to-release/incomplete.conllu` | 1,689,484 | 4,804 | 10 |
| `old-irish-dipwbg/sga_dipwbg-ud-test.conllu` | `UD_Old_Irish-DipWBG/master/sga_dipwbg-ud-test.conllu` | 32,767 | 32,767 (whole) | 34 |
| `hittite-hittb/hit_hittb-ud-test-head50.conllu` | `UD_Hittite-HitTB/master/hit_hittb-ud-test.conllu` | 118,705 | 46,175 | 50 |
| `ancient-greek-perseus/grc_perseus-ud-test-head50.conllu` | `UD_Ancient_Greek-Perseus/master/grc_perseus-ud-test.conllu` | 1,979,022 | 85,337 | 50 |
| `latin-perseus/la_perseus-ud-test-head50.conllu` | `UD_Latin-Perseus/master/la_perseus-ud-test.conllu` | 1,153,778 | 61,276 | 50 |
| `classical-chinese-kyoto/lzh_kyoto-ud-test-head50.conllu` | `UD_Classical_Chinese-Kyoto/master/lzh_kyoto-ud-test.conllu` | 2,698,869 | 22,472 | 50 |
| `classical-chinese-kyoto/lzh_kyoto-ud-dev-slices.conllu` | `UD_Classical_Chinese-Kyoto/master/lzh_kyoto-ud-dev.conllu` | 3,032,014 | 9,831 | 18 |
| `classical-chinese-tuecl/lzh_tuecl-ud-test-head50.conllu` | `UD_Classical_Chinese-TueCL/master/lzh_tuecl-ud-test.conllu` | 59,420 | 29,817 | 50 |
| `icelandic-icepahc/is_icepahc-ud-dev-head50.conllu` | `UD_Icelandic-IcePaHC/master/is_icepahc-ud-dev.conllu` | 11,860,801 | 49,397 | 50 |
| `classical-armenian-caval/xcl_caval-ud-test-head50.conllu` | `UD_Classical_Armenian-CAVaL/master/xcl_caval-ud-test.conllu` | 1,401,518 | 122,771 | 50 |
| `old-french-profiterole/fro_profiterole-ud-test-head50.conllu` | `UD_Old_French-PROFITEROLE/master/fro_profiterole-ud-test.conllu` | 1,776,610 | 31,730 | 50 |
| `middle-french-profiterole/frm_profiterole-ud-test-head50.conllu` | `UD_Middle_French-PROFITEROLE/master/frm_profiterole-ud-test.conllu` | 1,259,818 | 85,611 | 50 |
| `ottoman-boun/ota_boun-ud-test-head50.conllu` | `UD_Ottoman_Turkish-BOUN/master/ota_boun-ud-test.conllu` | 648,806 | 80,671 | 50 |
| `ottoman-dudu/ota_dudu-ud-test-head50.conllu` | `UD_Ottoman_Turkish-DUDU/master/ota_dudu-ud-test.conllu` | 868,264 | 38,529 | 50 |
| `greek-ptnk/grc_ptnk-ud-test-head50.conllu` | `UD_Ancient_Greek-PTNK/master/grc_ptnk-ud-test.conllu` | 1,209,705 | 158,190 | 50 |
| `hebrew-ptnk/hbo_ptnk-ud-test-head50.conllu` | `UD_Ancient_Hebrew-PTNK/master/hbo_ptnk-ud-test.conllu` | 3,246,453 | 293,919 | 50 |
| `akkadian-riao/akk_riao-ud-test-head50.conllu` | `UD_Akkadian-RIAO/master/akk_riao-ud-test.conllu` | 1,963,720 | 51,089 | 50 |
| `akkadian-pisandub/akk_pisandub-ud-test-head50.conllu` | `UD_Akkadian-PISANDUB/master/akk_pisandub-ud-test.conllu` | 101,792 | 43,648 | 50 |
| `coptic-bohairic/cop_bohairic-ud-test-head50.conllu` | `UD_Coptic-Bohairic/master/cop_bohairic-ud-test.conllu` | 1,100,840 | 139,571 | 50 |
| `egyptian-pc/egy_pc-ud-test-head50.conllu` | `UD_Egyptian-PC/master/egy_pc-ud-test.conllu` | 1,568,610 | 53,403 | 50 |
| `latin-llct/la_llct-ud-test-head50.conllu` | `UD_Latin-LLCT/master/la_llct-ud-test.conllu` | 2,345,127 | 163,620 | 50 |
| `latin-udante/la_udante-ud-test-head50.conllu` | `UD_Latin-UDante/master/la_udante-ud-test.conllu` | 1,319,582 | 176,683 | 50 |
| `romanian-nonstandard/ro_nonstandard-ud-test-head50.conllu` | `UD_Romanian-Nonstandard/master/ro_nonstandard-ud-test.conllu` | 1,904,846 | 199,466 | 50 |

(All URLs prefixed `https://raw.githubusercontent.com/UniversalDependencies/`.)

### Old East Slavic (Birchbark + RNC) trim note (P10-2)

Both OES fixtures are the plain **first 50 complete sentence blocks** of their
`orv_*-ud-test.conllu`. Neither file contains any multiword-token range line
(`n-m`) or empty node (`n.m`) — checked across the whole test split, not just the
head — so, unlike Latin-ITTB, there was nothing extra to preserve; the head-50
slice is representative as-is. The RNC slice is comparatively large (365,977 B)
because Middle-Russian chancery sentences are long (this head-50 runs 2–396
tokens per sentence, mean ~86) and each token line carries a rich RNC-derived
MISC column — the bytes are honest real data, not padding; the count stays at 50
sentences for parity with the other treebanks. Both files carry the CoNLL-U
`# newdoc id`, `# transl_ru`/`# transl_en_*`, `# text` and per-sentence
`# sent_id` comments; the LEMMA (col 3) column is populated (the `orv` lemma-row
acceptance in `universal_dependencies_test.rb`).

### Old East Slavic Ruthenian trim note (P13-1b)

`old-east-slavic-ruthenian/orv_ruthenian-ud-test-head50.conllu` is likewise the
plain **first 50 complete sentence blocks** of `orv_ruthenian-ud-test.conllu`
(390 blocks total). The whole test split contains **no** multiword-token range
line (`n-m`) and **no** empty node (`n.m`) — checked file-wide — so, as with
Birchbark/RNC, the head-50 slice is representative with nothing extra to append.
The slice is 309,311 B because these are long legal/chancery sentences: the head
opens with the Second Lithuanian Statute (1566) and one sentence
(`StatutVKL1566-10`) runs 73 tokens. Comment lines are `# newdoc = …`,
`# lang = orv-be` (a finer BCP-47 regional subtag — Old East Slavic, Belarus —
NOT the UD treebank language, which is `orv`, the file-stem prefix shared with
Birchbark/RNC), `# title`, `# note`, `# newpar`, and per-sentence `# sent_id` /
`# text`. The LEMMA (col 3) column is manually annotated and populated (the
`orv` lemma-row acceptance asserts the opening NOUN lemma `артыкулъ` "article"
at `…:StatutVKL1566-1`, surface form `АРТЫКУЛЪ`).

### Old Irish glosses trim note (P25-2)

`old-irish-dipsgg/sga_dipsgg-ud-test-head50.conllu` is the plain **first 50
complete sentence blocks** of `sga_dipsgg-ud-test.conllu` (64 blocks upstream —
the dependency-annotated subset of the collection's 3,471 St Gall Priscian
glosses; the treebank is test-set only). `old-irish-dipwbg/sga_dipwbg-ud-test.conllu`
is the **whole upstream file** (34 blocks < 50 — the 42-gloss Würzburg treebank
is tiny and growing; byte-identical to upstream at retrieval,
sha256 `f04fd8e44c60be16b68f8ced77cbcd34a304f5986671c48f10e92ad6b9ac161a`).
Neither test split contains any multiword-token range line (`n-m`) or empty
node (`n.m`) — checked file-wide. Comment lines are per-sentence `# sent_id`
(plain integers), `# reference` (manuscript locus, e.g. `1a1`/`16d8`),
`# scribe` (DipSGG), `# text`, `# translation` (DipSGG). The LEMMA column is
populated on most tokens (upstream file-wide: DipSGG 392/418, DipWBG 428/438;
this DipSGG head-50 trim: 246/269 — the rest are `_`, honest upstream gaps). The glosses code-mix Latin inside Irish (both READMEs:
"only those glosses which contain some Irish text are collected here");
the treebank language tag is `sga`, the same one-tag-per-treebank practice
as RNC's Middle Russian under `orv`. Note the SAME St Gall glosses arrive
at a different grain via CorPH (sibling packet P25-0, morphology) — two
honest witnesses, NO dedup (the MW-beside-kaikki precedent).

**The unreleased DipSGG layer (2026-10-14).**
`old-irish-dipsgg/not-to-release/incomplete-head10.conllu` is the plain
**first 10 complete sentence blocks** of the repo's
`not-to-release/incomplete.conllu`, cut verbatim from the held canonical
clone (HEAD `e92ab8864f37c40e94960f3950a21fb19f167b2e`; upstream file
sha256 `f519d2db2e415865bca47b2bb5dd6757c48f565e4fe364674d58aac172799e63`),
mirrored at the same relative path so discovery walks the same layout.
Upstream file-wide: 3,406 sentence blocks (sent_ids 21–3469, disjoint from
the released test set's 64; references disjoint too — together the
collection's 3,470 glosses), 21,358 tokens, no MWT/empty-node lines, the
same five comments as the release (`sent_id`, `reference`, `scribe`,
`text`, `translation`), and EVERY HEAD/DEPREL `_` — no dependency layer
yet. Use granted by the maintainer, Adrian Doyle (by email, 2026-10-14),
under the main release's license (CC BY-NC-SA 4.0); the content is
unreleased because unproofed (the caveats are recorded verbatim in the
UD adapter's DipSGG comment).

### Hittite HitTB trim note (P31-0)

`hittite-hittb/hit_hittb-ud-test-head50.conllu` is the plain **first 50
complete sentence blocks** of `hit_hittb-ud-test.conllu` (136 blocks upstream —
the whole treebank: 136 sentences / 1,309 words of Hoffner & Melchert tutorial
examples, test-set only, the DipWBG shape; upstream file sha256
`a55968a8a694503431cfceebf06fad3d2de6a509cc32f92f53710b58fa5fd019` at
retrieval). The treebank is RICH in **multiword-token range lines** — clitic
chains (`ta=an`, `nu=za`, `n=an=ši`…) are split into syntactic words under an
MWT range, 255 range lines file-wide, **98 inside this head-50** — so the
Latin-ITTB MWT machinery is exercised massively; no empty nodes file-wide.
Comment lines are per-sentence `# sent_id` (Hoffner & Melchert section
numbers, e.g. `5.7`), `# text` (bound transliteration), `# translation`, and
`# source` — the REAL manuscript/edition locus (`KBo 6.2 i 16-17 (OH/OS) =
Laws §10`), spanning Old/Middle/New Hittite. The LEMMA column is fully
populated (1,309/1,309 file-wide; Sumerograms lemmatized to their Hittite
readings where known, e.g. `LÚ.U19.LU-an` → `antuhša-`). Language `hit`.

### Perseus pair trim note (P31-6)

Both fixtures are the plain **first 50 complete sentence blocks** of their
upstream test split, retrieved 2026-07-19 from `master`; upstream file sha256
at retrieval:

- `grc_perseus-ud-test.conllu`
  `e18d47c395c0ec8da678fb5e315ce6d90133e88c25ed2a55bc72a2a66e6254d5`
  (1,306 blocks upstream; **no** multiword-token range line and **no** empty
  node file-wide, checked across the whole split — nothing extra to preserve).
  The head-50 is a single `# newdoc id = tlg0008.tlg001.perseus-grc1.12.tb.xml`
  run — Athenaeus, *Deipnosophists* book 12 (the whole test split is Athenaeus
  books 12–13; the treebank's Homer/Hesiod/tragedy bulk sits in the other
  splits, honest note).
- `la_perseus-ud-test.conllu`
  `e0e53fdcc8040a2a6d3b6e7b5dfa69fa35d355ce11cae0682b61e6848745d386`
  (939 blocks upstream, 189 MWT range lines file-wide, no empty nodes;
  **exactly 1 MWT range falls inside the head-50** — block 16, sent
  `phi0690.phi003.perseus-lat1.tb.xml@66`, the enclitic `5-6 mecum` →
  `me` + `cum` — so the ITTB MWT machinery is exercised without any append).
  The head-50 is Vergil, *Aeneid* (`phi0690.phi003`); the split's other
  newdocs (Ovid, Petronius, Phaedrus) fall past the head.

Comment lines in both: `# newdoc id`, per-sentence `# sent_id`
(`<perseus-file>@<n>`, globally unique) and `# text`. The LEMMA (col 3) column
is fully populated file-wide (grc 20,959/20,959 word lines, lat
10,964/10,964); Latin MISC carries `LId=` lemma-sense indices (e.g. `LId=tu1`),
kept verbatim.

### Classical Chinese pair trim note (P32-0)

Both fixtures are the plain **first 50 complete sentence blocks** of their
upstream test split, retrieved 2026-07-19 from `master`; upstream file sha256
at retrieval:

- `lzh_kyoto-ud-test.conllu`
  `e492ba5f5054ee560c33197e1681a5c18c3f21adff7dca82be3ed4af09cbf1e5`
  (5,528 blocks upstream; **no** multiword-token range line and **no** empty
  node file-wide — checked across ALL THREE Kyoto splits, not just test:
  Classical Chinese is written character-per-word, no clitic fusion — nothing
  extra to preserve). The head-50 is a single
  `# newdoc id = KR1h0004_001` run — 論語 學而篇第一 (Analects book 1,
  Kanripo id KR1h0004), title sentence + paragraphs 1–9, 233 word lines.
  SCALE NOTE (the honest census, 2026-07-19): the WHOLE Kyoto treebank is
  86,239 sentences / 433,169 word lines / 9,641 distinct lemmas across
  train (74,609 sents / 36,466,278 B) + dev (6,102 / 3,032,014 B) + test
  (5,528 / 2,698,869 B) ≈ 42.2 MB of conllu — 論語, 孟子, 禮記, 十八史略,
  楚辭, 戰國策, 唐詩三百首 and three sutras (README census; v2.18-era
  master). This one treebank dwarfs the rest of the `ud` source combined.
  LEMMA fully populated file-wide (433,169/433,169); XPOS carries the
  Kyoto four-field kanbun tags (`v,動詞,行為,動作`), MISC carries `Gloss=`
  English glosses — all ride the token annotations verbatim.
- `lzh_tuecl-ud-test.conllu`
  `596d6b22837e0e5bc72471dc6d10d80029da276c4e3298d89bfd4a1c1727fa2a`
  (100 blocks upstream — the whole treebank is 100 sentences / 648 word
  lines of Zhuangzi's 逍遥游 "Enjoyment in Untroubled Ease", test-set only,
  the DipWBG shape; no MWT/empty nodes file-wide; head-50 = sentences 1–50).
  QUIRK, deliberately inside the trim: TueCL carries **free-form comment
  lines with no `= `** — bare Chinese working notes (`# 北方的海里有一条大鱼`),
  annotator questions (`# ???宿是名词`), and `# gloss = …` English lines —
  which the parser must (and does) ignore, interpreting only
  sent_id/text/source. LEMMA populated on 646/648 word lines (2 honest `_`
  gaps upstream); XPOS is `_` throughout; some MISC carry `Translit=`
  variant-character notes (`通“溟”`), kept verbatim.

Comment lines: Kyoto has `# newdoc id`, `# newpar text`, per-sentence
`# sent_id` (`KR1h0004_001_par1_3-7` — Kanripo doc + paragraph + character
span) and `# text`; TueCL has per-sentence `# sent_id` (plain integers 1–100),
`# text`, most blocks `# gloss`, plus the free-form notes above.

### Kyoto dev-slices trim note (P33-3, the Kanripo crosswalk)

`classical-chinese-kyoto/lzh_kyoto-ud-dev-slices.conllu` — retrieved
2026-07-20 from `master` (`lzh_kyoto-ud-dev.conllu`, sha256
`b67614202e30006f9cada1abccbd8f04371f50bd9821791db4c3932a3fd6b3a7`,
3,032,014 B, 6,102 blocks, 26 newdocs). NOT a head-50: the crosswalk
producer needs several Kanripo texts in one file, and the dev head is all
論語 — so the trim is the **first 3 complete sentence blocks of each of six
real `# newdoc id` runs**, verbatim in file order within each run, blocks
intact: `KR1h0004_012` + `KR1h0004_013` (論語 books 12–13 — a two-juan span
for the detail line), `KR1h0001_011` (孟子), `KR4a0001_005` (楚辭 遠遊 —
wave-1 KR4), `KR6f0082_001` (佛說阿彌陀經 — the KR6 sutra the README
mis-lists under train; the data is authoritative) and `KR2e0003_029`
(戰國策 西周 — out-of-wave KR2, the dangling-edge case). 18 blocks, 9,831 B.
The full-split id census (all three splits, 2026-07-20) lives in
`Nabu::KyotoKanripoCrosswalk`'s class note.

### Icelandic IcePaHC trim note (P40-g, the Germanic phase)

`icelandic-icepahc/is_icepahc-ud-dev-head50.conllu` is the plain **first 50
complete sentence blocks** of `is_icepahc-ud-dev.conllu` (retrieved 2026-07-22
from `master`; upstream file sha256 at retrieval
`1ea62344c94791c91f974bc243fab0b08a2c20febafa0b2a5146c9ad342ef68d`). The **dev**
split was chosen over test only because both are ~11.9 MB and dev sorts first;
the treebank is a rule-based UD conversion of the Icelandic Parsed Historical
Corpus (IcePaHC), spanning Old Norse (12th c.) to Modern Icelandic. Upstream
dev has 4,866 blocks; **221 multiword-token range lines file-wide, exactly 1
inside the head-50** (block 30, `1-2 láttu` — an enclitic `lát`+`þú`), and **no
empty nodes** — so the Latin-ITTB MWT machinery is exercised without any append.
Comment lines are per-sentence `# sent_id` (`<year>.<TEXT>.<GENRE>,<n>.<n>`,
e.g. `1250.THETUBROT.NAR-SAG,1.1`), `# X_ID`, and `# text`. The LEMMA (col 3)
column is fully populated; XPOS carries the IcePaHC/Penn constituency tags
(`ADV`, `PRO-N`, `VBDI`), MISC an `IFD_tag=` field (the Icelandic Frequency
Dictionary tag). Language tag `is`.

### Historical-wave trim note (P43-1, 2026-07-23)

The eleven historical-wave fixtures are each the plain **first 50 complete
sentence blocks** of their upstream `*-ud-test.conllu`, retrieved from `master`.
All comment lines inside the head are kept verbatim, including the block
boundary markers (`# newdoc id` for `fro`/`hbo`/`cop`, `# doc_id` for `frm`).
Notable per-treebank shapes:

- **`hebrew-ptnk` (hbo) — NFC-EXEMPT.** hbo is on `Normalize::NFC_EXEMPT_LANGUAGES`
  (Masoretic combining-mark order is not NFC-stable; owner ruling 2026-07-18),
  so its passage text is stored **byte-verbatim**. The PTNK `# text` lines
  already ship in NFC order (checked: NFC changes 0 of the head's text lines),
  so `ConlluParser`'s boundary `Normalize.nfc` is a no-op and byte-honesty holds
  with **no parser change**. The adapter test pins the opening passage byte-equal
  to the source `# text` line. Rich MWT: 400 range lines inside the head (the
  Latin-ITTB machinery), no empty nodes.
- **`ottoman-boun`/`-dudu` (ota).** BOUN carries a `# text_arabic` comment per
  block AND an Arabic-script surface form in each token's MISC column (with
  internal spaces — still one tab-delimited field, 10 columns hold); both ride
  through interpreted only where the parser looks (`sent_id`/`text`/`source`).
- **`coptic-bohairic` (cop).** Bohairic Gospel of Mark; blocks carry a run of
  `# meta::…`, `# global.Entity` and `# text_en` comments the parser ignores.
  462 MWT range lines inside the head (Coptic article+noun bound groups).
- **`greek-ptnk`/`hebrew-ptnk`** are `parallel_id`-aligned Septuagint/Masoretic
  Pentateuch — a NEW grc treebank and the first hbo TREEBANK lane; no dedup
  concern (distinct upstream data from greek-proiel/ancient-greek-perseus and
  from the native OSHB/BHSA hebrew shelves).
- **`egyptian-pc` (egy)** — Pyramid Texts (Sethe): transliteration with
  combining diacritics (`č̣`, `ꞽ`); egy is NOT exempt, so its text is NFC per the
  invariant. **`classical-armenian-caval` (xcl)**, **`old-`/`middle-french-
  profiterole` (fro/frm)**, **`akkadian-riao`/`-pisandub` (akk)** are plain
  head-50 slices with the MWT counts recorded in `manifest.yml`.

### Historical-wave licenses (P43-1, read verbatim 2026-07-23)

Read from each repo's `LICENSE.txt`/`README` by the packet scout; used exactly,
never re-derived. The file's plain-short-name idiom is used for the `license:`
string, the conflict/provenance nuance in the adapter comments. **The `ud`
source class stays `nc`** (most-restrictive present), so the BY-SA/BY treebanks
are never over-shared.

- **UD_Classical_Armenian-CAVaL** — CC BY-NC-SA 4.0 → **nc** (explicit override).
- **UD_Old_French-PROFITEROLE** — CONFLICTING: `LICENSE.txt` CC BY-SA 4.0 vs
  README CC BY-NC-SA 3.0. Conservative ruling: NonCommercial controls → **nc**,
  pending upstream clarification (re-read at next refresh, never from memory).
- **UD_Middle_French-PROFITEROLE** — CONFLICTING: `LICENSE.txt` CC BY-SA 4.0 vs
  README CC BY-NC-SA 4.0. Conservative → **nc**, pending clarification.
- **UD_Ottoman_Turkish-BOUN** and **UD_Ottoman_Turkish-DUDU** — CC BY-SA 4.0 →
  **attribution**.
- **UD_Ancient_Greek-PTNK** — CC BY-SA 4.0 → **attribution**.
- **UD_Ancient_Hebrew-PTNK** — the repo `LICENSE.txt` reads BY-SA, but the
  underlying ETCBC (BHSA) annotations the treebank is built on are CC BY-NC 4.0;
  the NC of the source annotations CONTROLS → **nc** (explicit override).
- **UD_Akkadian-RIAO** — CC BY-SA 3.0 (older version, still ShareAlike) →
  **attribution**. **UD_Akkadian-PISANDUB** — CC BY-SA 4.0 → **attribution**.
- **UD_Coptic-Bohairic** — CC BY 4.0 (plain Attribution) → **attribution**.
- **UD_Egyptian-PC** — CC BY-SA 4.0 → **attribution**.

Every P43-1 entry carries an EXPLICIT `license_class` (both the nc and the
attribution cases) — a small departure from the legacy bare-nc idiom, because
these are real per-treebank grants worth recording verbatim; the nc entries'
documents therefore carry `license_override = "nc"` (redundant with, never
looser than, the source class).

### Romance-pack trim note (P45-1, 2026-07-25)

The three Romance-pack fixtures are each the plain **first 50 complete sentence
blocks** of their upstream `*-ud-test.conllu`, retrieved from `master`. All
comment lines inside the head are kept verbatim. Notable per-treebank shapes:

- **`latin-llct` (lat)** — Late Latin Charter Treebank (LLCT2): Tuscan
  charters AD 774–897, documentary non-standard Latin. Each block carries a
  `# reference = document_id='…'-span='…'` comment (the ChLA charter/sentence
  citation) the parser ignores. The head opens on an imperial dating clause
  (`Karolus` — Charlemagne — lemmatized to the classicizing `Carolus`; the
  non-standard surface spellings are the corpus's point and stay verbatim).
  2 MWT range lines file-wide, NONE inside the head; no empty nodes.
- **`latin-udante` (lat)** — Dante's literary Medieval Latin; the whole test
  split is *De vulgari eloquentia* (sent_ids `DVE-…`), with
  `# citation_hierarchy` comments per block. 7 MWT range lines inside the
  head (first: `2-3 quare` → `qua` + `re`, sent `DVE-19` — the ITTB
  `essetque` machinery on a third Latin treebank); no empty nodes.
- **`romanian-nonstandard` (ro)** — the Alba Iulia New Testament (1648)
  opens the test split (one `# newdoc id = New Testament 1648 Alba Iulia
  Gospel-1-900` inside the head). QUIRKS kept verbatim: the file's very
  first line is a **bare no-`=` comment** `# ro_nonstandard-ud-test` (the
  TueCL shape), and blocks carry `# citation-part=…` comments (no spaces
  around `=`) — both ride through ignored (only `sent_id`/`text`/`source`
  are interpreted). No MWT/empty-node lines in the head. The register is
  Old/pre-modern Romanian under UD's one modern `ro` tag — the
  RNC-under-orv/IcePaHC-under-`is` diachronic honesty (recorded on the
  adapter's TREEBANKS entry).

### Romance-pack licenses (P45-1, read verbatim 2026-07-25)

- **UD_Latin-LLCT** — **CC BY-SA 4.0**. `LICENSE.txt`, quoted verbatim:
  > The treebank is licensed under the Creative Commons License Attribution-ShareAlike 4.0 International.
  >
  > The complete license text is available at:
  > http://creativecommons.org/licenses/by-sa/4.0/legalcode

  and `README.md` machine-readable metadata: `License: CC BY-SA 4.0`.
  Consistent → license class `attribution` via the P10-4 per-document
  `license_override`.
- **UD_Latin-UDante** — **CONFLICTING GRANTS, the PROFITEROLE fork shape**:
  `LICENSE.txt` carries the same verbatim BY-SA 4.0 grant as LLCT (byte-for-
  byte the "Attribution-ShareAlike 4.0 International" text above), **but**
  the README says NonCommercial TWICE — prose: "The treebank is licensed
  under the terms of [CC BY-NC-SA 3.0](http://creativecommons.org/licenses/by-nc-sa/3.0/)",
  and machine-readable metadata: `License: CC BY-NC-SA 3.0`. A substantive
  attribution-vs-NC fork, not a version slip. Conservative ruling: the
  NonCommercial reading controls (treating BY-SA data as NC can never
  over-share; the reverse could) → **nc** (explicit override), pending
  upstream clarification — re-read at the next fixture refresh, never from
  memory. (The Kyoto LICENSE.txt-is-authoritative precedent does NOT apply:
  there the README side was LESS restrictive (`PD`), so LICENSE.txt was
  itself the conservative reading.)
- **UD_Romanian-Nonstandard** — **CC BY-SA 4.0**. `LICENSE.txt` is verbatim
  the same BY-SA 4.0 grant as LLCT's, and `README.md` machine-readable
  metadata agrees: `License: CC BY-SA 4.0`. Consistent → license class
  `attribution` via the P10-4 per-document `license_override`.

### Latin-ITTB multiword-token (MWT) rule

The plan called for the first 50 blocks **plus** every sentence block anywhere in
the file containing a multiword-token range line (ID like `20-21`), appended after
and deduped against the head. The full `la_ittb-ud-test.conllu` (2101 blocks)
contains exactly **2 MWT sentences** (blocks 0 and 15 — the enclitic `essetque` →
`14-15`), and **both fall within the head 50**. So **0 MWT sentences were
appended** and the file is the plain first-50 head. It is still named
`…-head50+mwt.conllu` per the plan; the `+mwt` variant is preserved for the
adapter test even though no extra append was needed.

## Licenses (recorded exactly, inconsistencies verbatim)

- **UD_Gothic-PROIEL** and **UD_Ancient_Greek-PROIEL** — `LICENSE.txt` in each
  repo has an internal inconsistency, quoted verbatim:
  > This work is licensed under the Creative Commons Attribution-NonCommercial-
  > ShareAlike **3.0 Generic** License. To view a copy of this license, visit
  > http://creativecommons.org/licenses/by-nc-sa/**4.0**/
  i.e. the prose says **CC BY-NC-SA 3.0 Generic** but the link points to the
  **4.0** deed. Treat as a NonCommercial-ShareAlike license (license_class `nc`).
- **UD_Sanskrit-Vedic** — CC BY-SA 4.0
  (`LICENSE.txt`: "Attribution-ShareAlike 4.0 International",
  http://creativecommons.org/licenses/by-sa/4.0/legalcode).
- **UD_Latin-ITTB** — CC BY-NC-SA 3.0 (`LICENSE.txt`: "distributed under the same
  license as the original ITTB, which is CreativeCommons BY-NC-SA 3.0",
  http://creativecommons.org/licenses/by-nc-sa/3.0/). license_class `nc`.
- **UD_Old_East_Slavic-Birchbark** — **CC BY-SA 4.0** (verified 2026-07-09, the
  P10-2 license gate). `LICENSE.txt`, quoted verbatim:
  > The treebank is licensed under the Creative Commons License
  > Attribution-ShareAlike 4.0 International.
  > The complete license text is available at:
  > http://creativecommons.org/licenses/by-sa/4.0/legalcode

  and `README.md` machine-readable metadata: `License: CC BY-SA 4.0`. → license
  class `attribution` (MCP-surface-safe). Consistent, no 3.0-vs-4.0 discrepancy.
- **UD_Old_East_Slavic-RNC** — **CC BY-SA 4.0** (verified 2026-07-09). Its
  `LICENSE.txt` is byte-identical to Birchbark's (same verbatim
  "Attribution-ShareAlike 4.0 International" / by-sa/4.0 link) and `README.md`
  metadata likewise records `License: CC BY-SA 4.0`. → license class
  `attribution`.
- **UD_Old_East_Slavic-Ruthenian** — **CC BY-SA 4.0** (verified 2026-07-11, the
  P13-1b license gate). `LICENSE.txt`, quoted verbatim:
  > The treebank is licensed under the Creative Commons License Attribution-ShareAlike 4.0 International.
  >
  > The complete license text is available at:
  > http://creativecommons.org/licenses/by-sa/4.0/legalcode

  and `README.md` machine-readable metadata: `License: CC BY-SA 4.0`. → license
  class `attribution` (MCP-surface-safe). Consistent, no 3.0-vs-4.0 discrepancy.
  (Note: the GitHub repo license field reads `NOASSERTION`; the authoritative
  grant is the in-repo LICENSE.txt + README metadata, exactly as at P10-2 for
  Birchbark/RNC.)

- **UD_Old_Irish-DipSGG** — **CC BY-NC-SA 4.0** (verified 2026-07-17, the P25-2
  license gate). Its `LICENSE.txt` is, verbatim and in its entirety:
  > CC BY-NC-SA 4.0

  and `README.md` machine-readable metadata agrees: `License: CC BY-NC-SA 4.0`.
  → NonCommercial-ShareAlike: **no override** — the treebank rides the `ud`
  source's `nc` class unchanged (the PROIEL/ITTB class).
- **UD_Hittite-HitTB** — **CC BY-SA 4.0** (verified 2026-07-19, the P31-0
  license gate). `LICENSE.txt`, quoted verbatim and in its entirety:
  > The treebank is licensed under the Creative Commons License Attribution-ShareAlike 4.0 International.
  >
  > The complete license text is available at:
  > http://creativecommons.org/licenses/by-sa/4.0/legalcode

  and `README.md` machine-readable metadata: `License: CC BY-SA 4.0`. → license
  class `attribution` via the P10-4 per-document `license_override` (the
  birchbark/RNC/DipWBG mechanics exactly); the `ud` source class stays `nc`.
- **UD_Ancient_Greek-Perseus** and **UD_Latin-Perseus** — **CC BY-NC-SA 2.5
  Generic** (verified 2026-07-19, the P31-6 license gate). Each repo's
  `LICENSE.txt` opens, quoted verbatim (identical in both):
  > This work is licensed under the Creative Commons Attribution-NonCommercial-
  > ShareAlike 2.5 Generic License. To view a copy of this license, visit
  >
  > http://creativecommons.org/licenses/by-nc-sa/2.5/

  and each `README.md` machine-readable metadata block agrees:
  `License: CC BY-NC-SA 2.5`. Consistent (unlike the PROIEL 3.0-vs-4.0
  discrepancy), just an old license version. → NonCommercial-ShareAlike:
  **no override** — both treebanks ride the `ud` source's `nc` class
  unchanged (the PROIEL/ITTB/DipSGG posture, NOT the P10-4 mechanics).
- **UD_Old_Irish-DipWBG** — **CC BY-SA 4.0** (verified 2026-07-17, the P25-2
  license gate). `LICENSE.txt`, quoted verbatim:
  > The treebank is licensed under the Creative Commons License Attribution-ShareAlike 4.0 International.
  >
  > The complete license text is available at:
  > http://creativecommons.org/licenses/by-sa/4.0/legalcode

  and `README.md` machine-readable metadata: `License: CC BY-SA 4.0`. → license
  class `attribution` via the P10-4 per-document `license_override` (the
  birchbark/RNC mechanics exactly).
- **UD_Classical_Chinese-Kyoto** — **CC BY-SA 4.0 by LICENSE.txt, with a
  RECORDED UPSTREAM DISCREPANCY** (verified 2026-07-19, the P32-0 license
  gate). `LICENSE.txt`, quoted verbatim and in its entirety:
  > The treebank is licensed under the Creative Commons License Attribution-ShareAlike 4.0 International.
  >
  > The complete license text is available at:
  > http://creativecommons.org/licenses/by-sa/4.0/legalcode

  **but** the `README.md` machine-readable metadata says `License: PD` — the
  two grants CONTRADICT each other (unlike every other treebank here except
  the PROIEL 3.0-vs-4.0 version slip, this is a substantive PD-vs-BY-SA
  fork). Ruling: **LICENSE.txt is authoritative** — the Ruthenian precedent
  (the in-repo license file governs over secondary metadata; GitHub's
  license field there read `NOASSERTION` and we followed LICENSE.txt), and
  BY-SA is also the conservative reading (treating PD-claimed data as BY-SA
  can never over-share; the reverse could). → license class `attribution`
  via the P10-4 per-document `license_override`; the `ud` source class
  stays `nc`. If upstream ever reconciles the two, re-read at that fixture
  refresh — never from memory.
- **UD_Classical_Chinese-TueCL** — **CC BY-SA 4.0** (verified 2026-07-19, the
  P32-0 license gate). `LICENSE.txt` is byte-identical to Kyoto's (same
  verbatim "Attribution-ShareAlike 4.0 International" / by-sa/4.0 link) and
  `README.md` machine-readable metadata AGREES: `License: CC BY-SA 4.0` —
  consistent, no discrepancy. → license class `attribution` via the same
  P10-4 per-document `license_override`.
- **UD_Icelandic-IcePaHC** — **CC BY-SA 4.0** (verified 2026-07-22, the P40-g
  license gate). `LICENSE.txt`, quoted verbatim and in its entirety:
  > The treebank is licensed under the Creative Commons License Attribution-ShareAlike 4.0 International.
  >
  > The complete license text is available at:
  > http://creativecommons.org/licenses/by-sa/4.0/legalcode

  and `README.md` machine-readable metadata: `License: CC BY-SA 4.0`. Consistent.
  → license class `attribution` via the P10-4 per-document `license_override`
  (the birchbark/RNC/DipWBG/Hittite mechanics exactly); the `ud` source class
  stays `nc`.

All three OES licenses were confirmed BEFORE the fixtures were committed (packet
gate: had any said anything other than CC BY-SA 4.0 the treebank would have been
dropped); likewise both Old Irish licenses at P25-2, both Perseus licenses
at P31-6 and both Classical Chinese licenses at P32-0 (the Kyoto PD-vs-BY-SA
discrepancy recorded above, LICENSE.txt ruling). The `ud` manifest still
declares the most-restrictive class present — `nc` (PROIEL/ITTB/DipSGG/Perseus)
— so the BY-SA-only treebanks are never over-shared.

## Structure notes (for the CoNLL-U parser + UD adapter, P3-3)

- Line-based TSV, 10 columns: `ID FORM LEMMA UPOS XPOS FEATS HEAD DEPREL DEPS MISC`.
- One **sentence = one passage**; blocks separated by a single blank line.
- Comment lines begin `#`; `# sent_id = …` gives the stable id used to mint
  `urn:nabu:ud:<treebank>:<sent_id>`, `# text = …` gives the surface text.
- **Multiword-token range lines** (`ID` like `14-15`) precede the individual
  member tokens (`14`, `15`) and carry no annotations — the parser must handle
  them per P3-3 (the Latin-ITTB fixture exercises this; `essetque` is the case).
- Empty-node ids (`n.1`) may appear in some treebanks; none are relied on here.
- `lemma`/`upos`/`feats` → passage annotations (JSON) per P3-3.

## italian-old (P77-3, retrieved 2026-08-13)

`italian-old/it_old-ud-test-head50.conllu` — first 50 sentence blocks of
`it_old-ud-test.conllu` from
github.com/UniversalDependencies/UD_Italian-Old (master; the full
Commedia, Petrocchi 1994 text via Pisa's DanteSearch, CIRCSE
conversion). Opens mid-Inferno (sent_id OldItalian_Dante_Inferno-1110,
"Non ci fare ire a Tizio né a Tifo…"); MISC carries Canto=/Verso= and
per-token UniqueTokenId. License: CC BY-SA 4.0 (LICENSE.txt + README
metadata agree, read 2026-08-13).

## tupinamba-tudet + guarani-oldtudet (P117-5, retrieved 2026-10-11)

The colonial Tupí-Guaraní pair of TuLaR (Tupían Language Resources;
Fabrício Ferraz Gerardi, Lorena Martín Rodríguez et al., Tübingen),
from `master` of each repo (clone HEADs b32173b5 and f508184c, both
2026-05-06). Both treebanks are test-split only.

- `tupinamba-tudet/tpn_tudet-ud-test-head50.conllu` — the first 50
  complete sentence blocks of `tpn_tudet-ud-test.conllu` (581 blocks,
  324,653 B upstream, sha256 `9357cf53…c692`; 103 MWT range lines
  file-wide, 2 inside the head, no empty nodes). The file opens with the
  treebank's `# document_authorship` / `# document_reference` lines (the
  sources: Araújo's Catecismo 1618, Anchieta's Teatro, Poemas and Arte,
  Figueira, Bettendorf, the Camarão letters 1645) attached to the first
  block; per-sentence `# text_eng` / `# text_por`. The forms are
  Gerardi's phonemic normalization (ʔ, ɨ, β), not the colonial spelling.
  Language `tpn`.
- `guarani-oldtudet/gn_oldtudet-ud-test.conllu` — the WHOLE upstream file
  (59 blocks, 19,384 B, sha256 `eb34d782…6345`; 5 MWT range lines, no
  empty nodes): Restivo's 1724 Arte (Montoya), Montoya's Tesoro (1639),
  Arte, Catecismo and Silex (1640); per-sentence `# text_eng` /
  `# text_spa`. Language `gn` as UD files it (glottolog oldp1258).

Licenses (read verbatim 2026-10-11): each LICENSE.txt — "The treebank is
licensed under the Creative Commons License Attribution-ShareAlike 4.0
International. The complete license text is available at:
http://creativecommons.org/licenses/by-sa/4.0/legalcode"; each README's
machine-readable metadata — "License: CC BY-SA 4.0", "Includes text:
yes" → the per-document attribution override.

## phrygian-kul (retrieved 2026-10-18)

UD_Phrygian-KUL (Oggi Peeters, KU Leuven; in UD since v2.15, README
changelog v2.18 2026-05-15), from `master` (HEAD b2deb613, 2026-05-06).
Test split only.

- `phrygian-kul/xpg_kul-ud-test-head50.conllu` — the first 50 complete
  sentence blocks of `xpg_kul-ud-test.conllu` (203 blocks, 1,927 word
  lines, 195,121 B upstream, sha256 `efdea547…092bc`; no MWT range lines
  and no empty nodes file-wide). Sentence ids are Trismegistos
  inscription ids plus a sentence number (`TM756906-1`), and every
  token's MISC carries `Ref=TM<inscription>-<sentence>-<token>`. The
  head opens with the Old Phrygian Midas City inscriptions (Latin
  transliteration with Leiden underdots and `[--]` lacunae; LEMMA
  sometimes cites the New Phrygian Greek-alphabet form, `edaes` →
  `αδδακετ`). Language `xpg`.

License (read verbatim 2026-10-18): LICENSE.txt — "The treebank is
licensed under the Creative Commons License Attribution-ShareAlike 4.0
International. The complete license text is available at:
http://creativecommons.org/licenses/by-sa/4.0/legalcode"; README
machine-readable metadata — "License: CC BY-SA 4.0", "Includes text:
yes" → the per-document attribution override.

## README metadata blocks (2026-10-19)

`egyptian-pc/README.md`, `old-east-slavic-birchbark/README.md`,
`ancient-greek-perseus/README.md`, `coptic-bohairic/README.md` and
`classical-chinese-kyoto/README.md` are each treebank README's
machine-readable metadata block ONLY — cut verbatim from the box's
`canonical/ud/<treebank>/README.md` clone, from the `=== Machine-readable
metadata` header (coptic-bohairic spells it `Machine readable`) to its
closing rule. The adapter reads their `Genre:` line (the treebank's UD
genre tags) onto every document of the treebank; treebanks without a
fixture README honestly claim no genre.

## old-georgian-glc + middle-armenian-armtdp (retrieved 2026-10-21)

Both from `master` (the repos' default branch), the v2.18 release state.

- `old-georgian-glc/oge_glc-ud-test-head20.conllu` — UD_Old_Georgian-GLC
  (Irina Lobzhanidze, Ilia State University; HEAD 5458da8e, 2026-05-06).
  The first 20 complete sentence blocks of `oge_glc-ud-test.conllu`
  (151 blocks, 6,884 word lines, 302 MWT range lines, no empty nodes;
  943,229 B upstream, sha256 `29a8e5c3…5fd73eb`) → 94,243 B. Head-20
  rather than the house head-50: the sentences are long (~6 KB per
  block with the per-token Translit= MISC), so 50 blocks would be
  ~310 KB. Sentence ids are bare `OGLC_nnnnn` (no source-text, date or
  place comment anywhere in the file); each block carries `# text`
  (Mkhedruli) and `# translit`. MWT ranges split the case postpositions
  (`საქმეთაგანნი` → `საქმეთა` + `განნი`). Language `oge`.
- `middle-armenian-armtdp/axm_armtdp-ud-test.conllu` — UD_Middle_Armenian-
  ArmTDP (Anna S. Danielyan, Marat M. Yavrumyan, Yerevan State
  University; HEAD f26c8d22, 2026-05-06). The WHOLE released test file
  (27 blocks, 1,093 word lines, 65 MWT range lines; 91,628 B, sha256
  `4eaefe59…bb936f39`) — two newdoc runs, `legal-00AA` (`# doc_title =
  Դատաստանագիրք`, a law code) and `medical-00AB` (`# doc_title =
  Քննութիւն բնութեան մարդոյ եւ նորին ցաւոց (Դուռն վասն օձից
  խայթելոյն նշանացն)`, a medical treatise's snakebite chapter; the
  README's own example truncates it). The `dev` branch already holds a
  410,264 B test file — the next release grows the treebank. Language
  `axm`.
- `old-georgian-glc/README.md`, `middle-armenian-armtdp/README.md` — the
  machine-readable metadata block only (the 2026-10-19 recipe below):
  Genre `fiction` (GLC) and `legal medical` (ArmTDP).

License (read verbatim 2026-10-21, both repos identical): LICENSE.txt —
"The treebank is licensed under the Creative Commons License
Attribution-ShareAlike 4.0 International. The complete license text is
available at: http://creativecommons.org/licenses/by-sa/4.0/legalcode";
README machine-readable metadata — "License: CC BY-SA 4.0", "Includes
text: yes" → the per-document attribution override.

## The UD v2.19 bundle (retrieved 2026-11-16)

Six treebanks, each an "Initial release in Universal Dependencies" at
v2.19 (released 2026-11-15). Cut from the **r2.19 tag** of each repo
(`raw.githubusercontent.com/UniversalDependencies/<repo>/r2.19/<file>`),
not master; block heads byte-verbatim (the house trim procedure above).
Each `<dir>/README.md` is the machine-readable metadata block only (the
2026-10-19 recipe). Counts are stats.xml at the tag, re-censused on the
file itself.

| Dir / file | Repo (tag commit) | Upstream | Fixture |
|---|---|---|---|
| `old-georgian-oglauro/oge_oglauro-ud-test-head20.conllu` | `UD_Old_Georgian-OGLauRo` (1706d607) | 652 blocks, 11,817 words, 403 MWT; 1,311,061 B, sha256 `6a2d3611…bb85e42` | first 20 blocks, 48,301 B |
| `old-georgian-midglauro/oge_midglauro-ud-test-head20.conllu` | `UD_Old_Georgian-MidGLauRo` (eb5921cf) | 422 blocks, 6,384 words, 441 MWT; 709,628 B, sha256 `2fa8e913…22f41a` | first 20 blocks, 27,263 B |
| `pali-palicanon/pi_palicanon-ud-test-head20.conllu` | `UD_Pali-PaliCanon` (35bba879) | 225 blocks, 2,051 words, 274 MWT; 178,301 B, sha256 `00a33fba…1adca9` | first 20 blocks, 17,683 B |
| `tangut-mica/txg_mica-ud-test-head20.conllu` | `UD_Tangut-MiCA` (6ce941f3) | 503 blocks, 13,868 words, no MWT; 1,434,953 B, sha256 `6a308567…7f22a` | first 20 blocks, 68,927 B |
| `old-occitan-cronoc/pro_cronoc-ud-test-head20.conllu` | `UD_Old_Occitan-CronOc` (879d1712) | test 452 blocks / 10,001 words / 90 MWT (train 1,229, dev 167; 1,848 total); test 547,713 B, sha256 `3403e8be…3cf` | first 20 test blocks, 23,582 B |
| `avestan-old/ae_old-ud-test.conllu` | `UD_Avestan-Old` (7d3d23c7) | 24 blocks, 317 words, no MWT; 35,452 B, sha256 `a13cd265…aafeaee` | WHOLE file |

- **OGLauRo** (Chia-Wei Lin, Diego Luinetti): the Book of Ezra in the
  Oshki Bible (TITUS text); LLM-drafted, manually corrected annotation
  (README). Opens `Ezra_1_1`; `# parallel_id` (bible/ezra-…) on 320
  blocks and one block (in the head-20) carrying `# gk_text`/`# arm_text`
  Septuagint/Armenian parallels — neither on the ConlluParser whitelist.
  Genre `bible`. Language `oge`.
- **MidGLauRo** (same team and workflow): Amirandarejaniani V (12th c.)
  and Rusudaniani III (17th c.), GNC text — Middle Georgian under UD's
  `oge` prefix. Opens `amirandarejaniani_5_1`. Genre `fiction`.
- **PaliCanon** (Lin, Singh, Khemarato Bhikkhu): DN 14 (Mahāpadānasutta),
  PD Mahāsaṅgīti edition, IAST, punctuation stripped; SuttaCentral
  segment ids + `# gretil_sent_id`. The README prose says "222
  sentences" — the file holds 225 (upstream's own lag). Genre
  `nonfiction`. UD `pi` → library `pli`.
- **MiCA** (Hua, Lin, Zheng, Ji, Zhang, Jiang, Zeldes): Lotus Sūtra
  ch. 25 and Avataṃsaka vol. 77 in Unicode Tangut; `# text_lzh` (the
  Chinese source line, not whitelisted) and `# text_en` (rides
  "translations") per block; MISC Gloss=/LTranslit=. Genre `nonfiction
  poetry`. Language `txg`.
- **CronOc** (Natasha Romanova, Rayan Ziane; CRISCO Caen): the
  late-13th-c. Old Languedocian Roman de Lagrasse, BL Add. 21218 via the
  COMETA transcription; MISC `wordform=` (and, outside the head-20,
  `original=` on 17 test-split tokens — the editors' manuscript
  corrections). Genre
  `fiction`. Language `pro`.
- **Avestan-Old** (Peter Dirix, KU Leuven): Gatha Yasna 28 from the
  Corpus Avesticum Berolinense; `# translation` per block (rides
  "translations"), `# org_sent_id`, MISC Gloss=. README prose says "18
  sentences" — the file holds 24. Genre `poetry`. UD `ae` → library `ave`.

Licenses (read verbatim at the r2.19 tag, 2026-11-16). All six
LICENSE.txt files are the identical BY-SA grant — "The treebank is
licensed under the Creative Commons License Attribution-ShareAlike 4.0
International. The complete license text is available at:
http://creativecommons.org/licenses/by-sa/4.0/legalcode". README
machine-readable metadata: "License: CC BY-SA 4.0" for MidGLauRo,
PaliCanon, MiCA, CronOc and Avestan-Old (consistent → attribution
override); **"License: CC BY-NC-SA 4.0" for OGLauRo** — a substantive
fork against its LICENSE.txt, ruled conservatively nc (the PROFITEROLE /
UDante shape). MiCA's README also notes third-party inputs (Xun Gong's
pronunciation/glossary work "subject to its own Limited Public Use
License"; the Lotus English from 500 Yojanas under CC BY) — inputs, not
the treebank's own grant.

r2.19 license sweep 2026-11-16: no drift — LICENSE.txt (full text) and
README `License:` metadata compared r2.18 vs r2.19 for all 36 previously
held treebanks, identical; the PROFITEROLE (Old and Middle French) and
UDante forks stand unchanged at r2.19.

## The v2.19 historical four (retrieved 2026-11-26)

Four more "Initial release in Universal Dependencies" treebanks of v2.19,
cut from the **r2.19 tag** like the bundle above (each repo's master is
the tag plus one `eval.log` commit — same data). Each `<dir>/README.md` is
the machine-readable metadata block only. Counts are stats.xml at the tag,
re-censused on the file (`# sent_id` lines). All test split only.

| Dir / file | Repo (tag commit) | Upstream | Fixture |
|---|---|---|---|
| `prakrit-dipi/pra_dipi-ud-test.conllu` | `UD_Prakrit-DIPI` (561f5f02) | 84 blocks, 972 words, 152 MWT; 94,323 B, sha256 `0c326551…a2addf0` | WHOLE file |
| `manchu-gdud/mnc_gdud-ud-test.conllu` | `UD_Manchu-GDUD` (10fc51d1) | 81 blocks, 446 words, no MWT; 31,453 B, sha256 `87d012e3…c6eedd7d9` | WHOLE file |
| `swedish-modern/sv_modern-ud-test-head20.conllu` | `UD_Swedish-Modern` (97816c1e) | 735 blocks, 16,436 words, 22 MWT; 842,553 B, sha256 `d728a6b2…2da7a385` | first 20 blocks, 24,501 B |
| `ukrainian-zhelekhivka/uk_zhelekhivka-ud-test-slices.conllu` | `UD_Ukrainian-Zhelekhivka` (59421982) | 348 blocks, 9,348 words, 74 MWT; 1,037,989 B, sha256 `ad95c623…c9c01a84` | first 5 blocks of each of the 3 newdoc runs (198/128/22), 15 blocks, 32,828 B |

- **DIPI** (Aryaman Arora, Adam Farris): the Ashokan rock edicts in their
  parallel dialect versions, sent_id = `<site>-<edict>-<sentence>` —
  girnar 43, shahbazgarhi 14, kalsi / mansehra / jaugada 8 each, dhauli
  3. `# orig` per block (the Leiden-bracketed reading, not whitelisted);
  MISC Gloss= and Orig=. The README: raw text from the Ashoka Project on
  Bibliotheca Polyglotta (Oslo), "licensed under GNU GPLv3 (which we
  respect in this treebank)". Upstream's delivery grains: the one conllu
  (taken) and `not-to-release/` — `get_text.py`, `map.html` and twelve
  annotation CSVs (`girnar-1.csv` …) the conllu is generated from: the
  same content at its build stage, no `.conllu`, never walked. Genre
  `nonfiction news`. Language `pra`.
- **GDUD** (Wenchao Li, Haitao Liu): grammar examples in Latin
  transliteration; every block has `# text[eng]` (not whitelisted), one
  block also `# text_en` (rides "translations"). Genre
  `grammar-examples`. Language `mnc`.
- **Swedish-Modern** (Språkbanken's Swedish Diachronic Treebank): only the
  Gospel of Mark of the 1526 New Testament (Mårtensson's 2026 edition) so
  far; one `# newdoc id = NT1526:MRK [Markus]`; no lemmas (`Lemmas: not
  available`); MISC Ref=MRK_<ch>.<v>. Genre `bible`. Language `sv`.
- **Zhelekhivka** (Maria Shvedova, Arsenii Lukashevskyi): three newspaper
  articles; each newdoc id ends in its year
  (`Vischovannja_pro_XX_vik_1892`,
  `Ivan_Rybchyn_Chym_e_Drahomanov_dla_ukrainskoi_molodizhi_1921`,
  `Stepan_Smal-Stockij_Omelan_Kaluzhnackij_1917`), repeated as `# doc_id`
  on every block; the first block of each run also carries UDPipe
  generator comments incl. `# udpipe_model_licence = CC BY-NC-SA` (the
  pre-annotation tool's model, a third-party input — the treebank's grant
  is BY-SA). Genre `news`. Language `uk`.

Licenses (read verbatim at the r2.19 tag, 2026-11-26): all four
LICENSE.txt files are the identical BY-SA grant — "The treebank is
licensed under the Creative Commons License Attribution-ShareAlike 4.0
International. The complete license text is available at:
http://creativecommons.org/licenses/by-sa/4.0/legalcode" — and all four
README metadata blocks say "License: CC BY-SA 4.0" → attribution
override.

## The v2.19 riders (retrieved 2026-12-12)

Five more historical treebanks of release 2.19 the earlier passes left
out, cut from the **r2.19 tag** (each repo's master is the tag plus
`eval.log` commits only — same data). Each `<dir>/README.md` is the
machine-readable metadata block only. Counts are stats.xml at the tag,
re-censused on the file (`# sent_id` lines).

| Dir / file | Repo (tag commit) | Upstream | Fixture |
|---|---|---|---|
| `umbrian-ikuvina/xum_ikuvina-ud-test-head20.conllu` | `UD_Umbrian-IKUVINA` (f9f1e644) | 202 blocks, 1,162 words, 85 MWT; 76,324 B, sha256 `77f0f1ce…1935e8b` | first 20 blocks, 7,291 B |
| `old-occitan-corag/pro_corag-ud-test-slices.conllu` | `UD_Old_Occitan-CorAG` (c69b0c55) | test 239 blocks / 10,196 words / 261 MWT (train 1,611, dev 145; 1,995 total); test 462,854 B, sha256 `c825f47c…ac39ca8c` | first 2 blocks of each of the 7 text runs (56/12/4/5/7/95/60), 14 blocks, 36,259 B |
| `old-french-altm/fro_altm-ud-test-head20.conllu` | `UD_Old_French-ALTM` (9c83b7c1) | 553 blocks, 15,285 words, 209 MWT; 1,064,080 B, sha256 `d628cf9e…9cb8dfaf` | first 20 blocks, 30,127 B |
| `middle-french-altm/frm_altm-ud-test-head20.conllu` | `UD_Middle_French-ALTM` (25f3e570) | 217 blocks, 7,084 words, 131 MWT; 585,637 B, sha256 `9e0a1b48…aa4397fe1` | first 20 blocks, 69,423 B |
| `sanskrit-ufal/sa_ufal-ud-test-head20.conllu` | `UD_Sanskrit-UFAL` (dfb6802f) | 230 blocks, 1,843 words, 259 MWT; 424,719 B, sha256 `8e956d19…74aa6f` | first 20 blocks, 46,451 B |

- **IKUVINA** (Mathieu Dehouck): the Iguvine Tables; the README status
  table marks Tablets I, III, IV and the Umbrian part of V annotated (II,
  VI, VII and V's Latin part not yet). sent_id `IKUVINA-<tablet>-<n>`;
  runs in the test file: I 119, V 14, III 69. Lemmas and features partial.
  No date or place stated. Genre `nonfiction`. Language `xum`.
- **CorAG** (Francioni, Romanova, Ziane, Calvet et al., CRISCO Caen):
  Gascon legal texts; each sent_id opens with the text's year (or range)
  and short name — `1214-1342_Deux`, `1251_Bagn`, `1260_Bagn`,
  `1270_Orthez`, `1278_Herr`, `1460_Bearn`, `1564_Stil` — the dating
  lane's source. The README's second split table (1,486 sentences) is
  stale against the files; stats.xml and the files agree on 1,995.
  `Lemmas: not available`; MISC `original=` carries corrections to the
  digitized original. Genre `legal`. Language `pro`.
- **ALTM** (Romanova, Ziane, Goux, Daoudi, Larrivée; Caen): two Norman
  legal texts — Old French `1314_Atir` (Atiremens et jugiés
  d'eschequiers, "dated 1314") and Middle French `1425_Style` (Coutume,
  style et usage au temps des Échiquiers de Normandie, "dated 1425");
  sentences wholly in Latin excluded upstream, Latin words inside French
  sentences carry MISC `Lang=la`. Genre `legal`. Languages `fro`, `frm`.
- **UFAL** (Dwivedi, Zeman, Biagetti): the Pañcatantra's preface and the
  opening of the Mitrabheda; `# translit` per block (rides "translit");
  `# ryder` (Ryder's English), `# text_fr`, `# orig`/`# ptext`/`# wtext`
  readings and wikisource link comments are not whitelisted. Upstream's
  delivery grains: the one test conllu (taken) and `not-to-release/` —
  `combined.conllu`, `parsed.conllu` (an automatic parse), `model.udpipe`
  and a stats.xml: outside the treebank dir's top level, never walked.
  Genre `fiction`. Language `sa` → `san`.

Licenses (read verbatim at the r2.19 tag, 2026-12-12): all five
LICENSE.txt files are the identical BY-SA grant — "The treebank is
licensed under the Creative Commons License Attribution-ShareAlike 4.0
International." — and all five README metadata blocks say "License: CC
BY-SA 4.0" → attribution override.

## UD_Latin-CIRCSE (retrieved 2026-12-13)

Cut from master, which is the **r2.19 tag** (5fff3a77) plus `eval.log`
commits only — same data. `latin-circse/README.md` is the
machine-readable metadata block only. Counts are stats.xml at the tag,
re-censused on the files (`# sent_id` lines).

| Dir / file | Repo (tag commit) | Upstream | Fixture |
|---|---|---|---|
| `latin-circse/la_circse-ud-test-slices.conllu` | `UD_Latin-CIRCSE` (5fff3a77) | test 893 blocks / 11,503 words / 316 MWT (train 918, dev 161; 1,972 sentences / 29,055 words in all); test 1,443,758 B, sha256 `f492948f…0f6a1cb` | first 3 blocks of each of the 5 text runs (HercF 249, Ag 186, TacGerma 119, Oedip 212, SenPhoen 127), 15 blocks, 53,029 B |

- **CIRCSE** (Iurescia, Gamba, Cecchini, Mambrini, Moretti, Passarotti,
  Ruffolo; CIRCSE, Università Cattolica, Milan): Seneca's Hercules
  furens, Agamemnon, Oedipus and Phoenissae and Tacitus' Germania. Each
  text "was received with tokenisation, and annotation with respect to
  lemmatisation, POS tagging, and morphological features from the Opera
  Latina corpus built by the LASLA laboratory" (README); the trees are
  CIRCSE's, by hand (the Phoenissae first parsed by a Stanza model, then
  revised by hand). Every split mixes all five texts; the sent_id names
  the text — `Latin_SenecaYounger_HercF_poetry-`, `…_Ag_poetry-`,
  `…_Oedip_poetry-` (CIRCSE's ids), `SenPhoen-P-17-`, `TacGerma-Q-01-`
  (LASLA's own sentence ids; three Germania ids carry `-bis`). The
  tragedies' sentences carry `# speaker` (1,673 blocks; token ranges
  where the speaker changes mid-sentence) and some `# interrupted TCU`;
  neither is whitelisted (no library axis; a newdoc-scoped carry would
  spill a speaker into the Germania). No date, place or newdoc comment.
  Genre `fiction poetry` (the Germania, prose ethnography, is not tagged
  apart). Language `la` → `lat`. Upstream's delivery grains: the three
  split conllu files (taken) beside stats.xml, README.md, LICENSE.txt and
  eval.log; CIRCSE's own working repository (github.com/CIRCSE/
  UD_Latin-CIRCSE) also serves per-text notes of deviations from LASLA
  under documentation/ — not fetched.

License (read verbatim at master = r2.19, 2026-12-13): LICENSE.txt "The
treebank is licensed under the Creative Commons License
Attribution-ShareAlike 4.0 International." and the README metadata says
"License: CC BY-SA 4.0" → attribution override.

## The Uralic treebanks of UD 2.19 (retrieved 2026-12-23)

Eighteen treebanks, each cut from the **r2.19 tag** (commit in the
table); every master is the tag plus `eval.log` commits only (TDT's also
touch README.txt prose) — same data. Each `<slug>/README.md` (or
`README.txt`, see below) is the machine-readable metadata block only.
Counts are stats.xml at the tag, re-censused on the files (`# sent_id`
lines). Every fixture is the first 20 complete sentence blocks of the
test split.

| Dir / file | Repo (tag commit) | Upstream | Fixture |
|---|---|---|---|
| `finnish-tdt/fi_tdt-ud-test-head20.conllu` | `UD_Finnish-TDT` (a4966aac) | dev/test/train; 15,136 sentences / 202,193 words in all; test 1,555 blocks, 1,727,677 B, sha256 `3317528f…` | first 20 blocks, 17,031 B |
| `finnish-ftb/fi_ftb-ud-test-head20.conllu` | `UD_Finnish-FTB` (0be5583c) | dev/test/train; 18,723 sentences / 159,625 words in all; test 1,867 blocks, 1,349,615 B, sha256 `34112ef2…` | first 20 blocks, 10,347 B |
| `finnish-ood/fi_ood-ud-test-head20.conllu` | `UD_Finnish-OOD` (cf6318d3) | test; 2,122 sentences / 19,383 words in all; test 2,122 blocks, 1,473,830 B, sha256 `cd844387…` | first 20 blocks, 9,614 B |
| `finnish-pud/fi_pud-ud-test-head20.conllu` | `UD_Finnish-PUD` (cdfb74a6) | test; 1,000 sentences / 15,813 words in all; test 1,000 blocks, 1,436,015 B, sha256 `303c3d03…` | first 20 blocks, 31,246 B |
| `estonian-edt/et_edt-ud-test-head20.conllu` | `UD_Estonian-EDT` (ab49ec57) | dev/test/train; 30,930 sentences / 437,788 words in all; test 3,207 blocks, 3,781,655 B, sha256 `855e2d05…` | first 20 blocks, 5,774 B |
| `estonian-ewt/et_ewt-ud-test-head20.conllu` | `UD_Estonian-EWT` (52ea8068) | dev/test/train; 7,190 sentences / 90,584 words in all; test 913 blocks, 956,673 B, sha256 `72d88bc6…` | first 20 blocks, 23,222 B |
| `hungarian-szeged/hu_szeged-ud-test-head20.conllu` | `UD_Hungarian-Szeged` (3a712753) | dev/test/train; 1,800 sentences / 42,032 words in all; test 449 blocks, 756,298 B, sha256 `9031ec98…` | first 20 blocks, 30,551 B |
| `north-sami-giella/sme_giella-ud-test-head20.conllu` | `UD_North_Sami-Giella` (225a5e66) | test/train; 3,122 sentences / 26,845 words in all; test 865 blocks, 684,282 B, sha256 `b276ad5d…` | first 20 blocks, 18,719 B |
| `skolt-sami-giellagas/sms_giellagas-ud-test-head20.conllu` | `UD_Skolt_Sami-Giellagas` (a61d7110) | test/train; 267 sentences / 3,114 words in all; test 247 blocks, 252,170 B, sha256 `4bff6f46…` | first 20 blocks, 22,637 B |
| `veps-vwt/vep_vwt-ud-test-head20.conllu` | `UD_Veps-VWT` (900e9db3) | test; 103 sentences / 1,303 words in all; test 103 blocks, 85,837 B, sha256 `82d5e7a1…` | first 20 blocks, 17,965 B |
| `karelian-kkpp/krl_kkpp-ud-test-head20.conllu` | `UD_Karelian-KKPP` (72298c6e) | test; 228 sentences / 3,094 words in all; test 228 blocks, 226,122 B, sha256 `df72612b…` | first 20 blocks, 23,591 B |
| `livvi-kkpp/olo_kkpp-ud-test-head20.conllu` | `UD_Livvi-KKPP` (90cc47de) | test/train; 125 sentences / 1,632 words in all; test 106 blocks, 106,733 B, sha256 `5b63123b…` | first 20 blocks, 19,498 B |
| `erzya-jr/myv_jr-ud-test-head20.conllu` | `UD_Erzya-JR` (4dd32959) | test/train; 2,152 sentences / 20,809 words in all; test 935 blocks, 1,211,944 B, sha256 `bfb777ba…` | first 20 blocks, 27,827 B |
| `moksha-jr/mdf_jr-ud-test-head20.conllu` | `UD_Moksha-JR` (879720ff) | test/train; 490 sentences / 4,579 words in all; test 468 blocks, 513,697 B, sha256 `25ec98c0…` | first 20 blocks, 18,582 B |
| `komi-zyrian-lattice/kpv_lattice-ud-test-head20.conllu` | `UD_Komi_Zyrian-Lattice` (3d213134) | test/train; 676 sentences / 8,220 words in all; test 656 blocks, 765,160 B, sha256 `a02359b6…` | first 20 blocks, 31,592 B |
| `komi-zyrian-ikdp/kpv_ikdp-ud-test-head20.conllu` | `UD_Komi_Zyrian-IKDP` (b56f4943) | test; 214 sentences / 2,309 words in all; test 214 blocks, 211,301 B, sha256 `a5c1a45e…` | first 20 blocks, 13,655 B |
| `komi-permyak-uh/koi_uh-ud-test-head20.conllu` | `UD_Komi_Permyak-UH` (3041f93f) | test/train; 140 sentences / 1,151 words in all; test 106 blocks, 96,301 B, sha256 `fb0bdf4f…` | first 20 blocks, 21,895 B |
| `nenets-tundra/yrk_tundra-ud-test-head20.conllu` | `UD_Nenets-Tundra` (e40e2e5e) | test; 170 sentences / 1,272 words in all; test 170 blocks, 278,566 B, sha256 `4eeaed90…` | first 20 blocks, 30,436 B |

In all: 84,588 sentences / 1,041,746 words over 35 split files.

- **README.txt.** UD_Finnish-TDT and UD_Finnish-PUD ship README.txt and
  no README.md (TDT's header spelled `--- Machine readable metadata ---`);
  the adapter reads the Genre line from README.txt only when README.md is
  absent, so the fixtures keep the .txt name.
- **What rides.** `# text_en` (PUD every block; Erzya, Moksha, Komi,
  Skolt, Nenets in part) and `# text_eng` → "translations"; Nenets's
  `# translit` (Latin transliteration of the Cyrillic transcription) →
  "translit"; Nenets's `# doc_title` (MapTask_001 …) → "title"; EDT's,
  EWT's, OOD's and PUD's `# newdoc id` → "newdoc_id".
- **What does not ride (declared).** `# text_fi`, `# text_ru`,
  `# text_kpv`, `# text_koi`, `# text_mdf`, `# text_sms`, `# text_olo`
  (translations and parallel renderings into other languages — Erzya,
  Moksha, Komi, Skolt, Livvi), `# text_orig` (Erzya 89, Komi 48, Moksha
  30: an older orthography or a phonetic transcription of the sentence),
  `# gloss_en`/`# gloss_ru`, `# source`, `# story_id`, Nenets's
  `# text_ru`, `# p_text`/`# text_p`, `# sound_url`, `# media`,
  `# language_variety`, OOD's tweet-header comment lines. The parser's
  whitelists are shared by every CoNLL-U source; widening them is its own
  change.
- **Dates in sent_ids, not read.** Erzya
  (`AnoshkinV_ValskenjGudok_1936:0`), Moksha (`…_Moksha-1972-No2-…`),
  Komi Lattice (`kpv_1-7_Vyl_tujod_1939_09_10_0001.001`, and a README
  table of sources with years, 1927–2005), IKDP (`kpv_izva19591100-…`,
  recordings) and EDT (`aja_ee199920_…`, newspaper issues) carry years
  in their own ids; each id scheme is different and the training splits
  also hold 2018 annotation examples (`…_brat_2018:1`), so no dating rule
  is minted here — see `config/postures/ud.yml`.
- **Upstream's grains.** Per repo: the split conllu files (taken), beside
  stats.xml, README, LICENSE.txt, CONTRIBUTING.md and eval.log, and in
  ten repos a `not-to-release/` folder (not walked:
  only the treebank dir's top-level `*.conllu` is). Not taken: the Old
  Permic treebank (data only on an unreleased dev branch) and Mansi CoWS
  (README only, no data).

Licences (read verbatim at r2.19, 2026-12-23):

- **TDT** — LICENSE.txt: "All parts of the Turku Dependency Treebank are
  distributed under the Creative Commons Attribution-ShareAlike 4.0
  International license"; README.txt metadata "License: CC BY-SA 4.0" →
  attribution.
- **FTB** — LICENSE.txt: LGPLv3+ or, "Alternatively, at your option, …
  under the Creative Commons Attribution 4.0 International (CC BY 4.0)
  license"; README "License: CC BY 4.0" → attribution.
- **EDT** — LICENSE.txt: "Creative Commons Attribution-NonCommercial-
  ShareAlike 3.0 Generic License"; README "License: CC BY-NC-SA 4.0" —
  conflicting versions, non-commercial both → nc (LICENSE.txt's string).
- **EWT** — LICENSE.txt: "The treebank is licensed under the Creative
  Commons License Attribution-ShareAlike 4.0 International."; README
  "License: CC BY-NC-SA 4.0" — the PROFITEROLE fork shape →
  conservative nc.
- **Szeged** — LICENSE.txt "Creative Commons BY-NC-SA 3.0"; README agrees
  → nc.
- **The other thirteen** (OOD, PUD, North Saami, Skolt Saami, Veps,
  Karelian, Livvi, Erzya, Moksha, the three Komi, Nenets) — LICENSE.txt
  "The treebank is licensed under the Creative Commons License
  Attribution-ShareAlike 4.0 International." and README "License: CC
  BY-SA 4.0" → attribution.

## UD_Japanese-Modern (retrieved 2026-12-24)

The repository has no r2.19 tag: its last data change is the **r2.4
tag** (4d5a16e7, 2019), which r2.5–r2.11 also name; master (7e24bea3)
is that tree plus `eval.log` commits only — same data. Counts are
stats.xml, re-censused on the file (`# sent_id` lines, word lines).

| Dir / file | Upstream | Fixture |
|---|---|---|
| `japanese-modern/ja_modern-ud-test-slices.conllu` | test only; 822 sentences / 14,494 words (every word lemma-bearing); 2,163,988 B, sha256 `f3b12e01…` | the first three blocks of each of the six articles (`1-o_yo-1..3` … `6-o_yo-1..3`), 18 blocks, 31,055 B |
| `japanese-modern/README.txt` | README.txt (no README.md) | the machine-readable metadata block only |

- **What it is.** Six articles of the Meiroku zasshi (1874–1875) from
  NINJAL's Corpus of Historical Japanese, Meiji/Taishō Series I
  (magazines): Nishi Amane's essay on writing Japanese in the Roman
  alphabet (No. 1), Mori Arinori on religion, Tsuda Mamichi on torture
  (No. 10, "明治七年六月刊行"), Sakatani Shiroshi on the elected
  assembly, Sugi Kōji on trade, Nishimura Shigeki on the three forms of
  government. The sent_id names the article (`3-o_yo-2`); no newdoc, no
  date or place comment.
- **Annotation.** BCCWJ-DepPara converted to UD: Lemmas, UPOS and
  Relations "converted from manual", XPOS (UniDic POS) "manual native";
  MISC carries the bunsetsu and long-unit-word labels.
- **Licence.** LICENSE.txt "Creative Commons Attribution-NonCommercial-
  NoDerivs 3.0 Unported"; README.txt metadata "License: CC BY-NC-ND
  3.0" — consistent → `nc`, held verbatim.
