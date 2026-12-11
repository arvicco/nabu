# calfa-inscriptions fixtures

Corpus Inscriptionum Armenicarum Electronicum — the machine-read notices of
the Divan hay vimagrutʻyan (Corpus of Armenian Inscriptions, vols I–X),
Calfa with Inalco. Data repository: github.com/calfa-co/armenian-inscriptions-data;
site: epigraphy.calfa.fr. Licence: "The data are released under the Creative
Commons Attribution-ShareAlike 4.0 licence" (the site's Data and How to cite
sections) — CC BY-SA 4.0, redistributable with credit, so the samples live
in the public tree.

Retrieved 2026-12-11 from commit `bb3a9d94cb822db889351e7733a02c2e358e5bf2`
(main, 2026-12-02):

- `notices/notices.jsonl` — 8 lines of upstream's `notices.jsonl`, byte-verbatim,
  in upstream order (the full file: 7,592 lines, 13,279,972 bytes).
- `corrections/corrections.json` — the `v3-n5` and `v5-n1` records of upstream's
  `corrections.json` (100 records), re-serialized in upstream's own style
  (sorted keys, one-space indent, UTF-8 — reproducing the full file
  byte-for-byte under that serialization was checked).

## Delivery grains upstream serves

| grain | where | taken? |
|---|---|---|
| notice (one JSON line: id, volume, page, numero, monument, description, transcription, nb_lignes, note, reference, scan pages, detector boxes, raw model text) | `notices.jsonl` | **yes — the document** |
| correction (a notice's corrected fields, crop, review status) | `corrections.json` (all) and `corrections/<id>.json` (one per notice, same records) | yes, as an overlay — the one-file form only |
| page scan | an object store (`armenian-catalogs.s3…/inscriptions/vol<N>/<page>.jpg`) | no — images, never fetched |
| site export (CSV / JSON / JSON Lines of the same two files) | epigraphy.calfa.fr, built in the browser | no — a rendering of the taken files |

Rejected by rule inside the taken file: a notice whose transcription (after
the correction overlay) is empty — the printed notice describes a lost or
illegible inscription without a text. Specimen: `v1-n53` (Ani, the
Holy Apostles church, stones found in the 1909 excavations). 244 such notices
in the full file; 7,348 + 244 = 7,592.

## The samples

| id | volume | why |
|---|---|---|
| `v1-n53` | I, Ani | the rejected grain: empty transcription |
| `v3-n5` | III, Vayots Dzor | a three-digit year `(931)` beside the era word `Թ⎣ՈՒԱ⎦Կ⎣ԱՆ⎦ԻՍ` (read through the signs); an empty, unreviewed correction record |
| `v3-n377` | III | khachkars, `(1569)`; two printed lines |
| `v3-n765` | III | a converted sum `(500) ՍՊԻՏԱԿ` (500 silver coins) — not a date |
| `v5-n1` | V, Artsakh | a reviewed correction shadowing transcription, description, note and reference; `(853)` |
| `v7-n305` | VII, Ukraine/Moldova | a bilingual tombstone: Armenian and Cyrillic lines, and a printed line that is a bare `/` |
| `v7-n344` | VII | a stele in basalt (material facet); a modern bare year (1879) with no editors' parenthesis |
| `v7-n568` | VII | a Polish epitaph in Latin letters, no Armenian line; marble |
