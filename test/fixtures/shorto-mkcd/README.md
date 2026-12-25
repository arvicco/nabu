# shorto-mkcd fixtures

Retrieved 2026-12-25 from ANU Open Research (the DSpace API, no login):

| book | record | PDF (ORIGINAL bundle) | bytes | sha256 |
|---|---|---|---|---|
| H. L. Shorto, *A Mon-Khmer Comparative Dictionary*, ed. Paul Sidwell with Doug Cooper and Christian Bauer (Pacific Linguistics 579, 2006; doi:10.15144/PL-579; hdl 1885/146282) | item 0d39362c-3ffa-4815-86bf-155af4393de2 | `579_Shorto.pdf`, bitstream e26ff727-6a02-4f3b-8436-66b3d992cda6 (MD5 2d178af970514e79ecf3c97200f66068, as the record lists it) | 15,028,174 | ec0ff984e280e96f03cc2f1085d0afac0a9b3be346d451d00a14b7f5d5056eeb |

Licence, the record's rights fields verbatim: dc.rights "Author/s retain
copyright", "CC BY-SA 4.0"; dc.rights.license "Released under Creative
Commons License (Attribution 4.0 International)"; dc.rights.uri
https://creativecommons.org/licenses/by/4.0/ — BY and BY-SA both stated,
taken as BY-SA, the narrower. The PDF's own first page is the series'
older out-of-print cover: "This PDF document may be copied, printed and
stored for use in libraries and for personal use. It may not be reproduced
for sale or distribution."; the imprint page: "Copyright in this edition is
vested with Pacific Linguistics".

## Delivery grains (everything upstream serves)

The record serves three bundles: ORIGINAL (the PDF — TAKEN), TEXT
(`579_Shorto.pdf.txt`, 3,012,491 bytes, DSpace's own extraction of the
PDF — REJECTED: the same text layer flattened, without the bold and italic
type that tell a reconstruction, a cited form and a gloss apart) and
THUMBNAIL (`579_Shorto.pdf.jpg` — REJECTED).

The PDF has 1,288 pages and carries the book TWICE: PDF pp. 1–645 and again
pp. 646–1,288, each copy opening with the out-of-print cover. Inside the
first copy (the book page is the PDF page less 46):

- PDF pp. 1–114: cover, title, imprint, contents, preface, the editors'
  notes, references, notes on the entries, abbreviations, Part 1 Vocalism
  and Part 2 Consonantism (prose with numbered examples) — REJECTED,
  skipped by rule;
- PDF pp. 115–577: Part 3, the Comparative Dictionary, book pp. 69–531,
  etyma 1–2090 — TAKEN;
- PDF pp. 578–604: Appendix A, South Bahnaric Comparisons, A1–A208 — TAKEN;
- PDF pp. 605–617: Appendix B, Palaungic Comparisons, B1–B122 — TAKEN (the
  editors' footnote to both appendices: "Note that reconstructions are
  Proto-Mon-Khmer");
- PDF pp. 618–645: Appendix C, the semantic index; Appendices D and E, two
  essays of Shorto's — REJECTED, skipped by rule;
- PDF pp. 646–1,288: the second copy — REJECTED, skipped by rule.

Inside the taken pages, the record is the etymon (a bold number and its
reconstructions at the margin); between entries stand pointer blocks for
variant reconstructions ("(*tiəʔ see 182 *tiəs blind.)"), taken as
cross-reference entries.

The text layer is real (Word → Acrobat Distiller 7, Charis SIL with
ToUnicode maps): the IPA of the cited forms, the Old Mon and Khmer
transliterations (ṅ ñ ṁ ḥ ā ’) and the Vietnamese tone marks come through
whole.

## Upstream count

The preface: "MKCD presents 2,246 etymologies with almost 30,000 lexical
citations"; the notes: "Some 156 extended etyma numbers (e.g. #6a, #798a)".
The reconciliation of the full parse is in the adapter's class comment.

## The trim

`mutool merge` (mutool 1.28.0) of real pages, the stext extraction of the
trim recorded beside it (`mutool draw -F stext`, gzipped).

- `pl579/579_Shorto.pdf` — PDF pages 1, 115, 116, 126, 140, 232, 344, 577,
  578, 605, 617, 618, 646 (sha256 of the trim
  25de01314e0cb9a19186680a546b28d08bc329d25fd417c0b5e980a68764faa3):
  - p. 1, the out-of-print cover — the REJECTED front-matter grain's
    specimen;
  - pp. 115, 116 = book pp. 69–70: the Part 3 title, etyma 1–7 and 6a, two-
    and three-label etymologies, a pointer block (*.rʔaʔ);
  - p. 126 = book p. 80: etyma 45–50, a dagger, a pointer block;
  - p. 140 = book p. 94: etymon 105, its head set at the paragraph indent;
  - p. 232 = book p. 186: 538(I) and 538(II), Old Khmer, the loan arrows;
  - p. 344 = book p. 298: 1045 *mat 'eye' (Old Mon, Vietnamese, a list of
    names sharing one form, the Munda and Austronesian comparisons);
  - p. 577 = book p. 531: the last etyma 2087–2090 and a long pointer block;
  - p. 578 = book p. 532: Appendix A's first page and its footnote;
  - pp. 605, 617 = book pp. 559, 571: Appendix B's first and last pages
    (the capital glottal stop Ɂ);
  - p. 618 = book p. 572: Appendix C, the semantic index — the REJECTED
    index grain's specimen;
  - p. 646: the second copy's cover — the REJECTED copy grain's specimen.
- `pl579.stext.xml.gz` — the recorded extraction.
