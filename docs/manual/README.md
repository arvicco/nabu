# docs/manual — human acquisition instructions

Some upstreams cannot be fetched by a machine: captcha interstitials,
POST-form dumps, account walls with a license checkbox. A human can
fetch them — and did, once. This folder makes each of those
acquisitions **replayable**: one document per source, written for any
Nabu user, with the exact steps, URLs, expected files and sizes, the
license-capture moment, and where the download goes afterwards.

**The convention (owner-ruled 2026-08-27):** every source whose
acquisition involves human steps gets a human-targeted instructions
document here — including acquisitions performed before this folder
existed, researched and recreated so they stay replayable. New
manual-acquisition sources mint their doc **with** the adapter, in the
same change.

## The two halves that must agree

Where an adapter exists, the acquisition contract lives **in code** as
a `Nabu::ManualDrop::Spec` (architecture §8): `nabu sync <slug>` prints
an instruction card while `incoming/<slug>/` is empty, then validates
and ingests the drop with full provenance (`.manual-fetch.json`,
per-file sha256, attic retention). These documents are the card's
human-readable companion — same URL, same steps, same file list — and
`test/docs/manual_acquisition_docs_test.rb` pins the agreement: a Spec
edit without a doc update is a red suite, and every ManualDrop source
without a doc here is too.

## The license-capture step

Manual acquisition routes are usually exactly where upstream shows its
terms — a dataset page's license field, a checkbox above a download
button. Every doc names that moment explicitly: **capture the license
name/text verbatim as displayed at acquisition time** (a screenshot or
copied text), because the library records the grant per source and per
passage, and the page's wording can drift between acquisitions. Where
this project has already observed such drift, the doc says so.

## What does NOT belong here

- **Owner-fired but automated syncs.** Most `sync_policy: manual` rows
  in `config/sources/` are ordinary unattended fetches that a human
  merely *initiates* (multi-GB clones, rarely-changing upstreams).
  No human steps, no doc.
- **Automated click-through consent.** bdcamoes and the CIPM-class
  sources (owner-ruled 2026-08-19) present a license form that
  `Nabu::LicenseAgreeFetch` reads, verifies against the declared
  license text, and agrees to mechanically. That is an automated
  acquisition with a consent guard, not a manual one — excluded by
  design, so the boundary stays legible.
- **The owner's own shelves.** `local/shelves/` intake (the library,
  dossiers, notes) goes through `nabu ingest` / `nabu note`; that
  workflow is documented in `docs/library.md` §Ingest, not here — but
  the acquisition facts of a specific public-domain reference scan
  (item, license field, leaf count, checksums) are replayable human
  steps and do get a doc (below).

## The documents

Live sources whose acquisition is manual today:

- [aclt.md](aclt.md) — the ACLT Luwian corpus: personal research
  grant, delivered by email as one 7z of Tsakorpus JSON
  (research_private).
- [bokselskap.md](bokselskap.md) — Bokselskap: the publisher's archive
  of the editions' TEI files, given by email for private research use
  (research_private); the site serves no XML.
- [gpc.md](gpc.md) — the GPC open subset: supplied by the GPC editors
  by email (gpc@geiriadur.ac.uk); a site publication of the subset is
  upstream's announced future channel.
- [ibsen-skrifter.md](ibsen-skrifter.md) — Henrik Ibsens skrifter: the
  edition's main-text archive `Corpus.zip` (plays, letters, poems); the
  whole edition is public on DataverseNO (CC BY-NC 4.0).
- [lnb-newspapers.md](lnb-newspapers.md) — five Baltic German
  newspapers of Riga and Libau, 1802–1939: the National Library of
  Latvia's plain-text archives, one zip per title, sent on request
  (public-domain texts; the library asks to be acknowledged and its
  dataset records cited).
- [suda-translations.md](suda-translations.md) — the Suda On Line entry
  export: one zip supplied by the SOL's maintainer by email (no bulk
  download exists; CC BY-NC-SA).
- [trismegistos-geo.md](trismegistos-geo.md) — Trismegistos Geo table
  dump (captcha + POST form; a ManualDrop adapter like the email
  deliveries above).

