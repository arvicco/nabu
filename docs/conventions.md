# Conventions & Field Notes

Domain knowledge for working on Nabu without a classics or digital-humanities
background. Everything here is load-bearing: each section explains a
convention the codebase enforces, and the trap it exists to avoid.

## 1. Unicode and NFC — one text, one byte sequence

Unicode often provides more than one way to encode what looks like a single
character. The Greek ἄ (alpha + smooth breathing + acute accent) can be:

- **one codepoint** — `U+1F04`, a "precomposed" character, or
- **three codepoints** — plain `α` + combining breathing + combining accent,
  stacked by the font at render time.

They are pixel-identical on screen and completely different bytes underneath.
A byte-level search for one spelling will not find the other; a content hash
of one is not the hash of the other. Ancient-language corpora are the worst
case: polytonic Greek stacks up to three marks per vowel, and digitization
projects made different encoding choices decades apart.

**Normalization** converts all equivalent spellings to one canonical form.
**NFC** (Form C, "composed") prefers the precomposed codepoint — ἄ is always
`U+1F04`. The alternative, NFD ("decomposed"), is equally valid Unicode; NFC
is our pick because most modern sources ship composed and it keeps strings
shorter.

**Nabu's rule: normalize once, at the door.** Adapters call
`Nabu::Normalize.nfc` at the parse boundary; everything inside the system
*refuses* non-NFC text (a `Passage` won't construct with it). Downstream code
gets to assume one text = one byte sequence — which is what makes search,
deduplication, and the loader's changed-content detection trustworthy.

**The one named exception: Biblical Hebrew and Aramaic (P26-3, owner ruling
2026-07-18).** NFC does more than compose — it also *reorders* combining
marks into canonical-combining-class order, and for pointed Hebrew that
rewrites the text: the WLC ships dagesh/shin-dot before the vowel point
(ccc 21/24 vs 10–19), so NFC-normalizing changes the byte sequence of most
pointed words (Ruth 1:1 is the measured pin). Upstream OSHB explicitly warns
against NFC. So `hbo`/`arc` passage text is stored **byte-verbatim**
(`Normalize::NFC_EXEMPT_LANGUAGES`; `Passage` validates UTF-8
well-formedness only for these languages, and the conformance suite asserts
the same seam). One text = one byte sequence still holds *within* the shelf
— the WLC is mark-order-consistent — and the search side is unaffected:
`text_normalized`/query folding pass through NFC + mark strip either way, so
find-ability never depends on the stored byte order. Every other language
keeps the refuse-non-NFC invariant (see architecture §3). Settled so it
never gets re-litigated: **hangul NFC is SAFE for Middle Korean** (P78-4,
verified empirically — archaic conjoining jamo survive NFC byte-identical;
modern-L+V+archaic-T partially composes, losslessly; NFKC would be
destructive and is never used) — `okm` needs NO exemption, and the list
stays hbo/arc only.

**The per-source exception (owner ruling 2026-11-28).** A source whose
licence forbids any change to the text is stored byte-verbatim whatever its
language (`Normalize::NFC_EXEMPT_SOURCES`: `tanzil` — the Tanzil Quran
Text's "CHANGING IT IS NOT ALLOWED" — and `madras-lexicon`, the Madras Tamil
Lexicon, CC BY-NC-ND and held unaltered, whose transliteration writes
combining marks NFC would compose). It names a source, never a language:
the rest of the Arabic and Tamil library keeps NFC. The source is read off
the passage's `urn:nabu:<slug>:` namespace (`Normalize.nfc_exempt_passage?`);
a dictionary entry, which has no URN, is named by its parser
(`DictionaryEntry`'s `source:`), and its display text (headword, gloss,
body) is then kept byte for byte while what the parser reads out of it
(senses, reflexes, cross-references, annotations, the keys) stays NFC.
Search is unaffected, as for hbo/arc (architecture §3).

Related traps worth knowing:

- **Case-mapping can denormalize.** `"ΐ".downcase` and friends can produce
  non-NFC sequences in Greek; any transformation of text must re-normalize
  afterwards (our `text_normalized` does).
- **Homoglyphs.** Latin `o`, Greek `ο`, and Cyrillic `о` are three different
  codepoints that render identically. A corpus that mixed keyboards (common
  in older digitizations) can contain Latin letters inside Greek words. NFC
  does NOT fix this — it's a data-quality issue to watch for in fixtures.
- **The elision apostrophe.** Greek elision (τʼ for τε) appears variously as
  `U+02BC` MODIFIER LETTER APOSTROPHE, `U+2019` RIGHT SINGLE QUOTATION MARK,
  or `U+0027` ASCII apostrophe, depending on the digitizer. Perseus uses
  `U+02BC`. These are *not* unified by NFC either; treat them as upstream
  reality and never "fix" them in canonical data (see §3).
- **Final sigma.** Greek σ becomes ς word-finally — two codepoints for one
  letter, both legitimate. The search form normalizes them to one (§9);
  byte-level tools on the pristine text still see two.

## 2. Citations — how texts without page numbers are addressed

Classical texts predate print, so scholars never cite pages (every edition
paginates differently). Each work carries a traditional logical scheme,
stable for centuries: the *Iliad* by **book.line** ("Il. 1.1"), the New
Testament by **chapter:verse**, Plato by **Stephanus pages** (the page/section
layout of a 1578 print edition, e.g. "Republic 514a" — yes, a Renaissance
book's physical layout became the eternal address space), Aristotle by
**Bekker numbers** (same idea, 1831 edition).

**CTS URNs** (Canonical Text Services) turn those schemes into stable machine
identifiers:

```
urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1
        ───┬──── ───┬── ──┬─── ─────┬─────── ┬─
        namespace  group  work    version   passage
        (Greek lit) (Homer) (Iliad) (Perseus  (book 1,
                                    grc ed. 2) line 1)
```

- `tlg0012` — the *textgroup*, usually an author, numbered per the Thesaurus
  Linguae Graecae catalog (`phi` numbers for Latin, `stoa` for late antique).
- `tlg001` — the *work* within the group.
- `perseus-grc2` — the *version*: which edition of the work, in which
  language. The same line differs between editions; the URN pins exact text.
  The trailing digit is an edition version, **not** part of the language
  (`grc1` vs `grc2` are two Perseus digitizations; prefer the highest).
  Translations are separate versions (`perseus-eng2`) — never confuse a
  translation with its original just because they share group and work ids.
- `1.1` — the passage, in the work's traditional citation scheme.

Each TEI file *declares* its own scheme in the header (`refsDecl`): "cited by
line", or "by chapter, then verse". **Trust the declaration, not the XML
nesting** — files contain structural divisions that are not citation levels
(our Ausonius fixture wraps lines in a section div the scheme ignores).

In Nabu, the URN is a passage's permanent primary key. Sync idempotency,
withdrawal detection, and rebuilds all hinge on URNs never changing — which
is why the conformance suite asserts URN stability across two independent
parses, and why URN minting rules for ad-hoc content are frozen once used
(maintenance doc §5).

## 3. There is no "original text" — editions, witnesses, apparatus

No autograph manuscript of any classical author survives. What survives is
copies of copies (*witnesses*), which disagree. A modern *critical edition*
is one editor's reconstruction: a chosen main text plus a *critical
apparatus* — dense footnotes recording where important witnesses differ
("line 42: θεά in manuscript A, θεᾶς in B and C").

Consequences for Nabu:

- **"Canonical" means "the digitized edition, verbatim".** The canonical
  layer preserves what upstream published, including its typos and encoding
  oddities. Corrections, modernized orthography, "obvious" fixes — all are
  *enrichments*, layered on with provenance, never edits to canonical files
  (CLAUDE.md: "canonical means canonical").
- **Apparatus is preserved but not modeled** in v1 (explicit non-goal):
  TEI marks variants with `<app>`/`<lem>`/`<rdg>` (lemma = editor's choice,
  rdg = variant readings). Our parser currently drops `<note>` and carries a
  TODO for apparatus policy — the likely rule is keep `lem`, drop `rdg`.
- **Two editions of a work are two version URNs**, not a conflict. Never
  dedupe across editions; scholars need to know *whose* text they're reading.
- The ad-hoc pipeline keeps **source images forever** for the same reason:
  a transcription is an interpretation; the photograph is the witness.

## 4. Languages, codes, and scripts

- Language tags are BCP-47 with **ISO 639-3** subtags. The ancient languages
  mostly have their own codes, distinct from their modern descendants:
  `grc` ancient Greek (≠ `el` modern Greek), `lat` Latin, `chu` Old Church
  Slavonic, `got` Gothic, `hit` Hittite, `san` Sanskrit, `sux` Sumerian,
  `akk` Akkadian, `cop` Coptic, `orv` Old East Slavic, `ang` Old English.
  Using `el` for Homer is wrong in the way that matters to every filter.
- **Language ≠ script.** OCS survives in two alphabets (Cyrillic and
  Glagolitic); Sanskrit circulates in Devanagari and in IAST romanization
  (ā, ṛ, ś — Latin letters with diacritics); Gothic has its own script but
  corpora ship it romanized. When script matters, BCP-47 script subtags
  (`chu-Glag`, `san-Latn`) are the tool — our language validation already
  accepts them.
- **Transliteration is not translation.** Cuneiform corpora (ORACC, CDLI)
  ship *transliterations*: sign-by-sign Latin-alphabet renderings
  (`lugal-e`, with superscript determinatives), which are still Sumerian or
  Akkadian, just re-scripted. The ATF format encodes these conventions.
- **Reconstruction pseudo-languages (P14-1):** `sla-pro` (Proto-Slavic),
  `ine-pro` (Proto-Indo-European), `gem-pro` (Proto-Germanic) are NOT ISO
  639-3 — they are English Wiktionary's etymology-language codes, adopted
  verbatim because the reconstruction shelf's crosswalk (the kaikki
  `descendants` trees, architecture §12) speaks them; minting our own would
  break every join. They pass the shape-only tag validation unchanged
  (3-letter primary + `pro` subtag). Reconstructed forms are hypotheses,
  starred by scholarly convention: the store keeps headwords bare (upstream
  reality), display prefixes `*`, and `define *bogъ`/`etym *bogъ` strip a
  leading asterisk on the way in.
- **Word boundaries are editorial.** Ancient Greek was written in *scriptio
  continua* — no spaces, no lowercase, no punctuation. Every space in our
  passages is a modern editor's decision. For scripts where segmentation
  stays unreliable (classical Chinese), the FTS layer plans a trigram
  tokenizer instead of trusting "words" (architecture §5).

## 5. Damaged text — the bracket language of epigraphy

Inscriptions and papyri arrive broken. The **Leiden conventions** encode the
damage state in brackets, and TEI EpiDoc mirrors them; when the Papyri.info
adapter lands, its text will be full of these:

| Notation | TEI | Means |
|---|---|---|
| `[αβγ]` | `<supplied>` | letters lost to damage, restored by the editor |
| `α(βγ)` | `<expan>` | abbreviation in the original, expanded by the editor |
| `⟨αβγ⟩` | `<corr>`/`<supplied reason="omitted">` | editor's correction/insertion |
| `⟦αβγ⟧` | `<del>` | deliberately erased in antiquity (still legible) |
| `αβγ̣` (underdot) | `<unclear>` | traces visible, reading uncertain |
| `[...]` / `lacuna` | `<gap>` | lost text of known/unknown length |

The parser policy question these pose — is restored text "text"? — was
fixed when the Papyri.info adapter landed (P3-6), and it mirrors print
practice: a passage's `text` is what a print edition's main text would
read. Keep `<lem>`, `<reg>`, `<add>`, `<supplied>`, `<unclear>` and
`<expan>` (including its `<ex>` expansions); drop `<rdg>` and `<orig>`
(apparatus, not reading text); render `<del>` inside `⟦…⟧` (reading text
in Leiden — ruled 2026-08-10, below; originally dropped, migrated at P79-3);
every `<gap>` becomes the single
marker `[…]` so a search hit can never match across a lacuna as if the
text were contiguous. Certainty data (gap extents, supplied/unclear letter
counts, hand shifts) lives in per-passage `"leiden"` annotations. The
authoritative, exhaustively documented version of the policy is the
`DdbdpParser` file header (`lib/nabu/adapters/ddbdp_parser.rb`).

**The apparatus layer.** Dropping `<rdg>` from the text does not discard
it: every `<app>` in kept content becomes an entry in the passage's
`"apparatus"` annotation, on the line where the `<app>` opens —
`{"type", "lemma", "resp", "readings" => [{"text", "resp"}…]}`, the
variant readings rendered under the same Leiden policy as the text, and
their attribution taken from `@resp` (DDbDP credits a reading to the
editor, Berichtigungsliste entry or edition that proposed it; it carries
no manuscript `@wit` sigla). The passage text is unchanged — still exactly
the lemma — so the layer adds data without revising any frozen text. The
shape follows the house variant-annotation precedent (Tamil Lexicon's
`apparatus` entries; SBLGNT carries its apparatus verbatim under the same
key).

**Cancelled documents and `⟦…⟧` (P6-2 amendment).** In print practice
Leiden double brackets `⟦αβγ⟧` mean *deleted in antiquity but legible*:
the scribe crossed the text out (cross-strokes, slashes, wash-out), yet
the editor can still read every letter — so the edition prints the text,
inside the brackets. Cancelled is not deleted, and for the historian the
distinction matters: a crossed-out receipt is still a receipt someone
wrote — the cancellation is itself a documented event (the debt was paid,
the draft was superseded), not an absence of text. About 40 DDbDP
documents are cancellations end to end (every line inside
`<del rend="cross-strokes"|"slashes"|"erasure">`; exemplar o.claud.3.457,
also cpr.6.3, bgu.1.179, apf.59.139); under the blanket drop-`<del>`
policy they extracted zero citable lines and quarantined — the parser
erased documents that print editions publish. The rule adopted:

- **When a document's edition extracts zero citable lines under the
  standard policy — and only then — it is re-read once with `<del>`
  content kept, wrapped in `⟦…⟧`** ("⟦" where the cancellation opens,
  "⟧" where it closes, gap-marker style, so a multi-line cancellation
  carries one opening and one closing bracket exactly as a print edition
  sets it). Everything else about the policy still applies inside the
  kept del; every line touched carries `"leiden": {"cancelled": true}`.
  A document still empty after the retry quarantines honestly.

The rule is document-scoped on purpose: it engages precisely for the class
the old policy erased, and provably never for a document that already
loaded (a loaded document has at least one passage, so the retry never
runs and its frozen urns/text stay byte-identical).

**RULED 2026-08-10 (decision delegated to and made by the loop):**
`<del>` ALWAYS renders in `⟦…⟧`, partial cancellations included — the
faithful Leiden reading (⟦⟧ is reading text, not apparatus), recovering
text the blanket drop silently lost, and retiring DDbDP's outlier status
(the EDH/I.Sicily/ogham/IIP/RIIG parsers already render del→⟦…⟧).

**EXECUTED 2026-08-19 (P79-3, its own packet as required):** the
journaled corpus-wide re-parse revised 8,645 DDbDP documents,
resurrected 4,748 del-only lines as citable passages, and left 8,691
documents carrying `⟦…⟧` (canonical del-census 9,049 files; the 363
without brackets have their dels inside non-kept `<choice>` branches —
correct; the 2026-08-10 estimate of 9,696 was era-bound). Quarantine
floor unchanged. **Substitutions ruled 2026-08-19 (owner: "A"):** a
`<del>` inside `<subst>` — the scribe crossed out AND wrote a
replacement — also renders inline, replacement first, erased attempt
in `⟦…⟧` after it (`διʼ Ὡρίωνος ⟦δι…ς⟧`; nested `⟦…⟦…⟧⟧` where the
erased text itself contains an erasure), never demoted to apparatus
as print "corr. ex" practice would; the upstream line-break duplicated
into both subst branches is suppressed nearest-scope so URNs never
collide.

**Per-source adoption (P17-2, EDH).** The always-`⟦…⟧` reading IS adopted
for the EDH inscriptions (`EdhEpidocParser`): their
`<del rend="erasure">` is the damnatio-memoriae case — legible, edited
text EDH's own edition prints inside `[[…]]` — and the source lands with
no frozen urns, so the faithful rule cost no revision storm there. The
DDbDP corpus-wide migration has since run (P79-3 above): per-source
policy where history permits, journaled revision where it does not.

## 6. Lemmas and morphology — why treebanks are precious

Ancient IE languages are heavily inflected: one Greek verb inflects into
hundreds of surface forms (λύω, λύεις, ἔλυσα, λελυκώς…), all "the same word"
(*lemma*: λύω). Searching surface forms misses almost everything; searching
by lemma finds a word across its whole paradigm. *Morphological annotation*
goes further, tagging each token with case/number/tense/mood etc.

A *treebank* (PROIEL, UD, TOROT in our source list) adds syntax: every word
lemmatized, tagged, and linked into a dependency tree — hand-verified by
scholars. That is why the source ranking calls them "highest linguistic
value per byte": a few megabytes of treebank beats gigabytes of raw text for
comparative-grammar questions. In Nabu, source-provided analyses ride in
`Passage#annotations` (canonical — the upstream published them); analyses we
compute later (CLTK/Stanza lemmatization) are enrichments with tool+version
provenance, kept strictly apart from upstream's.

### 6.1 Morphology facets — one façade over many tagsets (P13-6)

`search --lemma λόγος --morph case=dat,number=pl` narrows a lemma search to
attestations whose morphology matches the facets — "every dative plural of
λόγος", "every subjunctive of *sum*". The design note behind it:

**Tagset reality (measured against the live catalog).** The treebank shelves
store different morphology dialects per token in `annotations_json`; the
decoded ones:

| family | field | shape | example |
| --- | --- | --- | --- |
| CoNLL-U / UD (grc-perseus, got, …) | `feats` | UD `Key=Value` string, `\|`-joined | `Case=Dat\|Gender=Masc\|Number=Plur` |
| PROIEL / TOROT (chu, orv, PROIEL grc/lat) | `morphology` | 10-position positional tag | `-p---mgpwi` (plur masc gen pos) |
| AGDT (glaux) | `postag` | 9-slot positional tag (pos first) | `v3saia---` (3 sing aor ind act) |
| Diorisis (diorisis) | `analyses` | list of Morpheus prose analyses (every candidate) | `["fem gen pl", "masc/neut gen pl"]` |
| ETCBC (bhsa) | `gn` `nu` `ps` `st` `vs` `vt` | one feature per key | `vs=piel vt=wayq nu=pl ps=p3` |
| Abegg (dss) | `gn` `nu` `ps` `st` `vs` `vt` `md` (beside `morpho`) | one feature per key | `vs=hifil vt=ptca gn=m nu=s` |
| OSHB (oshb) | `morph` | language + `/`-joined segments | `HC/Vqw3ms/Sp3fs` |
| CorA (rem, ren) | `msd` | `.`-joined self-describing values | `Ind.Pres.Sg.3`, `Masc-Neut.Dat-Akk.Sg` |
| CorA (ref) | `morph` | the same `.`-joined identity scheme, German spellings; `MN`/`MF`/`FN` syncretic genders | `3.Sg.Präs.Ind.Unr`, `MN.Akk.Sg` |
| IMP (goo300k) | `msd` | coarse closed tag | `Ncf`, `Vmp`, `Agc` |
| Menota (menota) | `msa` | category-letter codes, `\|`-joined analyses | `xVB fF tPS mIN p3 nS vA` |
| Coptic Scriptorium (coptic-scriptorium) | `pos` | Scriptorium tag, **no inflection** — decodes only what the tag fixes (polarity, pronoun type, definiteness, finiteness); fused tags `_`-joined | `ANEGPST`, `PPERS`, `AOPT_PPERS` |
| AGDT (ceipom) | `pos_code` (+ explicit `case`/`gender`) | 9-slot AGDT tag; the explicit columns refine locative/instrumental and syncretic `M/N`, `ACC/DAT`; lemma anchor = the equivalence tier's Latin key | `v3sria---`, `n-s---m--` + `case=LOC` |
| Penn-psd (helipad) | `pos` + `morph` | YCOE-family verb tag (tense+mood suffix) / degree tag, `^`-joined case/person/number atoms | `GE+VBDI` + `3^SG`, `N` + `A^SG` |
| CorPH (corph) | `analysis` | `.`-joined self-describing atoms, `/`-led alternatives; no POS — a bare case is prepositional government and stays undecoded | `3pl.pres.subj.pass.`, `nom.sg.masc./fem.` |
| AES (aes) | `numerus` `genus` `status` `pronoun` `inflection` `voice` `number` | one upstream field per category (`status` → `state` incl. `pron`, the pronominal state); `morphology` holds Egyptian morpheme labels, never read — the AES row precedes the unscoped `morphology` row | `numerus=singular genus=feminine status=st_absolutus` |
| TraCES (traces) | `person` `number` `gender` `case` `state` `tam` | one upstream feature per category; `tam` under the Semitic keys (Perfect/Imperfect → `conjugation` perf/impf); the layered noun number/gender (`SingularP UnmarkedS`) stay undecoded | `tam=Perfect person=Third gender=Feminine` |
| TLA glossing (tla-hf) | `gloss` | GRAMMATICAL Leipzig-style label (not a word meaning): head + atoms joined by `. : - = ~ \`; a head-less person label is a personal pronoun; an article's `-` segment is its possessor, dropped | `-3sg.m`, `N.m:pl`, `V\res-3sg.m`, `ART.poss:f.sg` |
| Corpus Coranicum (corpus-coranicum) | `pos` `pattern` `aspect` `actpass` `mood` `gender` `number` `casefld` `person` `definite` `subcategory` | Talmon's explicit fields, first analysis only; `aspect` under the Semitic keys (Imp/Perf/Imperative/ActPart/PassPart → `conjugation` impf/perf/impv/ptca/ptcp), `Stem1`…`Stem12` → `stem` i…xii on Verb tokens, `Obliquus` → acc\|gen; the attached pronoun's `dependent_*` fields never decode onto the host | `pattern=Stem10 aspect=Imp mood=Indic person=1P` |
| Quranic Arabic Corpus (quranic-corpus) | `features` | the segment's `\|`-joined feature string: PGN codes, case, aspect, `MOOD:`, voice, `PCPL`, `VN`, `INDEF`, verb form `(II)`…`(XII)`; Form I inferred on an unmarked triliteral, active on an unmarked V; a SUFFIX decodes only as a pronoun | `STEM\|POS:V\|IMPF\|(X)\|…\|1P`, `SUFFIX\|PRON:3MP` |
| ORACC (akk, sux) | `pos` | NER-flavoured tag, **no inflection** | `PN`, `N`, `GN`, `V` |

**Vocabulary verdict — unified, not per-family passthrough.** The query
vocabulary is the **Universal Dependencies feature names** (`case`, `number`,
`gender`, `person`, `tense`, `mood`, `voice`, `degree`; values `dat`, `pl`/`sg`,
`masc`, `aor`, `opt`, `sub`…), chosen because UD is (a) a documented public
standard and (b) already the stored form for the CoNLL-U family, which needs
zero translation. The families with inflectional morphology fold into it:
UD `feats` is parsed as-is (lowercased); the PROIEL positional tag is **decoded
position-by-position into the same UD names** (a fixed 10×~8 code map in
`Query::MorphFacets::PROIEL_FIELDS` — the bounded-but-fiddly bit; positions 9–10,
Germanic strong/weak and the inflecting flag, have no clean UD facet and are
left undecoded rather than mapped wrongly). The AGDT postag's slots 2–9 carry
the same eight categories in the same order with the same code letters as
PROIEL positions 1–8, so they decode through the same rows
(`AGDT_FIELDS`); slot 1 (part of speech) is undecoded, and AGDT codes the
PROIEL rows lack (gender `c`, common) are dropped, never guessed. Each tagset
is one row of `MorphFacets::DECODERS` (token key → decode method → source
scope, in precedence order), so a further tagset is one row plus one decoder.

**The later tagsets: source-scoped rows, readings, Semitic keys.** The keys
`morph`, `msd`, `analyses`, `msa` each name *different* tagsets in different
sources (OSHB vs REF/coptic `morph`; CorA vs IMP vs NKJP `msd`), so those rows
carry a source scope and decode only their own sources' tokens — the passage's
source slug rides into the façade. A decoder may return alternative
**readings** (Diorisis lists every candidate analysis; Menota `|`-joins whole
analyses) whose values may themselves be alternatives (`masc/neut`,
`Masc-Neut`, `gMFN`, OSHB/Abegg gender `b` = masc|fem): a token matches when
*any* reading satisfies *every* facet, so cross-feature correlation survives;
the evidence renders the matching readings with `/`-joined alternatives. The
Hebrew/Aramaic families add three keys rather than forcing Greek tense values
onto Semitic conjugations: `state` (`abs`/`cons`/`emph`; `det` is an alias —
the Aramaic determined state IS the emphatic), `stem` and `conjugation`
(ETCBC spelling: `perf impf wayq impv infa infc ptca ptcp`); conjugations
that are moods also set `mood` (`imp`, `inf`, `part`; OSHB/Abegg jussive and
cohortative set `jus`/`coh`). DSS stems arrive in Abegg's names and are
recoded to the ETCBC spelling by upstream's own `vs`→`vs_etcbc` pairs; the
silver `*_etcbc` layer itself is never merged into Abegg's gold features.
OSHB stems keep OSHB's names (`niphal`, `hiphil` — the two stem systems are
not 1:1, so no crosswalk is claimed). Every decoder's skipped residue is named
in its table comment.

**Token glosses — the façade's sibling (`Query::TokenGlosses`).** Some sources
store upstream's own word meaning on each token: bhsa `gloss` and achemenet
`eng` (English), aes `gloss` (German contextual translation) and tlhdig
`gloss` (German, on the selected analysis), and ceipom `meaning` (English;
the equivalence tier — the token pass reads the Latin-equivalent key the
index minted from, folded as Latin). One registry row per source (token
key + gloss language) makes them displayable — every lemma hit from those
sources carries `token_gloss`, rendered in ‘quotes’ beside any dictionary
gloss — and filterable on the same lemma-anchored token pass as `--morph`:
`search --lemma דבר --gloss word` keeps the attestations whose gloss contains
the word (whole word, case-insensitive), which splits BHSA's consonantal
lexeme key back into its homographs (דבר "speak" / "word"). DSS tokens carry
no gloss of their own but do carry `lex_etcbc`, the ETCBC crosswalk into
BHSA's lexeme ids: `Query::TokenGlossCrosswalk` borrows the BHSA gloss at READ
time (lemma index → BHSA passages attesting the consonantal lexeme → the token
with the exact lex and language — exact-lex, so `<D` "unto" never borrows
`<D=/` "witness"), no index or stored copy; display only, so `--gloss` does not
filter DSS. The Iron Age inscriptions (extrabiblical) carry the ETCBC lexeme
too, but in a lexicon whose ids are not BHSA's (part-of-speech marks dropped,
homographs numbered apart — Mesha's verb MLK= is BHSA's MLK[ "be king", not
MLK=[ "counsel"), so their row joins by rule (`Query::EtcbcLexemeJoin`): an
unmarked lexeme is BHSA's unmarked homograph of the same part of speech; any
other takes a gloss only when every BHSA Hebrew lexeme with its consonants and
part of speech carries one gloss; else none. Not rows: tla-hf's
`gloss` is grammatical (Leipzig labels — `PREP`, `N.m`, `-3sg.m`), and ceipom's
English `meaning` waits on the equivalence tier's Latin keys reaching the
token pass. Gloss search *across* lemmas runs on two fulltext lanes (architecture
§5): `search --gloss king` (no query) lists every WORD glossed "king", and
`search --gloss-lines king` every PASSAGE with such a word, the glosses read in
token order (co-occurrence, cross-token phrases). ORACC carries no inflectional
morphology (upstream `morph`/`base` is an un-ingested enrichment, §6 above), so
inflectional facets **never match ORACC** — honest absence, not error. A unified
`pos` facet was deliberately left out of v1: ORACC's tagset is not UD upos, and
welding a third incompatible scheme into the façade for one field would be
dishonest; it is a clean follow-up. Where a treebank itself encodes a category
UD's way (grc-perseus writes an aorist as `Aspect=Perf\|Tense=Past`, not
`Tense=Aor`), the query follows that treebank's convention — a documented
cross-family divergence, not a bug.

**Where filtering happens — SQL anchor, Ruby post-filter (no new index).**
Morphology is **not** indexed. Measured verdict against the 1.94M-row live lemma
index: a dedicated morph-facet table would multiply those rows by the features
per token *and* need a rebuild, while the lemma anchor already narrows the
search to just the passages attesting the lemma, so post-filtering their stored
`annotations_json` in Ruby is cheap. Timings (live db, cold):

| query | candidate passages | filter time (total) |
| --- | --- | --- |
| `λόγος` dat pl (a real content-word query) | 996 | **37 ms** (46 hits) |
| `sum` subjunctive (every subjunctive of *esse*) | 22 344 | 720 ms (4 129 hits) |
| PROIEL `и` (orv) dat pl | 18 019 | 471 ms (537 hits) |
| `ὁ` (the article — pathological worst case) dat pl | 25 558 | 757 ms (2 255 hits) |

The realistic case is tens of ms; even morph-filtering the single most common
lemma in the corpus stays sub-second. The morph test (a cheap string parse)
runs *before* the per-language fold, so a selective facet folds only the tokens
that already matched. **Bare morph search (no `--lemma`) is out of scope** — it
would scan every annotated passage, not a lemma-narrowed handful, and morphology
without a lemma anchor is rarely the question. Each hit's `surface_forms` and
its decoded `morph` evidence are restricted to the *matching* tokens, so a
passage attesting λόγος in two cases surfaces only its dative-plural form.

## 7. Licensing — old texts, new rights

The ancient *text* is public domain. What carries rights is modern labor: the
editor's reconstruction, the translation, the database and its metadata, the
photographs of manuscripts. Hence:

- Two editions of the same public-domain work can carry different licenses
  (Perseus CC BY-SA; a Brepols database, all-rights-reserved).
- **License is data, recorded per document** (`license_class`: open /
  attribution / nc / odbl / research_private / restricted), so queries and
  exports can answer "only material I may republish" mechanically.
  **`open` covers the public domain** (owner-ruled 2026-08-10):
  no distinct `public_domain` class — PD and CC0-equivalent dedications
  both class `open`; the legal distinction carries no reuse consequence,
  and the source manifest's verbatim license line preserves the exact
  wording for anyone who needs it.
- The "unlock by reconstruction" strategy (docs/03): when a restricted
  database and an out-of-copyright print edition contain the same text, HTR
  on the PD scan yields a legally clean copy — same words, your labor.
- **Local retention beats upstream retraction — the owner's deliberate
  policy** (architecture §8). When upstream scraps a document (deletion,
  license change, disagreement), the canonical file is preserved under
  `canonical/<slug>/.attic/` and the document stays live, flagged
  `retired_upstream`. A retained document keeps the license class it was
  *fetched* under — recorded per document, as above, so filters keep
  working — and the collection is a personal research corpus: retention is
  local use, never republication. Protecting the collection from
  degradation by upstream churn is the point.

## 8. Small print that saves future debugging

- **Counts differ between sources for the "same" work** — editions merge or
  split lines, verses, and sections. A passage-count mismatch against another
  database is usually both being right about different editions.
- **TLG/PHI numbers are catalog ids, not chronology** — `tlg0012` (Homer) is
  not "the 12th oldest author"; don't sort by them.
- **Upstream files lie occasionally**: citation declarations promise `@n`
  attributes that are missing (our 25 quarantined Perseus documents), regex
  patterns arrive double-escaped, metadata files are absent for whole
  authors. The loader's quarantine + provenance journal exists precisely so
  upstream imperfection is recorded, skipped, and recoverable — never
  silently "fixed" and never fatal.

## 9. Search folding — the per-language rule table (P6-4)

`text_normalized` is the *search form* of a passage: what the FTS index
carries and what queries are matched against. It is minted exactly once, at
the adapter boundary — `Passage.new` derives it from the pristine text via
`Normalize.search_form(text, language:)` — so the rule table below lives in
one place (`Normalize::LANGUAGE_FOLDS`), not in six adapters. The pristine
`text` is never touched: folding is a derived column, and byte-identical
canonical text remains the permanent asset.

**The generic fold (every language, the conservative baseline):** NFC →
downcase → NFD → strip every nonspacing mark (`\p{Mn}`) → NFC. This is what
makes "μηνιν" find "μῆνιν": polytonic accents, breathings, iota *subscript*
(U+0345 is Mn), dialytika, Latin accents, Cyrillic titla, IAST dots and
macrons, and Hebrew and Arabic points all fall to the same strip.

**Except the marks of the Brahmic scripts** (`Normalize::LETTER_MARK_SCRIPTS`:
Devanagari, Bengali, Gurmukhi, Gujarati, Oriya, Tamil, Telugu, Kannada,
Malayalam, Sinhala, Thai, Lao, Tibetan, Burmese, Khmer and the rest of the
family). There a nonspacing mark is a letter: a dependent vowel sign (Tamil
ீ U+0BC0, Devanagari ु U+0941), a virama (Tamil ் U+0BCD), an anusvara, a
nukta, a Tibetan subjoined consonant, a Thai tone mark. Stripping them
merged distinct words — Tamil நீதி "justice" and நதி "river" were one key,
and 691 headword keys of the Madras Tamil Lexicon collided so — and the
fold now passes them by (`Normalize::STRIPPED_MARK`: every `\p{Mn}` but a
mark of those scripts). A mark of Script *Inherited* written over such a
letter — the Vedic accents U+0951/U+0952 and U+1CD0… — is still stripped: an
accent there, as in Greek. The transcoded languages (`san`, `xct`, `bod`,
`otb`; the script-neutralization table below) fold as before: their
transcode is stripped of every mark (`Normalize.fold_all_marks`), so a mark
the transcoder leaves (the Tibetan emphasis mark U+0F37, the Devanagari
nukta) still falls away there. What a reader sees after the rebuild: a word
typed as the text spells it is found as before; a word typed without its
vowel signs or virama no longer reaches the marked spelling (நதி does not
find நீதி). The kana voicing marks (U+3099/U+309A, Script Inherited) stay
stripped: classical kana writes no voicing marks, so か finds が.

The index's tokenizer counted every combining mark, spacing or not, as a
word break (`unicode61`, default categories `L* N* Co`): a Brahmic word was
cut at each vowel sign (நீதி indexed as the two pieces ந த). It now counts
them as word characters (`categories 'L* N* Co M*'`,
`Store::Fts5Tokens::MAIN_TOKENIZE`), so a Brahmic word is one token. Every
other script's marks are folded away before the tokenizer sees the text, so
Latin, Greek, Hebrew, Arabic, Sanskrit and Tibetan tokenize exactly as
before (pinned per script in `test/store/fts5_tokens_test.rb`). The lanes
with their own tokenizers (the trigram and CJK lanes, the annotation,
gloss, gloss-line, meaning, translation and clarify indexes) are unchanged.

**The fold version (`Normalize::FOLD_VERSION`, now 2).** These rules —
the Brahmic marks kept, the Quechua kept letters below, the tokenizer —
change index forms, dictionary and lemma keys, so they reach a library only
when a full rebuild rewrites it, and until then the old rules must fold
whatever reads or writes it. Each database file records the fold version it
was built with (`Store::FoldVersion`: the file's `PRAGMA user_version`,
written when the file is created — a full rebuild creates the catalog and
the index afresh; a file with tables and no record is version 1). The
library openers (the command line's, the assistant's and the server's)
adopt the version of the store they open, and the readers `Query::Search`,
`Query::LemmaSearch` and `Query::Define` fold each call by the version of
the store they read, so a library built before the change answers exactly
as it did (version 1 is kept as a frozen copy behind
`Normalize.legacy_fold?`: the plain `\p{Mn}` strip, no kept letters, the
old tokenizer). A sync into such a library adopts its version too: the rows
it writes are folded by the old rules, beside the rows they join, and the
index it refreshes keeps its own tokenizer (`Indexer.create_table_sql`
gives the DDL of the file's version). An incremental rebuild replays into
the same files and keeps their version; only a full rebuild moves a library
to the new rules. A change to the fold rules that moves an index form bumps
`FOLD_VERSION` and keeps the previous rules behind `legacy_fold?`
(`test/store/fold_version_test.rb` pins old-store and new-store answers).

**Per-language extras, applied on top:**

| language | extra rule | rationale |
| --- | --- | --- |
| `grc` | final sigma ς→σ | σ/ς are one letter in two positional shapes; TLG Beta Code encodes both as a single `S`, i.e. the field's canonical searchable form does not distinguish them. Without this, a word-final match depends on where the word sits in the query. |
| `cop` | delete the morphological divider ⳿ (U+2CFF) | The Coptic fold (P17-1), argued from a census of the Coptic Scriptorium fixture set's diplomatic layer: ⳿ is an editorial mark attached to its letter (ⲙⲏⲣ⳿, ⲉⲡⲟⲩⲟⲧⲟⲩⲉⲧ⳿), category **Po** — so neither the generic `\p{Mn}` strip nor downcase touches it, and it is the ONLY such mark found; every supralinear stroke and overline (U+0304/0305/0307/0308 and the U+FE24–FE26 combining half-mark macrons of ⲧⲉⲧ︤ⲛ︥) is Mn and falls to the generic strip — the improvements §2.2 "supralinear strokes" question, answered: no extra rule needed for them. 1→0 deletion (`delete`, not `tr`) — `fold_with_map` supports characters that fold away entirely. Note the fold mostly serves the QUERY side and lemma folding: `text_normalized` derives from the upstream **norm** layer (survey §7), which is already stroke- and divider-free. The rule landed BEFORE the coptic-scriptorium source was synced (`wired: false`), so the rebuild-storm caveat below was satisfied vacuously — the ~28k papyri-ddbdp `cop` passages are refolded (a no-op for divider-free documentary text) at the next rebuild. |
| `lat` | v→u, j→i | The classical Latin search convention: PHI's search "is not case-sensitive, nor does it distinguish i from j or u from v," and Perseus-lineage tooling treats the pairs as orthographic variants (editors disagree per edition: *virumque*/*uirumque*). Folding to the u/i base makes every edition findable by every spelling. |
| `akk`, `sux` (one shared rule) | sign-join `.` and `-` and determinative braces `{` `}` → space; subscript index digits `₀`–`₉`, `ₓ` → ASCII | The cuneiform-transliteration fold (P10-1). ORACC transliteration carries structural punctuation that is notation, not text: `-`/`.` join the signs of a word (`du-un-nu-um`), `{…}` marks unpronounced determinatives (`{d}EN.ZU`), subscript digits index homophonous sign values (`ZI₃`). Opening them to spaces makes every **bare sign reading its own searchable token** (`zi3`, `en`, `zu`, `gesbun` — š/ṣ/ṭ and macrons fall to the generic strip), and a query spelled with the notation (`a-na`, `ZI₃`) folds to the same shape via the query union. Strictly per-codepoint (no space collapsing) so the KWIC fold-map equality holds; FTS treats separator runs as one. Trade-off accepted: a determinative sits as its own token *between* the signs it classifies, so a phrase query spanning a mid-word determinative must spell it (`amar suen` does not match `{d}amar-{d}suen`; `amar` and `suen` individually do), and the normalized dictionary forms (`qēmu`, `Dunnum`) are lemma search's job — the ORACC adapter feeds every `cf` into the lemma index. |
| `ang` | æ→`ae`, þ→`th`, ð→`th` | The Old English fold (P12-3), argued from Bosworth-Toller's own practice, not assumed: B-T alphabetizes æ as "ae" (the dump files æppel between a-h- and a-l- words) and **interfiles þ and ð as ONE letter** after T — its dump's own `<sort>` field folds æðele → `aetþele` and þing → `tþing`, i.e. the dictionary itself folds æ→ae and buckets ð/þ identically. These are also the ASCII transliterations a user types (`define aethele`, `search thing`). ð→`d` was considered and REJECTED: it would split the þ/ð pair B-T unifies (OE scribes used them interchangeably for the same dental fricative; the dump has no ð-initial headwords at all — ð lives medially: ǽg-hwæðer). Wynn (ƿ) gets no rule deliberately: edited OE prints w. Vowel length (á, ǣ) falls to the generic mark strip, matching B-T's alphabetization of accented vowels as base letters. Implemented as `gsub`, not `tr` (1→2 expansions; `fold_with_map` handles non-length-preserving folds, and downcase runs first so Æ/Þ/Ð reach the rule lowercased). Query-union note: `þing` gains an ang variant `thing` that also matches English text — the same bounded cross-language tradeoff as lat v→u, harmless since æ/þ/ð barely occur outside the OE corpora. The rule landed BEFORE any ang corpus was synced (aspr/iswoc/bosworth-toller all `wired: false` at the time), so the rebuild-storm caveat below was satisfied vacuously. |
| `gem`, `ine`, `sla`, `itc`, `iir` (one shared rule) | modifier letters ʰ→`h`, ʷ→`w`, ˢ→`s`, ᶻ→`z`; ˀ→dropped | The reconstruction/proto fold (P14-10; extended P17-3), scoped to the Wiktionary reconstruction shelves (gem-pro/ine-pro/sla-pro; P17-3 adds ine-bsl-pro/gmw-pro/itc-pro/iir-pro). PIE and its daughters write aspirates and labiovelars with the phonetic **superscript modifier letters** ʰ (U+02B0) and ʷ (U+02B7): `*bʰewgʰ-`, `*gʷʰew-`. These are Unicode category **Lm (modifier letter)**, NOT combining marks — the generic fold's `\p{Mn}` strip does not touch them and plain downcase leaves them alone — so an ASCII typist's `bhewgh` could never reach `*bʰewgʰ-` without this rule (exactly the ſ→s / ς→σ "one sound, an untypable glyph" situation). A census of all 13,053 P14-1 reconstruction headwords found ʰ and ʷ as the **only** modifier letters present (ʰ ×516, ʷ ×193); the P17-3 shelf census adds three more, measured not assumed: ˢ (U+02E2) and ᶻ (U+1DBB) in Proto-Indo-Iranian sibilant clusters (`*adᶻdʰáH`, `*witˢtás`; ˢ×12, ᶻ×9) → `s`/`z` (tr), and ˀ (U+02C0, MODIFIER LETTER GLOTTAL STOP) in Proto-Balto-Slavic laryngeal notation (`*wárˀnāˀ`, ×310 in headwords) → dropped entirely (no ASCII typist spells it; `gsub`, a 1→0 fold that is `fold_with_map`-safe because the character contributes nothing to folded/map). Every other non-ASCII character is either a base letter that stays (jers ъ/ь, yuses ǫ/ę, þ) or a combining mark the generic strip already drops (the syllabic-consonant ring U+0325, macrons, the acute over é). Keyed by primary subtag: `itc`/`iir` join the shared lambda; `ine-bsl-pro` already folds under the `ine` key; **`gmw` deliberately gets no key** — Proto-West Germanic headwords carry no Lm characters (measured over all 5,551 records) and rules are added on evidence, not symmetry. No attested corpus is tagged with a bare collective code, so ONLY the -pro shelves refold; and because the query union ORs the variants, a bare `*` root query is trailing-hyphen tolerant at the query layer (`Etym`/`Define` also fold the star form). The star is quoted in shell examples (`etym '*form'`) because zsh globs a bare `*`; the bare proto form now resolves without it. |
| `sl` | Bohorič long s ſ→s | The historical-Slovene fold (P13-9). goo300k/IMP passage text is the pristine Early Modern print surface, where non-final s is set as ſ (U+017F): "ſvoje", "dvanajſt", "oblaſt". The generic fold does NOT touch it — ſ is already lowercase, carries no combining mark, and plain `downcase` leaves it alone (only Unicode FULL case folding maps ſ→s) — so without this rule every ſ-bearing word is unfindable by any modern query. Exactly the grc ς→σ situation: one letter, two positional glyphs; Unicode's own case-folding table agrees. `tr`, length-preserving. Bohorič digraphs (zh=č, ſh=š) are deliberately NOT rewritten — that is orthographic modernization (the corpora's own `<reg>` layer, an annotation), never a fold; haček letters (č/š/ž) fall to the generic mark strip on both sides. The rule landed BEFORE any sl corpus was synced (goo300k/imp both `wired: false`), so the rebuild-storm caveat below was satisfied vacuously. |
| `gmh` | long s ſ→s | The Middle High German fold (P40-5), the `sl` precedent verbatim: ReM's stored passage text is the DIPLOMATIC manuscript layer, which writes non-final s as ſ (U+017F) throughout ("ſtet", "ſin", "erſterben" — fixture census, M058/M218B), and plain `downcase` leaves U+017F alone, so every ſ-bearing MHG word would be unfindable by a modern query. `tr`, length-preserving. The combining letters above (uͦ = u + U+0366, muͦzic → `muzic`) fall to the generic Mn strip; the corpus's own normalized layer (`@norm`) is an annotation, never a fold. The rule lands BEFORE any gmh corpus is synced (rem `wired: false`), so the rebuild-storm caveat below is satisfied vacuously. |
| `gml` | ReN lemma notation: homograph superscripts ¹–⁷ (with variant tails ²A/¹ᵃ)→dropped; superscript vowels ᵉ/ⁱ→dropped; °, *, α/β, = →dropped; ()/[] brackets→dropped (letters stay) | The Middle Low German fold (P46-5), argued from a census of ALL 1,333,166 non-null anno-layer lemmas in the ReN 1.1 deposit, not assumed: the lemma citation forms carry homograph indices ("wēsen²" ×386K for ², ×801K for ¹), the ° proper-name mark ("marcus°" ×31K), Lm superscript vowels ("êⁱn¹" ×94K) and optional-letter brackets ("went(e)" ×49K) that all survive the generic fold — an ASCII typist's "wesen" could never reach the gold lemma without this rule. Long vowels (ē, ê, ȫ, ü̂) fall to the generic Mn strip; the diplomatic SURFACE carries no long ſ (censused: zero corpus-wide, unlike gmh) and its combining letters (ghoͤnen, tuͦ) fall to the generic strip too. Comma-chained lemma sets ("dê¹,dê¹,dat²A" → `de,de,dat`) stay chains — upstream's own single tag value, a documented lemma-search limitation. The rule lands BEFORE any gml corpus is synced (ren `wired: false`), so the rebuild-storm caveat below is satisfied vacuously. |
| `ara`, `fas` (one shared rule) | alef wasla ٱ→ا; alef maqsura ى→ي; farsi yeh ی→ي, keheh ک→ك; taa marbuta ة→ه; ZWNJ (U+200C)→space; tatweel (U+0640)→dropped | The Arabic-script fold (P41-3), censused against the OpenITI fixtures. **What the generic fold already does** (pinned in test, not re-ruled): the hamza-carrying alefs أ/إ/آ/ؤ/ئ canonically DECOMPOSE (أ = ا + U+0654), so NFD + `\p{Mn}` strip folds them bare; tashkeel (U+064B–0652), the superscript alef (U+0670) and the Persian ezafe hamza (بقیهٔ) are Mn and strip the same way — no rule needed for packet items 1–2 beyond wasla. **Maqsura ى→ي, ruled on fixture evidence:** the SAME Arabic files spell the same word both ways — فى ×69 vs في ×53, and the 0646 metadata writes the author's own nisba الخونجى ×2 AND الخونجي ×1 — upstream is internally inconsistent (Shamela's undotted final yeh), so the fold is mandatory; it also completes the cross-keyboard triangle (Persian علی → علي reaches Arabic على). **The cross-language pair (the P41-g census key finding):** Persian text carries ONLY ی (U+06CC) and ک (U+06A9); Arabic text ONLY ي (U+064A) and ك (U+0643) — internally consistent per language, so both collapse to the Arabic skeleton (the lower codepoints; an index form, never display) and a Persian-keyboard query finds Arabic text and vice versa, fold-both-sides. **Taa marbuta ة→ه:** standard Arabic-search practice (Lucene's ArabicNormalizer does exactly this), and the Persian IbnSina fixture itself writes the Arabic loan وولاة with ة inside Persian text where native Persian orthography writes ه — one corpus, both spellings. **ZWNJ→space**, the cuneiform precedent: each member of a Persian compound becomes its own searchable token (می‌دانی → `مي داني` — the stem داني findable alone; Lucene's PersianCharFilter practice); separator runs are FTS-invisible; trade-off accepted and documented: a fused-typed query (میدانم) does not match the ZWNJ-written corpus. **Tatweel dropped** (Lm — downcase and the Mn strip both leave it): pure elongation, never phonemic; fixture bytes: the Hijri marker هـ (a 1→0 `delete`, `fold_with_map`-safe). **Deliberate NON-rules, measured:** Arabic-Indic digits (٠١٢٣ U+0660–0669) and extended digits (۰۱۲۳ U+06F0–06F9) censused ×0 across all six fixtures — the fused footnote digits (حديث2) are ASCII already — rules on evidence, not symmetry (the `gmw` precedent; a one-place change here if a digit-bearing corpus lands); the Persian-only letters پ چ ژ گ stay (no Arabic counterpart — folding ک covers the shared letter, not these); wasla ٱ is itself censused ×0 in the fixtures and carried packet-directed for the Quranic orthography the corpus at large holds. Per-codepoint `tr` (1→1) plus the tatweel `delete` (1→0), `fold_with_map`-safe. The rule lands BEFORE any ara/fas corpus is synced (the openiti adapter is concurrent P41 work, `wired: false`), so the rebuild-storm caveat below is satisfied vacuously. |
| `egy` | Egyptological alef ꜣ→`a`, ain ꜥ→`a`; ʾ→dropped | The Egyptological-transliteration fold (P28-1), argued from a census of all 35,052 AED headwords, not assumed: ꜣ (U+A723, ×12,753; uppercase Ꜣ U+A722 ×284 reaches the rule via downcase) and ꜥ (U+A725, ×6,451; Ꜥ U+A724 ×357) are base letters with **no decomposition** — the generic `\p{Mn}` strip and downcase leave them, and no ASCII keyboard carries them — so ꜣ-/ꜥ-bearing headwords would be paste-only. Folded to `a`, the vocalic reading Egyptologists type in informal transliteration (ꜥꜣ → `aa`, `define aa` lands). ʾ (U+02BE MODIFIER LETTER RIGHT HALF RING, ×1,036) is category **Lm** — exactly the proto-superscript situation — and is dropped entirely (`gsub` 1→0, `fold_with_map`-safe; no ASCII typist spells it: ḥꜣp-rʾ → `hap-r`). Deliberate NON-rules, all measured: every dotted/lined consonant (ḥ ḫ ẖ š ṯ ḏ ṱ and their capitals) decomposes and falls to the generic strip (ḥtp → `htp` needs nothing); the semivowel breve i̯ (U+032F) and macron-below (U+0331) are Mn; the yod is spelled `j` upstream (no yod codepoint attested → no rule); compound punctuation (`.` suffix dots, `-` joins, the `=` clitic marker) is kept — it is text a user can type (`hw.t-ka`); the single editorial 〈 〉 pair (×1 corpus-wide) stays paste-only, one entry is not a rule. Keyed by primary subtag, so the papyri `egy-Egyd` Demotic passages refold under it (same letter inventory); the rule lands with the shelf `wired: false`, but those two already-synced Demotic documents mean the rebuild-storm caveat below is satisfied by the next planned `nabu rebuild`, not vacuously. |
| `lzh`, `och` (one shared table) | Han variant fold: trad↔simp↔z-variant codepoints collapse to ONE traditional skeleton (說/説/说 → 說) | The Han variant fold (P37-2), derived from the HELD unihan shelf's Variants data — **kTraditionalVariant/kSimplifiedVariant/kZVariant ONLY**; the 4,063 semantic-variant lines are structurally excluded (㐀 and 丘 are different *words* that mean the same thing — folding them is a lie, the owner-agreed line, pinned by refutation test). Too big to hand-census like `Nabu::Cyrl` (6,050 pairs at Unicode 17.0.0), so the one-place table is a GENERATED lib file: `Nabu::Hani` (`rake fold:hani` regenerates from `canonical/unihan/Unihan_Variants.txt`, read-only; provenance header carries version 17.0.0, file date 2025-07-24, generation date, counts). Canonical form = the **traditional** codepoint — what kanripo/cbeta store. Resolution (deterministic, conservative; full rule on `Nabu::Ops::HaniFoldBuilder`): z-clusters union-found first; single-target trad folds direct (亚→亞, ×5,973); multi-target forgiven only when all targets are one z-cluster (说→{說,説}, both z-linked → cluster canonical 說, the lowest codepoint, ×8); multi-target across clusters REFUSED (发→發 *emit*/髮 *hair*: picking one is a guess, ×63 censused); a char LISTING ITSELF among its traditional targets is upstream saying it is its own traditional word — REFUSED (时/了/台/体/单, ×414 censused; folding 了→瞭 would merge two real words) — unless mutual kZVariant edges declare one abstract character (吴 self-lists but 吳/吴/呉 are one z-cluster → 吳); reverse kSimplifiedVariant evidence cross-checks the direct folds (zero trad/simp disagreements at 17.0.0 — the never-merge-across-disagreement rule had nothing to drop); anchorless z-pairs take the lowest codepoint (值→値 — arbitrary but stable, and invisible: the skeleton is an index form, never display); chains resolve to fixed points, and the one cycle in 17.0.0 (奨↔奬) resolves to its lowest codepoint — no table value is itself a key, asserted at generation. Scope: `lzh` (kanripo/cbeta/suttacentral) and `och` (Baxter-Sagart/TLS dictionary headwords fold-both-sides, so `define 说` reaches the 說 entry); deliberately NOT `zho` (the unihan shelf's own headwords stay byte-literal, the query union reaching both spellings anyway) and NOT applied wholesale to `jpn` — Japanese gets its OWN narrower reform fold (the `jpn` row below, P38-4), never this Chinese trad/simp table whose self-listing refusals (体 is a distinct Chinese word) and semantic merges are wrong for Japanese. Held-corpus census (canonical kanripo+cbeta+suttacentral-lzh bytes, 34,131 distinct Han codepoints; measured 2026-07-20 while the live catalog was mid-rebuild with lzh not yet loaded): 1,064 held codepoints re-fold as keys, 4,981 stand as canonical targets, 6,045 of 6,050 pairs touch held text; the conservative price, also measured: 395 held self-listing + 25 held multi-trad codepoints stay unfolded (query 时 does not find 時 — a curated per-char whitelist is a possible future ruling, argued then, not assumed now). Per-codepoint 1→1 (`String#tr`), `fold_with_map`-safe. **Consequence: this fold changed `text_normalized` for every lzh/och row — the rebuild-storm caveat below is LIVE (P36-1 fold fingerprint dirtied 2026-07-20; the owner schedules the ~13M-passage lzh re-derive).** |
| `jpn` (its own table) | Japanese kyūjitai↔shinjitai reform fold: old-form, new-form and merged spellings collapse to one skeleton so a query matches MODERN READING HABITS (國/国 → 國, 學/学 → 學, and the admitted merges 辨/瓣/辯 → 弁); `search --exact` opts out to glyph-literal | The Japanese reform fold (P38-4 + P38-r1), a GENERATED lib file `Nabu::Jpn` (`rake fold:jpn` regenerates from `canonical/unihan/Unihan_OtherMappings.txt` + `canonical/edrdg/kanjidic2/kanjidic2.xml.gz`, read-only; provenance header carries Unihan 17.0.0 / KANJIDIC2 2026-202 and per-lane counts) in **two lanes**. **Lane 1 (jinmeiyō):** HELD unihan **kJinmeiyoKanji** pointers — Unicode's 2010 name-kanji list, where a jinmeiyō kyūjitai of a jōyō character points at that shinjitai (`U+OLD kJinmeiyoKanji 2010:U+NEW`) — the authoritative 1:1 reform pairs (173). **Lane 2 (kanjidic2-jōyō, P38-r1):** KANJIDIC2 `<variant jis208/jis213>` cross-references mined under the owner's ruled policy — **fold only pairs whose target (new form) is jōyō-listed**, jōyō = KANJIDIC2 `<grade>` 1–6/8 **∩** Unihan **kJoyoKanji** (intersection, the strict reading). This lands the high-frequency non-name reform pairs lane 1 cannot reach — 學/学, 體/体, 醫/医, 觀/観. Variant kuten decode through the held JIS X 0213 table (`Nabu::Adapters::Jis0213`); **jis212 is REFUSED** — JIS X 0212 is a different standard the 0213 table does not cover (decoding 學's jis212 1-33-55 through it misreads 宋). **Merges are ADMITTED** (owner ruling 2026-07-21, superseding the P38-4 refuse-mold): when a jōyō new form has ≥2 old claimants they all fold onto its skeleton (辨/瓣/辯 → 弁); a NAMED, editable census of the flagship distinct-word merges (弁, 缶, 欠, 芸…) documents each lexical collapse. Still refused (censused): a non-jōyō old variant-linked to **2+ distinct jōyō** forms (碕 → 崎/埼, one-to-many ambiguity — never pick arbitrarily), NFC-identity drops, and jinmeiyō-lane conflicts (lane 1 wins). **Composition (compose, not fight):** a 1:1 pair folds onto the more-complex member's `Hani.fold` skeleton — the traditional the lzh/och lane stores (觀→観 onto 觀; a Chinese *simplification* like 弃 for 棄 folds the rare glyph onto the common one, never the reverse); a merge folds onto the shinjitai's skeleton (the olds are distinct Chinese words the lzh lane keeps apart, so `Hani.fold(辨) ≠ Hani.fold(瓣)` — the Chinese lane is untouched). jpn passages apply ONLY this fold, never the whole Han table; the query union ORs both lanes. **The exact-match escape hatch:** `search --exact` runs the folded search for candidates then keeps only passages whose stored text carries the query glyph-literally (NFC-normalized, no case/diacritic/reform fold) — so 弁 tells apart from 辨/瓣/辯 when needed. Census: **744 fold entries** (173 jinmeiyō + 341 kanjidic 1:1 + 79 merges over 185 olds), 2 one-to-many refused, 0 jinmeiyō conflicts, 57 NFC-identity dropped; the SEMANTIC `NEW`/`OLD` cross-reference (`Jpn.old_form`/`new_form`, the char card) stays the 173 authoritative jinmeiyō pairs only, since a kanjidic `<variant>` link is not a reliable "old form". Per-codepoint 1→1 (`String#tr`), `fold_with_map`-safe. Rebuild-storm caveat: aozora is `wired: false`, so today the fold change is **vacuous** (no jpn passage exists to re-derive); the owner schedules the re-derive once jpn is synced. |
| `oui` | dotless ı→`i` | The Old Uyghur transliteration fold. Wilkens's *Handwörterbuch des Altuigurischen* (`wilkens-oui`) romanizes the back high unrounded vowel with Turkish dotless ı (U+0131, in 15,401 of its 49,619 headwords), the kaikki extract's romanizations with ï (U+00EF) — the same word under two keys (*Adıg* / *adïġ*, *yarın* / *yarïn*). ï already falls to the generic `\p{Mn}` strip; ı is a base letter with **no decomposition**, so the rule folds it to `i`. Measured: 51 more of the extract's 879 romanizations then meet a Wilkens headword (328 → 379). Keyed `oui` only — in Turkish and every other language ı/i are distinct letters, so `tur`/`otk` text is untouched; query-side scoped to Latin-script queries (`QUERY_FOLD_SCRIPTS`), where the union carries the folded variant beside the generic form. Capital İ needs nothing (downcase yields i + U+0307, a mark the strip takes). Per-codepoint 1→1, `fold_with_map`-safe; the regression pins the offending bytes from both sources (`test/fixtures/wilkens-oui/`, folio 8 + kaikki lines 389–390). |
| `ko`, `kor`, `okm`, `oko` (one shared rule) | the side-dot tone marks U+302E/U+302F dropped; a word boundary (space) between a run of Han and a run of Hangul, both ways | The Korean fold. The Middle Korean prints set a side dot after a syllable to mark its pitch (나랏〮말〯ᄊᆞ미〮); the dots are spacing marks (Mc), which the generic `\p{Mn}` strip never reaches, so a quotation typed without them (as running text usually quotes) missed the print — the rule drops them as the strip drops Greek accents, and the dotted query still matches. The mixed script writes the particle onto the hanja (國之語音이, 信心檀越이), and the tokenizer read the whole as one word, so the Chinese phrase alone was never found; each run is now its own index word, and a phrase typed as printed (`"國之語音이"`) folds the same way and matches as two adjacent words. The boundary reads across characters, so the per-character folds (`fold_with_map`, `Query::FoldMap`) insert it afterwards (`Normalize::WORD_BOUNDARIES`). Keyed by language: hanja text filed as Literary Chinese (`lzh`) keeps its runs. Query-side scoped to Han-bucket queries (Han, kana, Hangul). |
| `qwc`, `que` (kept letters, `Normalize::KEPT_LETTERS`) | ĉ and ŝ kept apart from c and s, written in the index form as ƈ (U+0188) and ʂ (U+0282) | The LANGAS editors' normalised transliteration of colonial Quechua (the Huarochirí manuscript among its records) writes ĉ for the second affricate and ŝ for the second sibilant (yaĉanman, ñiŝqap), against c (names and Spanish loans only), ç and s. The generic strip took the circumflex before any language rule could run, so the transliteration's words met the colonial spellings of other words: `search pacha --source langas` read pacha as the transliteration's paĉa, folded paca, and took in the colonial vocabularies' "Paca" and "paça". A kept letter is passed by the strip — and, since the index's tokenizer itself folds every precomposed Latin letter to its base (ĉ to c), written in the index form as an **index letter**: a letter with no decomposition that the tokenizer leaves whole, one character for one (the KWIC map stays exact), chosen by sound and absent from these languages' text. The reader never sees it: snippets show the stored text, and a query typed with ĉ folds to the same letter. ç is not kept (the colonial spelling of s, folded with c as everywhere). Query side: the kept variant joins the union for Latin queries; a search confined to the Quechua shelves (`--source langas`, `--lang qwc`) drops the variants that lost a typed ĉ or ŝ, so `paĉa` meets neither paca nor paça; the colonial-spelling reading tries s and ss as ŝ as well (ñiscap → ñiŝqap). |
| everything else (`got`, unknown) | none — generic fold only | See below. |

**Script neutralization (P27-2, `Normalize::SCRIPT_NEUTRALIZATIONS`) — the
cross-script fold.** Some corpora spell ONE language in TWO scripts, and a
per-codepoint rule cannot bridge them (Devanagari's inherent *a* is
context-sensitive; оу is a digraph). For these languages a neutralization
step runs BEFORE the generic fold, symmetrically on both sides — documents
at the adapter boundary, queries in the `query_forms` union:

| language | neutralization | why |
| --- | --- | --- |
| `san` | Devanagari→IAST (`Nabu::Deva`, the P26-2 transcoder promoted from the SARIT adapter into the fold itself) | SARIT stores Devanagari where DCS/GRETIL/MW store IAST. Ordering is the whole point: the generic fold strips the virāma (U+094D, category Mn) — the mark that distinguishes क्त (*kta*) from कत (*kata*) — so the transcode must run first. The 2026-07-18 owner incident (`search 'धर्मन्'` silently missing what `search dharman` found, with nabu's own reflex render advertising the Devanagari paste) was exactly `query_forms` stripping the virāma before any transcode. Idempotent on IAST text: DCS/GRETIL shelves refold to identical bytes. |
| `chu`, `orv`, `bul` | Cyrillic↔scholarly-Latin skeleton (`Nabu::Cyrl`) | damaskini stores a Latin diplomatic transliteration (`vъsta`, `šte`, `xodinie`, `oubi`) where TOROT/UD/wiktionary-cu store Cyrillic (`въста`, `щ…`, `х…`, `оуби`) — the 2026-07-18 owner incident was the SAME word returning disjoint result sets by script. `bul` joins `chu`/`orv` because 20 of damaskini's 23 witnesses are bul under the same conventions. The table is census-built from the ingested damaskini conllu FORM/lemma columns against the Cyrillic shelves' inventory; its widenings (щ ≡ шт ≡ `št`; оу ≡ у ≡ `ou` ≡ `u` — upstream's own veles lemma folds `oubi`→`ubija`; iotated vowels → j-digraphs; ѵ→v per damaskini's own Параскеѵи→Paraskevi) and its deliberate NON-rules (ѳ/ћ/џ kept literal — both layers carry them; jers stay distinct — no apostrophe-jer attested in any ingested layer; х→x only, no h/ch widening; Glagolitic unregistered → the zero-hit hint) are journaled on `Nabu::Cyrl`. |
| `xct`, `bod`, `otb` | Tibetan script→EWTS (`Nabu::Xct`, GENERATED — `rake fold:xct` compiles it from the authored `config/ewts/rules.csv`, the same table the `xct/wylie-fold` nabu-data dataset publishes; P50-W3) | The Tibetan desk spells one script two ways: the canon shelves (derge-kangyur/derge-tengyur/soas-tibetan `xct`, old-tibetan `otb`) and the `bod` dictionary headwords (wiktionary-bo, tibetan-verbs) store Tibetan script, while mvp's `bod-Latn` lane and every scholarly query type Wylie — without the fold, `define shar ba` could never reach ཤར་བ and a pasted བྱང་ཆུབ་སེམས་དཔའ found nothing in Wylie-side dictionaries. EWTS is positional, so this is a transcode, not a per-codepoint rule: the inherent *a* seats on the syllable's ROOT (found by the classical prefix/suffix grammar — དག = *dag* but འདས = *'das*, བསྐྱབས = *bskyabs* with the *a* after the whole stack), subjoined stacks concatenate (query-form grain: no EWTS `+` operator), the suffix a-chung carries the connective particles (དགའི = *dga'i*), a bare MEDIAL a-chung opens an inner syllable (ནའང = *na'ang*), and loan stacks fall back to per-stack *a* (པདྨེ = *padme*, ཀརྨ = *karma*). Genuinely ambiguous vowel-less three-letter syllables prefer the prefix reading with a curated override list (མངས = *mangs*, བགས = *bags*) — documented in the dataset README. Old Tibetan registers because the script is one: reversed gi-gu → `-i` (OTDO's own convention), da-drag rides the postsuffix rule. The transcoder emits spec-EWTS capitals (oM, Ta); the paired `LANGUAGE_FOLDS` xct/bod/otb case-fold lowers them symmetrically, since `search_form`/`query_forms` downcase before the neutralizer runs and a typed query can never carry the capital. Idempotent on EWTS/Latin text; unknown codepoints pass through (the Betacode stance). A rule change regenerates `lib/nabu/xct.rb` and dirties exactly the Tibetan-consulting sources (`DerivationFingerprint::FOLD_LANGUAGES`, the P39-1 scoped mechanism) — the rebuild-storm caveat below applies to the Tibetan shelves; the P50-W3 WIRING itself (normalize.rb + fingerprint registration) dirties every source once, the standing price of any wiring change. |

Each neutralizer is a `with_map` callable, so `fold_with_map` composes its
character map with the fold's own — KWIC highlighting points a skeleton
match back at the pristine Devanagari/Cyrillic span. A zero-hit query
carrying codepoints of a script with NO registered neutralization
(Glagolitic, Gothic script — censused) prints one honest hint naming what
to try (`CLI::SCRIPT_MISS_HINTS`); registered scripts never hint — their
misses are real misses.

**Why the query can't just pick a rule:** queries carry no language, so
`Normalize.query_forms` returns the *union* — the generic form plus each
language rule's variant when it differs — and `Query::Search` ORs them in
the FTS MATCH. A passage in language L is indexed as
`extra_L(generic(text))`, and the union always contains
`extra_L(generic(query))` for any query written in L's script, so
per-language documents are always findable; and because the variants are
ORed, the generic variant still matches languages with no extra rule —
Gothic "jah" stays findable even though the lat variant of that query
reads "iah".

**The union is script-scoped (P79-1).** A rule that is correct for its own
language's *text* can be destructive on a foreign *script*: the gml delete
list carries literal α/β (ReN edition markers inside gml text), and the
pre-P79-1 union applied every rule to every query — so the Greek query
`αγαπη` grew a `γπη` variant, and Greek-numeral passages containing ΓΠΗ
won bm25 as tiny exact hits above every real ἀγάπη match (owner repro
2026-08-19). Each `LANGUAGE_FOLDS` rule now declares the query script(s)
it may touch (`Normalize::QUERY_FOLD_SCRIPTS`, keyed like the rule table:
gml/lat/akk/… → Latin; grc → Greek; ara/fas → Arabic; lzh/och/jpn → Han;
cop → Coptic; xct/bod/otb → Tibetan + Latin), and `query_forms` applies a
rule only when the query's *dominant* script (`Normalize.query_script` —
strict majority of script-classified characters; none or a tie reads
`:unknown`) is in scope. The cannot-miss argument above survives because a
query spelled the way L's documents spell it is written in L's script; an
unknown/mixed-script query conservatively gets the generic fold only. The
INDEX side is untouched: `search_form` still applies exactly the
document's own language rules in full, so no `text_normalized` byte
changes and no rebuild. A doctrine sweep test pins the invariant: no rule
may delete or alter foreign-script letters at query time.

**Neutralizations carry the same discipline (P81-2).** P79-1 left
`SCRIPT_NEUTRALIZATIONS` unscoped on the assumption they are
their-own-script transcoders, no-ops elsewhere — false twice over: the
Cyrl table bridges TWO surfaces, and its Latin-diplomatic arm collapsed
`ou`→`u` on ANY Latin query (owner repro 2026-08-20: `search houlá`, Gil
Vicente's Portuguese hail, surfaced Romanian "hulă" passages), and the
Deva transcoder's ZWNJ/ZWJ drop is script-neutral (it minted the fused
variant of a Persian ZWNJ query that the ara fold deliberately refuses).
Each neutralization now declares its query scripts
(`Normalize::QUERY_NEUTRALIZATION_SCRIPTS`: san → Devanagari; chu/orv/bul
→ Cyrillic; xct/bod/otb → Tibetan), applied only on a matching dominant
script — with one rescue: an ASSERTED language (`search --lang`, passed
through to `Normalize.query_forms language:`) overrides both scope tables
for that language alone, joining its full index pipeline — neutralizer
and fold — to the union regardless of script. So `search oubi --lang chu`
still reaches damaskini's indexed "ubi" skeleton, while a bare Latin
`oubi`/`houlá` no longer grows Slavonic variants; a Latin diplomatic
query without `--lang` types the folded form the upstream lemma column
itself writes ("ubija"). The neutralizer doctrine sweep pins the class
closed: a new neutralization without a declared scope fails the suite,
and no neutralizer may alter an out-of-scope-script query.

**Lemmas fold by the same table (P7-5):** a lemma is a dictionary form in
its passage's language, so the lemma index stores
`Normalize.search_form(lemma, language)` and `Query::LemmaSearch` matches
the `query_forms` union — the whole argument above applies verbatim. Note
Greek dictionary forms routinely *end* in ς (λόγος → λογοσ): consistent
precisely because BOTH sides fold.

**Fragment queries strip editorial brackets (P16-4 — QUERY-side, not a
fold):** `search --fuzzy` deletes `[` and `]` from the QUERY before the
fold union runs, because the papyrological use case types the lacuna edges
straight off the edition (`]μηνιν αει[`) and brackets there mark damage,
not searchable characters. This never touches `search_form` or the rule
table above — stored text keeps its `[…]` gap markers, indexed as-is — and
braces are deliberately NOT stripped: `{d}` is a cuneiform determinative
the akk/sux fold already opens to spaces on both sides.

**Deliberately conservative decisions (the open questions):**

- **Greek adscript iota.** The combining subscript (ᾳ = α + U+0345) strips
  with the marks; adscript spelled as a full letter iota (αι) is *not*
  folded away. Folding it would require dictionary knowledge (real
  diphthongs vs adscript) — left alone.
- **OCS / Old East Slavic letterforms — ANSWERED by P27-2.** The zogr
  fixture's real titla (U+0483) and palatalization marks (U+0484) still
  strip as Mn. The letterform question ("ꙇ vs и vs і, ѡ vs о, оу vs у kept
  distinct — if corpus experience shows misses, a letterform table is a
  one-place change here") was settled by a live owner miss (vъsta/въста):
  the `Nabu::Cyrl` neutralization above IS that one-place table, argued
  from damaskini's own diplomatic practice rather than invented. й now
  folds to j (the scholarly convention, нашей → našej), not to и.
- **Sanskrit (Vedic, IAST romanization).** IAST diacritics are *phonemic*
  (ā vs a distinguishes words), and the generic strip conflates them
  (kṛṣṇa → krsna). That is the accepted price of diacritic-insensitive
  search — same tradeoff as Greek accents — and the pristine text keeps the
  full IAST. No extra rules.
- **Gothic.** Romanized with j and þ as real letters; generic fold only
  (þ survives, j is protected from the lat rule by the query union — and,
  since P12-3, þ is protected from the *ang* rule the same way: "qiþands"
  still matches on the generic variant).
- **Elision apostrophes** (U+02BC vs U+2019 vs U+0027, §1) are *not*
  unified — upstream reality, and unicode61 treats them all as token
  separators anyway.
- **Reconstruction shelves (`sla-pro`/`ine-pro`/`gem-pro`, P14-1).**
  Generic fold only. Proto-Slavic works well (hačeks strip: *cěsařь →
  cesarь; jers are letters and stay). PIE headwords keep their laryngeal
  subscripts (h₂) and modifier letters (ʰ ʷ) — `define *h₃ebʰi` is not
  ASCII-typeable, an accepted gap: the primary entry path is `nabu etym`
  from an attested (typeable) lemma, and starred forms are copy-pasteable
  from its output. An ine-pro ASCII fold (₂→2, ʰ→h) is a possible future
  rule here if usage demands it.

**Diplomatic line-break rejoining (P14-5 — PARSER-SCOPED, not a language
rule).** CCMH's Suprasliensis txt is a diplomatic folio-line edition where
51% of lines wrap MID-WORD with a hyphen (`… ne dobr@ mOdrova-` / `ti na
…`). Line grain is the owner-chosen citation unit, but un-rejoined the
index would carry only fragments: `modrovati` unfindable, the orphan `ti`
a junk token. The rule: the pristine passage text keeps the line VERBATIM
(hyphen included — canonical means canonical); `text_normalized` is minted,
through the same one boundary (`Normalize.search_form`), over a REJOINED
derivation source — the hyphen line has its split word completed (hyphen
dropped, the next line's first token appended), the continuation line
drops its orphan leading fragment. The derivation is recorded per passage
in the `hyphen_join` annotation (`{"tail" => …}` / `{"orphan" => …}`, a
line can carry both) so it is **recomputable from the stored row alone** —
`CcmhTxtParser.search_source(text, annotations)` is the pure function, and
the adapter conformance suite pins `text_normalized` to the minted fold of
it (the `conformance_search_source` hook; every other adapter stays pinned
to the pristine text). Tools that read the annotation: `Query::Concord`
(KWIC) retries a missed keyword against the rejoined haystack with every
appended tail character mapped to the hyphen/EOL display position, so the
highlight is exactly the visible `mOdrova-` — honest, never fabricated
display text; `nabu show` displays the annotation as any other. Scope
argument: this is a property of ONE corpus's diplomatic layout, not of
`chu` — ASPR/Freising/GRETIL lines don't hyphenate, and the gospels' CES
XML doesn't either — so the rule lives in the parser, not in
`LANGUAGE_FOLDS`; a future diplomatic source may reuse the annotation
contract. Known limits, accepted: an UNMARKED wrap (upstream sometimes
splits without a hyphen: `(ot&ved` / `^jO`) is undetectable and left
alone; an EOL "missing" mark (`-` also means a lost letter in the
transliteration) would be mis-joined — the pristine text is untouched
either way. Content hashes cover `text_normalized` + annotations, and the
derivation is deterministic, so two parses and rebuilds agree.

**HSMS markup reading (P77-1 — PARSER-SCOPED, a later registrant of
the derivation contract).** OSTA's transcriptions are semi-paleographic:
the pristine passage text keeps the HSMS markup VERBATIM (`q<ue>`
abbreviation expansions, `[*x]` reconstructions, `[^x]` interlinear
additions, `[ ]` editorial word division, `[??]` lacunae, `(^x)`/`(x)`
deletions, `¶`) — canonical means canonical — but un-derived the index
would carry `q<ue>brantarame`, unfindable by any typed query.
`text_normalized` is minted through the one boundary over
`HsmsParser.search_source(text)` — a pure function of the STORED TEXT
ALONE (simpler than ccmh-txt's: no annotation needed): deletions drop,
expansions resolve innermost-out, bracket marks strip to their reading,
lacunae drop, `¶`/`/` become spaces, whitespace squeezes; a line deriving
to nothing keeps its raw text. The adapter conformance hook pins the
mint. The verticalized lane (P77-2) has its own derivation under the
same contract: a `-vrt` passage's search form is its clean token
stream — `HsmsVrtParser.search_source(text, annotations)` joins the
stored `tokens` annotation's form fields (upstream's own clean words:
`per-done` heals to `perdone`), the ccmh-txt annotation-derivation
shape. Scope: properties of the HSMS transcription convention, so both
rules live in the hsms family, not in `LANGUAGE_FOLDS`; each
derivation is deterministic, so two parses and rebuilds agree.

**Buckwalter rendering (quranic-corpus — PARSER-SCOPED, the same
contract).** The Quranic Arabic Corpus stores its forms in extended
Buckwalter transliteration (`ara-Latn`), which is case-significant (`S`
ص vs `s` س, `H` ح vs `h` ه, `A` alef vs `a` fatḥa) and spells letters
with punctuation characters (`{` ٱ, `$` ش, `*` ذ, `>` أ, `~` shadda) —
folded as Latin, the downcase merged the emphatics and the tokenizer
split words at those characters. The pristine text stays upstream's
bytes; `text_normalized` is minted through the one boundary over
`QuranicCorpus.search_source(text)` — the Arabic the Buckwalter encodes,
one character to one codepoint (`Nabu::Adapters::Buckwalter`, the
corpus's own table) — so the ara rule folds it exactly as Arabic script:
Q 112:1 `qulo huwa {ll~ahu >aHadN` indexes as `قل هو الله احد`, the same
form corpus-coranicum's Cairo text mints (5,916 of 6,236 verses and
76,970 of 77,430 words fold identically; the residue is orthographic —
the Cairo high hamza ٴ U+0674 against the corpus's ء, and the small
waw/yeh U+06E5/06E6, letters the ara rule does not fold). An
Arabic-script query reaches the shelf unscoped. A Buckwalter-typed
query reaches it only when the search is scoped to it (`--source
quranic-corpus`, or `--lang ara-Latn`): `Query::Search` then adds the
query read as Buckwalter — rendered on its raw case, folded the same
way — to the union. Unscoped it never does, since any Latin query read
as Buckwalter grows an Arabic variant (English *man* → من) that would
match the Arabic shelves library-wide (the P79-1 noise genus). Known
limit: the snippet highlight folds the stored Buckwalter as Latin, so a
hit on this shelf is returned with its snippet unmarked.

Changing any rule here changes every `text_normalized` and therefore every
passage `content_sha256`: plan a full `nabu rebuild` (drop + re-derive), not
a parse-only sync, or the loader will read the change as a corpus-wide
revision storm.

References: PHI Latin search help (latin.packhum.org/help/search); TLG Beta
Code manual (S for all sigmas); Unicode TR#15 (NFC/NFD); verified fixture
behavior in test/normalize_test.rb.

## 10. CLI output: compact by default, `--long` escapes truncation (P15-8)

The house rule (owner, 2026-07-12): the CLI is compact by default, but
wherever a renderer *elides* a list with a visible marker — a "(+N more)"
tail, a "… and N more", a trailing "…", a "showing first N of M" note — the
same command MUST also accept `--long` to render that list in full. `--long`
is declared per command (the P14-11 `etym`/`define` precedent), never global,
and the compact form stays byte-identical when the flag is absent. The
distinction that decides whether a cap earns `--long` is *elision vs guard vs
ranking knob*: `etym`/`define`'s reflex tails, `vocab`'s hapax "(+N more)" and
its no-gold "…" language list are elisions and `--long` expands them fully;
`align`'s 200-ref range ceiling is a *guard* against an accidental whole-book
render, so `--long` is the deliberate, sanctioned override that lifts it rather
than a default that could dump thousands of lines; a `--limit`-governed
"top-N" ranking (`vocab`'s distinctive table, `search`/`concord` result counts)
is a knob, not an elision, and `--long` deliberately leaves it alone — `--limit`
is its control. Snippet-level single-line truncation (`search`/`concord`
context, the lemma-hit text line) is display trimming, not list elision, and
carries no `--long`.

## 11. Dates — signed historical years, no year 0 (P15-2)

The timeline (`document_axes`, architecture §14) stores a document's
date as **signed integer historical years**: negative = BCE, positive = CE,
and **there is no year 0** — 1 BCE is `-1`, 1 CE is `+1`. This is *not*
astronomical/ISO-8601 numbering (where year 0 = 1 BCE and `-0113` would mean
114 BCE). It is the numbering HGV itself uses — `origDate when="-0113"` is
labelled "113 v.Chr." = 113 BCE — and the number the CLI user types:
`search --from -300` means 300 BCE, full stop. Ingest = source = query =
display, which is deliberately how the entire BCE off-by-one class is avoided
(fable-reviewed 2026-07-12).

Consequences that hold everywhere dates are handled:

- **Interval overlap, not containment.** A document dated `[not_before,
  not_after]` matches a query window `[from, to]` iff `not_before <= to AND
  not_after >= from`. Either bound may be NULL — an **open-ended date**
  (HGV `notBefore`-only / `notAfter`-only, a patristic text "not after
  325"). An open-ended date is read **at its one known bound**: it matches
  only when the window reaches that bound (`from <= bound <= to`, an absent
  window side constraining nothing). The missing bound is unknown, not
  −∞ / +∞: read as infinite, "not after 325 CE" overlapped every earlier
  window, and second-century texts answered a 500–300 BCE window. So a
  window never returns a document whose known bound lies wholly outside
  it, and an open-ended row never vanishes from a window that reaches its
  bound. The reader commands' footers count the documents a window left
  out this way. One rule, one place: `CatalogJoin.window_match`.
- **Honest ranges, never a midpoint.** "VI–VII, precision low" stores
  `(501, 700, "low")`. A point (`when`) stores `not_before == not_after`.
- **Centuries** use a signed index that also skips 0 (1st c. CE = 1, 1st c.
  BCE = -1), so ascending index *is* chronological order (`-2 < -1 < 1 < 2` =
  2nd c. BCE, 1st c. BCE, 1st c. CE, 2nd c. CE). `Nabu::Timeline` owns the whole
  model (parse, century index/label/bounds, span formatting) in one place;
  it raises on a literal year 0 (the malformed-source / astronomical-source
  tripwire). A ranged document buckets in its *earliest* century, and the CLI
  says so ("a range counts in its earliest century; N span two centuries").
  In the counts by century of `vocab --by-century` and the concordance
  (`Store::CenturyPlacement`) a range over two centuries counts in *no*
  century, and so do the works the TLG canon titles as fragments or
  testimonia or marks spurious or doubtful (their only date is the
  author's era) and the documents `config/century_placement.yml` names:
  they close the table in a row of their own, "not placed in a century",
  and stay in the total. Nothing is redated; the holdings census
  (`list --by-date`) and the place cards keep the earliest-century rule.
- **Precision is width; doubt is a tier.** The stored precision word
  (`exact`/`range`/`year`/`period`) describes the interval's width and
  carries no doubt; a genuine doubt word (HGV `low`) maps to the house
  uncertainty tier and renders as a gloss — see §12.

## 12. Uncertainty — three tiers, rendered, never stored (P76)

Upstream corpora say doubt in a dozen vocabularies — HGV's precision
`low`, the cataloguer's trailing `?`, nabu-places `certainty: low`,
lect-rule `approximation`, kaikki's `uncertain` tag, CIGS accuracy
grades. The house speaks **three tiers**: `certain · probable ·
uncertain`, mapped 1:1 onto the Pleiades/LPF lineage
(certain / less-certain / uncertain). `Nabu::Certainty` owns the whole
mapping (`lib/nabu/certainty.rb` — the §4.2 survey table as code); no
surface invents its own.

The axioms:

- **Absence is not a tier.** An undated, unplaced, or unstaged document
  is honestly absent, never "uncertain".
- **Precision is not certainty.** `exact`/`range`/`year`/`period` are
  *width* words — the `[not_before, not_after]` interval already carries
  the width, and no tier attaches. Only genuine doubt words (`low`, the
  `?` family, "approximation") map.
- **Certain is silent; deviation is labeled; the upstream word rides
  verbatim.** Cards render one parenthetical after the affected value —
  `date: 100–199 CE (uncertain — hgv "low")`, `lect: akk:ob (probable —
  rule akk-period, approximation)` — and a certain value gets no ink.
  MCP payloads merge a `certainty` object only below certain
  (`{"tier": …, "upstream": …, "carrier": …}` — the empty-hash idiom,
  so existing payloads stay byte-identical). A date's carrier follows
  its word (`Certainty.date_carrier`): HGV's grades ride `hgv-precision`,
  any source's `circa` the neutral `date-approximation`. The tier is a render-time
  gloss, never a storage substitution: what the source said is always
  recoverable beside what the house concluded.
- **Leiden is its own answer.** In-text brackets and underdots ARE the
  reading-grain rendering (EpiDoc practice); they take no tier.

Storage changes under this doctrine are exceptional and named: the CIGS
accuracy column and the kaikki `uncertain` tag (both P76, both
rebuild-derived). Everything else joins at render through the one
module.
