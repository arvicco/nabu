# define-arhat — the dictionary entries a lookup of "Arhat" matches

Cut 2026-12-26 from the live catalogue's dictionary shelf (read-only):
every main entry `nabu define Arhat` matched, with the label facts the
pages show beside each dictionary (language, lect, family, branch, as
`Nabu::Query::RecordLabels` gave them that day).

This public half holds only the shelves whose licence class is `open`
or `attribution`: DCS (dcs-lexicon, dcs-senses — CC BY 4.0), the
Sanskrit Wiktionary extract, the Pentaglot Dictionary of Buddhist Terms
(ptg-san — CC BY-SA 3.0 TW), ORACC's glossaries (CC0), the StarLing
bases (free with acknowledgment), the Monlam headword list
(Apache-2.0), Wilkens' Old Uyghur dictionary and besedje16 (CC BY 4.0).
The non-commercial shelves of the same lookup (Monier-Williams,
Apte, Böhtlingk and Roth, Grassmann, Edgerton, the Vācaspatyam and the
Śabdakalpadruma) live in the gitignored `local/fixtures/define-arhat/`,
cut by the same recipe.

Shape (`entries.yml`): `sources` (slug, name, licence — cut at 90
characters — and licence class), `dictionaries` (slug, title,
language, source), `labels` (per dictionary slug) and `entries` (the
stored row: urn, entry id, key, headword, folded headword, short gloss
and the first four lines of the body, at most 600 characters).

The set is real upstream reality, quirks included: dcs-lexicon glosses
two homographs "[gramm.] root arh"; the Monlam list and besedje16 carry
no short gloss; three ORACC glossaries give "every month" for Akkadian
arhā and three "half brick" for Sumerian arha; three StarLing bases give
"egg" for Middle Korean ár(h).

Recipe: run `Nabu::Query::Define#lookup("Arhat", limit: nil)` on the
catalogue, select those urns' rows joined to their dictionaries and
sources, split by licence class, and dump with the labels of
`RecordLabels#names(language, lect: shelf_lects[slug])`.
