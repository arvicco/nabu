# bomm fixtures

Retrieved 2026-12-27 from https://github.com/lemma-oc/BOMM, branch `master` at
commit `fba56eaf3b1ed577c4eb3a784127416f90cfd095` (2019-03-26): the Base de
l'occitan médiéval et moderne of Jean-Baptiste Camps and Gilles Guilhem
Couffignal — R. Anthony Lodge's edition of the accounts of the consuls of
Montferrand (1273–1319; Éditions en ligne de l'École des chartes 16, 2016),
segmented and lemmatised by hand against the lemmas of the DOM, and the
lemmatised opening of the romance of Flamenca.

Licence, the repository's README.md, verbatim: "Les textes médiévaux sont du
domaine public." with the Public Domain Mark 1.0 and "Medieval texts are free of
known copyright restrictions."; "Le reste est mis à disposition selon une licence
Creative Commons Attribution - Partage dans les Mêmes Conditions 4.0
International (CC BY-SA 4.0)." The markup and lemmatisation are that rest:
`attribution` (share-alike on what is passed on).

## Files

All under `xml/`, re-serialized through Nokogiri after the cut.

- `Montferrand_pos.xml` — the accepted grain (7,143,983 bytes upstream),
  TRIMMED: the teiHeader whole; the edition's front matter cut to its first
  division; of the eight registers, CC 155 (its first nine entries: CC1.9 carries
  a struck word, `<note ana="biffé">bozom</note>`) and CC 160 (its first twelve
  entries — a `<gap>` in CC6.11 — and its Occitan heading "Lo fait d ' Erbers");
  the glossary cut to its first six entries, the index of names to two, the notes
  to four.
- `Flamenca.xml` — the lemma layer's file (1,963,944 bytes upstream), TRIMMED to
  its first 400 tokens (Flamenca, Carcassonne manuscript ff. 1r–, "poissas lur
  dis tot en apert …"); the header's change log cut to three entries.
- `Montferrand.xml` — rejected-grain specimen (the earlier, partly lemmatised
  state of the edition, 6,021,322 bytes upstream): its header and the first three
  entries of its first register.

## Delivery grains

| grain | taken? |
|---|---|
| `xml/Montferrand_pos.xml` — the edition, every word with its DOM lemma | **the documents**: one per register (`urn:nabu:bomm:cc155` …), passage = entry (`…:CC1.1`) or Occitan heading (`…:h1`) |
| `xml/Flamenca.xml` — 15,030 lemmatised tokens, the opening of Flamenca | no document: the lemma layer laid on the held Carcassonne manuscript (`cometa`) — rule skip |
| `xml/Montferrand.xml` — the earlier state of the edition | rule skip |
| `README.md` | read for the licence only |
| `tsv/` (the same tokens as training tables), `models_pie/` (a 24 MB lemmatiser model), `referentiels/` (lemma and tag lists), `xsl/` (the project's transforms), `Camps-Couffignal_2017.pdf` (the article) | not fetched (outside the sparse cone) |

Upstream's count: the edition holds eight registers (CC 155, 174, 156, 157,
158, 159, 160, 539 — the front matter's "Les archives de Montferrand"); the
file 40,851 `<w>`, 40,740 of them in the registers' bodies. Dry parse of the
whole file 2026-12-27: 8 documents, 2,298 passages (2,293 entries + 5
headings; 97 entries the editor marks "Item illisible" carry no word and are
no passage), 40,133 tokens taken (the rest stand in the editor's notes and
additions), 40,062 with a lemma.
