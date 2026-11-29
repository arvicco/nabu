# IRCyr2020 fixtures

- **Upstream:** https://github.com/kingsdigitallab/ircyr-efes (King's Digital Lab, King's College
  London; the IRCyr2020 EFES site, ircyr2020.inslib.kcl.ac.uk), branch `master` at commit
  `52f22b8e7e351321588f1edf61a82458c2f37200`.
- **Retrieved:** 2026-11-29 (a full shallow clone, every record censused).
- **Licence (in-file, each record's `<availability>`, verbatim):** "Creative Commons licence
  Attribution UK 2.0 (http://creativecommons.org/licenses/by/2.0/uk/) All reuse or distribution of
  this work must contain somewhere a link back to the URL http://inslib.kcl.ac.uk/" — 2,111 of
  2,360 records → `license_class: attribution`. 249 records carry an empty `<availability>`; the
  site footer's CC BY-NC-SA 4.0 governs those (A.69 and B.30 below). The repository `LICENSE` is
  the Apache 2.0 licence of the EFES software, not of the data. The four files are redistributed
  whole under their own terms, with this attribution.
- **Layout:** mirrors the repository (`webapps/ROOT/content/xml/epidoc/`), the adapter's sparse
  cone, so `discover` scans this directory as-is.

## Delivery grains upstream serves (and which the adapter takes)

| Grain | Where | Taken? |
|---|---|---|
| Inscription record (one EpiDoc TEI file per inscription; series A/B/C/M/P/T) | `webapps/ROOT/content/xml/epidoc/*.xml` (2,360) | **TAKEN** — one document each, one passage per edition line |
| Translation (`div[@type="translation"]` > `div[@xml:lang]` > `p`) | inside each record | **TAKEN** — the -en/-it/-de/-fr/-ar siblings (2,982) |
| Superseded duplicate records | `webapps/ROOT/content/DeletedDuplicates/` (28) | rejected at the fetch (outside the sparse cone) |
| Authority lists, indices, site prose, lists, images | `content/xml/authority`, `indices`, `tei`, `content/lists`, `content/images` | rejected at the fetch (outside the cone) |
| The EFES/Kiln application (Jetty, Solr, Sesame, XSLT) | `sw/`, `webapps/*` | rejected at the fetch (outside the cone) |

No in-cone grain is rejected: every file under `epidoc/` is an inscription record, so the
fixture carries no rejected specimen (the out-of-cone grains never reach the workdir).

## Files

| file | why this one |
|---|---|
| `A.68.xml` | The bilingual boundary marker of Nero (56 CE): textparts `a` (Latin `ab`) and `b` (Greek `ab`) in an untagged edition, `lb break="no"`, inline lemmata, an EDH link in the bibliography (→ `urn:nabu:edh:hd051511`), a two-paragraph English translation. |
| `A.69.xml` | A Tetrarchic milestone whose `<availability>` is EMPTY → license_override `nc`; GeoNames modern findspot. |
| `B.30.xml` | An "Informal record" whose edition carries no text → the metadata-only document (`text_layer: none`), empty availability too. |
| `T.433.xml` | A funerary inscription with English, Italian and German translations (the -en/-it/-de siblings). |

All four are byte-identical whole files (`whole: true` in `manifest.yml`).
