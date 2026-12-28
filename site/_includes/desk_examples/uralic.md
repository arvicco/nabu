### For the Uralicist

*Live run of 24 December 2026.*

The Finnic oral poetry is held as its collectors wrote it down: the
Finnish Literature Society's *Old Poems of the Finnish People*, line by
line, each text with its year, parish, collector and song types. The
epithet formula *vaka vanha Väinämöinen*, "steadfast old Väinämöinen",
familiar from the Kalevala, is a phrase search, and `--count` says how
many recorded lines carry it:

```
$ bin/nabu search "vaka vanha väinämöinen" --source skvr --limit 2
urn:nabu:skvr:01102611:69 [krl]
  ⟪Vaka⟫ ⟪Vanha⟫ ⟪Väinämöinen⟫
urn:nabu:skvr:01100160:19 [krl]
  ⟪Vaka⟫ ⟪vanha⟫ ⟪Väinämöinen⟫
2 hits (snippet shows the text as stored; matching is fold-aware)
$ bin/nabu search "vaka vanha väinämöinen" --source skvr --count
144 passages match (every match counted under the filters)
```

One song opened whole — a Viena Karelian fragment of Väinämöinen's
birth song, the episode in which he is shot from his horse, written down
at Jyskyjärvi in 1889:

```
$ bin/nabu show urn:nabu:skvr:01100160
urn:nabu:skvr:01100160 — SKVR I1 16: Kappale Väinämöisen syntymärunosta [krl]
  source: skvr   license: attribution   revision: 1
  date: 1889 CE · Jyskyjärvi
  facets: collector=Meriläinen, Heikki · parish=Jyskyjärvi · region=Viena · song_type=Maailmansyntyruno · …
  passages (42):
    :1  Kappale Väinämöisen syntymärunosta.
    :2  Kohti karvalle piteli,
    :3  Karvalle ei koskettanut,
…
```

The same desk holds the Estonian runosongs of the Estonian Literary
Museum with the archive's normalized line beside each recorded one, the
Old Hungarian codices, Agricola's Finnish word by word, the Sámi
corpora of GiellaLT, the Samoyedic field recordings glossed morpheme by
morpheme, and the comparative shelves — UraLex's cognate sets and the
reconstructed vocabularies of Proto-Uralic, Proto-Finnic and
Proto-Saami.
