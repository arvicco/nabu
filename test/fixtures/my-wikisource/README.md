# my-wikisource fixtures

Real api.php captures from my.wikisource.org (the Burmese Wikisource),
retrieved 2026-12-25 (action=query prop=revisions|categories rvslots=main
cllimit=max, by pageid), stored in the adapter's own envelope shape
(`pages/<pageid>.json`: title/pageid/ns/revid/timestamp/wikitext verbatim
+ the fetch's "cone" labels — the period categories the page carries — and
the page's full "categories" list). Texts PD ({{PD-old}}); transcription
layer CC BY-SA 4.0.

## Upstream's delivery grains

- **Main-namespace work page** (namespace 0) — ACCEPTED: one document per
  page, the text keyed directly on the page (`{{header}}` + `<poem>` or
  paragraphs). The cone is the members of the six historic period
  categories (ပုဂံခေတ် Pagan · ပင်းယခေတ် Pinya · အင်းဝခေတ် Ava ·
  တောင်ငူခေတ် Taungoo · ညောင်ရမ်းခေတ် Nyaungyan · ကုန်းဘောင်ခေတ် Konbaung):
  526 pages at census.
- **Stone inscription of the Pagan or Pinya period** (a main-namespace
  page in ကျောက်စာများ / ကျောက်စာ) — REJECTED by rule, held already in
  obi-burmese: specimen `858.json`.
- **Author page** (namespace 102, စာရေးသူ:) — 51 members of the period
  categories; the category walk takes namespace 0 only, so none is
  fetched (no specimen: never on disk).
- **Scan page / scan Index** (namespaces 250 / 252, the ProofreadPage
  layer with its proofreading levels) — none of the 526 cone pages
  transcludes a scan; never fetched (no specimen: never on disk).
- **Later era categories** (colonial to the present) — not walked; a cone
  page that also carried one would skip by rule as modern (none does).

## The files

- `4185.json` — အနန္တသူရိယ မျက်ဖြေလင်္ကာ (Pagan): the linka Anantathuriya
  is said to have written before his execution, with `{{TextQuality|75%}}`
  and a second reading as a bulleted list; whole.
- `1078.json` — စတုရင်္ဂဗလအမတ်ကြီး ရတု (Pinya): yadu quotations under
  "===N===" headings with no blank lines between; year= "သက္ကရာဇ် ၇၀၀
  ကျော်ခန့်" (approximate); whole.
- `3170.json` — လောကသာရပျို့ (Ava): the Lokasara pyo; TRIMMED to the
  first 13 lines (the header and stanza 1) + the last 12 lines (stanzas
  54–55, the see-also heading and the categories), 25,728 → 1,310 chars.
- `1056.json` — စစ်ကိုင်းမြို့ဘွဲ့ ဧချင်း (Taungoo): an eigyin; whole.
- `863.json` — ကုံရာသီ တပို့တွဲလဘွဲ့ လူးတား (Konbaung): a luta with
  year= 1781, `<ref>` variant readings and the မှတ်ချက် witness list; whole.
- `858.json` — ကုသသမုတိဘုရား ကျောက်စာ (Pagan stone inscription, the
  rejected specimen); TRIMMED to the first 24 + last 8 lines (9,143 →
  1,312 chars).

Re-cut: fetch each pageid's current revision + categories via api.php,
wrap it in the adapter's envelope (cone = the period categories it
carries) and re-apply the stated line trims.
