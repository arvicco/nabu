# frozen_string_literal: true

require_relative "feature"
require_relative "actib_anchors_builder"
require_relative "aozora_gaiji_builder"
require_relative "cantigas_builder"
require_relative "cuneiform_senses_builder"
require_relative "char_postings_builder"
require_relative "dictionary_crossrefs_builder"
require_relative "document_dates_builder"
require_relative "form_lemma"
require_relative "grc_form_lemma_builder"
require_relative "hani_fold_builder"
require_relative "hbo_form_lemma_builder"
require_relative "hiero_frequency_builder"
require_relative "kanripo_gaiji_builder"
require_relative "kind_classifications_builder"
require_relative "kyujitai_fold_builder"
require_relative "language_curve_builder"
require_relative "language_dossiers_builder"
require_relative "lect_assignments_builder"
require_relative "lemma_frequencies_builder"
require_relative "meter_builder"
require_relative "non_form_lemma_builder"
require_relative "place_refs_builder"
require_relative "reflex_chains_builder"
require_relative "places_lpf_builder"
require_relative "segmentation_builder"
require_relative "sabellic_loans_builder"
require_relative "sga_form_lemma"
require_relative "script_dossiers_builder"
require_relative "sign_table_builder"
require_relative "unikemet_signs_builder"
require_relative "value_signs_builder"
require_relative "verb_lemma_builder"
require_relative "wylie_fold_builder"

