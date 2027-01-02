# The trickle runner — a standing paced crawl

Some sources are days of requests away from complete at the pace their
upstream asks for. A phase's rail slices (`rake "rail:step[SLUG]"`,
`rake "crawl:chain[SLUG,N]"`) spend a capped allotment and stop; the
**trickle runner** is the other mode: one command detaches a crawl of
the source that runs slice after slice, at the source's own declared
pace, until the crawl is done or something stops it. It needs no open
terminal or session, survives the one that started it, and resumes
where it left off when started again.

It **crawls**: payloads land in `canonical/<slug>/` through the
source's paced-crawl engine. Loading them into the catalog (and the
search index) is a separate run, which the crawl starts by itself —
between slices once enough has accumulated, and at its end — when it
was started by the owner or under a written approval (see "Loading
what it fetched" below). To load by hand at any time:

```sh
bin/nabu runs start load <slug>
```

(the detached form of `bin/nabu sync <slug> --parse-only`, followed by
`bin/nabu index refresh <slug>` when the source's index policy is
deferred).

The executable truth is `Nabu::Ops::Trickle`
(`lib/nabu/ops/trickle.rb`), exercised by `test/ops/trickle_test.rb`;
architecture §19 has the design.

## Which sources

Any source whose adapter declares paced-crawl lanes (`paced_crawls`):
today wellcome, ndl-kotenseki, damos, e-rara, niupepa, korpus16,
mdz-protestant, ntvmr, pleias-french-books (`bin/nabu runs roster`
lists them live, with any declared suspension). Any other slug is
refused.

## Fire

```sh
bundle exec rake "trickle:start[wellcome]"
```

EXPECT, within a few seconds:

```
trickle wellcome started (pid 12345) — 1 lane(s): zips
log: /path/to/nabu/local/trickle/wellcome.log
stop: bundle exec rake "trickle:stop[wellcome]"; status: bundle exec rake trickle:status
```

Refusals (nothing is started; the command exits nonzero):

- `wellcome is suspended by declaration: <reason> — no start applies
  until the declaration is lifted` — the adapter's code parks the crawl
  (the roster's `suspended` row, the same words); there is no override.
- `… has no paced_crawls lanes …` — not a paced-crawl source.
- `… holds no crawl list (every lane's census is empty) and its adapter
  cannot fetch one at crawl start …` — the source's list of ids (its
  census, index or manual-drop list) was never fetched and its adapter
  has no way to fetch it at crawl start; `bin/nabu sync <slug>` (or the
  manual drop) brings it. Every paced source but e-rara (whose list is
  the owner's manual drop) declares the crawl-list hook, so a crawl of a
  never-synced source is NOT refused: the runner fetches the list before
  its first slice (a `SEED` line in the log says what it fetched). A
  start by the loop fetches it earlier, before the crawl is priced (one
  line, `SLUG: crawl list fetched — …`), so the read is priced from its
  own list and no run request is filed for a crawl that cannot start.
- `a trickle of wellcome is already running (pid N) …` — one trickle per
  source; stop it first.
- `a sync or rail step is fetching wellcome …` — a sync or rail step of
  that source holds its fetch lock right now; wait for it to finish.
- `the trickle runner … exited at once — log tail: …` — the runner died
  at birth (an unreadable census, say); the tail says why.

### Who may start it: the owner at a terminal, the loop by request

A start counts as the owner's only when it is typed at a terminal (its
standard input is one). Anything else — an agent's shell, a `!` command
in a chat window, a scheduled job — is the loop, and `NABU_RUN_BY=loop`
declares the loop from a terminal too (it can only lower, never raise).
The owner starts any crawl. The loop starts one under a run request
the owner answered yes for exactly that source; holding none, the tool
prices the crawl (each lane's remaining items × the pace of its last
slice, else its declared delay — `bin/nabu runs price crawl wellcome`
shows it). A PRICED crawl the loop starts never asks, however long
(the owner's ruling of 2027-01-01, for the loop inside an adopted
phase): it starts at once as the loop's own run, held to a limit of 3×
its price that the runner enforces itself — asked at every stop check,
the request in flight finishes and the next is not made, so it stops
cleanly and the next start resumes where it stopped. It does not draw
on the phase allowance the other long jobs share (a crawl only
fetches; the overlap table still refuses a second fetcher on one
source).

```sh
NABU_RUN_BY=loop bin/nabu runs price crawl wellcome
```

EXPECT: the estimate and its basis, the limit (`limit: … — 3× the
estimate of …; the run is stopped cleanly there`), then `a loop start:
runs without asking — a paced crawl priced … is the loop's to start
inside an adopted phase, held to 3× its price and resumed by its next
slice; it does not draw on the phase allowance (it only fetches; the
overlap table admits it beside other work)`.

```sh
NABU_RUN_BY=loop bin/nabu runs start crawl wellcome
```

EXPECT: the trickle's own start lines, then `price: ~… (crawl: …)` and
`not asked — a paced crawl priced … ; stopped cleanly at its limit, …`.
The run card reads started by the loop, under no request, with the
price; the log opens with an `UNASKED wellcome: started by the loop
without asking — priced ~… (…); stopped cleanly at its limit, …` line,
and a crawl stopped there ends `stopped`, its SUMMARY naming the limit.
The load of what it fetched stays a QUEUED card for the loop to start
(an unasked crawl runs no load itself).

A crawl with NO price (no lane's remaining on record) still asks: its
start files a **run request** (named by its job, `crawl-wellcome`)
instead and starts nothing. The limit it asks is the caller's (no price
to take 3× of); what the job is and what follows it the tool writes
itself when they are not given — the source's registered name and the
price's basis, and `load wellcome`:

```sh
bin/nabu runs start crawl wellcome --hours 6
```

EXPECT (exit nonzero; nothing started): one line beginning
`runs start: not started — crawl wellcome is over the line; filed run
request crawl-wellcome: estimate …`, then the limit and why it is
asked, ending `the owner answers at a terminal: bin/nabu yes
crawl-wellcome (or bin/nabu no crawl-wellcome)`. `--what` and
`--follows` given by the caller win over the tool's.

The owner answers in two words, at a terminal: `bin/nabu yes
crawl-wellcome` (or `bin/nabu yes crawl-wellcome --hours 48` for another
limit) and `bin/nabu no crawl-wellcome`; each prints one sentence.
`bin/nabu requests` prints the register: what is asked, answered or
running, and how each ended. A request is one job: it ends with its
crawl's end — succeeded when the crawl reports its cone exhausted,
stopped at its hours or short of the cone, failed on an error; `bin/nabu
no crawl-wellcome` on an answered or running request cancels it, and the
loop may withdraw an unstarted one with `bin/nabu requests withdraw
crawl-wellcome --reason "…"` — a live crawl under a cancelled request
stops before its next request. The crawl's detached runner never asks who is calling: it
carries the starter and approval it was started with, and so does the
load it runs for itself.

While a trickle runs it holds the source's fetch lock, so a plain
`bin/nabu sync wellcome` (which would crawl a slice of its own and
double the request rate) fails fast with "another nabu process is
syncing wellcome". `bin/nabu sync wellcome --parse-only` is never
blocked — that is the way to load during a trickle. To refresh a
source's census or do a full sync, stop the trickle, sync, start again.

## Watch

```sh
bundle exec rake trickle:status
```

(or `bin/nabu runs roster`, the same output). EXPECT the ROSTER as a
table at a glance: the summary line, a header, then ONE row for EVERY
source whose adapter declares paced crawls — whether or not it ever
ran on this box — sorted running, stopped or died, never run or idle,
suspended, complete, then by name; each row cut to the terminal width
(100 columns when the output is no terminal):

```
paced crawls: 4 declared — 1 running, 1 stopped, 1 complete, 1 suspended
  source         state        held  remaining  unloaded  approval  last event
  wellcome       running    22,240      7,699         6  none      2026-12-06 beat
  e-rara         stopped !   3,485     19,280     5,683  none      2026-11-29 failed
  ndl-kotenseki  suspended       ?          ?         —  none      —
  damos          complete    5,890          0         0  none      2026-11-13 exhausted
! the last load or slice failed
detail: bin/nabu runs roster --detail (commands and reasons) · bin/nabu runs roster SLUG
```

The columns: the state (below), marked `!` when the last load or
slice failed — a load that exited non-zero or died, a crash trace, an
index slice left pending, a fatal stop or an outage abort; held and
remaining (`?` when no slice is recorded); unloaded (below; `0` all
loaded, `—` unmeasured); approval — the time left on a written crawl
approval in force, `spent`, or `none`; the last event's date and one
word (`yield`, `zero-yield`, `exhausted`, `loaded`, `loading`,
`failed`, `stopped`, `queued`, or the event's own keyword such as
`start` or `beat`).

`bin/nabu runs roster --detail` prints the same roster with the
commands and reasons: two lines per source, live first, then stopped
or died, then never run, then complete or suspended (`bin/nabu runs
roster wellcome` shows one source lane by lane, `--json` one object per
source):

```
paced crawls: 9 declared — 1 running, 1 stopped, 1 idle, 5 complete, 1 suspended
  wellcome             running (pid 12345)  held 22,240, remaining 7,699 (as logged) approval: none
      stop: bin/nabu runs stop 20261206T090000Z-crawl-wellcome · last 2026-12-06 10:33 UTC: BEAT wellcome/zips #2: 10 request(s) this slice, +6 held this slice, held 22240, remaining 7699
  e-rara               stopped              held 3,485, remaining 19,280         approval: none
      start: bin/nabu runs start crawl e-rara · stopped: clean stop at 927158: HTTP 503 — reduce on trouble — upstream asked the crawl to stop
  damos                complete             held 5,890, remaining 0              approval: none
      no start: the crawl ledger marks every lane's cone exhausted (last slice 2026-11-13) — nothing left to fetch · last 2026-11-13 18:30 UTC: slice items: cone_exhausted, +0 held, held 5890
  ndl-kotenseki        suspended            held unknown, remaining unknown      approval: none
      no start: suspended by declaration: await upstream OCR serving — no start applies until the declaration is lifted
```

The states: `running (pid N)`; `stopped` with the runner's own reason
(its SUMMARY line); `died (pid N)` — a pidfile whose process is gone
without the SUMMARY line; `complete` — the crawl ledger's last slice of
every lane found the cone's end (a slice over an EMPTY census — nothing
held, no list — is never read as complete); `suspended` — declared in the adapter's
code, with its reason; `idle` — never trickled here, but sync or rail
steps have crawled it; `never run`. The `approval:` column names the
crawl's answered run request when there is one (`bin/nabu requests`
lists them; `bin/nabu requests show NAME` details one). The detail's second line is the command to act — start/resume,
stop while live (the rake stop for a runner started before run cards),
or why no start applies — then the stop reason or the last event.

