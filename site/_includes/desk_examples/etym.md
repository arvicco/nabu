### For the comparativist

The reconstruction shelf walks attested words to their proto-forms and
cognates, with corpus attestation counts at every step:

```
$ bin/nabu etym богъ --lang chu
богъ [chu] → *bogъ [sla-pro] — gloss: god
← *bʰeh₂g- [ine-pro] — gloss: to divide, distribute, allot
  reflexes: [grc] ἔφᾰγον, [sa] भक्ष (bhakṣá), …
```

Pure-ASCII input works for reconstructed forms (`etym bhewgh`). The
`cognates` command then crosses this crosswalk with the alignment hub:
verses where the witnesses use reflexes of the same root, found without any
surface resemblance —

```
$ bin/nabu cognates "LUKE 14.34" --langs got,chu
LUKE 14.34  *sḗh₂l [ine-pro · attribution]
    chu  соль — attested as солъ
    got  salt
```

The whole Gothic × OCS New Testament yields roughly 300 such verses across
30 roots in under a second (*hlaifs* ~ хлѣбъ, *malan* ~ млѣти, *menoþs* ~
мѣсѧць), and each hit is labelled with the dictionary shelf on which the
two languages meet — a Proto-Germanic meet for a Slavic word reads as a
likely borrowing, not common descent.
