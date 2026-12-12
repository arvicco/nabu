# MANROTO fixtures (the Manbun rōtō in romanized Manchu)

Retrieved 2026-12-13.

- Upstream: `MANROTO.txt`, published by the Manchu Studies Group —
  <https://www.manchustudiesgroup.org/wp-content/uploads/2026/03/MANROTO.txt>
  (2,838,445 bytes, 38,803 CRLF lines, Last-Modified 2026-03-16, sha256
  `801ebead2309d44c5030bd9617a6ab5a625ea273a5d8c9974afad240e7e12dca`).
  The file is served to a plain client; the HTML landing page
  (`/translations/lao-manwen-dang/transliteration-of-the-manbun-roto/`)
  answered with a bot challenge on 2026-12-13.
- License (landing page, as read 2026-12-10): the transliteration was
  "shared with Mark Elliott on a CD, with no copyright restrictions" … "We
  now make this .txt document available to all researchers in Manchu
  Studies."

## The delivery grains upstream serves

| Grain | What it is | Taken? |
|---|---|---|
| the file | `MANROTO.txt` — the whole archive, one line per manuscript line | fetched (not a document) |
| the fascicle (冊) | the locator's reign digit + two-digit fascicle (`101` … `181`, `201` … `261`, `301` … `338`); 180 in all, each opening with the heading `TONGKI FUKA SINDAHA HERGEN I DANGSE;` (fascicle 243 opens on a record) | **the document** |
| the record | a line whose text opens `# ` (3,630) — one dated entry, letter or edict | **the passage** (the heading block before a fascicle's first record is a passage too) |
| the line | the nine-digit locator: reign, fascicle, page (running through the reign), line | the record's first locator is the passage id; lines are the text's lines |
| the overflow line | 223 lines without a locator — a word that ran past its line | joined back onto the line before |
| inline marks | `1/2` (page turns), `---`, `< >` (lacunae), `*` | kept in the text verbatim |

The English translation on the same site is a separate publication under
its own terms; not taken.

## The file here

`MANROTO.txt` — three whole fascicles of the real file, byte-verbatim
(every locator line of the fascicle and the overflow lines after them):

- fascicle 101 (Taizu 1): the file's first 193 lines, with its stray
  leading `f` before the first locator, the overflow line `HIYA`, and the
  sexagenary years 戊申 1608 / 己酉 1609;
- fascicle 243 (Tiancong 43): 225 lines, opening on a record under
  upstream's out-of-sequence locator `243000001`;
- fascicle 311 (Chongde 11): 132 lines.
