# gallicorpora-incunabula fixtures

Retrieved 2026-12-25 from https://github.com/Gallicorpora/HTR-incunable-15e-siecle
(branch `main`, commit 6e050f91, 2024-07-04), kept under `repo/` (the
adapter's workdir). The pages are whole, byte-identical copies of
`https://raw.githubusercontent.com/Gallicorpora/HTR-incunable-15e-siecle/main/<path>`;
the two TEI files are TRIMMED to their header (everything through
`</teiHeader>`, then `</TEI>`).

## Upstream's delivery grains (the tree at main, censused 2026-12-25)

The layout of gallicorpora-manuscripts (see that README): `data/<ark>.xml`
TEI headers (13, READ for the header), `data/<ark>.txt` derived text (13,
REJECTED), `data/<ark>/` per print (the DOCUMENT grain) with `.xml` ALTO
pages (149, ACCEPTED), `.chocomufin.xml` derived copies (149, REJECTED) and
`.jpg` images (149, REJECTED). The rejected grains' specimens are those of
the gallicorpora-manuscripts fixture (same CI, same layout); the test writes
stand-ins.

## Upstream's own count

htr-united.yml: 7,608 lines over 149 files. The full tree through the
adapter (2026-12-25): 13 documents, 149 pages, 7,608 TextLines, 1 empty →
7,607 passages.

## Licence

As gallicorpora-manuscripts: LICENSE CC0 1.0; htr-united.yml and the TEI
headers CC BY 4.0; the stricter is taken.

## Files

| path | why |
|---|---|
| `repo/data/bpt6k1521441j.xml` | TEI header (trimmed): the Quatre fils Aymon, [Lyon, 1483, RES-Y2-364 |
| `repo/data/bpt6k1521441j/bpt6k1521441j_f8.xml` | its page view 8 |
| `repo/data/btv1b8600164t.xml` | TEI header (trimmed): L'Amoureux transi, no date or imprint in the record |
| `repo/data/btv1b8600164t/btv1b8600164t_f9.xml` | its page view 9 — the set's one empty line |