module Nabu
  module DataBuild
    # The languages.csv statics, one entry per language the registered
    # features publish. Verified against the owner's Glottolog cone
    # (canonical/cldf-spine/glottolog/languages.csv, checked 2026-07-28;
    # re-checked 2026-07-29 for P52-3/P52-5): sans1269 = Sanskrit (ISO san),
    # clas1254 = Classical Tibetan (ISO xct), nucl1643 = Japanese (ISO jpn),
    # lati1261 = Latin (ISO lat), anci1242 = Ancient Greek (ISO grc; re-checked
    # 2026-10-17 for grc/form-lemma — still level language, ISO grc).
    # zho is an ISO 639-3 MACROLANGUAGE: Glottolog deliberately assigns
    # macrolanguages no glottocode (the cone carries no row with ISO zho;
    # the nearest node, sini1245 Sinitic, is a family — claiming it would
    # misstate the level), so the static is honestly nil. zho is the same
    # pan-CJK macro tag Nabu's unihan shelf files under
    # (Adapters::Unihan::LANGUAGE).
    # lite1248 = Classical Chinese (ISO lzh), checked 2026-07-29 (P52-4).
    # sume1241 = Sumerian (ISO sux, level: language — an isolate, no
    # family), checked 2026-07-29 (P53-3) against the same cone.
    # oldp1257 = Old Portuguese — Glottolog's languoid for the medieval
    # Galician-Portuguese stage (level: dialect under port1283; Glottolog
    # files historical Romance stages that way, cf. medi1250 Medieval Latin
    # under lati1261), checked 2026-08-02 (P56-2) against the same cone.
    # ISO 639-3 assigns NO code to Old Galician-Portuguese: roa-opt is the
    # BCP 47 collective-tag convention (roa Romance + opt) Wiktionary and
    # Nabu's catalog already use (D55-a), so the ISO static is honestly nil.
    # mul is ISO 639-3's SPECIAL code "Multiple languages" (scope S) — it
    # names content, not a languoid, so Glottolog carries no row for it
    # (checked 2026-08-11 against the same cone: no languages.csv row has
    # ISO639P3code mul) and the glottocode is honestly nil. The
    # cross-language corpus-layer datasets file under mul/ (owner ruling, P73-0).
    LANGUAGES = {
      "jpn" => Language.new(id: "jpn", name: "Japanese", glottocode: "nucl1643", iso639p3: "jpn"),
      "san" => Language.new(id: "san", name: "Sanskrit", glottocode: "sans1269", iso639p3: "san"),
      "xct" => Language.new(id: "xct", name: "Classical Tibetan", glottocode: "clas1254", iso639p3: "xct"),
      "zho" => Language.new(id: "zho", name: "Chinese", glottocode: nil, iso639p3: "zho"),
      "lat" => Language.new(id: "lat", name: "Latin", glottocode: "lati1261", iso639p3: "lat"),
      "grc" => Language.new(id: "grc", name: "Ancient Greek", glottocode: "anci1242", iso639p3: "grc"),
      "lzh" => Language.new(id: "lzh", name: "Classical Chinese", glottocode: "lite1248", iso639p3: "lzh"),
      "sux" => Language.new(id: "sux", name: "Sumerian", glottocode: "sume1241", iso639p3: "sux"),
      "roa-opt" => Language.new(id: "roa-opt", name: "Old Galician-Portuguese",
                                glottocode: "oldp1257", iso639p3: nil),
      "mul" => Language.new(id: "mul", name: "Multiple languages", glottocode: nil, iso639p3: "mul"),
      # egyp1246 = Egyptian (Ancient), ISO egy, level: language — checked
      # 2026-08-11 (P73-9) against the same cone.
      "egy" => Language.new(id: "egy", name: "Egyptian (Ancient)", glottocode: "egyp1246",
                            iso639p3: "egy"),
      # oldi1245 carries ISO sga, level: language — Glottolog's name is
      # "Early Irish" (its 8–9th c. Old Irish stage, oldi1246, is a dialect
      # beneath it); checked 2026-10-16 against the same cone.
      "sga" => Language.new(id: "sga", name: "Old Irish", glottocode: "oldi1245", iso639p3: "sga"),
      # bibl1238 = Biblical Hebrew — checked 2026-10-16 against the same
      # cone: level dialect under anci1244 (Ancient Hebrew, the languoid
      # carrying ISO hbo), Closest_ISO369P3code hbo. The WLC is exactly
      # Biblical Hebrew, so the precise node is claimed (the oldp1257
      # dialect-level precedent) while the ID/ISO stay Nabu's hbo code.
      "hbo" => Language.new(id: "hbo", name: "Biblical Hebrew", glottocode: "bibl1238", iso639p3: "hbo"),
      # oldn1244 = Old Norse — checked 2026-10-17 against the same cone:
      # level language, ISO non, with Old West Norse (oldw1240) and Old
      # East Norse (olde1240) as dialects beneath it. Old Swedish
      # (olds1252) and Old Danish (oldd1239) sit under swed1254/dani1285,
      # NOT under oldn1244 — the scope line non/form-lemma draws.
      "non" => Language.new(id: "non", name: "Old Norse", glottocode: "oldn1244", iso639p3: "non")
    }.freeze

    # The explicit feature census (no discovery magic — the sources.yml
    # doctrine). The rail landed first (P50-W1) with every feature :planned;
    # builder packets flip their feature to :available as each builder lands
    # (P50-W2 san/form-lemma, P50-W3 xct/wylie-fold, P50-W4 xct/verb-lemma,
    # P51-W5 xct/segmentation, P52-3 zho/hani-fold + jpn/aozora-gaiji,
    # P53-3 sux/value-signs, P55-4 xct/actib-anchors, P56-2
    # roa-opt/cantigas), and
    # `nabu data build` refuses the still-planned politely. The doc table in
    # docs/nabu-data.md is drift-guarded against this list.
    REGISTRY = [
      Feature.new(
        slug: "san/form-lemma", language: LANGUAGES.fetch("san"),
        title: "Sanskrit form→lemma table derived from DCS gold annotations",
        status: :available, tier: "gold-derived", anchoring: "none",
        inputs: ["dcs"], canonical_cones: ["dcs"], builder: FormLemma,
        rationale: "Bridges inflected surface forms (and unsandhied padapāṭha forms) to lemmas " \
                   "using only human-annotated gold data — powers dictionary-headword lookup for " \
                   "query expansion (the successor to Nabu's rule-generated Sanskrit stem variants).",
        maintenance: "re-derive after each dcs sync (upstream updates infrequently); mechanical, " \
                     "no review needed beyond spot-checks"
      ),
      Feature.new(
        slug: "xct/wylie-fold", language: LANGUAGES.fetch("xct"),
        title: "Tibetan script ↔ EWTS (Wylie) neutralization rule table",
        status: :available, tier: "gold", anchoring: "none",
        inputs: [], canonical_cones: [], # own authorship + Unicode character data
        rationale: "A hand-curated transliteration rule table letting Tibetan-script and " \
                   "Wylie-romanized text meet in one query space — doubles as the source for " \
                   "Nabu's generated Tibetan transcoder module.",
        maintenance: "on rule corrections only; each change re-derives the Tibetan shelves " \
                     "(fold modules are fingerprinted derivation inputs)",
        builder: WylieFoldBuilder
      ),
      Feature.new(
        slug: "xct/verb-lemma", language: LANGUAGES.fetch("xct"),
        title: "Tibetan verb stem → paradigm-lemma map (from the Tibetan Verb Database)",
        status: :available, tier: "gold-derived", anchoring: "none",
        inputs: ["tibetan-verbs"], canonical_cones: ["tibetan-verbs"],
        rationale: "Maps the 2,491 TVD stem tuples (present/past/future/imperative, grammarians' " \
                   "disagreements kept uncollapsed) to a paradigm lemma, enabling verb-form-aware " \
                   "lookup across Classical Tibetan. The table half only: the anchored layer over " \
                   "the canon is deferred behind xct/segmentation.",
        maintenance: "re-derive after tibetan-verbs sync; upstream is stable (CC0)",
        builder: VerbLemmaBuilder
      ),
      Feature.new(
        slug: "xct/segmentation", language: LANGUAGES.fetch("xct"),
        title: "Segmented Classical Tibetan, curated slice (eval'd against SOAS gold)",
        status: :available, tier: "silver", anchoring: "passage-urn",
        inputs: %w[derge-kangyur soas-tibetan], canonical_cones: %w[derge-kangyur soas-tibetan],
        rationale: "Tsheg-bar/word segmentation over a curated Derge slice with the segmenter's " \
                   "error rate measured against the SOAS gold corpus and published in-band — the " \
                   "calibration ground for any full-canon layer.",
        maintenance: "re-derive on canonical text revisions or segmenter upgrades; each release " \
                     "republishes the eval number",
        builder: SegmentationBuilder
      ),
      Feature.new(
        slug: "zho/hani-fold", language: LANGUAGES.fetch("zho"),
        title: "Han traditional↔simplified↔z-variant fold table (from Unihan)",
        # gold-DERIVED, not gold: a mechanical, deterministic resolution of
        # upstream-declared variant relations — the xct/verb-lemma posture;
        # "gold" stays reserved for own-authored/hand-curated tables.
        status: :available, tier: "gold-derived", anchoring: "none",
        inputs: ["unihan"], canonical_cones: ["unihan"], builder: HaniFoldBuilder,
        rationale: "The 6,050-pair Han fold resolved conservatively from Unihan's declared " \
                   "kTraditionalVariant/kSimplifiedVariant/kZVariant relations — the table that " \
                   "lets simplified-script queries reach the traditional-script canon " \
                   "(kanripo/cbeta), the same resolution `rake fold:hani` compiles into Nabu::Hani; " \
                   "every ambiguous fold is refused and published per-row with its reason, " \
                   "because the refusal census IS the curation.",
        maintenance: "re-derive after each unihan sync (upstream /latest/ moves at annual Unicode " \
                     "releases); a changed table also re-derives Nabu's own Han fold via " \
                     "`rake fold:hani` — the conventions §9 rebuild caveat applies"
      ),
      Feature.new(
        slug: "jpn/aozora-gaiji", language: LANGUAGES.fetch("jpn"),
        title: "Aozora Bunko gaiji composition census with derived IDS lane",
        # No inputs/cones: the checked-in census TSV is the source of truth
        # (the wylie-fold precedent — the recipe embeds its sha256); the
        # corpus linkage is provenance, not a cone. See AozoraGaijiBuilder.
        status: :available, tier: "gold", anchoring: "none",
        inputs: [], canonical_cones: [], builder: AozoraGaijiBuilder,
        rationale: "The census of composition formulas Aozora Bunko transcribers wrote for glyphs " \
                   "Unicode cannot encode (582 distinct formulas, 1,129 occurrences at the " \
                   "2026-07-22 snapshot), each with its occurrence count and resolution status, " \
                   "plus the 244-entry IDS lane a conservative structural grammar can prove — " \
                   "refusals classified per formula, never guessed: the gaiji display-honesty " \
                   "ladder, published.",
        maintenance: "re-census on the owner's schedule as the corpus grows (the checked-in TSV " \
                     "header carries the snapshot provenance); each re-census re-fingerprints the " \
                     "dataset through the recipe's embedded sha256"
      ),
      Feature.new(
        slug: "lat/sabellic-loans", language: LANGUAGES.fetch("lat"),
        title: "Sabellic → Latin loanword table (en.wiktionary curation)",
        status: :available, tier: "gold", license: "CC-BY-SA-4.0", anchoring: "none",
        inputs: [], canonical_cones: [], # own curation: config/sabellic_loans.yml
        rationale: "Flattens the hand-curated Sabellic (Oscan/Umbrian/Sabine) → Latin loan rows — " \
                   "85 Latin lemmas with borrowed/derived relation flags and the Old Italic etyma " \
                   "en.wiktionary cites — into one reusable table; the same curation powers Nabu's " \
                   "sabellic-osc/xum/sbv dictionary shelves and their loan-flagged etymology edges. " \
                   "CC BY-SA (the Wiktionary share-alike grant — owner ruling D51-a).",
        maintenance: "on re-curation of config/sabellic_loans.yml only (a deliberate repo change, " \
                     "not a sync); each curation change re-fingerprints the dataset via the " \
                     "recipe's embedded file sha",
        builder: SabellicLoansBuilder
      ),
      Feature.new(
        slug: "grc/meter", language: LANGUAGES.fetch("grc"),
        title: "Greek metrical scansions (Hypotactic) anchored to Perseus CTS passages",
        status: :available, tier: "gold-derived", anchoring: "passage-urn",
        # The anchor corpora are DECLARED inputs on purpose: Passage_SHA256
        # anchors are only honest against the perseus-greek / first1k-greek
        # trees the catalog last ingested, so the stale-ingest guard must
        # cover all three cones. No BY-SA text enters the dataset —
        # Primary_Text is Hypotactic's own CC BY bytes (MeterBuilder's
        # class note); the corpora contribute URNs and shas, which are facts.
        inputs: %w[hypotactic perseus-greek first1k-greek],
        canonical_cones: %w[hypotactic perseus-greek first1k-greek],
        rationale: "Publishes D. Chamberlain's Hypotactic scansions (CC BY 4.0) as rows citable " \
                   "at urn:cts:greekLit grain: upstream has no citation scheme (work = filename, " \
                   "line = file order), so the URN + Passage_SHA256 anchoring Nabu derives by " \
                   "exact folded-text match IS the added value — with the matched/unmatched " \
                   "census published in-band and the row text taken from Hypotactic's own bytes, " \
                   "never the CC BY-SA Perseus text.",
        maintenance: "re-derive after hypotactic / perseus-greek / first1k-greek syncs (the " \
                     "stale-ingest guard enforces freshness); each release republishes the " \
                     "resolution census in nabu.eval",
        builder: MeterBuilder
      ),
      Feature.new(
        slug: "jpn/kyujitai-fold", language: LANGUAGES.fetch("jpn"),
        title: "Japanese kyūjitai↔shinjitai reform-pair census (Unihan jinmeiyō + KANJIDIC2 jōyō lanes)",
        status: :available, tier: "gold", license: "CC-BY-SA-4.0", anchoring: "none",
        inputs: %w[unihan edrdg], canonical_cones: %w[unihan edrdg], builder: KyujitaiFoldBuilder,
        rationale: "The two-lane old↔new kanji pair table (Unihan kJinmeiyoKanji reform pairs + " \
                   "KANJIDIC2 jōyō-target variant edges, reform merges admitted, refusals censused) " \
                   "rendered through the same resolution seam `rake fold:jpn` compiles into Nabu::Jpn " \
                   "— one seam, two consumers. BY-SA: the load-bearing KANJIDIC2 lane is EDRDG " \
                   "share-alike (CC BY-SA 4.0).",
        maintenance: "re-derive after each unihan/edrdg sync (EDRDG rebuilds nightly, Unihan " \
                     "annually); regenerate together with `rake fold:jpn` so the shipped fold " \
                     "module and the dataset never drift"
      ),
      Feature.new(
        slug: "lzh/kanripo-gaiji", language: LANGUAGES.fetch("lzh"),
        title: "Kanripo gaiji display ladder — faithful/IDS/substitute resolutions for &KR…; references",
        status: :available, tier: "gold", license: "CC-BY-SA-4.0", anchoring: "none",
        inputs: [], canonical_cones: [], # own curation over KR-Gaiji, pinned to the charlist commit
        rationale: "The hand-curated resolution ladder for the Kanseki Repository's not-yet-encoded " \
                   "character references (427 faithful codepoints, 562 labeled substitutes, the IDS " \
                   "lane empty by census, everything else an honest ⬚ placeholder) — the same three " \
                   "TSVs Nabu's `--display reading` mode loads for lzh kanripo passages. BY-SA: " \
                   "curated from KR-Gaiji's charlist under the kanripo org grant (CC BY-SA 4.0).",
        maintenance: "re-curate by hand after a `nabu sync kr-gaiji` advances charlist.org.txt (the " \
                     "P38-1 procedure); the curation is pinned to the charlist commit its file " \
                     "headers record, deliberately never auto-derived",
        builder: KanripoGaijiBuilder
      ),
      Feature.new(
        slug: "sux/value-signs", language: LANGUAGES.fetch("sux"),
        title: "Cuneiform value→sign table from the Oracc Sign List (readings, codepoints, concordances)",
        # GOLD: the OSL is the field's hand-curated sign registry (Veldhuis &
        # Tinney), and this build is a lossless flattening of its curation.
        status: :available, tier: "gold", anchoring: "none",
        inputs: ["osl"], canonical_cones: ["osl"], builder: ValueSignsBuilder,
        rationale: "Flattens the Oracc Sign List (ex-OGSL, Veldhuis & Tinney, CC0 — the field's " \
                   "hand-curated sign registry) to one row per (value, sign) pair — OSL-spelled " \
                   "readings with stable @oid interop keys, Unicode codepoints (absence kept " \
                   "honest), value-level deprecation flags and in-band ambiguity, plus " \
                   "signs.csv/concordances.csv sidecars (variant forms, MZL/LAK/ABZL print-list " \
                   "numbers) — the table that upgrades Edubba's frequency instrument from " \
                   "value-counts to true sign-counts. The slug leads sux (Sumerian); the ~55 " \
                   "%akk-qualified readings ride the Language_Qualifier column — the scope call " \
                   "is stated in the dataset README.",
        maintenance: "re-derive after each `nabu sync osl` (rolling master, no tags — a re-sync " \
                     "is an owner call; the stale-ingest guard enforces freshness); mechanical, " \
                     "no review needed beyond spot-checks"
      ),
      Feature.new(
        slug: "xct/actib-anchors", language: LANGUAGES.fetch("xct"),
        title: "ACTib ↔ Derge Kangyur anchor table (stable anchors for the segmented eKangyur)",
        # gold-DERIVED about the MAPPING only: the anchor derivation is
        # deterministic and its quality is measured in-band (nabu.eval);
        # ACTib's own seg/POS layers stay labeled automatic upstream.
        status: :available, tier: "gold-derived", anchoring: "urn+sha",
        inputs: %w[derge-kangyur actib], canonical_cones: %w[derge-kangyur actib],
        builder: ActibAnchorsBuilder,
        rationale: "nabu-data's first re-publication: ACTib's known weakness is that its seg/POS " \
                   "layers carry no stable anchors into their source etexts (an upstream update " \
                   "orphans the whole layer — the concept doc's prior-art verdict), so this " \
                   "dataset publishes the anchor table that fixes it — one row per derge-kangyur " \
                   "passage tying URN + Passage_SHA256 to ACTib's (volume, page, line), with the " \
                   "measured match census as the in-band eval and the near/partial divergences " \
                   "republished as a proofreading table. The mapping is deterministic and " \
                   "measured (gold-derived); ACTib's own annotation layers stay labeled " \
                   "automatic upstream, and their 800 MB content is never republished — " \
                   "consumers join the DOI-cited Zenodo artifact on the anchor key.",
        maintenance: "re-derive after a derge-kangyur or actib re-sync (the stale-ingest guard " \
                     "enforces freshness); every build re-measures the anchoring census into " \
                     "nabu.eval"
      ),
      Feature.new(
        slug: "roa-opt/cantigas", language: LANGUAGES.fetch("roa-opt"),
        title: "Cantigas Medievais Galego-Portuguesas — the Littera edition as structured tables " \
               "(verse lines, cantigas, authors, cancioneiro concordance)",
        # GOLD: a faithful structured projection of the field's critical
        # edition, published under the coordinator's written grant — the
        # curation is Littera's, carried losslessly.
        status: :available, tier: "gold", anchoring: "urn+sha",
        inputs: ["cantigas"], canonical_cones: ["cantigas"], builder: CantigasBuilder,
        rationale: "The first full-corpus re-publication: the complete secular lyric of medieval " \
                   "Galician-Portuguese — ~1,680 cantigas, ~34K verse lines from the three great " \
                   "cancioneiros — projected from the Littera critical edition " \
                   "(cantigas.fcsh.unl.pt) into the corpus's first machine-readable form (the " \
                   "scholarly database is superb and browser-only: no TEI, no export), under the " \
                   "coordinator's written any-use grant of 2026-07-27 with the project's own citation " \
                   "format riding every file — verse lines anchored urn+sha into the catalog, the " \
                   "cantiga/author registries, and the corpus-wide cancioneiro concordance parsed " \
                   "from the edition's manuscript sigla, with the citation-fidelity census " \
                   "(printed-number confirmations, refrain gaps, empty lines, the unattributed " \
                   "page) published in-band as nabu.eval.",
        maintenance: "re-derive after a cantigas re-sync (Littera is a living edition that " \
                     "corrects pages in place; the stale-ingest guard enforces freshness); every " \
                     "build re-derives the citation-fidelity census into nabu.eval"
      ),
      Feature.new(
        slug: "mul/lect-assignments", language: LANGUAGES.fetch("mul"),
        title: "Per-document historical-stage (lect) assignments across the multilingual catalog",
        # gold-DERIVED about the projection; the per-row basis column IS the
        # tier honesty — rule: rows read upstream period metadata, date-band
        # rows are inference over dates, and the consumer sees which is
        # which (the survey §2.3 posture).
        status: :available, tier: "gold-derived", license: "CC-BY-SA-4.0",
        anchoring: "document-urn",
        # No inputs/cones: the lect journal is the source of truth (the
        # aozora posture) — rows cite documents at URN grain, stable across
        # syncs by the conformance contract, so no cone sha is load-bearing;
        # the recipe embeds the published-slice sha256 instead. Contributing
        # corpora are cited in sources.bib per build.
        inputs: [], canonical_cones: [], builder: LectAssignmentsBuilder,
        rationale: "Publishes the per-document journal behind Nabu's lect facet — every (URN, " \
                   "language-code) → historical-stage assignments (Old vs Neo-Babylonian, Ur III " \
                   "vs OB Sumerian, Vedic vs Classical Sanskrit, ...) with the basis and note " \
                   "in-band per row — the corpus-scale stage stratification no other project " \
                   "publishes; the id grammar and registry are public in nabu-lects (cited). " \
                   "License classes open+attribution only (nc/odbl/research_private slices " \
                   "excluded row-by-row, censused in nabu.eval); CC BY-SA 4.0 — the share-alike " \
                   "carve-out dataset (owner ruling 2026-08-11) carrying the share-alike lanes (edh, aes, ...).",
        maintenance: "re-derive after journal-moving events (a sync wave re-running lect rules, " \
                     "new owner rulings, a rebuild) — the published-slice digest makes an " \
                     "unchanged journal a fingerprint no-op"
      ),
      Feature.new(
        slug: "mul/kind-classifications", language: LANGUAGES.fetch("mul"),
        title: "Per-document kind classifications (the fourth axis) across the multilingual catalog",
        # gold-DERIVED about the fold; the verbatim upstream label per
        # row IS the tier honesty — every fold is checkable against the
        # genre claim it was made from (the kind ruling's preservation invariant, 2026-09-13).
        status: :available, tier: "gold-derived", license: "CC-BY-SA-4.0",
        anchoring: "document-urn",
        # The catalog kind projection is the source of truth at URN grain
        # (the lect-assignments posture); the ruled class list and the
        # per-source folds are Nabu config, cited by the recipe; the
        # recipe embeds the published-slice sha256.
        inputs: [], canonical_cones: [], builder: KindClassificationsBuilder,
        rationale: "Publishes the classification layer behind Nabu's kind axis (owner-ruled " \
                   "2026-09-13, restructured 2026-09-18) — " \
                   "per-document ruled class paths (a 21-family cross-corpus list with named " \
                   "sub-classes: funerary/epitaph, literary/poetry, divination/extispicy, ...), " \
                   "multi-label as multiple rows, the VERBATIM upstream genre label riding every " \
                   "row so each fold is checkable against its source. The honest `unknown` class " \
                   "publishes; the `unmapped` curation bucket does not (a TODO marker is not a " \
                   "classification). License classes open+attribution only (nc slices excluded " \
                   "row-by-row, censused in nabu.eval); CC BY-SA 4.0 — the share-alike carve-out " \
                   "(owner ruling 2026-08-11) carrying the share-alike lanes.",
        maintenance: "re-derive after classification-moving events (new kind_map folds, a class " \
                     "tree change, a re-projection) — the published-slice digest makes an " \
                     "unchanged projection a fingerprint no-op"
      ),
      Feature.new(
        slug: "mul/cuneiform-senses", language: LANGUAGES.fetch("mul"),
        title: "Cuneiform sense glosses from Wiktionary (Sumerian, Akkadian, Hittite)",
        # gold: verbatim upstream republication (the aozora-gaiji
        # posture) — every gloss is Wiktionary's own text, anchored by
        # the shelf entry URN it was published from.
        status: :available, tier: "gold", license: "CC-BY-SA-4.0",
        anchoring: "entry-urn",
        # Declared inputs WITH cones (unlike the catalog-projection mul/
        # datasets): the rows republish upstream shelf content, so the
        # stale-ingest guard is load-bearing.
        inputs: %w[wiktionary-sux wiktionary-akk wiktionary-hit],
        canonical_cones: %w[wiktionary-sux wiktionary-akk wiktionary-hit],
        builder: CuneiformSensesBuilder,
        rationale: "The BY-SA sense-lane sidecar the P73 sign-table deliberately deferred so " \
                   "its core could stay CC-BY: Wiktionary's sense glosses for the cuneiform " \
                   "languages (via the kaikki.org extraction), one row per sense — headword, " \
                   "language, POS, verbatim gloss, entry URN. Sign lists and attestation " \
                   "counts live in sux/sign-table (CC-BY); the share-alike senses live here, " \
                   "so neither license contaminates the other.",
        maintenance: "re-derive after a kaikki shelf re-sync (owner-fired upstream refreshes; " \
                     "the stale-ingest guard enforces freshness)"
      ),
      Feature.new(
        slug: "mul/place-refs", language: LANGUAGES.fetch("mul"),
        title: "Per-document place references across the multilingual catalog, gazetteer-ready",
        # gold-DERIVED: the claims are upstream assertions and registry
        # decisions carried mechanically; the per-row Basis column says
        # which is which (the survey §2.1 posture).
        status: :available, tier: "gold-derived", license: "CC-BY-SA-4.0",
        anchoring: "document-urn",
        # nabu-places is the ONE declared input: the Basis column cites its
        # decisions, so its cone sha rides the manifest and the stale-ingest
        # guard covers it. The doc→name pairs come from the catalog at URN
        # grain (the lect-assignments posture) — the recipe embeds the
        # published-slice sha256.
        inputs: ["nabu-places"], canonical_cones: ["nabu-places"], builder: PlaceRefsBuilder,
        rationale: "Publishes the compiled doc→place projection behind Nabu's places desk — " \
                   "one row per (URN, claim), every historical ref spelling (verbatim upstream " \
                   "URLs, multi-URL fields, namespaced mints) folded to clean namespace:id form " \
                   "(pleiades:, tm:, geonames:, cigs:, np:) ready to join gazetteer geometry, " \
                   "with the verbatim upstream name and the Basis (upstream-asserted vs " \
                   "nabu-places-applied) in-band per row. License classes open+attribution only " \
                   "(the iip nc slice excluded row-by-row, censused in nabu.eval); CC BY-SA 4.0 " \
                   "— the share-alike carve-out of 2026-08-11 (edh/aes/elephantine/ceipom share-alike lanes and the " \
                   "conservative tm:-index inheritance ride inside it).",
        maintenance: "re-derive after place-moving events (a sync wave, a nabu-places registry " \
                     "sync + apply, a rebuild) — the published-slice digest makes an unchanged " \
                     "projection a fingerprint no-op"
      ),
      Feature.new(
        slug: "mul/places-lpf", language: LANGUAGES.fetch("mul"),
        title: "Referenced places as Linked Places Format v1.3 + LP-TSV (the gazetteer-exchange shape)",
        # gold-DERIVED: a mechanical projection of held index/crosswalk/axis
        # data into the LPF shape; the fclass keyword mapping is the one
        # interpretive move and its unmapped remainder is censused in-band.
        status: :available, tier: "gold-derived", license: "CC-BY-SA-4.0",
        anchoring: "none",
        # The gazetteer cones ARE load-bearing here (titles and coordinates
        # republish from place_index), so all three ride the manifest under
        # the stale-ingest guard.
        inputs: %w[pleiades trismegistos cigs],
        canonical_cones: %w[pleiades trismegistos cigs], builder: PlacesLpfBuilder,
        rationale: "Publishes every place the catalog's documents reference as an LPF v1.3 " \
                   "FeatureCollection plus the LP-TSV v0.5 upload table (the World Historical " \
                   "Gazetteer's intake shapes): one Feature per claim (merging identities is " \
                   "entity resolution — the crosswalk rides as closeMatch links instead), " \
                   "attested spellings cited to their corpora, titles/coordinates from " \
                   "place_index (never invented), when-spans aggregated from document dates. " \
                   "The P69-2 GeoNames rider resolved NOT WANTED (recorded in the builder): " \
                   "geonames claims publish at document grain in mul/place-refs. CC BY-SA 4.0 " \
                   "— the TM lane's share-alike inheritance (owner ruling 2026-08-11).",
        maintenance: "re-derive after gazetteer syncs (pleiades/trismegistos/cigs — the " \
                     "stale-ingest guard enforces freshness) or place-moving catalog events; " \
                     "the collection digest in the recipe makes an unchanged projection a " \
                     "fingerprint no-op"
      ),
      Feature.new(
        slug: "mul/document-dates", language: LANGUAGES.fetch("mul"),
        title: "Normalized document datings across the multilingual catalog, verbatim raw in-band",
        # gold-DERIVED: upstream-structured bounds carried mechanically
        # alongside band-inferred ones; Precision and Date_Raw are the
        # per-row honesty (the survey §2.4 posture).
        status: :available, tier: "gold-derived", license: "CC-BY-SA-4.0",
        anchoring: "document-urn",
        # The catalog dating projection is the source of truth at URN grain
        # (the lect-assignments posture); the recipe embeds the
        # published-slice sha256. The regnal-precision table (owner-ruled 2026-08-11) re-derives in.
        inputs: [], canonical_cones: [], builder: DocumentDatesBuilder,
        rationale: "Publishes the dating layer behind Nabu's timeline — the dated documents " \
                   "as normalized signed year spans (negative = BCE) with the VERBATIM upstream " \
                   "dating string riding every row, so each normalization is checkable against " \
                   "its source, and the class of each date (composition, artifact or print " \
                   "edition) beside it. License classes open+attribution only — the nc slices AND the " \
                   "rundata ODbL lane (a copyleft class of its own) are excluded row-by-row, " \
                   "censused in nabu.eval; CC BY-SA 4.0 — the share-alike carve-out (2026-08-11) carrying the " \
                   "share-alike lanes (edh, tla-hf, aes, ...).",
        maintenance: "re-derive after dating-moving events (sync waves, infer-dates rule " \
                     "changes — the regnal-precision upgrade ruled 2026-08-11 lands here on its next build); the " \
                     "published-slice digest makes an unchanged projection a fingerprint no-op"
      ),
      Feature.new(
        slug: "mul/char-postings", language: LANGUAGES.fetch("mul"),
        title: "Han character × corpus doc-frequency census (the graded-reading substrate)",
        # gold-DERIVED: a mechanical census over ingested corpora — no
        # interpretation, no sampling.
        status: :available, tier: "gold-derived", license: "CC-BY-SA-4.0",
        anchoring: "none",
        # The fulltext census is the source of truth (derived from the
        # whole ingested corpus set — no single cone sha is load-bearing);
        # the recipe embeds the published-slice sha256.
        inputs: [], canonical_cones: [], builder: CharPostingsBuilder,
        rationale: "Publishes the char_postings census behind Nabu's Han cards and graded-" \
                   "reading lane — one row per (character, corpus) with the attesting document " \
                   "count, spanning lzh/jpn/otb/ojp collections (hence mul/ — the naming the " \
                   "survey left TBD, settled here). The Edubba P-1 rider's character half: " \
                   "frequency data any school can consume, derived from Nabu's ingested " \
                   "corpora only (Edubba's own TSVs are NEVER an input — the circularity " \
                   "guard). nc slices (cbeta, ud, e84000, openiti) excluded row-by-row, " \
                   "censused; CC BY-SA 4.0 — the kanripo lane's share-alike grant (owner ruling 2026-08-11).",
        maintenance: "re-derive after CJK-lane syncs (the census rebuilds with the fulltext " \
                     "index); the published-slice digest makes an unchanged census a " \
                     "fingerprint no-op"
      ),
      Feature.new(
        slug: "mul/lemma-frequencies", language: LANGUAGES.fetch("mul"),
        title: "Gold lemma frequencies per language at century grain (the diachronic frequency tables)",
        # gold-DERIVED: a mechanical census over gold (treebank / verified)
        # lemmatization — no sampling, no model output.
        status: :available, tier: "gold-derived", license: "CC-BY-SA-4.0",
        anchoring: "none",
        # The catalog's lemma_rollup is the source of truth (derived from the
        # whole ingested corpus set — no single cone sha is load-bearing);
        # the recipe embeds the published-slice sha256.
        inputs: [], canonical_cones: [], builder: LemmaFrequenciesBuilder,
        rationale: "Frequency tables for the ancient and premodern languages at century grain — " \
                   "frequency dictionaries exist for almost none of these languages, diachronic ones " \
                   "for none. One row per (lemma, language, century, basis, corpus) with passage " \
                   "attestations and attesting documents, projected from the catalog's lemma " \
                   "rollup; the lemma is the folded lookup key, the century the signed index of " \
                   "the document's date-envelope midpoint, undated material in its own row. Scope: " \
                   "GOLD lemmatization only (treebank / verified annotation) — the silver grade " \
                   "is skipped and censused, and silver-estimate datings fold into undated (an " \
                   "estimate is never published). License screening row-by-row: open+attribution " \
                   "classes only — nc, ODbL and research_private sources are excluded and censused " \
                   "(rows and occurrences per class) in nabu.eval, so no screened contribution can " \
                   "hide in an integer; CC BY-SA 4.0 — the share-alike carve-out carrying the " \
                   "share-alike lanes (aes, tla-hf, menota, glaux, ...).",
        maintenance: "re-derive after lemma-moving events (sync waves of treebank/annotated " \
                     "sources, a rebuild or builders:refresh re-projecting the rollup); the " \
                     "published-slice digest makes an unchanged slice a fingerprint no-op"
      ),
      Feature.new(
        slug: "mul/language-curve", language: LANGUAGES.fetch("mul"),
        title: "Documents and passages per language × century × corpus (the attestation census)",
        # gold-DERIVED: a mechanical count over the held catalog.
        status: :available, tier: "gold-derived", license: "CC-BY-SA-4.0",
        anchoring: "none",
        # The catalog's language_curve rollup is the source of truth; the
        # recipe embeds the published-slice sha256.
        inputs: [], canonical_cones: [], builder: LanguageCurveBuilder,
        rationale: "The library-wide diachronic attestation census — the rise-and-fall table: " \
                   "live documents and passages per (language, century, basis, corpus), " \
                   "projected from the catalog's language curve rollup; the century is the " \
                   "signed index of the document's date-envelope midpoint, undated material " \
                   "in its own row, silver-estimate datings folded into undated. License " \
                   "screening row-by-row: open+attribution classes only — nc, ODbL and " \
                   "research_private sources are excluded and censused (rows and passages per " \
                   "class) in nabu.eval; CC BY-SA 4.0 — the share-alike carve-out.",
        maintenance: "re-derive after sync waves, dating-moving events or a rebuild; the " \
                     "published-slice digest makes an unchanged census a fingerprint no-op"
      ),
      Feature.new(
        slug: "mul/language-dossiers", language: LANGUAGES.fetch("mul"),
        title: "Curated language dossiers — the human-written name/family/context per language",
        # CURATED: hand-authored prose, not a mechanical derivation — the
        # honest tier for the overlay layer (owner-ruled 2026-08-28).
        status: :available, tier: "curated", license: "CC-BY-SA-4.0",
        anchoring: "language-code",
        # The local dossier files are the source of truth (own authorship, no
        # canonical cone); the recipe embeds the published-slice sha256.
        inputs: [], canonical_cones: [], builder: LanguageDossiersBuilder,
        rationale: "Fixes the replicability gap the curated dossiers left behind: the hand-" \
                   "authored name/family/context lanes lived only in the originating instance's " \
                   "local/ shelf, so a fresh install saw bare language codes. Published as an " \
                   "overlay (re-consumed via `nabu sync nabu-data`), every install composes the " \
                   "same curated context beneath its live holdings and lect ladder. Only the " \
                   "non-derivable curated layer travels — section accretions (iecor varieties, " \
                   "corpus witnesses, the lect stage ladder) are excluded, each install rebuilds " \
                   "them from its own synced sources. CC BY-SA 4.0: ~71% of the context prose is " \
                   "Wikipedia-derived (share-alike), so the whole dataset inherits it (owner ruling 2026-08-28); " \
                   "the Wikipedia-derived share is censused in nabu.eval, and personal notes ride " \
                   "the private `nabu note` layer, never here.",
        maintenance: "re-derive after curating dossiers (owner front-matter/context edits, the " \
                     "coming `nabu note` language layer); the published-slice digest makes an " \
                     "unchanged dossier corpus a fingerprint no-op"
      ),
      Feature.new(
        slug: "mul/script-dossiers", language: LANGUAGES.fetch("mul"),
        title: "Curated script dossiers — the human-written context per writing system",
        # CURATED: hand-authored prose (own authorship, no Wikipedia text —
        # hence plain CC BY, unlike language-dossiers' inherited BY-SA).
        status: :available, tier: "curated", license: "CC-BY-4.0",
        anchoring: "script-tag",
        # config/script_dossiers.yml is the source of truth (the wylie-fold
        # pattern: git-shared config, dataset = its public mirror); the
        # recipe embeds the published-slice sha256.
        inputs: [], canonical_cones: [], builder: ScriptDossiersBuilder,
        rationale: "The char desk's script layer (P86, owner-ruled): every writing system in the " \
                   "registry's scripts table gets a human-written dossier — what the script " \
                   "IS, and the desk conventions a working library actually uses for it " \
                   "(transliteration surfaces, fold tables, honest gaps). Unlike the language " \
                   "dossiers (curated per-instance in local/), the source of truth is the " \
                   "git-shared config fact file, so every install answers identically and this " \
                   "dataset is the citable public mirror. The suite's drift guard pins dossier " \
                   "tags to the nabu-lects scripts table, so registry mints and dossiers " \
                   "cannot diverge silently.",
        maintenance: "re-derive after editing config/script_dossiers.yml (a new registry " \
                     "script mint forces a dossier via the drift guard); the published-slice " \
                     "digest makes an unchanged table a fingerprint no-op"
      ),
      Feature.new(
        slug: "sux/sign-table", language: LANGUAGES.fetch("sux"),
        title: "Compiled cuneiform sign cards — OSL identity, concordances, attestation counts",
        # gold-DERIVED: a mechanical join of CC0 curation plus a measured
        # counting pass whose scope is stated and censused in-band.
        status: :available, tier: "gold-derived", anchoring: "none",
        inputs: ["osl"], canonical_cones: ["osl"], builder: SignTableBuilder,
        rationale: "The per-sign reference card compiled from what sux/value-signs flattens " \
                   "value-wise: one row per top-level OSL sign with codepoints, every print-" \
                   "list number, the CDLI reading concordance, AND per-source attestation doc-" \
                   "counts over the open cuneiform corpora (cdli/oracc/tlhdig — the Edubba P-1 " \
                   "rider's sign half, true sign-counts at last). Counting scope stated and " \
                   "censused (value/logogram tokens; compounds out); nc lanes (etcsl, ebl) " \
                   "have NO count columns, so no nc contribution can hide in an integer — the " \
                   "lemma_frequencies lesson. Core CC BY 4.0; the Wiktionary/aes BY-SA sense " \
                   "lanes are deliberately deferred to a later sidecar dataset so the core " \
                   "stays BY (survey §2.6).",
        maintenance: "re-derive after `nabu sync osl` or cuneiform-lane syncs (counts move " \
                     "with the catalog); the counts digest in the recipe makes an unchanged " \
                     "state a fingerprint no-op"
      ),
      Feature.new(
        slug: "egy/unikemet-signs", language: LANGUAGES.fetch("egy"),
        title: "The Egyptian sign spine — Unikemet codepoints with Gardiner codes and tool concordances",
        # gold-DERIVED: a lossless verbatim flattening of the Unicode
        # consortium's curated data file.
        status: :available, tier: "gold-derived", anchoring: "none",
        inputs: ["unikemet"], canonical_cones: ["unikemet"], builder: UnikemetSignsBuilder,
        rationale: "Flattens Unikemet.txt to one row per encoded Egyptian hieroglyph — the " \
                   "Gardiner-style kEH_Cat code, the original Hieroglyphica-era kEH_UniK code, " \
                   "core/legacy status, description, functions, sound values, and the JSesh/" \
                   "Hieroglyphica/IFAO concordances every Egyptological tool joins on (the " \
                   "same spine Nabu's hiero card and the Edubba overlay key against). Every " \
                   "cell verbatim; absent tags stay empty. Permissive input (Unicode License " \
                   "V3) → clean CC BY 4.0.",
        maintenance: "re-derive after `nabu sync unikemet` (upstream moves at annual Unicode " \
                     "releases); mechanical, no review needed beyond spot-checks"
      ),
      Feature.new(
        slug: "egy/hiero-frequency", language: LANGUAGES.fetch("egy"),
        title: "Egyptian hieroglyph frequencies — Gardiner codes censused from AES per " \
               "subcorpus, with word-grain and damaged-attestation counts",
        # gold-DERIVED: a mechanical census over TLA gold annotation — no
        # interpretation, no sampling.
        status: :available, tier: "gold-derived", license: "CC-BY-SA-4.0",
        anchoring: "none",
        inputs: %w[aes aed], canonical_cones: [],
        builder: HieroFrequencyBuilder,
        rationale: "The sign-learning survey's P-1 Egyptian half (P77-r17): Gardiner-code " \
                   "token, word and document frequencies censused from AES's per-word " \
                   "hiero_inventar annotations, overall and per subcorpus (frequency is " \
                   "genre-dependent — Pyramid Texts vs Amarna letters vs medical papyri). To " \
                   "the survey's knowledge the first public hieroglyph frequency list anywhere, " \
                   "now at the word grain: Words counts the words attesting a sign (a sign " \
                   "repeated inside one word counts once). The hiero-glyphs.csv sidecar " \
                   "publishes the AED per-glyph census (the catalog's hiero_postings, over the " \
                   "TLA per-text stand-off hieroglyph files): Texts, Signs, Words, and Unclear — " \
                   "the occurrences read inside TEI `<unclear>`, i.e. damage-flagged attestations. " \
                   "Recipe v3 adds the signs AED writes only as a \"Keine Entsprechung in Unicode\" " \
                   "note: Gardiner-coded rows (ID = the code, Codepoint and Glyph empty) after the " \
                   "codepoint rows. Joins egy/unikemet-signs on the Gardiner column and on Codepoint. CC BY-SA " \
                   "4.0 — derived from the AES and AED share-alike grants, the D51-a share-alike " \
                   "carve-out of 2026-08-11 (the char-postings precedent).",
        maintenance: "re-derive after `nabu sync aes` or `nabu sync aed`; the doc-attestation " \
                     "and glyph-census digests in the recipe make an unchanged census a " \
                     "fingerprint no-op"
      ),
      Feature.new(
        slug: "sga/form-lemma", language: LANGUAGES.fetch("sga"),
        title: "Old Irish form→lemma table from two gold editions of the St Gall Priscian glosses",
        # gold-DERIVED, the san/form-lemma posture: a mechanical aggregation
        # of human-annotated tokens plus a measured cross-edition census.
        status: :available, tier: "gold-derived", anchoring: "none",
        inputs: %w[stgall-priscian corph], canonical_cones: %w[stgall-priscian corph],
        builder: SgaFormLemma,
        rationale: "Bridges attested Old Irish forms to their dictionary lemmas from two independent " \
                   "gold annotations of the same St Gall Priscian glosses — the St Gall Priscian " \
                   "Glosses edition v2.1 (Hofman, Moran, Bauer) and CorPH's St Gall text (ChronHib), " \
                   "both MIT — with Edition, homonym index, part of speech and morphological analysis " \
                   "per row. The differentiator is the two-edition agreement census: the editions are " \
                   "joined on the Thesaurus Palaeohibernicus reference, their tokens aligned by folded " \
                   "form, and identical / fold-equal / divergent lemma counts published in nabu.eval, " \
                   "with every divergent pair side by side in divergences.csv — an inter-annotator " \
                   "measurement and a concordance between two lemmatization conventions no single " \
                   "edition can offer.",
        maintenance: "re-derive after a stgall-priscian or corph sync (both upstreams are stable — " \
                     "corph is pinned; the stale-ingest guard enforces freshness); mechanical, every " \
                     "build re-measures the agreement census"
      ),
      Feature.new(
        slug: "hbo/form-lemma", language: LANGUAGES.fetch("hbo"),
        title: "Biblical Hebrew form→lemma table derived from the Open Scriptures Hebrew Bible",
        # gold-DERIVED: a mechanical count over OSHB's complete, edited
        # lemma/morphology layer — the san/form-lemma tier parity.
        status: :available, tier: "gold-derived", anchoring: "none",
        inputs: ["oshb"], canonical_cones: ["oshb"], builder: HboFormLemmaBuilder,
        rationale: "Maps every attested Biblical Hebrew word form of the Westminster Leningrad " \
                   "Codex to its OSHB lemma — the augmented Strong's id verbatim (prefix " \
                   "morphemes slash-joined, homograph letters kept), its content head lemma, and " \
                   "the OSHM morphology code — with attestation counts, plus a per-head-lemma " \
                   "sidecar. OSHB ALONE: the catalog's BHSA Hebrew is CC BY-NC and contributes " \
                   "nothing (the exclusion is censused in the manifest); Aramaic words and qere " \
                   "readings are excluded and censused too. Forms are carried byte-verbatim and " \
                   "never NFC-normalized — hbo is NFC-exempt (the Masoretic mark order is not " \
                   "NFC-stable). OSHB's lemma/morphology layer is CC BY 4.0 over the " \
                   "public-domain WLC text → clean CC BY 4.0.",
        maintenance: "re-derive after `nabu sync oshb` (upstream is a completed digitization " \
                     "with occasional corrections); mechanical, no review needed beyond spot-checks"
      ),
      Feature.new(
        slug: "mul/dictionary-crossrefs", language: LANGUAGES.fetch("mul"),
        title: "The cross-dictionary reference graph — every machine-marked entry→entry pointer",
        # gold-DERIVED: a mechanical projection of the dictionaries' own
        # upstream pointer markup — no inference; an ambiguous pointer
        # stays unresolved, never guessed.
        status: :available, tier: "gold-derived", license: "CC-BY-SA-4.0",
        # Entries are referenced by their catalog URN
        # (urn:nabu:dict:<dictionary>:<upstream entry id>) — stable across
        # rebuilds, unlike the integer row id.
        anchoring: "entry-urn",
        # The catalog's dictionary_crossrefs is the source of truth (derived
        # from every ingested dictionary — no single cone sha is
        # load-bearing); the recipe embeds the published-slice sha256.
        inputs: [], canonical_cones: [], builder: DictionaryCrossrefsBuilder,
        rationale: "The cross-reference estate of Nabu's dictionaries as one queryable graph — no " \
                   "one publishes cross-dictionary link data for these languages. One row per " \
                   "edge: the from-entry (dictionary, stable entry URN, headword), the pointer's " \
                   "kind and verbatim label, the target as the dictionary stores it (display " \
                   "form, folded form, upstream id), and where the target resolved unambiguously " \
                   "the target dictionary and entry URN; an unresolved edge is still an edge and " \
                   "publishes with the target-entry fields empty (both resolution states censused). " \
                   "License screening on BOTH endpoints: an edge publishes only when its own " \
                   "dictionary's source is open/attribution class AND, when resolved, the target " \
                   "entry's dictionary's source is too — an nc endpoint on either side drops the " \
                   "edge, censused per endpoint role and class in nabu.eval; CC BY-SA 4.0 — the " \
                   "share-alike carve-out carrying the share-alike dictionaries (Wiktionary, " \
                   "JMdict, LSJ, AED, ...).",
        maintenance: "re-derive after dictionary-source syncs or a rebuild (the loader's " \
                     "resolution pass re-mints the graph); the published-slice digest makes an " \
                     "unchanged graph a fingerprint no-op"
      ),
      Feature.new(
        slug: "mul/reflex-chains", language: LANGUAGES.fetch("mul"),
        title: "Reconstruction→reflex edges of the held etymological dictionaries, joined to the gold corpus",
        # gold-DERIVED: a mechanical projection of upstream descendant edges
        # plus a stated stored-key equality join — no fuzzy matching.
        status: :available, tier: "gold-derived", license: "CC-BY-SA-4.0",
        anchoring: "none",
        # The catalog crosswalk (dictionary_reflexes) and lemma_rollup are the
        # source of truth (no single cone sha is load-bearing); the recipe
        # embeds the published-slice sha256, attested counts included.
        inputs: [], canonical_cones: [], builder: ReflexChainsBuilder,
        rationale: "Every reconstruction→reflex edge of the held etymological dictionaries (Wiktionary " \
                   "reconstruction shelves, the Tower of Babel databases, IE-CoR, WOLD and smaller " \
                   "lanes) as one table — dictionary, entry headword, the reflex's upstream language " \
                   "code verbatim and its catalog code, the reflex verbatim with romanization and both " \
                   "folded forms, borrowed/uncertain edge flags carried through — plus the join no " \
                   "etymological database publishes: Attested, the gold passage attestations whose " \
                   "folded lemma EQUALS the reflex's folded form (else its folded romanization, the " \
                   "script bridge) under the same catalog language code — the rule Nabu's etym desk " \
                   "resolves at query time, stored-key equality only, no fuzzy or cross-language " \
                   "matching; match/miss censused per language in nabu.eval. License screening " \
                   "row-by-row: open+attribution dictionary sources only — nc dictionaries (derom, mw, " \
                   "edl) are excluded and censused per class and source, and only gold rows of " \
                   "publishable sources count toward Attested; CC BY-SA 4.0 — Wiktionary's share-alike " \
                   "grant dominates (the share-alike carve-out).",
        maintenance: "re-derive after dictionary-shelf syncs (wiktionary-recon, starling, iecor, wold, " \
                     "...) or lemma-moving events (treebank syncs, a rebuild or builders:refresh " \
                     "re-projecting the rollup); the published-slice digest makes an unchanged slice a " \
                     "fingerprint no-op"
      ),
      Feature.new(
        slug: "non/form-lemma", language: LANGUAGES.fetch("non"),
        title: "Old Norse form→lemma table from Menota's lemmatized manuscript transcriptions",
        # gold-DERIVED: a mechanical count over Menota's encoder-assigned
        # lemma + me:msa analyses — the san/form-lemma tier parity.
        status: :available, tier: "gold-derived", license: "CC-BY-SA-4.0", anchoring: "none",
        inputs: ["menota"], canonical_cones: ["menota"], builder: NonFormLemmaBuilder,
        rationale: "Maps every lemmatized word of the Menota archive's Old Icelandic and Old " \
                   "Norwegian manuscripts to its lemma and me:msa morphosyntactic analysis, " \
                   "with attestation counts at each transcription level the word carries — " \
                   "facsimile (the glyphs as written, MUFI characters included), diplomatic " \
                   "(abbreviations expanded, scribal spelling kept) and normalized (standard Old " \
                   "Norse orthography) — the Level column naming which, since dipl-only " \
                   "documents carry lemmatized words with no normalized reading; plus a " \
                   "per-lemma sidecar. A bridge from manuscript spellings to dictionary " \
                   "headwords no single edition offers. Scope is Old Norse as Glottolog bounds " \
                   "it: Old Swedish and Old Danish documents are excluded and censused, as are " \
                   "texts whose own licence is not open. Forms are carried verbatim. Menota is " \
                   "CC BY-SA 4.0 → the dataset is CC BY-SA 4.0 (the D51-a share-alike carve-out).",
        maintenance: "re-derive after `nabu sync menota` (the archive grows as editors deposit " \
                     "new transcriptions); mechanical, no review needed beyond spot-checks"
      ),
      Feature.new(
        slug: "grc/form-lemma", language: LANGUAGES.fetch("grc"),
        title: "Ancient Greek form→lemma table from the GLAUx treebanks, with the hand-annotated " \
               "share counted",
        # SILVER: most of GLAUx is automatic annotation (sources.yml
        # lemma_tier: silver); the Manual_Count column carries the
        # hand-annotated share so the gold slice stays separable.
        status: :available, tier: "silver", license: "CC-BY-SA-4.0", anchoring: "none",
        inputs: ["glaux"], canonical_cones: ["glaux"], builder: GrcFormLemmaBuilder,
        rationale: "Maps every lemmatized Ancient Greek word form of the GLAUx corpus (8th c. BC – " \
                   "4th c. AD, literary and documentary) to its lemma and AGDT 9-place " \
                   "positional tag, with attestation counts, plus a per-lemma sidecar — a " \
                   "corpus-scale form→lemma table spanning a millennium of Greek. SILVER: most of " \
                   "GLAUx is automatic annotation (lemma accuracy ~98.8% per its README), so every " \
                   "row also carries Manual_Count, the attestations from sentences GLAUx marks as " \
                   "hand-annotated, keeping the gold share separable. GLAUx ALONE: the catalog's " \
                   "PROIEL Greek is CC BY-NC-SA and contributes nothing, and GLAUx's own nc texts " \
                   "(NC source texts, PROIEL- and Gorman-annotated trees) are excluded too — both " \
                   "exclusions censused in the manifest. Forms carried verbatim. GLAUx is CC BY-SA " \
                   "→ the dataset is CC BY-SA 4.0 (the D51-a share-alike carve-out).",
        maintenance: "re-derive after `nabu sync glaux` (upstream releases occasionally; a release " \
                     "that re-runs the automatic annotation shifts silver counts); mechanical, " \
                     "spot-check the Manual_Count share"
      )
    ].freeze

    class << self
      # The census the CLI serves — a method, not the bare constant, so tests
      # can swap in a rigged census (the with_config singleton-swap pattern).
      def features = REGISTRY

      # slug -> Feature, nil when unregistered (the CLI words the refusal).
      def feature(slug) = features.find { |feature| feature.slug == slug }
    end
  end
end
