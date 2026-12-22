# SponsorBlock submitting and voting

`bash build.sh` checks the private id rules, the drafts, both requests and the refusals against `mock.py`,
a local stand-in for SponsorBlockServer. Never point any of this at a real server: its database is public
and shared.

On a simulator: run `python3 mock.py 8123 --episode <episode id>`, set the app's
`spotifyglass.sponsorblock.serverURL` to `http://127.0.0.1:8123` (plain http is taken for this device only),
and switch Submit and vote on. Check `GET /_last` for what was sent.
