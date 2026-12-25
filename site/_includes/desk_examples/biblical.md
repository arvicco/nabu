### For the biblical scholar

*One text across every witness language.*

The New Testament is held in its critical and Byzantine editions, in the
Greek manuscripts transcribed one by one, and in the early versions —
Latin, Gothic, Classical Armenian, the Old Church Slavonic codices, Old
English, Sahidic and Bohairic Coptic, Syriac — down to the medieval
Castilian Bibles and English, and one command renders any verse across
every witness that attests it, each row carrying its license label (a
fuller run opens the [Home]({{ '/' | relative_url }}) page):

```
$ bin/nabu align "MARK 2.3"
MARK 2.3 — New Testament (parallel witnesses)
  30 of 375 witnesses attest this ref
…
```

(live run of 24 December 2026; the witnesses that lack the verse — papyri
and manuscripts that do not contain Mark, the manuscripts of Ephesians — are
named on the line after the count).

The Old Testament axis grew its Hebrew legs on 18 July 2026: `align
"GEN 1.1"` now renders the Masoretic text (byte-verbatim Leningrad Codex,
twice — OSHB and the ETCBC's BHSA) beside the Septuagint, the Vulgate,
the English, and Targum Onkelos's Aramaic — six witnesses per verse, seven
since the Peshitta joined as the Syriac leg — with
the Greek/Hebrew Psalm numbering divergence mapped rather than hidden:
`align "PSA 22.1"` shows the Hebrew witnesses' 23.1, labelled as such.
Dictionary lookups close the loop — the LSJ entry for μῆνις resolves its
citations to live passages in the catalog (see
[Tools]({{ '/tools/' | relative_url }})).
