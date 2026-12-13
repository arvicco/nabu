# TOROT treebank fixtures

Real samples from the TOROT (Tromsø Old Russian and OCS) treebank, which uses the
**PROIEL XML** format (CLAUDE.md fixture rules).

- **Retrieved:** 2026-12-13, from release tag `20230428` of
  [syntacticus/syntacticus-treebank-data](https://github.com/syntacticus/syntacticus-treebank-data),
  subtree `torot/`, base
  `https://raw.githubusercontent.com/syntacticus/syntacticus-treebank-data/20230428/torot/`.
  (The earlier fixtures, from the 2020 release of the per-project
  `torottreebank/treebank-releases` repository, were replaced: the 2023
  release renumbered every sentence and token id.)

## Delivery grains upstream serves

The release repository holds four treebanks side by side (`proiel/`,
`torot/`, `iswoc/`, `menotec/`) plus the shared `proiel.xsd` and a README at
its root. Inside `torot/`, per text: one PROIEL XML file (the document this
adapter takes) and one CoNLL-X export of the same text (`*.conll`, a lossy
derivative — not read), plus the subtree's README with the contents table
(53 texts).

## Files

| File | Bytes | Source | Trim |
|---|---|---|---|
| `peter.xml` | 155,783 | `peter.xml` (155,783 B) | **whole file, byte-exact** — *Correspondence of Peter the Great*, `orv` (Old East Slavic); 4 divs, 83 sentences (40 `reviewed`, 43 `annotated`) |
| `zogr-head40.xml` | 122,970 | `zogr.xml` (2,642,065 B) | PROIEL surgery, see below — Codex Zographensis, `chu` (OCS) |

The full `zogr.xml` was read in a scratch dir and is **not** committed.

## Trim procedure

- **`peter.xml`** — kept whole; preserved byte-for-byte as fetched.
- **`zogr-head40.xml`** — XML declaration + `<proiel>` root + entire
  `<annotation>` + `<source>` with all metadata children, then whole leading
  `<div>` elements kept intact until the cumulative `<sentence>` count reached
  ≥ 40. The first div has 19 sentences and the second 45, so **2 divs (64
  sentences)** were kept, then `</source></proiel>` closes. No div/sentence is
  split; the result parses strict.

## Licenses (per-source `<license>` recorded exactly)

- Both files: `<license>CC BY-NC-SA 4.0</license>`,
  `<license-url>https://creativecommons.org/licenses/by-nc-sa/4.0/</license-url>`.
- The subtree README: "freely available under a Creative Commons
  Attribution-NonCommercial-ShareAlike 4.0 License". license_class `nc`.

## Structure notes

- `<sentence>` carries `id`, `status` (`reviewed` or `annotated`) and, rarely,
  `presentation-after`; the status is kept per passage. `peter.xml` carries
  both statuses, so the fixture exercises it.
- Language tags: `chu` (zogr) and `orv` (peter).
- sentence = passage; token `lemma`/`morphology`/`citation-part` → annotations
  and citation ids.
