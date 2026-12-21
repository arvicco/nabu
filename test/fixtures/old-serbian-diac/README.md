# old-serbian-diac fixtures

`UD_Old_Serbian-DiaC.conllu` — real sentence blocks of UD_Old_Serbian-DiaC
(Vladimir Polomac, University of Kragujevac), byte-verbatim (every comment
and token line intact; blocks separated by one blank line as upstream),
cut from the record's single file:

https://zenodo.org/records/19317842/files/UD_Old_Serbian-DiaC.conllu

Retrieved 2026-12-21. The full file: 277,772 bytes, md5
cf9969de364bbed94300c33651895b24 (the record's own checksum), sha256
68cb14229679e8b60bb0ae11a059f54bdbfee8c86024e4b383570777ee72f7a1 —
8 charters, 142 sentences, 3,531 token rows.

License — the Zenodo record (doi:10.5281/zenodo.19317842), license
cc-by-4.0: Creative Commons Attribution 4.0 International. These blocks
are redistributed under it. Credit: Vladimir Polomac, UD_Old_Serbian-DiaC.

## Delivery grains (the whole record, censused 2026-12-21)

- The record: ONE file, the .conllu above. Nothing else to accept or
  reject.
- The charter: `# newdoc id = <U+2116><n>. <heading> (<date>)` (U+2116, the numero sign) — 8 in the file,
  THE DOCUMENT GRAIN (the record's description: "a total of 8").
- The sentence: `# sent_id = <U+2116><n>/<k>` with `# text` — 142, the passage.
- The token: 10 columns; no multiword ranges, no empty nodes.
- A bare `# newdoc` line (130 in the file, each followed by `# newpar`)
  inside a charter: the edition's paragraph marker, not a document —
  pinned below (charters 2 and 4) so the test can assert it never opens
  a document.

## The cut (charter → sentence blocks kept, from its first)

- 1. Потпис великог жупана Стефана Немање и кнеза Мирослава … (27. IX
  1186) — both sentences (the whole charter).
- 2. Повеља бана Кулина Дубровнику (29. VIII 1189) — sentences 1–3 of 7;
  2 and 3 open with the bare `# newdoc` / `# newpar` pair.
- 3. Потпис кнеза Мирослава … (17. VI 1190) — its one sentence (the
  whole charter).
- 4. Повеља великог жупана Стефана Немање (монаха Симеoна) манастиру
  Хиландару (1198-1199) — sentences 1–2 of 37: a year-span date, the
  Hilandar recipient, the Latin "o" in the heading, U+E003 (a Private
  Use Area code point beside the superscript letters) in sentence 1.
- 7. Повеља краља Стефана Радослава Дубровнику (4. II 1234) — sentences
  1–2 of 17.

Re-cut: fetch the URL above, split the file on blank lines, and keep the
first blocks of each charter as listed (a charter starts at its
`# newdoc id` line), verbatim and in file order.
