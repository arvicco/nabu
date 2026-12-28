### One word in three canons: dharma, dhamma, ཆོས

*Across the Buddhist, [Indic]({{ '/axis/indic/' | relative_url }}) and
[Tibetan]({{ '/axis/tibetan/' | relative_url }}) desks; live run of
25 December 2026.*

One term stands at the centre of three Buddhist canons, and the library
holds all three: Sanskrit in the Digital Corpus of Sanskrit, lemmatized
by hand; the Pāli canon from SuttaCentral, with its English translation
segment by segment; and the Derge Kangyur in Classical Tibetan. The
Sanskrit first. The lemma card dates the word and names who holds it:

```
$ bin/nabu lemma dharma
lemma dharma [san, xct] — first attested 8th c. BCE (composition) · last 17th c. CE (composition)
…
  top sources: dcs 11,545 gold · derge-kangyur 621 silver · ud 90 gold
…
```

The Kangyur's share is not Tibetan: those attestations are Sanskrit
names written in Tibetan script, which is why the card lists two
languages. A lemma search with `--near` asks where the word stands
beside *bodhisattva*, in whatever case either is inflected:

```
$ bin/nabu search --lemma dharma --source dcs --near bodhisattva --limit 3
urn:nabu:dcs:261:3047:388152 [san]
  bhagavānāha caturbhirmahāmate ⟪dharma⟫iḥ samanvāgatā ⟪bodhisattvā⟫ mahāyogayogino bhavanti
urn:nabu:dcs:467:10745:653941 [san]
  bodhisattvo ⟪bodhisattva⟫ iti yadidaṃ bhagavannucyate katamasyaitadbhagavan ⟪dharmas⟫yādhivacanaṃ yaduta bodhisattva iti nāha…
urn:nabu:dcs:467:10745:654222 [san]
  …bhagavan sarveṇa sarvaṃ sarvathā sarvaṃ [bodhisattva][dharmam] anupalabhamāno nāhaṃ bhagavan taṃ dharm…
3 hits (both terms marked; snippet shows the text as stored)
```

The second hit is Subhūti's question at the opening of the
*Aṣṭasāhasrikā*, the Perfection of Wisdom in Eight Thousand Lines: "of
what dharma is 'bodhisattva' a designation?" — and his answer, that he
sees no such dharma. Opened whole:

```
$ bin/nabu show urn:nabu:dcs:467:10745:653941
urn:nabu:dcs:467:10745:653941 [san]
  bodhisattvo bodhisattva iti yadidaṃ bhagavannucyate katamasyaitadbhagavan dharmasyādhivacanaṃ yaduta bodhisattva iti nāhaṃ bhagavaṃstaṃ dharmaṃ samanupaśyāmi yaduta bodhisattva iti
  document: urn:nabu:dcs:467:10745 — Aṣṭasāhasrikā — ASāh, 1
  source: dcs   license: attribution   sequence: 8   revision: 1
…
  date: 500 BCE – 400 CE (era) [composition — DCS time slot 2]
…
```

`define` reads the word in the dictionaries; Wiktionary's entry runs
from the Vedic sense to the Buddhist ones:

```
$ bin/nabu define dharma --dictionary wiktionary-sa --limit 1
…
धर्म [san] — Wiktionary — Sanskrit (kaikki.org extract) [attribution]  urn:nabu:dict:wiktionary-sa:धर्म:noun
  gloss: that which is established or firm, steadfast decree, statute, ordinance, law
  etymon: ←(inherited) *dʰér-mos [ine-pro]
…
1. that which is established or firm, steadfast decree, statute, ordinance, law
2. morality, virtue, righteousness, moral code, good deed
…
7. the law or doctrine of Buddhism
8. the ethical precepts of Buddhism
…
```

Monier-Williams answers the same command, as do the Digital Pāḷi
Dictionary and 84000's glossary for the two canons below; they are held
under non-commercial terms, so this page names them without quoting.

