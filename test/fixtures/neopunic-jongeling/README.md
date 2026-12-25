# neopunic-jongeling fixtures

Retrieved 2026-12-25 from K. Jongeling's site, base
`https://www.punic.co.uk/phoenician/neopunic-inscr/`. The fixture tree
`tree/` mirrors the adapter's workdir: `texts/<page>/<page>.html`,
`bib/<page>/<page>bib.html`, `comment/<name>/<name>.html` (each fetched
file in its own directory), and `other/` for the rejected grains'
specimens.

Licence: none stated. The home page (`/index.html`), the Neo-Punic index
(`neopunic-inscr/puninscr.html`) and the country pages carry no licence,
terms or copyright line; `/robots.txt` answers 404 (no robots file). The
home page says: "the Neo-Punic texts, offered here without discussion, are
mainly those that were discussed and translated, as far as possible, in my
*Handbook of Neo-Punic Inscriptions*, Tübingen 2008". Ancient text in its
editor's transcription: taken and credited (attribution).

Upstream advertises no total. The index names thirteen country pages; the
text() calls on them, counted 2026-12-25: Tunisia 294, Algeria 157,
Libya 111, Malta 28, Morocco 15, Sardinia 12, Italy 6, Spain 6, Sicily 3,
Egypt 1, Greece 1, Pantelleria 1, Wales 1 = 636. A dry parse of all
thirteen pages: 593 documents (1,741 passages) + 43 skipped by rule
(11 twins of held IRT editions, 10 edition pointers, 22 with no text read).

## Delivery grains

| upstream path (under `neopunic-inscr/`) | what | adapter |
|---|---|---|
| `nptxts/<page>.html` (13) | the texts: `place()` site headings, one `text()` per inscription, `puntxt`/`lattxt`/`grktxt`/`libtxt`/`info`, `plaat` (drawing link), `comment` (commentary link) | TAKEN — a document per text() |
| `nptxts/<page>bib.html` (13) | the bibliography per siglum (`place()` + `litt()`) | TAKEN — joined (bibliography, sigla) |
| `comment/<name>.html` (2: KefBeziounN2, HoltN1) | Jongeling's commentary on a text | TAKEN — joined (commentary) |
| `nptxts/<page>pic.html` | where published photographs and drawings are | REJECTED — specimen `other/maltapic.html` |
| `nptxts/<page>pl.html` | the site list (the place headings again) | REJECTED — specimen `other/maltapl.html` |
| `nptxts/concordances/concord.html` | a concordance stub (fourteen CIS rows) | REJECTED — specimen `other/concord.html` |
| `coins/coinsframes.html` and below | Punic and Neo-Punic coin legends after Manfredi's repertory | REJECTED — specimen `other/coinsframes.html` |
| `line-drawings/<name>.GIF` | Jongeling's line drawings (images) | REJECTED — the URL rides as metadata `drawing`; specimen `other/MaltaN4.GIF` |
| `nptxts/<page>pt.html`, `nptxts/<page>frames.html`, `nptxts/*.js` | the frameset, the navigation bar, the page scripts | NOT FETCHED (the adapter reads the calls, never runs them) |
| `transrom.ttf`, `nptxts/biblio.html` | the transcription font; the bibliography key | NOT FETCHED |

## The files

Whole pages: `texts/malta/malta.html`, `bib/malta/maltabib.html`,
`texts/wales/wales.html`, `bib/wales/walesbib.html`, both commentary
pages and the five specimens.

Trimmed pages keep the head and tail verbatim and whole call blocks
(a `place()` or `text()` line and the calls under it), bytes unchanged:

- `texts/libya/libya.html` — El-Amruni N 1; Gasr Doga N 1 (block A/B);
  Bu Khemmàsc N 1 (an entity in the site name); Lepcis Magna N 1 (cites
  IRT 349, whose held edition is Latin only), N 4 and N 5 (bilinguals,
  twins of IRT 655 and 654), N 15 (`<em>` lacuna notes), N 17a and N 17b
  (one bibliography key, twins of IRT 321–322), N 66, N 67 (`info`).
- `bib/libya/libyabib.html` — the same texts' entries.
- `texts/alger/alger.html` — Ain el-Kebch N 1 (Punic + Libyan with
  `&Ccedil;`), Constantine N 26 (only the Libyan line read), Constantine G 1
  (Punic in Greek letters), Guelaat bou Sba N 1 (no bibliography entry),
  Henchir Bou Atfan N 1 (bibliography under "Hr."), Kef Bezioun N 2
  (commentary).
- `bib/alger/algerbib.html` — Constantine N 26, Hr. Bou Atfan N 1,
  Kef Bezioun N 2.
- `texts/tunisia/tunisia.html` — Bekalta N 1, Bordj Bou Chateur N 1 (dots
  only), Bordj Helal N 1, Carthage N 1 (a note only), Carthage N 4,
  Hr. Maktar N 1 ("CRES." in Times), Hr. Maktar N 40, Teboursouk N 2 (the
  page's one non-UTF-8 byte, 0x80, IBM437 Ç), Tunisa OU N 12 (upstream's
  typo; bibliography under "Tunisia OU N 12").
- `bib/tunisia/tunisiabib.html` — the same texts' entries (Hr. Maktar N 40
  carries the byte 0xF8, IBM437 °).
