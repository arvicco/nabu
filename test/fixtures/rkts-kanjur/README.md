# rkts-kanjur fixtures

Retrieved 2026-12-11 from github.com/brunogml/rKTs at commit
0d1f88cb5d8eefc4c02c823ca6ad4ec6e277c179 (raw.githubusercontent.com),
laid out exactly as the adapter's sparse clone holds them. Every file is a
real upstream file; the volume e-texts and catalogues are TRIMS (whole
`<item>` lines / blocks kept verbatim, nothing rewritten). This README
stands in for upstream's own root README.md, which the clone also carries
and the adapter never reads.

Licence: the repository README — "The data is under the CC0 License. If
you use these files we ask you to provide a reference to this github
repository and to the rKTs project." The e-texts are Adarsha's
(etexts/README.md).

## Upstream's delivery grains

| Grain | Where | Taken? |
| --- | --- | --- |
| volume e-text, one `<item><p>folio-line</p><section/><text>EWTS</text></item>` per printed line | `etexts/H/<image-group>.xml` (Lhasa, 100 files), `etexts/J/<image-group>.xml` (Lithang, 110 files) | read; the LINE is the passage |
| edition catalogue, one `<item>` per text with `<loc>` volume/folio spans | `Collections/H Lhasa Kanjur/H.xml` (812 items), `Collections/J Lithang Kanjur/J.xml` (1,121) | TAKEN — one catalogue item = one document |
| bam po / chapter sub-spans inside a catalogue item (`<bampo>`, `<chap>`) | same catalogues | rejected — sub-text structure |
| the Derge catalogue | `Collections/D Derge Kanjur/D.xml` | read only as the rkts → Toh crosswalk |
| a volume file no catalogue item names | `etexts/J/1KG9977.xml` (the Lithang par byang) | rejected, skipped by rule |
| an empty volume file | `etexts/H/4126.xml` (0 bytes) | rejected, skipped by rule |
| the volume title page (folio 1a, before the first text) | every volume | rejected — no text owns it |
| Derge Kanjur/Tanjur e-texts (Esukhia — held as derge-kangyur/-tengyur), Old Tantra e-texts (`etexts/Gpb`), `etexts/Segmented`, pagination JSON, the other ~80 catalogues, Kernel, sql_export | elsewhere in the repo | outside the sparse cone, never fetched |

## Files

- `etexts/H/4036.xml` + `4037.xml` — Lhasa 'dul ba tha / da (volumes 10–11):
  the head and the tail of H6, a text spanning both volumes (the
  multi-volume citation rule), plus the 1a title-page lines.
- `etexts/H/4060.xml` — Lhasa sna tshogs ka (volume 34), folios 248b–255a:
  H21, H22, H23, three short Prajñāpāramitā sūtras sharing their boundary
  lines (252b2, 253a1).
- `etexts/H/4073.xml` — Lhasa mdo sde ka (volume 47): head and tail. The
  catalogue gives H95 1b1–575b7, H95a 575b7–581a6, H95b 581a6–, but the
  e-text volume ends at 470a4 with H95's colophon: H95 runs to the volume
  end (span note), H95a and H95b skip by rule.
- `etexts/H/4126.xml` — upstream's empty placeholder volume (0 bytes).
- `etexts/J/1KG9901.xml` — Lithang sna tshogs ka (volume 34), 164b7–167b4:
  J19 and J20, the same works (rkts 18 and 23) as H21 and H22.
- `etexts/J/1KG9928.xml` — Lithang mdo sde za (volume 61): J191 (with
  translators and their BDRC ids) and J192 sharing 61b4; the head and tail
  of J202(b).
- `etexts/J/1KG9977.xml` — the head of the Lithang par byang volume.
- `etexts/README.md` — upstream's e-text provenance table, whole.
- `Collections/H Lhasa Kanjur/H.xml` — items H6, H21, H22, H23, H95, H95a,
  H95b.
- `Collections/J Lithang Kanjur/J.xml` — items J19, J20, J191, J192,
  J202(b), and the catalogue's one ref-less item (rkts 825).
- `Collections/D Derge Kanjur/D.xml` — items D6, D18, D23, D94, D249,
  D250, D261 (the crosswalk rows the fixture texts need).

Line ranges kept (1-based, of the original file; line 1 is `<list>`):
4036 1–6, 6512–6516 of 6,516; 4037 1–5, 6930–6934, 7109 of 7,109;
4060 1–2, 3459–3549, 6174 of 6,174; 4073 1–5, 6555–6559 of 6,559;
1KG9901 1–3, 2618–2663, 4546 of 4,546; 1KG9928 1–3, 988–1009,
4819–4823, 5282–5285 of 5,285; 1KG9977 1–9, 935 of 935.
