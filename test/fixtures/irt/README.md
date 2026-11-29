# IRT2021 fixtures

- **Upstream:** https://github.com/IRT2021/IRT-EFES (Inscriptions of Roman Tripolitania 2021,
  King's College London; site irt2021.inslib.kcl.ac.uk), branch `master` at commit
  `9959aceb3c73a91de7ef4fdad72bcfcb65621e21`.
- **Retrieved:** 2026-11-29 (a full shallow clone, every record censused). The same records are
  deposited on figshare (10.18742/19312202.v1, `epidoc.zip`, md5
  `f0f03610aa3bfb65011aeb17a4287506`, 2022-05-17) — byte-identical to the repo's `epidoc/` tree
  at this commit.
- **Licence:** each record's own `<availability>` governs — "Creative Commons licence Attribution
  UK 2.0 (http://creativecommons.org/licenses/by/2.0/uk/). All reuse or distribution of this work
  must contain somewhere a link back to the URL http://inslib.kcl.ac.uk/" (1,467 records) or
  "Creative Commons licence Attribution 4.0 (http://creativecommons.org/licenses/by/4.0/)" (the 151
  ostraka merged from papyri.info) → `license_class: attribution`. The figshare deposit and the
  site footer state CC BY-NC-SA 4.0. The files are redistributed whole under their own terms,
  with this attribution.
- **Layout:** mirrors the repository (`webapps/ROOT/content/xml/epidoc/`), the sparse cone.

## Delivery grains upstream serves (and which the adapter takes)

| Grain | Where | Taken? |
|---|---|---|
| Inscription record with an edition | `webapps/ROOT/content/xml/epidoc/IRT*.xml` (1,604 of 1,618) | **TAKEN** — one document each |
| Translation divs (en/it/fr/de/ar) | inside each record | **TAKEN** — the -en/-it/-fr/-de/-ar siblings (1,681) |
| Record WITHOUT an edition div — cross-reference stubs ("See now 1000, of which this is a fragment") and group introductions (the Ain Zara cemetery) | same directory (14) | **REJECTED by rule** — `discovery_skips`; specimen `IRT0015.xml` |
| Withdrawn records | `webapps/ROOT/content/Deleted entries/` (17) | rejected at the fetch (outside the cone) |
| Authority lists, site prose, images, the EFES application | elsewhere in the repo (1.8 GB) | rejected at the fetch |

## Files

| file | why this one |
|---|---|
| `IRT0294.xml` | Lepcis Magna dedication to Liber Pater: a Latin textpart `i` and a Neo-Punic textpart `ii` (`xml:lang="xpu"`, Latin-letter transliteration with Punic lemmata), an EDH link, English and French translations. |
| `IRT1002.xml` | A Latino-Punic record (`xml:lang="xpu-Latn"`) with an EDCS citation (→ `urn:nabu:edcs:69200154`). |
| `IRT1620.xml` | A Bu Njem ostrakon merged from papyri.info: TM/HGV/ddb-hybrid idnos, Pleiades + GeoNames keyword refs, CC BY 4.0, a one-line numeral. |
| `IRT0015.xml` | The rejected grain: an edition-less "See now 1000" stub. |

All four are byte-identical whole files.
