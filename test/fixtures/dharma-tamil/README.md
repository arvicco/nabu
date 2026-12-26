# dharma-tamil fixtures

Six whole real edition files from five of the DHARMA Task Force A
repos (github.com/erc-dharma/tfa-*-epigraphy, branch master), retrieved
2026-10-11 from the repo archives
(`https://codeload.github.com/erc-dharma/<repo>/tar.gz/master`),
unmodified. Each sits under its repo's directory name, mirroring the
canonical layout `canonical/dharma-tamil/<repo>/`. The fifth
(TamilNadu00011, the Śaka-era title) was added 2026-10-12, copied
whole from the synced canonical tree at the HEAD shown; the sixth
(Pallava00196, the regnal title) likewise, 2026-10-21.

| file | upstream HEAD at retrieval | what it pins |
|---|---|---|
| `tfa-sii-epigraphy/SII06_adapted/DHARMA_INStfaSIIv06p0i0012.xml` | `ee6061138af736912ef91f1cfa5e7829999fd848` (re-cut 2026-12-26 from `raw.githubusercontent.com/erc-dharma/tfa-sii-epigraphy/master/SII06_adapted/…`; first retrieved at the root, HEAD `dfa95be6729f162c0e7b70eea15c51da94520ff4`) | Centalai, Sundareśvara temple (SII 6, no. 12): **no `<licence>`** (the repo-level CC BY 4.0 fallback) and the edition tagged bare **`tam`** over romanized text (the alias); prose at line grain, a `<p>` without its own `<lb>` continuing the line |
| `tfa-tamil-outside-TN-epigraphy/DHARMA_INSTamilOutsideTN90002.xml` | `b2f53ec25e405c27a194b2887d238db20799924e` | Saint-Paul de la Réunion, temple of Subrahmaṇya: **CC BY-SA 4.0** in-file, **multilingual** — a French slab (`fra-Latn`, 1888) beside a Tamil one, textparts A/B with no lang on the edition div |
| `tfa-tiruvavatuturai-epigraphy/DHARMA_INSTiruvavatuturai00018.xml` | `5bb2e9f1bb19d59e817c4797d5ab3e7dea0141ee` | Peruṅkāṭṭu grant, Śaka year 1589: **verse** (one anuṣṭubh `lg`/`l` in Sanskrit inside a Tamil prose plate, `met` riding annotations), Telugu lines (`tel-Latn`), pb/lb folio-line numbering |
| `tfa-tamilnadu-epigraphy/DHARMA_INSTamilNadu00011.xml` | `ab94f9e525e2ce21938e63ac93fd80aa78a4e423` | Tiruvoṟṟiyūr, Ādhipurīśvara temple, time of Tammusiddhi, **Śaka era, year 1129**: a title pairing a regnal statement (verbatim-only) with an era-typed Śaka year in its rarer "Śaka era, year N" spelling (converted through config/eras.yml → 1207 CE); one Sanskrit anuṣṭubh in Grantha (`san-Latn`), CC BY-SA 4.0 |
| `tfa-pallava-epigraphy/DHARMA_INSPallava00196.xml` | `1b1b17c4df4990aba2c28101372e669fc9182d10` | Poṟpantal, time of Kampavarman, year 2: a **regnal-only** title (no era year) — converted through config/south_indian_reigns.yml (Kampavarman's accession held as a range → year 2 = 866–877 CE); Tamil prose, CC BY-SA 4.0 |
| `tfa-tamilnadu-epigraphy/DHARMA_INSTamilNadu01015.xml` | `ab94f9e525e2ce21938e63ac93fd80aa78a4e423` | Tirukkaḷar plate, time of Rājādhirāja, year 31: **no `xml:lang` anywhere** in the edition — the honest quarantine (one of two such files in the corpus) |

## Delivery grains

Upstream serves one TEI file per inscription at each repo root (the
accepted grain) — and, in tfa-sii since its December 2026 move, one
level down in per-volume folders `SII01_adapted/` … `SII41_adapted/`
(177 editions at `ee606113`; the root keeps only `~DHARMA_` drafts).
The SII fixture sits in its folder as upstream serves it; it is the
revision edited in the move (a `<p>` split, two readings, a translation
added). tfa-sii's `sii-corpus/` (the OCR'd printed volumes 1–4) and
`workflow-output/` (HTML renderings) are not editions and stay outside
the cone and discovery (pinned in the adapter test with copies of the
SII fixture placed there). REJECTED, each skipped by rule (counted in
`discovery_skips`, never quarantined): upstream's `_template` encoding
templates and `~DHARMA_` drafts (pinned synthetically in the adapter
test), and **skeletons** — records committed before their transcription
("skeleton — no citable text yet (upstream placeholder)"), two real
specimens added 2026-11-05, copied whole from the synced canonical tree:

| file | what it pins |
|---|---|
| `tfa-pallava-epigraphy/DHARMA_INSPallava00056.xml` | commentary + bibliography, **no edition div** |
| `tfa-pallava-epigraphy/DHARMA_INSPallava00026.xml` | an edition div holding only `<lb n="1"/>...` — the template's dots |

License: the first file and Pallava00056 carry no in-file grant; each
is covered by its repo's `LICENCE.txt` (Creative Commons Attribution 4.0
International). The others carry `<licence
target="https://creativecommons.org/licenses/by-sa/4.0/">CC BY-SA
4.0</licence>`. Redistributable here under those terms; credit DHARMA
(ERC grant no. 809994) and the editors named in each file's respStmt.

Recipe (re-cut): fetch each repo archive as above (or copy from
`canonical/dharma-tamil/<repo>/` once synced) and copy the six files
whole into `test/fixtures/dharma-tamil/<repo>/`.
