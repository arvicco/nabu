# OEDT fixture (Nerthus-Project/UD_Old_English-OEDT on Hugging Face)

Real bytes from huggingface.co/datasets/Nerthus-Project/UD_Old_English-OEDT
at revision `f7009986fcc648502acba49955c621546edb1db8` (main, 2026-03-20),
retrieved 2026-12-25 by one git clone. The adapter's workdir is `tree/`
(the cloned repository's layout).

## Delivery grains upstream serves (census of the whole set, 2026-12-25)

- `ang_oedt-ud-{train,dev,test}.csv` — ACCEPTED: CoNLL-U exported through a
  spreadsheet, ";"-separated, ten cells per row, an all-empty row after each
  sentence; 211 token rows in the train and test files are TAB-separated
  stretches pasted in, and 22 rows carry a quote character as FORM and LEMMA
  written as `"<TAB>"`. Read line by line: 2,817 sentence blocks, of which
  2,813 become passages (3 identical repeats dropped, 1 sentence with an
  unreadable token row — `ÆHOM1.005.031.001` — left out and named in
  metadata), 54,570 tokens, 54,468 with a lemma. The sentences regroup by
  their text code into nine documents: OROS 386 · MARK 378 · ÆHOM1 386 ·
  ASCA 518 · ASCE 45 · BERU 187 · BOET 175 · MART 257 · the laws 481.
  Upstream's own count: "around 55,000 Old English words" (the card).
- `ang_oedt-ud-{train,dev,test}.txt` — REJECTED by rule: the same sentences
  as plain text, one per line (specimen: the first 3 lines of the train file).
- `README.md` — the dataset card (whole): licence, provenance, annotation.
- `.gitattributes` — repository plumbing, not fixtured.

## Layout of tree/ (trims are whole sentence blocks, bytes verbatim, in file order)

- `ang_oedt-ud-train.csv` — 6 of 1,179 blocks: the first three (MARK, with
  the byte-order mark), OROS.001.002.001, and both blocks under
  `OROS.001.029.001.` (one sentence id for two different readings).
- `ang_oedt-ud-dev.csv` — 6 of 699 blocks: the first two (ASCA), the first
  LAWSAF block, both identical `MARK.006.045.001.` blocks, the first MART.
- `ang_oedt-ud-test.csv` — 5 of 929 blocks: the first two (ÆHOM1), the first
  BOET and ASCE blocks, and the block whose sent_id carries its prefix twice
  (`# sent_id = # sent_id = BERU.002.009.004`).
- `ang_oedt-ud-train.txt` — its first 3 lines.
- `README.md` — whole.

## Licence

The card's front matter `license: cc-by-sa-4.0` and its line
"**License:** CC BY-SA 4.0"; the same treebank's UD repository
(UniversalDependencies/UD_Old_English-OEDT, LICENSE.txt): "The treebank is
licensed under the Creative Commons License Attribution-ShareAlike 4.0
International." → `attribution`.