After held/remaining comes what the source holds that no load has read
yet: `· unloaded 5,683` (payloads held now minus those held when its
last load began), `· unloaded ≤73,090` when no held count is recorded
from before that load (an upper bound), or `· all loaded`. When it is
positive and no crawl is running, the second line also names the load
to start — `load: bin/nabu runs start load e-rara` (a running crawl
loads by itself, between slices and at its end).

The held/remaining numbers are the crawl ledger's last slice (summed
over the lanes) — the roster never scans `canonical/`, so it answers at
once; a running crawl shows a newer BEAT line's numbers when the log has
one (`(as logged)`), and a source with no recorded slice reads
`unknown`. The last event is the newer of the log's newest stamped event
line (never a traceback line) and the newest ledgered slice. When that
event handed a finished crawl's fetch to its
follow-up load, the outcome of that load's run card comes next
(`load finished, exit 0`, `load reads died (…)`, or `its load card … is
not in …/local/runs`). When unstamped crash output follows the event, the
line ends with `a crash trace follows in the log (SomeError)`, giving only
the exception class. The full trace stays in the log.

`stopped` means the runner exited and wrote its SUMMARY line; the
second line states why the crawl ended in the SUMMARY's own words (its
text after the duration), then the last event when it is newer than
the SUMMARY — which matters once the crawl's follow-up load has run,
because the LOAD line is then the newest event:

