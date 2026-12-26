# kw-wikisource fixtures

Real api.php captures from Multilingual Wikisource (wikisource.org),
retrieved 2026-12-23, in the adapter's own envelope shape
(`pages/<pageid>.json`: the verbatim revision — title, pageid, ns,
revid, timestamp, wikitext — plus "cone" and, on admitted pages only,
"html": the `action=parse` rendering pinned to the revid).

Delivery grains upstream serves for Category:Kernewek (24 members,
read on the API 2026-12-23): the main-namespace text page (22 — one
play, poem, glossary or letter each; the Creacon of the World split
into five part pages under a landing page), the Kernewek main page
(Wikisource namespace) and the Vocabularium's scan Index (Index
namespace). The adapter takes the main-namespace page; the other two
namespaces are not walked (the family's category walk takes ns 0
only). Rejected main-namespace grains, pinned below: the landing/
contents page and the Revived-Cornish compositions (censused
exclusions).

Admitted (14 of the 19 the census admits):

- `pages/52758.json` — Origo Mundi (Norris 1859, his footnotes inline).
  TRIMMED: the first 470 and last 38 lines of the rendering and the
  wikitext (the opening through line 335 — with the misprinted "310"
  for 320 — and the closing cast list).
- `pages/52759.json` — Passio Christi. TRIMMED: the first 60 lines.
- `pages/8135.json` — Pascon Agan Arluth. TRIMMED: the first 30 and the
  last 20 lines (stanzas 1–3; stanza 259 and the keyer's notes after it).
- `pages/8134.json` — Charter Fragment (whole).
- `pages/45995.json` — Beunans Meriasek (Whitley Stokes), the excerpt
  of ll. 3156–3228 (whole).
- `pages/52761.json` — Homelyes XIII in Cornysche. TRIMMED: the first
  40 lines (Keith Syed's introduction, the contents, the first homily's
  opening paragraphs).
- `pages/62760.json` — Creacon of the World/1. TRIMMED: the first 75
  lines (to line 55), the poem wrapper re-closed.
- `pages/391626.json` — Vocabularium Cornicum (the transcluded
  diplomatic text). TRIMMED: the first 40 lines of the rendering.
- `pages/8133.json` — Vocabularium Cornicum (Campanile edition).
  TRIMMED: the first 30 and the last 8 lines (the a- entries; the Tobia
  glosses and the closing "[sic]"), plus eight whole lines spliced in
  their place after "ancredwur mor" (2026-12-26, from the same revid):
  bara, bregaud and caites (the entry number fused to the Latin — one
  space, or none), eskidieu [Welsh] (a note, no number), lau [Welsh],
  the two pi lines (a number, no Latin) and ulair [corrupt?] — the
  shapes the glossary shelf reads.
- `pages/188740.json` — Archaeologia Britannica (Lhuyd's Cornish
  preface). TRIMMED: the first 10 and the last 14 lines.
- `pages/32104.json` — Dzhuan Tshei an Hor. TRIMMED: the first 12 lines.
- `pages/38184.json` — Lyther William Bodinar (whole).
- `pages/50738.json` — Delkiow Sevi (A Cornish Song), with Pryce's
  English (whole).
- `pages/50739.json` — Drake Proanter East, the Toby Trethell (whole).

Rejected (censused exclusions, no rendering):

- `pages/52762.json` — Creacon of the World: the landing page, the five
  parts' contents list.
- `pages/27809.json` — Pader Agan Arloedh: the Lord's Prayer in a
  revived spelling (a modern composition).

Trims cut the rendering and the wikitext at line boundaries (whole
lines kept, the closing wrapper tags re-attached); the page classes
are unchanged.

Re-cut: by hand — `api.php?action=query&prop=revisions&rvprop=content|ids|timestamp&rvslots=main&pageids=<id>`
and `api.php?action=parse&oldid=<revid>&prop=text&disablelimitreport=1&disableeditsection=1&disabletoc=1`,
wrapped in the envelope above — or the adapter's own fetch into a
scratch directory (never canonical/).
