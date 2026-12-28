# rune-poems fixtures

From English Wikisource's page "Rune poems"
(https://en.wikisource.org/wiki/Rune_poems), retrieved **2026-12-28** as
`GET https://en.wikisource.org/wiki/Rune_poems?action=raw` (14,778 bytes,
sha256 `a9457f66…66e14f8`) — the page's wikitext, whole. The text is
Bruce Dickins, *Runic and Heroic Poems of the Old Teutonic Peoples*
(Cambridge 1915), tagged `{{PD-US}}` on the page; the transcription layer
is under the site's CC BY-SA 4.0 ("Text is available under the Creative
Commons Attribution-ShareAlike License; additional terms may apply.",
footer verbatim, 2026-12-28). The site's robots file disallows `/w/` and
the API for all agents; the raw page is served under `/wiki/`, which it
leaves open, and is the one request the fetch makes.

## Upstream's delivery grains

The page is the one artifact; inside it, four poems, each a level-2
section (three with a translation subsection):

- **The Norwegian Rune Poem** — 16 stanzas + "Translation of Norwegian
  Rune Poem": TAKEN (urn:nabu:rune-poems:norwegian, a passage per stanza,
  Dickins' translation of each stanza as its annotation).
- **The Icelandic Rune Poem** — 16 stanzas + "Translation of Icelandic
  Rune Poem": TAKEN (urn:nabu:rune-poems:icelandic).
- **The Anglo-Saxon Rune Poem** + "Translation (Dickins 1915)": skipped by
  rule — held from its standard edition (`aspr`, urn:nabu:aspr:A12).
- **The Abecedarium Nordmannicum**: skipped by rule — its runes are not
  transcribed and its language mixes Old Saxon and Old High German.

Both rejected grains are pinned in the same whole file. Reconciliation:
four poems on the page = two documents + two skipped by rule.

## Files

- `Rune_poems.wiki` — the raw page, whole and byte-verbatim.
