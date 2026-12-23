# nytud-uralic fixtures

Real upstream bytes from the Uralic old-text databases of the Research
Institute for Linguistics, Budapest (project "Languages under the
Influence", ERC_15_HU / OTKA 118079). Database pages:
<https://archive.nytud.hu/depts/tlp/uralic/dbases.html>; files on open
Apache directory listings under
<https://corpus.nytud.hu/people/eszter/uralic_preerc/> (robots.txt
disallows only `/cgi-bin`). Retrieved 2026-12-23. No licence is stated on
the pages, listings or files.

## Delivery grains (every grain upstream serves, per collection)

| grain | path under the collection | taken? |
|---|---|---|
| sentence-aligned merged file, every layer | `aligned/sentence/<name>_merged.txt` | **taken** — one document each |
| directory listing of the merged files | `aligned/sentence/` | held as the census (`listing.html`) |
| single-layer text files (transcription, Cyrillic, IPA, each translation) | `text/…` (`txt/…` for Steinitz) | rejected — the merged file carries them; specimen `rejected/munkacsiIII4_udm.txt.munkacsi` |
| morphological analysis | `morf/<name>_morf.txt` | not read (a token layer for a later packet); specimen `rejected/munkacsi_III4_morf.txt` |
| ELAN files | `final/*.eaf` (0.3–1.2 MB each) | rejected; not pinned (size) |
| audio | `audio/` (Paasonen only among the old texts) | rejected; not pinned |
| the databases' NEW texts (blogs, a magazine, folklore books of 1995–2013, recordings of 2011–2017) | `uj_szovegek/…` | rejected, never fetched; specimen `rejected/route_description_II_merged.txt` (yrk/uj_szovegek/Okotetto) |
| per-collection metadata tables | `archive.nytud.hu/depts/tlp/uralic/metadata/*.pdf` | transcribed into the adapter's TEXTS table, not fetched |

Collections taken (the "Old texts" of each database) and their listing
counts on 2026-12-23: `udm/regi_szovegek/Munkacsi` 6 ·
`udm/regi_szovegek/Wichmann` 12 · `kca/szurguti/regi_szovegek/Paasonen` 5 ·
`kca/szinjai/regi_szovegek/steinitz` 4 · `yrk/regi_szovegek/Lehtisalo` 13 —
40 merged files; a dry parse of all 40: 2,443 sentences.

## Files

- `canonical/<collection>/listing.html` — each collection's
  `aligned/sentence/` listing, whole.
- `canonical/munkacsi/munkacsiIII4_merged.txt` — whole (5 layers: IPA,
  Munkácsi's transcription, Cyrillic, English, Hungarian).
- `canonical/wichmann/wichmann23_merged.txt` — whole (IPA, Wichmann's
  transcription, Cyrillic, English, German). Sentence 11's transcription
  carries `ž` + U+0323 (not NFC: NFC composes U+1E93 ẓ + U+030C) — the
  encoding regression sample.
- `canonical/paasonen/paasonen1314a_merged.txt` — whole (IPA, English,
  Hungarian, German, Russian).
- `canonical/steinitz/steinitz4_merged.txt` — TRIMMED to its first 42 of 80
  blocks, byte-verbatim (IPA, Steinitz's transcription, Ruttkay-Miklián's
  transliteration, English, Hungarian, German). Sentence 41's English line
  prints "41." (the full-stop quirk).
- `canonical/lehtisalo/lehtisalo7_merged.txt` — whole (IPA, Hajdú's
  transliteration, Mus's transliteration, Cyrillic, English, Hungarian,
  German); numbering from 0.

Recipe: `curl` each URL in `manifest.yml`; for Steinitz keep the first 42
blank-line-separated blocks (`awk 'BEGIN{RS="";ORS="\n\n"} NR<=42'`).
