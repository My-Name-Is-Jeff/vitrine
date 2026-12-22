# Vitrine DJ

Vitrine is a mod for the Spotify iOS app. Its Vitrine DJ stands in for Spotify's AI DJ, which does not load on a Free
account: it picks songs on the phone and plays them, and is started from a "Vitrine DJ" row in Your Library. It plays sets
of five songs from one source: a playlist, a song's radio, the most played songs, or a Spotify search for what the
listener asked for. [docs/tweaks.md](../../docs/tweaks.md#vitrine-dj) describes the feature; the code is in
`tweak/Sources/Shared/VitrineDJ/`.

This program checks, on the Mac and with made-up data:

- which source and which songs are picked for a set (`SGDJSets.m`)
- that Spotify's request to play its DJ is recognised, so that Vitrine DJ can start instead (`SGDJMessages.m`)
- that the "Vitrine DJ" row is added to the items Spotify loads for Your Library (`SGDJMessages.m`)

Playing is not covered; that needs Spotify. With Xcode installed, run from this directory:

    ./build.sh && ./build/vitrine-dj

It prints `all passed`, or the checks that failed.
