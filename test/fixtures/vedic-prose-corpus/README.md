# Vedic Prose Corpus fixture (OliverHellwig/sanskrit, corpus/VPC)

Real bytes from github.com/OliverHellwig/sanskrit at commit
`8aeed5a1343d0e48b64eb32af8c00e8c6eb29359` (master, 2026-08-24), retrieved
2026-12-25. The adapter's workdir is `tree/` (the sparse cone's layout:
`corpus/readme.md` and `corpus/VPC/`).

## Delivery grains upstream serves (census of the whole folder, 2026-12-25)

- `corpus/VPC/<section>/<stem>.txt` — ACCEPTED, one document per text: 58
  texts in nine section folders (Aranyaka 3 · Brahmana 11 · Dharmasutra 4 ·
  Grhya 17 · Srauta 14 · Sulba 1 · Upanisad 1 texts; Grhya 3 · Srauta 4
  commentaries), a `#Key:value` header and 223,408 `<citation>\t<sentence>`
  lines (11 with an empty sentence → 223,397 passages).
- `corpus/VPC/<section>/corpus/<stem>.json` — ACCEPTED as the passages'
  silver lemma tokens: 58 files, one lemma list per line ({w, v}),
  1,840,001 lemma tokens, no surface forms.
- `corpus/VPC/<section>/translation/<stem>-<label>.txt` — 60 English
  renderings keyed by the text's citations. ACCEPTED (57) as sibling
  documents: 49 `-mt` → `<urn>-en`, 8 named (Caland, Keith, Oldenberg) →
  `<urn>-en-<translator>`. REJECTED by rule (3): the commentaries' `-mt`
  renderings, keyed by mūla line (`1.1.1`) rather than by the comment lines
  (`1.1.1.[1]`) — specimen `KauśS-Dārila-mt.txt` below.
- `corpus/VPC/readme.md`, `corpus/readme.md` — provenance prose (whole).

## Layout of tree/ (text and translation trims are whole lines, bytes verbatim)

- `corpus/readme.md`, `corpus/VPC/readme.md` — WHOLE.
- `Brahmana texts/PB.txt` — TRIMMED: the header plus content lines
  1,233–1,248 of 3,564 (10.4.5 … 10.5.11), which hold the two empty
  placeholders `<PB 10.5.3>` and `<PB 10.5.4>`.
  `corpus/PB.json` — the same header fields and lemma lines 1,233–1,246 of
  3,562 (the placeholders have none), re-serialized compactly — upstream's
  own JSON style, byte-identical when the whole file is re-serialized.
- `Brahmana texts/translation/PB-mt.txt` — TRIMMED: the lines carrying the
  window's citations. `PB-Caland.txt` — TRIMMED: its first 5 lines (4.1.1–).
- `Grhya texts/ĀpGS.txt` — TRIMMED: header + the first 11 content lines
  (citation `1.1` occurs twice); `corpus/ĀpGS.json` the first 11 lemma lines.
  `translation/ĀpGS-mt.txt`, `ĀpGS-Oldenberg.txt` — the first 10 lines.
- `Upanisad texts/MaitrU.txt` — header + the first 8 content lines (a text
  the DCS lacks); `corpus/MaitrU.json` the first 8 lemma lines.
- `Grhya commentaries/KauśS-Dārila.txt` — header + the first 8 comment
  lines; `corpus/KauśS-Dārila.json` the first 8 lemma lines;
  `translation/KauśS-Dārila-mt.txt` the first 4 lines (the rejected grain).

## Licence

No licence is stated for `corpus/`: the repository has no licence file,
its top `readme.md` is a title, and its one licence line,
`dcs/data/readme.md`, reads "The data of the DCS and any data in child
directories are licensed under the Creative Common BY 4.0 (CC BY 4.0)
license." — `corpus/` is not a child of `dcs/data`. Classed as the GRETIL
texts are (non-commercial), the gretil-lemmas ruling.
