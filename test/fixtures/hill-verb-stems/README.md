# hill-verb-stems fixtures

Trimmed real sample of the digital version of Nathan W. Hill's *A Lexicon
of Tibetan Verb Stems as Reported by the Grammatical Tradition* (Munich:
Bayerische Akademie der Wissenschaften, 2010) for the `hill-verb-stems`
adapter tests.

- Retrieved: 2026-12-24
- URL: https://raw.githubusercontent.com/tibetan-nlp/lexicon-of-tibetan-verb-stems/802ef021b2b6d4fd2219e889e5ca5c9482993042/dictionary.xml
  (github.com/tibetan-nlp/lexicon-of-tibetan-verb-stems; the commit is
  master HEAD and tag v1.0, 2018-02-08; 3,238,603 B, 80,327 lines)
- Licence: the Zenodo record of the same release (10.5281/zenodo.4726991,
  "Lexicon of Tibetan Verb Stems", Nathan W. Hill and Edward Garrett,
  v1.0, 2021-04-29, made in the AHRC project *Lexicography in Motion*)
  gives the licence as "Other (Open)"; the GitHub repository states no
  licence. Taken as open with credit.

## Delivery grains

The repository serves the dictionary at several stages and a set of files
derived from it. Only `dictionary.xml` is fetched:

| File | What it is | Taken? |
|---|---|---|
| `dictionary.xml` | the well-formed XML of the whole lexicon, copulas lags and mchis removed (README) | **taken** |
| `dictionary-original.txt`, `dictionary-step-1.xml` … `-step-3.xml` | the 2010 source text and the intermediate conversion steps | not fetched (earlier states of the same file) |
| `lemmas.txt`, `verbs.txt`, `verbs-final.txt`, `verbs-with-lemmas.txt`, `cg3-lemmas.txt`, `brat-lemmas.txt` | lexicon files derived from `dictionary.xml` by the stylesheets: Tibetan script made by a Wylie converter, √n-numbered lemmas, tagger rules | not fetched (derived) |
| `*.xsl`, `DictionarySearchStandalone.jar`, `corrections.txt`, `ERRORS-verbs.txt` | the conversion machinery and its logs | not fetched |

## The trim (byte-verbatim lines, upstream order)

Upstream lines 1–300 (the XML head and the first letter div's first
eight entries: kum, ker, krang — an auxiliary with a Function and no
Meaning — klan, klas, klub₁, klub₂, klog with a footnote and KY_T-style
subscripts), 3264–3361 (skyel twice, no homograph number), 4489–4493 (the
first div's close and the next div's head), 28632–28687 (snyom(s), the
headword printed with an optional letter), 38724–38802 (the loose
'dring — its elements stand in the div without an `<entry>` wrapper —
the div's close, and 'drid, one of the 71 entries standing directly
under `<dictionary>`), 80322–80327 (the end of file). Well-formed; 13
entries.

## Whole-file census (2026-12-24)

1,909 `<entry>` elements (1,838 in the 30 letter divs, 71 under the root)
plus the one loose entry = 1,910 entries; 430 headwords carry a homograph
number in `<sub>`; 19 headwords repeat without one; 1,832 entries have a
Meaning, 78 do not (auxiliaries, cross-reference heads). The README gives
no count of its own; the 1,888 lines of the derived `lemmas.txt` are a
different grain (one per lemma after the stylesheet's merges and √x
auxiliary lemmas).

Expected first sync: 1,910 entries.
