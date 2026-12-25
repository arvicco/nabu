---
title: Cite and reuse
permalink: /cite/
description: >-
  How to cite Nabu, a source it holds and a single passage, and what each
  licence class lets a reader do with the texts.
---

Nabu is a library of other people's editions. Three things can be cited
from it, and they are cited differently: the library itself, as software;
a source, as the edition or corpus its upstream project publishes; and a
passage, as a line of that edition, with the state of the library it was
read from. What a reader may do with a text afterwards is set by the
text's own licence, which the library records for every document.

## Citing the library

Cite Nabu when the library shaped the work: when it found the passages,
counted them, or aligned them. The repository carries its citation
metadata in
[CITATION.cff](https://github.com/arvicco/nabu/blob/main/CITATION.cff),
which GitHub turns into a "Cite this repository" button. Each release
has its own DOI on Zenodo, and the concept DOI
[{{ site.concept_doi }}](https://doi.org/{{ site.concept_doi }}) always
resolves to the latest release (v{{ site.data.mcp.version }} at the last
refresh of this site). In plain text:

> {{ site.author_name }}. *Nabu: a personal, local, license-honest library
> of the ancient world*. Version {{ site.data.mcp.version }}. Zenodo.
> https://doi.org/{{ site.concept_doi }}

Give the version you used, or the commit, where precision matters.
Datasets the library publishes through
[nabu-data](https://github.com/arvicco/nabu-data) carry their own DOIs
and terms, and are cited as datasets.

## Citing a source

A text quoted from the library is cited to its upstream edition, never
to Nabu alone. Name the project that made it, the licence it is published
under, and the revision you read. The [Sources]({{ '/sources/' | relative_url }})
page lists every source with its upstream project, its licence wording
and its licence class; each row has its own address
(`/sources/#src-perseus-greek`, for example). The source line that
`nabu cite` prints, below, gives the same facts for the copy you hold.

## Citing a passage

`nabu cite` prints the citation of any passage or document: author and
title, the URN, the source with its licence and the upstream revision,
a fingerprint of the text (its SHA-256 hash), and the library state it
was read from, so another reader can tell whether their library holds
the same text. Run on 25 December 2026:

```
$ bin/nabu cite urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1
Homer. Iliad. urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1 (passage, revision 1).
Perseus Digital Library — canonical Greek literature (perseus-greek), https://github.com/PerseusDL/canonical-greekLit — upstream pin daa9bbe6fd77, last synced 2026-12-12 (retrieval date not recorded).
Licence: CC BY-SA 4.0 [attribution]
Content sha256: 107ecbb1e71e852366046c293f28fd982de000f719e644151ed88e25704c4243
Cited from Nabu 1.9.0, library state e519c46cb977845b (2026-12-25).
```

For a reference manager, `--format bibtex` gives a BibTeX record and
`--format csl-json` a CSL-JSON one. A whole document cites the same way:

```
$ bin/nabu cite urn:cts:greekLit:tlg0012.tlg001.perseus-grc2 --format bibtex
@misc{cts:greekLit:tlg0012.tlg001.perseus-grc2,
  author = {Homer},
  title = {Iliad, urn:cts:greekLit:tlg0012.tlg001.perseus-grc2},
  publisher = {Perseus Digital Library — canonical Greek literature},
  howpublished = {\url{https://github.com/PerseusDL/canonical-greekLit}},
  version = {daa9bbe6fd77ade271b9fd90838dddd1edb6ea55},
  urldate = {2026-12-12},
  year = {2026},
  note = {urn:cts:greekLit:tlg0012.tlg001.perseus-grc2; Licence: CC BY-SA 4.0 [attribution]; content sha256 4eeb0c0fbb83df8622835e4a1977b13f74bfe2276b5a6306cb9a0a4200900685; last synced 2026-12-12 (retrieval date not recorded); cited from Nabu 1.9.0, library state e519c46cb977845b (2026-12-25)},
}
```

The URN is the passage's permanent address in any Nabu library:
`bin/nabu show` with it opens the same line, and `bin/nabu changelog`
with the source's name dates any change to it between two citations. An
AI assistant connected to the library receives the URN and the licence
class with every passage, and can cite the same way.

## What each licence class allows

Every document carries one of six licence classes, set from its upstream
licence when it enters the library and shown with every result. The
class is a summary; the source's own licence wording, which `nabu cite`
prints and the [Sources]({{ '/sources/' | relative_url }}) page quotes,
is what binds.

| Class | Typical licence | What a reader may do |
|---|---|---|
| `open` | public domain, CC0 | Quote, copy, change and republish, for any purpose. Credit is scholarly courtesy, not a condition. |
| `attribution` | CC BY, CC BY-SA | The same, on condition of credit: name the project and the licence. Under a share-alike licence (BY-SA), what you publish from the text carries the same licence. |
| `odbl` | Open Database License | Use and adapt the data with credit; a database derived from it and published is shared under the same terms. |
| `nc` | CC BY-NC, CC BY-NC-SA | Read, study and quote for research and teaching, with credit; no commercial use. The library never republishes it. |
| `research_private` | CC BY-ND, scholarly-use grants | Held for the holder's own research. Not republished, not changed and republished, not shown to an AI assistant unless asked for each time; quotation only as the grant allows. |
| `restricted` | a licence not yet read | Treated as not reusable until someone has read the upstream statement and assigned a class. Withheld from the assistant like `research_private`. |

{% assign census = site.data.census -%}
As of {{ census.as_of }}, about {{ census.redistributable_pct }}% of the
library's documents are in the first two classes.

## Reusing texts in bulk

`nabu export` writes texts and tables out of the library for analysis
elsewhere: passages as plain text or JSON lines, and tables of documents,
links, lemmas and aligned verses as CSV or JSON lines. Each table is
written with a manifest beside it naming the filters, the columns, and
every source drawn on with its licence class. `--license-class
open,attribution` keeps only rows whose sources are all in those
classes, a set that can be republished with credit, and the manifest
records what it drew on:

```
$ bin/nabu export documents --lang lat --from -200 --to 200 --license-class open,attribution
```

The concordance's `--out` file carries the same kind of manifest. More
on exports is on [Tools]({{ '/tools/#reading-and-citing' | relative_url }}).
