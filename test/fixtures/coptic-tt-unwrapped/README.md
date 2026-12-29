# coptic-tt-unwrapped — one Coptic SCRIPTORIUM TT stretch outside any verse

Retrieved 2026-12-28, trimmed from the local canonical tree of the
`coptic-scriptorium` source at its pinned release tag v6.3.1
(github.com/CopticScriptorium/corpora, `life-longinus-lucius/
life.longinus.lucius_TT/life.longinus.lucius.02.tt`, 16,261 lines). Licence
as the file's own meta header states it: CC BY-NC-SA 4.0.

Kept apart from `test/fixtures/coptic-scriptorium/` so the adapter's
discovery over that tree, and its counts, stay as they are; the parser test
reads this file directly.

## The shape

In chapter 15 of part 2, between `<verse_n verse_n="8">` (closing at
upstream line 13206) and `<verse_n verse_n="9">` (line 13581), upstream
wraps 25 tokens (u1733–u1757, a new sentence beginning ⲁϥϫⲓ) in a
`<translation translation="...">` span with no `verse_n` around it — the
only such stretch in the file (51 translations, 50 verses). The parser
quarantined the whole document on it ("token outside any verse/translation
unit").

## The cut (upstream line numbers, every line byte-identical)

```
sed -n -e '1p' -e '11485,11486p' -e '13043p' -e '13089,13119p' \
       -e '13205,13207p' -e '13209,13230p' -e '13580,13591p' -e '16256,16261p' \
       life.longinus.lucius.02.tt
```

line 1 the meta header; 11485–11486 the `p_n`/`chapter_n` 15 openers;
13043 the open `lb_n` verse 8 sits in; 13089–13119 verse 8's opening and
its first bound group; 13205–13207 its close; 13209–13230 the unwrapped
translation's opening, `lb_n` 13 and its first bound group; 13580 its
close; 13581–13591 verse 9's opening and first bound group; 16256–16261
the file's closing tags.