```
      start: bin/nabu runs start crawl e-rara · stopped: clean stop at 927158: HTTP 503 — reduce on trouble — upstream asked the crawl to stop · last 2026-11-29 20:46 UTC: LOAD e-rara (run card …) — the finished crawl loads what it fetched; …; load finished, exit 0
```

An exhausted list reads `stopped: cone end — every lane exhausted` (and
the row itself reads `complete` once the ledger records the cone's
end), a spent approval `stopped: limit reached — hours: …` (or `—
bytes: …`), a graceful stop `stopped: stop requested`, a failure
`stopped: fatal: …`. `died (pid N)` means its process is gone without
a SUMMARY (killed hard, or the machine went down) — start it again; the
crawl resumes at its frontier.

The full progress log is `local/trickle/<slug>.log`, written line by
line as it happens (safe to `tail -f`): a `START` line per lane (held,
remaining, the pace and slice size), a `BEAT` line every 10 requests
inside a slice (requests so far, `+N held this slice`, held, remaining —
a slice at wellcome's pace is half an hour of requests), one `SLICE`
line per slice with that slice's full report indented under it, a
`RETRY` line per transient-failure wait (a `RECOVER` line per recovery
wait, a `GIVE-UP` line when those run out — below), and at the end a
`STOP` line with the reason and a `SUMMARY` line. When the crawl queued
a load of what it fetched, the SUMMARY ends with `· its load never
starts a whole-index pass; a slice it leaves held heals with: bin/nabu
index refresh <slug>` — a load a crawl starts for itself is never priced
for the whole-index pass, so a slice it holds stays pending until that
one command runs.

## Stop

```sh
bundle exec rake "trickle:stop[wellcome]"
```

The stop is graceful: the runner finishes the request it is making (the
id stays un-ledgered and is the first one asked next time) and exits.
The command waits up to 90 seconds (`TRICKLE_STOP_WAIT=<seconds>`
changes that). EXPECT:

```
trickle wellcome stopped (pid 12345): 2026-11-23T14:00:31Z SUMMARY wellcome: 8 slice(s), +451 held, held 1685, remaining 29613, 241m10s — stop requested
```

or, when the request in flight takes longer than the wait,
`stop requested for wellcome (pid 12345) — …`; `trickle:status` shows
the SUMMARY line once it lands. With nothing running:
`no trickle running for wellcome` (and any leftover state of a dead
runner is cleared) — safe to repeat. Killing the runner's pid with a
plain `kill` (TERM) is the same graceful stop.

## When it stops by itself

The SUMMARY line names the reason:

- `cone end — every lane exhausted` — the crawl is complete (the roster
  then reads `complete`: no start applies).
- `no crawl list held — every lane's census is empty …` / `no crawl
  list: fetching it failed — …` — there was nothing to crawl: the list
  was never fetched, or the crawl-list hook's fetch failed (its message
  says why). No slice ran and nothing is ledgered; start again once
  upstream answers, or sync the source.
