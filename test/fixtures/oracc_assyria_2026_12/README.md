# ORACC Assyrian royal inscriptions + Edubba 10 fixtures — atae/edubba10 deferring to atae/ctn2

Real trimmed slices for the one new case the eight projects added beside
the 2026-12 CC0 wave bring to `Oracc::PROJECTS` (riao/ria1–ria5,
rinap/rinap3, rinap/rinap4, atae/edubba10): a SUBPROJECT deferring to
another subproject (`Oracc::DEFERS_TO`). Every other layout of the eight
(a subproject zip nested one deep, Q- and P-numbered texts, catalogue
genres "Royal Inscription", "Legal Transaction", "Administrative Record",
"Administrative Letter") is already pinned by the existing oracc trees.
All content is real upstream ORACC JSON — never hand-written.

Retrieved **2026-12-21** from the adapter's primary host:

- `https://oracc.museum.upenn.edu/json/atae-edubba10.zip` (1,594,240 B,
  Last-Modified Mon, 20 Mar 2023 11:20:52 GMT) — read by HTTP range
  requests (the central directory, then the named members); the zip was
  not downloaded whole, so no zip sha256 is recorded.
- `atae-ctn2/` is cut from the held atae/ctn2 build (`atae-ctn2.zip`,
  Last-Modified Mon, 20 Mar 2023 11:34:15 GMT, sha256
  `0a402d01c16b64e0e91fb9915ec27c9e6f2f540f001771ca40b5de0dfd635e3a`) —
  the incumbent edubba10 defers to.

## License (recorded verbatim, machine-read from each metadata.json)

> This data is released under the CC0 license

→ `license_class: open`, for both trees and for all eight projects.
(The edubba10 catalogue's `atae_attribution` field also says "The online
edition is released under the Creative Commons Attribution Share-Alike
license 3.0" — the same sentence the held atae projects carry; the
adapter's licence gate reads the project's metadata.json, as for every
ORACC project.)

## Delivery grains

As for every ORACC project zip (see `../oracc_cc0_2026_12/README.md`):
`metadata.json`, `catalogue.json`, `corpus.json`, `corpusjson/<id>.json`
(THE document grain), glossaries, indexes, `cat.geojson` and a portal
page. A text an incumbent already carries is skipped by rule under the
deferring project (`atae-edubba10/edubba10/corpusjson/P471642.json` pins
it).

## Layout (mirrors the real unpacked workdir)

- `atae-edubba10.zip` → root `atae/edubba10/` → `<workdir>/atae-edubba10/edubba10/…`
- `atae-ctn2.zip` → root `atae/ctn2/` → `<workdir>/atae-ctn2/ctn2/…`

## Files and extract procedure

corpusjson members are byte-verbatim **whole** (a cdl tree is atomic).
`atae-edubba10/edubba10/metadata.json` is whole. `atae-ctn2/ctn2/
metadata.json` is **trimmed**: every `formats` list reduced to the
fixtured id, all other keys verbatim, re-serialized
(`json.dump(..., ensure_ascii=False, indent=1)`). The edubba10
catalogue.json is trimmed by the house recipe: envelope keys verbatim,
`members`/`summaries` reduced to the fixtured id, re-serialized the same
way. No ctn2 catalogue is needed (the incumbent's title is not under
test).

| File | Whole? | Why this one |
|---|---|---|
| `atae-edubba10/edubba10/corpusjson/P471642.json` | whole | ND 487 (BM 132001), Edubba 10 15: a Neo-Assyrian legal text from Room 57 of the North-West Palace, Kalhu — the one edubba10 text the held atae/ctn2 also carries |
| `atae-ctn2/ctn2/corpusjson/P471642.json` | whole | the incumbent's copy, CTN 2 248 |

## Honest findings recorded here

- **ND 487 is published twice** (CTN 2 248 and Edubba 10 15); the two
  ORACC editions are the same transliteration, 77 of 77 words in the same
  order. The atae/kalhu portal files the tablet under ctn2 (54 of its
  proxies name edubba10, not 55), so edubba10 defers to ctn2 and
  contributes its 54 others.
- **rinap/rinap4 Q003355** (an Esarhaddon inscription in Sumerian) is
  also in the held epsd2/royal, but as a distinct edition (the word
  division differs; 27 words against 26): distinct urns, not fixtured.
