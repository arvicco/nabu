# The token query

`nabu search --tokens PATTERN` asks the annotated texts word by word: a
word, or a short run of adjacent words of one sentence, described by its
form, its lemma, its part of speech and its morphology, in the bracket
notation corpus linguists know from CQP, CQPweb and Sketch Engine.

```
nabu search --tokens '[case="dat" & number="pl"]' --lang got
nabu search --tokens '[pos="ADP"] [case="dat" & number="pl"]' --lang got
nabu search --tokens '[lemma="λέγω" & mood="opt"]' --lang grc --count
```

The same query is the assistant's `nabu_search` with `tokens` (docs/mcp.md)
and the Search screen's *a word pattern* (docs/manual/nabu-server.md).
This page is the reader's reference: what a pattern may say, and which
keys each treebank family stores, so what each condition can find.

## The notation

One bracket per word; the brackets of a pattern are adjacent words of the
same sentence (the treebanks store one sentence per passage, so a match
never runs across a sentence boundary). At most six brackets; at least one
must hold a condition. `[]` is any word.

A condition is `NAME="value"` or `NAME!="value"`. Conditions are joined
with `&` (and), `|` (or) and `!` (not), grouped with parentheses:
`[(lemma="jus" | lemma="is") & case="dat"]`.

| Name | What it reads | A plain value |
|---|---|---|
| `word` (or `form`) | the word as written in the edition | folds both sides as text search does: accents and case optional |
| `lemma` | the dictionary form (the same keys `search --lemma` reads) | folds both sides as `search --lemma` does; a homograph number PROIEL writes on a lemma (`volo#1`, `εἰμί#1`) may be left off: `lemma="volo"` finds it, `lemma="volo#1"` too |
| `pos` | the Universal Dependencies part of speech: `NOUN`, `PROPN`, `VERB`, `AUX`, `ADJ`, `ADV`, `DET`, `PRON`, `ADP`, `CCONJ`, `SCONJ`, `PART`, `NUM`, `INTJ`, `PUNCT`, `X` | either case |
| `tag` | the treebank's own part-of-speech tag, verbatim (`Nb`, `V-`, `v3saia---`) | exact |
| a feature | the morphology, in the names of `--morph`: `case`, `number`, `gender`, `person`, `tense`, `mood`, `voice`, `aspect`, `degree`, `verbform`, `prontype`, `definite`, `polarity`, the Semitic `state`, `stem`, `conjugation`, and the other features a held treebank uses (`strength`, `inflclass` …) | lowercase, with the `--morph` aliases (`pl` = `plur`, `sg` = `sing`) |

