# coptot fixtures

Real answers of the Göttingen Coptic Old Testament room's anonymous
web-service API (`https://coptot.manuscriptroom.com/community/vmr/api/`),
retrieved 2027-01-01 — a handful of single requests, each at least a
second apart, under the library's User-Agent (every one answered HTTP 200,
no login, no challenge). The tree has the shape the adapter's fetch leaves
in `canonical/coptot/`.

**Etiquette (read first-hand the same day):** `robots.txt` disallows
`/community/vmr/api/` for every agent, with the comment that bulk
consumers are welcome to get in touch for an efficient export, and names
`Crawl-delay: 10`. The owner has ruled a robots file no bar to this
fetcher. The API's usage pages (`metadata/v11n/get/`, `transcript/export/`,
`transcript/search/`, `transcript/exists/`) state no rate.

**License:** every transcript's TEI header carries, verbatim, "(C) 2027
Niedersächsische Akademie der Wissenschaften zu Göttingen" / "Digitale
Gesamtedition und Übersetzung des koptisch-sahidischen Alten Testaments",
"This work is licensed under a Creative Commons Attribution-ShareAlike 4.0
International License" linking `https://creativecommons.org/licenses/by-sa/4.0/`,
and the line "Transcribers: …; Revisors: …". CC BY-SA 4.0 permits these
copies with credit; the trimmed files are shared under the same licence.

## Upstream's delivery grains (enumerated at fixture time)

| Grain | Where | Taken? |
|---|---|---|
| The Liste: every catalogued record, one empty `<manuscript>` each (docID, gaNum — the siglum —, orig — the date —, lang `grc` on all, origEarly/origLate `0` on all) | `metadata/liste/get/` (278,500 bytes, `count="1680"`, 1,680 records) | **yes, as the census** |
| Records of manuscripts (sa, bo, pbo, ac, ly, mae, fa, cw sigla; Boe, Var, MONB.*, MICH.*, Pierpont Morgan codices, Uncat fragments, LXX sigla, ar lectionaries — 1,634) | inside the Liste | yes — the crawl universe |
| The room's editorial base texts, docIDs 16xxxxx–19xxxxx (Sa, SahidicBible, Bo, Ach, Fa, LXX, Ethiopic basetext, ArabicBible … — 12) | inside the Liste | **no — rejected by rule**; `1820025.xml` (the Ethiopic base text, 8,516 bytes, whole) pins one on disk |
| The room's working records, docIDs 99944xx (copies named by another docID, anaphora and antiphonary working editions, a versification table, `test`, `YYY` — 31) and records with no siglum (8; 5 of them overlap) | inside the Liste | **no — rejected by rule** |
| The whole published transcription of one manuscript, TEI | `transcript/get/?docID=<id>&pageID=ALL&format=teiraw` | **yes — the document grain** |
| The error answer for an untranscribed record (HTTP 200) | same URL: `<error code="1" message="No Transcription Available for GA: Boe 1 page: ALL"/>` | **no — ledgered no-transcript**; `608001.xml` kept whole on disk, skipped by rule |
| A transcription in a language that is not a Coptic dialect (a Greek LXX siglum, an Arabic lectionary) | same URL | no — skipped by rule at discover, counted with its language |
| Page or verse-range cuts of the same TEI; the SWORD `imp` export | `pageID=<n>`, `indexContent=…`; `transcript/export/` | no — subsumed by the whole-manuscript answer |
| The versification tables | `metadata/v11n/get/?v11nid=LXXNU&detail=book` | no — read once to fix the book numbers (B25 = Psalms) in the parser |
| Page images | `image/…` | no |

Probed 2027-01-01 with text: sa 6 (620006), pbo 2 (610002), ac 201
(633201), SahidicBible (1620025, 12,008,632 bytes — a base text). Probed
without text (error code 1): Boe 1, MONB.BA, sa 16L Hymns, mae 1, fa 1,
bo 3000L, ar 1L, Sa, LXX: O, NOJ 525, Anaphoras_Sahidic,
Leviticus_sa_bo, Cambridge Corpus Christi College 41, Pierpont Morgan
Codex M 576, one Uncat Cairo fragment. Answer times: 0.6–2 s for an error
answer, 1–5 s for a manuscript, 22 s for the 12 MB base text.

## Files

- `liste.xml` — TRIMMED: the real Liste answer cut to 24 of its 1,680
  records, each `<manuscript …/>` element byte-identical and in upstream
  order, the root `<manuscripts count="1680">` kept verbatim (so the file
  is itself a truncated answer, which the fetch defense refuses; the test
  stubs it with `count="24"`). In scope (18): Codex Cassellanus, LXX: O,
  MICH.AN, Boe 1, Boe 302 (twice: 608302 and 6083002, one slug), pbo 2,
  bo 3000L, sa 1, sa 6, ac 201, cw 1, mae 1, MONB.BA, Pierpont Morgan Codex
  M 576, ar 2L, DEMO MONB.EG, one Uncat Paris fragment. Rejected (6): a
  blank record (629000), SahidicBible and the Ethiopic base text, Cambridge
  Corpus Christi College 41 and `test` (working records), a blank
  eight-digit record (10508209).
- `transcripts/620006.xml` — TRIMMED: sa 6 (Dublin, Chester Beatty Library,
  Ms. C (Copt. Ms. 815)), Sahidic Psalter, the header and the first 3 of
  298 pages (folios 3r–4r, Psalm 1:1–6, verses split across pages by
  `part="I"`/`"F"`); the byte-identical prefix up to the fourth `<pb`, then
  `</body></text></TEI>`. Keys in the room's numbering (`B25K1V1`).
- `transcripts/610002.xml` — TRIMMED: pbo 2, Bohairic (header ident `bo`),
  dated IV, Genesis: the first 6 of 19 pages (folios 1r–3v, Genesis
  1:1–28); Genesis 1:24 opens as `B01K1V24 part="I"` and closes as
  `Gen.1.24 part="F"` — both key spellings in one verse. Upstream repeats
  one `xml:id` (`B01K1V20-pbo_2-1`), which libxml reports as a validity
  message on stderr; the file parses.
- `transcripts/633201.xml` — TRIMMED: ac 201, Akhmimic Minor Prophets
  (Paris, BnF Copte 157 and Vienna, ÖNB K 11000 — two `sourceDesc`
  holdings), the first 2 of 337 pages (Hosea 1:1–6), OSIS keys
  (`Hos.1.1`), transcriber-supplied letters.
- `transcripts/608001.xml` — WHOLE: Boe 1's no-transcript error answer
  (78 bytes), the rejected-grain specimen.
- `transcripts/1820025.xml` — WHOLE: the Ethiopic base text (8,516 bytes,
  language `eth`), the base-text specimen, rejected by rule.

## Re-cut

From a held `canonical/coptot/` (or the same GETs): copy the Liste
elements named above, and cut each transcript at a line-initial `<pb`
keeping the byte-identical prefix, then close the open elements.
