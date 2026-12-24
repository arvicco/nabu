# Classical Tibetan Corpus fixture (tibetan-nlp/classical-tibetan-corpus)

Real bytes from github.com/tibetan-nlp/classical-tibetan-corpus, retrieved
2026-12-24. The CoNLL-U, archive and brat files are identical between the
Zenodo v1.0 snapshot (record 4727108, `classical-tibetan-corpus-v1.0.zip`,
tree `30602d7`, 2021-03-19; sha256
`c71f98ea21347c5880e3926b0cd1bda426929a78c24ac2a24196bd916efe5b10`) and the
repository HEAD `ef1be0ab6cd226e6f5dff6371a2d1903b21c147b` (2021-06-30):
the three commits between them change only `README.md`, adding the per-text
metadata tables that state the licence. `tree/README.md` is the HEAD
README, whole.

The adapter's workdir is `tree/` (the cloned repository's layout); this
README and `manifest.yml` sit outside it because upstream's own README.md
is part of the tree the adapter reads.

## Delivery grains upstream serves (census of the whole tree, 2026-12-24)

- `conllu/<text id>.conllu` — ACCEPTED, one document per text: bu_ston
  10,155 sentences / 90,199 tokens, marpa 4,905 / 47,807, mdzangs_blun
  10,520 / 119,676, mila 1,965 / 60,537, taranatha 6,467 / 79,132 (34,012 /
  397,351). Comments: `sent_id` and `text` on every block; `text_en` on all
  1,965 mila blocks and nowhere else. MISC holds only SpaceAfter and
  Tokenid; no LEMMA is `_`.
- the `# text_en` comment lanes — ACCEPTED as the -en sibling documents:
  mila 1,965, marpa 181 and mdzangs_blun 55 (the last two from the
  -translated files). bu_ston and taranatha carry no English.
- `conllu/<text id>-translated.conllu` (marpa, mdzangs_blun) — REJECTED as
  Tibetan documents: the same tokens again in blocks of one or more
  sentences (page grain where the translation is page-aligned); only their
  English is read. Every block's sent_id equals the sent_id of the first
  plain-file sentence it covers (236 of 236 verified).
- `brat/<text>/<page>.txt|.ann` — REJECTED: the BRAT annotation tool's
  standoff working copy (1,450 page .txt files), "only provided for
  completeness" (README); plus Hill.txt / Nonverbs.txt lexicon lists and
  tool configuration.
- `archive/verbs-with-lemmas.txt`, `archive/nonverbs-with-lemmas.txt`,
  `nonverbs-with-lemmas.txt` — REJECTED as documents: the lemma lookup
  tables (word, tag, lemma), lexicon data.

## Layout of tree/ (trims are of whole sentence blocks, bytes verbatim)

- `README.md` — WHOLE (HEAD): the five metadata tables (title, author,
  genre, region, translation, annotator's notes with the composition dates,
  licence).
- `conllu/bu_ston.conllu`, `marpa.conllu`, `mila.conllu`, `taranatha.conllu`
  — TRIMMED: the first 4 sentence blocks of each.
- `conllu/mdzangs_blun.conllu` — TRIMMED: the first 4 blocks plus block
  `mdzangs_blun:156b:T23558`, the anchor of the translated block below.
- `conllu/marpa-translated.conllu` — TRIMMED: its first block
  (`marpa-translated:001a:T1`).
- `conllu/mdzangs_blun-translated.conllu` — TRIMMED: one block,
  `mdzangs_blun-translated:156b:T23558` (the smallest; the first is 145 KB).
- `brat/bu_ston/001a.txt` + `.ann` — WHOLE: one rejected standoff page;
  `brat/README.md`, `brat/annotation.conf` whole.
- `archive/README.md` — WHOLE: the legacy note stating the lemma lookup
  procedure.
- `archive/verbs-with-lemmas.txt`, `archive/nonverbs-with-lemmas.txt`,
  `nonverbs-with-lemmas.txt` — TRIMMED: the first 12 lines of each.

## License

The HEAD README's metadata tables, on each of the five texts: "| Licensing
| Creative Commons Attribution 4.0 International License (CC-BY) |". The
repository has no LICENSE file; the Zenodo record's licence field reads
"Other (Open)". Cite Edward Garrett, Nathan Hill, Samyo Rode, Nikolai
Solmsdorf and Sonam Wangyal (the README's citation line).