A name the notation does not know is refused with the list of the names it
does know. A value holding a regular-expression character (`. * + ? [ ] ( )
{ } | ^ $ \`) is a regular expression over the whole stored value, read as
written (no fold): `[lemma="liugna.*"]`. `%c` after the closing quote
makes it ignore case. A backslash escapes a character: the UD Gothic lemma
`braiþs*` is `[lemma="braiþs\*"]`.

**The reference.** Each match names its passage's reference as the
treebank stores it — PROIEL and TOROT's citation part on the word
(`JOHN 1.1`, Cicero's `1.1`), a CoNLL-U `Ref=` in MISC (`MATT_7.15` in UD
Gothic), else a passage-level citation the parser kept (GLAUx) — printed
before the urn on the line and given as `ref` in JSON; a passage whose
words carry none names none.

A word with an ambiguous analysis (Diorisis, Menota, CorA, the PROIEL and
AGDT part-of-speech mappings below) matches when one of its readings
satisfies the whole bracket.

Not in the notation yet: repetition (`[]{1,3}`), named positions, and the
dependency tree — a word's head and relation (`show URN --tokens` prints
them; a query over them is the next step).

## What each family stores

The token annotations are stored per passage as the parser read them
(`annotations_json`, key `tokens`; adapters never rename upstream fields).
The query reads them through one reader (`Query::TokenView`); this table
is what that reader finds in each family.

| Family | Sources | word | lemma | pos (UPOS) | tag | morphology | head, relation (not queried yet) |
|---|---|---|---|---|---|---|---|
| CoNLL-U | ud, ainu-ud, old-nubian-ud, dcs, classical-tibetan, old-tibetan, digiliblt, ennius, oedt, damaskini, old-serbian-diac, achemenet | `form` | `lemma` | `upos` as stored | `xpos` | `feats` (every UD feature, as stored) | `head`, `deprel` |
| PROIEL XML | proiel, torot | `form` | `lemma` | `part_of_speech`, mapped (below) | `part_of_speech` | `morphology` (ten positions: person, number, tense, mood, voice, gender, case, degree; strength and inflection not decoded) | `head_id`, `relation` |
| AGDT XML | glaux, perseus-latin-treebank, papygreek | `form` | `lemma` | `postag` slot 1, mapped (below) | `postag` | `postag` slots 2–9 | `head`, `relation` |
| Diorisis | diorisis | `form` | `lemma` | — | — | `analyses` (every Morpheus reading) | — |
| ETCBC | bhsa; extrabiblical (word and lemma only: the façade decodes bhsa's features alone) | `form` | `lex_utf8` | — | — (the ETCBC `sp` is not read) | `gn`, `nu`, `ps`, `st`, `vs`, `vt` | — |
| Abegg | dss | `form` | `lex`, `lex_utf8_etcbc` | — | — | `morpho` and its decomposed fields | — |
| OSHB | oshb | `form` | `lemma` | — | — | `morph` | — |
| CorA | rem, ren, ref | `form` | `lemma` | — | `pos` | `msd` (rem, ren), `morph` (ref) | — |
| Other façade tagsets | goo300k (`msd`), menota (`msa`), coptic-scriptorium (`pos`), ceipom (`pos_code`), helipad (`pos`), corph (`analysis`), aes, traces, corpus-coranicum (their own fields), tla-hf (`gloss`), quranic-corpus (`features`), rea (`inflection`), geste and freem (`msd`), ocp (`msd`) | `form` | `lemma` or the source's lemma keys | — | `pos` where the source stores one | decoded by `Query::MorphFacets` (its class note has each census) | — |

A dash means the family carries no such key the reader can name, so a
condition on it never matches there — an honest absence, the morphology
façade's rule. ORACC tokens carry a name-tag `pos` (N, PN, GN, V …) and no
inflectional morphology: `tag` reads it; `pos` and the features never
match.

**Part of speech.** UD treebanks store UPOS. PROIEL and AGDT tags are read
as UPOS, as a set of alternatives where the tag does not decide between
two (the UD conversion of the PROIEL treebanks writes the demonstrative
`Pd` as PRON standing alone and DET beside a noun; neither family sets
auxiliaries apart from verbs; AGDT does not set proper nouns apart):

| PROIEL | UPOS | PROIEL | UPOS | AGDT slot 1 | UPOS |
|---|---|---|---|---|---|
| A- | ADJ | Pc, Pk, Pp, Pr | PRON | n | NOUN, PROPN |
| C- | CCONJ | Pd, Pi, Ps, Pt, Px | PRON, DET | v | VERB, AUX |
| Df, Dq, Du | ADV | Py | DET, PRON | t | VERB |
| F-, X- | X | R- | ADP | a | ADJ |
| G- | SCONJ | S- | DET | d | ADV |
| I- | INTJ | V- | VERB, AUX | l | DET |
| Ma | NUM | Nb | NOUN | g | PART, ADV |
| Mo | ADJ, NUM | Ne | PROPN | c | CCONJ, SCONJ |
| N- | PART | | | r, p, m | ADP; PRON, DET; NUM |
| | | | | i, e; u; x | INTJ; PUNCT; X |

**Which tokens are words.** A CoNLL-U multiword-token range line (the
members carry the analyses) and empty node, a PROIEL empty token (no
form), and the artificial nodes GLAUx inserts for elided words are not
words of the sentence: a bracket never matches them and adjacency skips
them.

**The features a treebank may name.** Beside UD's universal features and
the façade's own names, the notation knows the language-specific UD
features the held treebanks carry, counted over the 71 UD treebank samples
kept as test fixtures (2026-12-30): `inflclass`, `adptype`, `nametype`,
`compound`, `numform`, `advtype`, `nounbase`, `hebbinyan`, `style`,
`subcat`, `analyt`, `variant`, `parttype`, `strength`, `clitic`, `rel`,
`pronclass`, `verbstem` and others (the full list is
`Query::TokenPattern::KNOWN_FEATURES`). A layered feature
(`Number[psor]`) is not in the notation.

## How it reads, and what bounds it

The token annotations have one index: the lemma index (the passages per
folded lemma). So:

- a pattern with a plain `lemma="…"` in a bracket's top-level `&` reads
  only the passages the lemma index lists for the RAREST such lemma — the
  cost of `search --lemma … --morph …` — and with `--source` keeps them
  to that source's documents before any is read, so a common lemma (ἐν,
  καί, ὁ) never spends the walk on other sources' passages; a lemma the
  index lists nowhere is walked for instead (the walk below);
- any other pattern walks the scope's passages in passage order — one
  language's, or one source's document by document — reading and decoding
  their annotations 500 at a time.

The scope is required (`--lang` or `--source`). The page stops the walk
once it is full, so a common pattern costs a page. The walk reads at most
50,000 passages and says so when it stops there; `--count` reads to the
same ceiling and says "at least" when it stops; `--scan` lifts the
ceiling. Gothic's few thousand annotated sentences are read whole in a
second or two; on a language with hundreds of thousands of annotated
sentences (Ancient Greek, Latin) a rare pattern without a lemma meets the
ceiling, and `--source` narrows the walk to one treebank.

**What would make it an index read.** A token-feature postings table in
`fulltext.sqlite3`: one row per (feature=value, passage) for every
distinct feature value, part of speech and tag a passage's words carry
(`case=dat`, `pos=NOUN`, `tag=Nb` …), with the passage's language, built
by the index stage beside the lemma table from the same façade decode.
A pattern would then read the passages holding all its brackets'
necessary values off the index and decode only those. Its cost: one more
decode of every annotated passage at index time (the token query's own
walk, paid once), and rows of the order of a few times the lemma table's
— tens of millions of rows, a few GB. It is a fulltext table built by the
index stage, so it arrives only with a full rebuild; it is not built.
