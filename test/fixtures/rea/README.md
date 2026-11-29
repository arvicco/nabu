# ReA fixtures — Referenzkorpus Altdeutsch 1.2 (relANNIS)

Retrieved 2026-11-29 from the LAUDATIO repository, corpus 53, version 1.2
(record https://www.laudatio-repository.org/browse/corpus/MiXVDnMB7CArCQ9CABmW/corpora):

- download: https://www.laudatio-repository.org/download/format/1/53/1.2
  (132,717,035 B, sha256
  `06b926e3e5c9220bbfa34f52e2a4dd3665423d4f96884c056108aafe0666ebb8`)
- licence (the record's `corpus_publication_license`):
  https://creativecommons.org/licenses/by-nc-sa/3.0/ — "Open Source Projekt,
  CC-BY-NC-SA 3.0." → `nc`, redistributable, so the samples live here.

## Delivery grains upstream serves

LAUDATIO serves the corpus as relANNIS (this adapter's input), graphANNIS
GraphML (format 33, 161,378,674 B), Excel (format 3, 65,980,083 B — 1,944
.xlsx in 25 folders) and a TEI-header archive. Inside the relANNIS download:

| grain | what | the adapter |
|---|---|---|
| the download zip | one member: `relannis/DDD-AD_1.2-relannis_1-2.zip` (stored, 186,051,314 B) | unpacked by ZipFetch |
| the inner zip | `corpora/<corpus>/…`, 26 relANNIS corpora, 461 entries, 1.13 GB | extracted into `corpora/` (declared materialization) |
| a corpus's text tables | `annis.version`, `corpus.annis`, `corpus_annotation.annis`, `node.annis`, `node_annotation.annis` | **read** (RelannisParser) |
| a corpus's other files | `text.annis`, `component.annis`, `rank.annis`, `edge_annotation.annis`, `resolver_vis_map.annis`, `ExtData/*` | **skipped by rule** — counted in `discovery_skips` (graph coverage edges the node table restates; ANNIS visualizer config) |
| a TEXT (LAUDATIO's 123 documents) | a corpus without per-document metadata, a "Kleinere Denkmäler" monument, or a numbered monument (AnfP_<n>, FH_<n>_…) | **the document grain** |
| the four `_Latein` corpora | the Latin source of Tatian, Isidor, the Benediktinerregel and the Murbacher Hymnen | `-lat` sibling documents |
| an ANNIS DOCUMENT (2,001) | a chapter / fitt / psalm / page / hymn / monument | a division of its text |
| an empty ANNIS document | `N_Ps_Glossen_32_99` — no text segment at all | **skipped by rule**, recorded as the document's `skipped_divisions` |

## The samples

Four corpora, each cut to a few whole ANNIS documents: every table is
filtered to the rows of the kept documents (corpus.annis keeps the CORPUS row
and the kept DOCUMENT rows; node, node_annotation, text, rank, component and
edge_annotation rows follow), with upstream's own node ids — never renumbered,
never edited. `annis.version`, `resolver_vis_map.annis` and `ExtData/` are
copied whole.

| corpus | kept ANNIS documents | exercises |
|---|---|---|
| `DDD-AD-Murbacher_Hymnen` | `MH_Murb.H.XI` (hymn XI, 38 words) | verse grain, verse numbers repeating per strophe (qualified by chapter) |
| `DDD-AD-Murbacher_Hymnen_Latein` | `MH_Murb.H.XIGK` | the `-lat` sibling, division renamed to its partner's |
| `DDD-AD-Kleinere_Altsächsische_Denkmäler` | `AnfP_53`, `AnfP_3`, `MI_Muenzinschrift` | per-document metadata; a numbered text (AnfP) with a line-cut and a verse-cut division; a monument cut at its lines |
| `DDD-AD-Z-Notker-Psalmen-Glossen` | `N_Ps_Glossen_33_105`, `N_Ps_Glossen_32_99` | the empty ANNIS document skipped by rule; a word the edition layer omits |

Re-cut recipe: download the relANNIS zip, unzip it and its inner zip, and for
each corpus keep the CORPUS row plus the named DOCUMENT rows of corpus.annis;
filter corpus_annotation and text by corpus_ref, node by corpus_ref (column 3),
node_annotation by node_ref, rank by node_ref, component by the kept rank
rows' component_ref, edge_annotation by the kept rank pre.
