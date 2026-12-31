# gh_watch — a recorded GitHub issue timeline

`agora_pull_291_timeline.json` is the output of

```sh
gh api --paginate --slurp 'repos/alexsosn/Agora/issues/291/timeline?per_page=100'
```

retrieved 2026-12-31: one page (an array of pages, as `--slurp` prints
it) of the public timeline of pull request 291 on alexsosn/Agora, the
listing of Nabu's assistant server. It is the shape
`Nabu::Ops::WatchRepliesCheck` reads: comments arrive as `commented`
events (`user`, `created_at`), pull-request reviews as `reviewed` events
(`user`, `submitted_at`, `state`), and the other issue events (`mentioned`,
`subscribed`, and the like) carry `actor` and `created_at`.

Trimmed: bodies cut to their first 100 characters; seven of the eight
`committed` events dropped, and the name and address removed from the one
kept; the `reactions`, `verification` and `performed_via_github_app`
fields dropped; `user`/`actor` reduced to login, id, type and site_admin.
Every event kept is otherwise as served.
