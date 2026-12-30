# Lemma enrichment — what `nabu lemma-enrich` does and why

*The plain-language companion to the silver-lemma lane: what it
builds, what it costs, what it can and cannot promise. Setup mechanics
live in [manual/silver-lemma-venv.md](manual/silver-lemma-venv.md);
the sibling explainer for semantic search is [embed.md](embed.md).*

## The problem it solves

The classical languages are heavily inflected. A Latin noun wears a
dozen different endings; a verb can wear well over a hundred. *Rex*,
*regis*, *regi*, *regem*, *rege*, *reges*, *regum*, *regibus* are all
one word — "king" — but to a plain text search they are eight
different strings. Search for one and you miss the other seven.

The fix scholars have always used is the **lemma**: the dictionary
headword that stands for all of a word's forms. When every word in a
passage is tagged with its lemma, you can search by *word* instead of
by *spelling* — `nabu search --lemma rex --lang lat` finds every king
in every case and number, in one query.

The catch: someone has to do the tagging. A minority of the library
came with lemmas — the **treebanks**, corpora where scholars
hand-verified every single word (we call that coverage **gold**). The
great mass of Latin — the 85-million-word Corpus Corporum, the
Croatian and Italian neo-Latin collections, and the rest — arrived
with no lemmas at all. Lemma search simply cannot see those texts.

`nabu lemma-enrich` closes that gap with a machine.

## Gold and silver — the honesty system

A neural tagger reads each untagged passage and proposes a lemma for
every word. Machine output is good but not gold, and the library never
pretends otherwise:

