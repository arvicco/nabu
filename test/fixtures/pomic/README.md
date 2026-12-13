# pomic fixture

Tree-verbatim trims of three files of POMIC, the Parsed Old and Middle
Irish Corpus (Elliott Lash, School of Celtic Studies, Dublin Institute
for Advanced Studies; version 0.1, 2014). Retrieved 2026-12-13 from the
corpus page
https://www.dias.ie/celt/celt-publications-2/celt-the-parsed-old-and-middle-irish-corpus-pomic/
(robots.txt empty; the files answered a plain GET with HTTP 200):

| file | URL | bytes | sha256 |
|---|---|---|---|
| cam.psd | https://www.dias.ie/wp-content/uploads/2014/04/cam.psd | 33,620 | 481e27ac… |
| mass.psd | https://www.dias.ie/wp-content/uploads/2014/04/mass.psd | 59,849 | bcd93ccd… |
| fr.psd | https://www.dias.ie/wp-content/uploads/2014/04/fr.psd | 106,237 | 7e23b60a… |

(full pins for all 14 files: `Nabu::Adapters::Pomic::PINS`).

## Delivery grains

The corpus page serves, by link:

- **the 14 corpus files** `<stem>.psd` (cam arm lc com mass ps wms mt hom
  lais fr fg lh tdh) — **ACCEPTED**, one document each; laid out as the
  fetch lays them out, `<stem>/<stem>.psd`.
- `POMICAnnotationManual.pdf` (554,399 B) — the annotation manual,
  **NOT FETCHED** (documentation). Its opening list gives each text's
  edition, manuscript and date; the adapter transcribes those lines
  (`Pomic::TEXTS`).
- `CS_2.003.04.jar` — the CorpusSearch program, **NOT FETCHED**
  (software).

Neither unfetched grain is ever in the tree, so neither is pinned here.

## Licence

None stated. The page: "If using this corpus for research purposes,
please cite it as: Lash, Elliott. 2014. The Parsed Old and Middle Irish
Corpus (POMIC). Version 0.1." The site footer: "Copyright 2026 All Rights
Reserved". Held as research_private, credited.

## Encoding

The page says "encoded in Mac OS Roman, at present"; the bytes are valid
UTF-8 in all 14 files (and already NFC). Read as UTF-8.

## Cut

Whole tree blocks, bytes verbatim, joined by one blank line as in the
file; a trailing newline added at the end (upstream's files end without
one). Block ordinals are 0-based in document order.

- `cam/cam.psd` — blocks 0–4 and 25: cam.0–cam.3 (Latin scripture, every
  word inside LATIN), cam.4 (Irish, with (NAS n), (LEN LEN), compound
  forms as-ber), cam.25 (Irish around the editor's (CODE <) … (CODE >)).
- `mass/mass.psd` — blocks 29–31: mass.36, mass.37 and the second
  mass.37 (upstream's repeated ID, a different tree; its TRANS: leaf sits
  deep inside the tree).
- `fr/fr.psd` — blocks 139, 140, 141 and 163: fr.139, fr.140 (a
  (CODE pOETRY_OMITTED) placeholder tree), fr.141 (with (CODE [) …
  (CODE ]) and (LEN LEN)) and the second fr.140 placeholder.

Recipe: split the file on `\n\n` before each `( (`, keep the listed
ordinals, join with `\n\n`.
