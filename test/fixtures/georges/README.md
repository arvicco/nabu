# georges fixture

Trimmed REAL excerpt of the Poliorcetes JSON edition of Karl Ernst
Georges, *Ausführliches lateinisch-deutsches Handwörterbuch* (8th ed.,
Hannover 1913). Retrieved 2026-12-13 from
https://github.com/Poliorcetes/Georges-Lateinisch-Deutsch (default
branch main, head `12133d2db3984d951fa40942a836130cb64469fe`, pushed
2026-05-05):

- `georges_teil1.json` — 17,251,501 bytes, 13,707 entries, sha256
  `81cae8e3db6e033e196bf8d120b88c98b1d47a279f5b2e0b26dd11b5666159ba`
- `georges_teil2.json` — 16,274,404 bytes, 13,707 entries, sha256
  `2ea10ab73b0574b6992d2e87ab95c7ce670a6d22940e53e8d3818ce8a8735a2a`
- `georges_teil3.json` — 15,379,586 bytes, 13,707 entries, sha256
  `2ca9bdcce14df48aa888aab74d3721bd760191092c72b4aae65ff18bf1fbea24`
- `georges_teil4.json` — 14,892,704 bytes, 13,710 entries, sha256
  `ec2c777357ca5796d664554523d27ffd9b12392019ed73c02ec305341a093de2`
- `index.html` — 14,034 bytes, sha256
  `06e49dd21e2bd4e98d32ef609a67e98ec2855d1fa5dbc7ac59ad0b7836295189`
  (kept WHOLE here)

Licence: the repo has no LICENSE file; the viewer page states
"8. Auflage · Hannover 1913 · gemeinfrei" and "Gemeinfrei / Public
Domain". The text is Zeno.org's (its virtus article reads word for word
the same), and Zeno.org's article pages state "Lizenz: Gemeinfrei".

## Delivery grains

- `georges_teil1.json` … `georges_teil4.json` — each ONE line, an
  envelope object `{"teil": n, "teile": 4, "eintraege": [...]}` whose
  last member is the entry array; each entry carries `id`, `lemma`,
  `lemma_sauber`, `sortierschluessel`, `kurzdefinition`, `volltext`,
  `html`. **ACCEPTED** — one dictionary document per part, the entry
  the grain.
- `index.html` — the static viewer page that loads the four parts in
  the browser. **REJECTED** by rule (apparatus, no entries); pinned
  here whole as the specimen, counted in `discovery_skips`.
- `README.md` — a two-line title, not data.

Reconciliation: 54,831 entries accepted + 1 file skipped by rule.
Upstream states no total (the viewer counts what it loads); the printed
Georges is usually given as about 54,000 headwords.

## Cut

Byte-verbatim elements in upstream order, re-joined with `", "` inside
each part's real envelope head (`{"teil": n, "teile": 4, "eintraege": [`)
and its real trailer (`]}`):

- `georges_teil1.json`: array positions 0, 1, 1780, 2693, 8994 —
  georges_000001 `A [1]` and georges_000002 `a [2]` (a homograph pair,
  the `[n]` key), georges_001785 `Aglaïe` (its Greek etymon carries
  U+1FD3, non-NFC upstream), georges_002702 `amor`, georges_008993
  `cervicosus` (two `<p>` paragraphs).
- `georges_teil4.json`: array positions 2746 and 13166 —
  georges_043866 `rhoites` and georges_054289 `virtus`.

## Refresh

Re-fetch the parts from the head named above (or the new head), walk
each `eintraege` array and re-select the same ids (check the lemmas
match); copy `index.html` whole.