- `N consecutive zero-yield slice(s) — the declared budget …` — the
  source's own declared stop (a refusal desert or a block); read the
  last slice reports in the log before restarting.
- `upstream refusing wholesale — …` — a slice's re-probe of a page the
  crawl already holds was refused too: the whole site is refusing, not
  page by page. The refusals of that slice were handed back (the next
  run asks those pages again); restart once upstream serves again.
- `clean stop at …` — upstream asked the crawl to stop (a quota floor).
- `upstream outage — …` — the source's outage breaker tripped; restart
  once upstream answers again.
- `fatal: …` — an error the runner does not wait out: an HTTP 429, any
  other non-transient error, or the 10th consecutive transient failure
  (`… (10 consecutive transient failures — giving up)`) — or, for a crawl
  under an approval, the end of the recovery waits below (`… then 5
  recovery waits over 930m00s — giving up`). Nothing learned is lost;
  start again later.

A transient upstream failure — an HTTP 5xx other than 429, a timeout, a
reset or refused connection — does NOT end the run: the runner logs a
`RETRY` line, waits (1 minute, doubling to a 15-minute cap; back to 1
minute after any request upstream answers) and resumes the same lane.
A stop request ends a wait at once.

A crawl started under an approval in force, with pages remaining, also
outlasts a LOST NETWORK — a failed name lookup or a connection that
could not be opened (the machine asleep or offline): past the 10th
failure it does not stop but waits the recovery ladder — 30 minutes, 1,
2, 4, then 8 hours, one wait per further failure, 15h30m in all — and
resumes the lane by itself after each. Every wait is a `RECOVER` line in
the log and the note on its run card (`nabu runs`, `nabu runs show ID`);
the note clears once upstream answers. When the ladder runs out, or the
approval's hours left are shorter than the next wait, a `GIVE-UP` line
and the card's note say so and the run ends `fatal: …`. It never waits
out upstream's own answers (a 5xx, a 429, a refusal), a spent or
revoked approval (the limit ends a wait at once), or a crawl the owner
started without an approval: those stop as before.

Whenever a crawl under an approval stops for good with pages left — the
give-up, any fatal error, an outage, a refusing upstream, its zero-yield
budget — it rings the owner's alarm once, with an `ALARM` line in the
log. Never at its cone's end, a stop asked, its approval's own limit or
closing, or for a crawl without an approval. What rings is this box's
own command, named in the settings overlay (`local/config/settings.yml`):

```yaml
alarm:
  command: ["/path/to/the/alarm", "sticky"]
```

With none set the `ALARM` line says nothing rang.

## The pace

The runner never chooses a pace. Every request waits the lane's
declared delay — the pace the adapter commits to for that host —
including across slice boundaries, and each run opens with one full
delay before its first request so a quick restart never arrives early.
A lane declaring no delay is refused.

## Worked example — the wellcome first drain

