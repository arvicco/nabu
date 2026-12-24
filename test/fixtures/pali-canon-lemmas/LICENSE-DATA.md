# Data licences

This repository combines our own work with material from editions and
dictionaries that carry their own terms. Each layer is licensed separately.
The source code is under the MIT License (see `LICENSE`).

Licence texts:
- CC BY 4.0: https://creativecommons.org/licenses/by/4.0/
- CC BY-SA 4.0: https://creativecommons.org/licenses/by-sa/4.0/
- CC BY-NC-SA 4.0: https://creativecommons.org/licenses/by-nc-sa/4.0/
- CC0 1.0: https://creativecommons.org/publicdomain/zero/1.0/

| Layer | Paths | Licence | Why |
|---|---|---|---|
| Code | `src/`, `scripts/`, `tests/`, `archive/`, top-level `*.py` | MIT | Our software |
| Documentation | `docs/`, top-level `*.md` | CC BY 4.0 | Our writing |
| Critical apparatus and collation | `data/critical/`, `data/collation/` | CC BY-SA 4.0, except third-party readings as noted below | Built on the PTS edition as digitized by the Dhammakaya Foundation and distributed by GRETIL under CC BY-SA 4.0, whose ShareAlike term applies to adaptations |
| Lemma and part-of-speech annotations | `data/lemmatized/`, `data/lemmatizer/` | CC BY-NC-SA 4.0 | Derived from the Digital Pāli Dictionary (DPD), licensed CC BY-NC-SA 4.0 |
| Mahāsaṅgīti text, as distributed by SuttaCentral | `data/canonical/`, `data/sc-parsed/`, `data/sc-markup/` | Public domain (root text); our reformatting CC0 1.0 | SuttaCentral publishes its root texts as public domain and its own material under CC0 |
| PTS edition (GRETIL digitization), parsed | `data/gretil-parsed/`, `data/pts-parsed/` | CC BY-SA 4.0, © Pali Text Society and Dhammakaya Foundation | GRETIL's terms |
| Buddha Jayanti Tipiṭaka (Sri Lanka Tripitaka Project), parsed | `data/bjt-parsed/` | Public domain, as distributed by the Sri Lanka Tripitaka Project | SLTP's terms |
| Chaṭṭha Saṅgāyana (Vipassana Research Institute), parsed | `data/vri-parsed/`, `data/pts-canon/`, `data/pts-commentary/` | VRI's terms: free for non-commercial use, with attribution to the Vipassana Research Institute | VRI's terms; these files are not covered by a Creative Commons licence |
| Evaluation data | `evaluation/` | Per folder: CC BY-NC-SA 4.0 (`heldout-dpd/`, `random-sample/`), CC BY-SA 4.0 with third-party readings as below (`apparatus/`); scripts MIT | See `evaluation/README.md` |
| Our own data | `data/concordance/`, `data/aligned/`, `data/alignment/`, `data/unknown_words_report/`, `data/sources/`, `data/typeset/`, `data/dppn/proper_names.json`, `data/*.json` | CC BY 4.0 | Our work; the DPPN file is a list of names (facts), with attribution to G. P. Malalasekera's *Dictionary of Pāli Proper Names* |

## Third-party readings in the apparatus

The apparatus files (`data/critical/`, `data/collation/`) record, at each
variant place, the readings of all five editions. The readings of the
Chaṭṭha Saṅgāyana (Be, Vipassana Research Institute: free for non-commercial
use, with attribution) and of the Thai Royal Edition (Se, from the E-Tipitaka
database, for which no licence is stated) are third-party material and are not
covered by this repository's CC BY-SA 4.0 licence; they remain subject to
their sources' terms. They are short readings at variant places, recorded for
scholarship.

## Source texts not distributed

The raw source texts are not redistributed in this repository. Retrieve them
from their distributors, at the versions we used, with
`python scripts/fetch_sources.py`, which checks every file against
`data/sources/manifest.json`:

- SuttaCentral bilara-data (Mahāsaṅgīti root text and HTML markup), git commit
  884ae1ff;
- GRETIL's Pāli archive (PTS editions digitized by the Dhammakaya Foundation);
- the VRI text files as packaged in the R package `tipitaka`, with two
  documented corrections;
- the E-Tipitaka database of the Thai Royal Edition, and the Buddha Jayanti
  Tipiṭaka HTML from the Sri Lanka Tripitaka Project via Access to Insight,
  which must be obtained by hand (the script says where to put them).

## Courtesy requests

SuttaCentral asks that its texts not be used to build datasets for generative
AI. GRETIL and the Pali Text Society describe their files as provided for
scholarly purposes. The Vipassana Research Institute asks users to keep in
step with its corrections. This corpus is a scholarly resource built from
these published distributions.
