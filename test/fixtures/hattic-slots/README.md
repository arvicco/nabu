# hattic-slots fixture

Trimmed REAL excerpt of `data/hattic.tsv` of github.com/drellem2/hattic-semitic
at commit 341b43a4959e58ae1fe2e439cc7adbd07df4e339 (2026-10-03), retrieved
2026-12-26 from
https://raw.githubusercontent.com/drellem2/hattic-semitic/341b43a4959e58ae1fe2e439cc7adbd07df4e339/data/hattic.tsv
(14,302 bytes, 101 lines, sha256 e90b9957…). Licence: LICENSE-DATA, CC BY 4.0
for everything under data/ (the repository's selection, arrangement,
annotation and commentary; the cited editions keep their own rights).

## Delivery grains

`data/` serves hattic.tsv (ACCEPTED), proto_semitic.tsv,
proto_afroasiatic.tsv, proto_afroasiatic_hsed.tsv, control_proto_uralic.tsv
(the same 100 slots filled from other works' reconstructions — not Hattic,
never fetched: the adapter fetches the one file) and morphology.md (prose).
Inside hattic.tsv one row is one Leipzig–Jakarta slot: a row with a `form`
is an entry; a row without one is an empty slot, SKIPPED by rule and
counted in discovery_skips (the four `morphology`-strand slots 9, 14, 35,
56 never carry a form). Upstream states "One row for each of the 100
Leipzig–Jakarta slots": 24 filled + 76 empty = 100.

## Cut

Upstream lines 1, 2, 4, 7, 10 and 12, byte-verbatim and in order: the
header; slot 1 (fire — empty, the rejected grain); slot 3 (to go — nu,
secure, Schuster 1974 p. 146); slot 6 (tongue — aleb, secure, Schuster 1974
p. 96); slot 9 (you (2sg) — a morphology slot, empty); slot 11 (to come —
a-ša-a, doubtful, exploratory).

## Refresh

Fetch the file at the pinned commit and take the lines named above.