The wellcome zip lane asks one bnumber a second (the text host,
api.wellcomecollection.org, states no rate, so the fetcher's own pace
applies). With ~30,124 bnumbers remaining, a full drain is

    30,124 × 1 s ≈ 30,124 s ≈ 8.4 hours

of continuous crawling, landing roughly 9 GB of zips under
`canonical/wellcome/zips/`. Fire it once, check `trickle:status` when
convenient, and let it run: it loads what it fetched between slices
and at its end (or load by hand with `bin/nabu runs start load
wellcome` whenever the roster's `unloaded` count matters). If the machine
sleeps or restarts, `trickle:status` reports `died`; start it again.

## Where the state lives

`local/trickle/` (inside the instance folder, never in git; created on
first start): `<slug>.pid` while the runner lives, `<slug>.log` (kept;
delete it whenever you like), `<slug>.stop` only between a stop request
and the runner's exit. The crawl's own state — the held payloads and
the crawl ledger in `canonical/<slug>/` — is what makes it resumable;
the files here are only the runner's. Beside them, `<slug>.seen.json`
is the newest crawl position this box has seen (written when a run ends
and when one starts): a start from a tree OLDER than that — a copy from
an earlier point restored over a newer one — is refused with both
positions named. It is this box's own memory and never travels with a
box transfer; moving a crawl to another box, and `bin/nabu reconstruct
positions`, are in the Reconstruction Book's section 8.

Each run also keeps a run card in `local/runs/` (kind `crawl`): started,
heartbeat, finished, the SUMMARY line as its result. `bundle exec
bin/nabu runs` lists it beside every other long run on the box (live
first), reading a card whose process is gone without a finish as
`died`. A runner started by code from before run cards existed has no
card: `nabu runs` names it on a line of its own (`no run card (started
before run cards)`), and `trickle:status` / `trickle:stop` read and stop
it exactly as before; it gets a card from its next start.

The same runner starts as `bin/nabu runs start crawl wellcome` (and stops
as `bin/nabu runs stop <card id>`); the rake tasks are thin aliases of it
— `trickle:start` is that very start, starter rule and run card included.

## Loading what it fetched

Every run ends by measuring what the source holds that no load has
read yet — the payloads held now minus those held when the last load
began (a sync, a rebuild, or a crawl's own load) — and logs it:

```
BACKLOG wellcome: held 22200 — unloaded 17,871 since the last load (begun 2026-11-24T07:07:11Z)
```

(`unloaded ≤N` when no held count is recorded from before that load: an
upper bound, so it loads once rather than leave text unloaded; `all
loaded` when nothing is owed). Whatever this run itself added and
however it ended, a positive backlog writes a QUEUED load card for the
source (one per source) and logs the line

```
QUEUED load of wellcome (run card 20261129T080000Z-load-wellcome-queued) — start it with: bin/nabu runs start 20261129T080000Z-load-wellcome-queued
```

When the run was started by the owner (or under a run request the owner
answered — `bin/nabu yes crawl-wellcome`), the runner's process then
loads what it fetched itself, once the crawl is over: that card's load
(`sync wellcome --parse-only`, then `index refresh wellcome` — the
source's index policy is deferred), priced from the ledger, its log
beside its card, the trickle log naming it with a `LOAD` and a `LOADED`
line. It does so only while nothing else writes — any live run other than
a crawl (a sync, a load, an index writer, an embed or lemma run, a
rebuild) holds it back, and the card stays queued with the reason on it
(a `HELD` line in the trickle log; `bin/nabu runs show <id>` prints it).
A crawl the loop started without an approval only queues, as before.

A long crawl does not wait for its end to load. Between slices, once
the unloaded backlog reaches 500 payloads or a quarter of what the last
load read (whichever is more), and at least six hours after the last
load began, it pauses fetching, logs a `LOAD-PAUSE` line, loads the
same way, logs `RESUME`, and crawls on. Before it pauses it prices the
load for that backlog (the parse scaled by the payloads, the index step
by the rows they add). It skips the pause, with a `LOAD-DEFERRED` line
saying why, when the index step would rebuild the whole index, or when
the run is under an approval whose hours limit the price does not fit
(or cannot be shown to fit, the load being unpriced); the backlog then
loads at the crawl's end. An adapter can declare its own threshold
(`periodic_load:` on its `Schedule`) or none (`nil`: load at the end
only). A stop asked during that load takes effect once the load is over.

A queued card waits in `bin/nabu runs` under `queued`; `bin/nabu runs
start <id>` detaches its load; `bin/nabu runs stop <id>` cancels it
instead.