In Pāli the word is *dhamma*. A count of one form, the nominative
*dhammo*, across every Pāli shelf:

```
$ bin/nabu search dhammo --lang pli --count
20581 passages match (every match counted under the filters)
```

Matching folds the two ways of writing the nasal: typed with ṃ, "he
taught the Dhamma" finds SuttaCentral's ṁ spelling:

```
$ bin/nabu search "dhammaṃ desesi" --lang pli --limit 3
urn:nabu:suttacentral:sn6.14:4.5 [pli]
  …paṭissutvā dissamānenapi kāyena ⟪dhammaṁ⟫ ⟪desesi⟫, adissamānenapi kāyena ⟪dhammaṁ⟫ ⟪desesi⟫, …
urn:nabu:suttacentral:bv21:5.4 [pli]
  ⟪dhammaṁ⟫ ⟪desesi⟫ cakkhumā.
urn:nabu:suttacentral:bv8:7.2 [pli]
  ⟪dhammaṁ⟫ ⟪desesi⟫ cakkhumā;
3 hits (snippet shows the text as stored; matching is fold-aware)
$ bin/nabu define dhamma --dictionary wiktionary-pi --limit 1
…
dhamma [pli] — Wiktionary — Pali (kaikki.org extract) [attribution]  urn:nabu:dict:wiktionary-pi:dhamma:noun
  gloss: truth, righteousness
  etymon: ←(inherited) धर्म (dhárma) [sa] ←(inherited) *dʰármas [iir-pro] ←(inherited) *dʰer- [ine-pro]
…
```

In Tibetan the translators rendered it ཆོས (*chos*). The Kangyur's
lemmas are automatic — silver, not checked by hand — so the count below
is what a machine lemmatizer found:

```
$ bin/nabu search --lemma ཆོས --source derge-kangyur --count
80271 passages attest ཆོས (every attestation counted under the filters)
```

Narrowed to where ཆོས stands within three words of ཐོས་པའི, "heard",
the search reaches the dharmas a monk has heard and forgotten in the
Vinaya:

```
$ bin/nabu search --lemma ཆོས --near "ཐོས་པའི" --window 3 --source derge-kangyur --limit 3
urn:nabu:derge-kangyur:toh1-6:2.50a.1 [xct]
  …ག་འཚལ་བ་བཞིན་དུ་ཕྱོགས་ཀྱང་བསླད། བདག་གིས་⟪ཐོས་པའི⟫་⟪ཆོས་⟫རྣམས་ཀྱང་བསྐྱུད་པར་གྱུར་ལགས་ཏེ། དེ་ལ་བདག…
urn:nabu:derge-kangyur:toh1-6:2.309b.4 [xct]
  གྱུར་ཅིང་། །དམ་⟪ཆོས་⟫ཀྱང་ནི་སྟོན་མི་འགྱུར། །བདག་ཅག་ཇི་སྐད་⟪ཐོས་པའི⟫་ཆོས། །ཕན་ཚུན་ཡང་དག་གསལ་བྱས་ནས། །སངས་རྒྱ…
urn:nabu:derge-kangyur:toh1-17:3.265b.4 [xct]
  …ས་རྐོ་དང་། གྱ་ནོམ་སྣང་དང་། མཉམ་སྣང་དང་། ⟪ཐོས་པའི⟫་སྡེ་དང་། ⟪ཆོས་⟫ཀྱི་
3 hits (both terms marked; snippet shows the text as stored)
$ bin/nabu define ཆོས --dictionary wiktionary-bo --limit 1
…
ཆོས [bod] — Wiktionary — Tibetan (kaikki.org extract) [attribution]  urn:nabu:dict:wiktionary-bo:ཆོས:noun
  gloss: religion

1. religion
2. scripture, classic
3. (Buddhism) dharma
…
```

