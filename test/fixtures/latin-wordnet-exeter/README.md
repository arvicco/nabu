# latin-wordnet-exeter fixtures

`csv/` — trimmed real samples of the seventeen tables under `csv/` of
https://github.com/ThomasK81/latinwordnet2 (commit
a5620e46e81821d010ea88e1c778a0717f1a8c4f, the 2019-08-05 export; retrieved
2026-12-13 from
https://raw.githubusercontent.com/ThomasK81/latinwordnet2/a5620e46e81821d010ea88e1c778a0717f1a8c4f/csv/<name>).
Upstream names the tables `*.csv.bz2` but serves them as plain CSV; the
names are kept as served. Every line is copied verbatim (each fixture line
occurs as a line of the upstream table):

- lemmas + lemmas-synsets: chosen rows in upstream order —
  n: Aaron (58412, an L-prefixed synset), abactio (a0003, no synsets),
  apostola / apostolus (a2445: one id, two rows, different synsets), urbs
  (u1243); a: abactius (36336); r: urbanatim (u1233), urbane (28429);
  v: the two accedo rows (a0268 and the id-less one), which upstream's
  lemmas-synsets table holds in SWAPPED order;
- synsets: every synset the chosen rows name;
- relations: every row leaving those synsets, and every word-level row
  (W_SOURCE) leaving the chosen ids;
- semfields: the rows of every field code those synsets carry.

Delivery grains upstream serves: per part of speech (a, n, r, v) the
lemma table (the document grain — one dictionary document per part of
speech), its lemma–synset table, its synset table and its relation table,
plus the one semantic-field table and README.md (the licence). All are
read; nothing is rejected.

Licence: README — "All data is made freely available under a Creative
Commons Attribution-ShareAlike 4.0 International (CC BY-SA 4.0) license."
