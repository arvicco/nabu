# wiktextract fixture

Trimmed REAL excerpt of kaikki.org's raw wiktextract extraction of the
English Wiktionary edition,
https://kaikki.org/dictionary/raw-wiktextract-data.jsonl.gz
(3,082,476,978 bytes compressed; the plain
https://kaikki.org/dictionary/raw-wiktextract-data.jsonl is
26,613,558,507 bytes; both Last-Modified 2026-10-30; the enwiktionary
dump of 2026-10-01). Read 2026-12-12 by HTTP range requests on the plain
JSONL — never the whole file.

## Delivery grains

kaikki serves the raw extraction as one JSONL (one wiktextract record
per line — a word × part of speech × etymology section, every language
of every page, in extraction order), plain or gzipped; the module takes
the gzip. Per-language "postprocessed" files of the same extraction are
the retired route (labelled DEPRECATED upstream); `postprocessed/` keeps
the same-dump Aramaic lines of that route for the URN-stability check.
Other editions' extractions (de/fr/zh … Wiktionaries) and the error,
module, template and audio bundles are other deliveries, not fetched.

## Cut

`raw-wiktextract-data.jsonl.gz` — 10 complete lines, byte-verbatim in
dump order, gzipped (17,072 bytes uncompressed; sha256 of the
uncompressed body
1363bc665c523761954ca48a4ee55e9322877e0e50e88085677d0f924c09c5f9):

- the lines at byte offsets 3273950901, 3273951392, 3273952039,
  3273968554, 3273986236, 3273988191, 3273989542, 3273990477,
  3273991846 of the plain JSONL — Crimean Tatar avlaq, avlaqtan,
  avtobus, avtograf and the Aramaic אתרא and the four-record קריתא noun
  group (a homograph collision group: entry ids קריתא:noun, :2, :3, :4),
  the large Azerbaijani/Slovene/Uzbek lines between them left out;
- the line at byte offset 13662253349 — Proto-Semitic ʔanāku, whose
  descendants nest `"lang_code": "arc"` (the prefilter's false positive).

`postprocessed/kaikki.org-dictionary-Aramaic.jsonl` — the 5 lines of
https://kaikki.org/dictionary/Aramaic/kaikki.org-dictionary-Aramaic.jsonl
(Last-Modified 2026-10-30, the same extraction) whose `word` is אתרא or
קריתא (pos noun), byte-verbatim in that file's order (0-based lines
297–301).

## Refresh

Ranged GETs of the plain JSONL at the offsets above (each line ends at
the next newline). The per-language file will be removed upstream; the
`postprocessed/` cut is kept as the record of the retired route.