Sources acquired by hand during their build (2026-08), now fetched
unattended by their adapters — kept replayable in case the automated
route breaks or a human wants the files directly:

- [achemenet.md](achemenet.md) — Zenodo deposit download.
- [burman-concordance.md](burman-concordance.md) — Zenodo CSV download.
- [sillok.md](sillok.md) — data.go.kr bulk XML (two datasets).
- [sjw.md](sjw.md) — data.go.kr bulk XML (the 2.4 GB one).
- [goryeosa.md](goryeosa.md) — data.go.kr bulk XML.
- [goryeosa-jeoryo.md](goryeosa-jeoryo.md) — data.go.kr bulk XML
  (license field drift observed; see the doc).
- [bibyeonsa.md](bibyeonsa.md) — data.go.kr bulk XML.
- [itkc.md](itkc.md) — data.go.kr bulk XML, seventeen datasets +
  the formal request path for the rest.

Sources delivered by their holders on request, all loaded and live
(the four corpora are research_private — the bytes never enter git;
their fixtures sit under gitignored `local/fixtures/`, the suite skips
when absent):

- [corpus-oudnederlands.md](corpus-oudnederlands.md) — INT/IvdNT Corpus
  Oudnederlands (Old Dutch 475–1200, TEI, gold lemma+POS; P84-7).
- [corpus-gysseling.md](corpus-gysseling.md) — INT/IvdNT Corpus Gysseling
  (13th-c. Early Middle Dutch, .fromdb, gold lemma+POS; P84-7).
- [corpus-oudfries.md](corpus-oudfries.md) — INT/IvdNT Corpus Oudfries
  (Old Frisian text witnesses c. 1200–1550, TEI, lemma+POS+gloss).
- [pcmep.md](pcmep.md) — the Parsed Corpus of Middle English Poetry
  (57 poems c. 1150–1420, Penn-parsed .psd; one release zip delivered
  by the maintainer by email, the download page is password-gated).
- [e-rara.md](e-rara.md) — e-rara's list of its pre-1800 Latin/Greek
  titles (one CSV delivered by e-rara by email; the dropped list is the
  census the paced crawl then fetches unattended from e-rara.ch). The
  titles themselves carry e-rara's per-title rights statement (Public
  Domain Mark on nearly all), so this source's fixtures are public.

Public-domain reference scans filed onto the library shelf through
`nabu ingest` (no adapter; the doc pins the item, its license field,
its leaf count and checksums, and the exact ingest command):

- [steingass-1892.md](steingass-1892.md) — Steingass, *A Comprehensive
  Persian-English Dictionary* (1892), the archive.org PD-marked scan.

Acquisition overview (spans several corpora; the per-source cards above
are authoritative for the three built adapters):

- [ivdnt-corpora.md](ivdnt-corpora.md) — the IvdNT/INT corpora behind
  the taalmaterialen registration wall (Corpus Gysseling, Corpus
  Oudnederlands, Corpus Oudfries; CRM14 tracked).

Tool bootstraps (a one-time local setup a human runs once, not a data
acquisition — kept here because it is the same "replayable human step"
class):

- [silver-lemma-venv.md](silver-lemma-venv.md) — the Python/Stanza
  venv `nabu lemma-enrich` needs (P84-1); a tool, re-creatable from
  the network, never data.
- [embed-venv.md](embed-venv.md) — the Python/sentence-transformers
  venv `nabu embed` needs (P93-4); same class, same rules.
- [trickle-runner.md](trickle-runner.md) — the standing paced crawl
  (`bin/nabu runs start crawl SLUG`, `runs roster`, `runs stop ID`;
  the `rake trickle:start|stop|status` aliases): one detached crawl of
  a large slow-paced source at its declared pace, loading what it
  fetched by itself; fire, watch and stop commands with what to
  expect.
- [nabu-server.md](nabu-server.md) — Nabu Server (`bin/nabu server`):
  reading the library in the browser — start, stop, ports, fonts for
  signs, what is withheld and why, reporting a fault.
- [git-hooks.md](git-hooks.md) — the local git hook pack
  (`rake tools:hooks`): conflict markers, the mid-rebuild hold, and
  commit-message hygiene, UTC dates on every pushed commit; no network,
  symlinks only.
