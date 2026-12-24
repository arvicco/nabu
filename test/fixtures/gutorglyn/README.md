# gutorglyn fixtures

Retrieved 2026-12-24 from Gwaith Guto'r Glyn (https://www.gutorglyn.net/),
the edition of the Centre for Advanced Welsh and Celtic Studies. Footer,
verbatim: "©2013 Canolfan Uwchefrydiau Cymreig a Cheltaidd"; no licence
is stated; robots.txt answers 404. Three pages, each whole, byte for byte:

| file | URL | bytes | what it pins |
|---|---|---|---|
| `map/title-list.html` | https://www.gutorglyn.net/gutorglyn/title-list | 34,738 | the census: 136 poem links (126 numbered, 9 lettered, and a bare `/gutorglyn/poem/` link) |
| `poems/003.html` | https://www.gutorglyn.net/gutorglyn/poem/?poem-selection=003 | 174,388 | a cywydd of 74 lines (`cywydd-line*` spans), place and person links, a Date note naming 1432, 1434 and 1441 |
| `poems/046a.html` | https://www.gutorglyn.net/gutorglyn/poem/?poem-selection=046a | 94,582 | seven englynion by Ieuan ap Tudur Penllyn (`EUU-line*` spans), 28 lines, Date "Between c.1465 and c.1485" |

## Delivery grains

| grain | taken? |
|---|---|
| the poem page `/gutorglyn/poem/?poem-selection=<id>` (edited text, Modern Welsh paraphrase, English translation, notes) | **the document**, passage = numbered line |
| the title list | the census, held under `map/`, never a document |
| the bare `/gutorglyn/poem/` link on the title list | not fetched: it serves poem 1 again (read 2026-12-24, title "1 – Moliant i Syr Rhisiart Gethin …") |
| manuscript transcriptions, images, stemmata | not in the poem page (filled by later requests the page makes); not fetched |
| name, patron and manuscript indexes, essays, about pages | not fetched |

Upstream's count: 136 links on the title list = 135 poems + the bare
duplicate link. The adapter takes 135.
