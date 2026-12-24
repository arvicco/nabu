# hachidaishu fixtures

Retrieved 2026-12-24 from github.com/yamagen/hachidaishu at the tag
`v1.0.1` (commit d4c7739105e82310a626fadeca0aeec4fc9d9699, 2024-10-28 —
the release Zenodo archived as record 14001396,
doi:10.5281/zenodo.14001396; master is the same commit). The fixture
tree `tree/` mirrors the repository root, which is the adapter's workdir.

Licence: the Zenodo record's licence field reads `cc-by-4.0` (Creative
Commons Attribution 4.0 International); the repository has no LICENSE
file and its README states none. The TEI file's own header states "CC
BY-SA 4.0" for that conversion (not taken). Authors: Hilofumi Yamamoto
and Bor Hodošček.

Upstream advertises (TEI header extent): 8 anthologies, 9,499 poems,
159,835 morphemes, 261,122 characters. The table holds 211,352 rows.

## Delivery grains (everything the release serves)

| file | bytes | sha256 | what | adapter |
|---|---|---|---|---|
| `hachidai.db` | 15,181,461 | `4c7300b0…` | the hand-annotated token table, 9 space-separated columns | TAKEN — a document per anthology, a passage per poem |
| `hachidaishu.xml` | 38,362,153 | `b3901efc…` | TEI conversion (IPAdic → UniDic → UD POS mapped automatically; one class per word) | SKIPPED BY RULE |
| `hachidaishu.jsonl` | 47,917,003 | `540a1ec9…` | the flat form of the TEI conversion | SKIPPED BY RULE |
| `hachidaishu.py`, `dictionaryconverter.py` | 16,186 / 15,745 | | the authors' code | SKIPPED BY RULE |
| `Hachidaishu_Vocabulary_Dataset_Examples.ipynb`, `Hachidaishu_WLSP_TEI_Conversion.ipynb` | 21,678 / 35,342 | | the authors' notebooks | SKIPPED BY RULE |
| `README.md` | 7,174 | `31cfeae8…` | prose | SKIPPED BY RULE |

The fetch is a sparse clone of `hachidai.db` and `README.md`, so a real
sync skips only the README.

## The trims (whole lines, verbatim)

- `tree/hachidai.db` — every row of sixteen poems, in table order:
  Kokinshū 1 (A10/A20 senses, a B compound with its C parts), 2 (the
  held kokubunken kokin:n2), 39 (a D place-name compound with E parts),
  123 (a variant: ＊ … ＊４ … イ), 1011 (〈 〉 around a repeated phrase);
  Gosenshū 1, 450 (two variants); Shūishū 1, 623 (a variant with the
  note 後撰△); Goshūishū 1; Kin'yōshū 1, 252 (the note ＊イニナシ, three
  place names); Shikashū 1; Senzaishū 1; Shinkokinshū 1, 1510 (the one
  poem whose marks name no variant span). 395 rows, 28,011 B.
- `tree/README.md` — verbatim.
- `tree/hachidaishu.xml` — its first 40 lines (the rejected grain's
  specimen: the TEI header with its CC BY-SA 4.0 statement and extent).
- `tree/hachidaishu.jsonl` — its first 3 lines (specimen).
- `tree/hachidaishu.py` — its first 15 lines (specimen of the code
  grain).
