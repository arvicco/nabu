# ginza fixtures

Retrieved 2026-12-27 from https://github.com/telota/ginza_digitale_edition, branch
`main` at commit `5d18715d4f46f976cadbe8cdf613458a5f86140d` (2025-09-09, tag
`v1.0.0`): the digital edition of the Left Ginza (ginza smala) by Bogdan Burtea,
Berlin-Brandenburg Academy of Sciences and Humanities (TELOTA), ginza.bbaw.de.
Licence: the edition site's footer (public/index.html), verbatim: "Alle
Seiteninhalte unterliegen der Creative Commons Lizenz CC-BY 4.0"; the repository's
LICENSE (MIT, "Copyright (c) 2025 Berlin-Brandenburgische Akademie der
Wissenschaften / TELOTA - The electronic Life of the Academy"), copied here whole. The text is edited by hand from
twelve manuscripts and one print (the introduction, about_de).

## Files

All under `public/data/`, re-serialized through Nokogiri after the cut.

- `ginza_smala_manuscripts.xml` — the critical text (2,694,184 bytes upstream),
  TRIMMED to whole Petermann pages 1, 34, 38, 91, 107 and 110, the header and the
  three book divs intact. Pins: the nested apparatus on 1.1, the Mandaic sign
  `<g>` on 1.5, the doubled `<lb/>` on p. 34 (24 lines, not 25), the scribe's
  colophon and the part boundary on p. 38, the closing mark `s----a` whose lemma
  opens with an `<lb/>` on 91.18, a placeName on p. 107, the last page of the
  edited text (110).
- `ginza_smala_translation_de.xml` — the German translation (382,397 bytes
  upstream), TRIMMED to the same pages and 111 and 137 (translation-only pages;
  137 ends at line 12); book and chapter divs kept where they hold a kept page.
- `ginza_smala_glossary_{terms,persons,places}_de.xml` — TRIMMED to the first
  entry and the entries the kept text pages tag.
- Rejected-grain specimens: `ginza_smala_notes_de.xml` (whole, 1,900 bytes),
  `ginza_smala_about_de.xml` (the introduction, its first two divs kept),
  `ginza_smala_literature.bib` (its first two entries).

## Delivery grains

| grain | taken? |
|---|---|
| `public/data/ginza_smala_manuscripts.xml` — the critical text | **the document** `urn:nabu:ginza:smala` (myz), passage = Petermann page.line |
| `public/data/ginza_smala_translation_de.xml` — the German translation | **the sibling** `urn:nabu:ginza:smala-de` (deu), the same page.line keys |
| `public/data/ginza_smala_glossary_{terms,persons,places}_de.xml` | read for the labels of the tagged names; rule skip, not documents |
| `public/data/ginza_smala_about_de.xml` — the introduction | rule skip |
| `public/data/ginza_smala_notes_de.xml` — commentary notes (two test entries) | rule skip |
| `public/data/ginza_smala_literature.bib` — the bibliography | rule skip |
| the rest of the repository (the site's HTML, scripts, styles, fonts, images) | not fetched (outside the sparse cone) |

Upstream's count: the introduction gives the Left Ginza as 137 pages of
Petermann's edition. Dry parse of the whole release 2026-12-27: the critical text
2,669 lines (pp. 1–110; 8,687 apparatus entries; 138 tagged names), the
translation 3,320 lines (pp. 1–137); 2 text lines without a German line (61.25,
108.24), 653 German lines on pages the text does not yet reach.
