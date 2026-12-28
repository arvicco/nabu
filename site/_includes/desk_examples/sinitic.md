### For the sinologist

*Live run of 3 September 2026.*

Classical Chinese writes without word boundaries, which defeats ordinary
full-text engines; since September 2026 the library maintains a dedicated
character-pair index over the Sinitic, Korean and Japanese shelves, so a
Han query is exact, fast, and never depends on guessed segmentation. The
six dragons of the *Yijing*'s first hexagram, across three corpora in one
query:

```
$ bin/nabu search 六龍 --limit 3
urn:nabu:classical-modern:汉书:志:礼乐志:298 [lzh]
  吾知所乐，独乐⟪六龙⟫，⟪六龙⟫之调，使我心若。
urn:nabu:cbeta:X37n0675:0802a05 [lzh]
  槃如晝夕窹，遠離夢想也。倒正如⟪六龍⟫舞，以⟪六龍⟫
urn:nabu:cbeta:X86n1600:0170a04 [lzh]
  乘⟪六龍⟫以御天。知時之乘⟪六龍⟫，則知一句之具三
3 hits (snippet shows the text as stored; matching is fold-aware)
```

— the *Book of Han*'s music treatise (in simplified-character
transmission, found by the same fold-aware query) beside two Buddhist
commentaries quoting the *Yijing* line 乘六龍以御天, "riding the six
dragons to drive across the sky." The character itself then goes on the
desk — one card from modern readings back to Old Chinese:

```
$ bin/nabu char 龍
龍  U+9F8D  ·  16 strokes  ·  radical 212 龍 dragon
…
readings (ja, KANJIDIC2):
  on: リュウ、リョウ、ロウ
  kun: たつ、いせ
…
readings (sinoxenic, Unihan):
  Mandarin: lóng
  Korean (hangul): 룡:0E 용:0
  Vietnamese: long
…
Old Chinese (Baxter-Sagart):
  [baxter-sagart-oc] dragon
    OC: *[mə]-roŋ
    MC: ljowng (l- + -jowng A)
    pinyin: lóng
…
```