- **gold** — a human verified it (the treebanks' own annotations);
- **silver** — a machine proposed it (this lane, and a few corpora
  whose upstream shipped automatic annotations).

Every count, search hit, and frequency figure that rests on silver
rows is **labeled** `[silver]` wherever it appears, silver counts are
tallied separately from gold ones, and `--gold-only` restricts any
lemma search to human-verified rows. A machine guess is never
mistakable for scholarship — but it makes eighty-five million words
searchable that were dark before.

How good is the machine? Measured, not assumed: on held-out
gold-annotated passages the Latin model scores **~99%** on text like
its training data and **75–89%** on text further from it (medieval and
neo-Latin drift from the classical training corpus). The
`--spot-check` mode re-runs that measurement any time, on your own
library, and writes nothing.

## What it looks like at the desk

Before the campaign, `search --lemma` over Latin answers only from the
treebanked slice. After it, the whole Latin shelf answers:

- *Every king in the Vulgate and the sermons that quote it:*
  `nabu search --lemma rex --lang lat` — all eight-plus surface forms,
  one query, silver hits labeled.
- *A word study across a millennium:* how does *gratia* behave in
  classical prose vs. twelfth-century theology? Lemma search plus the
  date filters turns that from weeks of collecting into a query.
- *From attestation to dictionary:* a lemma found in the wild links
  straight into the `define` desk (Lewis & Short and the other held
  dictionaries) and the `etym` desk walks it toward reconstructed
  ancestors.
- *Honest counts:* frequency views show gold and silver tallies side
  by side, never blended.

## What `bin/nabu lemma-enrich lat` actually does when it runs

1. **Census first.** It counts the language's live passages and
   reports: how many already carry lemmas of any tier (those are
   *never touched* — gold is sacred), how many the machine has already
   done, and the uncovered remainder with an honest time estimate.
   `--dry-run` runs only this step and stops.
2. **The uncovered slice only.** The model — a local, CPU-run tagger
   inside a Python sandbox on this machine; no text leaves the box —
   processes exactly the passages that have nothing. Batches stream
   through one worker process, and progress ticks as it goes.
3. **Results land on a shelf, not in the database.** Hours of compute
   are expensive to redo, so the raw model output is stored like the
   owner's own material — on a permanent shelf that database rebuilds
   never destroy. Each batch is saved as it lands and the campaign
   checkpoints continuously: interrupt it at hour three and you lose
   at most half a minute of work; re-fire the same command and it
   continues where it stopped.
4. **The rebuild projects the shelf itself.** After a campaign,
   `--index` (or `--index-only` any time) projects the shelf into the
   live search index at once. `nabu rebuild` drops the index and builds
   it afresh, and then projects every language on the shelf as the last
   stages of the run — the same pass as `--index-only`, one stage per
   language, each priced in the plan the rebuild prints before it
   starts, narrated in its log, and fatal to the run if it fails.
   Nothing is left to run by hand after a rebuild. An incremental
   rebuild keeps the index, so it projects a language again only where
   the run dropped its rows (the whole index re-derived, or a replayed
   source carrying that language). Silver rows stay labelled as silver
   wherever they are shown.

## Honest limits

- **One language wave at a time.** The lane runs Latin through the
  model and Classical Syriac through a lookup (below). Greek is measured
  and planned, but each language gets its own verification wave before
  it is wired — accuracy claims are earned per language, not
  extrapolated.
- **Classical Syriac is a lookup, not a model.** `lemma-enrich syc`
  matches each word's consonantal spelling exactly against the 65,000
  word forms of SEDRA, the Syriac lexical database of Beth Mardutho, and
  writes the lexeme's headword. Against the hand-checked lexemes of the
  ETCBC Peshitta New Testament (109,640 words) a single-candidate match
  is right 99.8% of the time; a spelling SEDRA gives several lexemes for
  keeps all of them, marked ambiguous, and the right one is among them
  99.9% of the time. That text is the one SEDRA was built from, so the
  figure is a ceiling: on a sample of the Digital Syriac Corpus 82% of
  words find a SEDRA form at all. SEDRA's licence is non-commercial
  (CC BY-NC 4.0), and the lane's records say so.
- **Classical Tibetan is ACTib's tagging, not ours.** `lemma-enrich xct`
  reads the Derge Kangyur only. ACTib v2.0 (Meelen, Hill & Faggionato,
  CC BY 4.0) segmented and part-of-speech tagged the eKangyur by machine
  ("no manual correction was involved"; its method paper reports an
  end-to-end accuracy of 91.99%). The lane joins ACTib's lines to the
  held passages through Nabu's published anchor map and keeps a line only
  when ACTib's words spell the passage exactly — 456,692 of the 458,972
  passages; the rest, where ACTib's text differs or is absent, gain
  nothing and are counted. Each word keeps ACTib's tag on the shelf; its
  lemma is a lookup in the Classical Tibetan Corpus tables by word and
  tag (that project's own rule), with no context, so a verb form two
  verbs share keeps both. The final tsheg of a lemma is dropped.
- **Cross-domain accuracy is the real number.** ~99% holds on
  classical-style text; medieval abbreviations, orthographic drift,
  and neo-Latin coinages pull the model down into the 75–89% band.
  That is still transformative for search — and it is exactly why
  silver is labeled and gold is never overwritten.
- **Provenance is pinned.** Every shelf record carries the model name
  and version that produced it. Upgrading the model is a deliberate
  act between campaigns (spot-check first), never a silent drift.
- **The model needs a one-time setup.** The tagger and its language
  model install with one idempotent command; after that, campaigns run
  fully offline.

## Setup and commands, in order

```
bundle exec rake tools:stanza[la]           # one-time: venv + tagger + Latin model
bin/nabu lemma-enrich lat --dry-run         # census + honest ETA; runs nothing
bin/nabu lemma-enrich lat --spot-check 200  # score the model against gold; writes nothing
bin/nabu lemma-enrich lat                   # the campaign (hours; interrupt and re-fire freely)
bin/nabu lemma-enrich lat --index-only      # when satisfied: project the shelf into search
bin/nabu search --lemma rex --lang lat      # use it

bin/nabu lemma-enrich syc --dry-run         # Syriac: census; no setup needed
bin/nabu lemma-enrich syc --index           # the SEDRA lookup (minutes), then project the lane

bin/nabu lemma-enrich xct --dry-run         # Tibetan: census; needs actib, nabu-data, classical-tibetan
bin/nabu lemma-enrich xct                   # the ACTib join over the Kangyur (minutes)
bin/nabu lemma-enrich xct --index-only      # project the lane into search
```

The shelf lives under `local/shelves/local-lemmas/` beside the owner's
other permanent material, written only through its sanctioned gateway.
Rebuilds never drop it, and every rebuild projects it again by itself
(measured on the full library: Latin about 43 minutes, Classical Tibetan
about 12, Classical Syriac about 2).
