# eltec-srp-ijk fixtures

Real upstream samples from **srpELTeC-ijk** (github.com/jerteh/srpELTeC-ijk,
master @ 4bc4568b8c4d515a4a34924807ca0d70e94346d1, 2025-12-22; retrieved
2027-01-01), laid out as the repository lays them out.

Two files are TRIMMED real level-1 files: the `teiHeader` (and `front`) are
verbatim; the body keeps the first chapter's first block children, after which
the open `div`, `body`, `text` and `TEI` are closed. The other three files are
byte-identical copies. Nothing is hand-written.

## Delivery grains upstream serves

| Grain | Where | Taken? |
|---|---|---|
| ELTeC-plus level-1 TEI text | `level1/SRP<year><letter>_<Author>_<Title>.xml` (46) | TAKEN when the author's death year is established at or before the life+70 cutoff (42); the 4 texts by authors without an established death year are skipped by rule — one pinned here (`SRP1899b`) |
| viewer page for a text in another repository | `html-ext/SRP18801.html`, `SRP19191.html`, `SRP1920a.html` | REJECTED by rule (no text here; they load TEI from COST-ELTeC/ELTeC-srp-ext) — the Andrić page pinned here |
| viewer pages for the level-1 texts, project pages, styles, images | `html/`, `index.html`, `level1.html`, `css/`, `imgs/` | outside the sparse cone |

## Files

| File | Why |
|---|---|
| `level1/SRP1888a_MarkoC_Venecija.xml` | Марко Цар (1859-1953), the admitted author nearest the cutoff; a `front` titlepage with an Italian verse quote; firstEdition Задар 1888 |
| `level1/SRP1900c_MilkaG_Ciganka.xml` | root `xml:id="SRP1898c"` copied from another story's header — the urn comes from the file name |
| `level1/SRP1906c_MilanT_Rade.xml` | author "Трифуновић, Милан М. (1885?-1907)" — a qualified birth year; `pb` pages; `notes` furniture |
| `level1/SRP1899b_OlgaR_Provala.xml` | "Ракић, Олга (????-????)" — excluded by rule |
| `html-ext/SRP1920a.html` | Ivo Andrić's "Алија Ђерзелез" (1920) viewer page — rejected grain |

License: no statement upstream; the texts are public domain by their authors'
deaths (life + 70).
