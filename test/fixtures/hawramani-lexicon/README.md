# hawramani-lexicon fixtures

Real pages of The Arabic Lexicon (https://arabiclexicon.hawramani.com/),
retrieved 2026-12-13 with the client name `nabu-fixture-fetch`, one request
every five seconds. Footer licence, verbatim: "Software and presentation ©
2026 Hawramani.com. All texts belong to the public domain."

Trimmed: the site chrome (header, menus, book promotions, sidebar, scripts,
styles, footer, the per-letter browsing reel) is cut; what the adapter reads
is kept verbatim — the body class (post id / category id), the article with
its title, credits, permalinks and definitions, and, on entry pages, the
first article of the "Similar and related entries" block (another post's
entry, which the adapter must NOT read). Index pages keep their title and the
letter-nav structure with only the links named below.

## Upstream's delivery grains

- the dictionary listing (POST /wp-admin/admin-ajax.php,
  action=get_dictionary_listing): 51 components — read at the census, never
  fetched by the adapter (its COMPONENTS table holds them);
- the per-dictionary index page /<dictionary-slug>/ (a category archive) —
  TAKEN as the census: every headword the dictionary files, each a link
  /<post-slug>/?book=<category id>;
- the entry post /<post-slug>/ — TAKEN: every component's entries under that
  spelling (the ?book=N variant shows one component's only, and is never
  asked);
- an entry post carrying only excluded components — REJECTED, skipped by
  rule (two specimens below);
- the post sitemaps (/sitemap.xml → 148 post sitemaps, 147,474 posts) —
  REJECTED: a blind list including empty and excluded-only posts;
- permalinks (?p=N#anchor), the search, the browsing reel — navigation.

## Files (canonical/, the fetch's own tree)

- `indexes/lisan-al-arab.html` — /ibn-manzur-lisan-al-arab/ (9,245 links),
  trimmed to أ, أَبأ, أبب.
- `indexes/taj-al-arus.html` — /murtada-al-zabidi-taj-al-arus-fi-jawahir-al-qamus/
  (11,835 links), trimmed to أ, أبأ, أَبب (none held: a component awaiting
  the crawl; أ is shared with Lisān — asked once).
- `indexes/kashshaf-istilahat.html` — /al-tahanawi-kashshaf-is%e1%b9%adilahat-al-funun-wa-l-ulum/
  (3,083 links), trimmed to القلع, القلم, القنّ.
- `indexes/risalat-al-khatt.html` — /ibn-qutayba-al-dinawari-risalat-al-khatt-wa-l-qalam/,
  all 17 links (the whole dictionary).
- `entries/%d8%a3%d9%8e%d8%a8%d8%a3.html.gz` — /أَبأ/ (post 7): Lisān al-ʿArab.
- `entries/%d8%a7%d9%84%d9%82%d9%84%d9%85.html.gz` — /القلم/ (post 37696):
  three components on one post — al-Tahānawī, al-Munāwī (index not held) and
  Ibn Qutayba.
- `entries/%d8%a7%d9%84%d9%82%d9%8e%d9%84%d9%8e%d9%85.html.gz` — /القَلَم/
  (post 48304): only al-Barakatī, al-Taʿrīfāt al-Fiqhīya (d. 1975) — an
  EXCLUDED contemporary component (rejected-grain specimen).
- `entries/%d8%a7%d8%a8%d8%af.html.gz` — /ابد/ (post 131574): only Lane's
  Lexicon — EXCLUDED as a duplicate of lane-lexicon (rejected-grain
  specimen).

Entry posts are stored gzipped (mtime 0), as the fetch stores them.
