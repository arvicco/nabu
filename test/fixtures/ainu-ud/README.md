# ainu-ud fixtures

Real blocks of the six CoNLL-U files of Universal Dependencies for Ainu
(Koichi Yasuoka), byte-verbatim — every comment and token line intact,
blocks separated by one blank line as upstream, in file order — cut from
the repository at

https://github.com/KoichiYasuoka/UD-Ainu (HEAD 16e578aa0f821370bb37296c96ae4fbc3ba152f1, "bug fix", 2026-03-27)

Retrieved 2026-12-28 (one git clone).

License — LICENSE.txt is the full text of "Attribution-ShareAlike 4.0
International" (CC BY-SA 4.0;
https://creativecommons.org/licenses/by-sa/4.0/legalcode). These blocks
are redistributed under it. Credit: Koichi Yasuoka, UD-Ainu.

## Delivery grains

Upstream serves one grain: the treebank FILE, at the repository root,
one work (or one series) per file; the README lists exactly these six.
Within a file the grains are the `# doc` line (the bibliographic line
opening a work — the museum file carries nine), the `# page` mark and
the sentence block. The adapter takes the WORK as the document (one per
file; one per `# doc` publication in the museum file) and the sentence
block as the passage. Not treebank files, never read: `doc/` (viewer
pages and the Gorin source texts in ain/ja .txt), `editor/` (annotation
tooling), `README.md`, `LICENSE.txt`.

| File (upstream size) | Accepted? | Fixture cut (0-based block indexes) |
|---|---|---|
| `ain_kanazawa-ud-train.conllu` (997,844 B; 3,884 blocks / 17,725 words) | yes — 1 document | blocks 0–24 and 487–503: pages 1, 2 and 35 WHOLE (citations are minted from the page, so whole pages keep the fixture's ids the live ids); block 495 is a phrase with no `# text_ja` |
| `ain_syos-ud-test.conllu` (158,658 B; 104 blocks / 2,382 words) | yes — 1 document | blocks 0, 1 (the opening of song 1 — the owl god's song), 62, 63 (its last two sentences), 64 (song 6 opens), 100–103 (song 10's end, with the stray empty `# text =` block 101) |
| `ain_kagake-ud-test.conllu` (130,443 B; 82 blocks / 1,858 words) | yes — 1 document | blocks 0 (the work title and first heading, no tokens), 1–3 (Gorin1-01…03), 13 (the heading 君臣有義), 14 (Gorin2-01) |
| `ain_cyrillic-ud-test.conllu` (4,013 B; 8 blocks / 64 words) | yes — 1 document | WHOLE file |
| `ain_nam-ud-test.conllu` (129,393 B; 253 blocks / 1,890 words) | yes — 9 documents (one per `# doc`) | blocks 0–4 (the 2020-03-31 guidebook, pages 9 and 11 whole), 68–83 (the 2020-04-24 booklet WHOLE — no page marks, 12 blocks without tokens), 144–150 (the 2022-06-25 booklet's first seven blocks; 148 holds two `# text` lines), 209–211 (the 2024 Tokyo catalogue's first three) |
| `ja_syos-ud-test.conllu` (71,668 B; 41 blocks) | REJECTED by rule — Chiri's Japanese translation parsed as Japanese; the same lines ride as translations on the Ainu passages | block 0 (SYOS_6_1), the rejected specimen |

Upstream quirks pinned: no `# sent_id` in the kanazawa, cyrillic and
museum files; the compatibility kanji U+FA19 (神) in the syos and
kanazawa Japanese (NFC folds it to U+795E); text-only blocks without
token lines in the museum file; a block with two `# text` lines (museum
block 148); an empty `# text =` block (syos block 101).

Re-cut: clone the repository at the commit above and keep the listed
blocks of each file (split on blank lines), verbatim and in file order,
each file ending with one blank line.
