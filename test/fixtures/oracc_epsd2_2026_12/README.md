# ORACC third-millennium ePSD2 fixtures — two deferrals and the Emesal glossary portal

Real trimmed slices for the two new cases the seven ePSD2 projects added
to `Oracc::PROJECTS` (epsd2/admin/ed12, ed3a, ed3b, oakk, lagash2,
epsd2/praxis, epsd2/emesal) bring: an ePSD2 corpus DEFERRING to a held
ePSD2 corpus (`Oracc::DEFERS_TO`) for the one tablet both carry word for
word, and a text-less proxy portal that is registered for the glossary it
ships. Every other layout (a doubly nested admin zip root, catalogue
genres, no-content skeletons) is already pinned by the existing oracc
trees. All content is real upstream ORACC JSON — never hand-written.

Retrieved **2026-12-24** from the adapter's primary host, each zip
downloaded whole:

- `https://oracc.museum.upenn.edu/json/epsd2-admin-oakk.zip` (29,933,476 B,
  Last-Modified Wed, 13 Mar 2024 09:36:35 GMT, sha256
  `4d4eaf78ba1fa6d91af070c3931154bcfe9f5a2f2af21c392ef8a38d12e99c63`)
- `https://oracc.museum.upenn.edu/json/epsd2-admin-lagash2.zip` (4,511,240 B,
  Last-Modified Wed, 13 Mar 2024 09:36:33 GMT, sha256
  `f4b3f06763b72ba6d3691c06d3e58be4d529adcce707eb7b8744c4b1966a87c4`)
- `https://oracc.museum.upenn.edu/json/epsd2-emesal.zip` (1,796,067 B,
  Last-Modified Wed, 13 Mar 2024 09:36:43 GMT, sha256
  `f3df167a1bd5401e9156aa8f0af3e8de2eda84729b002d36d88f82441558442a`)
- `epsd2-earlylit/` and `epsd2-admin-ur3/` are cut from the held builds of
  those projects (this box's `canonical/oracc/`, fetched from the same
  host) — the incumbents oakk and lagash2 defer to.

## License (recorded verbatim, machine-read from each metadata.json)

> This data is released under the CC0 license

→ `license_class: open`, for every tree and for all seven projects.

## Delivery grains

As for every ORACC project zip: `metadata.json`, `catalogue.json`,
`corpus.json`, `corpusjson/<id>.json` (THE document grain), glossaries
(`gloss-<lang>.json`, the dictionary lane's grain), indexes
(`index-*.json`, `sortcodes.json` — never read). A text an incumbent
already carries is skipped by rule under the deferring project
(`epsd2-admin-oakk/admin/oakk/corpusjson/P342652.json` and
`epsd2-admin-lagash2/admin/lagash2/corpusjson/P379646.json` pin it). The
Emesal portal's `corpus.json` is `type: corpus` with a `proxies` map and
its `corpusjson/` is empty upstream (git keeps no empty directory, so the
fixture has none — discovery reads the two shapes alike): a benign skip.
oakk's 0-byte `gloss-u.json` is rejected by the glossary lane's empty-file
rule (not fixtured: the rule is pinned elsewhere).

## Layout (mirrors the real unpacked workdir)

- `epsd2-admin-oakk.zip` → root `epsd2/admin/oakk/` → `<workdir>/epsd2-admin-oakk/admin/oakk/…`
- `epsd2-admin-lagash2.zip` → `<workdir>/epsd2-admin-lagash2/admin/lagash2/…`
- `epsd2-emesal.zip` → root `epsd2/emesal/` → `<workdir>/epsd2-emesal/emesal/…`
- held `epsd2-earlylit/earlylit/…` and `epsd2-admin-ur3/admin/ur3/…`

## Files and extract procedure

corpusjson members are byte-verbatim **whole** (a cdl tree is atomic).
Every `metadata.json` is **trimmed**: each `formats` list reduced to the
fixtured ids and `witnesses` dropped, all other keys verbatim (the Emesal
one is whole, 1.1 KB). Each `catalogue.json` is trimmed by the house
recipe: envelope keys verbatim, `members`/`summaries` reduced to the
fixtured ids. The Emesal `corpus.json` keeps its envelope verbatim with
`proxies` reduced to the first three. `gloss-sux-x-emesal.json` is a
structurally intact truncation of the real 17 MB file: `entries` reduced
to the first three plus the first two attested ones (a[arm], a[water],
a dug[to demolish], aba[rear], Abagašangula[1]), `instances`/`summaries`
filtered to the kept entries. JSON re-serialized with
`json.dump(..., ensure_ascii=False, indent=1)` (the glossary `indent=2`).

| File | Whole? | Why this one |
|---|---|---|
| `epsd2-admin-oakk/admin/oakk/corpusjson/P214726.json` | whole | L. 07454, an Old Akkadian administrative tablet from Girsu, lemmatized (niŋkas, udu, ŋeštin …) |
| `epsd2-admin-oakk/admin/oakk/corpusjson/P342652.json` | whole | the one oakk tablet the held epsd2/earlylit carries in the same transliteration (16 of 16 words) — deferred |
| `epsd2-earlylit/earlylit/corpusjson/P342652.json` | whole | the incumbent's copy |
| `epsd2-admin-lagash2/admin/lagash2/corpusjson/P379646.json` | whole | the one lagash2 tablet the held epsd2/admin/ur3 carries in the same transliteration (3 of 3 words) — deferred |
| `epsd2-admin-ur3/admin/ur3/corpusjson/P379646.json` | whole | the incumbent's copy |
| `epsd2-emesal/emesal/gloss-sux-x-emesal.json` | truncated | the ePSD2 Emesal glossary (833 entries upstream) |

## Honest findings recorded here

- **Counts** (a parse of all six unpacked text zips, 0 errors): ed12 89
  texts → 87 documents, ed3a 840 → 838, ed3b 3,477 → 3,467, oakk 5,472 →
  5,417, lagash2 769 → 738, praxis 244 → 244; 100 no-content skeletons
  parse-skip; 200,454 lines, 312,973 lemmatized words. With the two
  deferrals: 10,789 documents, 200,444 lines, 312,962 lemmatized words.
- **Overlap by text id** with every held Oracc project: 23 ids. The
  X-numbers are project-local. Besides the two deferred tablets, ed3a
  P010737 (dccmt), twelve oakk P-numbers (dccmt), praxis P274691
  (akklove), P346234 (epsd2/literary) and P347132 (dcclt) are distinct
  editions (the word forms differ): distinct urns.
- **The CDLI record of the same tablet** stays beside the Oracc edition;
  the work registry files the pair as one tablet by its P-number, and the
  Oracc copy is the gold-lemmatized one (CDLI's lemmas index silver).
