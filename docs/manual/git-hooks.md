# The git hook pack — one-command install

Commit-time and push-time checks for anyone committing to this repository. They
compile disciplines that used to live only in prose — and were each
broken more than once — into the one path every change takes.

## Setup — one command

```sh
bundle exec rake tools:hooks
```

Idempotent and safe to re-run: each hook is announced and skipped when
already linked. `rake tools:status` shows the hooks beside the other
tools. No network, nothing outside the repository's own hooks
directory.

What the task does (the executable truth is `Nabu::Ops::GitHooks`,
exercised by `test/ops/git_hooks_test.rb`): it symlinks the tracked
scripts under `script/git-hooks/` (`pre-commit`, `pre-merge-commit`,
`commit-msg`, `pre-push`) into the hooks directory (`git rev-parse --git-path hooks`). Linked
worktrees share that directory, so the links always point at the MAIN
checkout's scripts — run the task from any checkout; a worktree's own
copy would dangle once the worktree is removed. A hook file that is
already there and is not ours is never replaced; the task says so and
leaves it.

## What the hooks refuse

| Hook | Refuses | Why |
|---|---|---|
| pre-commit | a conflict marker in staged content — any of the three marker strings on a line of its own (`test/fixtures/` exempt: upstream bytes stay verbatim) | a resolved-by-hand merge can leave a lone separator line behind; a sweep for only the opening marker misses it |
| pre-commit | a staged change under `lib/nabu/` or `db/migrate/` while a `nabu rebuild` (any flavor except `--dry-run`) runs **from the same checkout** | the rebuild stamps derivation fingerprints from the bytes on disk at stamp time, hours after it loaded its code — a mid-run commit stales or falsifies every stamp it mints. A rebuild running from another checkout (the main tree, while you commit in a worktree) does not hold |
| pre-commit | an added line carrying this machine's home directory, its account name as a path segment, its host name or the committer's private address — read from the running machine, never listed in the repository; and a staged path under `db/` outside the migration folders (`db/migrate/`, `db/*_migrate/`). The refusal names file and line, never the value | tracked files are public: a local path names the machine and its user, and `db/` outside its migrations is derived data that `.gitignore` already keeps out |
| commit-msg | AI-attribution trailers, footers and session links; internal workflow identifiers; the same traces of the machine, and a timestamp with a local time-zone offset | commit messages are a public surface: technical content and license-provenance facts only (the tracked-file half is guarded by `test/public_hygiene_test.rb`) |
| pre-push | any commit being pushed whose author or committer date carries an offset other than `+0000` (the commits the remote does not already hold). The refusal lists each commit and prints the one command that mends the range: `TZ=UTC git rebase --no-ff --rebase-merges --exec 'git commit -q --amend --no-edit --date="$(git log -1 --format=%at) +0000"' <oldest>^` — it keeps every author instant and re-stamps both dates at `+0000`; a plain `TZ=UTC git rebase` mends only the committer date | a cherry-pick, a rebase or a merge that git concludes itself stamps the local zone, and no commit hook runs on it; commit dates are public history |

Every refusal prints the reason and the override. The override is git's
own: `git commit --no-verify` (`git push --no-verify` for the push
check) — a deliberate act, never a default.

## Cost

The commit hooks together run in well under a second: one `git diff
--cached`, one `ps`, and an `lsof` only when a rebuild is actually
running. The push check is one `git log` over the commits being pushed. The
scripts load nothing but the Ruby standard library.

## Removal

Delete the four symlinks from the hooks directory; nothing else was
touched.
