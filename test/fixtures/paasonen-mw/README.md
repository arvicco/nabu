# paasonen-mw fixtures

Retrieved 2026-12-23 from github.com/rueter/emerald at commit
a6b1c7b893f692e0fe3f0d6013697bea1a2215fb (the repository's last push,
2022-07-13), directory `emerald/dictionaries/`.

Licence: the repository has no LICENSE file and the README states none.
The Finno-Ugrian Society's page for the work
(https://www.sgr.fi/fi/items/show/413), verbatim: "For the time being,
the Finno-Ugrian Society provides open access to the raw version and
interlinked sub-articles of the electronic dictionary, located at the
home site of its compiler Jack Rueter."

## Delivery grains (everything the cone serves)

| file | what | adapter |
|---|---|---|
| `mordwinisches_woerterbuch_all.xml` (30,034,885 bytes) | the dictionary: 32 `<letter>`, 6,911 `<ez>` macro articles | TAKEN — two shelves, `paasonen-mw-myv` and `paasonen-mw-mdf` |
| `erme_geo.csv` (22,903 bytes, 221 locales) | Paasonen's locale table: code, names, dialect group, district, region, coordinates | read as a sidecar (the dialect facet), not a document |
| `README.md` | prose | not a document |

The upstream README advertises "nearly 7,000 macro articles"; the file
holds 6,911.

## The trims

- `mordwinisches_woerterbuch_all.xml` — the file's first three lines
  (declaration, comment, `<r iso_lang="myv">`), then nine `<ez>` macro
  articles copied byte for byte, each under its own `<letter>` wrapper:
  file ordinals 1, 4, 12, 27, 42, 79 (letter a: the particle а/af with
  examples; абапол with a cognate; three verbs of which the first has
  no Erzya form; аф with a derivative and an etymology; the homonym ай
  2; a short article), 743 and 778 (letter č: чапо with inline
  paradigms; чекарь, which carries the stray `</t></tg>` closings that
  break a whole-file parse) and 6,911 (letter ž, the last). The letter
  wrappers are closed after each group; the real file leaves letter č
  unclosed at the defect.
- `erme_geo.csv` — the header and the 40 rows for the locale codes the
  trimmed XML uses, verbatim.
- `README.md` — verbatim.
