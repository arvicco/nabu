# nabu-lects fixtures (P57-3 — the consume seam)

**Verbatim, whole-file copies** of the two data files nabu-lects ships
(github.com/arvicco/nabu-lects), not trimmed samples — both files are
already small (340 + 40 lines) and the module's read seam
(`Nabu::Lects`) needs the full anchor/stage/variety/ortho graph and the
full codemap to be exercised honestly (a trimmed slice would hide
referential-integrity gaps the drift guard exists to catch).

- **Retrieved 2027-01-02 (thirty-second cut)** — the Karaim ladder and
  varieties: stage kdr:mid Middle Karaim [1648, 1917] and varieties
  kdr/east, kdr/nw, kdr/sw (the Uppsala Middle Turkic database's labels),
  which the middle-turkic-karaim-variety rule targets; codemap.yml
  unchanged. 562 anchors, 309 stages, 80 varieties, 429 codemap rows
  (commit 516db85). Copied verbatim from canonical/nabu-lects (`main`).
  `lects.yml` 735,031 B, sha256
  `84fc9c4be094bee0125a6c2c2baf07ca3da9176c0bd69717e827374f98685aa8`;
  `codemap.yml` 29,901 B, sha256
  `b34c3860a9cd8212d3260ad371c43bf6c1596ca1ed7e9e86c1defb19182e8d47`.
- **Retrieved 2027-01-01 (thirty-first cut)** — the scripts table's
  cher row (the Cherokee syllabary, ISO 15924 Cher), which the byte
  check mirrors as `\p{Cherokee}`; codemap.yml unchanged. 562 anchors,
  308 stages, 77 varieties, 429 codemap rows (commit e2c0547, the merge
  of the cher mint). Copied verbatim from the upstream file at that
  commit. `lects.yml` 731,146 B, sha256
  `707f3c57c2a42135fa8b374b9496f59875f7b059316e4847d73155437d1664cf`;
  `codemap.yml` 29,901 B, sha256
  `b34c3860a9cd8212d3260ad371c43bf6c1596ca1ed7e9e86c1defb19182e8d47`.
- **Retrieved 2026-12-28 (thirtieth cut)** — the third 2026-12-28 entry:
  Classical Telugu becomes the register variety te/cls (it was the banded
  stage te:cls, which overlapped both te:old and te:mid); new stages
  heb:sec Second Temple Hebrew [-539, 135] and xno:law Law French
  [1485, 1733], the xno band widened to [1066, 1733]; codemap.yml
  unchanged. 562 anchors, 308 stages, 77 varieties, 429 codemap rows
  (commit 053bd10). Copied verbatim from canonical/nabu-lects (`main`).
  `lects.yml` 730,405 B, sha256
  `53714afdf57ee67ea089520c5751ed7824fb99c014c7982d1f4cb37f5fd02e1d`;
  `codemap.yml` 29,901 B, sha256
  `b34c3860a9cd8212d3260ad371c43bf6c1596ca1ed7e9e86c1defb19182e8d47`.
- **Retrieved 2026-12-28 (twenty-ninth cut)** — the second 2026-12-28
  entry: the codemap row ukr → uk (the 639-2/3 spelling of the two-letter
  Ukrainian anchor, for Ukrainian translations held under ukr); lects.yml
  unchanged. 562 anchors, 307 stages, 76 varieties, 429 codemap rows
  (commit d436b3c). Copied verbatim from canonical/nabu-lects (`main`).
  `lects.yml` 723,175 B, sha256
  `c6a995de051d0e084e6e3a7503ca79f212ca81905866d629c7e65882ea414774`;
  `codemap.yml` 29,901 B, sha256
  `b34c3860a9cd8212d3260ad371c43bf6c1596ca1ed7e9e86c1defb19182e8d47`.
- **Retrieved 2026-12-28 (twenty-eighth cut)** — the 2026-12-28 entry:
  thirty reconstruction stages (seven on existing anchors, twenty-two with
  new family anchors, Rukai), settled re-parentings in Dravidian, Turkic,
  Iranian and Malayic, the Jain variety of Māhārāṣṭrī with its Latin-script
  codemap row, bands on the Old, Middle and New Hittite stages, notes on
  the Egyptian ladder; 562 anchors, 307 stages, 76 varieties, 428 codemap
  rows (commit e2c480b).
- **Retrieved 2026-12-27 (twenty-seventh cut)** — the 2026-12-27 entry:
  myz Classical Mandaic completed (glottocode, band, note); the new
  anchor mid Neo-Mandaic under it; pro Old Occitan and oc Occitan gain
  their glottocodes and notes (oc a band from 1500). 538 → 539 anchors,
  277 stages, 75 varieties, 390 codemap rows (codemap unchanged).
  Copied verbatim from canonical/nabu-lects (commit `bfbdf8f66524`,
  `main`). `lects.yml` 676,043 B, sha256
  `d485dd350e9c0627f7298a48684834608766f28c9a45843d068ba1b4e742a09d`;
  `codemap.yml` 28,099 B, sha256
  `83dc4b9e188f7c4da5c9d4e443fc76485d75514f503b77c4e2f0197115329bcc`.
- **Retrieved 2026-12-26 (twenty-sixth cut)** — the second 2026-12-26
  entry: mxi Mozarabic under roa; xld Lydian under ine-ana; cel-gau
  Gaulish under cel, with xtg and xcg re-parented onto it; sem-can
  Canaanite (phn, hbo, obm re-parented onto it) and sem-amm Ammonite
  under it; sem-osa Old South Arabian (xsa, inm re-parented onto it);
  xzh Zhang-Zhung under tbq; the Phrygian stages xpg:old, xpg:mid and
  xpg:neo; san re-parented from iir:pro onto inc:pro; codemap row
  sem-srb → sem-osa. 531 → 538 anchors, 274 → 277 stages, 75
  varieties, 389 → 390 codemap rows. Copied verbatim from
  canonical/nabu-lects (commit `cd2b84900a64`, `main`). `lects.yml`
  667,965 B, sha256
  `eade83ec93b1f8069e391ed6ff3db3271ab2c3f3347801b7a9a49f6132bb427e`;
  `codemap.yml` 28,099 B, sha256
  `83dc4b9e188f7c4da5c9d4e443fc76485d75514f503b77c4e2f0197115329bcc`.
- **Retrieved 2026-12-26 (twenty-fifth cut)** — the 2026-12-26 entry:
  proto stages grk:pro, tai:pro, tup-gua:pro, kca:pro; new families with
  their pro stages ine-toc (xto, txb re-parented), sit-bdi (otb
  re-parented), sit-nas, poz-mly (omy, ms re-parented), bnt-sab (sw
  re-parented), omq-mxt, xnd with ath, nai-mus; iro with iro:pro and
  chr; gmy re-parented onto grk; pt:mid and pt:cls; arc:late; mnw with
  mnw:mid; or with or:old and or:mid; phi and tl with tl:old and
  tl:cls; dv:old; codemap rows for the thirteen -pro codes, mkh-mmn,
  inc-oor, inc-mor, tl-old, tl-cls, dv-old, ory, ori and tgl. 516 → 531
  anchors, 252 → 274 stages, 75 varieties, 367 → 389 codemap rows.
  Copied verbatim from canonical/nabu-lects (commit `f28ec0ce988f`,
  `main`). `lects.yml` 654,472 B, sha256
  `d8c676e30a2d0e0c558b3608c4f65e0fe5b12fe9550a98ba132b42e2a6fa20b2`;
  `codemap.yml` 27,725 B, sha256
  `7c2f2828b5237f57044424615fe72a9e420cf00d61f74790b08cf383a9418ce8`.
- **Retrieved 2026-12-25 (twenty-fourth cut)** — the second 2026-12-25
  entry, whole ladders for newly held colonial American, Punic, Libyan,
  Venetian and Burmese texts: qwe with qwe:pro, qwc Classical Quechua,
  quz Cusco Quechua; quc, cak and yua with their colonial stages;
  xpu:cla and xpu:neo; ber with ber:pro and nxm Numidian; vec with
  vec:old; obr banded to 1555, my:mid and my:mod; gug, yrl with
  yrl:lga, the variety tpn/lgp; codemap rows qwe-pro, ber-pro, vec-old,
  tpw-lga, tpw-lgp. 505 → 516 anchors, 241 → 252 stages, 74 → 75
  varieties, 362 → 367 codemap rows. Copied verbatim from
  canonical/nabu-lects (commit `8c3ddcbeea97`, `main`). `lects.yml`
  624,732 B, sha256
  `cf73cd103e93f4aa35262a81cb02506e2d518bbafd2dfa965d4473f63428e0aa`;
  `codemap.yml` 26,574 B, sha256
  `545f3355d0c3bdc4ca7c739c996fb435092e829a7195e9ab65711490713b945b`.
- **Retrieved 2026-12-25 (twenty-third cut)** — the 2026-12-25 entry:
  zho/kanbun (Literary Chinese as written in Japan), chu/cze (the Czech
  recension of Church Slavonic), the Old Khmer stages okz:pre and
  okz:ang, pgd Gāndhārī under the Prakrit collective, gmh/bair and
  de/bair (Bavarian under Middle High German and Early New High German),
  codemap rows ota-Syrc → ota~syrc and tr-Syrc → tr~syrc, the Old/Middle
  French seam moved from 1400 to 1330, and the Iranian anchors
  re-parented onto ira:pro. 504 → 505 anchors, 239 → 241 stages, 70 → 74
  varieties, 360 → 362 codemap rows. Copied verbatim from
  canonical/nabu-lects (commit `4c29a2803902`, `main`). `lects.yml`
  587,895 B, sha256
  `38c7e684117c6c51ec88408857139d3af4dd6546264f6335608e0bcb4d21106d`;
  `codemap.yml` 25,856 B, sha256
  `0dc83cc85ff02b6c42976b4a5868a8d20980fd7b247c6a01e6e04b45b21f1ade`.
- **Retrieved 2026-12-24 (twenty-second cut)** — the 2026-12-24 entry,
  held codes without nodes: kw:late Late Cornish; tr Turkish (parent
  ota); pox Polabian, zlw-pom Pomeranian with csb Kashubian and zlw-slv
  Slovincian; kpy Koryak; the Nivkh varieties niv/amur, niv/sakh and
  niv/schm; the stages afa:pro, sem:pro, aav:pro, alg:pro, awd:pro and
  sai-bor:pro; aql Algic and alg Algonquian; wba Warao; the northern
  Peru families and isolates; tsz re-read as the whole Purépecha
  language; codemap rows tur → tr, se → sme, pua → tsz, de-ear →
  de:early and the proto-code aliases. 453 → 504 anchors, 232 → 239
  stages, 67 → 70 varieties, 349 → 360 codemap rows. Copied verbatim
  from canonical/nabu-lects (commit `0be2e2893dfa`, `main`).
  `lects.yml` 566,749 B, sha256
  `8299c985a9c2e748e78e8e2e361e096e4d6524dc9daf94b422da441019355699`;
  `codemap.yml` 25,192 B, sha256
  `c0d776a6afc131eb169e68d7a7a7a57b09862a1ae25291df6b34b0942a6f2155`.
- **Retrieved 2026-12-23 (twenty-first cut)** — the 2026-12-23 Baltic
  German entry: the variety de/balt under German (Baltendeutsch, the
  German of Estland, Livland and Kurland; composes with the stages, so a
  print of 1650–1900 reads de:new/balt) and the codemap row
  de-bal → de/balt (Wiktionary's etymology-only code). The library side:
  the Latvian National Library's German newspapers of Riga and Libau take
  de/balt by override, staged by each issue's year. 66 → 67 varieties,
  348 → 349 codemap rows. Copied verbatim from canonical/nabu-lects
  (commit `5e0a69f5a6b3`, `main`). `lects.yml` 517,593 B, sha256
  `96af0e509f64ab85b34fcae3724892a934b0dadb1189ffe4eec82d4eb8018967`;
  `codemap.yml` 24,087 B, sha256
  `5f96b11352d51fc566807b0f8e4764eb9b72cbb2d8631d5a85924e4a038eafbd`.
- **Retrieved 2026-12-23 (twentieth cut)** — the three 2026-12-23
  entries: the isolates and small families (Yeniseian, Yukaghir, Nivkh,
  Ainu, Chukchi, Burushaski, Kusunda, Haida and others), the Ryukyuan,
  Khitan and Jurchen nodes, Old and Classical Manchu, ghc Classical
  Gaelic between mga and ga/gd, nwx Middle Newar between nwc (narrowed
  to [1100, 1500]) and new, hr:old and hr/kaj, the Pazand variety
  pal/pazand, bnt:pro; the Uralic family at branch grain (Finnic, Sámi,
  Mordvin, Mari, Permic, Ob-Ugric and Samoyedic nodes) with the Finnish,
  Estonian, Hungarian and Old Permic stages; and the missing ladder rungs
  (egy:arc, cop:old, ban:old, te:mid, sga:arch, mr:mid, ca:old, os:old,
  zho:lhan, ota:mid, ota:new) with Nobiin under Old Nubian. The library
  side: the EEBO Gaelic books take ghc and the CAB Pazand blocks
  pal/pazand by override, and the DACON texts are placed on the Newar
  ladder by century. 381 → 453 anchors, 207 → 232 stages, 51 → 66
  varieties, 320 → 348 codemap rows. Copied verbatim from
  canonical/nabu-lects (commit `ceca17ac42ee`, `main`). `lects.yml`
  512,460 B, sha256
  `3480e601bdb597641d8ef1aac67f3ce68989ca09ccb3cc7eaf4577b9d02de66d`;
  `codemap.yml` 23,947 B, sha256
  `c29c0dd37be84aea14b0c4ffcd21898dfd14cc08042ff4633b83b51ca777062c`.
- **Retrieved 2026-12-23 (nineteenth cut)** — the 2026-12-20 entry
  (tir Tigrinya and tig Tigre under sem; codemap zsm → ms, ti → tir)
  and the 2026-12-21 entry: the Hittite stages hit:old, hit:mid and
  hit:neo, Old Aramaic arc:old (band to -700), the Manichaean Middle
  Persian variety pal/man, Old Serbian sr:old, Malay's Glottocode
  corrected to stan1306; codemap oht → hit:old, htx → hit:mid,
  nei → hit:neo, oar → arc:old, xmn → pal/man, omn → lab. The library
  side: the Manichaean Reader's pal and the Law French books' roa take
  the new nodes by override, and the Old Serbian charters' posture
  names sr:old. 379 → 381 anchors, 202 → 207 stages, 50 → 51
  varieties, 312 → 320 codemap rows. Copied verbatim from
  canonical/nabu-lects (commit `3dfbf979c07b`, `main`). `lects.yml`
  sha256 `e01c428a8c76c9bb5475e452a5cb54fcb9b932d2414d1b006461019b66238fc6`;
  `codemap.yml` sha256
  `78d50cb9b64749ac4cec7cf4484029d451c0f7f6880ce28b6b0d101103e1af5f`.
- **Retrieved 2026-12-20 (eighteenth cut)** — the 2026-12-18 entry:
  the Palaeohispanic languages (xib Iberian, txr Tartessian, xce
  Celtiberian, xls Lusitanian), xaq Aquitanian under the new family euq
  Vasconic with euq:pro, Burmese (my) under the new Lolo-Burmese nodes
  tbq-lob (with tbq-lob:pro) and tbq-brm, and a wave of code aliases —
  the 639-2/B spellings per, mao, may, tib, chi, bur, the 639-1 bo,
  mya → my, swh → sw — plus five script rows (jav-Java, lat-Grek,
  mal-Latn, sin-Latn, fra-Latn). With these aliases the code map now
  carries every hand-listed ISO pair the reader-side alias table used to
  bridge, so that bridge is empty. The latinnow postures target the
  Palaeohispanic anchors. 370 → 379 anchors, 200 → 202 stages,
  50 varieties, 296 → 312 codemap rows. Copied verbatim from
  canonical/nabu-lects (commit `d0ed64cd96f7`, `main`). `lects.yml`
  382,425 B, sha256
  `ffb8b54e77cb1674fbcde0313465b1fef7132d34bce528597518bf89b4061c3d`;
  `codemap.yml` 20,421 B, sha256
  `66f0b07594c0cb2ca89c3808e9c66fbac4d1ce27ae1217b5eaac1c51d2eba958`.
- **Retrieved 2026-12-13 (seventeenth cut)** — the 2026-12-12 entry
  for a wave of Wiktionary-derived dictionaries: Uto-Aztecan (the family
  azc with azc:pro, the Nahuan family azc-nah with azc-nah:pro, nci
  Classical Nahuatl), Brythonic (the family cel-bry with cel-bry:pro;
  owl, oco and obt re-wired onto it), Slovak (sk with the stage sk:old)
  and the Sanskrit register san/bhs Buddhist Hybrid Sanskrit, with
  twenty codemap rows (zlw-osk, zle-ort, cel-bry-pro, urj-fin-pro,
  smi-pro, sa-bhs among them). The postures of the Wiktionary shelves
  and of bhsd target them. 365 → 370 anchors, 196 → 200 stages,
  49 → 50 varieties, 276 → 296 codemap rows. Copied verbatim from
  canonical/nabu-lects (commit `1378d94e067b`, `main`). `lects.yml`
  369,040 B, sha256
  `b1279558705101f9200d5afa6c255c7da7cfa2727e03d54ee9ae3a774cbca303`;
  `codemap.yml` 18,518 B, sha256
  `eae73c1b02491acb0d76c450966e52c730ff761dafd8baf5aca2960b1e20a820`.
- **Retrieved 2026-12-12 (sixteenth cut)** — four registry entries:
  the Nordic wave (fao Faroese, no:mid, sv:late), the two Norwegian
  written standards (nb with nb:dano and nb:riks, nn with nn:land;
  codemap nob, nno, da-no), the first Mayan nodes and Manx (the family
  myn with its myn:pro stage, emy, myn-chl, kek; gv with codemap
  glv → gv) and the birchbark pair (the orv/novg Old Novgorodian
  dialect variety, krl Karelian). The kaufman-pmed varieties map and
  the birchbark place rule in `config/lect_facet_rules.yml` target
  them. 356 → 365 anchors, 190 → 196 stages, 48 → 49 varieties,
  271 → 276 codemap rows. Copied verbatim from canonical/nabu-lects
  (commit `d8ce80e3084e`, `main`). `lects.yml` 357,656 B, sha256
  `b970688f92712a1bcff491211f2e257dc951ef060da2d96536ba959f3047012c`;
  `codemap.yml` 16,849 B, sha256
  `84693735f3ff4f4677c81ecf0e28f173d99e0a94b1aae344f9a2fb03e0688be6`.
- **Retrieved 2026-11-30 (fifteenth cut)** — the Coptic dialect
  package: four dialect varieties under cop — fay (Fayyumic), akh
  (Akhmimic), lyc (Lycopolitan), oxy (Mesokemic) — with their codemap
  rows. The Coptic dialect rules in `config/lect_facet_rules.yml`
  target them. 356 anchors and 190 stages unchanged, 44 → 48
  varieties, 265 → 271 codemap rows. Copied verbatim from
  canonical/nabu-lects (commit `0cbb21786d3c`, `main`). `lects.yml`
  339,169 B, sha256
  `17302c832b4106e6846043680de13345c7194cde45d1cbc7b6d54d15fe273c72`;
  `codemap.yml` 16,562 B, sha256
  `8cfb85402b6180499f90d08c95eba7360e4b393e5c38f26eb7ba7aac776bdbe2`.
- **Retrieved 2026-11-30 (fourteenth cut)** — the oldest Germanic
  package: the goh:late stage (Late Old High German, 950–1070) and the
  six Old High German dialect varieties (alem, bair, ofrk, rhfrk,
  srhfrk, mfrk); the Old English Helsinki periods ang:o1–o4 and the
  Old English dialect varieties; notes on goh, ang, osx and odt. The
  rea and ycoe rules in `config/lect_facet_rules.yml` target them.
  356 anchors unchanged, 185 → 190 stages, 33 → 44 varieties;
  codemap.yml unchanged from the thirteenth cut. Copied verbatim from
  canonical/nabu-lects (commit `126566cc8c4f`, `main`). `lects.yml`
  329,582 B, sha256
  `3cff6e63105a34b6266c7891e29a46eefea247cb3323fd16961c1aef04196f3f`;
  `codemap.yml` 16,173 B, sha256
  `4e3b9e03f014bb5c5ff041fe8bf4c92f1c8179e30cbe12af78b92ab81354ed59`.
- **Retrieved 2026-11-28 (thirteenth cut)** — the Turkic package: the
  trk-kip (Kipchak) branch with trk-kcu (Cuman–Kipchak) under it, the
  qwm (Cuman, band 1245–1700) and kdr (Karaim) anchors, zkh
  (Khwarezmian Turkic) under xqa with chg re-parented under zkh, and
  the ota:old (Old Anatolian Turkish, 1200–1500) stage with its
  trk-oat → ota:old codemap row. 351 → 356 anchors, 184 → 185 stages,
  264 → 265 codemap rows. Copied verbatim from canonical/nabu-lects
  (commit `5250770919c0`, `main`). `lects.yml` 310,676 B, sha256
  `19b5a08cb454f996c82be8fc45211964564c7c272d6d83fd89f4cf7afca456ae`;
  `codemap.yml` 16,173 B, sha256
  `4e3b9e03f014bb5c5ff041fe8bf4c92f1c8179e30cbe12af78b92ab81354ed59`.
- **Retrieved 2026-11-27 (twelfth cut)** — the Middle English stages
  (enm:m1–m4, the Helsinki periods), the Ashokan Prakrit stage
  (pra:aso), Early Modern Swedish (sv:early) and the Zhelekhivka
  orthography on uk; the treebank overrides in
  `config/lect_overrides.yml` target the last three. Copied verbatim
  from canonical/nabu-lects (commit `2adee5213aa4`, `main`).
  `lects.yml` 298,534 B, sha256
  `ab8db595cca18d06b2037a62a5472bf83afc764d49d3078678e45a9a0202ee27`;
  `codemap.yml` 16,014 B, sha256
  `18125c8c7f559797a7170ea2fee4e5bc8d0e1907c5d6476c9c23b27717cace27`.
- **Retrieved 2026-11-22 (eleventh cut)** — the roro (Rongorongo,
  ISO 15924 Roro 620, unencoded in Unicode) scripts-table row, minted
  for the artifact-script field of the CEIPP rongorongo corpus (held as
  Barthel numeric transliteration). Anchors, stages, varieties and
  codemap.yml unchanged from the tenth cut. Copied verbatim from
  canonical/nabu-lects (commit `e71a1a5`, synced 2026-11-21).
  `lects.yml` 289,034 B, sha256
  `c276c67546d53d1fcbdcd7ec7e5e0fe2ee10b27e65048a824eaccbeb9240f7c6`;
  `codemap.yml` 16,014 B, sha256
  `18125c8c7f559797a7170ea2fee4e5bc8d0e1907c5d6476c9c23b27717cace27`.
- **Retrieved 2026-11-17 (tenth cut)** — the Hebrew-wave registry
  package (nabu-lects PR #50, merged 2026-11-17): the jrb (Judeo-Arabic,
  parent ara — Blau/Hary notes) and smp (Samaritan Hebrew, parent hbo,
  glottocode sama1313 — Ben-Hayyim/Tal–Florentin/Schorch notes) anchors,
  349 → 351. codemap.yml unchanged from the ninth cut. Copied verbatim
  from canonical/nabu-lects (commit `2ac4410`, synced 2026-11-17).
  `lects.yml` 288,177 B, sha256
  `9cb06c0bb7f0732c5b7fa5b0aab9c56a5b7d3ddd931ff5626804400d79f9f8d3`;
  `codemap.yml` 16,014 B, sha256
  `18125c8c7f559797a7170ea2fee4e5bc8d0e1907c5d6476c9c23b27717cace27`.
- **Retrieved 2026-11-16 (ninth cut)** — the jv~java row repair
  (nabu-lects PR #49, merged 2026-11-14): the jav-Java → jv~java
  universal codemap row removed after the surface byte guard showed
  the held jv-wikisource text 100% Latin-script (the row violated
  the surface-honest rule; the per-collection truth moved to Nabu's
  config/lect_overrides.yml instead). lects.yml unchanged from the
  eighth cut. Copied verbatim from canonical/nabu-lects (commit
  `d805f12`, synced 2026-11-16). `lects.yml` 286,121 B, sha256
  `1ef7f8ea3e51977562eda1b902c4a513e4459b424efd3a34f435ec28f991231d`;
  `codemap.yml` 16,014 B, sha256
  `18125c8c7f559797a7170ea2fee4e5bc8d0e1907c5d6476c9c23b27717cace27`.
- **Retrieved 2026-11-13 (eighth cut)** — the big registry sitting
  (nabu-lects PR #48, merged this day): the ancient epigraphic
  anchors (xrr, cms, xmr, xcr, xlc), amh, hu with anc/old, ota, the
  historical Romance/Germanic/Iranian set (xno, pcd, nrf, dlm, srd,
  frk, nrn, xco), sio + sio:pro, map:pro/poz:pro, the nine
  Micronesian/Oceanic daughters, the dum re-band to [1050, 1500],
  the 639-1 mirror wave and the script-suffix rows — plus the
  seventh cut's nl:early (PR #47, same day). Copied verbatim from
  canonical/nabu-lects (synced 2026-11-13). `lects.yml` 286,121 B,
  sha256
  `1ef7f8ea3e51977562eda1b902c4a513e4459b424efd3a34f435ec28f991231d`;
  `codemap.yml` 16,077 B, sha256
  `c33a2c3b6853f6538c454baf4a203fcf3b74a80195be5a67e343bd6a7b48bbbc`.
- **Retrieved 2026-11-12 (sixth cut)** — the Albanian package (the sqj
  Albanoid family with sqj-pro, the sq anchor with its sq:old stage, the
  sqi/alb → sq codemap rows) that the titus-old-albanian lect row targets,
  with the Latin and Persian (lat stage notes, fa:cls widened, la-cla /
  la-eme) and Sámi packages and the MARC aliases merged since the fifth
  cut. Copied verbatim from canonical/nabu-lects (synced 2026-11-12).
  `lects.yml` 263,428 B, sha256
  `fec69f4325cbc56e2b8089216cf2c834d27c7b6480e1969977463d2b7bb256ca`;
  `codemap.yml` 14,001 B, sha256
  `ec51174ba1e6909ed8ab5f3ee0994081986820aa1887cba9f5225464807d38b7`.
- Previously retrieved 2026-11-05 (fifth cut) — the New Persian staging
  (fa:early / fa:cls), Middle Georgian (ka:mid), the pt, lad, sco
  (with sco:old), gd and xeb anchors, en:late, fr:cls, de:new, sv:run,
  and the codemap rows for the held catalog's unrouted spellings and
  script surfaces (jpn-Latn among them). Copied verbatim from
  canonical/nabu-lects (commit `a6547ea`, `main`, 2026-11-04).
  `lects.yml` 248,456 B, sha256
  `7307b88d9423b8c0a943f8a79971f7afc14215f3e42e4b609f3893bc9ec10095`;
  `codemap.yml` 13,216 B, sha256
  `2e134f2afdd9b9579b02f81401d0a212d8bea70cfd781748abe0af0ab004c35c`.
- Previously retrieved 2026-11-02 (fourth cut) — the Pacific,
  Vietnamese–Tai, Mongolic, Tangut and Yiddish package plus the
  Romanian package: the Malayo-Polynesian spine (pqe > poz-oce >
  poz-pcc > poz-pol > poz-pnp > poz-pep, poz-mic) with twelve Pacific
  leaves (mi, haw, ty, rar, rap, sm, to, fj, rtm, kos, pon, ch); vi
  with vi:old / vi:mid under the new mkh-vie Vietic family; za and
  tyz; cmg and xwo under xng; txg; yi with yi:old / yi:mid / yi:mod
  and the yi/west / yi/east varieties; ro with ro:old; the hani, mong
  and tang script rows; and the matching codemap aliases (mri/smo/ton/
  tah/fij/cha, vie, zha, mkh-mvi, yid/ydd/yih, ron/rum, the new proto
  codes). Copied verbatim from canonical/nabu-lects (commit `631a0b8`,
  `main`). `lects.yml` 237,128 B, sha256
  `7afa347ae432917bdb34dc951369095cdecfaba3b3b73e1a9c5c7c5c687b7e60`;
  `codemap.yml` 11,113 B, sha256
  `11553878ec4626bfb1126709c807369287ee6d9d7f72658cc2bfc69d22b8fbe0`.
- Previously retrieved 2026-10-30 (third cut) — the Italic minor-languages
  package: eleven anchors (xfa Faliscan, xve Venetic, spx South
  Picene, pgn Paelignian, umc Marrucinian, ims Marsian, xvs
  Vestinian, xvo Volscian, xhr Hernican, and the local-use qps
  Pre-Samnite / qcp Capenate for upstream tags unassigned in ISO
  639-3); no codemap rows (the ISO anchors resolve by identity).
  Copied verbatim from canonical/nabu-lects (commit `47b4193`,
  `main`). `lects.yml` 206,002 B, sha256
  `2aae4dbdb2d4ef58e170bc5366283d63cb404fd457604d1c091fee93035bbcb3`;
  `codemap.yml` 10,059 B, unchanged by the mint, sha256
  `747472d66bd881629b54d61b629a5867399ec682338b2a303bedd678beef8356`.

- **Retrieved 2026-10-27 (second cut)** — the South Asia / Greek-dialect
  package: the ta:old and ta:mid (Old / Middle Tamil), te:old (Old
  Telugu) and mr:old (Old Marathi) stages; the pmh (Maharastri
  Prakrit) and psu (Sauraseni Prakrit) anchors; the grc att / ion /
  dor / aeo dialect varieties; the ca (Catalan) anchor; the sinh
  (Sinhala) row in the global scripts table; the ofs philology
  backfill; and +11 codemap rows (oty → ta:old, ta-mid → ta:mid,
  omr → mr:old, pra-mah → pmh, pra-sau → psu, pra-ard → pka,
  grc-att / grc-ion / grc-dor / grc-aeo → the grc varieties,
  cat → ca). Copied verbatim from canonical/nabu-lects (commit
  `be79260a4bd9`, `main`). `lects.yml` 193,229 B, sha256
  `bb44785480f63ffdf9ebf4780273199fff41ba610bf6745fc42add922e54aed2`;
  `codemap.yml` 10,059 B, sha256
  `747472d66bd881629b54d61b629a5867399ec682338b2a303bedd678beef8356`.
- Previously retrieved 2026-10-27 — the Iron Age Hebrew package (the obm
  Moabite anchor, parent sem, with its Garr 1985 dialect-geography
  note, and the hbo:epi Epigraphic Hebrew stage, band [-1000, -586],
  Gogel 1998), copied verbatim from canonical/nabu-lects (commit
  `4efe41b800ba`, `main`). `lects.yml` 176,356 B, sha256
  `7b96c52eed90ac43a74451fe77920d88d5617c1e6c4826c092e1ff71d18c2071`;
  `codemap.yml` unchanged from the previous cut.
- Previously retrieved 2026-10-22 — the Linear A package (the parentless `lab`
  anchor under the no-classification discipline, plus the lina / linb /
  cprt rows in the global scripts table), copied verbatim from
  canonical/nabu-lects (commit `9aec64ea1db4`, `main`); the same tree
  carries the 2026-10-22 registry-merge package (the +8 epigraphy/SEA
  anchors, Jyotsnikā-era stage rows and +11 codemap aliases) whose
  re-cut rode the previous phase. `lects.yml` 174,737 B, sha256
  `e3d039ffaae5e2275cc125c9abaec81b2abf54e7800f1d8e3788be0d33e6da1d`;
  `codemap.yml` unchanged from the previous cut.
- Previously retrieved 2026-10-21 — the chu:ncs (New Church Slavonic) stage
  and the Korean ladder (oko/okm, kor → ko codemap row), copied
  verbatim from canonical/nabu-lects (commit `b3d53b871f71`, `main`).
  `lects.yml` 143,939 B, sha256
  `c78c0930a0577f6af52ab26e183ec4c4b0ad99e5b5510c4aa65996c77a38377d`;
  `codemap.yml` 8,411 B, sha256
  `791cbe16ba9b4b9dd2e8a27e897a059425a3e9ce5f5c6c212d3306fde4ee1fbd`.
- Previously retrieved 2026-10-18 — the epigraphic-belt refresh (xpg, ecy,
  xna + saf/his/dad/tay varieties, xsa, inm, the grc/cyp variety —
  the merged mint, copied verbatim from canonical/nabu-lects).
- Previously retrieved 2026-10-11 — the Slavic-package refresh (the zlw /
  zlw-lch / zls families with chu, sl and bul re-wired onto zls; the
  pl and cs anchors with their old/mid stages, whose cs:old override
  target the drift guard now validates; sr, hr, mk; the chu recension
  varieties), from the box's `canonical/nabu-lects` (commit
  `25ff8313eecf`, the repo's `main`).
  - `lects.yml` — the lect registry (anchors, stages, varieties,
    orthographies, the global scripts table, parent edges, Glottocode
    crosswalks). Full file, 98,155 B, sha256
    `9e3d163b61d220ac3b6390be1dc365df46c52cbfb9fb3f1ba5a5f97d8b270dad`.
  - `codemap.yml` — universal code → lect defaults (identity is the
    default rule; only non-identity mappings are listed). Full file,
    7,055 B, sha256
    `34cedb9126390892e7825858ac2d67fc900081e6da3b427dbe1405c9d1b09950`.
- **License:** CC BY 4.0 (repo `LICENSE`, verbatim: "This work — the
  lect registry (lects.yml), the code mapping (codemap.yml), the
  documentation, and the validation tooling in this repository — is
  licensed under the Creative Commons Attribution 4.0 International
  License").
- `lect_overrides.yml` — NOT an upstream file: a fixture mirror of
  Nabu's own `config/lect_overrides.yml` FROZEN at the P57-3 seed
  state (derom + rundata, the two D-ruled overrides). Tests point
  here, never at the live config file, so live curation rows (D57-f
  and later) cannot silently change test outcomes; likewise no test
  may construct a query with the `:auto` lects default (the P57-4
  hermeticity lesson — suite results must not depend on whether this
  box has canonical/nabu-lects synced).

## What the files are

`lects.yml`'s `anchors:` map keys each anchor code (ISO 639 or an
established Wiktionary code) to `{name, kind (family|absent),
glottocode, band, band_note, parent, note, stages:, varieties:,
orthos:}`; each stage/variety/ortho carries its own `name` plus
type-specific fields (`ord`, `mode: reconstructed`, `band`, `wikt`,
`iso`, `note`; orthos a `script:` scope). A top-level `scripts:` map
(P60-0) is the GLOBAL script table for the `~` axis — lowercased ISO
15924 keys, rows `{name, iso15924}`; the axis claims the script of
the text AS HELD, never the artifact's. `codemap.yml`'s `map:` lists ONLY non-identity code →
lect-id defaults — any code absent from the map resolves to itself as
a bare anchor (the identity default rule).

Both files are read straight by `Nabu::Lects.load` (test/lects_test.rb)
and pinned as the module's registry row by
`Nabu::Adapters::NabuLects` (test/adapters/nabu_lects_test.rb). The
drift guard (test/lects_drift_test.rb) validates every codemap key and
every `config/lect_overrides.yml` override target against this exact
graph — refresh the two files together, or the guard will (correctly)
flag a stale mismatch.

## Refresh recipe

Copy `lects.yml` and `codemap.yml` verbatim from a clean checkout of
the upstream repo's `main`; update the retrieval date, commit and
sha256s above. If the identifier grammar or referential shape changed
upstream (pre-1.0 instability window — see the repo's own README),
re-check `lib/nabu/lects.rb`'s `ID_PATTERN` and the drift guard against
`bin/validate`'s rules before trusting a refreshed copy.
