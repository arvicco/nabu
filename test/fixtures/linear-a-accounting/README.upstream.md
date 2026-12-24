# An accounting edition of the Linear A administrative documents

**Version 0.3 (preview, December 2026).** First public release. It is a working edition: what is missing is listed under *Limitations* and will be added in later versions of the same record.

Author: Gabriele Goi (independent researcher, Milan). Licence: [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) for our tables, counts and paraphrases, **except** the folder `sigla_cc-by-nc-sa/`, which derives from SigLA and keeps SigLA's licence (CC BY-NC-SA 4.0). The corpus files are not redistributed: they stay in [lineara.xyz](https://lineara.xyz) and [SigLA](https://sigla.phis.me). `fragments.csv` and `totals.csv` repeat the transliteration of single words and signs (Younger's readings as encoded in lineara.xyz) only as keys, so that our flags can be joined to the corpus.

## What this is

One record per administrative document of Linear A (1,418 documents). Each record links the document to what published scholars have said about it, with page references, sets the available tablet typologies side by side, checks the stated totals arithmetically, flags broken words, and adds a one-line accounting summary in English.

As far as we could find (search of 10 December 2026), no one has published a per-document index that sets several authors' statements, page references and typologies side by side. The closest existing works are the *Linear A Research Workbench* (Pavlicek), which shows Younger's comments only, and the bibliographic schema of hawkinsnick/Linear-A, which is still empty.

