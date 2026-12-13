# latin-wordnet-circse fixtures

`lwn31.ttl` — a trimmed real sample of the one data file of
https://github.com/CIRCSE/latinWordnet-revision (release tag v2.0, commit
4e91d7ffe8c5db74a61df98dbc29a9e4880ce066, retrieved 2026-12-13 from
https://raw.githubusercontent.com/CIRCSE/latinWordnet-revision/4e91d7ffe8c5db74a61df98dbc29a9e4880ce066/lwn31.ttl;
the full file is 47,819,551 bytes).

Kept verbatim, paragraph by paragraph (every statement is one
blank-line-separated paragraph upstream): the @prefix block, the Lexicon
node (with its licence and its first `lime:entry`), and every statement
whose subject is one of three lexical entries, their senses, or their
synsets:

- `l_391` babylon — one sense, a synset with five relation kinds;
- `l_130822` urbs — three senses, a hyponym link to its own synset;
- `h_1008` aduersus — a LiLa HYPOLEMMA entry whose later senses accrete in
  a second statement for the same subject further down the file;

plus two relation-target synsets on their own (08542298-n, 08936089-n).
Statements of other subjects that these blocks point at (l_88330 and the
like) are not included; their references dangle, as an ordinary trim does.

Delivery grains upstream serves: the repository carries `lwn31.ttl` (the
data) and `README.md` (the licence and credits) — nothing else. Inside the
file: lexical entries (the document grain's entries), senses, synsets. All
accepted; nothing is rejected.

Licence: README "## Copyright" — CC BY-NC-SA 4.0; the file's Lexicon node
names CC BY-SA 4.0 (wikidata Q18199165). The stricter grant is taken.
