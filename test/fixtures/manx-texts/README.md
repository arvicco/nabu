# manx-texts fixtures

Real files from the Manx corpus repository
<https://github.com/david-allison/manx-search-data>, master at
`cde76d27d51376795f284c451cb76f7057db4ec4` (committed 2026-12-07),
retrieved 2026-12-11 by a depth-1 clone (the Giense Manninagh CSV in
full and the two further rejected specimens added 2026-12-12 from a
clone at the same commit; Slattysyn 1936 and Goody Blake as Harry Gill
added 2026-12-13 from the held canonical clone, still at the same
commit). Paths below `tree/` and
`defects/` are upstream's own repository paths.

## Delivery grains upstream serves

- **The work directory** under `OpenData/` (829 at the pin): a
  `manifest.json.txt` (JSON metadata), a `document.csv` (the text, one row
  per line or paragraph, Manx and English columns plus optional ones) and a
  `license.txt` (per-layer licence statements). A work directory may hold
  further works. **Taken as the document** when its latest stated year is
  before 1930, or when it is anonymous (the manifest's author statement
  leads with "unknown", alone or qualified after a comma or a slash) and
  published to 1955; otherwise
  rejected by rule (a modern work), or rejected as undated when neither
  the manifest nor the rows carry a year.
- **Collection-level `license.txt` / `README.md`** (Carn's permission
  note and readme, a video series' readme): furniture, rejected by rule.
- **The repository root `README.md` and `LICENSE`** (the MIT licence of
  the validation code): furniture, rejected by rule.
- **The C# validation suite, `BrokenData/`, `TestData/`, `docs/`,
  `tools/`, `.github/`, `.idea/`**: outside the sparse checkout the fetch
  declares (`/OpenData/`, `/README.md`, `/LICENSE`), never fetched.

## The tree (`tree/` — the conformance workdir)

| Path | Grain | Kept |
|---|---|---|
| `OpenData/NedBeg/Ayr yn Toilshey/` | work, taken (c. 1906–1907; Manx / English / Diplomatic) | whole |
| `OpenData/Homilies/Balley Beg/` | work, taken (1823; period English, Manx Original, Page) | manifest + licence whole; CSV lines 1–11 of 86 |
| `OpenData/Acts/Slattysyn 1908/` | work, taken (1908; a ManxColumnLanguage `en` row) | manifest + licence whole; CSV lines 1–13 and 92–93 of 94 |
| `OpenData/Brooillagh 2/` | work, taken (no manifest date: the rows' Date cells, 1794–1912) | manifest + licence whole; CSV lines 1–6 of 545 |
| `OpenData/secular printed material - 1921 - 1973/Giense Manninagh/` | work, taken (dated 1939-02-17, author "Unknown": anonymous, published to 1955) | whole |
| `OpenData/Acts/Slattysyn 1936/` | work, taken (dated 1936-07-06, author "unknown, Manx read out by Archdeacon Kewley, likely author of the Manx": anonymous, qualified) | manifest + licence whole; CSV lines 1–9 of 56 |
| `OpenData/secular printed material - 1921 - 1973/Goody Blake as Harry Gill/` | work, taken (dated 1942-12-01, author "Unknown / William Wordsworth (in notes)": anonymous, qualified; the licence heading "based loosely on an English original" names no English layer, so the modern translation stays out) | manifest + licence whole; CSV lines 1–9 of 137 |
| `OpenData/secular printed material - 1921 - 1973/Correspondence in Manx 2/` | work, REJECTED (dated 1939-01-24, author J. Gell — named) | manifest + licence whole; CSV header line only |
| `OpenData/secular printed material - 1974 - 1990/Fockle Ayns Dty Cleash/Ard-choonceil/` | work, REJECTED (dated 1975-03-01, author "Unknown" — anonymous but after 1955) | manifest + licence whole; CSV header line only |
| `OpenData/Carn/README.md`, `OpenData/Carn/license.txt` | collection furniture, REJECTED | whole |
| `README.md`, `LICENSE` | root furniture, REJECTED | whole |

## The defect (`defects/`)

`OpenData/NedBeg/A Parable Against Persecution in Imitation of Scripture
Language/` (1907): manifest and licence whole, CSV lines 1–9 of 16. Line
9 carries the byte `0x92` (a Windows-1252 right quote) twice inside UTF-8
text (file byte offsets 3699 and 3704), so the work quarantines as not
valid UTF-8 — the one damaged work of the 451 taken at the pin.

All CSV trims are whole physical lines, every kept line byte-identical.
The works kept are public domain in their Manx (and, where kept, their
period English) and CC BY 4.0 in the transcribers' corrected Manx and
English, per each `license.txt`; Giense Manninagh is an anonymous 1939
newspaper report, out of copyright 70 years from publication. The
rejected modern specimens keep no text, only their metadata.
