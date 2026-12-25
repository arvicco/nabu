### For the slavist

The Old Church Slavonic canon is held complete across its editions:
Marianus, Zographensis, Assemanianus, Savvina kniga, and Suprasliensis
(folio-line cited, with hyphen-split words searchable whole), beside Old
East Slavic from birchbark letters to Ruthenian chancery texts, and the
~1000 CE Freising Manuscripts in three aligned transcription layers. The
gospel codices join the New Testament alignment hub, so
`align REF --collate` turns the witnesses into a working apparatus — a
raw-token diff per script family, with the four Helsinki-transliteration
codices collated against each other and the Cyrillic witnesses set beside
them, honestly uncollated, because a mechanical fold cannot bridge the two
transcription systems. One verse across the tradition:

```
$ bin/nabu align "MARK 2.3"
…
marianus — Codex Marianus [chu]   license: nc
  urn:nabu:proiel:marianus:36421
    Ꙇ придѫ къ немоу носѧште ослабленъ жилами. носимъ четꙑрьми.
…
```

The Rus' Primary Chronicle is held line by line in thirteen witnesses —
the Laurentian, Trinity, Radziwiłł, Academy, Hypatian and Khlebnikov
copies, three copies of the Novgorod First Chronicle where it runs parallel,
the editions of Bychkov (1872), Shakhmatov (1916) and Likhachev (1950), and
Ostrowski's critical text (2003), in D. Birnbaum's collation. Its first line, where only the Khlebnikov copy
names Nestor:

```
$ bin/nabu align "pvl 0.1" --collate
  [orv/Cyrillic] 10 witnesses, base Academy copy (aka)
    = aka    Повѣсть временных лѣтъ. черноризца феѡдосьева.
      ipa    временных лѣтъ. → временныхъ лѣт.; феѡдосьева. → федосьева
      lav    Повѣсть временных лѣтъ. черноризца феѡдосьева. → Се повѣсти времѧньных лѣт.
      rad    (agrees with base)
      xle    Повѣсть → Пѡвѣсти; лѣтъ. → лѣт. нестера; феѡдосьева. → федѡосїева
      ost    временных → временьныхъ; черноризца феѡдосьева. → чьрноризьца Феодосиева
…
```

Since the autumn 2026 waves the desk reaches past the canon on every side: nine
Wikisource cones from Serbian epic song to the Old East Slavic chronicles,
the complete Ipatiev chronicle, the 1488 Prague Bible, the long
Slovenian prose of KDSP, Slovene and Croatian Protestant prints,
the Croatian school canon and the Serbian novel, Scripta Bulgarica's
medieval monuments, Brückner's etymological dictionary of Polish and
Nasovič's Belarusian dictionary on the reference shelf, and the German
Slavistics canon — Miklosich to Jagić's *Archiv* — as a reference shelf
of its own.
