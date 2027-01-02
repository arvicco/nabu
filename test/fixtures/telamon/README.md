# telamon fixtures

Real upstream files from **Telamon-EFES** (github.com/DHLabUniSofia/Telamon-EFES,
master @ 98580d9cde20df75a5bf748c434740305333ac74 — the repository's last
commit, 2020-08-06; retrieved 2027-01-01), laid out as the repository lays
them out. The records are byte-identical copies; the two authority lists are
trimmed to the places the records point at (header and `listPlace` kept,
other `<place>` blocks dropped). Nothing is hand-written.

## Delivery grains upstream serves

| Grain | Where | Taken? |
|---|---|---|
| EpiDoc inscription record | `webapps/ROOT/content/xml/epidoc/<vol>_<number>[bis][_new].xml` (174 files, 172 IGBulg numbers) | TAKEN — one document per IGBulg number (+ bg/en translation siblings) |
| superseded draft beside its `_new` revision | `epidoc/III_1090.xml` | REJECTED by rule (discovery skip) — pinned here |
| encoder's test copy | `epidoc/II_727_test.xml` | REJECTED by rule (discovery skip) — pinned here |
| place authority lists | `content/xml/authority/findsp.xml`, `origloc.xml` | read for place ids (GeoNames, Pleiades), never documents |
| other authority lists, indices, EFES application, site templates | `content/xml/authority/*`, `indices/`, `webapps/ROOT/kiln`, `assets/` | outside the sparse cone |

## Files

| File | Why |
|---|---|
| `epidoc/II_0727.xml` | IGBulg 727: honours for Marcus Aurelius at Discoduraterae, origDate 175–180 (titulature), an erased governor's name (`del`, `gap`), lemmatized words |
| `epidoc/III_1008_new.xml` | IGBulg 1008: a funerary altar from Philippopolis; the bg/en `<seg>` pair translation; findspot Plovdiv with GeoNames + Pleiades |
| `epidoc/III_1090_new.xml` | IGBulg 1090: a dedication to Zeus and Hera, two textparts (`above`, `below`); a museum inventory number |
| `epidoc/III_1140.xml` | IGBulg 1140: the one record whose translations sit in two divs with their own `xml:lang` |
| `epidoc/III_1090.xml` | rejected grain: the 2018 draft of IGBulg 1090 |
| `epidoc/II_727_test.xml` | rejected grain: a test copy of IGBulg 727 |
| `authority/findsp.xml` | trimmed: Pl, Gost, Batkun, Pazardzhik |
| `authority/origloc.xml` | trimmed: Discoduraterae, Phil |

License: the records state none; the publication's site footer (also in the
repository's site templates) states Creative Commons Attribution-NonCommercial
4.0 International. The repository's LICENSE (Apache 2.0) is the EFES/Kiln
platform's.
