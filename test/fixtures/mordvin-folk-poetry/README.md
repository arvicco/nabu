# mordvin-folk-poetry fixtures

Retrieved 2026-12-23 from github.com/rueter/emerald at commit
a6b1c7b893f692e0fe3f0d6013697bea1a2215fb (the repository's last push,
2022-07-13), directory `emerald/fieldwork-and-early-literary-texts/`.

Licence: the repository has no LICENSE file and the README states none.
Every proofread song's header carries, verbatim,
`status_eng="scientificUse" license="NC"`.

## Delivery grains (everything the directory serves)

| file | bytes | what | adapter |
|---|---|---|---|
| `erz_SUST_77.txt` | 868,176 | vol. I (1938): 131 marked-up song blocks, 27 proofread | TAKEN — a volume document + one per song |
| `erz_SUST_81.txt` | 701,918 | vol. II (1939), OCR | TAKEN — a volume document |
| `erz_SUST_84.txt` | 708,114 | vol. III (1941), OCR | TAKEN |
| `mdf_SUST_91.txt` | 1,456,957 | vol. IV (1947), Moksha, OCR | TAKEN |
| `erz_SUST_161.txt` | 1,102,470 | vol. V (1977): 24 proofread song blocks | TAKEN — a volume document + one per song |
| `erz_SUST_162.txt` | 331,036 | vol. VI (1977), OCR | TAKEN |
| `erz_SUST_176.txt` | 714,677 | vol. VII (1980), OCR | TAKEN |
| `erz-mdf_SUST_178.txt` | 1,003,577 | vol. VIII (1981), Erzya and Moksha, OCR | TAKEN |
| `README.md` | 2,520 | the directory's prose | SKIPPED BY RULE |

The README lists the eight volumes (giving vols. VII and VIII as SUST
167 and 168; the files' title pages say 176 and 178).

## The trims (whole lines, verbatim, in file order)

- `erz_SUST_77.txt` — lines 1–6 (the file header and the title page),
  422–577 (songs 1 and 2, proofread, with their `#<text>`/`#<chap>`
  headers and `#</text>` closes) and 5167–5241 (song 44, not proofread:
  its header, the `# aannotation ="no" pgNo="171"` scaffolding and the
  page OCR in Mordvin and German).
- `erz_SUST_161.txt` — lines 1–6, 189–260 (the first song's bare `<text>`
  line, its one-attribute-per-line header and five verse records),
  580–586 (a record and a `<!-- ¹ Dem. -->` footnote), 1399 (the song's
  `</text>`), 16657–16695 (the last song's header and three records) and
  32880–32935 (that song's last records, then the German page OCR that
  follows them to the end of the file — upstream never closes that
  block).
- `mdf_SUST_91.txt` — lines 1–12 (the title page) and 300–345 (the end
  of page 6, pages "— 7 —" and "— 8 —": Moksha, German and Finnish
  footnotes together).
- `erz-mdf_SUST_178.txt` — lines 1–6 and 225–262 (bare page-number
  lines between German translation pages).
- `README.md` — verbatim.
