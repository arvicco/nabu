# ORACC 2026-12 CC0 wave fixtures — adsd/adart1, asbp/ninmed, edlex + dcclt

Real trimmed slices for the ten projects the 2026-12 CC0 wave adds to
`Oracc::PROJECTS` (its own tree, the oracc_p14_9/p31_0/p46_3 precedent, so
the discover-walked `test/fixtures/oracc/` corpus stays byte-stable). All
content is real upstream ORACC JSON — never hand-written.

Retrieved **2026-12-20** from the per-project open-data zips on the
adapter's primary host (which answered that day, as did the LMU mirror
and build-oracc.museum.upenn.edu):

- `https://oracc.museum.upenn.edu/json/adsd-adart1.zip` (5,068,252 B,
  Last-Modified Tue, 06 Sep 2022 12:10:42 GMT,
  sha256 `ee763d3d0790ea78aa6d27261180cddf6840ea24cea7466c3d1c4e52efab4391`)
- `https://oracc.museum.upenn.edu/json/asbp-ninmed.zip` (12,596,854 B,
  Last-Modified Thu, 11 Jun 2026 22:47:54 GMT,
  sha256 `212a3941a12d18f251f5361ebc93d810ca352da597794e0671d9dc39f16dce23`)
- `https://oracc.museum.upenn.edu/json/edlex.zip` (7,034,890 B,
  Last-Modified Mon, 01 Jul 2024 13:28:32 GMT,
  sha256 `7c8ce856cea2000763dd917f40f64f188cfd8801117150b57719a6e5bafb5084`)
- `dcclt/` is cut from the held dcclt build (`dcclt.zip`, Last-Modified
  Fri, 26 Jun 2026 20:52:44 GMT, sha256
  `291787c68b378472daae7c8fd82f161c2a9c59412e6d833ed79e3340c96aa432`) —
  the incumbent edlex defers to.

## License (recorded verbatim, machine-read from each zip's metadata.json)

> This data is released under the CC0 license

→ `license_class: open`, for all four trees (and for all sixteen projects
the wave read).

## Delivery grains

Each project zip serves: `metadata.json` (licence, config, formats),
`catalogue.json` (one member per catalogued text), `corpus.json` (the
project type and, for portals, a `proxies` map), `corpusjson/<id>.json`
(one cdl tree per text — THE document grain), glossaries
(`gloss-<lang>.json`, the dictionary lane's grain), indexes
(`index-*.json`, `sortcodes.json`), `cat.geojson`, and a
`<project>-portal.json` of the project's web pages. The adapter takes the
non-empty corpusjson as documents; the 0-byte corpusjson files are
catalog-only skeletons, skipped by rule and counted (`asbp-ninmed/ninmed/
corpusjson/P395407.json`, `dcclt/corpusjson/P225908.json` pin one each);
a text an incumbent already carries is skipped by rule under the
deferring project (`edlex/corpusjson/P003756.json` pins it); portal pages,
indexes and geojson are not documents.

## Layout (mirrors the real unpacked workdir)

- `adsd-adart1.zip` → root `adsd/adart1/` → `<workdir>/adsd-adart1/adart1/…`
- `asbp-ninmed.zip` → root `asbp/ninmed/` → `<workdir>/asbp-ninmed/ninmed/…`
- `edlex.zip` → root `edlex/` → `<workdir>/edlex/…` (top-level shape)
- `dcclt.zip` → root `dcclt/` → `<workdir>/dcclt/…`

## Files and extract procedure

corpusjson members are byte-verbatim **whole** (a cdl tree is atomic).
`adsd-adart1` and `asbp-ninmed` metadata.json are whole. edlex and dcclt
metadata.json are **trimmed**: every `formats` list and the `witnesses`
map reduced to the fixtured ids (the whole files are 111 KB and 667 KB),
all other keys verbatim. catalogue.json is trimmed by the house recipe:
envelope keys verbatim, `members`/`summaries` reduced to the fixtured
ids, re-serialized well-formed (`json.dump(..., ensure_ascii=False,
indent=1)`).

| File | Whole? | Why this one |
|---|---|---|
| `adsd-adart1/adart1/corpusjson/X102862.json` | whole | AD -286B (BM 37840, SE 25, Babylon): the smallest diary of adart1 (56 KB), 8 lines, lemmatized (Bēl, Bēltu, šattu), an X-number id, genre "Astronomical Diary", period Hellenistic |
| `asbp-ninmed/ninmed/corpusjson/P403381.json` | whole | K 18128, a Stomach chapter fragment: 6 lines in `akk-x-stdbab` (folds to akk), lemmatized; its catalogue member has NO genre (no ninmed member has one) |
| `asbp-ninmed/ninmed/corpusjson/P395407.json` | whole (0 B) | a catalog-only skeleton — the skipped-by-rule case |
| `edlex/corpusjson/P003756.json` | whole | W 20493,52 (Uruk III, archaic lexical): one of the 846 edlex texts dcclt also carries, same transliteration — deferred |
| `edlex/corpusjson/P225908.json` | whole | OIP 099, 008 (ED IIIa lexical, sux): a text dcclt only catalogues (0 B there) — edlex's to give |
| `dcclt/corpusjson/P003756.json` | whole | the incumbent's copy of W 20493,52 (2026 build) |
| `dcclt/corpusjson/P225908.json` | whole (0 B) | the incumbent's catalog-only skeleton of OIP 099, 008 |

## Honest findings recorded here

- **Five of the sixteen CC0 projects are proxy portals owning no
  corpusjson** (saao/knpp, saao/aebp, atae/nineveh, atae/kalhu, tsae):
  their proxies point at held saao/atae texts, at rinap/rinap5 (added in
  this wave), and at subprojects not registered (riao/ria1–ria5,
  rinap/rinap3–rinap4, atae/edubba10). Not registered — the owners are.
- **amgg** is a portal of modern articles (an empty `corpusjson/`).
- **edlex vs dcclt**: 846 of edlex's 966 non-empty texts are non-empty in
  held dcclt (8 in dcclt/ebla); 838 compared form for form are identical
  (edlex is the 2024 build, dcclt the 2026 one). edlex therefore defers to
  dcclt (`Oracc::DEFERS_TO`) and contributes its 120 others.
- **adart1's catalogue is the shared adsd catalogue** (417 members across
  adart1–adart6); adart1 owns 89 corpusjson texts, adart3 156.
