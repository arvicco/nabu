# Ambuda fixtures (ambuda.org — the online Sanskrit library)

Real files from Ambuda's TEI export, retrieved 2026-12-11 from the
downloads page <https://ambuda.org/texts/downloads/>:
`ambuda-xml.zip` (served from
`https://d2qwxvec4qlzjt.cloudfront.net/text-exports/ambuda-xml.zip`
after a 302; 7,749,659 bytes, Last-Modified 2026-05-12, 345 members:
344 TEI files + `metadata.json`). Everything kept is byte-verbatim
upstream; trimmed files are cut at element boundaries with the
enclosing `</div></body></text></TEI>` reinstated.

## Delivery grains upstream serves

| Grain | Taken? |
|---|---|
| `ambuda-xml.zip` — one TEI file per text, "All of our other export types … are derived from these files" | **taken**: document = one TEI file (`urn:nabu:ambuda:<slug>`) |
| `metadata.json` (inside the zip and as its own download) — the catalogue | taken as document metadata (author, collections, source edition, licence, proofing status, parent text) |
| `ambuda-text.zip` — the plain-text twin "derived by transforming our XML files" | rejected (specimen: `karnabharam.txt`, its first 40 lines) |
| `tei-headers.xml` — the headers alone, one `teiCorpus` | rejected (specimen: `tei-headers.xml`, the corpus header + the first two TEI headers) |
| per-text reader pages, PDF and EPUB exports | rejected (renderings), not pinned |
| texts in another language than Sanskrit (2 in the build, both Hindi) | rejected by rule (specimen: `ramarakshastotram-translation.xml`) |

## The texts

- `karnabharam.xml` — Bhāsa, *Karṇabhāra* (CC0 1.0 by the catalogue;
  no header). TRIMMED: the opening through p6, then p46–p49 (a Prakrit
  speech `<choice type="chaya">` with its Sanskrit chāyā). Shows
  `<sp>`/`<speaker>`, inline `<stage>`, `<choice><sic>/<corr>`,
  `<note>` footnotes and their `<ref type="noteAnchor">` inside words,
  the whole-text wrapper `<div n="all">`.
- `mathamnayopanishat.xml` — *Maṭhāmnāya Upaniṣad*, from the Adyar
  Library's *Aprakāśitā upaniṣadaḥ* (1938). Complete file. Full Ambuda
  header: CC0 availability statement, principal, sourceDesc bibl with a
  "TODO" place placeholder; `<p>` prose with `<quote>`, `<trailer>`.
- `akhilandeshvaristotram.xml` — *Akhilāṇḍeśvarīstotra* from the
  *Stotrārṇava* (Madras, 1961). Complete file. `<subst><del>(ता)</del>
  <add>[तृ]</add></subst>` — the print's own emendation, pretty-printed
  with layout whitespace inside the `subst`.
- `kumarasambhavam.xml` — Kālidāsa, *Kumārasaṃbhava*, a GRETIL mass
  conversion re-hosted by Ambuda: GRETIL's whole header (CC BY-NC-SA 4.0
  `<licence>`), TRIMMED to canto 1 verses 1–3 and canto 2 verses 1–2
  (`lg n="1.1"` inside `div n="1"`; upstream's id typo `Ks.2.2,` kept).
- `mahabharatam.xml` — the Mahābhārata (empty `fileDesc`, catalogue
  title `mahAbhAratam`, no licence anywhere). TRIMMED to adhyāya 1.1
  verses 0–2 and 1.2 verses 1–2 (`lg n="1.1.0"` inside `div n="1.1"`).
  The whole file is 23 MB.
- `shrivyasayogicaritam.xml` — Somanātha, *Śrīvyāsayogicarita*, status
  p0 (unproofed OCR). Upstream's slip: `<text xml:lang="सोमनाथः">` and
  the catalogue's language field carry the author's name. TRIMMED to the
  titles, the first head and six verse groups (`<pb n="32"/>` inside
  lg5; upstream numbers them lg1–lg5, lg7).

`metadata.json` is the build's catalogue trimmed to the seven fixture
texts (its `collections` list whole).

## Reconciliation (whole build, 2026-12-11)

344 TEI files = 344 catalogue entries. 342 documents (341 catalogued
`sa` + `shrivyasayogicaritam`) + 2 Hindi skipped by rule. Dry parse
through the adapter: 342 documents / 111,972 passages, 0 errors.
