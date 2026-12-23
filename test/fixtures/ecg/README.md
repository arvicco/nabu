# ecg fixture

REAL samples of the Epigraphic Corpus of Georgia (Ilia State University,
Institute of Linguistic Studies; https://epigraphy.iliauni.edu.ge/),
retrieved 2026-12-23. Licence, as stated inside every record's
`<availability><licence target="http://creativecommons.org/licenses/by-nc-sa/3.0/">`:
"დოკუმენტი ვრცელდება Creative Commons Attribution-NonCommercial-ShareAlike
3.0 ლიცენზიით." ("The document is distributed under the Creative Commons
Attribution-NonCommercial-ShareAlike 3.0 licence.") — redistributable with
credit, non-commercially.

The site is a set of static pages. `robots.txt` is not served: the request
answers the home page (HTML, 200), as every unknown path does.

## Delivery grains

- `browse.html` — the inscription list: one `<article class="inscription-item"
  data-id="ECGnnn" data-title data-date data-location>` per listed
  inscription, the language in the item meta, a link to
  `inscriptions/ECGnnn.html`, and the advertised total in `<span id="count">`
  (510 on 2026-12-23). A census, never a document; held whole as the
  adapter's crawl universe. Pinned here CUT to six of its 510 articles
  (ECG002, the two ECG01 listings, ECG0100, ECG400, ECG902) — the page head,
  the toolbar, the closing script and the advertised count are as served.
- `xml/ECGnnn.xml` — the EpiDoc TEI record of one inscription: TAKEN, one
  document each. Pinned whole under `canonical/xml/`:
  - `ECG002.xml` — Greek, the Tsilkani tomb (IV–V c.), lemmatized, Georgian
    and English translations;
  - `ECG400.xml` — Georgian in asomtavruli (`ana="mtavruli"`), Akaro
    mountain, Dagestan (X–XI c., `notBefore-custom`/`notAfter-custom`);
  - `ECG902.xml` — Georgian, the Khtsisi building inscription of 1002
    (an `origDate` with no attributes; `rs type="script"` names the
    script), abbreviations expanded inline;
  - `ECG0100.xml` — Georgian, the Karzameti inscription (XVI c.). The list
    names it ECG0100 and its record's own `idno` says ECG0100, but the
    server holds the file as `xml/ECG100.xml` (`xml/ECG0100.xml` answers
    the home page). The adapter keeps the list's id and asks for the
    three-digit spelling when the list's spelling is not served; the
    fixture is the bytes of `xml/ECG100.xml`, filed under the list id.
- REJECTED: `inscriptions/ECGnnn.html` — the record's display page (the
  header rendered as HTML and the edition div only). The XML is the whole
  record, so the page is never fetched. Specimen:
  `rejected/inscriptions-ECG002.html`.
- REJECTED: a listed id whose XML is not served — the request answers the
  home page (HTML, 200, 23,871 bytes). The two ECG01 listings (Aramaic
  inscriptions from Dedoplis Gora and Armazi) have no record under any
  spelling tried (ECG01, ECG001); the crawl ledgers such an id `no-record`
  and discovery counts it skipped by rule. Specimen:
  `rejected/xml-ECG01-home-page.html` (the answer to `xml/ECG01.xml`);
  the adapter test builds that ledger state in a scratch copy.

## Refresh

GET `https://epigraphy.iliauni.edu.ge/browse.html` and cut it to the six
articles named above (everything between the list's first `<article` and
its last `</article>` replaced by those articles, in page order). GET
`xml/ECG002.xml`, `xml/ECG400.xml`, `xml/ECG902.xml` and `xml/ECG100.xml`
(saved as `ECG0100.xml`) whole; GET `xml/ECG01.xml` and
`inscriptions/ECG002.html` whole into `rejected/`.

The home-page specimen's embedded map access token (upstream's own, in its page script) is replaced by a placeholder; nothing else in the file is altered.
