# AshLI fixtures

- **Upstream:** Zenodo record 3634973, "Ashmolean Latin Inscriptions Project (AshLI) EpiDoc
  files" (Alison Cooley, University of Warwick; DOI 10.5281/zenodo.3634973, published
  2019-12-13): `AshLI.zip`, 1,781,494 B, md5 `bc35384b1667f9dd43a28887824fa539` (Zenodo's
  published checksum, verified), sha256
  `993982df1dcea784b1a6179f0faecd41a0a8e61925d9899cea30ebd0fff8fe2a` (the adapter's
  `RELEASE_SHA256` pin), via `https://zenodo.org/api/records/3634973/files/AshLI.zip/content`.
- **Retrieved:** 2026-11-29 (the whole zip, every member censused).
- **Licence:** the Zenodo record's license `cc-by-4.0` (Creative Commons Attribution 4.0
  International) → `license_class: attribution`. The records carry no `<availability>` of their
  own. Redistributed whole under CC BY 4.0, with this attribution.
- **Layout:** mirrors the unpacked zip (`AshLI/`, `__MACOSX/AshLI/`), so `discover` scans this
  directory as-is.

## Delivery grains in the zip (943 members) — and which the adapter takes

| Grain | Where | Taken? |
|---|---|---|
| Inscription record (one EpiDoc file per Ashmolean object) | `AshLI/*.xml` (470) | **TAKEN** — one document each, one passage per edition line |
| English translation (`div[@type="translation"]/p`) | inside each record | **TAKEN** — the -en siblings (461) |
| macOS AppleDouble resource forks | `__MACOSX/AshLI/._*` (471) | **REJECTED by rule** — `discovery_skips`; specimen `__MACOSX/AshLI/._AN_1960_1118.xml` |
| Finder metadata | `AshLI/.DS_Store` (1) | **REJECTED by rule** — counted with the forks (same packaging grain; not pinned — a binary listing of the zip's file names) |

## Files

| file | why this one |
|---|---|
| `AshLI/AN_1836_p_127_191.xml` | A marble funerary stele from Rome (TM 579112, Pleiades Rome), six lines, inline lemmata. |
| `AshLI/AN_1872_1489.xml` | A brickstamp dated by consuls to AD 123, three lines. |
| `AshLI/AN_1960_1118.xml` | A samian dish made at La Graufesenque and found in London: origin and findspot Pleiades ids side by side, an empty TM idno, EAGLE material ref. |
| `__MACOSX/AshLI/._AN_1960_1118.xml` | The rejected packaging grain (174 B AppleDouble). Dot-named, so the fixture sentinel's file listing does not enumerate it; it is kept here, outside `manifest.yml`, deliberately. |

All files are byte-identical copies of the zip members (sha256 of `AN_1960_1118.xml`:
`31b30edaa17e3769e7eb181cbb212a3254a15cb2a3b2828fcb94040751a69f55`).
