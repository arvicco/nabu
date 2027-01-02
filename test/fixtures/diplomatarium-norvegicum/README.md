# diplomatarium-norvegicum fixtures

Retrieved 2027-01-01 from the Dokumentasjonsprosjektet's Diplomatarium
Norvegicum database (University of Oslo, https://www.dokpro.uio.no/dipl_norv/diplom_felt.html),
the keyed text of the printed Diplomatarium Norvegicum I–XXIII
(Christiania/Oslo 1847–2011). No licence or terms are stated on the site.
UTF-8; Old Norse letters as characters, the odd one as a numeric entity
(`&#585;`); CRLF line ends.

| file | upstream | what it pins |
|---|---|---|
| `letters/01/50.html` | `diplom_vise_tekst.cgi?b=50&s=n` | DN I 50, Innocent IV to the bishop of Hamar, Lateran 2 January 1254 — Latin, two printed pages (37–38), a footnote marker inside the text |
| `letters/02/1229.html` | `b=1229` | DN II 105, King Hákon V, Fitjar 30 November 1310 — Old Norwegian (þ, ð), one page |
| `letters/03/3000.html` | `b=3000` | DN III 710, two lawmen of Hedmark to King Eirik, Arneberg 8 June 1431 — Middle Norwegian, three pages (509–511), a Tillegg after the text |
| `letters/05/5000.html` | `b=5000` | DN V 383, Queen Margaret, Copenhagen 29 August 1398 — Middle Low German, an inline link to the letter it confirms |
| `letters/16/13703.html` | `b=13703` | DN XVI 185, Strängnäs 19 March 1455 — Swedish; the head begins on an empty printed page 197 and the regest stands on 198 |
| `letters/23/19097.html` | `b=19097` | DN XXIII 538, Christian III, Koldinghus 8 October 1548 — Danish; a volume whose editorial matter the adapter leaves out |
| `letters/15/13176.html` | `b=13176` | REJECTED GRAIN: the one id in 1–19,114 that no volume list names; it answers the bare page head (451 bytes, HTTP 200, no letter) |
| `map/volume-NN.html` | `diplom_soek.cgi?s=n&BIND=<n>&konkordanse_streng=hurtigliste&…` | the volume lists (the census), TRIMMED to the fixture letters' rows (volume I keeps letter 1 too, listed but not held); the "Det er funnet N brev." line is upstream's own total |
| `map/volume-24.html` | `BIND=24` | REJECTED GRAIN: "Det er funnet 0 brev." — the list past the last volume, where the walk stops (whole) |

Letter pages are whole, byte for byte.

## Delivery grains

| grain | taken? |
|---|---|
| the letter page `diplom_vise_tekst.cgi?b=<id>&s=n` | **the document**, passage = the letter's text on one printed page |
| the volume quick list `diplom_soek.cgi?BIND=<n>` | the census, held under `map/`, never a document |
| a list naming no letter (volume 24 on) | the walk's end, never stored; skipped by rule if held |
| an id no list names (13176) | never fetched; its bare page skipped by rule if held |
| the search answers, the KWIC concordance | not fetched: derived from the same letters |
| Regesta Norvegica (`regesta_felt_2020.html`) | not fetched: the modern regest series, no letter text |
| the facsimile links (`digitalarkivet.no/db…`) | not fetched: images of the originals |

## Upstream's count

The 23 volume lists, 2027-01-01: 1,123 · 1,164 · 1,182 · 1,146 · 1,136 ·
805 · 804 · 815 · 797 · 770 · 743 · 688 · 743 · 862 · 739 · 661 · 1,178 ·
617 · 732 · 138 · 1,153 · 562 · 555 = 19,113 letters, ids 1–19,114 in
print order with 13176 empty. The adapter takes 19,113.
