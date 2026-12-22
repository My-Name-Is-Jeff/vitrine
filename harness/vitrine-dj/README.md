# Vitrine DJ

Vitrine is a mod for the Spotify iOS app. Its Vitrine DJ stands in for Spotify's AI DJ, which does not load on a Free
account: it picks songs on the phone and plays them, and is started from a "Vitrine DJ" row in Your Library. It plays sets
of five songs from one source: a playlist, a song's radio, the most played songs, or what the listener asked for. [docs/tweaks.md](../../docs/tweaks.md#vitrine-dj) describes the feature; the code is in
`tweak/Sources/Shared/VitrineDJ/`.

This program checks, on the Mac:

- which source and which songs are picked for a set (`SGDJSets.m`)
- what a request in words is understood as (`SGDJRequest.m`): `requests.json` holds 107 requests, what each should
  give, and the names that Spotify's search answered on 2026-12-22, with made-up addresses
- that Spotify's request to play its DJ is recognised, so that Vitrine DJ can start instead (`SGDJMessages.m`)
- that the "Vitrine DJ" row is added to the items Spotify loads for Your Library (`SGDJMessages.m`)

Playing is not covered; that needs Spotify. With Xcode installed, run from this directory:

    ./build.sh && ./build/vitrine-dj

It prints `all passed`, or the checks that failed. `./build/vitrine-dj words <file>` shows how each line of a file is
read, and `./build/vitrine-dj heard requests.json` what each request plays.
