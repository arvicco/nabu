# giellalt-dicts fixtures

Trimmed real files from the GiellaLT dictionary repositories
(github.com/giellalt), retrieved 2026-12-23 through the GitHub contents API
from each repository's `main` branch. The tree mirrors
`canonical/giellalt-dicts/`: one directory per repository.

| Fixture file | Upstream file | Kept |
|---|---|---|
| dict-lav-liv/src/particles_lavliv.xml | src/particles_lavliv.xml | whole file (8 entries) |
| dict-fin-liv/src/N_finliv.xml | src/N_finliv.xml | 17 of 12,939 entries: the first three, and every entry whose Livonian side is *dek* or *drīv* (the `<tCtn>`/`<re>` restriction shape) |
| dict-vot-rus/src/Num_votrus.xml | src/Num_votrus.xml | whole file (13 entries) |
| dict-rus-vot/src/CC_rusvot.xml | src/CC_rusvot.xml | whole file (3 entries) |
| dict-rus-vep/inc/V_rusvep.xml | inc/V_rusvep.xml | 4 of 704 entries (the first two; бегать and белеть — italic notes inside `<t>`, an example) |
| dict-olo-rus/src/Num_olorus.xml | src/Num_olorus.xml | whole file (10 entries, with the in-file `<lics>` CC BY 3.0 header) |
| dict-rus-olo/src/A_rusolo.xml | src/A_rusolo.xml | 3 of 3,278 entries: ведущий (five meanings, mixed prose) and both верховой homographs (`<nr>`, `<stress>`) |
| dict-rus-olo/inc/misc_incoming_rusolo.xml | inc/misc_incoming_rusolo.xml | entries 0, 1 and 4 (an example-only entry; an empty `<t>`) |
| dict-lav-liv/dtd/lavliv.dtd | dtd/lavliv.dtd | rejected grain specimen (the schema) |
| dict-lav-liv/README.md | README.md | rejected grain specimen (the repository README) |

Trimming keeps the prolog and root element byte-verbatim and cuts whole
`<e>` elements; nothing inside an entry is edited.

## Delivery grains

Each repository serves: `src/*.xml` (one dictionary file per part of
speech — ACCEPTED, one document each), `inc/*.xml` (dict-rus-vep keeps its
files there; dict-rus-olo one file of incoming entries — ACCEPTED), `dtd/`
(the schema — rejected, not discovered), `docs/` and `.github/` (site and
tooling — not fetched), `README`/`README.md`/`LICENSE` (fetched for the
record, not parsed). Inside a file, an `<e>` is one entry; an `<e>` whose
headword `<l>` is empty is skipped by rule and counted in
`discovery_skips` (none upstream at retrieval).

## Licence

Each repository's LICENSE file is the CC BY 4.0 legal code ("Attribution
4.0 International"); the README of dict-lav-liv reads "The content is
licensed under the CC-BY-4.0 license." The olo-rus files carry an older
in-file notice: "This code is made available under a Creative Commons
Attribution license http://creativecommons.org/licenses/by/3.0/no/deed.en
… Work by AKU, Kone foundation, Giellatekno at UiT and members of the
language communities."

## Upstream count

Upstream publishes no entry counts. Census of the full files on
2026-12-23: lav-liv 15,522 `<e>` → 11,165 Livonian keys; fin-liv 26,226
`<e>` → 17,708; vot-rus 987; rus-vot 984; rus-vep 2,191; olo-rus 13,384;
rus-olo 17,750 — 64,169 entries in 72 files, 0 skipped.
