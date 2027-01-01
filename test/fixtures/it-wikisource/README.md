# it-wikisource fixtures

Real api.php captures from it.wikisource.org, retrieved 2027-01-01
(the first seven through the adapter's own fetch on a scratch subclass
whose cone was these titles; the rest by the same two calls by hand),
stored in the adapter's envelope shape (`pages/<pageid>.json`:
title/pageid/ns/revid/timestamp/wikitext verbatim + "cone" + "html"
(`action=parse&oldid=<revid>`) on admitted pages). The "cone" value of
each envelope is the provenance the full cone walk gives that page: a
century category (`Categoria:Testi del XIII secolo`), a censused work's
prefix (`prefix:Decameron`), or the contents page that led to a subpage
(`contents:Rime (Cavalcanti)`).

## Delivery grains upstream serves

- **The main-namespace page** — the document: a root filed in a century
  category (a single poem, letter, tract or account) or a subpage of a
  collection (a novella, a chapter, a poem). Its header
  (`{{Intestazione}}`: author, year, original language, translator,
  editor, scan Index) sits on the root; a subpage carries only
  `{{IncludiIntestazione}}`, sometimes with its own `autore=`. Each page
  states its own proofreading level (`{{Qualità|avz=…}}`).
- **The scan page** (`Pagina:<file>/<n>`, namespace 108) and **the scan
  Index** (`Indice:<file>`, namespace 110) — read only through the
  rendering.
- **The year subcategories** (`Categoria:Anni dei testi del … secolo`) —
  not walked; their pages sit in the century categories too.
- Rejected main-namespace grains, each with a specimen here: a
  contents page (a list of links), a Decameron day page (title leaf and
  rubrics), an editor's apparatus page (by its name, or signed by a
  modern editor), a modern translation, a work held elsewhere in a
  critical edition (the Commedia), a text the header dates 1500.

## Files

Admitted:

- `pages/1721.json` — Decameron, Giornata prima, Novella terza,
  `<pages index="Boccaccio - Decameron I.djvu">`, proofread 100%.
- `pages/11397.json` — Milione, chapter 5, proofread 75%.
- `pages/2278.json` — Canzoniere 1, with its `{{R|n}}` verse numbers.
- `pages/60611.json` — Giacomo da Lentini, "Guardando basalisco
  velenoso", under the wiki's "Dubbie attribuzioni" section.
- `pages/6741.json` — Guinizelli, "Al cor gentil rempaira sempre amore"
  (XIII secolo, 75%, no scan; its rendering carries the quality notice).
- `pages/35425.json` — the Ritmo cassinese (XII secolo).
- `pages/797266.json` — the accounts of the hospital of Udine, 1363
  (Lingua originale: friulano).
- `pages/1896.json` — Franco Sacchetti's Stabat Mater (translator
  Sacchetti, Anno di traduzione 1388; scan-backed, BEIC 1936).
- `pages/662271.json` — Rime (Cavalcanti), Guido Orlandi's sonnet to
  Guido (subpage signed `autore=Guido Orlandi`, 100%, scan-backed).
- `pages/469910.json` — Vita nuova, chapter I, with Barbi's commentary
  under a "Commento" heading on the same page.
- `pages/11644.json` — Rime (Alberti), poem 1 (scan-backed, the BEIC
  1966 edition).

Skipped by rule (no rendering — an excluded page is never rendered):

- `pages/1713.json` — the Decameron root (excluded).
- `pages/1715.json` — Decameron, Giornata prima (excluded).
- `pages/525667.json` — Decameron, Nota (apparatus).
- `pages/10389.json` — the Rime (Cavalcanti) root (contents).
- `pages/345733.json` — Rime (Cavalcanti)/Prefazione, signed by the
  editor Ercole Rivalta (apparatus).
- `pages/469900.json` — the Vita nuova root (contents).
- `pages/11642.json` — the Rime (Alberti) root (contents).
- `pages/68103.json` — "Dies Iræ", Giovanni Marchetti's translation of
  1857 (translation).
- `pages/1352.json` — Divina Commedia, Inferno, Canto I (held: the
  Commedia is in the library from UD_Italian-Old).
- `pages/122359.json` — "Te Maurum Laudamus", dated 1500 (late).

All whole.

Re-cut: prop=revisions (rvslots=main, rvprop=content|ids|timestamp)
for the titles, then action=parse with oldid=<revid> (prop=text,
disablelimitreport, disableeditsection, disabletoc) for the admitted
pages, and set each envelope's "cone" as above.
