# skvr fixtures

Retrieved 2026-12-23 from the Finnish Literature Society's repository
github.com/sks190/SKVR, branch main at commit
`2cfd7db101e79eb1446d0d2dbb108af1e8b2a18a` (2024-12-13), raw URLs of the form

    https://raw.githubusercontent.com/sks190/SKVR/2cfd7db101e79eb1446d0d2dbb108af1e8b2a18a/<file>

Licence, the README verbatim: "The SKVR data is free to use, provided that
the Finnish Literature Society SKS is mentioned as the original author.
Formally, the poems are distributed under the Creative Commons Attribution
4.0 International license (https://creativecommons.org/licenses/by/4.0/)."
The README adds: "Significant part of the data was recorded from speakers of
the highly endangered languages of Karelian, Ludic, Ingrian (Izhorian) and
Votic. Members of these contemporary language communities may view some uses
of their traditions as inappropriate or as instances of cultural
appropriation."

## The trims

Each XML file here keeps its upstream prolog (XML declaration, DOCTYPE, the
`<KOKONAISUUS>` open tag), the named `<ITEM>` blocks byte-verbatim in file
order, and the closing tag:

| file | items | why |
|---|---|---|
| sup_skvr_01_1.xml | skvr01100030 | Viena (Jyskyjärvi, krl): the Sampo song with printed line numbers, six linked notes, a prose line and an editorial remark |
| | skvr01100080 | Kiimaisjärvi, an Aunus parish in the Viena volume — the Karelian-proper parish override |
| sup_skvr_02.xml | skvr02100010 | Tulemajärvi (Aunus, olo) |
| | skvr02100310 | Repola (krl by the parish override) |
| | skvr02103390 | II 339, a cross-reference entry with an empty `<TEXT/>` and y="9999" — the skipped-by-rule specimen |
| sup_skvr_03_1.xml | skvr03100080 | Narvusi, West Ingria (urj-fin, declared coarse), a wedding song with a heading |
| sup_skvr_14.xml | skvr14100010 | Myrskylä, Uusimaa (fi): a linked note, a minor type link |
| | skvr14100170 | Sippola: heading, prose line, two types in two classes |
| skvr_14.xml | skvr14100010 | the rejected grain: the same item in the skvr7 rendering |

`places.csv` and `collectors.csv` are whole (CRLF line ends, tab-separated).
`viitteet_180221.txt` keeps the 9 lines (of 138,072) whose poem id is one of
the items above, byte-verbatim; `themetree.json` is the type tree pruned to
the 8 linked types and their ancestors, every field of each kept node, re-
serialized with two-space indentation.

## Upstream's delivery grains

| grain | adapter |
|---|---|
| `sup_skvr_<volume>.xml` — 35 files, one per printed volume (skvr9A markup: `<VNSUP>` line numbers, `<REFNR target>` note calls linked to `<REFTXT xml:id>`) | TAKEN — one document per `<ITEM>` |
| an `<ITEM>` whose `<TEXT>` holds no letter (the edition's cross-reference entries) | REJECTED by rule, counted in discovery_skips — specimen skvr02103390 |
| `skvr_<volume>.xml` — 35 files, the same volumes in the skvr7.dtd markup (same item ids, same lines; the line numbers inline, the note calls unlinked) | REJECTED by rule, counted per file in discovery_skips — specimen skvr_14.xml |
| `places.csv`, `collectors.csv` | READ — the item's p and k keys joined |
| `viitteet_180221.txt`, `themetree.json` | READ — song types and their top classes |
| `tyyppiluettelo.xml`, `tyyppiluettelo.txt`, `tyyppiluettelo_uusiversio_Jukka_240205.xml` | not read — the original type list, whose volume references "are not updated" (README) |
| `hakemistoviitteet.csv` (empty), `skvr7.dtd`, `README.md` | not read |

The site www.skvr.fi serves the same corpus as a search interface; it is not
crawled. Kielipankki also serves SKVR in Korp (PUB); not used.

## Reconciliation

Upstream advertises "89 247 texts recorded in 1564–1939" (README). In the four
volumes inspected whole at fixture time: I1 1,103 items (0 textless), II
1,603 (6 textless cross-references), III1 1,267 (0), XIV 2,861 (0); in XIV the
skvr7 and skvr9A renderings agree item for item (2,861 ids, identical line
counts). The whole-tree count is reconciled at the first real sync: parsed +
textless skipped should equal 89,247.
