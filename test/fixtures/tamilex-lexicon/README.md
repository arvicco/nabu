# tamilex-lexicon fixtures

Retrieved 2026-12-26 from github.com/UHH-Tamilex/lexicon, branch `main` at
commit `b82813d9a0a1c7e9c29ea33802d05d32bf9a9b08`, by raw GET
(`https://raw.githubusercontent.com/UHH-Tamilex/lexicon/<commit>/<path>`).
The tree keeps upstream's layout, so the adapter discovers it exactly as it
discovers the sparse clone in `canonical/tamilex-lexicon/`.

## Licence

The repository carries no licence file. The lexicon's Zenodo deposit,
"UHH-Tamilex/lexicon: database" (doi:10.5281/zenodo.15680637, published
2025-06-17, related as `isSupplementTo` the repository's tree), states the
licence `cc-by-4.0` (record metadata read 2026-12-26). The held editions
(`tamilex`) are under a different grant (CC BY-NC-SA 4.0, by email,
2026-10-12); this shelf follows the lexicon's own deposit.

## Delivery grains (census of the commit above)

| grain | upstream | taken? |
|---|---|---|
| `lemmaindex.csv` — the lemma index (641,616 B, 16,430 data rows: 3,254 head rows + 13,177 form rows) | root | **taken**: one entry per head row with a lemma id |
| `<letter>/<headword>.xml` — the worked TEI articles (20 files) | `a/ c/ e/ i/ k/ m/ p/ t/ ā/` | **taken**: merged into the entry their `entry/@corresp` names |
| `_src/article-template.xml` — the build scripts' article template | `_src/` | rejected by rule (no entry id); specimen kept |
| `new/example.xml` — the in-browser editor's blank example | `new/` | rejected by rule (no entry id); specimen kept |
| `wordindex.db`, `webindex.db`, `lookupindex.db` (76.8 / 49.5 / 17.5 MB), `articles.html` | root | out of the cone: generated from the editions' word splits (held as `tamilex` gold tokens) and from this index; binary, no specimen |
| scripts, styles, the editor, `candle/`, the `lib` submodule | root, `new/`, `candle/` | out of the cone: no lexicon content |

## Files

- `lemmaindex.csv` — a line-verbatim trim of the upstream file: the header
  and upstream lines 2–12, 568–582, 2368–2372, 3236–3242, 5959–5969,
  7422–7423, 9318–9326, 9346, 10163–10167, 10191–10193, 11624–11628, 13292,
  14423–14425, 14955–14957, in file order. Chosen for: a long head with its
  forms (a-, cut after ten forms); three `amai` homographs (`amai[DEDR162]2`);
  the orphan forms of `iḻu[DEDR504]` (head reads `iḻu[DEDR504(a)]`); Sanskrit
  (`ulakam`, `vayiram`, `nākam2`) and Prakrit (`cuṇṇam`) loans; the noted
  gloss of `kāṉal`; the spilt two-word headword `tūkkaṇaṅ kurīi` and the
  stray-quoted `vēṇmāṉ"` row (both rejected by rule); an unnumbered
  `tūṇ[DEDR]`; a two-number DEDR id with a glossed form row (`paṉṉu`);
  the heads of the three articles below. Some form rows lose their head to
  the trim (`iḻikkum`, `tūya`, `nāṟuvam`) and are counted as orphans.
- `k/kāṉal.xml`, `m/muṟam.xml`, `m/maṭalai.xml` — whole articles.
- `_src/article-template.xml`, `new/example.xml` — whole, the rejected-grain
  specimens.
