# cao fixtures

Retrieved 2026-12-27 from https://www.rialto.unina.it/cao-indice/ (the bare
name rialto.unina.it does not resolve; the site answers at www.rialto.unina.it,
the name the FedOA catalogue links): the Corpus dell'antico occitano — diplomatic
editions of the troubadour chansonniers and four Occitan prose translations
(Università di Napoli Federico II and partner units; ISBN 978-88-6887-117-8,
DOI 10.6093/978-88-6887-117-8). robots.txt: `User-agent: *`, `Disallow:
/wp-admin/` only.

Licence, the FedOA Press catalogue page of the corpus
(https://www.fedoabooks.unina.it/index.php/fedoapress/catalog/book/298),
verbatim: "Questo volume è pubblicato con la licenza Creative Commons
Attribuzione 4.0 Internazionale." with the CC BY 4.0 badge → `attribution`.

## Files

Each a diplomatic edition page cut to a few whole columns (the `<p>` label and
its `<ol>` of lines kept byte for byte), inline `<style>`/`<script>` bodies
emptied, the page's second and third copies of the text emptied (the switcher
marker that ends the first copy is kept):

- `c/index.html` — chansonnier C (Paris, BnF, fr. 856; 9,066,378 bytes upstream):
  1rA (the list starts at line 36), 2rB (a rubric and the reference "FqMars
  155.10 (C 4)" inside a line), 10rB (marginal lines 26a–26e), 47rB (Bernart de
  Ventadorn's lark song, "de ioi las alas con-/tral ray", C 132), and both
  columns labelled 70rA.
- `a/index.html` — chansonnier A: 9rA (references inside the label paragraph;
  the page writes BdT numbers without their dot, "PAlv 3235 (A 2)") and 90rA
  (the lark song, "Deioi sas alas contral rai").
- `g/index.html` — chansonnier G: 1rA, 7vA (a reference ending "≡") and 41rA
  (a reference in the older inline grey style, "PVid 364.40 (G 75)").
- `passione-volg/index.html` — the Occitan Passion (Assisi, Chiesa Nuova 9),
  columns 127v and 128r.
- `note-c/index.html` — rejected-grain specimen: C's notes page, cut after its
  first notes.

## Delivery grains

| grain | taken? |
|---|---|
| `/cao/diplomatiche/<slug>/` — the 25 diplomatic edition pages the index links | **the documents** `urn:nabu:cao:<slug>`; passage = written column (`…:c:47rB`) |
| `/cao/note/note-<x>/` — the editors' notes, folio by folio | rule skip (never fetched) |
| `/wp-content/uploads/…/<x>.pdf` — the interpretative editions (13 of 25) | rule skip (never fetched) |
| `/wp-json/wp/v2/cao_diplomatiche/<id>` — the same pages as JSON | rule skip (never fetched) |
| caodiweb / caoinweb.ovi.cnr.it — the GATTO query front-ends | not a download |

Upstream's count: the index links 25 diplomatic editions (21 chansonnier pages
for 22 sigla — T1 and T3 share a page — and 4 prose texts). Dry parse of all 25
pages 2026-12-27: 25 documents, 9,082 columns, 297,295 lines, 6,397 poem
references. Against the editors' own item numbering (references / highest item
number): C 1,200 / 1197, D 447 / 447, E 456 / 454, M 463 / 464, N 469 / 465,
O 153 / 153, P 124 / 124, S 164 / 164, U 153 / 153, c 140 / 140 (the few
differences are references the editors repeat or skip, not examined one by one);
the pages
numbered per section (Mh2, T1/T3, T2) and the partial ones (F, Fa, H) do not run
from 1.
