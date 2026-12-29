# pts-ped fixture

A row-verbatim trim of the roman tab file of the Pali Text Society's
Pāli-English Dictionary, as converted by vpnry from Buddhadust's
proofread HTML (https://github.com/vpnry/ptsped). Retrieved 2026-12-13
at the repository's last commit,
a88ef8153a75f15c0ecc8d23c4a7348a33a53991 (2021-10-14):

- `tabfiles/Tabfile_PTSPED-2021.zip` —
  https://raw.githubusercontent.com/vpnry/ptsped/a88ef8153a75f15c0ecc8d23c4a7348a33a53991/tabfiles/Tabfile_PTSPED-2021.zip,
  2,359,187 bytes, sha256
  `58db3619c3847748b24107a2391fa80f99d2aa9594a3b3e69730c67e5a207632`;
  one member, `PTSPED-2021` (6,372,691 B, 15,705 lines, UTF-8, LF, no
  final newline): `<key>\t<article HTML>`.

## Licence

README.md, "## License", verbatim: "This derived work follows the
license stated in the source file: Corrected reprint © The Pali Text
Society / Commercial Rights Reserved / Creative Commons Licence
by-nc/3.0/" (followed by the credit line naming Buddhadust's HTML as
the source). The file's own `000License` row (kept here)
says the same. CC BY-NC 3.0, class nc.

## Delivery grains

The repository serves one dictionary in 17 scripts (roman, Bengali,
Brahmi, Cyrillic, Devanagari, Gujarati, Gurmukhi, Kannada, Khmer, Lao,
Malayalam, Myanmar, Sinhala, Tai Tham, Telugu, Thai, Tibetan — only the
headwords change script) and two containers: `stardict/*.zip` (StarDict
builds) and `tabfiles/Tabfile_*.zip` (tab files "for developers");
`dev/` holds the converter scripts and an SQL dump of the same rows.
**TAKEN**: the roman tab file. The other builds are the same rows in
other scripts or containers and are never fetched, so no specimen is
pinned.

Inside the file, rows skipped by rule (specimens kept here):
- front matter — `000License` (kept), `001info` (56,531 B, the title
  page and Buddhadust's notes; not kept for size), `002info` (kept,
  Stede's afterword);
- the converter's hyphenless twins — `atiambila` (kept) repeats
  `ati-ambila` byte for byte; 48 such pairs in the file.

## Cut

16 rows, bytes verbatim, in file order (upstream line numbers, 0-based):
`000License` (0), `002info` (2), `a` (3, non-NFC, four homograph
articles), `aṃsa` (4), `aṃsi` (5, non-NFC), `akka` (21), `ati-ambila`
(344), `atiambila` (352, the twin), `ābandhati` (2702, an etymology
opened with "(" and closed with "]"), `āraddha` (2817, a tab inside the
article), `āluḷa` (2883, a note opened with "(" that never closes),
`kasāya` (4890, three tabs, a variant before the etymology),
`nibbāna` (7572, opens on its etymology section), `bhikkhu` (10719),
`vāseti1` (12297, a homograph digit in the key), `vāseti` (12298).
Each kept line keeps its newline (the file's last line, not kept, has
none).
