# jmap_drafts — shape fixtures for the mailbox attach task

**These are SHAPE fixtures, not recordings.** Each file is one JMAP
response written by hand from the response shapes the RFCs define, with
the provider's (Fastmail's) endpoint URLs; no live response could be
recorded when the task was written. Re-trim each from a real response
once one is captured (drop personal addresses, keep the structure).

| File | The call | Shape source |
|---|---|---|
| `session.json` | `GET https://api.fastmail.com/jmap/session` | RFC 8620 §2 (the Session object and its example) |
| `upload.json` | `POST` to the session's `uploadUrl` | RFC 8620 §6.1 |
| `email_get.json` | `Mailbox/query` (role `drafts`) + `Email/get` of one message, with `bodyStructure` | RFC 8620 §5.1/§5.5, RFC 8621 §2.3/§4.1.4/§4.2 |
| `email_set.json` | `Email/set` (create the copy + destroy the original) + `Email/get` read-back by result reference | RFC 8620 §3.7/§5.3, RFC 8621 §4.6 |

Used by `test/ops/mail_draft_attach_test.rb`; the tests derive their
refusal variants (a read-only account, a message outside the mailbox
whose role is drafts, a `notCreated` answer) by editing these parsed
shapes, never by adding hand-made files.
