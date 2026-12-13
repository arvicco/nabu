# bailly fixture

A re-packed REAL slice of the latin-dict StarDict build of Bailly,
*Dictionnaire grec-français*, 2020 digital revision ("Bailly 2020",
Gérard Gréco, André Charbonnet, Mark De Wilde, Bernard Maréchal).
Retrieved 2026-12-13 from the GitHub release v1.2 of
https://github.com/latin-dict/Bailly2020 (published 2021-04-30):

- `Bailly2020-stardict.zip` — https://github.com/latin-dict/Bailly2020/releases/download/v1.2/Bailly2020-stardict.zip,
  12,255,366 bytes, sha256
  `e4e4c793c42c612ef24f2498a1c0d178740afeec37b35c90bb69a5f050e776c7`.
  One top folder `Bailly2020-stardict/` holding:
  - `Bailly2020-grc-fra.ifo` (260 B, wordcount=110624,
    idxfilesize=2998158, sametypesequence=h, version=3.0.0),
    `Bailly2020-grc-fra.idx` (2,998,158 B), `Bailly2020-grc-fra.dict.dz`
    (8,987,442 B; 30,778,819 B gunzipped)
  - `Bailly2020-reference.ifo` (wordcount=1253), `.idx` (19,141 B),
    `.dict` (241,067 B, uncompressed)
  - `Bailly2020-grc-fra.jpg`, `Bailly2020-reference.jpg` (app icons)
  - `LICENCE.txt` (1,811 B)

Licence (`LICENCE.txt`, verbatim): "Gérard Gréco met à disposition cette
ressource électronique structurée, protégée par le code de la propriété
intellectuelle sur les bases de données (L341-1), selon les termes de la
licence Creative Commons : « Attribution-NonCommercial-NoDerivatives 4.0
International »." — CC BY-NC-ND 4.0, class nc. The fixture is a test
sample of the unaltered articles (the re-pack changes the container, not
one article byte).

## Delivery grains

The release serves three builds of the same articles:
`Bailly2020-stardict.zip` (**TAKEN**), `Bailly2020-mdict.zip` (MDict,
9,930,390 B) and `Bailly2020-slob.zip` (Aard 2 slob, 13,097,407 B) —
other app containers, not fetched. No TEI/XML or tab-separated build is
published. Inside the StarDict zip:

- `Bailly2020-grc-fra.*` — the dictionary, **ACCEPTED**; one index
  entry = one dictionary entry (110,624 = the .ifo's wordcount).
- `Bailly2020-reference.*` — the key to the author and work
  abbreviations, **REJECTED** by rule (apparatus); specimen pinned here.
- the two `.jpg` icons — **REJECTED** by rule; pinned whole.
- `LICENCE.txt` — the licence, pinned whole.

## Cut (the re-pack)

- `Bailly2020-grc-fra.idx` / `.dict.dz`: two runs of consecutive index
  entries in upstream index order — positions 20–27 (αἰακίς … αἰαντίς,
  holding the superscript homograph keys `αἰανής ²` and `αἰαντίδης ²`)
  and 29590–29625 (λόβιον … λόω, holding λόγος and the repeated keys
  λόγχη ×2 and λόχος ×2): 44 entries. Each headword is byte-verbatim;
  each article's bytes are copied verbatim from the gunzipped upstream
  dict and concatenated in index order, the offsets re-based to the new
  data; the data re-gzipped with Ruby's Zlib (gzip mtime 0 — a plain
  gzip without dictzip's random-access extra field, which the reader
  does not use).
- `Bailly2020-grc-fra.ifo`: upstream's file with `wordcount=44` and
  `idxfilesize=966` rewritten to the slice; every other line verbatim.
- `Bailly2020-reference.idx` / `.dict` / `.ifo`: the first 5 entries
  (A.Aphr … A.Lib), re-packed the same way (`.dict` left uncompressed,
  as upstream ships it); `.ifo` counts rewritten (`wordcount=5`,
  `idxfilesize=72`).
- `LICENCE.txt`, the two `.jpg`: whole, byte-identical.

## Refresh

Download the release zip, unzip, walk the `.idx` (headword NUL, then
big-endian u32 offset and size), take the same positions (check the
headwords match), copy their article bytes out of the gunzipped
`.dict.dz`, write the new `.idx`/`.dict.dz` and patch the two `.ifo`
counts.
