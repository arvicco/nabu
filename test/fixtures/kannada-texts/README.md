# kannada-texts fixtures (P118-3)

Real upstream samples from the Kannada Digital Texts Project,
<https://github.com/aso2101/kannada_texts>, retrieved **2026-10-11** at
`main` HEAD `dff1190846306ac5852f0b25422854d2ee87051a`. Every file carries
its in-file grant, verbatim: "Kannada Digital Texts Project. Distributed
under a Creative Commons Attribution-ShareAlike 4.0 license." (the repo
README's default reads "Unless specified otherwise, the data provided in
this repository is made available under a CC-BY 4.0 license.").

Two more files were cut on **2026-12-12** at `main` HEAD
`e73f079d0a502c2949747dad453d6df0cbcdc1d4`, after upstream grew from 16 to
20 TEI files. Neither states a licence of its own: Gai's availability
reads "Placeholder: the source is a scanned book (…); rights to be
clarified before distribution.", the Chandōmbudhi has no `<availability>`
at all — the README's CC BY 4.0 default governs them.

Upstream's delivery grains (unchanged): the TEI file under `tei/` is the
document; `raw/` (OCR inputs), `txt/` (generated) and `scripts/` are never
fetched. Gai's file is a TEI `group` of one inner `text` per inscription
(109), each a citation component, not a document.

Six files, each a TRIM of the upstream file named in `manifest.yml`, laid
out under `tei/<author>/` exactly as upstream (discovery globs
`tei/**/*.xml`). Trimmed files carry suffixed stems so fixture urns never
collide with the real corpus urns.

| file | exercises |
|---|---|
| `tei/Pampa/pampa-ādipurāṇaṁ-a1.xml` | `lg/@met` meters, `div/@n` + `lg/@n` citations, a prose `p` with `lb break="no"`, page breaks, the āśvāsa and closing `trailer`s; siglum `Ādi` → the README's date 941 |
| `tei/Janna/janna-anantanāthapurāṇaṁ-a1.xml` | bottom-of-page `note`s (dropped), the `label type="metrical"` meter on an unmetered stanza (tripadi) and the "va." prose label |
| `tei/Honnamma/honnamma-hadibadeyadharma-iso-s1-9.xml` | the upstream `<text xml:lang="san-Latn">` on a Kannada work (the HaDha repair), a cited Sanskrit `lg` inside `cit/quote`, the commented-out sourceDesc |
| `tei/Nāgavarma II/nāgavarma-karṇāṭakabhāṣābhūṣaṇam-s1-4.xml` | a Sanskrit-language document (sūtra `ab` + commentary `p`) with kan-Latn example `list`s; siglum `KaBhāBhū` → "ca. 1042" |
| `tei/Gai/gai-inscriptions-n1-67.xml` | the `text/group/group/text` shape (inscriptions 1 and 3 of the 8th-century group, 67 of the 9th), the placeholder availability (README fallback), the per-inscription `head` (reference, number, date, place), `choice orig/reg`, `unclear`, `add`; siglum `Gai` → corrected OCR, the title's 8th–10th centuries |
| `tei/Nāgavarma I/nāgavarma-chandōmbudhi-a1.xml` | no `<availability>` at all (README fallback); siglum `Chandō` → machine OCR, "ca. 995"; verses with `supplied`, the closing trailers |

## Recipe

Clone the repo; for each file keep the listed 1-based line ranges of the
upstream file verbatim, in order (ranges in each manifest entry's `trim`),
and check the result is well-formed XML. The ranges cut at element
boundaries, so no tag is synthesized.
