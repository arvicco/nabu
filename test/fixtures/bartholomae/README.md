# bartholomae fixture

Trimmed REAL copy of the Corpus Avesticum Berolinense's edition of
Bartholomae's Altiranisches Wörterbuch (CAB edition v6.9),
https://cab.geschkult.fu-berlin.de/dictionaries/Bartholomae_Dictionary.html,
retrieved 2026-12-13 (20,027,659 bytes, Last-Modified 2026-12-01, sha256
49fbf526df7ddc236dc243c1f38b057c870ce15ff30a5545e865738e4adefb20).

## Delivery grains

Upstream serves the dictionary as ONE static HTML page: the viewer's CSS
and JavaScript, and a `<script id="aiw-data" type="application/json">`
holding the whole dictionary as one JSON array of 7,959 article objects.
The page is the shelf's one document, each article an entry. There is no
other grain for the dictionary (no per-article pages, no download); there
is no rejected grain.

## Cut

The page byte-verbatim before and after the aiw-data array; the array cut
to 8 of its 7,959 objects, each byte-verbatim (upstream serializes the
array compactly — re-serializing the parsed array reproduces it byte for
byte, so each object is its own verbatim slice), in page order: running
numbers 4 (²a-, Gathic), 13 (aētavatō, no meaning, no translation), 24
(aēn-, with a sub-paragraph), 25 (ainaira-, Old Persian), 82 (a phrase
headword), 205 (a-dā-, an L-flagged id), 1236 (²ahura-) and 1237
(ahura-δāta-, with a page break).

## Refresh

GET the page, parse the aiw-data array, keep the objects whose `n` is in
{4, 13, 24, 25, 82, 205, 1236, 1237}, and write the page back with the
cut array (JSON.generate) in place of the full one.
