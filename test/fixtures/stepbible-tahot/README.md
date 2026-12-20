# stepbible-tahot fixtures

Retrieved 2026-12-20 from STEPBible-Data (github.com/STEPBible/STEPBible-Data),
directory `Translators Amalgamated OT+NT`, at commit
`5de0a47f35f0fc13dfe1430d104e5db8a4285f9c` (master, 2026-11-02 — the commit
stepbible-tagnt pins). Raw URL shape:

    https://raw.githubusercontent.com/STEPBible/STEPBible-Data/5de0a47f35f0fc13dfe1430d104e5db8a4285f9c/Translators%20Amalgamated%20OT%2BNT/<file>

The excerpts were cut from HTTP range reads of the four files (header plus
windows around the specimens below); no whole file was downloaded.

License: CC BY 4.0 — repo README ("STEPBible Data Repository CC BY 4.0") and
every file header ("Data created by www.STEPBible.org based on work at
Tyndale House Cambridge (CC BY 4.0)"; "Attribute the data to Tyndale House
and STEPBible.org, and include a link to STEPBible.github.io/STEPBible-Data
as the source of this data"). The header also asks: "Please do not post
copies of this data file elsewhere, so that this remains the single
up-to-date source". These trims are small test excerpts kept for the
parser's regression suite, not copies of the data files.

## Delivery grains upstream serves (directory listing at the commit)

| Grain | Files | Taken? |
|---|---|---|
| TAHOT — Hebrew OT amalgam, word per row | `TAHOT Gen-Deu` (18,190,495 bytes), `Jos-Est` (24,500,357), `Job-Sng` (9,540,663), `Isa-Mal` (17,977,558) — `… - Translators Amalgamated Hebrew OT - STEPBible.org CC BY.txt` | **accepted**: one document per BOOK (39), one passage per Hebrew verse |
| TAGNT — Greek NT amalgam | two files | the held `stepbible-tagnt` source; never fetched here |
| OLD format TOTHT — older Hebrew OT tagging | subdirectory `OLD format TOTHT/`, four files | not taken: superseded by TAHOT (same text, older tagging); never fetched |

This source's tree only ever holds what #fetch writes (the four TAHOT
files), so no rejected grain can appear in it; a stray `.txt` counts as
unrecognized. The rejected-grain specimen for TAHOT inside TAGNT's tree is
`test/fixtures/stepbible-tagnt/TAHOT-Job-Sng/`.

Inside a TAHOT file the grains are: the documentation header (76 lines in
Gen-Deu, 77 in the other three), per
English verse a block of `#`-prefixed summary rows (`# Gen.1.1`,
`#_Translation`, `#_Word+Grammar`, `#_Significant variant`; a long verse
repeats them as `#_Gen.1.2` — a derived restatement of the word rows, not
ingested), a per-verse column-header row (`Eng (Heb) Ref & Type …`), and the
word rows (`Gen.1.1#01=L …`) — the accepted grain.

## Files (byte-identical excerpts, upstream line order kept)

- `Gen-Deu/…` — the header plus the verse blocks of Gen 1:1–2, Gen 4:8 (two
  X words from the LXX, numbered #0501/#0502), Gen 31:55 and 32:1 (English
  refs whose Hebrew refs are 32:1 and 32:2), Gen 35:21 (a Q(K) word: Qere in
  the text, Ketiv and Leningrad's form in the variant columns; a "+"-tagged
  name spanning two words).
- `Jos-Est/…` — the header plus Jos 21:36–37 (R: restored from 1 Chr 6) and
  Neh 7:67–68 (English 7:68 = Hebrew 7:67b, restored words numbered
  #1401–#1407).
- `Job-Sng/…` — the header plus Job 42:17 (the last verse of Job), Ps 1:1,
  Ps 3:0–3:1 (the title is English verse 0, Hebrew verse 1).
- `Isa-Mal/…` — the header plus Dan 2:4 (Hebrew turning Aramaic) and 2:5,
  and Mal 4:1–6 (Hebrew 3:19–24) through the end of the file.

## Reconciliation

Upstream advertises no word or verse total for TAHOT. The expected census of
the full files: 39 books, about 23,213 Hebrew verses (the WLC grid the held
oshb carries), about 306,000 word rows — settled by the first dry parse.

Git blob ids at the commit (the adapter's pins): Gen-Deu
`c691187517bec96b56029fecf136ed33369133ca`, Jos-Est
`0e3bf9b272ce086ee4f30518e08e257255ced550`, Job-Sng
`afcfc456431ab760f239bf77bee6cb9b9892e590`, Isa-Mal
`745a7241bf5aaf131155e3a6831a827c476eb3ee`.
