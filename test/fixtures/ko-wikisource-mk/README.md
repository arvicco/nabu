# ko-wikisource-mk fixtures

Real upstream samples of the Middle Korean hangul prints on Korean
Wikisource, in the adapter's own fetch envelope (`pages/<slug>.json`: the
work page's title / pageid / ns / revid / timestamp / **wikitext
byte-verbatim**, and for scan-page works `transcluded` — each scan page
the same way — and `absent`, the scan pages a work names that upstream
never created).

- **Upstream:** https://ko.wikisource.org/ — the Yongbi ŏch'ŏn'ga
  envelope via `https://ko.wikisource.org/w/api.php`
  (`action=query&prop=revisions&rvprop=content|ids|timestamp&rvslots=main`,
  retrieved 2026-08-18, pageid 1740, revid **454577**); the others pinned
  2026-12-28 through the article path — the page
  `https://ko.wikisource.org/wiki/<title>` for pageid and revid, then
  `https://ko.wikisource.org/wiki/<title>?action=raw&oldid=<revid>` for
  that revision's wikitext (so their `timestamp` is null).
- **License:** the texts are public domain — the pages carry
  `{{PD-old-100}}` / `{{PD-old}}`; the wiki's transcription layer is
  **"Creative Commons Attribution-Share Alike 4.0"** (api.php
  `meta=siteinfo&siprop=rightsinfo` verbatim, verified 2026-08-18;
  https://creativecommons.org/licenses/by-sa/4.0/deed.ko) →
  `license_class: attribution`, credit Korean Wikisource contributors.

## Delivery grains (census 2026-12-28)

| Grain | Taken? | Specimen |
|---|---|---|
| a work page keyed in full (one page = one volume) | taken — passages per keyed line (Sŏkpo sangjŏl 20–21) or paragraph (Kugŭppang ŏnhae) | `seokbo-sangjeol-20`, `gugeupbang-eonhae-sang`, `-ha` |
| a work page whose `<pages index=… from=… to=…/>` tags transclude keyed scan pages (`페이지:`) | taken — one passage set per scan page | `seokbo-sangjeol-23`, `hunmin-jeongeum-eonhae`, `naehun-seo`, `naehun-1` |
| a leaf the scans lack, keyed on the work page between tags | taken — `<doc>:k<n>` | `naehun-seo` (k1) |
| a scan Index (one volume of the 1632 Tusi ŏnhae) | taken — its keyed scan pages | `tusi-eonhae-1632-01` |
| a scan page without text (ProofreadPage quality 0: covers, blank leaves) | **skipped by rule**, counted | `seokbo-sangjeol-23` pages 4–6; `naehun-seo` page 2 |
| a scan page a tag names that upstream never created | **skipped by rule**, counted | (none in the census; the fetch test pins it) |
| a Tusi volume whose Index holds no keyed page (scans only) | **skipped by rule**, counted | `tusi-eonhae-1632-13` |
| per-poem work pages of the Tusi ŏnhae; table-of-contents root pages (석보상절, 월인석보, 내훈, 두시언해) | not fetched — the curated census reads the volumes, not the navigation | — |

## How the pages mark the print (what the parser keeps)

- **Hanja with readings:** `法{{*|법〮}}` — `{{*}}` redirects to `{{할주}}`,
  the print's small type: the hanja's Tongguk chŏngun reading after it;
  kugyŏl particles after Chinese (`曰{{*|호ᄃᆡ}}`, the Naehun); the whole
  vernacular rendering in the Kugŭppang ŏnhae. A one-syllable reading
  right after a hanja leaves the passage text (the hanja read bare:
  `阿耨多羅三藐三菩提法`) and the keyed form, readings in (`法법〮`), rides
  the `reading` annotation; kugyŏl in the Chinese original and readings
  typed without the template stay as keyed.
- **Tone dots and Old Hangul:** 방점 U+302E/U+302F and conjoining-jamo
  stacks (ㆍ U+119E, ㅸ U+112B, ㅿ U+1140, the U+A960/U+D7B0 extension
  blocks) pass byte for byte; NFC leaves them as keyed (the regression
  test pins "ᄉᆞᆯ〯ᄫᆞ〮샤ᄃᆡ〮" by its bytes). The Naehun (the 1611 print)
  has no tone dots.
- **The interlinear commentary (협주):** `【…】` in the Sejong-keyed Sŏkpo
  sangjŏl 20–21; everything outside `{{더크게|…}}` (the print's large
  type) on the scan pages of the Sŏkpo sangjŏl 23, the Wŏrin sŏkpo 25 and
  the Hunmin chŏngŭm ŏnhae; `{{작게|…}}` in the Naehun. Kept apart as
  `<doc>:<unit>:note`, never in the main text.
- **The Chinese original:** the Naehun's lines with no hangul outside
  the kugyŏl; the Kugŭppang's prescriptions; the Tusi ŏnhae's verse
  outside `【…】` → `<doc>:<unit>:hanmun` (lzh). The Tusi ŏnhae's brackets
  hold the gloss, then `○`, then the vernacular rendering.
- **Restored, sic, illegible, editors' notes:** `{{복원|…}}` kept;
  `{{SIC|shown|print}}` keeps the shown form, the print's rides `sic`;
  `{{?}}` → □; `<ref>…</ref>` (the wiki editors' modern Korean notes)
  rides `editorial`.

## The members

| File | Why |
|---|---|
| `pages/yongbieocheonga.json` | the WHOLE Yongbi ŏch'ŏn'ga, wikitext byte-verbatim — all 125 cantos, the three template-marked layers, the `{{머리말}}` machine date, canto 47's plain-hanmun variant and canto 125's headingless-modern variant |
| `pages/seokbo-sangjeol-20.json` | 석보상절/권20 (revid 415985), trimmed: the header, keyed lines 1–4 (the lost first leaf, `{{복원}}`, the first `【…】`), line 30 (the Lotus Sutra's 阿耨多羅三藐三菩提法 whole on one line), the last four (a commentary across a line end, the colophon 釋譜詳節第二十) |
| `pages/seokbo-sangjeol-23.json` | 석보상절/권23 (revid 418883) with its tag cut to scan pages 3–7: the head title 釋譜詳節 第卄三 (page 3, proofread), pages 4–6 without text, page 7 (large type and commentary) |
| `pages/hunmin-jeongeum-eonhae.json` | 훈민정음언해 (revid 460083), tag cut to scan pages 3–4: 世宗御製訓民正音, 나랏〮말〯ᄊᆞ미〮 and their glosses |
| `pages/naehun-seo.json` | 내훈/서 (revid 414426): page 2 (without text), the leaf keyed on the work page with its `<ref>`, page 9 (a `{{sic}}`), the contents section of page 11 |
| `pages/naehun-1.json` | 내훈/권1 (revid 413668): page 11's 言行章 section (Chinese with kugyŏl), page 45 under two tags — the 언행장 tail and the 효친장 head — one unit |
| `pages/gugeupbang-eonhae-sang.json` | 구급방언해/상 (revid 465026), trimmed: chapter 卒中風第一 and its first paragraphs (`{{SIC}}`), the 壽域神方 paragraph (`{{문자 주석}}`) |
| `pages/gugeupbang-eonhae-ha.json` | 구급방언해/하 (revid 458786), trimmed: chapter 二十 and its first paragraphs (the rendering on its own line) |
| `pages/tusi-eonhae-1632-01.json` | scan pages 9–10 of 언역 분류두공부시 (001).pdf: verse, gloss, ○, rendering, a bracket across the page break |
| `pages/tusi-eonhae-1632-13.json` | vol. 13: its Index holds no keyed page — the scans-only specimen |
