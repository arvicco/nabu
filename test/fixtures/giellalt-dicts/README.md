# giellalt-dicts fixtures

Trimmed real files from the GiellaLT dictionary repositories
(github.com/giellalt), retrieved 2026-12-23 (the first seven) and
2026-12-24 (the Permic, Mordvin, Mari and Saami pairs, from each
repository's `main` tarball; the smallest src file of each, cut to its
first three entries) through the GitHub contents API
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
| dict-kpv-rus/src/CC_kpvrus.xml | src/CC_kpvrus.xml | the first 3 of 5 entries |
| dict-rus-kpv/src/N_Prop_ruskpv.xml | src/N_Prop_ruskpv.xml | whole file (2 entries) |
| dict-kpv-koi/src/Num_kpvkoi.xml | src/Num_kpvkoi.xml | whole file (1 entries) |
| dict-kpv-udm/src/CS_kpvudm.xml | src/CS_kpvudm.xml | whole file (1 entries) |
| dict-udm-fin/src/A_mwe_udmfin.xml | src/A_mwe_udmfin.xml | whole file (1 entries) |
| dict-fin-udm/src/Suf_finudm.xml | src/Suf_finudm.xml | the first 3 of 9 entries |
| dict-est-udm/src/N_Prop_estudm.xml | src/N_Prop_estudm.xml | whole file (1 entries) |
| dict-hun-udm/src/Num_hunudm.xml | src/Num_hunudm.xml | whole file (1 entries) |
| dict-udm-hun/src/Num_udmhun.xml | src/Num_udmhun.xml | whole file (1 entries) |
| dict-myv-deu/src/CS_myv2deu.xml | src/CS_myv2deu.xml | whole file (3 entries) |
| dict-deu-myv/src/CS_deumyv.xml | src/CS_deumyv.xml | the first 3 of 4 entries |
| dict-eng-myv/src/CC_engmyv.xml | src/CC_engmyv.xml | the first 3 of 6 entries |
| dict-est-myv/src/Pr_estmyv.xml | src/Pr_estmyv.xml | whole file (1 entries) |
| dict-mdf-rus/src/Descr_mdfrus.xml | src/Descr_mdfrus.xml | whole file (1 entries) |
| dict-rus-mdf/src/Pr_rusmdf.xml | src/Pr_rusmdf.xml | the first 3 of 34 entries |
| dict-rus-myv/src/Det_rusmyv.xml | src/Det_rusmyv.xml | whole file (1 entries) |
| dict-mdf-eng/src/Det_mdf2eng.xml | src/Det_mdf2eng.xml | the first 3 of 16 entries |
| dict-mdf-myv/src/CC_mdfmyv.xml | src/CC_mdfmyv.xml | whole file (2 entries) |
| dict-myv-mdf/src/Descr_myvmdf.xml | src/Descr_myvmdf.xml | whole file (1 entries) |
| dict-mhr-rus/src/N_mwe_mhrrus.xml | src/N_mwe_mhrrus.xml | the first 3 of 10 entries |
| dict-mrj-rus/src/A_mrjrus.xml | src/A_mrjrus.xml | whole file (1 entries) |
| dict-mhr-mrj/src/N_Prop_mhrmrj.xml | src/N_Prop_mhrmrj.xml | whole file (2 entries) |
| dict-mrj-mhr/src/N_Prop_mrjmhr.xml | src/N_Prop_mrjmhr.xml | whole file (2 entries) |
| dict-sme-nob/src/N_Prop_Pl_smenob.xml | src/N_Prop_Pl_smenob.xml | whole file (2 entries) |
| dict-nob-sme/src/Num_static_nobsme.xml | src/Num_static_nobsme.xml | whole file (2 entries) |
| dict-fin-sme/src/Cmp_finsme.xml | src/Cmp_finsme.xml | the first 3 of 5 entries |
| dict-fin-smn/src/mwe_Interj_finsmn.xml | src/mwe_Interj_finsmn.xml | whole file (1 entries) |
| dict-sma-fin/src/prop_smafin.xml | src/prop_smafin.xml | the first 3 of 4 entries |
| dict-sma-mul/src/cc_smamul.xml | src/cc_smamul.xml | the first 3 of 8 entries |
| dict-sma-sme/src/all_smasme.xml | src/all_smasme.xml | the first 3 of 4213 entries |
| dict-sma-swe/src/propPl_smaswe.xml | src/propPl_smaswe.xml | the first 3 of 27 entries |
| dict-sme-eng/src/X_smeeng.xml | src/X_smeeng.xml | the first 3 of 7959 entries |
| dict-sme-fin/src/pronRefl_smefin.xml | src/pronRefl_smefin.xml | whole file (2 entries) |
| dict-sme-sma/src/all_smesma.xml | src/all_smesma.xml | the first 3 of 4960 entries |
| dict-sme-smj/src/all_smesmj.xml | src/all_smesmj.xml | the first 3 of 10451 entries |
| dict-sme-smn/src/all_smesmn.xml | src/all_smesmn.xml | the first 3 of 9344 entries |
| dict-smj-sme/src/all_smjsme.xml | src/all_smjsme.xml | the first 3 of 8824 entries |
| dict-smn-fin/src/Clitic_smnfin.xml | src/Clitic_smnfin.xml | whole file (2 entries) |
| dict-smn-sme/src/all_smnsme.xml | src/all_smnsme.xml | the first 3 of 7673 entries |
| dict-sms-mul/src/V_Copula_sms2x.xml | src/V_Copula_sms2x.xml | whole file (1 entries) |
| dict-swe-sma/src/n_swesma.xml | src/n_swesma.xml | whole file (1 entries) |
| dict-nob-sma/src/cc_nobsma.xml | src/cc_nobsma.xml | whole file (3 entries) |
| dict-nob-smj/src/A_nobsmj.xml | src/A_nobsmj.xml | the first 3 of 517 entries |
| dict-nob-sms/src/V_Copula_nobsms.xml | src/V_Copula_nobsms.xml | whole file (2 entries) |
| dict-sjd-sjt/src/gtdict_sjdsjt.xml | src/gtdict_sjdsjt.xml | the first 3 of 84 entries |
| dict-kpv-rus/inc/Other_kpvrus.xml | inc/Other_kpvrus.xml | rejected grain specimen (inc/ of a repository added 2026-12-24): the first entry |
| dict-sme-nob/src/meta.xml | src/meta.xml | rejected grain specimen (the site metadata file): whole file |

Trimming keeps the prolog and root element byte-verbatim and cuts whole
`<e>` elements; nothing inside an entry is edited.

## Delivery grains

Each repository serves: `src/*.xml` (one dictionary file per part of
speech — ACCEPTED, one document each), `inc/*.xml` (dict-rus-vep keeps its
files there; dict-rus-olo one file of incoming entries — ACCEPTED), `dtd/`
(the schema — rejected, not discovered), `docs/` and `.github/` (site and
tooling — not fetched), `README`/`README.md`/`LICENSE` (fetched for the
record, not parsed). In the repositories added 2026-12-24, `inc/` holds
raw incoming exports (some not well-formed, some translationless word
lists) and is REJECTED, and `src/meta.xml` (the dictionary's site
metadata) is REJECTED by name. Inside a file, an `<e>` is one entry; an `<e>` whose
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

Census of 2026-12-24, the src files of the 45 added repositories:
295,234 entries in 290 files for the Permic, Mordvin and Mari pairs,
332,462 entries in 228 files for the Saami pairs (per repository: the
adapter's class note). Each added repository's LICENSE is the CC BY 4.0
legal code, and its README reads "The content is licensed under the
CC-BY-4.0 license."
