{% assign src = site.data.sources.sources -%}
### For the papyrologist

*Papyri, stones and sherds.*

The library holds {{ src["papyri-ddbdp"].documents_display }} documents of
the Duke Databank of Documentary Papyri and the papyri.info literary
papyri (as of {{ site.data.sources.as_of }}), with the Leiden editorial
conventions preserved. Fragment search is
built for damaged texts: type the line as the edition prints it, brackets
and all, and the trigram index matches it inside words (live run of 24
December 2026):

```
$ bin/nabu search --fuzzy ']ανδρα μοι εν['
urn:nabu:ddbdp:bgu:6:1470:ctr:6 [grc]
  μαρτυροι. [ανδρα μοι εν]νεπε μουσα πολυτρο
urn:nabu:elephantine:016317:concave.6 [grc]
  μαρτυροι. [ανδρα μοι εν]νεπε μουσα πολυτρο-
2 hits (fuzzy substring; highlights are diacritic-folded)
fuzzy index covers: edb, edcs, edh, edr, elephantine, latinnow, open-etruscan, oracc, papyri-ddbdp
```

— BGU 6.1470, a Hellenistic writing exercise that breaks off mid-word
through the *Odyssey*'s opening line (…Μοῦσα πολύτρο[πον), found once in
the papyri and again in the Elephantine archive's record of the same
sherd. Since the papyri
carry HGV dating and provenance, chronological and geographic filters
compose with any search: `search 'στρατηγ*' --from 101 --to 300 --place
oxyrhynch%` scopes to the Oxyrhynchite strategoi of the second and third
centuries.

### For the epigrapher of the German lands

*Live run of 27 November 2026.*

Three volumes of *Die Deutschen Inschriften* — Braunschweig, Greifswald,
Stralsund — are cited by their printed catalogue numbers, each
inscription on the object a passage of its own. A Greifswald grave slab
in St. Nikolai, with its owner's note, his initials and the slab's
number in the church floor:

```
$ bin/nabu show urn:nabu:dio-epidoc:di77-354
urn:nabu:dio-epidoc:di77-354 — Grabplatte für Joachim Wittling [deu]
  date: 1625 CE · St. Nikolai, Greifswald
  kind: mark/ownership + mark/label — upstream: "Eigentumsvermerk", "Nummerierung"
    :A1  DIESER STEIN VND BEGREBNIS GEHORET IOCHIM WITTLINCK VNDT SEINEN ERBEN ANNO 1625
    :B1  I W
    :C1  218
```

Beside them on the Germanic shelf stand the Herzog August Bibliothek's
hand-keyed editions — Hans Sachs's *Wittenbergisch Nachtigall* of 1523
page by page, and the letters of the nuns of Kloster Lüne in Latin and
Middle Low German.
