# hgds fixtures

Retrieved 2026-12-23 from Zenodo record 10017218 ("The HistCorp Collection
of Historical Corpora and Resources - Part II", E. Pettersson, 2018-03-09,
licence field cc-by-4.0), member `hungarian-HGDS-all.zip`
(https://zenodo.org/records/10017218/files/hungarian-HGDS-all.zip,
25,214,824 bytes, md5 5c70c489cc7a6cfa6dc30dbe13b1ece0). The zip's one top
directory `hungarian/` is stripped, as `Nabu::ZipFetch` strips it in
canonical/.

## Delivery grains upstream serves (all inside the one zip)

| grain | count | taken? |
|---|---|---|
| `HGDS/txt/<date>-<sigle>_orig.txt` — the codex, original orthography, under a `# key: value` header; one sentence per line in the 12 normalized codices, the manuscript line in the other 35 | 47 | **the document** (passage = line) |
| `HGDS/norm/<date>-<sigle>_norm.txt` — the same sentences, hand-normalized spelling | 12 | a layer of its codex (annotation `normalized`) when its sentence count matches |
| `HGDS/tok/<date>-<sigle>_orig.txt` — the txt re-cut one token per line (HistCorp's UDPipe run) | 47 | rejected: derived from txt |
| `HGDS/anno/<date>-<sigle>_conll.txt` — CoNLL-U (lemma, POS, morphology) for five codices, clause-segmented | 5 | a layer of its codex (annotation `tokens`), aligned to the txt lines by form |
| `HGDS/norm/experiments/*` — normalization train/dev/test splits | 21 | rejected: an NLP experiment set |
| `hungarian-readme-HGDS` | 1 | furniture (read for the licence and counts) |

## Files here

Whole, byte-identical members of the zip unless marked trimmed:

- `hungarian-readme-HGDS`
- `HGDS/txt/1525-MiskTor_orig.txt` — Miskolc Fragment (1525), 41 sentences; its norm file aligns
- `HGDS/norm/1525-MiskTor_norm.txt`
- `HGDS/txt/1474-BirkK_orig.txt` — Birk Codex (1474), 160 sentences; its norm file has 161 (the unaligned case)
- `HGDS/norm/1474-BirkK_norm.txt`
- `HGDS/txt/14nn-15nn-MarTor_orig.txt` — Máriabesnyő Fragment, "turn of the 15th and 16th centuries", no norm
- `HGDS/txt/1532-KrizaK_orig.txt` — Kriza Codex (1532), a Middle Hungarian-period codex
- `HGDS/tok/1525-MiskTor_orig.txt` — rejected-grain specimen (tok)
- `HGDS/txt/1521-Konyvecse_orig.txt` — Könyvecse (1521), TRIMMED to the header and the first 4 sentence lines
- `HGDS/anno/1521-Konyvecse_conll.txt` — its CoNLL-U, TRIMMED to the header and the clauses of those 4 lines (68 tokens; upstream 639 KB)
- `HGDS/txt/1466-MunchK_orig.txt` — Munich Codex (1466), TRIMMED to the header and the first 55 sentence lines (line 55 carries the mark `{ó9vb}` the CoNLL-U lacks)
- `HGDS/anno/1466-MunchK_conll.txt` — its CoNLL-U, TRIMMED to the header and the clauses of those 55 lines (1,031 tokens)

The anno trims end at a CoNLL-U sentence boundary that coincides with the
end of the last txt line kept.
- `HGDS/norm/experiments/hungarian.hs-hu.dev.hs` — rejected-grain specimen (experiments), TRIMMED to the first 20 lines (upstream 127 KB)

Re-cut: download the zip above, unzip, copy the paths listed.
