# biblia-medieval fixtures

Retrieved 2026-12-13 from the Biblia Medieval corpus (Andrés Enrique-Arias &
F. Javier Pueyo Mena, 2008-, www.bibliamedieval.es), via the download links
on https://bibliamedieval.es/recursos/textos:

    https://corpus.bibliamedieval.es/download_codice.php?codice=x1 … x14

Terms (https://bibliamedieval.es/consulta-corpus/corpus-condiciones): free
use with citation of the corpus; users report findings, publications and
transcription errors.

## What upstream serves (delivery grains)

- **The corpus unit download** (`x1` … `x14`, one per "códice" on the
  textos page; the server names it `x<N>_<dd_mm_yy>.txt` after the day of
  the download) — ACCEPTED: the fetch unit. One caret-delimited verse
  record per line, `unit^siglum^book^chapter^verse^folio^text`, UTF-8 with
  CRLF. The adapter stores each as `x<N>/x<N>.txt`; the document is
  manuscript (siglum) × book, the passage the verse record.
- **The web concordance** (corpus.bibliamedieval.es, paleographic and
  normalized views, verse-parallel display with the Latin and Hebrew
  sources) — an interactive query interface, not a download; not fetched.
  The NORMALIZED layer exists only there.
- **The transcription criteria** (corpus.bibliamedieval.es/criterios.pdf) —
  documentation, read for the conventions, not ingested.

There is no rejected FILE grain: every download is taken. Inside the
accepted grain, the line-level rules are pinned with real specimens:

## The trimmed files (lines copied byte-exact from the full downloads)

| file | upstream lines kept | what they pin |
|---|---|---|
| `x1/x1.txt` | 1, 2, 120, 1471, 1704, 2811, 2919–2922 + the final bare LF | Fazienda (00FAZ) Genesis and Jonah 2:1; the three 00XIII verses (folio `zzz`); the Latin + Castilian Psalm 33 fragment (00SAL); the trailing blank line |
| `x2/x2.txt` | 1–3, 133–134, 5065, 11776–11777, 12669, 23525–23526, 28602–28604, 31904–31907 | Escorial I.Y.6's Leviticus 1 (00YI6) beside E8's Leviticus 7; an E8/E6 bridge verse (0E8E6); E6 Jonah 2:1, Matthew 1, Romans 11:33–35; E8 Psalm 23:1; the duplicated 3 Esdras 9:43 record |
| `x3/x3.txt` | 1–3, 1344–1345, 2351, 5000–5003, 25055 | General Estoria: a verse-0 heading, a `|...|` gloss gap, an empty-text record (000GE 1:49:32), a text-initial U+FEFF, a blank line between records, a `#1#49#` inner-verse marker |
| `x6/x6.txt` | 6495–6500 | E19 1 Samuel 5: the record whose text continues on a caret-less next line |
| `x10/x10.txt` | 9823, 14133, 17022 | BNM 10288 Lamentations 1:1, Lucena's Matthew 1:1 (00LUC), a 000XV verse |
| `x12/x12.txt` | 2–3, 6909–6911, 15215 | Alba Bible Genesis 1:1–2 (no-break spaces around `|`), the siglum-less 1 Samuel 1:0 heading, Psalm 23:1 |
| `x13/x13.txt` | 234, 510, 1842, 1852 | Bienandanzas (BIENA) with a U+FEFF, 000XV, BNM 10288's Lamentations fragment filed again under x13, Salamanca's Esther |