The automatic check of the totals is **not** new. Gurdzhi (2026, [10.5281/zenodo.21115704](https://doi.org/10.5281/zenodo.21115704)), Vrancianu (GitHub marius-vrancianu/aegean-scripts, finding 002), Baron (V3R1T4S) and the Workbench have already done it. We include the check because each record needs it, and for each total we report whether we agree with Gurdzhi 2026.

The edition adds no interpretation of its own beyond the arithmetic. It does not translate Minoan words.

Related work by the same author:
- Goi, G. (2026). *What would it take to decipher Linear A? A simulation on Linear B*, v2. [10.5281/zenodo.25041758](https://doi.org/10.5281/zenodo.25041758)
- Goi, G. (2026). *How rarely does Linear A name places? A quantitative comparison with Linear B archives*, v2. [10.5281/zenodo.25055744](https://doi.org/10.5281/zenodo.25055744)

## Files

All tables are in `data/`.

| file | one row per | content |
|---|---|---|
| `documents.csv` | document (faces joined, e.g. `HT123+124`) | siglum (lineara.xyz and GORILA style), site, findspot, context, support, scribe, GORILA volume and pages, type in Montecchi 2010, Schoep 2002 (second-hand, see below) and Hogan 2025, common axis and agreement, commodities, accounting operators, word counts with fragments, **accounting paraphrase**, summary of the total checks, contested readings, counts of claims and of independent first-hand authors (four versions), priority rank |
| `totals.csv` | KU-RO or PO-TO-KU-RO total × column | stated total, sum of entries (all / without damaged fractions / without any damaged number), difference and status under four sets of fraction values; damage flags; `external_agreement` with Gurdzhi 2026 |
| `claims.csv` | statement by an author about a document | author, short reference, pages, `via` (original author, when the claim is reported by someone else), topic, `paraphrase_en`, `paraphrase_it` (the working paraphrase from which the English was made), first-hand flag |
| `mentions.csv` | document × source | uncurated mentions with pages and themes (not counted as claims) |
| `fragments.csv` | word or sign | transliteration, token type, `is_fragment` |
| `contested.csv` | open question | competing readings or values, with sources and the documents affected |
| `sources.csv` | bibliographic item | full reference, DOI or URL, access, how we read it |
| `claims_out_of_scope.csv` | claim | claims on documents outside the administrative scope (inscribed pithoi, weights, stone vessels, the Petras and Knossos labels) or missing from lineara.xyz |
| `edition.json` | document | the same data, nested |
| `records.md` | document with claims | the same content as a readable record per document, in rank order |
| `sigla_cc-by-nc-sa/sigla_uncertain_readings.csv` | doubtful sign in SigLA | the 44 sign attestations that SigLA marks as doubtful, aligned to `fragments.csv` by face and position where possible. **Licence CC BY-NC-SA 4.0** (derived from SigLA, Salgarella & Castellan) |

Join keys: `doc_id` everywhere; `face` + `position` between `fragments.csv` and the SigLA file.

## Method

**Corpus and scope.** We use `LinearAInscriptions.js` from lineara.xyz (GitHub mwenge/lineara.xyz, clone of 10/12/2026), which encodes Younger's readings. The edition covers documents on administrative supports (tablets, lames, bars, nodules, roundels, sealings, labels) and any other document carrying numerals. The Knossos ivory sceptre (KN Zg 57-58) is always excluded; its text is not read here.

**Fragments.** lineara.xyz marks breaks only in its `words` layer, not in `transliteratedWords`. We read both layers together and flag every broken word (defect D1 in Tsirkas 2026).

**Totals.** `kuro_check.py` splits each face into entries and assigns numerals to the column of the preceding logogram. A KU-RO closes the entries above it; a PO-TO-KU-RO is compared with the sum of the KU-RO totals. Each total is computed with four sets of fraction values:
- Younger (the corpus values);
- Corazza et al. 2021;
- Schrijver 2014;
- Montecchi 2013 / Cash & Cash 2011.

Difference = sum of entries − stated total. The parser was checked against cases discussed in print (HT 13, HT 9a-b, HT 94a, HT 118, HT 122, HT 123+124). In version 0.3 three defects were corrected: erased signs (`[[...]]`) are skipped (HT 127b); a total written after a broken sign is marked `damaged-column` (HT 39); a logogram written as a word right after KU-RO is read as the column of the total (HT 130). Gurdzhi's 28 column checks are matched by face, column and stated total: 25 agree, 2 differ (HT 119, a reading; HT 122b PO-TO-KU-RO, a different method), and 1 (HT 127b) has no counterpart in our columns.

**Typologies.** Montecchi 2010 classifies by commodity, Schoep 2002 by document structure, Hogan 2025 (`network/transactions.js`) by transaction structure. Each is kept under its own name. The common axis has four values (MULTI, SINGLE, PERS+GOODS, ENTITIES). It is our own reduction, fixed before the comparison, and is only a reading aid.

**Claims and independence.** Every claim is our own paraphrase, with author, year and page. We never quote more than a few words. A view reported by someone else counts for the reporter, and `via` names the original author: Schoep's typology as given by Younger counts for Younger, not for Schoep. Authors are counted as lineages (co-authored papers that include Montecchi count as Montecchi). Our own observations are flagged and never counted. Four counts are given:
- `n_independent_authors`: all first-hand authors, including the machine-readable layers of Hogan (typology) and Gurdzhi (totals);
- `n_independent_authors_without_hogan_gurdzhi`: without those two layers, which are analyses of the same digital text rather than independent readings;
- `n_independent_authors_strict`: as above, and Palmer 1995 counted only where she discusses the document itself, not as one member of a list of three or more;
- `n_independent_authors_with_mentions`: adding the uncurated mentions.

**Ranking.** Documents are ranked by independent first-hand authors **without** Hogan and Gurdzhi, then with them, then by first-hand claims, then by all claims.

| independent first-hand authors | all | without Hogan and Gurdzhi | strict | with mentions |
|---|---|---|---|---|
| 3 | 37 | 27 | 22 | 37 |
| 4 | 22 | 13 | 8 | 26 |
| 5 or more | 23 | 6 | 4 | 26 |

**Accounting paraphrase.** One line per document, in a fixed order: commodity · operation · number of entries · stated total vs sum · gap and its explanation, attributed to a source. Every number in a paraphrase comes from `totals.csv`, from the counts in `documents.csv` or from a claim with its page; `verify_numbers.py` checks this for all 1,418 documents (0 numbers without a source). Paraphrases describe goods and numbers only. Logograms keep their conventional labels: `CYP` is the corpus label for A303, which most scholars take as wheat (see `contested.csv`); `NI` is left unglossed. The entry count is rule-based (a label followed by at least one numeral).

**English paraphrases of the claims.** The claims were first paraphrased in Italian, the project's working language, and translated for this version: 312 claims by fixed rules (Montecchi 2010 classes, Schoep types), the others by hand. An automatic check confirms that every number in each English paraphrase matches the Italian one. Both columns are kept.

## Sources

The curated layer comes from full readings of:
- Montecchi 2009, 2010, 2012, 2013, 2017a, 2017b;
- Schrijver 2014;
- Uchitel 2002-03;
- Palmer 1995 (Aegaeum 12, put online by the University of Liège), pp. 135-149;
- Younger's web edition (Internet Archive copies of December 2019 and, for the revisions, of November-December 2023) and the Introduction of the PDF edition on Academia.edu (2024);
- Hogan's `transactions.js`;
- Gurdzhi's `arithmetic_results.txt`.

GORILA page references were taken by OCR from the GORILA I-V scans in lineara.xyz. The full list, with what we read and how, is in `sources.csv`.

## Limitations

1. **Schoep 2002 is second-hand.** Her typology (177 documents) and the page references to her book come from Younger's commentary. They will be replaced by a first-hand reading in a later version.
2. **Younger.** The PDFs posted on Academia.edu in 2024 (HTtexts and misctexts, read on 11/12/2026) carry the 2019 text. The revisions found in the archived web copies of November-December 2023 are not in them, so those claims are cited as "web edition, archived copy of Dec. 2023". Six claims come from the Introduction PDF (2024). On HT 93 Younger gives two different figures for the same discrepancy (noted in the claim).
3. **LAIF not checked.** The Linear A Inscription Finder is cited in WoLA (2025, p. 30) as in development; no public page was found on 10/12/2026.
4. **Uncertain readings: partial, and under another licence.** lineara.xyz does not flag uncertain readings (defect D12 in Tsirkas 2026). SigLA (`database.js`, read 11/12/2026) marks 44 of its 5,184 sign attestations as doubtful. 31 of them are aligned to 28 tokens of `fragments.csv` (27 same sign; 4 different reading, checked by hand: HT 116a, HT 6b, TY 2, ZA 18a); 13 have no counterpart in lineara.xyz. SigLA covers only part of the corpus, so the absence of a flag does not mean a secure reading. The file is in `sigla_cc-by-nc-sa/` under CC BY-NC-SA 4.0.
5. **Source imbalance.** Montecchi accounts for 280 of the 571 first-hand claims that do not come from Hogan or Gurdzhi (49%). Montecchi and Younger together account for 58% of the claims on the top 100 documents. Without the two machine-readable layers, six documents reach five independent authors (HT 27, 89, 94, 100, 102; KH 7); four in the strict count.
6. **Haghia Triada bias.** HT documents make up 81 of the top 100. Khania has 89 documents with claims, 88 of them with a claim by Younger. Outside HT, six documents have three or more independent authors without the machine-readable layers (KH 7, KH 85, ZA 11, ZA 15, PE 1, ZA Zb 3).
7. **Shared digital text.** Our totals, Gurdzhi's and Hogan's typology all rest on the same digital transcription (lineara.xyz / GORILA). They are independent analyses, not independent readings of the tablets.
8. **Parser limits.** Entries grouped under a word that contains a logogram (SA-VIN and ME-VIN on ZA 15a) and entries on the previous face, when the face with the total has entries of its own, are not summed. Such totals are flagged (`previous_face_open_entries`); their status is `no-column` or `mismatch` and should be read as "scope uncertain". Where a gap is not explained by a source, the paraphrase says "automatic scope, gap not discussed in the indexed sources".
9. **Pages.** All but 13 claims have a page reference. The 13 are: 8 classes cited from the index of Montecchi 2019 (book not read), 1 from an index of Montecchi 2022, 2 unverified chains of citation, 2 of our own observations. 34 page references were added in this version by locating the passage in the source text.
10. **Coarse topics.** Claim topics come from keyword rules and should be checked by hand.
11. **Corpus coverage.** lineara.xyz does not include the 2024 supplement to GORILA (Del Freo & Zurbach, RILA-S1: 107 documents, about 5.6% of the signs).

## How the tables are rebuilt

Scripts in `scripts/` (Python 3, standard library only). With a sparse clone of lineara.xyz (`/*.js` and `/network/*`) and a clone of deemkeen/linear-a-arithmetic:

```
sh scripts/run_all.sh <lineara.xyz> inputs/f7 inputs/passo1 <linear-a-arithmetic>/arithmetic_results.txt out/data data/sigla_cc-by-nc-sa/sigla_alignment_input.csv inputs/passo4
```

The first step re-runs the KU-RO check (`kuro_check.py`) and writes its table into `inputs/passo4`. The input CSVs in `inputs/f7` are the project's working files, with the claims paraphrased in Italian; `inputs/passo4/translations_en.json` holds the English versions. `inputs/passo1/hogan_transactions.json` is `network/transactions.js` of lineara.xyz converted to JSON (its author disclaims copyright). Rebuilding from these inputs and the clones of 10/12/2026 gives the tables in `data/` byte for byte.

Scripts: MIT licence.

## How to cite

Goi, G. (2026). *An accounting edition of the Linear A administrative documents* (version 0.3) [Data set]. Zenodo. DOI to be assigned at publication.

Please also cite the scholars whose statements you use: each claim carries its author and page.
