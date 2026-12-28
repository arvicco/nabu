---
title: Quickstart
permalink: /quickstart/
description: >-
  From a fresh clone to the first aligned verse in about a quarter hour: prerequisites,
  the starter shelf, the first three commands, and how to grow the library.
---

{% assign census = site.data.census -%}
{% assign sizes = site.data.sources -%}
{% assign src = site.data.sources.sources -%}
{% assign win = site.data.windows_install -%}
Nabu is operated from the command line and lives entirely under its own
directory — plain files plus SQLite, no services. Initializing your own
library takes five steps, after a step 0 that needs no install at all.
The few house terms the output uses (shelf, core group,
[license class]({{ '/glossary/' | relative_url }}#licence-class)…) are
defined in six lines at step 3, beside the first output that prints them;
the rest are in the [Glossary]({{ '/glossary/' | relative_url }}). On
Windows, the whole path is written out at the end of this page:
[On Windows](#on-windows).

## 0. No install: the demo

To see what the library answers before installing anything, run the demo
server. It is a ready-built image with the Greek New Testament, the Hebrew
Bible, the Latin Vulgate, the World English Bible, LSJ and Lewis &amp;
Short, served read-only to an AI assistant; it needs Docker and nothing
else:

```
docker run -i --rm {{ site.data.mcp.image }}
```

The command is meant to be started by an assistant such as Claude Code or
Claude Desktop, or by an editor such as VS Code or Cursor; how to register
it in each, and a one-click hosted copy, are on the
[Assistant page]({{ '/mcp/' | relative_url }}#run-the-demo). Without
Docker, the [Examples]({{ '/examples/' | relative_url }}) page shows a
search, a passage, a dictionary entry and a concordance as they come back
from the full library.

## Before you start

- **Tested platform: macOS on Apple Silicon only.** It is the one platform
  Nabu is developed and exercised on. Nothing in the core is known to be
  Mac-specific, so Linux may well work, but it is untested. Windows has its
  own section at the end of this page, [On Windows](#on-windows), checked
  by machine.
- **You need Ruby 3.3 or newer and git.** Check with `ruby -v`; if Ruby is
  missing or older, follow the official
  [Ruby installation guide](https://www.ruby-lang.org/en/documentation/installation/)
  (on Windows, follow [On Windows](#on-windows) instead).
- **Budget ten to fifteen minutes** for the whole quickstart path below
  (measured: ~12 on the reference machine). The
  four starter sources measure **{{ sizes.disk.starter_display }} on disk**
  ({{ sizes.as_of }}), and the databases derived from them add roughly
  half that again. Most of the time is download, and the dictionary
  source dominates it.
- **Room to grow**: the full library currently occupies roughly
  {{ sizes.disk.canonical_display }} canonical + {{ sizes.disk.derived_display }} of derived databases on the reference
  machine (measured {{ sizes.as_of }}; OpenITI, ORACC and the NDL classical stacks dominate the
  canonical side) — growth is entirely at your discretion, shelf by
  shelf.

## 1. Clone

```
git clone https://github.com/arvicco/nabu
cd nabu
```

## 2. Install

```
bundle install
```

The dependency set is deliberately small (thor, sequel, sqlite3, nokogiri,
faraday, plus test tooling). Configuration is optional: every key in
`config/nabu.yml` has a working default, so a fresh checkout runs as-is.

## 3. Sync the starter shelf

```
bin/nabu quickstart
```

**The words the output uses**, in six lines:

- **source** — one upstream collection (a corpus, a treebank, a
  dictionary) as Nabu fetches it, named by a short slug such as `sblgnt`.
- **shelf** — a source as it sits in your library once synced: its
  fetched files plus the databases derived from them. The *starter shelf*
  is the four sources this step syncs.
- **passage** — the smallest citable unit of a text (a verse, a line, a
  treebank sentence), each with a stable `urn:nabu:…` address (its [URN]({{ '/glossary/' | relative_url }}#urn)) that
  `bin/nabu show` opens.
- **core group** — the small reference registries (languages and places)
  every library depends on; always synced first, automatically.
- **[desk]({{ '/glossary/' | relative_url }}#desk)** (the CLI says **axis**) — a scholarly grouping of sources by
  field, from the Classicist's to the Assyriologist's.
- **[license class]({{ '/glossary/' | relative_url }}#licence-class)** — the upstream license reduced to one label, carried
  by every passage and printed beside every result. The labels:

| Class | Meaning |
|---|---|
| `open` | public domain or CC0 — no restrictions |
| `attribution` | CC BY / CC BY-SA class — redistributable with credit |
| `odbl` | open data under the Open Database License — attribution and share-alike on the database |
| `nc` | non-commercial (CC BY-NC-SA class) — fine for private research, never redistributed by the tooling |
| `research_private` | personal research only; hidden from AI clients unless they opt in per call |
| `restricted` | an unfamiliar upstream license, held back until a human has read it |

The full terms, source by source, are on
[Sources]({{ '/sources/' | relative_url }}).

The command first syncs the **core group**
([nabu-lects](https://arvicco.github.io/nabu-lects),
[nabu-places](https://arvicco.github.io/nabu-places), and CIGS, the
cuneiform site index: a few hundred KB total, always enabled;
`bin/nabu sync core` re-runs
just that sweep any time) — then the four curated starter sources, each
through its normal fetch → load → index path, and ends by printing the
first three commands to try. The starter set, with sizes measured from
the live canonical tree on {{ sizes.as_of }}:

| Source | What it is | On disk |
|---|---|---|
| `sblgnt` | SBL Greek New Testament (CC BY) | {{ src.sblgnt.canonical_display }} |
| `proiel` | PROIEL treebank — the NT in Greek, Latin, Gothic, Armenian, and Old Church Slavonic, with gold [lemma]({{ '/glossary/' | relative_url }}#lemma) and morphology annotations (non-commercial research license) | {{ src.proiel.canonical_display }} |
| `iswoc` | ISWOC treebank — the West-Saxon gospels, Old English (non-commercial research license) | {{ src.iswoc.canonical_display }} |
| `lexica` | LSJ and Lewis &amp; Short, the dictionary shelf (CC BY-SA) | {{ src.lexica.canonical_display }} |

The whole step fits the ten-minute budget above, per-source index builds
included; the `lexica` download dominates, while `sblgnt` takes seconds,
so a slow connection stretches the fetches and little else. The command is
idempotent — re-running it is an ordinary re-sync — and one source's
failure never stops the rest: failures are reported at the end.
`bin/nabu quickstart --dry-run` prints the set without syncing anything.

## 4. First marvels

The starter shelf lights the library's three signature surfaces.

**One verse across seven [witnesses]({{ '/glossary/' | relative_url }}#witness).** `bin/nabu align "MARK 2.3"` renders
the same verse in Greek (twice — PROIEL and SBLGNT), Latin, Gothic,
Classical Armenian, Old Church Slavonic, and Old English, each with its
license class.

The sample below is not a quickstart run. It was captured on 2026-12-24
from the maintainer's full library, which holds many more witnesses of
this verse than the quickstart corpus — hence its counts. On a fresh
quickstart library the same command shows the seven starter witnesses;
the others (the English WEB, the Clementine Vulgate, further Old Church
Slavonic manuscripts, the Coptic, Syriac and Church Slavonic versions,
the Byzantine and Tischendorf texts, the Greek manuscripts transcribed
one by one, the medieval Castilian Bibles) arrive as you grow the
library.

```
$ bin/nabu align "MARK 2.3"
MARK 2.3 — New Testament (parallel witnesses)
  30 of 375 witnesses attest this ref
  not attested at this ref: CNTR P1, CNTR P4, CNTR P5, … (the witnesses without Mark 2.3 trimmed)

greek-nt — The Greek New Testament [grc]   license: nc
  urn:nabu:proiel:greek-nt:6563
    καὶ ἔρχονται φέροντες πρὸς αὐτὸν παραλυτικὸν αἰρόμενον ὑπὸ τεσσάρων.

latin-nt — Jerome's Vulgate [lat]   license: nc
  urn:nabu:proiel:latin-nt:10368
    et venerunt ferentes ad eum paralyticum qui a quattuor portabatur

gothic-nt — The Gothic Bible [got]   license: nc
  urn:nabu:proiel:gothic-nt:37435
    jah qemun at imma usliþan bairandans, hafanana fram fidworim.

marianus — Codex Marianus [chu]   license: nc
  urn:nabu:proiel:marianus:36421
    Ꙇ придѫ къ немоу носѧште ослабленъ жилами. носимъ четꙑрьми.

wscp — West-Saxon Gospels [ang]   license: nc
  urn:nabu:proiel:wscp:102359
    & hi comon anne laman to him berende, þone feower men bæron.

… (Armenian, SBLGNT, and the twenty-three witnesses beyond the starter shelf trimmed)
```

**Search by dictionary form.** `bin/nabu search --lemma λέγω` finds every
inflected attestation over the gold treebank annotations — λέγουσι,
λέγοιεν, and the suppletive εἶπας/εἰπεῖν that no surface-string query can
reach. Diacritics are optional on the query.

**Open the dictionary.** `bin/nabu define λόγος` prints the whole LSJ
entry, with its citations resolved to passages in your own catalog where
the corpus holds them (`nabu show <urn>` opens the cited line); `bin/nabu
define virtus` does the same in Lewis &amp; Short.

**Prefer a browser?** `bin/nabu server` opens the same library in your
web browser: search, read a passage with its citation, the dictionaries,
the sign cards and the concordance, on pages served from this computer
alone, read-only. Leave it running while you read; Ctrl-C stops it. What
each screen does is on the [Nabu Server]({{ '/server/' | relative_url }})
page.

## 5. Connect your AI tools

The repository ships `.mcp.json`, so opening the directory in Claude Code
registers the read-only MCP server automatically — the assistant can
search, read, align, and define against everything you have synced, every
passage carrying its license class, while remaining structurally unable to
write to the library. Registration for Claude Desktop and other clients,
what an assistant can answer, the tool list, the skill, and a demo server
to try in one command are on the
[Assistant page]({{ '/mcp/' | relative_url }}).

## Grow the library

**Growth is a deliberate two-step: enable, then sync.** Your library
carries an *enablement profile* (`local/config/profile.yml`, local to your
box, never committed): the explicit list of shelves this library has
chosen to carry. `nabu sync` refuses a source that is not on it — so
nothing large ever downloads by accident — and the profile also sets
the default rows `nabu list`, `status`, and `health` report (reading
commands like `search` and `show` always see the whole library). The
quickstart step already wrote your first profile entries: the four
starter sources, enabled before they synced.

Each further shelf is the pair:

```
bin/nabu enable perseus-greek   # add the shelf to your profile
bin/nabu sync perseus-greek     # fetch, load, index
```

`enable` is additive and takes an axis name too (`bin/nabu enable
celtic` enables that whole desk's public members); a handful of
grant-gated research sources are never swept in by an axis — each
must be enabled by name and shows you its terms first. After that,
`bin/nabu sync --all` re-syncs the enabled `sync_policy: auto` sources in
one pass. The full menu is `config/sources/`; real on-disk sizes
for the larger shelves, measured {{ sizes.as_of }} (each row below
assumes its `enable` ran first):

| Sync | Unlocks | Canonical size |
|---|---|---|
| `bin/nabu sync vulgate` + `sync eng-web` | the Clementine Latin and English witnesses for `align`, Old Testament included | {{ src.vulgate.canonical_display }} + {{ src["eng-web"].canonical_display }} |
| `bin/nabu sync perseus-greek` | the Greek canon with aligned English translations | {{ src["perseus-greek"].canonical_display }} |
| `bin/nabu sync perseus-latin` | the Latin classics | {{ src["perseus-latin"].canonical_display }} |
| `bin/nabu sync gretil` | {{ src.gretil.documents_display }} Sanskrit editions | {{ src.gretil.canonical_display }} |
| `bin/nabu sync papyri-ddbdp` | {{ src["papyri-ddbdp"].documents_display }} documentary and literary papyri | {{ src["papyri-ddbdp"].canonical_display }} |
| `bin/nabu sync oracc` | {{ src.oracc.documents_display }} cuneiform documents, translations and the Oracc CC0 project pack (Urartian among them) included | {{ src.oracc.canonical_display }} |

What each shelf is good for is surveyed on [The Library]({{ '/library/' | relative_url }});
every text keeps its upstream license, recorded per document — the classes
and per-source terms are on [Sources]({{ '/sources/' | relative_url }}).
The non-commercial shelves are for research use and are never
redistributed by the tooling.

The same walkthrough, kept in the repository alongside the code, is
[docs/quickstart.md](https://github.com/arvicco/nabu/blob/main/docs/quickstart.md).
Keeping the library current once it grows — syncs, backups, rebuilds,
health checks, moving it to another machine — is on
[Running a library]({{ '/running/' | relative_url }}).

## Your desk

The starter shelf is running; the natural next move is to find the desk for
your own field. `bin/nabu list --axis` prints the shelf census grouped under
the {{ census.desks }} [research desks]({{ '/axis/' | relative_url }}) — scholarly hats
over the same sources, from the Classicist to the Assyriologist. Pick the one
that fits, enable it, and sync its members — `bin/nabu enable celtic &&
bin/nabu sync celtic`, or whichever desk is yours — then open its page: each desk carries its own
member shelves, CLI recipes, search modes, and terminal setup for its scripts.

```
bin/nabu list --axis        # the shelf census, grouped by research desk
bin/nabu axis celtic        # one desk's card: members, holdings, gold coverage
bin/nabu enable celtic      # put the desk's public members on your profile
bin/nabu sync celtic        # then sync them
```

## On Windows

This is the whole path on Windows, written out in place of steps 1 to 3
above. Nothing in Nabu needs a Mac; on Windows the work is putting Ruby
and git in place. A machine check, the
[Windows install workflow](https://github.com/arvicco/nabu/actions/workflows/windows-install.yml),
runs exactly the steps below on a fresh Windows machine for every proposed
change to the code and for every release: Ruby with its devkit, the code
as a zip, `bundle install`, then the first sync and search of the Windows
step 5 below, and Nabu Server answering the same search. It first ran
green on 21 December 2026, with Ruby 3.3 and 4.0. The same workflow runs
the [route without rubygems.org](#without-rubygemsorg) on a Windows
machine cut off from rubygems.org.

The smallest download path for a slow connection, in order — {{ win.total }}
in all (sizes read {{ win.as_of }}), of which the first sync's place gazetteer is a third:

| Step | What to download | Size |
|---|---|---|
| 1. Ruby | **Ruby+Devkit 4.0 (x64)** from [rubyinstaller.org/downloads](https://rubyinstaller.org/downloads/) — the build that page recommends | {{ win.ruby_devkit }} |
| 2. git | **Git for Windows**, 64-bit installer, from [git-scm.com](https://git-scm.com/downloads/win) | {{ win.git }} |
| 3. The code | the zip of the repository, [main.zip](https://github.com/arvicco/nabu/archive/refs/heads/main.zip) — no clone needed | {{ win.code_zip }} |
| 4. Libraries | fetched by `bundle install` | {{ win.gems }} |
| 5. First sync | one small source plus the core set, fetched by Nabu | {{ win.first_sync }} |

1. **Ruby.** Take the **Ruby+Devkit** installer, not the plain one: four
   of Nabu's libraries compile a small C extension while they install, and
   only the Devkit build carries the compiler. Keep the installer's
   defaults (its MSYS2 component ticked). Its last screen offers to run
   `ridk install`; the compiler already came inside the installer, and
   that step only updates it, so on a slow connection it can wait. Open a
   new PowerShell window and check with `ruby -v`: the line must end in
   `[x64-mingw-ucrt]`, RubyInstaller's build, the only Windows Ruby
   Nabu's libraries come ready-built for. Any other ending (`x64-mswin64_140`
   is a Ruby built with Microsoft's compiler) is not supported, and
   `bundle install` stops with a message that names it; install
   Ruby+Devkit, open a new window and check `ruby -v` again.
2. **git.** Install with the defaults. Nabu needs git even when the code
   comes as a zip: the first sync clones two small registries (languages
   and places). Nabu keeps every fetched text byte-for-byte as published,
   whatever line-ending setting git was installed with.
3. **The code.** Unpack `main.zip` wherever you want the library to live
   (it grows there, folder by folder); it unpacks as `nabu-main`. In
   PowerShell, `cd` into that folder. (A `git clone --depth 1
   https://github.com/arvicco/nabu` works too, at about the same size.)
4. **Libraries.**

   ```
   bundle install
   ```

   A minute or two: two libraries (nokogiri, sqlite3) arrive ready-built
   for Windows, and four small ones compile with the devkit. If it stops at
   `Permission denied - connect(2) for index.rubygems.org port 443`, or at
   any other connection error that names rubygems.org, this computer
   cannot reach rubygems.org, where the libraries come from: a firewall
   or antivirus refusing `ruby.exe` the connection, or a network on which
   rubygems.org is blocked. Allow `ruby.exe` through the firewall, or take
   the [route without rubygems.org](#without-rubygemsorg).
5. **First use.** Wherever this page writes `bin/nabu`, type
   `ruby bin/nabu` on Windows:

   ```
   ruby bin/nabu --help
   ruby bin/nabu enable cv-sardinian
   ruby bin/nabu sync cv-sardinian
   ruby bin/nabu search Sardigna
   ruby bin/nabu status
   ```

   `cv-sardinian` is one of the smallest open shelves in the library — the Common
   Voice Sardinian sentences, public domain (CC0), {{ src["cv-sardinian"].canonical_display }} — and the search finds
   *Sardigna* in it. The first sync on any new install also fetches the
   **core set** once: the language and place registries (a few MB), the
   cuneiform site list ({{ win.cigs }}) and the Pleiades gazetteer dump
   ({{ win.pleiades }}, the largest single download of a first install; on a slow
   connection most of the waiting is there). It also prints a card for a
   Trismegistos place file that has to be downloaded by hand — nothing
   fails without it. Later syncs never fetch the core set again.

### Without rubygems.org

Where rubygems.org cannot be reached, the libraries come as one zip
instead, {{ win.gems }}, attached to each release of Nabu:

1. From the [latest release](https://github.com/arvicco/nabu/releases/latest)
   take two files: **Source code (zip)**, in place of `main.zip` in step 3
   (it unpacks as `nabu-` and the version number), and
   **nabu-windows-gems.zip**. Take both from the same release: the gems
   zip holds exactly the libraries that release's code asks for.
2. Unpack the code and `cd` into its folder as in step 3. Then, in place
   of step 4 (if the zip was saved elsewhere than Downloads, give that
   path):

   ```
   Expand-Archive $HOME\Downloads\nabu-windows-gems.zip -DestinationPath .
   gem install --local bundler
   bundle install --local
   ```

   `--local` keeps both commands off the network; the zip puts the
   libraries in `vendor\cache` and the one Bundler release the code is
   locked to beside it. Step 5 then works as written.

### Hosts a first install reaches

Every download of a first install and of the first sync in step 5 comes
from one of these hosts. When a network blocks one, the step that names
it is the one that fails; the route without rubygems.org needs neither
rubygems.org host.

```text
rubyinstaller.org                      step 1, the Ruby+Devkit download page
git-scm.com                            step 2, the Git for Windows download page
github.com                             steps 1 to 3 (installers, the code, the release files); step 5, the language and place registries (git)
release-assets.githubusercontent.com   steps 1 and 2 and the release files (GitHub's download host)
codeload.github.com                    step 3, the code zip
rubygems.org                           step 4, the libraries
index.rubygems.org                     step 4, the libraries' index
raw.githubusercontent.com              step 5, cv-sardinian
zenodo.org                             step 5, the cuneiform site list
atlantides.org                         step 5, the Pleiades gazetteer
```

**Known limits on Windows.** A few upstreams publish file or folder names
Windows cannot create (a name ending in a space or a dot, a colon, or a
reserved device name such as `PRN` or `LPT2`). Their sync fails at the
fetch on Windows:
`stationers-register`, `corph` and `shabados` (git itself refuses their
trees there), and `menotec`, `lexlep-words` and `vakk` (a handful of
files each). Every other source is unaffected.

From there the steps above apply unchanged, from
[step 3](#3-sync-the-starter-shelf) on (with `ruby bin/nabu`):
`ruby bin/nabu quickstart` adds the starter shelf
({{ sizes.disk.starter_display }}), or enable and sync one source at a
time as in [Grow the library](#grow-the-library).
