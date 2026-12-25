{% assign src = site.data.sources.sources -%}
### For the assyriologist

The cuneiform shelf now holds {{ src.oracc.documents_display }} ORACC
documents (CC0, as of {{ site.data.sources.as_of }}) across more than a
hundred projects — the complete State
Archives of Assyria, the ePSD2 corpora with the Ur III administrative
mass, the Achaemenid trilinguals, and the Oracc CC0 project pack — with upstream
gold lemmatization feeding `search --lemma` for Akkadian and Sumerian.
Beside it sit the CDLI's 353,156 catalogued artifacts (135,201 of them
transliterated: proto-cuneiform and proto-Elamite's only machine-readable
home), the eBL Fragmentarium's 23,288 fragments with inline English, and
the Sumerian literary canon in two scholarly editions (ETCSL beside
ePSD2, deliberately unmerged, meeting at reference edges — all
synchronized 19 July 2026). A state letter reads with its facing English,
line-anchored:

```
$ bin/nabu show urn:nabu:oracc:saao-saa01:P224395:o.1-o.3 --parallel
:o.1  akk  a-na LUGAL EN-ia
:o.2  akk  ARAD-ka {1}10-ha-ti
…     eng  To the king, my lord: Your servant Adda-hati. …
```

And the shelf rewards browsing:

```
$ bin/nabu show --random --source oracc
urn:nabu:oracc:rinap-rinap1:Q003443:1 [akk]
  a-di {KUR}sa-u₂-e KUR-e ša ina {KUR}lab-na-na-ma it-tak-ki-pu-u₂-ni
  document: urn:nabu:oracc:rinap-rinap1:Q003443 — Tiglath-pileser III 30
  source: oracc   license: open   sequence: 0   revision: 1
```

— a royal inscription of Tiglath-pileser III, "as far as Mount Saue, which
abuts Lebanon."
