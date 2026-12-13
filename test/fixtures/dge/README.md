# dge fixture

Trimmed REAL volume files of the *Diccionario Griego-Español* (CSIC) in
the project's own TEI encoding ("DGE en línea"), retrieved 2026-12-13
from https://github.com/dge-csic/xdge_xml at commit
`8118ff7d9b21684276d774e92578bf777e2eedd2` (main, 2023-07-18, the
repository's last push).

Licence (every volume's teiHeader, `<licence
target="http://creativecommons.org/licenses/by-nc-sa/3.0/es/">`,
verbatim): "The contents may be copied, distributed and publicly
communicated under the following conditions: Non-Commercial: We want to
encourage scholarly and scientific use of our electronic resources;
Share Alike: We allow derivative works to be created as long as they are
subject to the same license; Attribution: We ask that any reference, copy
or derivative publication of these resources include: a link to the URL
of the latest version of the resource on our website; the date of the
file consulted." — CC BY-NC-SA 3.0 ES. Latest version:
http://dge.cchs.csic.es/ ; files consulted: commit of 2023-07-18.

## Delivery grains

The repository serves:

- `xdge1.xml` … `xdge8.xml` — the dictionary, one TEI P5 file per
  printed volume (10–17 MB each, 112 MB together), **ACCEPTED**; one
  `<entry>` = one dictionary entry (64,373 over the eight files = the
  row count of upstream's own `tools/xdge_stats.xlsx`).
- `monstre_css.xml`, `monstre_xsl.xml` — the encoders' rendering
  specimens (15 and 18 entries copied from the volumes to test the CSS and
  XSL views), **REJECTED** by rule; `monstre_css.xml` pinned here (trimmed
  to its first entry).
- `html/` — the volumes rendered by `xdge_html.xsl` (173 MB), `work/` —
  `XCIT-1…7.txt`, citation-string worklists for a planned re-encoding of
  the references (61 MB), `tools/` — stylesheets, a bibliography TSV, an
  entry-statistics workbook; `xdge.html`, `xdge.rng` (the schema),
  `xdge_xml.css`, `build.sh`, `README.md` — derived views, tooling and
  schema. Outside the adapter's sparse cone (`/*.xml`, `/README.md`):
  never fetched, so no specimen.

## Cut

Each file keeps its own lines up to and including `<body>` and from
`</body>` to the end verbatim (the full teiHeader with the licence), with
whole `<entry>` elements copied verbatim in file order between:

- `xdge1.xml`: Α (the volume's first entry; Arist. Metaph. and Leucipp.
  references), ἀ-2 (an affix with an `<etym>` and `cf.` pointers), ἀαδεῖν
  (a lexicographers' gloss, `type="gloss"`, lemma "ἀαδεῖν·"), ἀϜαλαλκάνα
  (a Mycenaean entry, `type="dmic"`, lemma "*ἀϜαλαλκάνα"), ἀγκών (a full
  article: nested senses, Homer/Euripides/Pindar/Sophocles references,
  `rend="add"` supplied titles), ἀγόμφιος, ἄεδνος1 (homograph lemma
  "1 ἄεδνος"), αἰακτός (a headword the Bailly fixture also holds — the
  cross-shelf define check; Aeschylus and Aristophanes references).
- `xdge2.xml`: the volume's first three entries — two cross-reference
  stubs (`type="xref"`, `v. ἄλλῃ`) and the adverb ἀλλάγδην.
- `xdge8.xml`: ἐξαφίημι (volume 8 elides a repeated author and title
  without supplying them: `<bibl><biblScope>568<hi rend="sup">a</hi>14
  </biblScope></bibl>` after Arist. HA) and ἐπισκήπτω, the volume's —
  and the repository's — last entry.
- `monstre_css.xml`: its first entry, ἀγχιστεύς.

Recipe: a line-level cut (entries begin at a `<entry … xml:id="…">` line
and end at the next `</entry>` line; entries never nest).
