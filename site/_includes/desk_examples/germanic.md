### For the Old English scholar

*Live run of 3 September 2026.*

The Anglo-Saxon Poetic Records sit beside the prose, the Bosworth-Toller
dictionary, and the runic and continental Germanic shelves. The formula
miner reads oral-formulaic poetry the way its scholarship does — by
finding the repeated building blocks and counting them:

```
$ bin/nabu formulas aspr --min-count 5
formulas in aspr — 30550 passages / 175736 tokens
13×  ic waes ond mid
     e.g. urn:nabu:aspr:A3.11:59, urn:nabu:aspr:A3.11:60, urn:nabu:aspr:A3.11:61
12×  ond thaet word acwaeth
     e.g. urn:nabu:aspr:A2.6:1071, urn:nabu:aspr:A3.1:316, urn:nabu:aspr:A3.1:474
12×  saga hwaet ic hatte
     e.g. urn:nabu:aspr:A3.22.3:72, urn:nabu:aspr:A3.22.8:8, urn:nabu:aspr:A3.22.10:11
…
```

*Saga hwæt ic hatte* — "say what I am called" — is the Exeter Book
riddles' closing refrain, surfacing here with the exact riddles that use
it; the speech formulas (*ond þæt word acwæð*) rank right beside it. The
Germanic ladder also runs downward in time: the Corpus of Middle English
Prose and Verse, the EEBO-TCP transcriptions of the first printed books in
English, and the Deutsches Textarchiv's German print corpus (1473–1969)
are all on the shelves.

### For the Germanist

*Live run of 29 November 2026.*

The oldest German is held word by word: the Referenzkorpus Altdeutsch
gives every Old High German and Old Saxon text with lemma, part of
speech and inflection. The opening of the Lord's Prayer shows three
voices of it — two Bavarian paternosters from Freising and Otfrid's
verse paraphrase:

```
$ bin/nabu search "fater unser" --source rea --limit 3
urn:nabu:rea:FP1_FreisingerPaternoster1:2 [goh]
  ⟪fater⟫ ⟪unser⟫, du pist in himilum.
urn:nabu:rea:FP2_FreisingerPaternoster2:2 [goh]
  ⟪fater⟫ ⟪unser⟫, der ist in himilom.
urn:nabu:rea:Otfrid:O_Otfr.Ev.2.21.27 [goh]
  ⟪Fáter⟫ ⟪unser⟫ gúato, bist drúhtin thu gimýato
```

The same words in the three sister languages come from three other
corpora on the desk — the Old Saxon Heliand, the West Saxon Gospels in
the York corpus of Old English prose, and the Icelandic Homily Book of
about 1150:

```
$ bin/nabu show urn:nabu:rea:Heliand:Hel_19.1600
urn:nabu:rea:Heliand:Hel_19.1600 [osx]
  Fadar ûsa firiho barno,
$ bin/nabu search "fæder ure þu þe eart" --source ycoe
…
urn:nabu:ycoe:cowsgosp.o3:Lk_[WSCp]:11.2.4540 [ang]
  ⟪Ure⟫ ⟪fæder⟫ ⟪þu⟫ ⟪ðe⟫ on heofone ⟪eart⟫, si þin nama geha…
$ bin/nabu show urn:nabu:icepahc:1150.homiliubok.rel-ser:678
urn:nabu:icepahc:1150.homiliubok.rel-ser:678 [isl]
  , faðir vor, er ert á himnum.
```

A search by lemma finds a verb in whatever dialect spelling the scribe
used — *quedan*, "to say", as *chuit*, *quatun*, *Quid*:

```
$ bin/nabu search --lemma quedan --source rea
urn:nabu:rea:APB_PredigtsammlungB:2.S171.78 [goh]  quedan → chuit
  chuit " Diu kiloube ist tot ane dei uuerh ". 3.
urn:nabu:rea:APs_Altalemannische_Psalmen:S297.1 [goh]  quedan → quatun
  inti ni quatun die furi fuorun uuihi truhtines
…
```

Where a text is a translation, its Latin original is held beside it.
The Old High German Tatian opens the chapter on prayer against the
Latin it was made from:

```
$ bin/nabu show urn:nabu:rea:Tatian:T_Tat34 --parallel lat
urn:nabu:rea:Tatian — Tatian [goh]
  parallel: urn:nabu:rea:Tatian-lat — Tatian (Latein) [lat]
  :T_Tat34
    goh  Thanne ír betot, ni sít thanne sósó thie lihhizara, thie thar minnont in samanungu …
    lat  Et cum oratis, non eritis sicut hypochritæ, qui amant in sinagogis …
```

### For the Scandinavist

*Live run of 8 December 2026.*

A saga is held twice: in a normalised reading edition and letter by
letter from the vellum. Gunnar's words on turning back at the slope,
from Njáls saga, come first from the Saga Corpus:

```
$ bin/nabu search "fögur er hlíðin" --source saga-corpus
urn:nabu:saga-corpus:f04:1.75.8.2 [isl]
  Þá mælti hann: «⟪Fögur⟫ ⟪er⟫ ⟪hlíðin⟫ svo að mér hefir hún aldrei jafnfögur s…
```

The same sentence as the scribe of Möðruvallabók wrote it, from the
Menota archive, found by typing the manuscript's own spelling:

```
$ bin/nabu search "fogr er hliðin"
urn:nabu:menota:am-132-fol-njals-saga:27ra.27 [isl]
  at hliðarenda . ok mællti : ⟪fogr⟫ ⟪er⟫ ⟪hliðin⟫ , sua at
```

Where the manuscripts are lemmatised, one headword gathers every
spelling, in Norwegian and Icelandic hands alike — *konungr*, "king",
written *konongum* in a Norwegian law fragment and *conungr* in an
Icelandic history:

```
$ bin/nabu search --lemma konungr --source menota --limit 2
urn:nabu:menota:am-1056-ix-4to:2rA.2 [nor]  konungr → (no surface form)
  skal með konongum eða oðrum
urn:nabu:menota:am-113-b-fol:1r.16 [isl]  konungr → (no surface form)
  Harfagra , eſ fyrſtr varþ þeꜱ kynſ einn conungr
```

East of the mountains the same word runs through the Old Swedish
rhymed chronicle of Duke Erik:

```
$ bin/nabu search "konung erik" --source fornsvenska --limit 2
urn:nabu:fornsvenska:erikskronikan-ur-spegelbergs-bok-codex-holm-d2:3442.1 [sv]
  ⟪konung⟫ ⟪erik⟫ ok ⟪konung⟫ birge
urn:nabu:fornsvenska:erikskronikan-ur-spegelbergs-bok-codex-holm-d2:4788.1 [sv]
  ⟪Konung⟫ hakon ok ⟪konung⟫ ⟪Erik⟫
```

And the shelf reaches forward into Danish literature: the opening line
of the national song, as Herman Bang quotes it in a novel, from the
Arkiv for Dansk Litteratur:

```
$ bin/nabu search "Der er et yndigt Land" --source adl --limit 1
urn:nabu:adl:bang05val:225.1 [da]
  ⟪Der⟫ ⟪er⟫ ⟪et⟫ ⟪yndigt⟫ ⟪Land⟫,
```
