# eBL Fragmentarium fixture (P31-3)

Trimmed real slice of the eBL Fragmentarium bootstrap snapshot — Zenodo
record 10018951, "Transliterated Fragments of the Electronic Babylonian
Literature Project (eBL)", DOI 10.5281/zenodo.10018951, published
2023-10-18 (Yunus Cobanoglu; companion code repo
ElectronicBabylonianLiterature/transliterated-fragments @ 9b77f70b).

- Retrieved: 2026-07-19
- Source file: `fragments.json` from
  <https://zenodo.org/records/10018951/files/fragments.json>
  (73,854,507 B; Zenodo md5 `71538e2d86c8ba6d47f499892bb3e5d3` verified
  byte-for-byte on download; full-file sha256
  `4e970d8713315ca9559fb9dfd79956d5b19b1debb9941c22f8bed0339745d753`,
  pinned in `Nabu::Adapters::Ebl::SNAPSHOT_SHA256`)
- Upstream shape: ONE single-line JSON array of 23,289 fragment objects,
  each with a non-empty eBL-ATF `atf` field.

## Trim recipe

`fragments.json` here is a JSON array of **14 member objects copied
byte-verbatim** from the upstream array (spans located with a streaming
`raw_decode` walk; members joined with `", "` inside `[` `]`, preserving
upstream relative order). No member was edited; the K.5808 twin appears
twice because upstream carries the byte-identical duplicate at array
indexes 999/1000.

| _id | upstream index | why |
|---|---|---|
| K.11360 | 0 | smallest cdliNumber carrier; `@column N'` without a surface |
| K.12174 | 43 | `// F K.2198+ …` parallel riders on text lines |
| K.13942 | 145 | `%sux` shifts, `A+N'` sigla labels, `// (Instructions of Šuruppak N)` parallels, `#note` rider |
| K.2954 | 795 | `// (UḪ V 52)` BEFORE any text line (document-level parallel); interlinear `($___$)` bilingual |
| K.5808 | 999 + 1000 | the byte-identical duplicate `_id` — first-wins skip-by-rule |
| IM.75911 | 1693 | translation extents `#tr.en.(r i 4'):` AND the dotless `#tr.en(r i 8'):` spelling |
| BM.47447 | 1966 | the ONLY `#lem`-bearing fragment corpus-wide (71 lines); `$ obverse` state-line, blank lines |
| IM.61678 | 4128 | structured king/year `date` field; `#tr.en.(o 4):` extent; `@date` discourse division; Ur III `%sux` |
| K.21002 | 6657 | zero text lines (states only) → metadata-only document |
| 1868,0523.2 | 8509 | the deposit README's own exemplar: `#tr.en` + `@i{…}` markup, `#note`, `$ single ruling`, comma museum number |
| U.7321 ? | 16087 | the one whitespace-bearing `_id` corpus-wide; `$ obverse` |
| K.20565 | 20876 | `editedInOraccProject: saao` + cdliNumber → double edge |
| N.7458 | 22414 | uniform `%es` (Emesal) fragment; `period: "None"` sentinel |

## License (recorded verbatim at fixture time — the claims conflict)

JOHD data paper 10.5334/johd.148 ("Transliterated Cuneiform Tablets of
the Electronic Babylonian Library Project", 2024), License section:

> eBL fragments Python code: MIT License
>
> Data (fragments.json): Attribution-NonCommercial-ShareAlike 4.0
> International (CC BY-NC-SA 4.0).
>
> Photographs: Reproduction of the images requires explicit consent from
> both the funding projects, the relevant institutions, as well as the
> institutions in which the cuneiform tablets are kept.

Zenodo record 10018951 license field: `cc-by-4.0`.

nabu holds the source at `license_class: nc` (the conservative reading)
until the maintainers clarify which claim governs. Photographs are entirely
out of scope. The Corpus side of eBL (Gilgameš chapter editions) is NOT
in this deposit and NOT covered by these grants — out of scope.

## The refreshed workdir (`refreshed/`) — the live API's shape

`refreshed/` is a whole workdir as a refresh read leaves it: the snapshot
beside one retrieve-all batch.

- `refreshed/refresh/batches/skip-000000.json`: a trim of ONE answer of
  <https://ebl.badw.de/api/fragments/retrieve-all?skip=0> (retrieved
  2026-12-26 over HTTP/1.1; `HTTP/1.1 200 OK`, `Server: waitress`,
  7,042,841 B, sha256
  `f704ee182dbc696537c479e0747cc858f24ad554f7c83640a6b949543528a1be`;
  the answer took about three minutes). Upstream's envelope is
  `{"totalCount": 39884, "fragments": [...]}` — 1000 fragments; the trim
  keeps the envelope's opening bytes and 12 member objects copied
  byte-verbatim in upstream order (spans located by a string-aware depth
  walk; members joined with `", "`, closed with `]}`). Two more asks of the
  same URL on the same day (one at the former host ebl.lmu.de) were dropped
  by the server with an empty reply after 152 s and 200 s.
- `refreshed/fragments.json`: K.11360 (snapshot index 0) and BM.47103
  (index 17925) byte-verbatim from the Zenodo snapshot — BM.47103 is the
  fragment the batch also carries (the same urn from both shapes), K.11360
  one the batch does not (kept from the snapshot).

| _id | batch index | why |
|---|---|---|
| 1882,0522.533 | 64 | `archaeology.site` Nineveh + excavation number; an Assyrian eponym date (`eponym.date` "648") |
| BM.109154 | 84 | `accession` object with an empty `accessionLegacy` (the string joined from the object) |
| BM.123443 | 109 | `archaeology.excavationNumber` ("Nineveh" 73) |
| BM.17235 | 128 | `dateLegacy` "Unknown Ruler" (not carried) |
| BM.30119 | 132 | `archaeology.site` Uruk; Seleucid-era date; `#tr` lines |
| BM.32648 | 194 | `acquisitions` (the modern purchase — not carried) |
| BM.33838 | 253 | `namedEntities` (ids and types only — not carried) |
| BM.35224 | 383 | `colophon.individuals`; Seleucid-era date |
| BM.36893 | 487 | an eBL-ATF control line (`& row 1'`) — a state, never a passage |
| BM.40586.A | 724 | the suffixed museum number (`museumNumber.suffix` "A") |
| BM.41096 | 746 | a king date carrying only `{"orderGlobal"}` |
| BM.47103 | 907 | also in the snapshot: `accession` object + `accessionLegacy`, `museum` code |

Delivery grains of the live API: retrieve-all (the batch, taken), the
per-fragment route `/api/fragments/<number>` (the same fragments one
request each — not taken), photographs (out of scope). The batch serves
the guest view: restricted fragments are left out of `totalCount`
(39,884 against the statistics page's 40,351 transliterated).

License on eBL's own About page (Library), verbatim: "The editions in the
Library are published under a Creative Commons
Attribution-NonCommercial-ShareAlike 4.0 International License, which
allows the non-commercial redistribution of material as long as
appropriate credit is given." (read 2026-12-26 in the project's frontend
source, `src/about/ui/fragmentarium.tsx`) — `license_class: nc`.
