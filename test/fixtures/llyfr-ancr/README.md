# llyfr-ancr fixtures

Retrieved 2026-12-24 from the Marburg research-data item "PoS-tagged
Middle Welsh texts from Oxford, Jesus College MS. 119" (Elena Parina;
contributors Raphael Sackmann, Marieke Meelen, Erich Poppe;
doi:10.17192/fdr/2.2, available 2018-12-05, this version 2020-12-08).
Item rights: "Creative Commons Attribution 4.0"
(https://creativecommons.org/licenses/by/4.0/legalcode.en).

Every file is whole, byte for byte, from the DSpace REST content
endpoint `https://open.uni-marburg.de/server/api/core/bitstreams/<uuid>/content`;
each body's md5 matched the repository's own checksum.

| file | bytes | what it pins |
|---|---|---|
| `Luc1.txt` | 3,026 | Rhybudd Gabriel (fol. 134r–134v); LF; 32 `<utt>` sentences, 328 tokens |
| `Rhinweddau.txt` | 2,732 | Rhinweddau Gwrando Offeren + Rhinweddau Gweled Corff Crist (128v–129r); mixed CRLF/LF; `#van//ADJ`, an emendation; 20 sentences, 284 tokens |
| `Trindod.txt` | 5,279 | Y Drindod yn un Duw (136r–137r); CRLF; two U+0004 bytes (line 1 opens with one); 34 sentences, 615 tokens |
| `readme_marburg.pdf` | 89,124 | the rejected grain: the deposit's description and file table |

## Delivery grains

The item's ORIGINAL bundle holds 17 files:

| grain | taken? |
|---|---|
| 16 tagged texts, `<Stem>.txt`, running `form/TAG` tokens with `<utt>` sentence ends | **the documents**, passage = sentence |
| `readme_marburg.pdf` | fetched, skipped by rule and counted (specimen here) |

The readme's table also names LlA-3v and LlA-4v (the contents page and
the colophon page); no file of either is deposited. The repository's
generated bundles are not deposit files and are not fetched: TEXT (32
full-text extractions of this version and the first), CC-LICENSE (the
licence text) and THUMBNAIL (an image of the readme's first page).

The deposit's other quirks sit inside files too large to keep whole and
are pinned by verbatim lines in `test/adapters/slash_pos_parser_test.rb`:
the `<utt` missing its `>` (Beuno.txt line 232), the tag-less `#dywedir`
(Lucidar.txt line 689), a sentence running across a line break (Beuno.txt
lines 218–219).
