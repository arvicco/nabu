### For the hittitologist

TLHdig (Hethitologie-Portal Mainz) brings >98% of the published Hittite
tablet fragments: 23,486 manuscripts in 663 CTH compositions, each line
carrying transliteration, Unicode cuneiform, and upstream's candidate
morphological analyses — served at an honest silver tier (only
upstream-disambiguated analyses mint searchable lemmas; the rest ride as
annotations). The UD HitTB treebank adds 1,309 gold-lemmatized words from
Hoffner & Melchert's grammar; a Zenodo corpus of glossed Hittite texts
with German translations rides beside it, and the Annotated Corpus of
Luwian Texts (held research-private, never redistributed) brings the
Hieroglyphic Luwian inscriptions of Iron Age Anatolia, each clause with
full morphology and a sign-by-sign transliteration. The Anatolian reflex
columns of the comparative shelf light against the corpus:

```
$ bin/nabu search --lemma ḫūmant --lang hit     # "all/every" across the corpus
urn:nabu:tlhdig:101:tlh:kub.21.9:7 [hit] [silver]  ḫumant → ḫu-u-ma-an-da
  e-e]p-ta KUR.KUR°ḪI.A°-ia-ši ḫu-u-ma-an-da za-aḫ-ḫ[e-er]
…

$ bin/nabu etym water                           # the textbook heteroclite, now corpus-attested
  ← *wódr̥ [ine-pro] — Wiktionary — Proto-Indo-European …
  [hit] 𒉿𒀀𒋻 (wātar) — silver 704 passages
```

Both runs are pasted live (19 July 2026, trimmed lines marked).