One sentence can be followed from canon to canon. In the first sermon,
the Dhammacakkappavattanasutta, the Buddha says that vision arose in him
"regarding teachings not learned before" — *dhammesu* in the plural.
SuttaCentral holds the Pāli and its English segment by segment:

```
$ bin/nabu show urn:nabu:suttacentral:sn56.11:5.1
urn:nabu:suttacentral:sn56.11:5.1 [pli]
  ‘Idaṁ dukkhaṁ ariyasaccan’ti me, bhikkhave, pubbe ananussutesu dhammesu cakkhuṁ udapādi, ñāṇaṁ udapādi, paññā udapādi, vijjā udapādi, āloko udapādi.
  document: urn:nabu:suttacentral:sn56.11 — Saṁyutta Nikāya 56.11 — 2. Dhammacakkappavattanavagga — Dhammacakkappavattanasutta
…
$ bin/nabu show urn:nabu:suttacentral:sn56.11-en:5.1
urn:nabu:suttacentral:sn56.11-en:5.1 [eng]
  ‘This is the noble truth of suffering.’ Such was the vision, knowledge, wisdom, realization, and light that arose in me regarding teachings not learned before from another.
…
```

The Tibetan phrase for "the dharmas I had not heard before", typed as a
search, finds the same sentence in the Kangyur — in the Vinaya and in
the Sūtra of the Wheel of Dharma (Toh 337); the trimmed hits add the
Sūtra on Going Forth and the Hundred Deeds:

```
$ bin/nabu search "ང་སྔོན་མ་ཐོས་པའི་ཆོས་རྣམས་ལ" --source derge-kangyur --limit 5
urn:nabu:derge-kangyur:toh1-17:4.42b.4 [xct]
  བཀའ་སྩལ་པ། དགེ་སློང་དག་[ང་སྔོན་མ་ཐོས་པའི་ཆོས་རྣམས་ལ]་འདི་ནི་སྡུག་བསྔལ་འཕགས་པའི་བདེན་པའོ་ཞེས་…
…
urn:nabu:derge-kangyur:toh337:275a.7 [xct]
  …་དགེ་སློང་རྣམས་ལ་བཀའ་སྩལ་པ། དགེ་སློང་དག་[ང་སྔོན་མ་ཐོས་པའི་ཆོས་རྣམས་ལ]། འདི་ནི་
…
5 hits (snippet shows the text as stored; matching is fold-aware)
```

And the *Aṣṭasāhasrikā*'s question has its Tibetan too — ཆོས་གང་གི་ཚིག་བླ་དགས་ལགས,
"of what dharma is it a designation?":

```
$ bin/nabu show urn:nabu:derge-kangyur:toh12:33.2b.4
urn:nabu:derge-kangyur:toh12:33.2b.4 [xct]
  འདས་འདི་ལྟ་སྟེ་བྱང་ཆུབ་སེམས་དཔའ་ཞེས་བགྱི་བ་འདི་ཆོས་གང་གི་ཚིག་བླ་དགས་ལགས། བཅོམ་ལྡན་འདས་འདི་ལྟ་སྟེ་བྱང་ཆུབ་སེམས་དཔའ་ཞེས་བགྱི་བའི་ཆོས་དེ་བདག་གིས་ཡང་དག་པར་རྗེས་སུ་མ་མཐོང་ངོ་། །བཅོམ་ལྡན་འདས་འདི་ལྟ་སྟེ་ཤེས་རབ་ཀྱི་ཕ་རོལ་ཏུ་ཕྱིན་
  document: urn:nabu:derge-kangyur:toh12 — The Perfection of Wisdom in Eight Thousand Lines (sher phyin brgyad stong pa)
  source: derge-kangyur   license: open   sequence: 14   revision: 1
…
```

To be plain about what this is: the library finds these pairs by
search; it does not align them. Only the Pāli and its English are paired
upstream. The Sanskrit, Pāli and Tibetan versions of one sentence are
found by typing each one's own words, and the reader judges the match.
