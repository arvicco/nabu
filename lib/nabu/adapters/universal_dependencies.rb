# frozen_string_literal: true

require_relative "../crosswalks/kyoto_kanripo_crosswalk"

module Nabu
  module Adapters
    # The Universal Dependencies adapter (architecture §3, packet P3-3): a thin
    # composition of the ConlluParser family with UD's git-repo-per-treebank
    # layout. Scope is the ancient-language treebanks Nabu cares about, plus
    # the modern Uralic treebanks (the parsed layer of the Uralic desk); each
    # is a separate UD GitHub repo cloned under <workdir>/<treebank-slug>/.
    #
    # == One DocumentRef per .conllu file
    #
    # A UD repo ships train/dev/test splits as separate *.conllu files. Each file
    # is its own document (urn:nabu:ud:<treebank>:<file-stem>) — the splits are
    # editorially meaningful and a sentence's stable identity is its sent_id
    # within its file, so collapsing splits would risk sent_id collisions. This
    # urn minting is FROZEN once merged (packet contract).
    #
    # == fetch across several repos
    #
    # Unlike Perseus (one repo), UD is N repos. fetch clones/pulls each treebank
    # into its own subdir (reusing the Perseus git pattern) and returns a single
    # Nabu::FetchReport. The report's +sha+ is the LAST treebank's HEAD (an
    # arbitrary-but-deterministic pin — the treebanks version independently, so
    # no single sha describes the whole set); +notes+ carries the full per-repo
    # "<slug>=<sha>" summary, which is the honest record of what is on disk.
    #
    # == License
    #
    # Varies per treebank (the fixture README records the verbatim, sometimes
    # self-contradictory, LICENSE files): PROIEL is CC BY-NC-SA, Sanskrit-Vedic
    # CC BY-SA, Latin-ITTB CC BY-NC-SA, all three Old East Slavic treebanks
    # (Birchbark, RNC, Ruthenian) CC BY-SA 4.0, Old Irish DipSGG CC BY-NC-SA
    # 4.0 and DipWBG CC BY-SA 4.0 (P25-2), both Perseus treebanks CC BY-NC-SA
    # 2.5 Generic (P31-6), both Classical Chinese treebanks CC BY-SA 4.0 by
    # LICENSE.txt (P32-0 — Kyoto's README metadata says PD, a recorded
    # discrepancy; LICENSE.txt authoritative) and Icelandic IcePaHC CC BY-SA
    # 4.0 (P40-1 — a diachronic 12th–21st c. corpus under UD's one modern `is`
    # tag, the RNC-under-orv precedent). The manifest declares the most
    # restrictive class present (nc) so query/export filters never over-share.
    class UniversalDependencies < Nabu::Adapter
      # The ancient-language treebanks in scope. key = subdir slug used on disk
      # and in the urn; value = its upstream repo and ISO 639-3 language tag.
      TREEBANKS = {
        "gothic-proiel" => {
          repo: "https://github.com/UniversalDependencies/UD_Gothic-PROIEL",
          language: "got"
        },
        "greek-proiel" => {
          repo: "https://github.com/UniversalDependencies/UD_Ancient_Greek-PROIEL",
          language: "grc"
        },
        "sanskrit-vedic" => {
          repo: "https://github.com/UniversalDependencies/UD_Sanskrit-Vedic",
          language: "san"
        },
        "latin-ittb" => {
          repo: "https://github.com/UniversalDependencies/UD_Latin-ITTB",
          language: "lat"
        },
        # P10-2 (Slavic expansion, survey pick #1): two genuinely-new Old East
        # Slavic treebanks — vernacular birchbark letters (1025–1500) and the
        # Middle-Russian RNC sample (1300–1700). Both CC BY-SA 4.0 (license
        # verified in each repo's README/LICENSE.txt; see the fixture README),
        # language code orv for both (RNC's Middle Russian is filed under orv in
        # UD). Their annotation is a conversion of the native RNC scheme, NOT a
        # re-export of PROIEL/TOROT — so unlike UD_Church_Slavonic-PROIEL and
        # UD_Old_East_Slavic-TOROT (deliberately EXCLUDED here — see the dedup
        # guard in the adapter test) they do not double-load the OCS canon Nabu
        # already ingests natively.
        #
        # P10-4: both are CC BY-SA 4.0 (attribution), unlike the PROIEL-derived
        # treebanks above (nc). They carry a per-treebank license_override so
        # documents.license_override labels them attribution downstream, while
        # the SOURCE class stays nc (the most-restrictive present). The four
        # legacy entries omit :license/:license_class → override NULL → they
        # inherit the source class. Any :license_class set here must be a valid
        # class (Model::Validation::LICENSE_CLASSES) — Document validates it.
        "old-east-slavic-birchbark" => {
          repo: "https://github.com/UniversalDependencies/UD_Old_East_Slavic-Birchbark",
          language: "orv", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        "old-east-slavic-rnc" => {
          repo: "https://github.com/UniversalDependencies/UD_Old_East_Slavic-RNC",
          language: "orv", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # P13-1b (Survey-II pick #1): the THIRD East Slavic branch — Ruthenian
        # "prosta mova" (Old Belarusian/Old Ukrainian) chancery/legal prose,
        # ca. 1380–1650 (Polotsk letters, Lithuanian Metrica, Lokhvitsa town-hall
        # book). Genuinely new: zero text overlap with Birchbark (Novgorod
        # letters), RNC (Muscovite Middle Russian) or TOROT/PROIEL (OCS canon).
        # UD language code orv (treebank id orv_ruthenian; the per-doc `# lang =
        # orv-be` is a finer BCP-47 regional subtag, not the treebank tag). Same
        # CC BY-SA 4.0 → attribution override as birchbark/rnc (LICENSE.txt +
        # README metadata verbatim, verified 2026-07-11 at fixture time).
        # P107-6: the CC0 Old Turkic seed treebank — 20 sentences /
        # 158 tokens in Old Turkic script, test split only.
        "old-turkish-tonqq" => {
          repo: "https://github.com/UniversalDependencies/UD_Old_Turkish-Tonqq",
          language: "otk"
        },
        "old-east-slavic-ruthenian" => {
          repo: "https://github.com/UniversalDependencies/UD_Old_East_Slavic-Ruthenian",
          language: "orv", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # P25-2 (Celtic axis): the two diplomatic Old Irish glosses
        # treebanks (Adrian Doyle's conversions of Bernhard Bauer's St Gall
        # data / the wurzburg.ie Würzburg glosses), both test-set only.
        # Language sga for both — the glosses code-mix Latin inside Irish
        # (the README's own framing: "only those glosses which contain some
        # Irish text"), the same one-tag-per-treebank honesty as RNC's
        # Middle Russian under orv. NOTE the same St Gall glosses arrive at
        # a different grain via CorPH (P25-0, morphology) — two honest
        # witnesses, NO dedup wanted (the MW-beside-kaikki precedent; these
        # are UD dependency conversions, not a re-export of CorPH).
        #
        # DipSGG's license is verbatim "CC BY-NC-SA 4.0" (its LICENSE.txt is
        # exactly that line; README metadata agrees) → it rides the SOURCE's
        # nc class unchanged, no override key. DipWBG is verbatim
        # "CC BY-SA 4.0" (README metadata; LICENSE.txt "Attribution-
        # ShareAlike 4.0 International") → the P10-4 per-document
        # attribution override, the birchbark/RNC mechanics.
        #
        # == DipSGG's unreleased layer (not-to-release/)
        #
        # Beside the released test set (64 dependency-annotated glosses) the
        # repo carries not-to-release/incomplete.conllu: 3,406 further
        # glosses (sent_ids disjoint from the release — together the
        # collection's 3,470), 21,358 tokens, lemma/UPOS/FEATS but EVERY
        # HEAD/DEPREL `_` (censused 2026-10-14; the folder's other file,
        # check_release.py, is a renumbering tool). GRANT: the maintainer,
        # Adrian Doyle, by email, 2026-10-14 — use of the not-to-release
        # content with "all the same freedoms and permissions as that of the
        # main release" (CC BY-NC-SA 4.0 → the source's nc class, no
        # override); it is unreleased only because unproofed and without
        # dependency relations yet. The caveats stated with the grant:
        #   (a) the treebanks use a discrete word-separation method
        #       (aclanthology.org/2025.cltw-1.1.pdf) not fully
        #       interoperable with CorPH/POMIC tokenisation;
        #   (b) the unreleased content was auto-tokenised and POS-tagged
        #       from the St. Gall Priscian database
        #       (aclanthology.org/2025.nlp4dh-1.34.pdf), proofing pending,
        #       errors may remain;
        #   (c) artificial inter-word spacing stands in the unreleased raw
        #       text.
        # The `drafts:` globs mint those files as their own documents
        # (urn :<file-stem>, the split convention) carrying the DRAFT_MARK
        # metadata, so the unproofed layer is never mistaken for the
        # proofed release at query time. DECLARED COARSENESS: lemma_tier is
        # per source, so the draft layer's lemmas index under ud's gold
        # default beside the release's; the document-level draft mark is
        # the honest label until a per-document tier exists.
        "old-irish-dipsgg" => {
          repo: "https://github.com/UniversalDependencies/UD_Old_Irish-DipSGG",
          language: "sga", drafts: "not-to-release"
        },
        "old-irish-dipwbg" => {
          repo: "https://github.com/UniversalDependencies/UD_Old_Irish-DipWBG",
          language: "sga", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # P31-0 (Anatolian axis): the one Hittite treebank in UD — 136
        # sentences / 1,309 words of Hoffner & Melchert's tutorial examples
        # (A Grammar of the Hittite Language, Part 2), each with its real
        # KBo/KUB/Laws source line, spanning Old/Middle/New Hittite.
        # Test-set only (the DipWBG shape); clitic chains (ta=an, nu=za…)
        # arrive as CoNLL-U multiword-token ranges the parser already
        # handles (the Latin-ITTB essetque mechanics). Language hit.
        # LICENSE GATE PASSED at fixture time 2026-07-19: LICENSE.txt is
        # verbatim the BY-SA grant ("The treebank is licensed under the
        # Creative Commons License Attribution-ShareAlike 4.0
        # International") + README metadata `License: CC BY-SA 4.0` → the
        # P10-4 per-document attribution override, the birchbark/RNC
        # mechanics exactly; the SOURCE class stays nc.
        "hittite-hittb" => {
          repo: "https://github.com/UniversalDependencies/UD_Hittite-HitTB",
          language: "hit", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # P31-6 (02-sources row 17's UD half): the UD conversions of the
        # native Perseus AGDT/LDT v2.1 ("automatic conversion of a selection
        # of passages from the Ancient Greek and Latin Dependency Treebank
        # 2.1", both READMEs). Greek ~202k tokens (Homer, Hesiod, tragedy,
        # Herodotus…), Latin ~29k (Caesar-era canon: Cicero, Vergil, Ovid…).
        # DEDUP HONESTY: nabu has never synced the native AGLDT, so the
        # chu-PROIEL re-export guard does NOT apply — no double-load; no
        # overlap with greek-proiel/latin-ittb (different upstream data); and
        # vs the perseus-greek/latin TEXT sources these are the same works at
        # treebank grain = distinct witnesses, never deduped (the
        # DipSGG-beside-CorPH doctrine).
        #
        # LICENSE GATE PASSED at fixture time 2026-07-19: each repo's
        # LICENSE.txt is verbatim "This work is licensed under the Creative
        # Commons Attribution-NonCommercial-ShareAlike 2.5 Generic License."
        # and each README's metadata reads `License: CC BY-NC-SA 2.5` —
        # consistent, NonCommercial → both ride the SOURCE's nc class bare,
        # no override key (the DipSGG posture, NOT the P10-4 mechanics).
        "ancient-greek-perseus" => {
          repo: "https://github.com/UniversalDependencies/UD_Ancient_Greek-Perseus",
          language: "grc"
        },
        "latin-perseus" => {
          repo: "https://github.com/UniversalDependencies/UD_Latin-Perseus",
          language: "lat"
        },
        # P32-0 (the Sino axis opens): the two Classical Chinese treebanks,
        # treebanks thirteen and fourteen, language lzh — the library's first
        # lzh occupants. classical-chinese-kyoto (Kyoto University, Yasuoka
        # et al.) is 86,239 sentences / 433,169 words / 9,641 lemmas across
        # 論語, 孟子, 禮記, 十八史略, 楚辭, 戰國策, 唐詩三百首 and three sutras
        # (~42 MB of conllu — this ONE treebank dwarfs the rest of the ud
        # source combined; see the sync-delta note in sources.yml).
        # classical-chinese-tuecl (Tübingen) is the 100-sentence Zhuangzi
        # 逍遥游 rider, test-set only (the DipWBG shape). No re-export guard
        # concern: neither converts a source nabu syncs. No MWT/empty nodes
        # in either corpus (character-per-word, no clitic fusion).
        #
        # LICENSE GATE PASSED at fixture time 2026-07-19, WITH A RECORDED
        # DISCREPANCY: Kyoto's LICENSE.txt is verbatim the BY-SA grant ("The
        # treebank is licensed under the Creative Commons License
        # Attribution-ShareAlike 4.0 International") but its README
        # machine-readable metadata says `License: PD` — LICENSE.txt is
        # authoritative (the Ruthenian NOASSERTION precedent: the in-repo
        # grant governs, and BY-SA is the conservative reading) → the P10-4
        # per-document attribution override. TueCL's LICENSE.txt carries the
        # SAME verbatim BY-SA 4.0 grant and its README agrees
        # (`License: CC BY-SA 4.0`) → same override; source class stays nc.
        "classical-chinese-kyoto" => {
          repo: "https://github.com/UniversalDependencies/UD_Classical_Chinese-Kyoto",
          language: "lzh", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        "classical-chinese-tuecl" => {
          repo: "https://github.com/UniversalDependencies/UD_Classical_Chinese-TueCL",
          language: "lzh", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # P40-1 (the Germanic axis, IcePaHC): the one Icelandic treebank in
        # scope — a rule-based UD conversion of the Icelandic Parsed Historical
        # Corpus. DIACHRONIC HONESTY, stated not hidden: the corpus spans the
        # 12th to the 21st century (Old Norse sagas — the head-50 opens with
        # 1250.THETUBROT — through present-day prose), yet UD files the whole
        # thing under the ONE modern ISO 639 tag `is`. This is exactly the
        # RNC-Middle-Russian-under-orv precedent (P10-2): one language tag per
        # treebank is UD's practice and we carry the tag verbatim, recording
        # the diachrony here rather than inventing a finer code. Clitic
        # enclitics arrive as CoNLL-U multiword-token ranges (the head-50
        # exercises exactly one, `1-2 láttu` → `lát`+`þú`) the parser already
        # handles (the Latin-ITTB essetque mechanics). Language is.
        # LICENSE GATE PASSED at fixture time 2026-07-22 (P40-g): LICENSE.txt
        # is verbatim the BY-SA grant ("The treebank is licensed under the
        # Creative Commons License Attribution-ShareAlike 4.0 International")
        # + README metadata `License: CC BY-SA 4.0`, consistent → the P10-4
        # per-document attribution override, the birchbark/RNC/Hittite
        # mechanics exactly; the SOURCE class stays nc.
        "icelandic-icepahc" => {
          repo: "https://github.com/UniversalDependencies/UD_Icelandic-IcePaHC",
          language: "is", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # P43-1 (the historical wave — ELEVEN treebanks, config-only, the
        # P10-2/P31-0 shape): four brand-new language lanes (xcl/fro/frm/ota)
        # and seven treebanks under languages the library already hosts
        # (grc/hbo/akk/cop/egy). All licenses read verbatim from each repo's
        # LICENSE.txt/README on 2026-07-23 by the packet scout — used exactly
        # as given, never re-derived. The `license:` string follows the file's
        # plain-short-name idiom; every conflict/provenance nuance lives in the
        # comment above its entry (the fixture README carries the same, longer).
        #
        # WAVE LICENSE POSTURE — a small departure from the legacy bare-nc
        # idiom, stated not hidden: unlike the four original treebanks and
        # DipSGG/Perseus (which OMIT :license_class so their documents inherit
        # the source's nc class with override NULL), EVERY P43-1 entry carries
        # an EXPLICIT :license + :license_class — including the nc ones
        # (Armenian, both French, Hebrew). Their nc is a real per-treebank grant
        # (BY-NC-SA / BY-NC), sometimes conflicting across LICENSE.txt vs README,
        # worth recording verbatim rather than folding silently into the source
        # default; so those documents carry license_override = "nc" (redundant
        # with, never looser than, the source class). The BY-SA/BY entries carry
        # attribution exactly as birchbark/RNC/Hittite do. The SOURCE class stays
        # nc (most-restrictive present) so nothing is ever over-shared.

        # Classical Armenian — the CAVaL treebank (the 5th-c. Armenian NT and
        # kin; language xcl, already known to the etym/cuneiform shelves via
        # IE-CoR but the library's FIRST xcl TEXT lane). LICENSE.txt + README
        # verbatim CC BY-NC-SA 4.0 → NonCommercial; explicit nc override.
        "classical-armenian-caval" => {
          repo: "https://github.com/UniversalDependencies/UD_Classical_Armenian-CAVaL",
          language: "xcl", license: "CC BY-NC-SA 4.0", license_class: "nc"
        },
        # Old French — PROFITEROLE (fro; the library's first fro lane; the
        # head opens on the Chanson de Roland). CONFLICTING GRANTS: LICENSE.txt
        # reads CC BY-SA 4.0 but the README metadata reads CC BY-NC-SA 3.0 — a
        # substantive attribution-vs-NC fork (not a version slip). Conservative
        # ruling: the NonCommercial reading controls (treating BY-SA data as NC
        # can never over-share; the reverse could) → nc, pending upstream
        # clarification. Re-read at the next fixture refresh, never from memory.
        "old-french-profiterole" => {
          repo: "https://github.com/UniversalDependencies/UD_Old_French-PROFITEROLE",
          language: "fro", license: "CC BY-NC-SA 3.0", license_class: "nc"
        },
        # Middle French — PROFITEROLE (frm; the library's first frm lane;
        # 15th-c. prose, Commynes &c). SAME CONFLICT as Old French: LICENSE.txt
        # CC BY-SA 4.0 vs README CC BY-NC-SA 4.0 — conservative NonCommercial
        # ruling → nc, pending upstream clarification.
        "middle-french-profiterole" => {
          repo: "https://github.com/UniversalDependencies/UD_Middle_French-PROFITEROLE",
          language: "frm", license: "CC BY-NC-SA 4.0", license_class: "nc"
        },
        # Ottoman Turkish — the TWO treebanks (ota; the library's first ota
        # lane): BOUN (Boğaziçi; a `# text_arabic` line rides each block, kept
        # verbatim in the MISC column of its tokens) and DUDU. Both LICENSE.txt
        # + README verbatim CC BY-SA 4.0 → attribution override.
        "ottoman-boun" => {
          repo: "https://github.com/UniversalDependencies/UD_Ottoman_Turkish-BOUN",
          language: "ota", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        "ottoman-dudu" => {
          repo: "https://github.com/UniversalDependencies/UD_Ottoman_Turkish-DUDU",
          language: "ota", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # Ancient Greek — PTNK (grc; the Greek of the Septuagint Pentateuch —
        # a NEW grc treebank beside greek-proiel/ancient-greek-perseus, no
        # dedup concern: distinct upstream data). Sibling to Ancient Hebrew
        # PTNK below (parallel_id-aligned Genesis…). LICENSE.txt + README
        # verbatim CC BY-SA 4.0 → attribution override.
        "greek-ptnk" => {
          repo: "https://github.com/UniversalDependencies/UD_Ancient_Greek-PTNK",
          language: "grc", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # Ancient Hebrew — PTNK (hbo; the Masoretic Pentateuch — a NEW hbo
        # TREEBANK lane, the first hbo through ConlluParser; hbo is NFC-EXEMPT
        # (Normalize::NFC_EXEMPT_LANGUAGES) so its text is stored byte-verbatim
        # — the PTNK `# text` lines already ship in NFC order, so the parser's
        # boundary nfc is a no-op and byte-honesty holds with no parser change).
        # LICENSE: the repo LICENSE.txt reads BY-SA, but the underlying ETCBC
        # (BHSA) annotations the treebank is built on are CC BY-NC 4.0 — the NC
        # of the source annotations CONTROLS → explicit nc override.
        "hebrew-ptnk" => {
          repo: "https://github.com/UniversalDependencies/UD_Ancient_Hebrew-PTNK",
          language: "hbo", license: "CC BY-NC 4.0", license_class: "nc"
        },
        # Akkadian — the TWO treebanks (akk; a NEW akk TREEBANK lane beside the
        # cuneiform shelves' native akk): RIAO (Royal Inscriptions of Assyria
        # online; LICENSE.txt verbatim CC BY-SA 3.0 — an older version, still
        # ShareAlike → attribution) and PISANDUB (LICENSE.txt CC BY-SA 4.0 →
        # attribution).
        "akkadian-riao" => {
          repo: "https://github.com/UniversalDependencies/UD_Akkadian-RIAO",
          language: "akk", license: "CC BY-SA 3.0", license_class: "attribution"
        },
        "akkadian-pisandub" => {
          repo: "https://github.com/UniversalDependencies/UD_Akkadian-PISANDUB",
          language: "akk", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # Coptic — Bohairic (cop; a NEW cop TREEBANK lane beside coptic-
        # scriptorium's native Sahidic cop; this is the Bohairic Gospel of
        # Mark, Marcion/Takla digital edition). LICENSE.txt + README verbatim
        # CC BY 4.0 (plain Attribution, no ShareAlike) → attribution override.
        "coptic-bohairic" => {
          repo: "https://github.com/UniversalDependencies/UD_Coptic-Bohairic",
          language: "cop", license: "CC BY 4.0", license_class: "attribution"
        },
        # Egyptian — PC (egy; the library's first egy TEXT lane beside the TLA
        # word-list shelves; Pyramid Texts &c, Sethe edition). LICENSE.txt +
        # README verbatim CC BY-SA 4.0 → attribution override.
        "egyptian-pc" => {
          repo: "https://github.com/UniversalDependencies/UD_Egyptian-PC",
          language: "egy", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # P45-1 (the Romance pack — THREE treebanks, config-only, the P43-1
        # shape): two new Latin lanes and the library's first ro lane. The
        # fourth Romance survey candidate, Old French PROFITEROLE, landed at
        # P43-1 above (license fork asked upstream 2026-07-25) — not re-registered.
        # Licenses read verbatim from each repo's LICENSE.txt/README on
        # 2026-07-25; every entry carries an explicit :license +
        # :license_class (the P43-1 posture); the SOURCE class stays nc.

        # Late Latin Charter Treebank (LLCT/LLCT2): 521 original charters
        # written in Tuscia (Tuscany) AD 774–897 — documentary, non-standard
        # Late Latin at 9,023 sentences / 242,411 words (stats.xml census
        # 2026-07-25; the README's own split table sums the same). No dedup
        # concern with latin-ittb/latin-perseus (different upstream data; the
        # charters' non-standard spellings — Karolus for Carolus — are the
        # corpus's whole point, kept verbatim, classicized only in LEMMA).
        # LICENSE GATE PASSED 2026-07-25: LICENSE.txt is verbatim the BY-SA
        # grant ("The treebank is licensed under the Creative Commons License
        # Attribution-ShareAlike 4.0 International") + README metadata
        # `License: CC BY-SA 4.0`, consistent → the P10-4 per-document
        # attribution override, the birchbark/RNC/Hittite mechanics exactly.
        "latin-llct" => {
          repo: "https://github.com/UniversalDependencies/UD_Latin-LLCT",
          language: "lat", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # UDante — Dante's literary Medieval Latin (De vulgari eloquentia,
        # Monarchia, the Letters, Questio, Eclogues; DanteSearch corpus,
        # 1,723 sentences / 55,553 words by stats.xml census 2026-07-25).
        # CONFLICTING GRANTS, the PROFITEROLE fork shape exactly: LICENSE.txt
        # reads CC BY-SA 4.0 but the README — BOTH its prose ("licensed under
        # the terms of CC BY-NC-SA 3.0") and its machine-readable metadata
        # (`License: CC BY-NC-SA 3.0`) — says NonCommercial. Conservative
        # ruling: the NC reading controls (treating BY-SA data as NC can
        # never over-share; the reverse could) → nc, pending upstream
        # clarification. Re-read at the next fixture refresh, never from
        # memory. (NOT the Kyoto precedent — that applies when the README
        # side is LESS restrictive, so LICENSE.txt is itself conservative.)
        "latin-udante" => {
          repo: "https://github.com/UniversalDependencies/UD_Latin-UDante",
          language: "lat", license: "CC BY-NC-SA 3.0", license_class: "nc"
        },
        # Romanian Nonstandard (UAIC-RoDia) — the library's first ro lane:
        # the Alba Iulia New Testament (1648, the first Romanian NT), the
        # Dosoftei verse Psalter (1673), Neculce's Chronicle (1743),
        # Caragea's Law (1818) and folk verse — 26,225 sentences / 572,436
        # words by stats.xml census 2026-07-25, the ud source's SECOND
        # LARGEST treebank after Kyoto. DIACHRONIC HONESTY: an Old/pre-modern
        # Romanian register filed under UD's one modern tag `ro` — the
        # RNC-under-orv / IcePaHC-under-is precedent (P10-2/P40-1), recorded
        # not hidden (ISO 639-3 has no Old Romanian code to reach for).
        # LICENSE GATE PASSED 2026-07-25: LICENSE.txt is verbatim the same
        # BY-SA grant + README metadata `License: CC BY-SA 4.0`, consistent →
        # the P10-4 per-document attribution override.
        "romanian-nonstandard" => {
          repo: "https://github.com/UniversalDependencies/UD_Romanian-Nonstandard",
          language: "ro", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # P77-3: Old Italian — the full Commedia (Petrocchi 1994 text via
        # Pisa's DanteSearch, CIRCSE conversion), 3,419 sentences / 122,038
        # words, all three splits. This is how Old Italian enters the
        # library while OVI/TLIO stays walled (romance2 survey). LICENSE
        # verified 2026-08-13: LICENSE.txt verbatim BY-SA 4.0, README
        # metadata agrees — attribution, no fork. ISO 639-3 has no Old
        # Italian code; UD files it under `it` (the IcePaHC-under-`is`
        # practice, carried verbatim) — the nabu-lects it:old stage claim
        # is the postures step's business.
        "italian-old" => {
          repo: "https://github.com/UniversalDependencies/UD_Italian-Old",
          language: "it", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # P117-5 (the americas axis): the two COLONIAL-era Tupí-Guaraní
        # treebanks of TuLaR (Tupían Language Resources; Fabrício Ferraz
        # Gerardi et al., Tübingen) — the Jesuit-era grammars, catechisms,
        # letters and Anchieta's poems and plays. Both test-split only.
        # Tupinambá TuDeT (UD v2.7): 581 sentences — Araújo's Catecismo
        # (1618), Anchieta's Teatro/Poemas/Doutrina, Figueira's and
        # Anchieta's Artes, Bettendorf (1687), the Camarão letters (1645);
        # the forms are Gerardi's PHONEMIC normalization (ʔ, ɨ, β), not the
        # colonial spelling. Old Guaraní OldTuDeT (UD v2.10): 59 sentences
        # — Montoya's Tesoro (1639), Arte and Catecismo (1640), Restivo's
        # 1724 edition of the Arte, Blas Petronio (1696). Languages as UD
        # files them: tpn (ISO 639-3 Tupinambá) and gn (the 639-1
        # Guarani macrolanguage; glottolog oldp1258 Old Guaraní) — the
        # UD-tag-verbatim practice (italian-old under `it`). LICENSE.txt of
        # each verbatim CC BY-SA 4.0 ("Creative Commons License
        # Attribution-ShareAlike 4.0 International"), README metadata
        # agrees → attribution. The other American-language UD repos
        # (org listing 2026-10-11: Akuntsu, Apurinã, Bororo, Guajajara,
        # Kaapor, Karo, Makurap, Mundurukú, Teko, the two Mbyá Guaraní,
        # Cusco and Puno Quechua, K'iche', Uspanteko, the two Puebla
        # Nahuatl, Nheengatu, Shipibo-Konibo, Xavante, Yupik) are
        # modern-language corpora — deliberately out. UD_Classical_Nahuatl-
        # FloCo is colonial (the Florentine Codex) but ships no data (README
        # + LICENSE only, master and dev).
        "tupinamba-tudet" => {
          repo: "https://github.com/UniversalDependencies/UD_Tupinamba-TuDeT",
          language: "tpn", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        "guarani-oldtudet" => {
          repo: "https://github.com/UniversalDependencies/UD_Guarani-OldTuDeT",
          language: "gn", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # UD_Phrygian-KUL (since UD v2.15; Oggi Peeters, KU Leuven): the
        # Phrygian epigraphic corpus, ca. 8th c. BCE – 3rd c. CE — Old
        # Phrygian (Midas City, Diverse documents, Outside Phrygia), Middle
        # Phrygian (W-11, G-12) and the New Phrygian curse formulae, after
        # Obrador-Cursach (2020) and Oreshko & Alagöz (2023). 203 sentences,
        # test split only; every token's MISC carries its Trismegistos
        # inscription-sentence-token id (Ref=TM…). New Phrygian is written
        # in the Greek alphabet, Old Phrygian transliterated in Latin
        # letters with Leiden underdots. Language `xpg` (ISO 639-3
        # Phrygian). LICENSE.txt verbatim CC BY-SA 4.0 ("The treebank is
        # licensed under the Creative Commons License Attribution-ShareAlike
        # 4.0 International"), README metadata `License: CC BY-SA 4.0`
        # agrees (read 2026-10-18) → attribution.
        "phrygian-kul" => {
          repo: "https://github.com/UniversalDependencies/UD_Phrygian-KUL",
          language: "xpg", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # Old Georgian — GLC (Irina Lobzhanidze, Ilia State University):
        # 151 sentences (6,884 word lines, 302 MWT ranges — the case
        # postpositions UD splits off) sampled from the Old Georgian
        # Language Corpus, test split only (since UD v2.17; the 151 test
        # utterances landed in v2.18). Mkhedruli text with a `# translit`
        # sentence comment and a per-token Translit= MISC. The sampled
        # sentences carry no source-text or date comment (bare OGLC_nnnnn
        # sent_ids) — nothing to mine for the date/place axes. Language
        # `oge` (ISO 639-3 Old Georgian). LICENSE.txt verbatim CC BY-SA
        # 4.0 ("The treebank is licensed under the Creative Commons
        # License Attribution-ShareAlike 4.0 International"), README
        # metadata `License: CC BY-SA 4.0` agrees (read 2026-10-21) →
        # attribution. The treebank's own grant governs here; the parent
        # OGLC site's separate terms do not reach this release.
        "old-georgian-glc" => {
          repo: "https://github.com/UniversalDependencies/UD_Old_Georgian-GLC",
          language: "oge", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # Middle Armenian — ArmTDP (Anna S. Danielyan, Marat M. Yavrumyan,
        # Yerevan State University): the Middle Armenian component of
        # ArmTDP v3.0, manually annotated; initial release v2.18 = 27
        # sentences (1,093 word lines, 65 MWT ranges) in two newdoc runs
        # — `doc_title = Դատաստանագիրք` (a law code, legal-00AA) and
        # `Քննութիւն բնութեան մարդոյ եւ նորին ցաւոց …` (a medical treatise —
        # its snakebite chapter; medical-00AB); both titles ride the passages.
        # Test split only; dev already carries a ~4.5x larger test file
        # (410,264 B vs 91,628 B on master) — the next UD release grows it.
        # Language `axm` (ISO 639-3 Middle Armenian). LICENSE.txt verbatim
        # CC BY-SA 4.0, README metadata agrees (read 2026-10-21) →
        # attribution.
        "middle-armenian-armtdp" => {
          repo: "https://github.com/UniversalDependencies/UD_Middle_Armenian-ArmTDP",
          language: "axm", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # == The UD v2.19 bundle (released 2026-11-15) — six treebanks,
        # every one "Initial release in Universal Dependencies" at v2.19.
        # All facts below read first-hand at the r2.19 TAG on 2026-11-16
        # (LICENSE.txt, README prose + machine-readable metadata, stats.xml);
        # the fixture README carries the longer record.
        #
        # Old Georgian — OGLauRo (Chia-Wei Lin, Diego Luinetti): the Book
        # of Ezra in the Oshki Bible (TITUS text), 652 sentences / 11,817
        # words / 403 MWT ranges, test split only. The annotation is an
        # LLM-drafted, manually corrected pass (README: UD_Georgian-GNC as
        # few-shot examples) — stated, not hidden. `# parallel_id`
        # (bible/ezra-…) on 320 sentences, plus two `# gk_text`/`# arm_text`
        # Septuagint/Armenian parallels — NOT on the ConlluParser comment
        # whitelist, so they do not ride (declared coarseness). Language
        # `oge` (ISO 639-3 Old Georgian, UD's own file prefix).
        # CONFLICTING GRANTS, the PROFITEROLE/UDante fork shape: LICENSE.txt
        # verbatim "The treebank is licensed under the Creative Commons
        # License Attribution-ShareAlike 4.0 International" but the README
        # metadata reads `License: CC BY-NC-SA 4.0`. Conservative ruling:
        # the NC reading controls (it can never over-share) → explicit nc,
        # re-read at the next UD release, never from memory.
        "old-georgian-oglauro" => {
          repo: "https://github.com/UniversalDependencies/UD_Old_Georgian-OGLauRo",
          language: "oge", license: "CC BY-NC-SA 4.0", license_class: "nc"
        },
        # Middle Georgian — MidGLauRo (same team, same LLM-draft + manual
        # correction workflow, OGLauRo as the few-shot examples): the novels
        # Amirandarejaniani V (12th c.) and Rusudaniani III (17th c.), GNC
        # text; 422 sentences / 6,384 words / 441 MWT ranges, test only.
        # DIACHRONIC HONESTY: Middle Georgian filed by UD under the Old
        # Georgian repo and the `oge` file prefix — the RNC-under-orv
        # one-tag precedent; the tag rides verbatim (the registry's ka:mid
        # stage claim is the postures step's business, and ud is
        # deliberately unstaged). LICENSE.txt verbatim BY-SA 4.0, README
        # metadata `License: CC BY-SA 4.0` agrees → attribution.
        "old-georgian-midglauro" => {
          repo: "https://github.com/UniversalDependencies/UD_Old_Georgian-MidGLauRo",
          language: "oge", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # Pali — PaliCanon (Chia-Wei Lin, Jasvinder Singh, Khemarato
        # Bhikkhu): the Mahāpadānasutta (DN 14) from the PD Mahāsaṅgīti
        # edition, IAST, punctuation stripped; SuttaCentral segment ids as
        # sent_ids (dn14:1.4.1) plus a `# gretil_sent_id`. stats.xml: 225
        # sentences / 2,051 words / 274 MWT ranges (the compounds), test
        # only — the README prose still says 222 sentences (upstream's own
        # lag; the file is the count). Language: UD's `pi` (639-1) carried
        # as `pli`, the library's Pali lane (the sa_vedic → san precedent;
        # nabu-lects maps pi → pli anyway). LICENSE.txt verbatim BY-SA 4.0
        # + README metadata agrees → attribution.
        "pali-palicanon" => {
          repo: "https://github.com/UniversalDependencies/UD_Pali-PaliCanon",
          language: "pli", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # Tangut — MiCA (Wenjie Hua, Chia-Wei Lin et al., Amir Zeldes;
        # Georgetown): Lotus Sūtra ch. 25 (Chen Bingying 1985 images) and
        # Avataṃsaka Sūtra vol. 77 (Arakawa 2011, the Princeton
        # manuscript), 503 sentences / 13,868 words in Unicode Tangut, test
        # only; MISC carries Gloss= and LTranslit=. Each block carries
        # `# text_en` (on the whitelist → rides "translations") and
        # `# text_lzh`, the Chinese source line (not whitelisted — declared
        # coarseness). Language `txg`. LICENSE.txt verbatim BY-SA 4.0 +
        # README metadata agrees → attribution. (The README notes Xun
        # Gong's pronunciation/glossary work used "subject to its own
        # Limited Public Use License" — a third-party input, not the
        # treebank's grant, which is BY-SA throughout.)
        "tangut-mica" => {
          repo: "https://github.com/UniversalDependencies/UD_Tangut-MiCA",
          language: "txg", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # Old Occitan — CronOc (Natasha Romanova, Rayan Ziane; CRISCO,
        # Caen, BREAKTHROUGH project): the late-13th-c. Old Languedocian
        # Roman de Lagrasse (Gesta Karoli Magni ad Carcassonam et
        # Narbonam), BL Add. 21218 via the COMETA transcription; 1,848
        # sentences / 37,227 words across train/dev/test (the first ud
        # newcomer since Italian-Old to ship all three splits). Language
        # `pro` (ISO 639-3 Old Provençal/Occitan, UD's own file prefix).
        # LICENSE.txt verbatim BY-SA 4.0 + README metadata agrees →
        # attribution. (Its siblings UD_Old_Occitan-CorAG and -OOT are not
        # in scope here.)
        "old-occitan-cronoc" => {
          repo: "https://github.com/UniversalDependencies/UD_Old_Occitan-CronOc",
          language: "pro", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # Old Avestan — Avestan-Old (Peter Dirix, KU Leuven): Gatha Yasna
        # 28 from the Corpus Avesticum Berolinense, aiming at Yasna 28–34.
        # stats.xml: 24 sentences / 317 words, test only — the README prose
        # still says 18 sentences (upstream's own lag). `# translation` on
        # every block rides "translations"; MISC Gloss=. Language: UD's `ae`
        # (639-1) carried as `ave`, the library's Avestan lane (the san
        # precedent; nabu-lects maps ae → ave). LICENSE.txt verbatim BY-SA
        # 4.0 + README metadata agrees → attribution.
        "avestan-old" => {
          repo: "https://github.com/UniversalDependencies/UD_Avestan-Old",
          language: "ave", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # == Four more v2.19 initial releases — the historical newcomers the
        # first v2.19 pass did not take. Facts read first-hand at the r2.19
        # tag 2026-11-26 (master = the tag + an eval.log only). Each
        # LICENSE.txt is the identical BY-SA grant ("The treebank is
        # licensed under the Creative Commons License Attribution-ShareAlike
        # 4.0 International") and each README metadata says `License: CC
        # BY-SA 4.0` → attribution. All test split only.
        #
        # Prakrit — DIPI (Aryaman Arora, Adam Farris; Digitising Imperial
        # Prakrit Inscriptions): the Ashokan rock edicts in their parallel
        # dialect versions — Girnar (43 sentences), Shahbazgarhi (14), Kalsi,
        # Mansehra, Jaugada (8 each), Dhauli (3); stats.xml 84 sentences /
        # 972 words / 152 MWT (the compounds). The site is the sent_id
        # prefix (girnar-1-1) — the dating lane places each run by it and
        # dates every sentence by the README's "reign of Ashoka (r.
        # 268--232 BCE)" (UdSentenceDates::DERIVED). `# orig` (the
        # Leiden-bracketed reading) rides the passage's "orig" annotation
        # (ConlluParser::READING_COMMENTS); its per-token copy rides MISC
        # Orig=. Raw text from the Ashoka
        # Project on Bibliotheca Polyglotta (Oslo), "licensed under GNU
        # GPLv3 (which we respect in this treebank)" — a copyleft input
        # compatible with the attribution class. not-to-release/ holds the
        # annotation CSVs the conllu is built from (same content, not
        # walked). Language `pra` (UD's file prefix — the 639-2 Prakrit
        # collective).
        "prakrit-dipi" => {
          repo: "https://github.com/UniversalDependencies/UD_Prakrit-DIPI",
          language: "pra", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # Manchu — GDUD (Wenchao Li, Haitao Liu; Zhejiang): 81 grammatical
        # example sentences from an unnamed reference grammar of Manchu, in
        # Latin transliteration with morpheme hyphens (gene-he); stats.xml
        # 81 sentences / 446 words. 80 blocks carry `# text[eng]` and one
        # `# text_en`; both ride "translations" (the language-tagged
        # spelling through ConlluParser::TRANSLATION_PATTERNS). Grammar
        # examples state no date or place. Language `mnc`.
        "manchu-gdud" => {
          repo: "https://github.com/UniversalDependencies/UD_Manchu-GDUD",
          language: "mnc", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # Swedish — Modern (Språkbanken's Swedish Diachronic Treebank;
        # Nivre, Stymne, Mårtensson et al.): "Modern Swedish (1526–1880)",
        # today ONE source — the Gospel of Mark of the 1526 New Testament,
        # after Mårtensson's 2026 edition; stats.xml 735 sentences / 16,436
        # words / 22 MWT. No lemmas upstream ("Lemmas: not available"), MISC
        # Ref=MRK_<chapter>.<verse> per token. The one newdoc id
        # `NT1526:MRK [Markus]` carries the print year → the dating lane.
        # Language `sv` (UD's tag; the registry's bare sv is the
        # post-1526 open end).
        "swedish-modern" => {
          repo: "https://github.com/UniversalDependencies/UD_Swedish-Modern",
          language: "sv", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # Ukrainian — Zhelekhivka (Maria Shvedova, Arsenii Lukashevskyi): a
        # historical regional standard of Ukrainian (Galicia/Bukovina) in
        # the Zhelekhivka orthography (Zhelekhivskyi 1886, revised 1904) —
        # three complete newspaper articles, stats.xml 348 sentences / 9,348
        # words / 74 MWT. Each newdoc id ends in the article's year
        # (Vischovannja_pro_XX_vik_1892 198 sentences, Ivan_Rybchyn_…_1921
        # 128, Stepan_Smal-Stockij_…_1917 22) → the dating lane. The first
        # blocks carry `# udpipe_model_licence = CC BY-NC-SA` — the
        # pre-annotation TOOL's model (UDPipe on ParlaMint), manually
        # corrected; the treebank's own grant is BY-SA throughout (the MiCA
        # third-party-input precedent). Language `uk`.
        "ukrainian-zhelekhivka" => {
          repo: "https://github.com/UniversalDependencies/UD_Ukrainian-Zhelekhivka",
          language: "uk", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # == Five historical treebanks of release 2.19 the earlier passes
        # left out. Facts read first-hand at the r2.19 tag 2026-12-12
        # (each master = the tag + eval.log commits only). Each LICENSE.txt
        # is the identical BY-SA grant ("The treebank is licensed under the
        # Creative Commons License Attribution-ShareAlike 4.0
        # International") and each README metadata says `License: CC BY-SA
        # 4.0` → attribution. Test split only, except CorAG.
        #
        # Umbrian — IKUVINA (Mathieu Dehouck): the Iguvine Tables, Tablets
        # I, III, IV and the Umbrian part of V (README status table; II, VI,
        # VII and the Latin part of V not yet annotated); stats.xml 202
        # sentences / 1,162 words / 85 MWT (the postposed pre- splits off:
        # preveres → pre + veres). Lemmas and features partial upstream.
        # The README states no date, so none is minted. Language `xum`
        # (UD's file prefix; the registry anchor, parent itc).
        "umbrian-ikuvina" => {
          repo: "https://github.com/UniversalDependencies/UD_Umbrian-IKUVINA",
          language: "xum", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # Old Occitan — CorAG (Corpus de l'Ancien Gascon; Francioni,
        # Romanova, Ziane, Calvet et al., CRISCO Caen): medieval and early
        # modern legal texts in Gascon — the Entre-Deux-Mers customs, the
        # Coutume de Banières of 1251 and 1260, the Orthez butchers' charter
        # (1270), the Herrère charter (1278), the Fors de Béarn (1460) and
        # the 1564 Stil de la justicy deu pais de Bearn; stats.xml 1,995
        # sentences / 72,998 words over train/dev/test (the README's second
        # split table, 1,486 sentences, is stale against the files — the
        # files and stats.xml are the count). "Lemmas: not available"
        # upstream. Each sent_id opens with its text's year and short name
        # (1460_Bearn_…) — the dating lane reads it. Language `pro`, UD's
        # own prefix: Gascon is filed under Old Occitan; the 1564 Stil falls
        # past the registry's pro band (to 1500) and the oc/gascon variety
        # exists, but one code covers the treebank — deliberately coarse.
        "old-occitan-corag" => {
          repo: "https://github.com/UniversalDependencies/UD_Old_Occitan-CorAG",
          language: "pro", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # Old French — ALTM (AUTOMATED Legal Texts Medieval; Romanova,
        # Ziane, Goux, Daoudi, Larrivée; Caen): the Norman Atiremens et
        # jugiés d'eschequiers, "dated 1314" (README), from Génestal &
        # Tardif's 1921 edition; stats.xml 553 sentences / 15,285 words /
        # 209 MWT. Sent_ids open 1314_Atir_ — the dating lane reads the
        # year. Language `fro`.
        "old-french-altm" => {
          repo: "https://github.com/UniversalDependencies/UD_Old_French-ALTM",
          language: "fro", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # Middle French — ALTM (same team): the first ten chapters of the
        # Norman Coutume, style et usage au temps des Échiquiers de
        # Normandie, "dated 1425" (README), from Marnier's 1847 edition;
        # stats.xml 217 sentences / 7,084 words / 131 MWT. Sentences wholly
        # in Latin were excluded upstream; Latin words inside French
        # sentences carry MISC Lang=la. Sent_ids open 1425_Style_. Language
        # `frm`.
        "middle-french-altm" => {
          repo: "https://github.com/UniversalDependencies/UD_Middle_French-ALTM",
          language: "frm", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # Sanskrit — UFAL (Puneet Dwivedi, Daniel Zeman, Erica Biagetti;
        # ÚFAL Prague): the Pañcatantra's preface and the opening of the
        # Mitrabheda, Devanagari with `# translit` (rides the passage's
        # "translit" annotation); stats.xml 230 sentences / 1,843 words /
        # 259 MWT (the sandhi compounds). Comments NOT whitelisted —
        # declared coarseness: `# ryder` (Ryder's English rendering),
        # `# text_fr`, `# orig`/`# ptext`/`# wtext` variant readings and
        # the wikisource link lines. not-to-release/ holds combined.conllu,
        # parsed.conllu (an automatic parse) and a UDPipe model: never
        # walked (only the treebank dir's top-level *.conllu is). Language:
        # UD's `sa` carried as `san` (the sanskrit-vedic precedent).
        "sanskrit-ufal" => {
          repo: "https://github.com/UniversalDependencies/UD_Sanskrit-UFAL",
          language: "san", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # Latin — CIRCSE (Iurescia, Gamba, Cecchini, Mambrini, Moretti,
        # Passarotti, Ruffolo; CIRCSE, Università Cattolica, Milan): Seneca's
        # Hercules furens, Agamemnon, Oedipus and Phoenissae and Tacitus'
        # Germania. Each text "was received with tokenisation, and annotation
        # with respect to lemmatisation, POS tagging, and morphological
        # features from the Opera Latina corpus built by the LASLA
        # laboratory" (README) — lemmas "converted with corrections", the
        # trees made by hand at CIRCSE. stats.xml at r2.19 (master = the tag
        # + eval.log, read 2026-12-13): 1,972 sentences / 29,055 words over
        # train/dev/test, every split mixing the five texts; the sent_id
        # names each (LASLA's own ids SenPhoen-P-17-n and TacGerma-Q-01-n,
        # CIRCSE's Latin_SenecaYounger_<work>_poetry-n for the other three).
        # The same sentences are held in lasla: 1,962 of the 1,972 have an
        # identical copy in LASLA's file of the same work (2026-12-13), so
        # the same-sentence identity reads the work from the sent_id
        # (Store::SentenceIdentity, config/same_sentence.yml lasla_works).
        # The dating lane dates each text by its author's life
        # (UdSentenceDates::DERIVED, class composition). `# speaker` (the
        # tragedies' dramatic speaker, 1,673 sentences) is not whitelisted —
        # no library axis, and a newdoc-scoped carry would spill into the
        # Germania. Language: UD's `la` carried as `lat`. LICENSE.txt
        # verbatim BY-SA 4.0 ("The treebank is licensed under the Creative
        # Commons License Attribution-ShareAlike 4.0 International") +
        # README metadata agrees → attribution.
        "latin-circse" => {
          repo: "https://github.com/UniversalDependencies/UD_Latin-CIRCSE",
          language: "lat", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # == The Uralic treebanks of release 2.19 — modern text, the parsed
        # layer of a Uralic desk. Every fact read at the r2.19 tag
        # 2026-12-23; each master is the tag plus eval.log commits only
        # (TDT's README.txt prose aside). Counts are stats.xml. Languages
        # are UD's own file prefixes, each a registry anchor (fi, et, hu
        # the two-letter anchors; the rest resolve by identity). No sentence
        # derives from a natively synced corpus (the PROIEL/TOROT guard).
        #
        # Finnish — TDT (Turku): Wikipedia, Wikinews, blogs, student
        # magazines, grammar examples, Europarl, JRC-Acquis, financial news
        # and fiction from 674 documents; 15,136 sentences / 202,193 words.
        # LICENSE.txt: "All parts of the Turku Dependency Treebank are
        # distributed under the Creative Commons Attribution-ShareAlike 4.0
        # International license"; the README.txt metadata agrees.
        "finnish-tdt" => {
          repo: "https://github.com/UniversalDependencies/UD_Finnish-TDT",
          language: "fi", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # Finnish — FTB (FIN-CLARIN): the examples of the Large Grammar of
        # Finnish (VISK); 18,723 sentences / 159,625 words. LICENSE.txt is a
        # choice: LGPLv3+ "Alternatively … under the Creative Commons
        # Attribution 4.0 International (CC BY 4.0) license"; README `CC BY
        # 4.0` → attribution.
        "finnish-ftb" => {
          repo: "https://github.com/UniversalDependencies/UD_Finnish-FTB",
          language: "fi", license: "CC BY 4.0", license_class: "attribution"
        },
        # Finnish — OOD (Turku): out-of-domain test material — clinical
        # text, web, tweets, poetry; 2,122 sentences / 19,383 words, test
        # only.
        "finnish-ood" => {
          repo: "https://github.com/UniversalDependencies/UD_Finnish-OOD",
          language: "fi", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # Finnish — PUD: the Parallel UD news and Wikipedia set, 1,000
        # sentences / 15,813 words, each with its English source in
        # `# text_en` (rides "translations").
        "finnish-pud" => {
          repo: "https://github.com/UniversalDependencies/UD_Finnish-PUD",
          language: "fi", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # Estonian — EDT (Tartu): the Estonian Dependency Treebank —
        # fiction, news, nonfiction, academic; 30,930 sentences / 437,788
        # words, the largest treebank of the source. CONFLICTING GRANTS,
        # both non-commercial: LICENSE.txt "Creative Commons
        # Attribution-NonCommercial-ShareAlike 3.0 Generic", README `CC
        # BY-NC-SA 4.0` → nc (LICENSE.txt's string recorded).
        "estonian-edt" => {
          repo: "https://github.com/UniversalDependencies/UD_Estonian-EDT",
          language: "et", license: "CC BY-NC-SA 3.0", license_class: "nc"
        },
        # Estonian — EWT (Tartu): web text — blogs, forums, comments; 7,190
        # sentences / 90,584 words. CONFLICTING GRANTS, the PROFITEROLE
        # fork shape: LICENSE.txt BY-SA 4.0 vs README `CC BY-NC-SA 4.0` →
        # conservative nc.
        "estonian-ewt" => {
          repo: "https://github.com/UniversalDependencies/UD_Estonian-EWT",
          language: "et", license: "CC BY-NC-SA 4.0", license_class: "nc"
        },
        # Hungarian — Szeged: news, 1,800 sentences / 42,032 words.
        # LICENSE.txt "Creative Commons BY-NC-SA 3.0", README agrees → nc.
        "hungarian-szeged" => {
          repo: "https://github.com/UniversalDependencies/UD_Hungarian-Szeged",
          language: "hu", license: "CC BY-NC-SA 3.0", license_class: "nc"
        },
        # North Saami — Giella (Tromsø): nonfiction and news, 3,122
        # sentences / 26,845 words.
        "north-sami-giella" => {
          repo: "https://github.com/UniversalDependencies/UD_North_Sami-Giella",
          language: "sme", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # Skolt Saami — Giellagas (Rueter, Juutinen et al.): "based almost
        # entirely on spoken Skolt Sami corpora" (the Giellagas Corpus of
        # Spoken Saami Languages, Oulu, part from Kotus) plus twenty
        # sentences translated from Finnish; 267 sentences / 3,114 words.
        "skolt-sami-giellagas" => {
          repo: "https://github.com/UniversalDependencies/UD_Skolt_Sami-Giellagas",
          language: "sms", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # Veps — VWT (Käbi Laan, Tartu): "mostly modern news texts written
        # in Central Veps dialect" from the VepKar corpora (the README Genre
        # line says grammar-examples — carried verbatim); 103 sentences /
        # 1,303 words, test only.
        "veps-vwt" => {
          repo: "https://github.com/UniversalDependencies/UD_Veps-VWT",
          language: "vep", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # Karelian (Karelian Proper) and Livvi (Olonets Karelian) — KKPP
        # (Tommi A Pirinen): from VepKar, "mostly modern news texts but also
        # some stories and educational texts"; 228
        # sentences / 3,094 words and 125 sentences / 1,632 words.
        "karelian-kkpp" => {
          repo: "https://github.com/UniversalDependencies/UD_Karelian-KKPP",
          language: "krl", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        "livvi-kkpp" => {
          repo: "https://github.com/UniversalDependencies/UD_Livvi-KKPP",
          language: "olo", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # Erzya and Moksha — JR (Jack Rueter et al.): Erzya fiction, 2,152
        # sentences / 20,809 words; Moksha literary and news sources from
        # the 1880s on, 490 sentences / 4,579 words. Many blocks carry
        # `# text_en` (rides) and `# text_fi`/`# text_ru`/`# text_orig`
        # (not whitelisted — declared coarseness, the parser's list).
        "erzya-jr" => {
          repo: "https://github.com/UniversalDependencies/UD_Erzya-JR",
          language: "myv", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        "moksha-jr" => {
          repo: "https://github.com/UniversalDependencies/UD_Moksha-JR",
          language: "mdf", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # Komi-Zyrian — Lattice (written standard Komi; the README names
        # each source with its year, 1927–2005, several via Fenno-Ugrica;
        # 676 sentences / 8,220 words) and IKDP (spoken Izhma Komi, 214 / 2,309); Komi-
        # Permyak — UH (fiction, 140 / 1,151). Language kpv/koi.
        "komi-zyrian-lattice" => {
          repo: "https://github.com/UniversalDependencies/UD_Komi_Zyrian-Lattice",
          language: "kpv", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        "komi-zyrian-ikdp" => {
          repo: "https://github.com/UniversalDependencies/UD_Komi_Zyrian-IKDP",
          language: "kpv", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        "komi-permyak-uh" => {
          repo: "https://github.com/UniversalDependencies/UD_Komi_Permyak-UH",
          language: "koi", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # Tundra Nenets — Tundra (Bona, Guillaume, Kahane, Miletić, Mus,
        # Zeman): semi-spontaneous speech of one Yamal-dialect speaker,
        # recorded in Moscow in 2017, transcribed in the standard Cyrillic
        # orthography; 170 sentences /
        # 1,272 words, test only; every block carries `# translit` (rides
        # "translit"), `# text_en` (rides) and `# doc_title` (rides as
        # "title"). Language `yrk`.
        "nenets-tundra" => {
          repo: "https://github.com/UniversalDependencies/UD_Nenets-Tundra",
          language: "yrk", license: "CC BY-SA 4.0", license_class: "attribution"
        },
        # Japanese — Modern (Omura, Asahara, Takahashi; NINJAL): six articles
        # of the Meiroku zasshi (1874–1875) from NINJAL's Corpus of
        # Historical Japanese (README: "the sentences from CHJ Meiji Era /
        # Taishō Era Series I: Magazines - Meiroku Zasshi samples"), the
        # BCCWJ-DepPara annotation converted to UD — lemmas, UPOS and
        # relations "converted from manual", XPOS (the UniDic POS) "manual
        # native". stats.xml: 822 sentences / 14,494 words, test only; the
        # sent_id names the article (1-o_yo-1 … 6-o_yo-93). Last data change
        # at the r2.4 tag (2019); master is that tree plus eval.log commits.
        # README.txt only (the TDT shape). LICENSE.txt "Creative Commons
        # Attribution-NonCommercial-NoDerivs 3.0 Unported" + README metadata
        # "License: CC BY-NC-ND 3.0" → nc (the TraCES BY-NC-ND precedent:
        # held verbatim, never redistributed). Language: UD's `ja` carried as
        # the registry anchor `jpn` (the stage, jpn:mod, is the override in
        # config/lect_overrides.yml).
        "japanese-modern" => {
          repo: "https://github.com/UniversalDependencies/UD_Japanese-Modern",
          language: "jpn", license: "CC BY-NC-ND 3.0", license_class: "nc"
        }
      }.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "ud",
        name: "Universal Dependencies treebanks",
        license: "CC BY-NC-SA (varies per treebank — see per-repo LICENSE)",
        license_class: "nc",
        upstream_url: "https://github.com/UniversalDependencies",
        parser_family: "conllu"
      )

      # A treebank row's `drafts:` folder holds content upstream keeps out of
      # its release (DipSGG's not-to-release/) — minted with this mark.
      DRAFT_STATUS = "draft-unproofed"

      # A treebank README's machine-readable genre line (#readme_genres).
      GENRE_LINE = /\AGenre:\s*(.+?)\s*\z/

      def self.manifest
        MANIFEST
      end

      # P5-3: UD is one git repo per treebank, so the remote health probe must
      # ls-remote each (the manifest URL is the GitHub org, not a repo). Ordered
      # by TREEBANKS so the probe output is stable.
      def self.upstream_repo_urls
        TREEBANKS.values.map { |treebank| treebank[:repo] }
      end

      # P33-3: the Kyoto treebank names its source texts by Kanripo id in
      # its own `# newdoc id` lines (KR1h0004_001 = 論語 book 1) — the
      # crosswalk producer re-derives treebank↔kanripo kind=reference
      # edges from the canonical conllu files after every sync (the P32-6
      # canonical-file producer seam; see KyotoKanripoCrosswalk).
      def self.reference_edges? = true

      def self.reference_producer(catalog:, journal:)
        KyotoKanripoCrosswalk.new(catalog: catalog, journal: journal)
      end

      # Walk <workdir>/<treebank-slug>/*.conllu (sorted), one DocumentRef per
      # file. Subdirectories not in TREEBANKS are skipped silently (forward
      # compatibility — a new treebank on disk without a code entry is ignored,
      # not an error). Returns an Enumerator when called without a block.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        document_refs(workdir).each(&block)
      end

      # Delegate to the ConlluParser with the urn/language/title/license
      # override discover resolved from the treebank layout. The override is a
      # discover→parse hint carried in the ref metadata (nil for the legacy
      # treebanks, which then inherit the source's nc class).
      def parse(document_ref)
        ConlluParser.new.parse(
          document_ref.path,
          urn: document_ref.id,
          language: document_ref.metadata["language"],
          title: document_ref.metadata["title"],
          license_override: document_ref.metadata["license_class"],
          metadata: document_metadata(document_ref),
          sentence_comments: true
        )
      end

      # Clone or non-destructively pull each in-scope treebank into
      # <workdir>/<slug> via the shared Nabu::GitFetch phases (P5-2), then
      # return a single Nabu::FetchReport pinning the last treebank's HEAD,
      # with the full per-repo sha summary (and any attic activity) in notes.
      #
      # The two-phase choreography matters here: ALL repos are prepared
      # (objects fetched, tree untouched) and the mass-deletion breaker sees
      # the deletions of the whole SET before ANY repo merges — so a trip
      # caused by the last treebank leaves the first one byte-unchanged too.
      # Upstream-deleted files are atticked under the source-level attic,
      # <workdir>/.attic/<slug>/<file>, preserving the exact relative shape
      # discover walks. No network in tests: exercised against local fixture
      # git repos. Any Shell failure aborts the sync as Nabu::FetchError; a
      # tripped breaker as Nabu::SyncAborted (+force+ overrides).
      def fetch(workdir, progress: nil, force: false)
        pulls = git_pulls(workdir, progress)
        pulls.each_value(&:prepare!)
        guard_mass_deletion!(workdir, pulls.values.flat_map(&:doomed_paths), force: force)
        pulls.each_value(&:complete!)
        shas = pulls.transform_values(&:head_sha)
        Nabu::FetchReport.new(sha: shas.values.last, fetched_at: Time.now,
                              notes: fetch_notes(shas, pulls), repos: repo_pins(shas))
      rescue Nabu::Shell::Error => e
        raise Nabu::FetchError, "ud fetch failed into #{workdir}: #{e.message}"
      end

      private

      # The repo URL for a treebank slug. Split out so fetch tests can point a
      # subclass/singleton at a local git tmpdir (as the Perseus tests do).
      def repo_url(slug)
        TREEBANKS.fetch(slug)[:repo]
      end

      def git_pulls(workdir, progress)
        TREEBANKS.keys.to_h do |slug|
          [slug, Nabu::GitFetch.new(
            repo_url: repo_url(slug), dir: File.join(workdir, slug),
            attic_dir: File.join(workdir, ATTIC_DIRNAME, slug), progress: progress
          )]
        end
      end

      # { repo_url => head_sha } from the per-slug shas — the FetchReport.repos
      # payload SyncRunner pins into the ledger (P6-3/P7-1). Keyed by the SAME
      # repo_url the remote probe reads from Adapter.upstream_repo_urls, so the
      # pin and the probe line up per repo.
      def repo_pins(shas)
        shas.to_h { |slug, sha| [repo_url(slug), sha] }
      end

      def fetch_notes(shas, pulls)
        notes = shas.map { |slug, sha| "#{slug}=#{sha}" }.join(" ")
        atticked = pulls.values.sum { |pull| pull.atticked.size }
        atticked.positive? ? "#{notes} · atticked #{atticked} upstream-deleted file(s)" : notes
      end

      def document_refs(workdir)
        TREEBANKS.flat_map do |slug, info|
          genres = readme_genres(File.join(workdir, slug))
          released = Dir.glob(File.join(workdir, slug, "*.conllu")).map do |path|
            document_ref(slug, info, path, draft: false, genres: genres)
          end
          drafts = info[:drafts] ? Dir.glob(File.join(workdir, slug, info[:drafts], "*.conllu")) : []
          released + drafts.map { |path| document_ref(slug, info, path, draft: true, genres: genres) }
        end.sort_by(&:id)
      end

      # The treebank README's `Genre:` line (GENRE_LINE) — UD's
      # machine-readable metadata block, present in all 36 held treebanks
      # (census 2026-10-19: "bible fiction nonfiction government",
      # "nonfiction poetry", "grammar-examples" …) — as its space-separated
      # UD genre tags, verbatim. A treebank-level claim, so every document
      # of the treebank carries it ("genres" → the genre facet, config/
      # facet_map.yml). Deliberately NOT kind-folded: a split file mixes
      # whatever the treebank mixes, and a kind over the union would
      # misstate each text. No README (or no line) claims nothing. A few
      # treebanks (Finnish TDT and PUD) ship README.txt instead; it is read
      # only when no README.md exists.
      def readme_genres(treebank_dir)
        path = %w[README.md README.txt].map { |name| File.join(treebank_dir, name) }.find { |file| File.file?(file) }
        return nil unless path

        File.foreach(path, chomp: true) do |line|
          match = GENRE_LINE.match(line) or next
          return match[1].split(/\s+/)
        end
        nil
      end

      def document_ref(slug, info, path, draft:, genres: nil)
        stem = File.basename(path, ".conllu")
        metadata = {
          "language" => info[:language],
          "treebank" => slug,
          "title" => "#{repo_name(info[:repo])} (#{stem}#{', unreleased draft' if draft})"
        }
        # Only the treebanks with a declared override carry the key (P10-4);
        # the legacy ones stay bare so they inherit the source class.
        metadata["license_class"] = info[:license_class] if info[:license_class]
        metadata["genres"] = genres if genres
        if draft
          metadata["edition_status"] = DRAFT_STATUS
          metadata["drafts_dir"] = info[:drafts]
        end
        Nabu::DocumentRef.new(
          source_id: MANIFEST.id, id: "urn:nabu:ud:#{slug}:#{stem}",
          path: File.expand_path(path), metadata: metadata
        )
      end

      # The README genre tags (#readme_genres) plus the draft mark (the
      # skjaervo-khotanese edition_status value), mirrored as an
      # edition_status facet so `nabu show` prints it on the card; a
      # released document of a README-less treebank carries no metadata.
      def document_metadata(document_ref)
        metadata = {}
        genres = document_ref.metadata["genres"]
        metadata["genres"] = genres if genres
        status = document_ref.metadata["edition_status"]
        return metadata unless status

        metadata.merge("edition_status" => status,
                       "facets" => { "edition_status" => { "value" => status,
                                                           "raw" => document_ref.metadata["drafts_dir"] } })
      end

      def repo_name(repo)
        repo.split("/").last
      end
    end
  end
end
