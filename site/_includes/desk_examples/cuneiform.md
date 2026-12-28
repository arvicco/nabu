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

### One word through the periods

How does *ṭēmu*, "report, order", spread across the periods of Akkadian,
and how is it written? The hand-made lemmas of Oracc answer in one
command per period, counting every attestation:

```console
$ bin/nabu search --lemma ṭēmu --source oracc --lang akk:na --count
879 passages attest ṭēmu (every attestation counted under the filters)
```

The same command with `akk:nb` gives 139, `akk:ob` 4 and `akk:mb` 2. The
Old Babylonian figure reflects what Oracc has lemmatized, not the
language. The Neo-Assyrian letters show the word at work, with the
spelling of each attestation beside its lemma:

```console
$ bin/nabu search --lemma ṭēmu --source oracc --lang akk:na --scan --limit 400
urn:nabu:oracc:saao-saa01:P224431:o.3 [akk]  ṭēmu → ṭe₃-mu  (report)
  LUGAL be-li₂ ⟪ṭe₃-mu⟫ is-sa-kan
urn:nabu:oracc:saao-saa01:P313417:o.19 [akk]  ṭēmu → ṭe₃-e-mu  (report)
  ma-a A.ŠA₃.GA ša ⟪ṭe₃-e-mu⟫ aš₂-ku-nu-ka-ni
…
```

"The king my lord has given an order": a letter in the first volume of
the State Archives of Assyria. In the astronomical diaries of Babylon
the word is written with a logogram:

```console
$ bin/nabu search --lemma ṭēmu --source oracc --lang akk:nb --limit 5
urn:nabu:oracc:adsd-adart3:X301291:o.A₁9' [akk]  ṭēmu → UMUŠ  (report)
  x x-šu₂-nu ina E{KI} ina ⟪UMUŠ⟫ LUGAL E₃-u₂ al-te-me ša₂ U₄ 22
…
```

`bin/nabu define ṭēmu --lang akk` then lists what the Oracc glossaries
mean by it ("(fore)thought" in 28 of them, "report" in 13), and
`bin/nabu concord --lemma ṭēmu` lays the same attestations out as a
keyword-in-context table.
