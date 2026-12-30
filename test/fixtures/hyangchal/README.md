# The hyangchal posture's fixture

`T49n2039-xu.xml` is a trim of the CBETA file of the Samguk yusa 三國遺事
(Taishō vol. 49 no. 2039), copied from the held CBETA tree at xml-p5
commit `dbdea41071e1e260ad84b72faefd4587333cf76d` ("CBETA 2026.R2";
upstream path `T/T49/T49n2039.xml`, 908 KB, sha256
`0decc6bd245541c437ad1ca7651a095478ade2d3ad8b6d3166013c08e95a90f4`),
2026-12-30. CBETA's Category A licence (CC BY-NC-SA 4.0) and the file's
own header grant ride the kept teiHeader unchanged; see
`test/fixtures/cbeta/README.md`.

It lives outside `test/fixtures/cbeta/` on purpose: the CBETA adapter's
tests discover every file under that tree, and this one is parsed under
the REAL document urn (`urn:nabu:cbeta:T49n2039`) to reach the song
table of `Nabu::Adapters::Hyangchal`. The `-xu` stem keeps it apart from
the corpus file all the same (the SARIT rule).

## What it keeps

Two sections of juan 2, each holding one hyangga written in hyangchal:

| section | lines | song | why |
|---|---|---|---|
| 處容郎　望海寺 | 0976b25–0976c29 | 處容歌, lines 0976c09–0976c12 | a song on whole print lines, an apparatus entry inside it (0976c10) |
| 武王 | 0979b17–0979c16 | 薯童謠, lines 0979b23–0979b24 | the one song that begins mid-line: 0979b23 opens with the narrative's 誘群童而唱之云。 |

## Recipe

Nokogiri subtree removal over the held file: every `cb:div` other than
the two sections (and their ancestors) removed; the text containers
(`p`, `lg`, `table`, `byline`) and line marks outside them removed;
`cb:juan` and `milestone` kept for juan 2 only; in `<back>`, only the
`app` entries and notes whose anchors survive. Whitespace-only gaps remain
where siblings were dropped (the house trim).
