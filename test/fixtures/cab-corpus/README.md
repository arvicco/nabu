# cab-corpus fixture

Trimmed REAL copy of the Corpus Avesticum Berolinense's Linguistic Corpus
(the Avestan texts "without repetitions … mainly intended for lexical or
linguistic research"),
https://cab.geschkult.fu-berlin.de/exist/apps/cab/modules/get_corpus_xml.xql
— the endpoint behind "Save the Corpus as: XML" on
https://cab.geschkult.fu-berlin.de/exist/apps/cab/pages/tools/static_linguistic_corpus.html —
retrieved 2026-12-21 (200, application/xml, 2,480,893 bytes, no
Last-Modified). Licence: the site-wide CC BY-NC-SA 4.0 notice (Alberto
Cantera), so the fixture is redistributable with credit.

## Delivery grains

- The corpus as ONE TEI file: ten `<text>` elements (six named —
  Nērangetsān, Herbedestan, HN, VaethaNask, Aog, FO — and four bare: the
  long liturgy, the Yašts/Niyāyišns/Gāhs/Āfrīnagāns, one div "Blocks" of
  formulae, the Paragnā), 4,823 stanza `<div>`s, 17,178 `<ab>` elements
  (the census page says 17,177 blocks; one more by XPath). TAKEN — the
  adapter groups the stanzas into books by the head of their ids.
- The same corpus as JSON (`get_corpus_json.xql`) and plain text
  (`get_corpus_plain.xql`): other serializations of the one grain, not
  taken (nothing to pin: they carry no block the XML lacks).
- The liturgical corpus (`get_lit_corpus_*.xql`): answered 404 at the desk
  census of 2026-12-10 — not served.

## Cut

The header verbatim; texts 3–5 (HN, VaethaNask, Aog) dropped whole; in the
others these stanza divs byte-verbatim (line slices), every other div
dropped: N1.1, N1.2 · the first H0, both H1.1 (the Avestan stanza and its
Pahlavi, the same id twice) · FO1, FO3 (Avestan words in `<w>`), the first
UNLABELED · Y1.3 (formula inserts RatuLetDat2.1–2.3), Y1.4 (the `zōt`
speaker note), Y28.3 (corresp #GY28.1, sameAs the Gāthās' refrains), Y29.1,
VS1.2 (#GV1.1), VrS1.9 (#GVr1.1 #CVrS1.1) · YtMihr2.1 (#GYt10.1), YtWan2.4
(Pazand), NyXwarInd0.2 (#GNy1.1 = …) · the Blocks div cut to MahAcc2,
MahAcc3 and ShnumanGen53a (an empty block — skipped by rule) ·
ParagnaLL12.2.6 (the id HomastP2.6a twice).

## Refresh

GET the endpoint and run the line-slice cut above (keep the listed div ids,
first occurrence unless noted; inside Blocks keep the three named abs).
